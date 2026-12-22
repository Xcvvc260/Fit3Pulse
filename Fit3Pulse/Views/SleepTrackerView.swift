import Charts
import SwiftUI
import UIKit

struct SleepTrackerView: View {
    @EnvironmentObject private var bleManager: BLEManager
    @EnvironmentObject private var dataStore: DataStore
    @EnvironmentObject private var recorder: SleepSessionRecorder
    @EnvironmentObject private var l10n: LocalizationManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedSession: SleepSession?
    @State private var isExternalImportPresented = false
    @State private var isAMOLEDModePresented = false
    @State private var selectedHistoryDays: HistoryPeriod = .seven
    @State private var selectedChartDate: Date?

    enum HistoryPeriod: Int, CaseIterable, Identifiable {
        case seven = 7
        case thirty = 30
        case ninety = 90

        var id: Int { rawValue }

        func title(for language: AppLanguage) -> String {
            switch language {
            case .english: return "\(rawValue)d"
            case .polish: return "\(rawValue) dni"
            }
        }
    }

    private var completedSessions: [SleepSession] {
        dataStore.sessions.filter { $0.endDate != nil }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    activeSessionCard
                    keepAwakeCard
                    historicalChartsCard
                    historySection
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(l10n.t("Sleep", pl: "Sen"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isExternalImportPresented = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .accessibilityLabel(l10n.t("Import external sleep summaries", pl: "Importuj zewnętrzne podsumowania snu"))
                    }
                }
            }
            .sheet(item: $recorder.pendingMorningReviewSession) { session in
                MorningCheckInSheet(session: session) { quality, energy, tags, notes in
                    recorder.saveMorningReview(
                        sessionID: session.id,
                        sleepQuality: quality,
                        morningEnergy: energy,
                        tags: tags,
                        notes: notes
                    )
                } onSkip: {
                    recorder.dismissMorningReview()
                }
            }
            .sheet(item: $selectedSession) { session in
                SleepSessionDetailSheet(
                    session: session,
                    onEditReview: { current in
                        selectedSession = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            recorder.pendingMorningReviewSession = current
                        }
                    },
                    onDelete: { id in
                        selectedSession = nil
                        dataStore.deleteSession(id: id)
                    }
                )
            }
            .sheet(isPresented: $isExternalImportPresented) {
                ExternalSleepImportView()
                    .environmentObject(dataStore)
                    .environmentObject(l10n)
            }
            .fullScreenCover(isPresented: $isAMOLEDModePresented) {
                AMOLEDNightModeView()
                    .environmentObject(bleManager)
                    .environmentObject(recorder)
                    .environmentObject(l10n)
            }
            .onChange(of: recorder.isRecordingSleep) { _, isRecording in
                if !isRecording {
                    isAMOLEDModePresented = false
                }
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: recorder.isRecordingSleep)
    }

    // MARK: - Active Session & Primary Button

    private var activeSessionCard: some View {
        VStack(spacing: 18) {
            if let active = recorder.activeSession {
                HStack {
                    Label(l10n.t("Recording Sleep", pl: "Nagrywanie snu"), systemImage: "moon.zzz.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.indigo)
                    Spacer()
                    Text(l10n.t("10s interval • \(active.samples.count) samples", pl: "Co 10 s • \(active.samples.count) próbek"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                TimelineView(.periodic(from: .now, by: 1.0)) { context in
                    Text(SleepFormatters.elapsed(from: active.startDate, to: context.date))
                        .font(.system(size: 46, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }

                HStack(spacing: 12) {
                    metricPill(
                        title: l10n.t("Current", pl: "Aktualne"),
                        value: bleManager.heartRate.map { "\($0) BPM" } ?? "—",
                        tint: .red
                    )
                    metricPill(
                        title: "Min",
                        value: active.minBPM.map { "\($0) BPM" } ?? "—",
                        tint: .green
                    )
                    metricPill(
                        title: l10n.t("Avg", pl: "Śr."),
                        value: active.averageBPM.map { "\(Int($0.rounded())) BPM" } ?? "—",
                        tint: .indigo
                    )
                }

                if bleManager.connectionState != .connected {
                    Label(
                        l10n.t(
                            "Band is not connected — connect in the Pulse tab to record live 2A37 heart rate.",
                            pl: "Opaska nie jest połączona — połącz ją w zakładce Puls, aby zbierać tętno."
                        ),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    isAMOLEDModePresented = true
                } label: {
                    Label(l10n.t("Night Mode (AMOLED)", pl: "Tryb nocny (AMOLED)"), systemImage: "moon.stars.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .foregroundStyle(.white.opacity(0.9))
                        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                        )
                }
                .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "bed.double.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(.indigo)
                    Text(l10n.t("Ready for Sleep Tracking", pl: "Gotowy na rejestrację nocy"))
                        .font(.headline)
                    Text(
                        l10n.t(
                            "Start a session before bed. Heart rate and skin-contact flags from 2A37 are sampled every 10 seconds locally on your iPhone.",
                            pl: "Rozpocznij sesję przed zaśnięciem. Próbki tętna i kontaktu ze skórą (2A37) będą zapisywane co 10 sekund lokalnie."
                        )
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
                .padding(.vertical, 6)
            }

            Button {
                withAnimation(
                    reduceMotion
                        ? .easeInOut(duration: 0.2)
                        : .spring(response: 0.45, dampingFraction: 0.82)
                ) {
                    if recorder.isRecordingSleep {
                        recorder.endSleepSession()
                    } else {
                        recorder.startSleepSession()
                    }
                }
            } label: {
                Label(
                    recorder.isRecordingSleep
                        ? l10n.t("End Sleep Session", pl: "Zakończ sen")
                        : l10n.t("Start Sleep Session", pl: "Rozpocznij sesję snu"),
                    systemImage: recorder.isRecordingSleep ? "stop.circle.fill" : "moon.fill"
                )
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(.white)
                .background(
                    recorder.isRecordingSleep ? Color.red : Color.indigo,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .appleDarkCard(cornerRadius: 24)
    }

    private func metricPill(title: String, value: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Overnight Screen Setting

    private var keepAwakeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $recorder.keepScreenAwakeDuringSleep) {
                Label(l10n.t("Keep screen awake during sleep session", pl: "Nie wygaszaj ekranu podczas sesji snu"), systemImage: "sun.min.fill")
                    .font(.subheadline.weight(.medium))
            }
            .tint(.indigo)

            Text(
                l10n.t(
                    "For reliable overnight 2A37 BLE notifications on iOS without background dropouts, keep the app open in AMOLED Night Mode on a dimmed screen while charging.",
                    pl: "Aby stabilnie odbierać notyfikacje 2A37 przez całą noc, najlepiej pozostawić aplikację otwartą w trybie nocnym AMOLED z podłączoną ładowarką."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .appleDarkCard(cornerRadius: 18)
    }

    // MARK: - Dynamic 7 / 30 / 90-Day Historical Charts

    private var historicalChartsCard: some View {
        let periodSessions = sessionsForSelectedPeriod
        let rawRHRPoints = periodSessions.compactMap { session -> (session: SleepSession, rhr: Int)? in
            guard session.isRawBLEMeasurement, let rhr = session.minBPM else { return nil }
            return (session, rhr)
        }
        let trendPoints = computeRHRTrendPoints(from: rawRHRPoints)
        let targetHours = Double(dataStore.goal.targetDurationMinutes) / 60.0
        let highlighted = closestSession(to: selectedChartDate, in: periodSessions)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(l10n.t("Sleep & RHR Trends", pl: "Trendy snu i RHR"), systemImage: "chart.line.uptrend.xyaxis")
                    .font(.headline)
                Spacer()
            }

            Picker(l10n.t("History range", pl: "Okres historii"), selection: $selectedHistoryDays) {
                ForEach(HistoryPeriod.allCases) { period in
                    Text(period.title(for: l10n.language)).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedHistoryDays) { _, _ in
                selectedChartDate = nil
            }

            if periodSessions.isEmpty {
                Text(
                    l10n.t(
                        "No completed nights in the last \(selectedHistoryDays.rawValue) days.",
                        pl: "Brak zakończonych nocy w ostatnich \(selectedHistoryDays.rawValue) dniach."
                    )
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)
            } else {
                // 1. Sleep duration vs target goal
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(l10n.t("Sleep Duration (hrs)", pl: "Czas snu (godz.)"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(
                            l10n.t(
                                "Target: \(String(format: "%.1f", targetHours))h",
                                pl: "Cel: \(String(format: "%.1f", targetHours)) godz."
                            )
                        )
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.green)
                    }

                    Chart {
                        ForEach(periodSessions) { session in
                            if let mins = session.durationMinutes {
                                let hours = Double(mins) / 60.0
                                let day = Calendar.current.startOfDay(for: session.startDate)
                                BarMark(
                                    x: .value("Day", day, unit: .day),
                                    y: .value("Hours", hours)
                                )
                                .foregroundStyle(session.isRawBLEMeasurement ? Color.indigo : Color.teal)
                                .opacity(highlighted == nil || highlighted?.id == session.id ? 1.0 : 0.45)
                                .cornerRadius(4)
                            }
                        }

                        RuleMark(y: .value("Sleep Goal", targetHours))
                            .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
                            .foregroundStyle(Color.green.opacity(0.85))

                        if let highlighted {
                            RuleMark(x: .value("Selected Night", Calendar.current.startOfDay(for: highlighted.startDate), unit: .day))
                                .lineStyle(StrokeStyle(lineWidth: 1.2))
                                .foregroundStyle(Color.white.opacity(0.45))
                        }
                    }
                    .chartXSelection(value: $selectedChartDate)
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                                .foregroundStyle(Color.secondary.opacity(0.25))
                            AxisValueLabel()
                                .font(.caption2.monospacedDigit())
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                                .font(.caption2)
                        }
                    }
                    .frame(height: 150)
                }

                // 2. Raw 2A37 RHR Trend
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(l10n.t("RHR Trend (Raw 2A37)", pl: "Trend RHR (surowe 2A37)"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(l10n.t("Excludes imports", pl: "Bez danych z importu"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    if rawRHRPoints.isEmpty {
                        Text(l10n.t("No raw 2A37 RHR measurements in this window.", pl: "Brak nocnych pomiarów RHR z opaski 2A37 w tym okresie."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 70, alignment: .center)
                    } else {
                        Chart {
                            ForEach(rawRHRPoints, id: \.session.id) { item in
                                let day = Calendar.current.startOfDay(for: item.session.startDate)
                                LineMark(
                                    x: .value("Day", day, unit: .day),
                                    y: .value("RHR", item.rhr)
                                )
                                .foregroundStyle(Color.red.opacity(0.5))
                                .lineStyle(StrokeStyle(lineWidth: 1.8))

                                PointMark(
                                    x: .value("Day", day, unit: .day),
                                    y: .value("RHR", item.rhr)
                                )
                                .foregroundStyle(highlighted?.id == item.session.id ? Color.white : Color.red)
                                .symbolSize(highlighted?.id == item.session.id ? 70 : 36)
                            }

                            ForEach(trendPoints) { point in
                                LineMark(
                                    x: .value("Day", point.date, unit: .day),
                                    y: .value("Trend", point.value),
                                    series: .value("Series", "RHR Trend")
                                )
                                .foregroundStyle(Color.orange)
                                .lineStyle(StrokeStyle(lineWidth: 2.2, dash: [6, 4]))
                            }

                            if let highlighted, highlighted.isRawBLEMeasurement {
                                RuleMark(x: .value("Selected Night", Calendar.current.startOfDay(for: highlighted.startDate), unit: .day))
                                    .lineStyle(StrokeStyle(lineWidth: 1.2))
                                    .foregroundStyle(Color.white.opacity(0.45))
                            }
                        }
                        .chartXSelection(value: $selectedChartDate)
                        .chartYScale(domain: rhrYDomain(for: rawRHRPoints.map(\.rhr)))
                        .chartYAxis {
                            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                                    .foregroundStyle(Color.secondary.opacity(0.25))
                                AxisValueLabel()
                                    .font(.caption2.monospacedDigit())
                            }
                        }
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                                    .font(.caption2)
                            }
                        }
                        .frame(height: 140)
                    }
                }

                if let highlighted {
                    selectedChartSessionBanner(highlighted)
                } else {
                    Text(l10n.t("Tap or drag across the chart to inspect a night.", pl: "Dotknij lub przesuń palcem po wykresie, aby podejrzeć wybraną noc."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    private func selectedChartSessionBanner(_ session: SleepSession) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(SleepFormatters.stringDate(session.startDate, language: l10n.language))
                        .font(.subheadline.weight(.semibold))
                    Text(session.source.badgeLabel(for: l10n.language))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(session.isRawBLEMeasurement ? .indigo : .teal)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (session.isRawBLEMeasurement ? Color.indigo : Color.teal).opacity(0.16),
                            in: Capsule()
                        )
                }

                HStack(spacing: 10) {
                    if let minutes = session.durationMinutes {
                        Text(SleepFormatters.duration(minutes: minutes, language: l10n.language))
                    }
                    if session.isRawBLEMeasurement, let rhr = session.minBPM {
                        Text("RHR \(rhr) BPM")
                            .foregroundStyle(.red)
                    }
                    if let quality = session.sleepQuality {
                        Text("\(l10n.t("Quality", pl: "Jakość")) \(quality)/5")
                            .foregroundStyle(.yellow)
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button(l10n.t("Details", pl: "Szczegóły")) {
                selectedSession = session
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
        }
        .padding(12)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var sessionsForSelectedPeriod: [SleepSession] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -selectedHistoryDays.rawValue, to: Date()) ?? Date()
        return completedSessions
            .filter { $0.startDate >= cutoff }
            .sorted { $0.startDate < $1.startDate }
    }

    private func closestSession(to date: Date?, in sessions: [SleepSession]) -> SleepSession? {
        guard let date, !sessions.isEmpty else { return nil }
        let targetDay = Calendar.current.startOfDay(for: date)
        return sessions.min { lhs, rhs in
            let d1 = abs(Calendar.current.startOfDay(for: lhs.startDate).timeIntervalSince(targetDay))
            let d2 = abs(Calendar.current.startOfDay(for: rhs.startDate).timeIntervalSince(targetDay))
            return d1 < d2
        }
    }

    private struct TrendPoint: Identifiable {
        let id = UUID()
        let date: Date
        let value: Double
    }

    private func computeRHRTrendPoints(from items: [(session: SleepSession, rhr: Int)]) -> [TrendPoint] {
        guard items.count >= 2 else { return [] }
        let sorted = items.sorted { $0.session.startDate < $1.session.startDate }
        let firstDate = Calendar.current.startOfDay(for: sorted.first!.session.startDate)
        let xs = sorted.map { Calendar.current.startOfDay(for: $0.session.startDate).timeIntervalSince(firstDate) / 86400.0 }
        let ys = sorted.map { Double($0.rhr) }

        let n = Double(xs.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n

        var num = 0.0
        var den = 0.0
        for i in 0..<xs.count {
            let dx = xs[i] - meanX
            num += dx * (ys[i] - meanY)
            den += dx * dx
        }

        let slope = den > 0 ? (num / den) : 0
        let intercept = meanY - slope * meanX

        guard let startX = xs.first, let endX = xs.last else { return [] }
        let startY = intercept + slope * startX
        let endY = intercept + slope * endX
        let lastDate = Calendar.current.startOfDay(for: sorted.last!.session.startDate)

        return [
            TrendPoint(date: firstDate, value: startY),
            TrendPoint(date: lastDate, value: endY)
        ]
    }

    private func rhrYDomain(for values: [Int]) -> ClosedRange<Int> {
        guard let minVal = values.min(), let maxVal = values.max() else {
            return 40...90
        }
        let low = max(30, minVal - 5)
        let high = min(180, max(maxVal + 5, low + 10))
        return low...high
    }

    // MARK: - Sleep History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(l10n.t("Sleep History", pl: "Historia nocy"))
                    .font(.headline)
                Spacer()
                Button {
                    isExternalImportPresented = true
                } label: {
                    Label(l10n.t("Import JSON/CSV", pl: "Importuj JSON/CSV"), systemImage: "plus.circle")
                        .font(.caption.weight(.semibold))
                }
                Text("• \(completedSessions.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if completedSessions.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text(l10n.t("No Recorded Nights", pl: "Brak zapisanych nocy"))
                        .font(.subheadline.weight(.medium))
                    Text(
                        l10n.t(
                            "Finish your first sleep session or import summaries from JSON/CSV.",
                            pl: "Zakończ pierwszą sesję snu lub zaimportuj podsumowanie z pliku JSON/CSV."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .padding(.horizontal, 16)
                .appleDarkCard(cornerRadius: 18)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(completedSessions) { session in
                        Button {
                            selectedSession = session
                        } label: {
                            SleepSessionRowCard(session: session)
                        }
                        .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))
                    }
                }
            }
        }
    }
}

// MARK: - History Row Card

private struct SleepSessionRowCard: View {
    let session: SleepSession
    @EnvironmentObject private var l10n: LocalizationManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(SleepFormatters.stringDate(session.startDate, language: l10n.language))
                    .font(.headline)
                    .foregroundStyle(.primary)

                if !session.isRawBLEMeasurement {
                    Text(session.source.badgeLabel(for: l10n.language))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.teal)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.teal.opacity(0.16), in: Capsule())
                }

                Spacer()

                if let minutes = session.durationMinutes {
                    Text(SleepFormatters.duration(minutes: minutes, language: l10n.language))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(session.isRawBLEMeasurement ? .indigo : .teal)
                }
            }

            HStack(spacing: 14) {
                if session.isRawBLEMeasurement {
                    Label(
                        session.averageBPM.map { "\(l10n.t("Avg", pl: "Śr.")) \(Int($0.rounded()))" } ?? "\(l10n.t("Avg", pl: "Śr.")) —",
                        systemImage: "heart.fill"
                    )
                    .foregroundStyle(.red)

                    Label(
                        session.minBPM.map { "Min \($0)" } ?? "Min —",
                        systemImage: "arrow.down.circle.fill"
                    )
                    .foregroundStyle(.green)
                } else if let stages = session.importedStages, stages.hasAnyValue {
                    Label(importedStageBadgeText(stages), systemImage: "square.stack.3d.up")
                        .foregroundStyle(.teal)
                } else {
                    Label(l10n.t("External summary", pl: "Podsumowanie zewnętrzne"), systemImage: "doc.text")
                        .foregroundStyle(.secondary)
                }

                if let quality = session.sleepQuality {
                    Label("\(l10n.t("Quality", pl: "Jakość")) \(quality)/5", systemImage: "star.fill")
                        .foregroundStyle(.yellow)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .font(.caption.monospacedDigit())

            if !session.tags.isEmpty {
                TagFlowLayout(spacing: 6) {
                    ForEach(session.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(.tertiarySystemGroupedBackground), in: Capsule())
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appleDarkCard(cornerRadius: 18)
    }

    private func importedStageBadgeText(_ stages: ImportedStageMinutes) -> String {
        var parts: [String] = []
        if let deep = stages.deepMinutes { parts.append("\(l10n.t("D", pl: "Gł")) \(deep)m") }
        if let rem = stages.remMinutes { parts.append("REM \(rem)m") }
        if parts.isEmpty, let light = stages.lightMinutes { parts.append("\(l10n.t("L", pl: "Pł")) \(light)m") }
        return parts.joined(separator: " • ")
    }
}

// MARK: - Morning Check-In Form

private struct MorningCheckInSheet: View {
    let session: SleepSession
    let onSave: (Int?, Int?, [String], String) -> Void
    let onSkip: () -> Void

    @EnvironmentObject private var l10n: LocalizationManager
    @State private var sleepQuality: Int
    @State private var morningEnergy: Int
    @State private var selectedTags: Set<String>
    @State private var notes: String

    init(
        session: SleepSession,
        onSave: @escaping (Int?, Int?, [String], String) -> Void,
        onSkip: @escaping () -> Void
    ) {
        self.session = session
        self.onSave = onSave
        self.onSkip = onSkip
        _sleepQuality = State(initialValue: session.sleepQuality ?? 4)
        _morningEnergy = State(initialValue: session.morningEnergy ?? 4)
        _selectedTags = State(initialValue: Set(session.tags))
        _notes = State(initialValue: session.notes)
    }

    var body: some View {
        let availableTags = SleepSession.localizedPresetTags(for: l10n.language)

        NavigationStack {
            Form {
                Section {
                    if let minutes = session.durationMinutes {
                        LabeledContent(l10n.t("Duration", pl: "Czas trwania"), value: SleepFormatters.duration(minutes: minutes, language: l10n.language))
                    }
                    if session.isRawBLEMeasurement {
                        LabeledContent(l10n.t("Recorded samples", pl: "Zebrane próbki"), value: "\(session.samples.count)")
                        if let avg = session.averageBPM {
                            LabeledContent(l10n.t("Average heart rate", pl: "Średnie tętno"), value: "\(Int(avg.rounded())) BPM")
                        }
                    } else {
                        LabeledContent(l10n.t("Source", pl: "Źródło"), value: session.source.badgeLabel(for: l10n.language))
                    }
                } header: {
                    Text(l10n.t("Night Summary", pl: "Podsumowanie nocy"))
                }

                Section(l10n.t("Morning Rating", pl: "Ocena poranna")) {
                    ratingRow(title: l10n.t("Sleep quality", pl: "Jakość snu"), selection: $sleepQuality, tint: .indigo)
                    ratingRow(title: l10n.t("Morning energy", pl: "Energia rano"), selection: $morningEnergy, tint: .green)
                }

                Section(l10n.t("Evening Factors", pl: "Czynniki przed snem")) {
                    TagFlowLayout(spacing: 8) {
                        ForEach(availableTags, id: \.self) { tag in
                            let isSelected = selectedTags.contains(tag)
                            Button {
                                if isSelected {
                                    selectedTags.remove(tag)
                                } else {
                                    selectedTags.insert(tag)
                                }
                            } label: {
                                Text(tag)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .foregroundStyle(isSelected ? .white : .primary)
                                    .background(
                                        isSelected ? Color.indigo : Color(.tertiarySystemGroupedBackground),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section(l10n.t("Notes", pl: "Notatka")) {
                    TextField(l10n.t("e.g., woke up briefly, felt rested…", pl: "Np. pobudka w nocy, samopoczucie…"), text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(l10n.t("Morning Check-In", pl: "Poranny meldunek"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(l10n.t("Skip", pl: "Pomiń"), action: onSkip)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.t("Save", pl: "Zapisz")) {
                        let orderedTags = availableTags.filter { selectedTags.contains($0) }
                        let customTags = selectedTags.filter { !availableTags.contains($0) }
                        onSave(sleepQuality, morningEnergy, orderedTags + customTags, notes)
                    }
                }
            }
        }
    }

    private func ratingRow(title: String, selection: Binding<Int>, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text("\(selection.wrappedValue)/5")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tint)
            }

            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { value in
                    Button {
                        selection.wrappedValue = value
                    } label: {
                        Text("\(value)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .foregroundStyle(selection.wrappedValue == value ? .white : .primary)
                            .background(
                                selection.wrappedValue == value ? tint : Color(.tertiarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Full-Screen AMOLED Night Mode

private struct AMOLEDNightModeView: View {
    @EnvironmentObject private var bleManager: BLEManager
    @EnvironmentObject private var recorder: SleepSessionRecorder
    @EnvironmentObject private var l10n: LocalizationManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var pixelShift: CGSize = .zero
    @State private var previousIdleTimerState: Bool = false
    @State private var isPressingExit = false

    private let burnInTimer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                TimelineView(.periodic(from: .now, by: 1.0)) { context in
                    VStack(spacing: 12) {
                        Text(SleepFormatters.shortTime.string(from: context.date))
                            .font(.system(size: 76, weight: .thin, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.32))

                        if let active = recorder.activeSession {
                            Text("\(l10n.t("Sleep duration", pl: "Czas snu")) \(SleepFormatters.elapsed(from: active.startDate, to: context.date))")
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.22))
                        }
                    }
                }

                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: bleManager.heartRate != nil ? "heart.fill" : "heart")
                            .font(.subheadline)
                            .foregroundStyle(Color.red.opacity(0.45))

                        Text(bleManager.heartRate.map { "\($0) BPM" } ?? "— BPM")
                            .font(.title3.weight(.medium).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.34))
                    }

                    Label(bleManager.skinContact.label, systemImage: bleManager.skinContact.systemImage)
                        .font(.caption2)
                        .foregroundStyle(contactTint)
                }

                Spacer()

                HStack(spacing: 8) {
                    Image(systemName: "hand.tap")
                        .font(.caption2)
                    Text(l10n.t("Hold or double-tap to exit", pl: "Przytrzymaj lub dotknij 2x, aby wyjść"))
                        .font(.caption)
                }
                .foregroundStyle(Color.white.opacity(isPressingExit ? 0.45 : 0.20))
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(isPressingExit ? 0.08 : 0.03))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
                .scaleEffect(isPressingExit && !reduceMotion ? 0.96 : 1.0)
                .onTapGesture(count: 2) {
                    dismiss()
                }
                .onLongPressGesture(minimumDuration: 0.65, pressing: { pressing in
                    withAnimation(.easeOut(duration: 0.15)) {
                        isPressingExit = pressing
                    }
                }, perform: {
                    dismiss()
                })
                .padding(.bottom, 24)
            }
            .padding(24)
            .offset(pixelShift)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            dismiss()
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onReceive(burnInTimer) { _ in
            shiftPixelsRandomly()
        }
        .onAppear {
            previousIdleTimerState = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = recorder.keepScreenAwakeDuringSleep
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = previousIdleTimerState
        }
    }

    private var contactTint: Color {
        switch bleManager.skinContact {
        case .detected:
            return Color.green.opacity(0.35)
        case .notDetected:
            return Color.orange.opacity(0.4)
        case .unknown, .unsupported:
            return Color.white.opacity(0.18)
        }
    }

    private func shiftPixelsRandomly() {
        let nextOffset = CGSize(
            width: CGFloat.random(in: -12...12),
            height: CGFloat.random(in: -12...12)
        )
        if reduceMotion {
            pixelShift = nextOffset
        } else {
            withAnimation(.easeInOut(duration: 1.2)) {
                pixelShift = nextOffset
            }
        }
    }
}

// MARK: - Night Detail Wrapper

private struct SleepSessionDetailSheet: View {
    let session: SleepSession
    let onEditReview: (SleepSession) -> Void
    let onDelete: (UUID) -> Void

    @EnvironmentObject private var dataStore: DataStore
    @EnvironmentObject private var l10n: LocalizationManager
    @Environment(\.dismiss) private var dismiss

    private var analysisReport: SleepAnalysisReport {
        let engine = SleepAnalyticsEngine()
        let baseline = engine.baseline7dRHR(
            from: dataStore.sessions,
            excluding: session.id,
            referenceDate: session.startDate
        )
        return engine.analyze(session: session, goal: dataStore.goal, baseline7dRHR: baseline, language: l10n.language)
    }

    var body: some View {
        NavigationStack {
            SleepReportView(
                session: session,
                report: analysisReport,
                onEditReview: {
                    onEditReview(session)
                },
                onDelete: {
                    onDelete(session.id)
                }
            )
            .navigationTitle(SleepFormatters.stringDate(session.startDate, language: l10n.language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.t("Close", pl: "Zamknij")) {
                        dismiss()
                    }
                }
            }
        }
    }
}
