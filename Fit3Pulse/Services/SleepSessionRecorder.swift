import Combine
import Foundation
import UIKit

/// Coordinates the live heart rate chart buffer and throttled overnight sleep session recording.
final class SleepSessionRecorder: ObservableObject {
    /// Maximum rolling window for the live pulse chart (5 minutes).
    private static let liveChartWindowSeconds: TimeInterval = 300
    /// Sampling interval for persisted sleep samples in seconds (keeps JSON backups compact).
    private static let sleepSampleIntervalSeconds: TimeInterval = 10
    private static let keepAwakeKey = "fit3pulse.keepScreenAwakeDuringSleep"

    @Published private(set) var liveChartSamples: [HeartRateSample] = []
    @Published private(set) var activeSessionID: UUID?
    @Published var pendingMorningReviewSession: SleepSession?

    @Published var keepScreenAwakeDuringSleep: Bool {
        didSet {
            UserDefaults.standard.set(keepScreenAwakeDuringSleep, forKey: Self.keepAwakeKey)
            updateIdleTimerState()
        }
    }

    private let dataStore: DataStore
    private var cancellables = Set<AnyCancellable>()
    private var lastSavedSleepSampleDate: Date?

    init(bleManager: BLEManager, dataStore: DataStore) {
        self.dataStore = dataStore
        if UserDefaults.standard.object(forKey: Self.keepAwakeKey) == nil {
            self.keepScreenAwakeDuringSleep = true
        } else {
            self.keepScreenAwakeDuringSleep = UserDefaults.standard.bool(forKey: Self.keepAwakeKey)
        }

        // Resume an unfinished session if the app was closed overnight.
        if let unfinished = dataStore.sessions.first(where: { $0.endDate == nil }) {
            self.activeSessionID = unfinished.id
            self.lastSavedSleepSampleDate = unfinished.samples.last?.timestamp
        }

        bleManager.onHeartRateUpdate
            .receive(on: DispatchQueue.main)
            .sink { [weak self] sample in
                self?.handleIncomingSample(sample)
            }
            .store(in: &cancellables)

        updateIdleTimerState()
    }

    var activeSession: SleepSession? {
        guard let activeSessionID else { return nil }
        return dataStore.sessions.first(where: { $0.id == activeSessionID })
    }

    var isRecordingSleep: Bool {
        activeSession != nil
    }

    func startSleepSession() {
        guard activeSessionID == nil else { return }
        let session = dataStore.startSession(startDate: Date())
        activeSessionID = session.id
        lastSavedSleepSampleDate = nil
        updateIdleTimerState()
    }

    func endSleepSession() {
        guard let sessionID = activeSessionID else { return }
        let finishedAt = Date()
        dataStore.finishSession(id: sessionID, endDate: finishedAt)

        activeSessionID = nil
        lastSavedSleepSampleDate = nil
        updateIdleTimerState()

        if let finishedSession = dataStore.sessions.first(where: { $0.id == sessionID }) {
            pendingMorningReviewSession = finishedSession
        }
    }

    func saveMorningReview(
        sessionID: UUID,
        sleepQuality: Int?,
        morningEnergy: Int?,
        tags: [String],
        notes: String
    ) {
        guard var session = dataStore.sessions.first(where: { $0.id == sessionID }) else { return }
        session.sleepQuality = sleepQuality
        session.morningEnergy = morningEnergy
        session.tags = tags
        session.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        dataStore.updateSession(session)
        pendingMorningReviewSession = nil
    }

    func dismissMorningReview() {
        pendingMorningReviewSession = nil
    }

    // MARK: - Private

    private func handleIncomingSample(_ sample: HeartRateSample) {
        appendLiveChartSample(sample)

        guard let sessionID = activeSessionID else { return }
        let shouldPersistSample: Bool
        if let lastSavedSleepSampleDate {
            shouldPersistSample = sample.timestamp.timeIntervalSince(lastSavedSleepSampleDate) >= Self.sleepSampleIntervalSeconds
        } else {
            shouldPersistSample = true
        }

        if shouldPersistSample {
            dataStore.appendSample(sample, to: sessionID)
            lastSavedSleepSampleDate = sample.timestamp
        }
    }

    private func appendLiveChartSample(_ sample: HeartRateSample) {
        liveChartSamples.append(sample)
        let cutoff = sample.timestamp.addingTimeInterval(-Self.liveChartWindowSeconds)
        liveChartSamples.removeAll { $0.timestamp < cutoff }
        if liveChartSamples.count > 300 {
            liveChartSamples.removeFirst(liveChartSamples.count - 300)
        }
    }

    private func updateIdleTimerState() {
        UIApplication.shared.isIdleTimerDisabled = isRecordingSleep && keepScreenAwakeDuringSleep
    }
}
