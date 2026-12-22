import Foundation
import SwiftUI

/// Estimated nocturnal heart-rate state derived strictly from 2A37 BPM (not Samsung Health sleep stages).
enum EstimatedNightState: String, CaseIterable, Identifiable {
    case calmSleep = "Calm sleep"
    case elevatedHR = "Elevated HR"
    case awakeLike = "Awake-like"

    var id: String { rawValue }

    var title: String {
        title(for: LocalizationManager.shared.language)
    }

    func title(for language: AppLanguage) -> String {
        switch self {
        case .calmSleep: return LocalizationManager.translate(language: language, en: "Calm sleep", pl: "Spokojny sen")
        case .elevatedHR: return LocalizationManager.translate(language: language, en: "Elevated HR", pl: "Podwyższone tętno")
        case .awakeLike: return LocalizationManager.translate(language: language, en: "Awake-like", pl: "Czuwanie")
        }
    }

    var tint: Color {
        switch self {
        case .calmSleep:
            return .indigo
        case .elevatedHR:
            return .orange
        case .awakeLike:
            return .red
        }
    }
}

/// Single time span of an estimated nocturnal profile.
struct EstimatedNightSegment: Identifiable, Equatable {
    let id = UUID()
    let start: Date
    let end: Date
    let state: EstimatedNightState
    let averageBPM: Int

    var durationMinutes: Int {
        max(1, Int((end.timeIntervalSince(start) / 60.0).rounded()))
    }
}

/// Summary of the estimated nocturnal heart-rate profile.
struct EstimatedNightProfile: Equatable {
    static var honestLabel: String {
        LocalizationManager.shared.t(
            "Estimated from BLE 2A37 heart rate (not Samsung staging)",
            pl: "Szacunek z tętna BLE 2A37 (nie fazy Samsunga)"
        )
    }

    let baselineBPM: Int
    let calmMinutes: Int
    let elevatedMinutes: Int
    let awakeMinutes: Int
    let segments: [EstimatedNightSegment]

    var totalEstimatedMinutes: Int {
        calmMinutes + elevatedMinutes + awakeMinutes
    }
}

/// Recommended bedtime window computed from target goal and recent 7–14 nights.
struct BedtimeRecommendation: Equatable {
    let windowStartFormatted: String
    let windowEndFormatted: String
    let averageDeviationMinutes: Int?
    let analyzedNightsCount: Int
    let guidanceText: String
}

/// Heuristic estimator for nocturnal HR profile and adaptive bedtime window recommendations.
enum SleepStagingEstimator {
    /// Estimates a coarse nocturnal profile strictly from `HeartRateSample` readings in one session.
    static func estimateProfile(for session: SleepSession) -> EstimatedNightProfile? {
        guard session.isRawBLEMeasurement else { return nil }
        let ordered = session.effectiveSamples.sorted { $0.timestamp < $1.timestamp }
        guard ordered.count >= 4 else { return nil }

        let sortedBPMs = ordered.map(\.bpm).sorted()
        let baselineIndex = max(0, min(sortedBPMs.count - 1, (sortedBPMs.count - 1) / 4))
        let baseline = sortedBPMs[baselineIndex]

        func classify(_ bpm: Int) -> EstimatedNightState {
            let delta = bpm - baseline
            if delta <= 5 {
                return .calmSleep
            } else if delta <= 14 {
                return .elevatedHR
            } else {
                return .awakeLike
            }
        }

        var segments: [EstimatedNightSegment] = []
        var currentState = classify(ordered[0].bpm)
        var segmentStart = ordered[0].timestamp
        var segmentBPMs = [ordered[0].bpm]

        for index in 1..<ordered.count {
            let sample = ordered[index]
            let nextState = classify(sample.bpm)

            if nextState == currentState {
                segmentBPMs.append(sample.bpm)
            } else {
                let avg = Int((Double(segmentBPMs.reduce(0, +)) / Double(segmentBPMs.count)).rounded())
                segments.append(
                    EstimatedNightSegment(
                        start: segmentStart,
                        end: sample.timestamp,
                        state: currentState,
                        averageBPM: avg
                    )
                )
                currentState = nextState
                segmentStart = sample.timestamp
                segmentBPMs = [sample.bpm]
            }
        }

        let lastTimestamp = session.endDate ?? ordered.last!.timestamp
        let finalEnd = max(lastTimestamp, segmentStart.addingTimeInterval(60))
        let finalAvg = Int((Double(segmentBPMs.reduce(0, +)) / Double(segmentBPMs.count)).rounded())
        segments.append(
            EstimatedNightSegment(
                start: segmentStart,
                end: finalEnd,
                state: currentState,
                averageBPM: finalAvg
            )
        )

        var calmSeconds: TimeInterval = 0
        var elevatedSeconds: TimeInterval = 0
        var awakeSeconds: TimeInterval = 0

        for segment in segments {
            let span = max(0, segment.end.timeIntervalSince(segment.start))
            switch segment.state {
            case .calmSleep:
                calmSeconds += span
            case .elevatedHR:
                elevatedSeconds += span
            case .awakeLike:
                awakeSeconds += span
            }
        }

        return EstimatedNightProfile(
            baselineBPM: baseline,
            calmMinutes: Int((calmSeconds / 60.0).rounded()),
            elevatedMinutes: Int((elevatedSeconds / 60.0).rounded()),
            awakeMinutes: Int((awakeSeconds / 60.0).rounded()),
            segments: segments
        )
    }

    /// Calculates a recommended bedtime window based on the sleep goal and the last 7–14 nights.
    static func recommendBedtimeWindow(
        goal: SleepGoal,
        sessions: [SleepSession],
        language: AppLanguage = LocalizationManager.shared.language,
        referenceDate: Date = Date()
    ) -> BedtimeRecommendation {
        let calendar = Calendar.current
        let cutoff14 = calendar.date(byAdding: .day, value: -14, to: referenceDate) ?? referenceDate
        let recent = sessions
            .filter { $0.endDate != nil && $0.startDate >= cutoff14 && $0.startDate <= referenceDate }
            .sorted { $0.startDate > $1.startDate }

        let targetNoonOffset = (goal.targetBedtimeHour * 60 + goal.targetBedtimeMinute - 720 + 1440) % 1440

        guard !recent.isEmpty else {
            let startMin = wrapMinutes(goal.targetBedtimeHour * 60 + goal.targetBedtimeMinute - 15)
            let endMin = wrapMinutes(goal.targetBedtimeHour * 60 + goal.targetBedtimeMinute + 15)
            return BedtimeRecommendation(
                windowStartFormatted: formatHourMinute(startMin),
                windowEndFormatted: formatHourMinute(endMin),
                averageDeviationMinutes: nil,
                analyzedNightsCount: 0,
                guidanceText: LocalizationManager.translate(
                    language: language,
                    en: "No recent nights recorded yet — aim for a ±15 min window around your target bedtime (\(goal.formattedBedtime)).",
                    pl: "Brak ostatnich nocy do kalibracji — celuj w okno ±15 min wokół wybranej godziny \(goal.formattedBedtime)."
                )
            )
        }

        // Prefer the last 7 days when at least 4 nights exist; otherwise widen to 14 days.
        let cutoff7 = calendar.date(byAdding: .day, value: -7, to: referenceDate) ?? referenceDate
        let last7 = recent.filter { $0.startDate >= cutoff7 }
        let sampleSet = last7.count >= 4 ? last7 : recent

        let deviations: [Double] = sampleSet.map { session in
            let comp = calendar.dateComponents([.hour, .minute], from: session.startDate)
            let actualNoonOffset = ((comp.hour ?? 0) * 60 + (comp.minute ?? 0) - 720 + 1440) % 1440
            return Double(actualNoonOffset - targetNoonOffset)
        }

        let meanDeviation = deviations.reduce(0, +) / Double(deviations.count)
        let roundedDeviation = Int(meanDeviation.rounded())

        // Shift gradually toward the goal rather than suggesting an abrupt schedule jump.
        let recommendedCenterOffsetFromGoal: Int
        if abs(roundedDeviation) <= 15 {
            recommendedCenterOffsetFromGoal = 0
        } else {
            let stepTowardGoal = Int((Double(roundedDeviation) * 0.5).rounded())
            recommendedCenterOffsetFromGoal = max(-45, min(45, stepTowardGoal))
        }

        let goalMinutesOfDay = goal.targetBedtimeHour * 60 + goal.targetBedtimeMinute
        let recommendedCenter = wrapMinutes(goalMinutesOfDay + recommendedCenterOffsetFromGoal)
        let windowStart = wrapMinutes(recommendedCenter - 15)
        let windowEnd = wrapMinutes(recommendedCenter + 15)

        let guidance: String
        if abs(roundedDeviation) <= 15 {
            guidance = LocalizationManager.translate(
                language: language,
                en: "Average bedtime deviation across \(sampleSet.count) nights is \(signedMinutes(roundedDeviation)) — consistent alignment with your goal.",
                pl: "Średnie odchylenie z \(sampleSet.count) nocy wynosi \(signedMinutes(roundedDeviation)) — utrzymujesz dobrą regularność blisko celu."
            )
        } else if roundedDeviation > 0 {
            guidance = LocalizationManager.translate(
                language: language,
                en: "You fall asleep \(roundedDeviation) min later than target on average (\(sampleSet.count) nights). Stepping back gradually helps return to \(goal.formattedBedtime).",
                pl: "Zasypiasz średnio \(roundedDeviation) min po celu (\(sampleSet.count) nocy). Stopniowe okno pomoże wrócić do \(goal.formattedBedtime)."
            )
        } else {
            guidance = LocalizationManager.translate(
                language: language,
                en: "You fall asleep \(abs(roundedDeviation)) min earlier than target on average (\(sampleSet.count) nights). Keep your bedtime steady within this window.",
                pl: "Zasypiasz średnio \(abs(roundedDeviation)) min przed celem (\(sampleSet.count) nocy). Utrzymuj stabilny rytm w zalecanym oknie."
            )
        }

        return BedtimeRecommendation(
            windowStartFormatted: formatHourMinute(windowStart),
            windowEndFormatted: formatHourMinute(windowEnd),
            averageDeviationMinutes: roundedDeviation,
            analyzedNightsCount: sampleSet.count,
            guidanceText: guidance
        )
    }

    private static func wrapMinutes(_ minutes: Int) -> Int {
        ((minutes % 1440) + 1440) % 1440
    }

    private static func formatHourMinute(_ minutesOfDay: Int) -> String {
        String(format: "%02d:%02d", minutesOfDay / 60, minutesOfDay % 60)
    }

    private static func signedMinutes(_ value: Int) -> String {
        value > 0 ? "+\(value) min" : "\(value) min"
    }
}
