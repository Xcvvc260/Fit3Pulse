import Foundation
import HealthKit

/// Status of the com.apple.developer.healthkit entitlement in the active signing profile.
enum HealthKitEntitlementStatus: Equatable {
    case activeInProfile
    case missingInProfile
    case missingAtRuntime
    case noEmbeddedProfile

    var label: String {
        let l10n = LocalizationManager.shared
        switch self {
        case .activeInProfile:
            return l10n.t("Active in profile", pl: "Aktywne w profilu")
        case .missingInProfile:
            return l10n.t("Missing in profile (free Apple ID)", pl: "Brak w profilu (darmowe Apple ID)")
        case .missingAtRuntime:
            return l10n.t("Denied by iOS (missing entitlement)", pl: "Odrzucone przez system (brak entitlement)")
        case .noEmbeddedProfile:
            return l10n.t("No embedded.mobileprovision", pl: "Brak embedded.mobileprovision")
        }
    }
}

/// Optional Apple Health (HealthKit) integration.
/// Never prompts at app launch — triggered strictly on explicit user action.
final class HealthKitManager: ObservableObject {
    @Published private(set) var isAvailable: Bool
    @Published private(set) var isAuthorized: Bool = false
    @Published private(set) var isWorking: Bool = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var isErrorStatus: Bool = false
    @Published private(set) var entitlementStatus: HealthKitEntitlementStatus = .noEmbeddedProfile
    @Published private(set) var sleepAuthStatus: HKAuthorizationStatus = .notDetermined
    @Published private(set) var heartRateAuthStatus: HKAuthorizationStatus = .notDetermined

    private let healthStore: HKHealthStore?
    private var runtimeEntitlementMissing = false

    init() {
        let available = HKHealthStore.isHealthDataAvailable()
        self.isAvailable = available
        self.healthStore = available ? HKHealthStore() : nil
        self.entitlementStatus = Self.inspectEmbeddedProfileEntitlement(runtimeMissing: false)
        if available {
            refreshAuthorizationStatus()
        }
    }

    func refreshAuthorizationStatus() {
        let profileStatus = Self.inspectEmbeddedProfileEntitlement(runtimeMissing: runtimeEntitlementMissing)

        guard let healthStore else {
            DispatchQueue.main.async {
                self.isAuthorized = false
                self.entitlementStatus = profileStatus
            }
            return
        }

        let sleepStatus = healthStore.authorizationStatus(for: HKCategoryType(.sleepAnalysis))
        let hrStatus = healthStore.authorizationStatus(for: HKQuantityType(.heartRate))
        let authorized = (sleepStatus == .sharingAuthorized && hrStatus == .sharingAuthorized)

        DispatchQueue.main.async {
            self.sleepAuthStatus = sleepStatus
            self.heartRateAuthStatus = hrStatus
            self.isAuthorized = authorized
            self.entitlementStatus = profileStatus
        }
    }

    /// Manually requests permission to read/write sleep and heart rate data in Apple Health.
    @MainActor
    func requestAuthorization() async {
        let l10n = LocalizationManager.shared
        guard let healthStore, isAvailable else {
            setStatus(l10n.t("Apple Health is not available on this device.", pl: "Apple Zdrowie nie jest dostępne na tym urządzeniu."), isError: true)
            return
        }

        let sleepType = HKCategoryType(.sleepAnalysis)
        let heartRateType = HKQuantityType(.heartRate)
        let typesToShare: Set<HKSampleType> = [sleepType, heartRateType]
        let typesToRead: Set<HKObjectType> = [sleepType, heartRateType]

        isWorking = true
        defer { isWorking = false }

        do {
            try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
            runtimeEntitlementMissing = false
            refreshAuthorizationStatus()
            let sleepStatus = healthStore.authorizationStatus(for: sleepType)
            let hrStatus = healthStore.authorizationStatus(for: heartRateType)
            isAuthorized = (sleepStatus == .sharingAuthorized && hrStatus == .sharingAuthorized)

            if isAuthorized {
                setStatus(
                    l10n.t(
                        "Connected to Apple Health. You can now send completed sleep sessions.",
                        pl: "Połączono z Apple Zdrowie. Możesz wysyłać zakończone sesje snu."
                    ),
                    isError: false
                )
            } else {
                setStatus(
                    l10n.t(
                        "Full write permissions were not granted. Check Settings → Health → Data Access or your sideloaded signing profile.",
                        pl: "Brak pełnych uprawnień zapisu w Apple Zdrowie. Sprawdź Ustawienia → Zdrowie → Dostęp do danych lub uprawnienia profilu."
                    ),
                    isError: true
                )
            }
        } catch {
            isAuthorized = false
            setStatus(humanReadableError(error), isError: true)
        }
    }

    /// Saves a completed sleep session (.asleepUnspecified) and heart rate samples (.heartRate) to Apple Health.
    @MainActor
    func saveSession(_ session: SleepSession) async -> (success: Bool, message: String) {
        let l10n = LocalizationManager.shared
        guard let healthStore, isAvailable else {
            let msg = l10n.t("Apple Health is not available on this device.", pl: "Apple Zdrowie nie jest dostępne na tym urządzeniu.")
            setStatus(msg, isError: true)
            return (false, msg)
        }

        guard let endDate = session.endDate, endDate > session.startDate else {
            let msg = l10n.t(
                "The sleep session must be finished before sending it to Apple Health.",
                pl: "Sesja snu musi być zakończona, zanim wyślesz ją do Apple Zdrowie."
            )
            setStatus(msg, isError: true)
            return (false, msg)
        }

        let sleepType = HKCategoryType(.sleepAnalysis)
        let heartRateType = HKQuantityType(.heartRate)
        let typesToShare: Set<HKSampleType> = [sleepType, heartRateType]
        let typesToRead: Set<HKObjectType> = [sleepType, heartRateType]

        isWorking = true
        defer { isWorking = false }

        do {
            try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
            runtimeEntitlementMissing = false
            refreshAuthorizationStatus()

            let sleepStatus = healthStore.authorizationStatus(for: sleepType)
            guard sleepStatus == .sharingAuthorized else {
                isAuthorized = false
                let msg = l10n.t(
                    "Write access to Apple Health sleep data is denied or unsupported by this signing profile.",
                    pl: "Brak zgody na zapis snu w Apple Zdrowie lub profil Apple ID nie obsługuje HealthKit."
                )
                setStatus(msg, isError: true)
                return (false, msg)
            }

            isAuthorized = (healthStore.authorizationStatus(for: heartRateType) == .sharingAuthorized)

            var objectsToSave: [HKObject] = []

            let sleepSample = HKCategorySample(
                type: sleepType,
                value: HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                start: session.startDate,
                end: endDate,
                metadata: [HKMetadataKeyWasUserEntered: false]
            )
            objectsToSave.append(sleepSample)

            let bpmUnit = HKUnit.count().unitDivided(by: .minute())
            let validSamples = session.effectiveSamples
            if healthStore.authorizationStatus(for: heartRateType) == .sharingAuthorized {
                let hrSamples = validSamples.map { sample in
                    HKQuantitySample(
                        type: heartRateType,
                        quantity: HKQuantity(unit: bpmUnit, doubleValue: Double(sample.bpm)),
                        start: sample.timestamp,
                        end: sample.timestamp
                    )
                }
                objectsToSave.append(contentsOf: hrSamples)
            }

            try await healthStore.save(objectsToSave)

            let hrCount = max(0, objectsToSave.count - 1)
            let msg = hrCount > 0
                ? l10n.t(
                    "Sent sleep session and \(hrCount) heart rate samples to Apple Health.",
                    pl: "Wysłano sesję snu i \(hrCount) próbek tętna do Apple Zdrowie."
                )
                : l10n.t(
                    "Sent sleep session to Apple Health.",
                    pl: "Wysłano sesję snu do Apple Zdrowie."
                )
            setStatus(msg, isError: false)
            return (true, msg)
        } catch {
            let msg = humanReadableError(error)
            setStatus(msg, isError: true)
            return (false, msg)
        }
    }

    // MARK: - Private

    @MainActor
    private func setStatus(_ message: String, isError: Bool) {
        statusMessage = message
        isErrorStatus = isError
    }

    private func humanReadableError(_ error: Error) -> String {
        let l10n = LocalizationManager.shared
        let description = error.localizedDescription
        let lower = description.lowercased()
        if lower.contains("entitlement") || lower.contains("com.apple.developer.healthkit") {
            DispatchQueue.main.async {
                self.runtimeEntitlementMissing = true
                self.entitlementStatus = .missingAtRuntime
            }
            return l10n.t(
                "Missing HealthKit entitlement in the signing profile (expected on free Apple IDs via Sideloadly). Your sleep data remains safely stored in local JSON.",
                pl: "Brak uprawnienia HealthKit w profilu podpisującym (typowe dla darmowego konta Apple ID / Sideloadly). Twoje dane snu są nadal bezpieczne w lokalnym JSON."
            )
        }
        return l10n.t("Could not connect to Apple Health: \(description)", pl: "Nie udało się połączyć z Apple Zdrowie: \(description)")
    }

    static func describeAuthorization(_ status: HKAuthorizationStatus) -> String {
        let l10n = LocalizationManager.shared
        switch status {
        case .notDetermined:
            return l10n.t("Not requested", pl: "Nie pytano")
        case .sharingDenied:
            return l10n.t("Denied / unavailable", pl: "Odmowa / niedostępne")
        case .sharingAuthorized:
            return l10n.t("Authorized", pl: "Autoryzowano")
        @unknown default:
            return l10n.t("Unknown", pl: "Nieznany")
        }
    }

    private static func inspectEmbeddedProfileEntitlement(runtimeMissing: Bool) -> HealthKitEntitlementStatus {
        if runtimeMissing {
            return .missingAtRuntime
        }
        guard let provisionURL = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: provisionURL) else {
            return .noEmbeddedProfile
        }
        if data.range(of: Data("com.apple.developer.healthkit".utf8)) != nil {
            return .activeInProfile
        }
        return .missingInProfile
    }
}
