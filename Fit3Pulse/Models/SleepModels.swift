import Foundation

/// Origin of a sleep session (keeps raw BLE 2A37 telemetry separate from external imports).
enum SleepSessionSource: String, Codable, Equatable {
    case ble2A37 = "ble_2a37"
    case imported = "import"

    var badgeLabel: String {
        badgeLabel(for: LocalizationManager.shared.language)
    }

    func badgeLabel(for language: AppLanguage) -> String {
        switch self {
        case .ble2A37:
            return "Galaxy Fit3 (2A37)"
        case .imported:
            return LocalizationManager.translate(language: language, en: "Source: Import", pl: "źródło: import")
        }
    }
}

/// Optional stage durations imported from an external summary (JSON/CSV).
struct ImportedStageMinutes: Codable, Equatable {
    var deepMinutes: Int?
    var lightMinutes: Int?
    var remMinutes: Int?
    var awakeMinutes: Int?

    var hasAnyValue: Bool {
        deepMinutes != nil || lightMinutes != nil || remMinutes != nil || awakeMinutes != nil
    }
}

/// Single heart rate sample recorded during sleep.
struct HeartRateSample: Codable, Identifiable, Equatable {
    let timestamp: Date
    let bpm: Int
    let sensorContact: Bool

    var id: TimeInterval {
        timestamp.timeIntervalSince1970
    }
}

/// Single sleep session with heart rate samples and morning check-in ratings.
struct SleepSession: Codable, Identifiable, Equatable {
    static let presetTags: [String] = [
        "Late Caffeine",
        "Screen Before Bed",
        "Alcohol",
        "Workout",
        "Stress",
        "Cool Room"
    ]

    static func localizedPresetTags(for language: AppLanguage) -> [String] {
        switch language {
        case .english:
            return presetTags
        case .polish:
            return [
                "Kofeina",
                "Ekran przed snem",
                "Alkohol",
                "Trening",
                "Stres",
                "Chłodny pokój"
            ]
        }
    }

    let id: UUID
    var startDate: Date
    var endDate: Date?
    var samples: [HeartRateSample]
    var notes: String
    var morningEnergy: Int?
    var sleepQuality: Int?
    var tags: [String]
    var source: SleepSessionSource
    var importedStages: ImportedStageMinutes?

    enum CodingKeys: String, CodingKey {
        case id
        case startDate
        case endDate
        case samples
        case notes
        case morningEnergy
        case sleepQuality
        case tags
        case source
        case importedStages
    }

    init(
        id: UUID = UUID(),
        startDate: Date = Date(),
        endDate: Date? = nil,
        samples: [HeartRateSample] = [],
        notes: String = "",
        morningEnergy: Int? = nil,
        sleepQuality: Int? = nil,
        tags: [String] = [],
        source: SleepSessionSource = .ble2A37,
        importedStages: ImportedStageMinutes? = nil
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.samples = samples
        self.notes = notes
        self.morningEnergy = Self.clampedRating(morningEnergy)
        self.sleepQuality = Self.clampedRating(sleepQuality)
        self.tags = tags
        self.source = source
        self.importedStages = importedStages
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        startDate = try container.decode(Date.self, forKey: .startDate)
        endDate = try container.decodeIfPresent(Date.self, forKey: .endDate)
        samples = try container.decodeIfPresent([HeartRateSample].self, forKey: .samples) ?? []
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        morningEnergy = Self.clampedRating(try container.decodeIfPresent(Int.self, forKey: .morningEnergy))
        sleepQuality = Self.clampedRating(try container.decodeIfPresent(Int.self, forKey: .sleepQuality))
        tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        source = try container.decodeIfPresent(SleepSessionSource.self, forKey: .source) ?? .ble2A37
        importedStages = try container.decodeIfPresent(ImportedStageMinutes.self, forKey: .importedStages)
    }

    var isRawBLEMeasurement: Bool {
        source == .ble2A37
    }

    /// Completed session duration in seconds.
    var duration: TimeInterval? {
        guard let endDate else { return nil }
        let interval = endDate.timeIntervalSince(startDate)
        return interval > 0 ? interval : nil
    }

    /// Completed session duration in minutes.
    var durationMinutes: Int? {
        guard let duration else { return nil }
        return Int((duration / 60.0).rounded())
    }

    /// Samples preferring readings with confirmed skin contact (raw BLE 2A37 only).
    var effectiveSamples: [HeartRateSample] {
        guard isRawBLEMeasurement else { return [] }
        let valid = samples.filter { $0.bpm > 0 }
        let contacted = valid.filter(\.sensorContact)
        return contacted.isEmpty ? valid : contacted
    }

    /// Average heart rate during the session.
    var averageBPM: Double? {
        let sourceSamples = effectiveSamples
        guard !sourceSamples.isEmpty else { return nil }
        let sum = sourceSamples.reduce(0) { $0 + $1.bpm }
        return Double(sum) / Double(sourceSamples.count)
    }

    /// Lowest heart rate during the session.
    var minBPM: Int? {
        effectiveSamples.map(\.bpm).min()
    }

    /// Highest heart rate during the session.
    var maxBPM: Int? {
        effectiveSamples.map(\.bpm).max()
    }

    private static func clampedRating(_ value: Int?) -> Int? {
        guard let value else { return nil }
        return min(max(value, 1), 5)
    }
}

/// Configurable sleep and evening habit targets.
struct SleepGoal: Codable, Equatable {
    var targetBedtimeHour: Int
    var targetBedtimeMinute: Int
    var targetDurationMinutes: Int
    var caffeineCutoffHoursBeforeBed: Int

    static let `default` = SleepGoal(
        targetBedtimeHour: 23,
        targetBedtimeMinute: 0,
        targetDurationMinutes: 480,
        caffeineCutoffHoursBeforeBed: 8
    )

    var formattedBedtime: String {
        String(format: "%02d:%02d", targetBedtimeHour, targetBedtimeMinute)
    }
}

/// Full JSON backup payload for export and restore.
struct SleepBackup: Codable, Identifiable, Equatable {
    static let currentVersion = 1

    let version: Int
    let exportedAt: Date
    let sessions: [SleepSession]
    let goal: SleepGoal

    var id: Date {
        exportedAt
    }
}

/// Aggregated sleep statistics for a rolling window (e.g., 7, 30, or 90 days).
struct SleepStatistics: Equatable {
    let periodDays: Int
    let sessionCount: Int
    let rawBLESessionCount: Int
    let averageDurationMinutes: Double?
    let averageNightHeartRate: Double?
    let lowestRestingHeartRate: Int?
    let bedtimeRegularityMinutes: Double?
}
