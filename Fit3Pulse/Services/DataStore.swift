import Combine
import Foundation

/// Errors raised while loading, saving, or importing JSON backups.
enum DataStoreError: LocalizedError {
    case unreadableFile
    case unsupportedVersion(Int)
    case decodingFailed(Error)

    var errorDescription: String? {
        let l10n = LocalizationManager.shared
        switch self {
        case .unreadableFile:
            return l10n.t("Could not read the selected backup file.", pl: "Nie udało się odczytać wybranego pliku kopii zapasowej.")
        case .unsupportedVersion(let version):
            return l10n.t("Unsupported backup version (\(version)). Please update Fit3Pulse.", pl: "Nieobsługiwana wersja kopii zapasowej (\(version)). Zaktualizuj aplikację.")
        case .decodingFailed:
            return l10n.t("The selected file is not valid Fit3Pulse JSON backup data.", pl: "Plik ma nieprawidłowy format JSON lub nie pochodzi z aplikacji Fit3Pulse.")
        }
    }
}

/// Result summary returned after a backup import.
struct BackupImportSummary: Equatable {
    let importedCount: Int
    let skippedDuplicateCount: Int
    let totalCount: Int
    let didOverwrite: Bool
}

/// Persistent local JSON database stored in Documents/fit3pulse_data.json.
final class DataStore: ObservableObject {
    static let dataFileName = "fit3pulse_data.json"

    @Published var sessions: [SleepSession] = [] {
        didSet {
            guard !isPerformingBatchUpdate else { return }
            scheduleSave()
        }
    }

    @Published var goal: SleepGoal = .default {
        didSet {
            guard !isPerformingBatchUpdate else { return }
            scheduleSave()
        }
    }

    @Published private(set) var lastSavedAt: Date?
    @Published private(set) var lastErrorMessage: String?

    let storageURL: URL
    private let ioQueue = DispatchQueue(label: "com.local.fit3pulse.datastore", qos: .utility)
    private var isPerformingBatchUpdate = false

    private static let backupDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let documentsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.storageURL = documentsDir.appendingPathComponent(Self.dataFileName)
        }

        loadFromDisk()
    }

    // MARK: - Session Management

    @discardableResult
    func startSession(startDate: Date = Date(), tags: [String] = [], notes: String = "") -> SleepSession {
        let session = SleepSession(startDate: startDate, notes: notes, tags: tags)
        performBatchUpdate {
            sessions.insert(session, at: 0)
            sortSessionsDescending()
        }
        return session
    }

    func appendSample(_ sample: HeartRateSample, to sessionID: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        performBatchUpdate {
            sessions[index].samples.append(sample)
        }
    }

    func finishSession(
        id sessionID: UUID,
        endDate: Date = Date(),
        notes: String? = nil,
        morningEnergy: Int? = nil,
        sleepQuality: Int? = nil,
        tags: [String]? = nil
    ) {
        guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        performBatchUpdate {
            sessions[index].endDate = endDate
            if let notes { sessions[index].notes = notes }
            if let morningEnergy { sessions[index].morningEnergy = min(max(morningEnergy, 1), 5) }
            if let sleepQuality { sessions[index].sleepQuality = min(max(sleepQuality, 1), 5) }
            if let tags { sessions[index].tags = tags }
        }
    }

    func updateSession(_ updated: SleepSession) {
        guard let index = sessions.firstIndex(where: { $0.id == updated.id }) else { return }
        performBatchUpdate {
            sessions[index] = updated
            sortSessionsDescending()
        }
    }

    func deleteSession(id sessionID: UUID) {
        performBatchUpdate {
            sessions.removeAll { $0.id == sessionID }
        }
    }

    /// Adds externally imported sleep summaries (source: import) while deduplicating by start timestamp and duration.
    @discardableResult
    func addExternalImportedSessions(_ importedSessions: [SleepSession]) -> (added: Int, skipped: Int) {
        var added = 0
        var skipped = 0

        performBatchUpdate {
            for incoming in importedSessions {
                var normalized = incoming
                normalized.source = .imported

                let duplicateExists = sessions.contains { existing in
                    existing.source == .imported
                        && abs(existing.startDate.timeIntervalSince(normalized.startDate)) < 60
                        && existing.durationMinutes == normalized.durationMinutes
                }

                if duplicateExists {
                    skipped += 1
                } else {
                    sessions.append(normalized)
                    added += 1
                }
            }
            sortSessionsDescending()
        }

        return (added, skipped)
    }

    // MARK: - Backup Export & Import

    /// Generates a temporary Fit3Pulse_Backup_YYYY-MM-DD.json file ready for ShareLink / UIDocumentPicker.
    func exportBackupURL() -> URL? {
        let backup = SleepBackup(
            version: SleepBackup.currentVersion,
            exportedAt: Date(),
            sessions: sessions,
            goal: goal
        )

        do {
            let encoder = makeEncoder(prettyPrinted: true)
            let data = try encoder.encode(backup)
            let dateSuffix = Self.backupDateFormatter.string(from: backup.exportedAt)
            let fileName = "Fit3Pulse_Backup_\(dateSuffix).json"
            let exportURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
            try data.write(to: exportURL, options: [.atomic])
            lastErrorMessage = nil
            return exportURL
        } catch {
            lastErrorMessage = LocalizationManager.shared.t(
                "Failed to prepare export: \(error.localizedDescription)",
                pl: "Nie udało się przygotować eksportu: \(error.localizedDescription)"
            )
            return nil
        }
    }

    /// Imports a JSON backup file (merges by session UUID by default, with optional full overwrite).
    @discardableResult
    func importBackup(from url: URL, overwrite: Bool = false) throws -> BackupImportSummary {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw DataStoreError.unreadableFile
        }

        let backup: SleepBackup
        do {
            backup = try makeDecoder().decode(SleepBackup.self, from: data)
        } catch {
            throw DataStoreError.decodingFailed(error)
        }

        guard backup.version >= 1 && backup.version <= SleepBackup.currentVersion else {
            throw DataStoreError.unsupportedVersion(backup.version)
        }

        var importedCount = 0
        var skippedDuplicateCount = 0

        performBatchUpdate {
            if overwrite {
                var seenIDs = Set<UUID>()
                var deduplicated: [SleepSession] = []
                for session in backup.sessions {
                    if seenIDs.insert(session.id).inserted {
                        deduplicated.append(session)
                    } else {
                        skippedDuplicateCount += 1
                    }
                }
                importedCount = deduplicated.count
                sessions = deduplicated
                goal = backup.goal
            } else {
                let wasEmpty = sessions.isEmpty
                var byID = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })

                for incoming in backup.sessions {
                    if let existing = byID[incoming.id] {
                        let incomingIsMoreComplete = (existing.endDate == nil && incoming.endDate != nil)
                            || incoming.samples.count > existing.samples.count
                        if incomingIsMoreComplete {
                            byID[incoming.id] = incoming
                            importedCount += 1
                        } else {
                            skippedDuplicateCount += 1
                        }
                    } else {
                        byID[incoming.id] = incoming
                        importedCount += 1
                    }
                }

                sessions = Array(byID.values)
                if wasEmpty {
                    goal = backup.goal
                }
            }

            sortSessionsDescending()
        }

        lastErrorMessage = nil
        return BackupImportSummary(
            importedCount: importedCount,
            skippedDuplicateCount: skippedDuplicateCount,
            totalCount: sessions.count,
            didOverwrite: overwrite
        )
    }

    // MARK: - 7-Day and 30-Day Statistics

    var last7DaysStatistics: SleepStatistics {
        statistics(forLastDays: 7)
    }

    var last30DaysStatistics: SleepStatistics {
        statistics(forLastDays: 30)
    }

    func statistics(forLastDays days: Int, referenceDate: Date = Date()) -> SleepStatistics {
        let calendar = Calendar.current
        let cutoffDate = calendar.date(byAdding: .day, value: -days, to: referenceDate) ?? referenceDate

        let windowSessions = sessions.filter { session in
            session.startDate >= cutoffDate && session.startDate <= referenceDate
        }

        let durations = windowSessions.compactMap(\.durationMinutes)
        let avgDuration: Double? = durations.isEmpty
            ? nil
            : Double(durations.reduce(0, +)) / Double(durations.count)

        // Night HR and RHR stats use raw BLE 2A37 sessions only (never mixed with external imports).
        let rawBLESessions = windowSessions.filter(\.isRawBLEMeasurement)
        let allSamples = rawBLESessions.flatMap(\.effectiveSamples)
        let avgNightHR: Double? = allSamples.isEmpty
            ? nil
            : Double(allSamples.reduce(0) { $0 + $1.bpm }) / Double(allSamples.count)

        let lowestRHR: Int? = allSamples.map(\.bpm).min()

        let regularitySD = calculateBedtimeRegularityMinutes(for: windowSessions, calendar: calendar)

        return SleepStatistics(
            periodDays: days,
            sessionCount: windowSessions.count,
            rawBLESessionCount: rawBLESessions.count,
            averageDurationMinutes: avgDuration,
            averageNightHeartRate: avgNightHR,
            lowestRestingHeartRate: lowestRHR,
            bedtimeRegularityMinutes: regularitySD
        )
    }

    // MARK: - Disk Persistence

    private func loadFromDisk() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            return
        }

        do {
            let data = try Data(contentsOf: storageURL)
            let decoded = try makeDecoder().decode(SleepBackup.self, from: data)
            isPerformingBatchUpdate = true
            defer { isPerformingBatchUpdate = false }

            sessions = decoded.sessions
            sortSessionsDescending()
            goal = decoded.goal
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = LocalizationManager.shared.t(
                "Failed to load saved data: \(error.localizedDescription)",
                pl: "Nie udało się odczytać zapisanych danych: \(error.localizedDescription)"
            )
        }
    }

    private func performBatchUpdate(_ updates: () -> Void) {
        isPerformingBatchUpdate = true
        updates()
        isPerformingBatchUpdate = false
        scheduleSave()
    }

    private func scheduleSave() {
        let snapshot = SleepBackup(
            version: SleepBackup.currentVersion,
            exportedAt: Date(),
            sessions: sessions,
            goal: goal
        )

        do {
            let data = try makeEncoder(prettyPrinted: false).encode(snapshot)
            let targetURL = storageURL
            ioQueue.async { [weak self] in
                do {
                    let parent = targetURL.deletingLastPathComponent()
                    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                    try data.write(to: targetURL, options: [.atomic])
                    DispatchQueue.main.async {
                        self?.lastSavedAt = Date()
                        self?.lastErrorMessage = nil
                    }
                } catch {
                    DispatchQueue.main.async {
                        self?.lastErrorMessage = LocalizationManager.shared.t(
                            "Failed to save data: \(error.localizedDescription)",
                            pl: "Błąd zapisu danych: \(error.localizedDescription)"
                        )
                    }
                }
            }
        } catch {
            lastErrorMessage = LocalizationManager.shared.t(
                "Failed to encode data: \(error.localizedDescription)",
                pl: "Błąd serializacji danych: \(error.localizedDescription)"
            )
        }
    }

    private func sortSessionsDescending() {
        sessions.sort { $0.startDate > $1.startDate }
    }

    private func calculateBedtimeRegularityMinutes(for sessions: [SleepSession], calendar: Calendar) -> Double? {
        guard sessions.count >= 2 else { return nil }

        // Anchor clock offsets at noon (12:00) so 23:30 and 00:30 stay adjacent across midnight.
        let noonOffsets: [Double] = sessions.map { session in
            let components = calendar.dateComponents([.hour, .minute], from: session.startDate)
            let minutesFromMidnight = (components.hour ?? 0) * 60 + (components.minute ?? 0)
            let shifted = (minutesFromMidnight - 720 + 1440) % 1440
            return Double(shifted)
        }

        let mean = noonOffsets.reduce(0, +) / Double(noonOffsets.count)
        let variance = noonOffsets.reduce(0) { partial, value in
            let diff = value - mean
            return partial + (diff * diff)
        } / Double(noonOffsets.count)

        return sqrt(variance)
    }

    private func makeEncoder(prettyPrinted: Bool) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if prettyPrinted {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        }
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
