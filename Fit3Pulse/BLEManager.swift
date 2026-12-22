import Combine
import CoreBluetooth
import Foundation

/// Connection state with the Galaxy Fit3 band.
enum ConnectionState: Equatable {
    case idle
    case scanning
    case connecting
    case connected

    var label: String {
        let l10n = LocalizationManager.shared
        switch self {
        case .idle:
            return l10n.t("Ready", pl: "Gotowy")
        case .scanning:
            return l10n.t("Scanning for band…", pl: "Szukanie opaski…")
        case .connecting:
            return l10n.t("Connecting…", pl: "Łączenie…")
        case .connected:
            return l10n.t("Connected", pl: "Połączono")
        }
    }
}

/// Skin-contact status parsed from Heart Rate Measurement (2A37) flag bits 0x06.
enum SkinContactStatus: Equatable {
    case unknown
    case detected
    case notDetected
    case unsupported

    var label: String {
        let l10n = LocalizationManager.shared
        switch self {
        case .unknown:
            return l10n.t("Waiting for reading", pl: "Oczekiwanie na odczyt")
        case .detected:
            return l10n.t("Skin contact: detected", pl: "Kontakt ze skórą: wykryto")
        case .notDetected:
            return l10n.t("No skin contact", pl: "Brak kontaktu ze skórą")
        case .unsupported:
            return l10n.t("Skin contact not supported", pl: "Czujnik kontaktu nieobsługiwany")
        }
    }

    var systemImage: String {
        switch self {
        case .unknown:
            return "circle.dashed"
        case .detected:
            return "checkmark.circle.fill"
        case .notDetected:
            return "exclamationmark.triangle.fill"
        case .unsupported:
            return "minus.circle"
        }
    }
}

/// Single timestamped entry in the CoreBluetooth event log.
struct BLELogEntry: Identifiable, Equatable {
    enum Level: Equatable {
        case info
        case success
        case warning
        case error
    }

    let id = UUID()
    let timestamp: Date
    let message: String
    let level: Level

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    var formattedTimestamp: String {
        Self.timeFormatter.string(from: timestamp)
    }
}

/// Manages the CoreBluetooth connection to Samsung Galaxy Fit3 (SM-R390).
final class BLEManager: NSObject, ObservableObject {
    static let heartRateServiceUUID = CBUUID(string: "180D")
    static let heartRateMeasurementUUID = CBUUID(string: "2A37")
    private static let maxLogCount = 40

    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var connectionState: ConnectionState = .idle
    @Published private(set) var deviceName: String?
    @Published private(set) var heartRate: Int?
    @Published private(set) var skinContact: SkinContactStatus = .unknown
    @Published private(set) var lastMeasurementDate: Date?
    @Published private(set) var logs: [BLELogEntry] = []

    /// Lightweight heart rate stream for throttled night-session sampling (e.g., every 10s).
    let onHeartRateUpdate = PassthroughSubject<HeartRateSample, Never>()

    private var centralManager: CBCentralManager!
    private var activePeripheral: CBPeripheral?
    private var heartRateCharacteristic: CBCharacteristic?
    private var pendingScanAfterPowerOn = false

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: .main)
        appendLog(
            LocalizationManager.shared.t(
                "Initialized CoreBluetooth (GATT 180D / 2A37).",
                pl: "Inicjalizacja CoreBluetooth (usługa 180D / 2A37)."
            ),
            level: .info
        )
    }

    var isBluetoothReady: Bool {
        bluetoothState == .poweredOn
    }

    var bluetoothStatusMessage: String? {
        let l10n = LocalizationManager.shared
        switch bluetoothState {
        case .poweredOn:
            return nil
        case .poweredOff:
            return l10n.t(
                "Bluetooth is turned off. Enable it in Settings or Control Center.",
                pl: "Bluetooth jest wyłączony. Włącz go w Ustawieniach lub Centrum sterowania."
            )
        case .unauthorized:
            return l10n.t(
                "Bluetooth permission denied. Allow access in iOS Settings.",
                pl: "Brak zgody na użycie Bluetooth. Zezwól na dostęp w Ustawieniach."
            )
        case .unsupported:
            return l10n.t(
                "This device does not support Bluetooth Low Energy.",
                pl: "To urządzenie nie obsługuje Bluetooth Low Energy."
            )
        case .resetting:
            return l10n.t("Bluetooth is resetting…", pl: "Moduł Bluetooth jest resetowany…")
        case .unknown:
            return l10n.t("Checking Bluetooth state…", pl: "Sprawdzanie stanu Bluetooth…")
        @unknown default:
            return l10n.t("Unknown Bluetooth state.", pl: "Nieznany stan Bluetooth.")
        }
    }

    /// Primary button action: Scan / Stop / Disconnect.
    func handlePrimaryAction() {
        switch connectionState {
        case .idle:
            startScanning()
        case .scanning:
            stopScanning()
        case .connecting, .connected:
            disconnect()
        }
    }

    func startScanning() {
        guard bluetoothState == .poweredOn else {
            pendingScanAfterPowerOn = true
            let stateDesc = describeState(bluetoothState)
            appendLog(
                LocalizationManager.shared.t(
                    "Waiting for Bluetooth power-on (\(stateDesc)).",
                    pl: "Oczekiwanie na gotowość Bluetooth (\(stateDesc))."
                ),
                level: .warning
            )
            return
        }

        if let existing = activePeripheral, existing.state == .connected || existing.state == .connecting {
            centralManager.cancelPeripheralConnection(existing)
        }

        pendingScanAfterPowerOn = false
        heartRate = nil
        skinContact = .unknown
        deviceName = nil
        connectionState = .scanning

        appendLog(
            LocalizationManager.shared.t(
                "Started scanning for service 180D (filter: Fit3 / Galaxy).",
                pl: "Rozpoczęto skanowanie urządzeń z usługą 180D (filtr: Fit3 / Galaxy)."
            ),
            level: .info
        )
        centralManager.scanForPeripherals(
            withServices: [Self.heartRateServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func stopScanning() {
        pendingScanAfterPowerOn = false
        if centralManager.isScanning {
            centralManager.stopScan()
            appendLog(LocalizationManager.shared.t("Stopped scanning.", pl: "Zatrzymano skanowanie."), level: .info)
        }
        if connectionState == .scanning {
            connectionState = .idle
        }
    }

    func disconnect() {
        pendingScanAfterPowerOn = false
        if centralManager.isScanning {
            centralManager.stopScan()
        }

        if let peripheral = activePeripheral {
            if let characteristic = heartRateCharacteristic, characteristic.isNotifying {
                peripheral.setNotifyValue(false, for: characteristic)
            }
            let targetName = peripheral.name ?? LocalizationManager.shared.t("device", pl: "urządzeniem")
            appendLog(
                LocalizationManager.shared.t(
                    "Disconnecting from \(targetName)…",
                    pl: "Rozłączanie z \(targetName)…"
                ),
                level: .info
            )
            centralManager.cancelPeripheralConnection(peripheral)
        } else {
            resetConnectionState()
        }
    }

    func clearLogs() {
        logs.removeAll()
    }

    // MARK: - Private Helpers

    private func resetConnectionState() {
        activePeripheral = nil
        heartRateCharacteristic = nil
        connectionState = .idle
        heartRate = nil
        skinContact = .unknown
        lastMeasurementDate = nil
    }

    private func matchesTargetDevice(name: String) -> Bool {
        name.localizedCaseInsensitiveContains("Fit3") || name.localizedCaseInsensitiveContains("Galaxy")
    }

    private func parseHeartRateMeasurement(_ data: Data) {
        let bytes = [UInt8](data)
        guard !bytes.isEmpty else {
            appendLog("Received empty payload from characteristic 2A37.", level: .warning)
            return
        }

        let flags = bytes[0]
        let is16BitFormat = (flags & 0x01) != 0
        let contactBits = flags & 0x06

        let parsedSkinContact: SkinContactStatus
        switch contactBits {
        case 0x06:
            parsedSkinContact = .detected
        case 0x04:
            parsedSkinContact = .notDetected
        default:
            parsedSkinContact = .unsupported
        }

        let bpm: Int
        if is16BitFormat {
            guard bytes.count >= 3 else {
                appendLog("Invalid 16-bit packet length (\(bytes.count) B).", level: .warning)
                return
            }
            bpm = Int(UInt16(bytes[1]) | (UInt16(bytes[2]) << 8))
        } else {
            guard bytes.count >= 2 else {
                appendLog("Invalid 8-bit packet length (\(bytes.count) B).", level: .warning)
                return
            }
            bpm = Int(bytes[1])
        }

        let measurementDate = Date()
        heartRate = bpm
        skinContact = parsedSkinContact
        lastMeasurementDate = measurementDate

        onHeartRateUpdate.send(
            HeartRateSample(
                timestamp: measurementDate,
                bpm: bpm,
                sensorContact: parsedSkinContact == .detected
            )
        )

        let formatLabel = is16BitFormat ? "16-bit" : "8-bit"
        let contactLogLabel: String
        let l10n = LocalizationManager.shared
        switch parsedSkinContact {
        case .detected: contactLogLabel = l10n.t("contact=YES", pl: "kontakt=TAK")
        case .notDetected: contactLogLabel = l10n.t("contact=NO", pl: "kontakt=NIE")
        case .unsupported: contactLogLabel = l10n.t("contact=N/A", pl: "kontakt=N/A")
        case .unknown: contactLogLabel = l10n.t("contact=?", pl: "kontakt=?")
        }

        appendLog(
            String(
                format: l10n.t(
                    "2A37 [%@, flags 0x%02X]: %d BPM (%@)",
                    pl: "2A37 [%@, flagi 0x%02X]: %d BPM (%@)"
                ),
                formatLabel, flags, bpm, contactLogLabel
            ),
            level: .success
        )
    }

    private func appendLog(_ message: String, level: BLELogEntry.Level) {
        let entry = BLELogEntry(timestamp: Date(), message: message, level: level)
        logs.insert(entry, at: 0)
        if logs.count > Self.maxLogCount {
            logs.removeLast(logs.count - Self.maxLogCount)
        }
    }

    private func describeState(_ state: CBManagerState) -> String {
        switch state {
        case .unknown: return "unknown"
        case .resetting: return "resetting"
        case .unsupported: return "unsupported"
        case .unauthorized: return "unauthorized"
        case .poweredOff: return "poweredOff"
        case .poweredOn: return "poweredOn"
        @unknown default: return "other"
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothState = central.state
        let stateDesc = describeState(central.state)
        appendLog(
            LocalizationManager.shared.t(
                "Bluetooth state: \(stateDesc).",
                pl: "Stan Bluetooth: \(stateDesc)."
            ),
            level: central.state == .poweredOn ? .info : .warning
        )

        switch central.state {
        case .poweredOn:
            if pendingScanAfterPowerOn {
                startScanning()
            }
        case .poweredOff, .unauthorized, .unsupported, .resetting:
            if central.isScanning {
                central.stopScan()
            }
            resetConnectionState()
            deviceName = nil
        case .unknown:
            break
        @unknown default:
            break
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertisedName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""

        let l10n = LocalizationManager.shared
        guard !advertisedName.isEmpty, matchesTargetDevice(name: advertisedName) else {
            let unknownPrefix = l10n.t("Unknown", pl: "Nieznane")
            let ignoredName = advertisedName.isEmpty ? "\(unknownPrefix) (\(peripheral.identifier.uuidString.prefix(6)))" : advertisedName
            appendLog(
                l10n.t(
                    "Ignored peripheral: \(ignoredName) (\(RSSI) dBm).",
                    pl: "Pominięto urządzenie: \(ignoredName) (\(RSSI) dBm)."
                ),
                level: .info
            )
            return
        }

        appendLog(
            l10n.t(
                "Discovered band: \(advertisedName) (\(RSSI) dBm). Connecting…",
                pl: "Znaleziono opaskę: \(advertisedName) (\(RSSI) dBm). Łączenie…"
            ),
            level: .success
        )

        central.stopScan()
        activePeripheral = peripheral
        peripheral.delegate = self
        deviceName = advertisedName
        connectionState = .connecting

        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectionState = .connected
        deviceName = peripheral.name ?? deviceName ?? "Galaxy Fit3"
        let connectedName = deviceName ?? "Galaxy Fit3"
        appendLog(
            LocalizationManager.shared.t(
                "Connected to \(connectedName). Discovering service 180D…",
                pl: "Połączono z \(connectedName). Szukanie usługi 180D…"
            ),
            level: .success
        )
        peripheral.discoverServices([Self.heartRateServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let l10n = LocalizationManager.shared
        let reason = error?.localizedDescription ?? l10n.t("unknown error", pl: "nieznany błąd")
        appendLog(l10n.t("Connection failed: \(reason).", pl: "Nie udało się połączyć: \(reason)."), level: .error)
        resetConnectionState()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let l10n = LocalizationManager.shared
        if let error {
            appendLog(
                l10n.t(
                    "Disconnected unexpectedly: \(error.localizedDescription).",
                    pl: "Rozłączono nieoczekiwanie: \(error.localizedDescription)."
                ),
                level: .warning
            )
        } else {
            appendLog(l10n.t("Disconnected from peripheral.", pl: "Rozłączono z urządzeniem."), level: .info)
        }
        resetConnectionState()
    }
}

// MARK: - CBPeripheralDelegate

extension BLEManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let l10n = LocalizationManager.shared
        if let error {
            appendLog(l10n.t("Service discovery error: \(error.localizedDescription).", pl: "Błąd odkrywania usług: \(error.localizedDescription)."), level: .error)
            return
        }

        guard let service = peripheral.services?.first(where: { $0.uuid == Self.heartRateServiceUUID }) else {
            appendLog(l10n.t("Heart Rate Service (180D) not found.", pl: "Nie znaleziono usługi tętna 180D."), level: .warning)
            return
        }

        appendLog(l10n.t("Discovered service 180D. Discovering characteristic 2A37…", pl: "Odkryto usługę 180D. Szukanie charakterystyki 2A37…"), level: .info)
        peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let l10n = LocalizationManager.shared
        if let error {
            appendLog(l10n.t("Characteristic discovery error: \(error.localizedDescription).", pl: "Błąd odkrywania charakterystyk: \(error.localizedDescription)."), level: .error)
            return
        }

        guard let characteristic = service.characteristics?.first(where: { $0.uuid == Self.heartRateMeasurementUUID }) else {
            appendLog(l10n.t("Characteristic 2A37 not found.", pl: "Nie znaleziono charakterystyki 2A37."), level: .warning)
            return
        }

        heartRateCharacteristic = characteristic
        appendLog(l10n.t("Subscribing to 2A37 notifications…", pl: "Subskrybowanie powiadomień 2A37…"), level: .info)
        peripheral.setNotifyValue(true, for: characteristic)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let l10n = LocalizationManager.shared
        if let error {
            appendLog(l10n.t("2A37 subscription error: \(error.localizedDescription).", pl: "Błąd subskrypcji 2A37: \(error.localizedDescription)."), level: .error)
            return
        }

        if characteristic.isNotifying {
            appendLog(l10n.t("Active 2A37 heart rate subscription.", pl: "Aktywna subskrypcja tętna 2A37."), level: .success)
        } else {
            appendLog(l10n.t("Disabled 2A37 notifications.", pl: "Wyłączono powiadomienia 2A37."), level: .info)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error {
            appendLog(
                LocalizationManager.shared.t(
                    "2A37 read error: \(error.localizedDescription).",
                    pl: "Błąd odczytu 2A37: \(error.localizedDescription)."
                ),
                level: .error
            )
            return
        }

        guard characteristic.uuid == Self.heartRateMeasurementUUID, let data = characteristic.value else {
            return
        }

        parseHeartRateMeasurement(data)
    }
}
