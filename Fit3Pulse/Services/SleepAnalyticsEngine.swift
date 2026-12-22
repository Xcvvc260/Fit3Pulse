import Foundation
import SwiftUI

/// Heuristic sleep stage derived strictly from BLE 2A37 heart rate & skin-contact telemetry.
enum EstimatedSleepStage: String, Codable, CaseIterable, Identifiable, Hashable, CodingKeyRepresentable {
    case awake
    case light
    case deep
    case rem

    var id: String { rawValue }

    var title: String {
        title(for: LocalizationManager.shared.language)
    }

    func title(for language: AppLanguage) -> String {
        switch self {
        case .awake: return LocalizationManager.translate(language: language, en: "Awake", pl: "Czuwanie")
        case .light: return LocalizationManager.translate(language: language, en: "Light", pl: "Sen płytki")
        case .deep: return LocalizationManager.translate(language: language, en: "Deep", pl: "Sen głęboki")
        case .rem: return "REM"
        }
    }

    var estimatedBadgeTitle: String {
        estimatedBadgeTitle(for: LocalizationManager.shared.language)
    }

    func estimatedBadgeTitle(for language: AppLanguage) -> String {
        let suffix = LocalizationManager.translate(language: language, en: "HR estimate", pl: "szacunek z tętna")
        return "\(title(for: language)) (\(suffix))"
    }

    var tint: Color {
        switch self {
        case .awake: return .red
        case .rem: return .cyan
        case .light: return .blue
        case .deep: return .indigo
        }
    }

    /// Vertical order on the hypnogram (Awake at top, Deep at bottom).
    var chartOrder: Int {
        switch self {
        case .awake: return 3
        case .rem: return 2
        case .light: return 1
        case .deep: return 0
        }
    }
}

/// Smoothed contiguous time interval for a single estimated sleep stage.
struct SleepStageSegment: Codable, Identifiable, Equatable {
    let startDate: Date
    let endDate: Date
    let stage: EstimatedSleepStage

    var id: TimeInterval {
        startDate.timeIntervalSince1970
    }

    var durationMinutes: Int {
        max(1, Int((endDate.timeIntervalSince(startDate) / 60.0).rounded()))
    }
}

/// Hourly heart rate, SD variability, dominant estimated stage, and awakening-peak summary.
struct HourlySleepBreakdown: Codable, Identifiable, Equatable {
    let hourStart: Date
    let averageBPM: Double
    let minBPM: Int
    let maxBPM: Int
    let sdBPM: Double
    let dominantStage: EstimatedSleepStage
    let stagePercentages: [EstimatedSleepStage: Double]
    let awakeningPeaksCount: Int

    var id: TimeInterval {
        hourStart.timeIntervalSince1970
    }

    func percentage(for stage: EstimatedSleepStage) -> Double {
        stagePercentages[stage] ?? 0
    }
}

/// Total duration and percentage summary for a single estimated stage.
struct SleepStageSummary: Codable, Identifiable, Equatable {
    let stage: EstimatedSleepStage
    let minutes: Int
    let percentage: Double

    var id: String { stage.rawValue }
}

/// Individual component of the 0–100 Sleep Score breakdown.
struct SleepScoreComponent: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let score: Int
    let maxScore: Int
    let detail: String
}

/// Breakdown of the 0–100 Sleep Score across 5 weighted components.
struct SleepScoreBreakdown: Codable, Equatable {
    let totalScore: Int
    let durationComponent: SleepScoreComponent
    let continuityComponent: SleepScoreComponent
    let cardiacRecoveryComponent: SleepScoreComponent
    let deepStabilityComponent: SleepScoreComponent
    let regularityComponent: SleepScoreComponent

    var components: [SleepScoreComponent] {
        [
            durationComponent,
            continuityComponent,
            cardiacRecoveryComponent,
            deepStabilityComponent,
            regularityComponent
        ]
    }
}

/// Complete heuristic sleep analysis report generated from local 2A37 samples.
struct SleepAnalysisReport: Codable, Equatable {
    static var honestDisclaimer: String {
        honestDisclaimer(for: LocalizationManager.shared.language)
    }

    static func honestDisclaimer(for language: AppLanguage) -> String {
        LocalizationManager.translate(
            language: language,
            en: "Heuristic estimate from BLE 2A37 HR + skin contact only (not Samsung Health staging, EEG/PSG, or HRV/RR)",
            pl: "Szacunek z tętna BLE 2A37 i kontaktu ze skórą (nie fazy Samsung Health, EEG/PSG ani HRV/RR)"
        )
    }

    let sessionID: UUID
    let score: SleepScoreBreakdown
    let verdict: String
    let disclaimer: String
    let totalMinutes: Int
    let estimatedRHR: Int?
    let averageBPM: Double?
    let nadirBPM: Int?
    let nadirDate: Date?
    let nadirInFirstHalf: Bool
    let sleepEfficiency: Double
    let stageSummaries: [SleepStageSummary]
    let segments: [SleepStageSegment]
    let hourly: [HourlySleepBreakdown]
    let insights: [String]

    var hasSufficientData: Bool {
        !segments.isEmpty
    }

    func summary(for stage: EstimatedSleepStage) -> SleepStageSummary {
        stageSummaries.first(where: { $0.stage == stage })
            ?? SleepStageSummary(stage: stage, minutes: 0, percentage: 0)
    }
}

/// Heuristic sleep analytics engine operating strictly on local 2A37 HeartRateSample telemetry.
final class SleepAnalyticsEngine {
    init() {}

    /// Computes a rolling 7-day baseline RHR (mean of session 5th-percentile values from raw 2A37 sessions).
    func baseline7dRHR(
        from sessions: [SleepSession],
        excluding excludedSessionID: UUID? = nil,
        referenceDate: Date = Date()
    ) -> Double? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: referenceDate) ?? referenceDate
        let rawRHRs = sessions.compactMap { session -> Double? in
            guard session.isRawBLEMeasurement,
                  session.id != excludedSessionID,
                  session.startDate >= cutoff,
                  session.startDate <= referenceDate else {
                return nil
            }
            let validBPMs = session.effectiveSamples.map(\.bpm)
            guard let p5 = percentile5(of: validBPMs) else { return nil }
            return Double(p5)
        }

        guard !rawRHRs.isEmpty else { return nil }
        return rawRHRs.reduce(0, +) / Double(rawRHRs.count)
    }

    /// Analyzes a single sleep session and produces a 0–100 score, smoothed segments, hourly breakdown, and insights.
    func analyze(
        session: SleepSession,
        goal: SleepGoal,
        baseline7dRHR: Double?,
        language: AppLanguage = LocalizationManager.shared.language
    ) -> SleepAnalysisReport {
        let sortedSamples = session.samples.sorted { $0.timestamp < $1.timestamp }
        let start = session.startDate
        let end = session.endDate ?? sortedSamples.last?.timestamp ?? start
        let totalSeconds = max(0, end.timeIntervalSince(start))
        let totalMinutes = max(0, Int((totalSeconds / 60.0).rounded()))

        guard session.isRawBLEMeasurement, !sortedSamples.isEmpty, totalMinutes >= 1 else {
            return emptyReport(session: session, goal: goal, baseline7dRHR: baseline7dRHR, totalMinutes: totalMinutes, language: language)
        }

        // Compute session RHR as the 5th percentile of on-skin samples (fallback to all bpm > 0 if contact flag unsupported).
        let onSkinValid = sortedSamples.filter { $0.sensorContact && $0.bpm > 0 }
        let fallbackValid = sortedSamples.filter { $0.bpm > 0 }
        let validSamples = onSkinValid.isEmpty ? fallbackValid : onSkinValid

        guard let rhr = percentile5(of: validSamples.map(\.bpm)), rhr > 0 else {
            return emptyReport(session: session, goal: goal, baseline7dRHR: baseline7dRHR, totalMinutes: totalMinutes, language: language)
        }

        let avgBPM = Double(validSamples.reduce(0) { $0 + $1.bpm }) / Double(validSamples.count)
        let nadirSample = validSamples.min { $0.bpm < $1.bpm }
        let midpoint = start.addingTimeInterval(totalSeconds / 2.0)
        let nadirInFirstHalf = nadirSample.map { $0.timestamp <= midpoint } ?? false

        // 1. Build 1-minute epochs and classify via a 5-minute sliding window.
        let epochCount = max(1, Int(ceil(totalSeconds / 60.0)))
        var rawEpochs: [MinuteEpoch] = []
        rawEpochs.reserveCapacity(epochCount)

        let hasAnyContactFlag = sortedSamples.contains(where: \.sensorContact)

        for index in 0..<epochCount {
            let epochStart = start.addingTimeInterval(TimeInterval(index * 60))
            let epochEnd = min(end, epochStart.addingTimeInterval(60))

            let currentSamples = sortedSamples.filter {
                $0.timestamp >= epochStart && $0.timestamp < epochEnd
            }

            // 5-minute sliding window centered on the current epoch: [t - 2 min, t + 3 min).
            let windowStart = epochStart.addingTimeInterval(-120)
            let windowEnd = epochStart.addingTimeInterval(180)
            let windowValidSamples = sortedSamples.filter {
                $0.timestamp >= windowStart && $0.timestamp < windowEnd && $0.bpm > 0 && (!hasAnyContactFlag || $0.sensorContact)
            }

            let epochValid = currentSamples.filter { $0.bpm > 0 }
            let contactLostInMinute: Bool
            if currentSamples.isEmpty {
                let nearestDistance = sortedSamples.map { abs($0.timestamp.timeIntervalSince(epochStart)) }.min() ?? .infinity
                contactLostInMinute = nearestDistance > 90
            } else if hasAnyContactFlag {
                let noContactCount = currentSamples.filter { !$0.sensorContact }.count
                contactLostInMinute = noContactCount > currentSamples.count / 2
            } else {
                contactLostInMinute = false
            }

            let stage: EstimatedSleepStage
            if contactLostInMinute || windowValidSamples.isEmpty {
                stage = .awake
            } else {
                let windowBPMs = windowValidSamples.map(\.bpm)
                let windowMean = Double(windowBPMs.reduce(0, +)) / Double(windowBPMs.count)
                let windowSD = standardDeviation(of: windowBPMs)
                stage = classifyStage(meanBPM: windowMean, sdBPM: windowSD, rhr: Double(rhr))
            }

            rawEpochs.append(
                MinuteEpoch(
                    index: index,
                    start: epochStart,
                    end: max(epochStart.addingTimeInterval(60), epochEnd),
                    stage: stage,
                    bpmValues: epochValid.map(\.bpm),
                    contactLost: contactLostInMinute
                )
            )
        }

        // 2. Smooth stages: remove single 1-minute artifacts, then apply 5-minute modal/median smoothing.
        let smoothedStages = smoothStages(rawEpochs)
        var epochs = rawEpochs
        for i in epochs.indices {
            epochs[i].stage = smoothedStages[i]
        }

        // 3. Merge consecutive epochs into SleepStageSegment intervals.
        let segments = buildSegments(from: epochs, finalEnd: end)

        // 4. Compute stage totals and estimated sleep efficiency (SE).
        let stageCounts = Dictionary(grouping: epochs, by: \.stage).mapValues(\.count)
        let totalEpochCount = max(1, epochs.count)
        let awakeMinutes = stageCounts[.awake] ?? 0
        let sleepEfficiency = Double(max(0, totalEpochCount - awakeMinutes)) / Double(totalEpochCount)

        let stageSummaries: [SleepStageSummary] = EstimatedSleepStage.allCases.map { stage in
            let mins = stageCounts[stage] ?? 0
            let pct = (Double(mins) / Double(totalEpochCount)) * 100.0
            return SleepStageSummary(stage: stage, minutes: mins, percentage: pct)
        }

        // 5. Hourly breakdown.
        let hourly = buildHourlyBreakdown(from: epochs, start: start)

        // 6. Sleep Score (0–100 across 5 components).
        let deepShare = Double(stageCounts[.deep] ?? 0) / Double(totalEpochCount)
        let score = computeScore(
            session: session,
            totalMinutes: totalMinutes,
            sleepEfficiency: sleepEfficiency,
            sessionRHR: rhr,
            averageBPM: avgBPM,
            baseline7dRHR: baseline7dRHR,
            nadirInFirstHalf: nadirInFirstHalf,
            deepShare: deepShare,
            goal: goal,
            language: language
        )

        let verdict = verdictLabel(for: score.totalScore, language: language)
        let insights = buildInsights(
            epochs: epochs,
            hourly: hourly,
            rhr: rhr,
            averageBPM: avgBPM,
            baseline7dRHR: baseline7dRHR,
            nadirSample: nadirSample,
            nadirInFirstHalf: nadirInFirstHalf,
            sleepEfficiency: sleepEfficiency,
            deepShare: deepShare,
            language: language
        )

        return SleepAnalysisReport(
            sessionID: session.id,
            score: score,
            verdict: verdict,
            disclaimer: SleepAnalysisReport.honestDisclaimer(for: language),
            totalMinutes: totalMinutes,
            estimatedRHR: rhr,
            averageBPM: avgBPM,
            nadirBPM: nadirSample?.bpm,
            nadirDate: nadirSample?.timestamp,
            nadirInFirstHalf: nadirInFirstHalf,
            sleepEfficiency: sleepEfficiency,
            stageSummaries: stageSummaries,
            segments: segments,
            hourly: hourly,
            insights: insights
        )
    }

    // MARK: - Private Classification & Smoothing

    private struct MinuteEpoch {
        let index: Int
        let start: Date
        let end: Date
        var stage: EstimatedSleepStage
        let bpmValues: [Int]
        let contactLost: Bool
    }

    private func classifyStage(meanBPM: Double, sdBPM: Double, rhr: Double) -> EstimatedSleepStage {
        if meanBPM > rhr * 1.22 && sdBPM > 4.5 {
            return .awake
        }
        if meanBPM <= rhr * 1.10 && sdBPM <= 2.8 {
            return .deep
        }
        if meanBPM >= rhr * 1.05 && meanBPM <= rhr * 1.22 && sdBPM >= 3.8 {
            return .rem
        }
        return .light
    }

    private func smoothStages(_ epochs: [MinuteEpoch]) -> [EstimatedSleepStage] {
        guard epochs.count >= 3 else { return epochs.map(\.stage) }

        // Pass 1: eliminate isolated 1-minute artifacts (A -> B -> A => A -> A -> A).
        var stagePass1 = epochs.map(\.stage)
        for i in 1..<(epochs.count - 1) {
            if !epochs[i].contactLost,
               stagePass1[i - 1] == stagePass1[i + 1],
               stagePass1[i] != stagePass1[i - 1] {
                stagePass1[i] = stagePass1[i - 1]
            }
        }

        // Pass 2: 5-minute rolling modal/median smoothing while preserving true contact loss.
        var stagePass2 = stagePass1
        for i in epochs.indices {
            if epochs[i].contactLost {
                stagePass2[i] = .awake
                continue
            }

            let lo = max(0, i - 2)
            let hi = min(epochs.count - 1, i + 2)
            let window = Array(stagePass1[lo...hi])
            stagePass2[i] = modalOrMedianStage(in: window, fallback: stagePass1[i])
        }

        return stagePass2
    }

    private func modalOrMedianStage(in window: [EstimatedSleepStage], fallback: EstimatedSleepStage) -> EstimatedSleepStage {
        var counts: [EstimatedSleepStage: Int] = [:]
        for stage in window {
            counts[stage, default: 0] += 1
        }
        let maxCount = counts.values.max() ?? 0
        let leaders = counts.filter { $0.value == maxCount }.map(\.key)
        if leaders.count == 1, let winner = leaders.first {
            return winner
        }
        if leaders.contains(fallback) {
            return fallback
        }
        let sorted = window.sorted { $0.chartOrder < $1.chartOrder }
        return sorted[sorted.count / 2]
    }

    private func buildSegments(from epochs: [MinuteEpoch], finalEnd: Date) -> [SleepStageSegment] {
        guard let first = epochs.first else { return [] }
        var segments: [SleepStageSegment] = []
        var currentStage = first.stage
        var currentStart = first.start

        for i in 1..<epochs.count {
            let epoch = epochs[i]
            if epoch.stage != currentStage {
                segments.append(
                    SleepStageSegment(
                        startDate: currentStart,
                        endDate: epoch.start,
                        stage: currentStage
                    )
                )
                currentStage = epoch.stage
                currentStart = epoch.start
            }
        }

        let segmentEnd = max(finalEnd, currentStart.addingTimeInterval(60))
        segments.append(
            SleepStageSegment(
                startDate: currentStart,
                endDate: segmentEnd,
                stage: currentStage
            )
        )
        return segments
    }

    private func buildHourlyBreakdown(from epochs: [MinuteEpoch], start: Date) -> [HourlySleepBreakdown] {
        let totalHours = max(1, Int(ceil(Double(epochs.count) / 60.0)))
        var result: [HourlySleepBreakdown] = []

        for hourIndex in 0..<totalHours {
            let lo = hourIndex * 60
            let hi = min(epochs.count, lo + 60)
            guard lo < hi else { continue }

            let slice = Array(epochs[lo..<hi])
            let hourStart = start.addingTimeInterval(TimeInterval(hourIndex * 3600))
            let bpms = slice.flatMap(\.bpmValues)

            let avgBPM: Double = bpms.isEmpty ? 0 : Double(bpms.reduce(0, +)) / Double(bpms.count)
            let minBPM = bpms.min() ?? 0
            let maxBPM = bpms.max() ?? 0
            let sdBPM = standardDeviation(of: bpms)

            var counts: [EstimatedSleepStage: Int] = [:]
            var awakeningPeaks = 0
            var previousStage: EstimatedSleepStage?

            for epoch in slice {
                counts[epoch.stage, default: 0] += 1
                if epoch.stage == .awake && previousStage != .awake {
                    awakeningPeaks += 1
                }
                previousStage = epoch.stage
            }

            let dominant = counts.max(by: { $0.value < $1.value })?.key ?? .light
            let sliceTotal = Double(max(1, slice.count))
            var percentages: [EstimatedSleepStage: Double] = [:]
            for stage in EstimatedSleepStage.allCases {
                percentages[stage] = (Double(counts[stage] ?? 0) / sliceTotal) * 100.0
            }

            result.append(
                HourlySleepBreakdown(
                    hourStart: hourStart,
                    averageBPM: avgBPM,
                    minBPM: minBPM,
                    maxBPM: maxBPM,
                    sdBPM: sdBPM,
                    dominantStage: dominant,
                    stagePercentages: percentages,
                    awakeningPeaksCount: awakeningPeaks
                )
            )
        }

        return result
    }

    // MARK: - 0–100 Sleep Score

    private func computeScore(
        session: SleepSession,
        totalMinutes: Int,
        sleepEfficiency: Double,
        sessionRHR: Int,
        averageBPM: Double,
        baseline7dRHR: Double?,
        nadirInFirstHalf: Bool,
        deepShare: Double,
        goal: SleepGoal,
        language: AppLanguage
    ) -> SleepScoreBreakdown {
        let tr = { (en: String, pl: String) in LocalizationManager.translate(language: language, en: en, pl: pl) }

        // 1. Duration vs SleepGoal (35 pts)
        let targetMinutes = max(1, goal.targetDurationMinutes)
        let durationRatio = Double(totalMinutes) / Double(targetMinutes)
        let durationScore = min(35, max(0, Int((35.0 * durationRatio).rounded())))
        let actualStr = SleepFormatters.duration(minutes: totalMinutes, language: language)
        let targetStr = SleepFormatters.duration(minutes: targetMinutes, language: language)
        let durationComp = SleepScoreComponent(
            id: "duration",
            title: tr("Sleep Duration", "Czas trwania snu"),
            score: durationScore,
            maxScore: 35,
            detail: tr("\(actualStr) vs \(targetStr) target.", "\(actualStr) wobec celu \(targetStr).")
        )

        // 2. Continuity / estimated Sleep Efficiency SE (20 pts)
        let sePercent = Int((sleepEfficiency * 100).rounded())
        let continuityScore: Int
        if sleepEfficiency >= 0.94 {
            continuityScore = 20
        } else if sleepEfficiency <= 0.55 {
            continuityScore = 0
        } else {
            continuityScore = Int((((sleepEfficiency - 0.55) / 0.39) * 20.0).rounded())
        }
        let continuityComp = SleepScoreComponent(
            id: "continuity",
            title: tr("Continuity & Efficiency (SE)", "Ciągłość i efektywność (SE)"),
            score: min(20, max(0, continuityScore)),
            maxScore: 20,
            detail: tr(
                "Estimated sleep efficiency SE = \(sePercent)% (non-awake share).",
                "Estymowana efektywność SE = \(sePercent)% (czas bez czuwania)."
            )
        )

        // 3. Cardiac Recovery (20 pts: up to 15 pts vs 7d baseline + 5 pts bonus if nadir in first half)
        let baseRecoveryScore: Int
        let rhrDetail: String
        if let baseline7dRHR {
            let delta = Double(sessionRHR) - baseline7dRHR
            if delta <= -2.0 {
                baseRecoveryScore = 15
            } else if delta <= 0.5 {
                baseRecoveryScore = 13
            } else if delta <= 3.0 {
                baseRecoveryScore = 10
            } else if delta <= 6.0 {
                baseRecoveryScore = 6
            } else {
                baseRecoveryScore = 3
            }
            rhrDetail = String(
                format: tr("RHR %d BPM (7d baseline: %.0f BPM)", "RHR %d BPM (baza 7d: %.0f BPM)"),
                sessionRHR, baseline7dRHR
            )
        } else {
            let dip = averageBPM - Double(sessionRHR)
            baseRecoveryScore = dip >= 6 ? 12 : 9
            rhrDetail = tr(
                "RHR \(sessionRHR) BPM (no prior 7d baseline yet)",
                "RHR \(sessionRHR) BPM (brak wcześniejszej bazy 7d)"
            )
        }
        let nadirBonus = nadirInFirstHalf ? 5 : 1
        let cardiacScore = min(20, baseRecoveryScore + nadirBonus)
        let nadirDetail = nadirInFirstHalf
            ? tr("nadir in first half of the night (+5 pts).", "nadir w 1. połowie nocy (+5 pkt).")
            : tr("nadir in second half of the night (+1 pt).", "nadir w 2. połowie nocy (+1 pkt).")
        let cardiacComp = SleepScoreComponent(
            id: "cardiac",
            title: tr("Cardiac Recovery", "Regeneracja kardiologiczna"),
            score: cardiacScore,
            maxScore: 20,
            detail: "\(rhrDetail); \(nadirDetail)"
        )

        // 4. Stability / estimated .deep share (15 pts)
        let deepPercent = Int((deepShare * 100).rounded())
        let deepScore: Int
        if deepShare >= 0.20 {
            deepScore = 15
        } else {
            deepScore = max(0, Int(((deepShare / 0.20) * 15.0).rounded()))
        }
        let deepComp = SleepScoreComponent(
            id: "deep",
            title: tr("Stability (Est. Deep HR)", "Stabilność (szac. sen głęboki)"),
            score: min(15, deepScore),
            maxScore: 15,
            detail: tr(
                "Share of calm, low-variance heart rate (.deep estimate): \(deepPercent)%.",
                "Udział spokojnego, płaskiego tętna (szac. .deep): \(deepPercent)%."
            )
        )

        // 5. Bedtime regularity vs SleepGoal (10 pts)
        let deviationMin = abs(bedtimeDeviationMinutes(startDate: session.startDate, goal: goal))
        let regularityScore: Int
        switch deviationMin {
        case 0...15: regularityScore = 10
        case 16...30: regularityScore = 8
        case 31...60: regularityScore = 5
        case 61...90: regularityScore = 3
        default: regularityScore = 1
        }
        let regularityComp = SleepScoreComponent(
            id: "regularity",
            title: tr("Bedtime Regularity", "Regularność zaśnięcia"),
            score: regularityScore,
            maxScore: 10,
            detail: tr(
                "Offset of \(deviationMin) min from target \(goal.formattedBedtime).",
                "Odchylenie \(deviationMin) min od celu \(goal.formattedBedtime)."
            )
        )

        let total = min(
            100,
            max(0, durationComp.score + continuityComp.score + cardiacComp.score + deepComp.score + regularityComp.score)
        )

        return SleepScoreBreakdown(
            totalScore: total,
            durationComponent: durationComp,
            continuityComponent: continuityComp,
            cardiacRecoveryComponent: cardiacComp,
            deepStabilityComponent: deepComp,
            regularityComponent: regularityComp
        )
    }

    // MARK: - Insights & Helpers

    private func buildInsights(
        epochs: [MinuteEpoch],
        hourly: [HourlySleepBreakdown],
        rhr: Int,
        averageBPM: Double,
        baseline7dRHR: Double?,
        nadirSample: HeartRateSample?,
        nadirInFirstHalf: Bool,
        sleepEfficiency: Double,
        deepShare: Double,
        language: AppLanguage
    ) -> [String] {
        let tr = { (en: String, pl: String) in LocalizationManager.translate(language: language, en: en, pl: pl) }
        var notes: [String] = []

        if let nadirSample {
            let nadirTime = SleepFormatters.shortTime.string(from: nadirSample.timestamp)
            if nadirInFirstHalf {
                notes.append(
                    tr(
                        "Heart rate settled early — lowest BPM (\(nadirSample.bpm)) occurred at \(nadirTime) in the first half of the night.",
                        "Tętno uspokoiło się wcześnie — najniższe BPM (\(nadirSample.bpm)) wystąpiło o \(nadirTime) w pierwszej połowie nocy."
                    )
                )
            } else {
                notes.append(
                    tr(
                        "Lowest heart rate (\(nadirSample.bpm) BPM) appeared late at \(nadirTime), often associated with late meals, caffeine, or stress.",
                        "Najniższe tętno (\(nadirSample.bpm) BPM) pojawiło się późno o \(nadirTime), co bywa typowe po późnym posiłku lub stresie."
                    )
                )
            }
        }

        if let lastHour = hourly.last, lastHour.awakeningPeaksCount > 0 {
            notes.append(
                tr(
                    "Detected \(lastHour.awakeningPeaksCount) awakening or movement HR peak(s) during the final hour before wake-up.",
                    "W ostatniej godzinie przed pobudką wykryto \(lastHour.awakeningPeaksCount) pik(i) wybudzeń lub ruchu."
                )
            )
        } else if sleepEfficiency >= 0.90 {
            let effPct = Int((sleepEfficiency * 100).rounded())
            notes.append(
                tr(
                    "Continuity remained steady with \(effPct)% estimated efficiency and minimal interruptions.",
                    "Ciągłość snu była wysoka (szacowana efektywność \(effPct)%, bez częstych wybudzeń)."
                )
            )
        } else {
            let awakeMins = epochs.filter { $0.stage == .awake }.count
            notes.append(
                tr(
                    "Estimated \(awakeMins) min of awake-like HR spikes or brief sensor-contact dropouts.",
                    "Oszacowano \(awakeMins) min czuwania lub przerw kontaktu czujnika ze skórą."
                )
            )
        }

        if let baseline7dRHR {
            let diff = Double(rhr) - baseline7dRHR
            if diff <= -2.0 {
                notes.append(
                    String(
                        format: tr(
                            "Night RHR (%d BPM) was below your 7-day baseline (%.0f BPM), indicating strong recovery.",
                            "Nocne RHR (%d BPM) było niższe od 7-dniowej bazy (%.0f BPM) — bardzo dobra regeneracja."
                        ),
                        rhr, baseline7dRHR
                    )
                )
            } else if diff >= 3.0 {
                notes.append(
                    String(
                        format: tr(
                            "Night RHR (%d BPM) was %.0f BPM above your 7-day baseline (night average %.0f BPM).",
                            "Nocne RHR (%d BPM) było wyższe o %.0f BPM od bazy 7-dniowej (średnia nocy %.0f BPM)."
                        ),
                        rhr, diff, averageBPM
                    )
                )
            }
        } else if deepShare >= 0.18 {
            let deepPct = Int((deepShare * 100).rounded())
            notes.append(
                tr(
                    "Calm, low-variance heart rate (estimated deep sleep) accounted for \(deepPct)% of the night.",
                    "Stabilne, niskie tętno (szac. sen głęboki) stanowiło \(deepPct)% całej nocy."
                )
            )
        }

        return Array(notes.prefix(3))
    }

    private func verdictLabel(for score: Int, language: AppLanguage) -> String {
        let tr = { (en: String, pl: String) in LocalizationManager.translate(language: language, en: en, pl: pl) }
        switch score {
        case 85...100: return tr("Excellent Recovery", "Znakomita regeneracja")
        case 70...84: return tr("Good Night", "Dobra noc")
        case 50...69: return tr("Moderate Recovery", "Umiarkowana regeneracja")
        default: return tr("Low Recovery", "Słabsza regeneracja")
        }
    }

    private func emptyReport(
        session: SleepSession,
        goal: SleepGoal,
        baseline7dRHR: Double?,
        totalMinutes: Int,
        language: AppLanguage
    ) -> SleepAnalysisReport {
        let tr = { (en: String, pl: String) in LocalizationManager.translate(language: language, en: en, pl: pl) }
        let zeroComp = { (id: String, title: String, maxScore: Int, detail: String) in
            SleepScoreComponent(id: id, title: title, score: 0, maxScore: maxScore, detail: detail)
        }
        let breakdown = SleepScoreBreakdown(
            totalScore: 0,
            durationComponent: zeroComp("duration", tr("Sleep Duration", "Czas trwania snu"), 35, tr("Not enough 2A37 telemetry.", "Brak wystarczających danych 2A37.")),
            continuityComponent: zeroComp("continuity", tr("Continuity & Efficiency (SE)", "Ciągłość i efektywność (SE)"), 20, tr("No heart rate samples.", "Brak próbek tętna.")),
            cardiacRecoveryComponent: zeroComp(
                "cardiac",
                tr("Cardiac Recovery", "Regeneracja kardiologiczna"),
                20,
                baseline7dRHR.map { tr("7d baseline: \(Int($0.rounded())) BPM.", "Baza 7d: \(Int($0.rounded())) BPM.") } ?? tr("No heart rate samples.", "Brak próbek tętna.")
            ),
            deepStabilityComponent: zeroComp("deep", tr("Stability (Est. Deep HR)", "Stabilność (szac. sen głęboki)"), 15, tr("No heart rate samples.", "Brak próbek tętna.")),
            regularityComponent: zeroComp("regularity", tr("Bedtime Regularity", "Regularność zaśnięcia"), 10, tr("Target: \(goal.formattedBedtime).", "Cel: \(goal.formattedBedtime)."))
        )
        return SleepAnalysisReport(
            sessionID: session.id,
            score: breakdown,
            verdict: tr("Insufficient Data", "Za mało danych"),
            disclaimer: SleepAnalysisReport.honestDisclaimer(for: language),
            totalMinutes: totalMinutes,
            estimatedRHR: nil,
            averageBPM: nil,
            nadirBPM: nil,
            nadirDate: nil,
            nadirInFirstHalf: false,
            sleepEfficiency: 0,
            stageSummaries: EstimatedSleepStage.allCases.map { SleepStageSummary(stage: $0, minutes: 0, percentage: 0) },
            segments: [],
            hourly: [],
            insights: [tr("Record a night session with active 2A37 readings from Galaxy Fit3 to generate a full report.", "Zapisz sesję nocną z aktywnym odczytem 2A37 z opaski Galaxy Fit3, aby uzyskać raport.")]
        )
    }

    private func bedtimeDeviationMinutes(startDate: Date, goal: SleepGoal) -> Int {
        let comp = Calendar.current.dateComponents([.hour, .minute], from: startDate)
        let actualNoonOffset = ((comp.hour ?? 0) * 60 + (comp.minute ?? 0) - 720 + 1440) % 1440
        let targetNoonOffset = (goal.targetBedtimeHour * 60 + goal.targetBedtimeMinute - 720 + 1440) % 1440
        return actualNoonOffset - targetNoonOffset
    }

    private func percentile5(of values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let idx = max(0, min(sorted.count - 1, Int(floor(Double(sorted.count - 1) * 0.05))))
        return sorted[idx]
    }

    private func standardDeviation(of values: [Int]) -> Double {
        guard values.count >= 2 else { return 0 }
        let mean = Double(values.reduce(0, +)) / Double(values.count)
        let variance = values.reduce(0.0) { acc, val in
            let diff = Double(val) - mean
            return acc + diff * diff
        } / Double(values.count)
        return sqrt(variance)
    }
}
