import Charts
import SwiftUI

/// Interactive night sleep report powered by SleepAnalyticsEngine in dark Apple Health style.
struct SleepReportView: View {
    let session: SleepSession
    let report: SleepAnalysisReport
    let onEditReview: () -> Void
    let onDelete: () -> Void

    @EnvironmentObject private var healthKitManager: HealthKitManager
    @EnvironmentObject private var l10n: LocalizationManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var animatedRingProgress: Double = 0
    @State private var animatedDisplayScore: Int = 0
    @State private var expandedComponentID: String?
    @State private var selectedChartDate: Date?
    @State private var showHourlyBreakdown = true
    @State private var showDeleteConfirm = false
    @State private var isSendingToHealth = false
    @State private var healthKitMessage: String?
    @State private var healthKitIsError = false

    private var sortedSamples: [HeartRateSample] {
        session.samples.filter { $0.bpm > 0 }.sorted { $0.timestamp < $1.timestamp }
    }

    private var chartXDomain: ClosedRange<Date> {
        let start = session.startDate
        let end = max(
            start.addingTimeInterval(60),
            session.endDate ?? sortedSamples.last?.timestamp ?? start.addingTimeInterval(60)
        )
        return start...end
    }

    private var bpmYDomain: ClosedRange<Int> {
        let bpms = sortedSamples.map(\.bpm)
        guard let minBPM = bpms.min(), let maxBPM = bpms.max() else {
            return 40...110
        }
        let lower = max(30, minBPM - 6)
        let upper = min(210, max(maxBPM + 6, lower + 15))
        return lower...upper
    }

    private var selectedSample: HeartRateSample? {
        guard let selectedChartDate, !sortedSamples.isEmpty else { return nil }
        return sortedSamples.min {
            abs($0.timestamp.timeIntervalSince(selectedChartDate)) < abs($1.timestamp.timeIntervalSince(selectedChartDate))
        }
    }

    private var selectedSegment: SleepStageSegment? {
        guard let targetDate = selectedSample?.timestamp ?? selectedChartDate else { return nil }
        return report.segments.first { targetDate >= $0.startDate && targetDate <= $0.endDate }
            ?? report.segments.min {
                abs($0.startDate.timeIntervalSince(targetDate)) < abs($1.startDate.timeIntervalSince(targetDate))
            }
    }

    private var selectionHapticTick: Date? {
        selectedSample?.timestamp ?? selectedSegment?.startDate
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if session.isRawBLEMeasurement && report.hasSufficientData {
                    scoreRingCard
                    scoreComponentsCard
                    interactiveHypnogramAndBPMCard
                    insightsCard
                    hourlyBreakdownSection
                } else if session.isRawBLEMeasurement {
                    insufficientRawDataCard
                } else {
                    importedSummaryCard
                }

                sessionMetadataCard
                tagsAndNotesCard
                actionsSection
            }
            .padding(20)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .onAppear {
            animateRingOnAppear()
        }
        .sensoryFeedback(.selection, trigger: expandedComponentID) { _, newValue in
            newValue != nil
        }
        .sensoryFeedback(.selection, trigger: selectionHapticTick) { oldValue, newValue in
            newValue != nil && oldValue != newValue
        }
        .confirmationDialog(
            l10n.t("Delete this sleep session?", pl: "Usunąć tę sesję snu?"),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(l10n.t("Delete Session", pl: "Usuń sesję"), role: .destructive, action: onDelete)
            Button(l10n.t("Cancel", pl: "Anuluj"), role: .cancel) {}
        }
    }

    // MARK: - 1. Sleep Score Ring (0–100)

    private var scoreRingCard: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 15)

                Circle()
                    .trim(from: 0, to: animatedRingProgress)
                    .stroke(
                        scoreGradient(for: report.score.totalScore),
                        style: StrokeStyle(lineWidth: 15, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 4) {
                    Text("\(animatedDisplayScore)")
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.primary)

                    Text(l10n.t("out of 100", pl: "na 100"))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 174, height: 174)
            .padding(.top, 4)

            VStack(spacing: 4) {
                Text(report.verdict)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(l10n.t("Heuristic estimate from BLE 2A37 heart rate", pl: "Szacunek na bazie tętna 2A37"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                summaryChip(
                    title: l10n.t("Duration", pl: "Czas"),
                    value: SleepFormatters.duration(minutes: report.totalMinutes, language: l10n.language),
                    tint: .indigo
                )
                summaryChip(
                    title: l10n.t("Est. SE", pl: "Efektywność"),
                    value: "\(Int((report.sleepEfficiency * 100).rounded()))%",
                    tint: .green
                )
                summaryChip(
                    title: "RHR (p5)",
                    value: report.estimatedRHR.map { "\($0) BPM" } ?? "—",
                    tint: .red
                )
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .appleDarkCard(cornerRadius: 24)
    }

    private func summaryChip(title: String, value: String, tint: Color) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 2. Score Breakdown Bars

    private var scoreComponentsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(l10n.t("Score Breakdown", pl: "Składowe wyniku"), systemImage: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                Text(l10n.t("Tap for details", pl: "Dotknij, aby rozwinąć"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            VStack(spacing: 10) {
                ForEach(report.score.components) { component in
                    let isExpanded = expandedComponentID == component.id
                    let ratio = Double(component.score) / Double(max(1, component.maxScore))
                    let barColor = componentTint(ratio: ratio)

                    Button {
                        withAnimation(springAnimation) {
                            expandedComponentID = isExpanded ? nil : component.id
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(shortComponentLabel(for: component))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)

                                Spacer()

                                Text("\(component.score)/\(component.maxScore) \(l10n.t("pts", pl: "pkt"))")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(barColor)

                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            }

                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.white.opacity(0.08))
                                    Capsule()
                                        .fill(barColor)
                                        .frame(width: max(6, proxy.size.width * (animatedRingProgress > 0 ? ratio : 0)))
                                }
                            }
                            .frame(height: 7)

                            if isExpanded {
                                Text(component.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 2)
                                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        .padding(12)
                        .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))
                }
            }
        }
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    // MARK: - 3. Interactive Hypnogram & BPM Curve

    private var interactiveHypnogramAndBPMCard: some View {
        let lang = l10n.language

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(l10n.t("Estimated Stages & Heart Rate", pl: "Hipnogram i tętno"), systemImage: "waveform.path.ecg")
                    .font(.headline)
                Spacer()
                if selectedChartDate != nil {
                    Button(l10n.t("Reset", pl: "Resetuj")) {
                        withAnimation(springAnimation) {
                            selectedChartDate = nil
                        }
                    }
                    .font(.caption.weight(.medium))
                }
            }

            Text(report.disclaimer)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(0.14), in: Capsule())

            if let selectedSample {
                selectedCursorBanner(sample: selectedSample, segment: selectedSegment)
            } else {
                Text(
                    l10n.t(
                        "Drag across the chart to inspect time, BPM, and estimated stage.",
                        pl: "Przesuń palcem po wykresie, aby sprawdzić godzinę, BPM i szacowaną fazę."
                    )
                )
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }

            // Hypnogram (RectangleMark)
            Chart {
                ForEach(report.segments) { segment in
                    RectangleMark(
                        xStart: .value("Start", segment.startDate),
                        xEnd: .value("End", segment.endDate),
                        y: .value("Stage", segment.stage.title(for: lang)),
                        height: .ratio(0.72)
                    )
                    .foregroundStyle(segment.stage.tint)
                    .cornerRadius(4)
                }

                if let cursorDate = selectedSample?.timestamp ?? selectedChartDate {
                    RuleMark(x: .value("Selected Time", cursorDate))
                        .lineStyle(StrokeStyle(lineWidth: 1.4))
                        .foregroundStyle(Color.white.opacity(0.7))
                }
            }
            .chartXScale(domain: chartXDomain)
            .chartYScale(domain: [
                EstimatedSleepStage.awake.title(for: lang),
                EstimatedSleepStage.rem.title(for: lang),
                EstimatedSleepStage.light.title(for: lang),
                EstimatedSleepStage.deep.title(for: lang)
            ])
            .chartXSelection(value: $selectedChartDate)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                        .foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel()
                        .font(.caption2)
                }
            }
            .frame(height: 130)

            // BPM Curve + RHR + Nadir
            Chart {
                ForEach(sortedSamples) { sample in
                    AreaMark(
                        x: .value("Time", sample.timestamp),
                        yStart: .value("Min", bpmYDomain.lowerBound),
                        yEnd: .value("BPM", sample.bpm)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.indigo.opacity(0.32), Color.indigo.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("BPM", sample.bpm)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.1, lineCap: .round))
                    .foregroundStyle(Color.indigo)
                }

                if let rhr = report.estimatedRHR {
                    RuleMark(y: .value("RHR", rhr))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                        .foregroundStyle(Color.green.opacity(0.85))
                        .annotation(position: .top, alignment: .leading) {
                            Text("RHR \(rhr)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.green)
                        }
                }

                if let nadirBPM = report.nadirBPM, let nadirDate = report.nadirDate {
                    PointMark(
                        x: .value("Nadir", nadirDate),
                        y: .value("Nadir BPM", nadirBPM)
                    )
                    .foregroundStyle(Color.mint)
                    .symbolSize(75)
                    .annotation(position: .bottom, alignment: .center) {
                        Text("Nadir \(nadirBPM)")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.mint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.75), in: Capsule())
                    }
                }

                if let selectedSample {
                    RuleMark(x: .value("Selected Time", selectedSample.timestamp))
                        .lineStyle(StrokeStyle(lineWidth: 1.4))
                        .foregroundStyle(Color.white.opacity(0.7))

                    PointMark(
                        x: .value("Selected Time", selectedSample.timestamp),
                        y: .value("BPM", selectedSample.bpm)
                    )
                    .foregroundStyle(Color.white)
                    .symbolSize(64)
                }
            }
            .chartXScale(domain: chartXDomain)
            .chartYScale(domain: bpmYDomain)
            .chartXSelection(value: $selectedChartDate)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                        .foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel(format: .dateTime.hour().minute())
                        .font(.caption2)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                        .foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel()
                        .font(.caption2.monospacedDigit())
                }
            }
            .frame(height: 170)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach([EstimatedSleepStage.deep, .light, .rem, .awake]) { stage in
                    let item = report.summary(for: stage)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Circle()
                                .fill(stage.tint)
                                .frame(width: 8, height: 8)
                            Text(stage.title(for: lang))
                                .font(.caption2.weight(.semibold))
                            Spacer()
                            Text("\(Int(item.percentage.rounded()))%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(SleepFormatters.duration(minutes: item.minutes, language: lang))
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }
                    .padding(10)
                    .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    private func selectedCursorBanner(sample: HeartRateSample, segment: SleepStageSegment?) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(SleepFormatters.shortTime.string(from: sample.timestamp))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                if let segment {
                    Text(segment.stage.estimatedBadgeTitle(for: l10n.language))
                        .font(.caption)
                        .foregroundStyle(segment.stage.tint)
                }
            }

            Spacer()

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(sample.bpm)")
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(.red)
                Text("BPM")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Insights

    private var insightsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(l10n.t("Night Insights", pl: "Wnioski z tej nocy"), systemImage: "sparkles")
                .font(.headline)

            ForEach(report.insights, id: \.self) { text in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 5))
                        .foregroundStyle(.indigo)
                        .padding(.top, 6)
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    // MARK: - 4. Hour-by-Hour Breakdown

    private var hourlyBreakdownSection: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(springAnimation) {
                    showHourlyBreakdown.toggle()
                }
            } label: {
                HStack {
                    Label(
                        l10n.t("Hour-by-Hour Breakdown (\(report.hourly.count))", pl: "Analiza godzina po godzinie (\(report.hourly.count))"),
                        systemImage: "clock.fill"
                    )
                    .font(.headline)
                    .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showHourlyBreakdown ? 90 : 0))
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showHourlyBreakdown {
                Divider()
                    .overlay(Color.white.opacity(0.06))
                    .padding(.leading, 16)

                VStack(spacing: 10) {
                    ForEach(report.hourly) { hour in
                        hourlyCard(hour)
                    }
                }
                .padding(16)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .appleDarkCard(cornerRadius: 20)
    }

    private func hourlyCard(_ hour: HourlySleepBreakdown) -> some View {
        let hourEnd = hour.hourStart.addingTimeInterval(3600)
        let rangeLabel = "\(SleepFormatters.shortTime.string(from: hour.hourStart)) – \(SleepFormatters.shortTime.string(from: hourEnd))"

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                Text(rangeLabel)
                    .font(.subheadline.weight(.semibold).monospacedDigit())

                Spacer()

                Text(hour.dominantStage.title(for: l10n.language))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(hour.dominantStage.tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(hour.dominantStage.tint.opacity(0.16), in: Capsule())
            }

            HStack(spacing: 12) {
                Text("Min \(hour.minBPM)")
                    .foregroundStyle(.green)
                Text("\(l10n.t("Avg", pl: "Śr")) \(Int(hour.averageBPM.rounded()))")
                    .foregroundStyle(.primary)
                Text("Max \(hour.maxBPM) BPM")
                    .foregroundStyle(.red)
                Spacer()
                Text(String(format: "SD %.1f", hour.sdBPM))
                    .foregroundStyle(.secondary)
            }
            .font(.caption.monospacedDigit())

            GeometryReader { proxy in
                HStack(spacing: 1.5) {
                    ForEach([EstimatedSleepStage.deep, .light, .rem, .awake]) { stage in
                        let pct = hour.percentage(for: stage) / 100.0
                        if pct > 0.01 {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(stage.tint)
                                .frame(width: max(4, (proxy.size.width - 4.5) * pct))
                        }
                    }
                }
            }
            .frame(height: 6)
            .clipShape(Capsule())

            if hour.awakeningPeaksCount > 0 {
                Label(
                    l10n.t(
                        "Detected \(hour.awakeningPeaksCount) awakening peak(s) in this hour",
                        pl: "Wykryto \(hour.awakeningPeaksCount) pik(i) wybudzeń w tej godzinie"
                    ),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption2.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.top, 2)
            }
        }
        .padding(12)
        .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Helper Cards & Actions

    private var insufficientRawDataCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(l10n.t("Insufficient Data for Stage Estimates", pl: "Za mało danych do analizy faz"), systemImage: "waveform.path.ecg")
                .font(.headline)
            Text(
                l10n.t(
                    "Recording live 2A37 heart rate samples during an active sleep session is required to compute the sleep score and hypnogram.",
                    pl: "Aby wygenerować pierścień oceny i hipnogram z tętna 2A37, potrzebne są próbki z aktywnej sesji nocnej."
                )
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    private var importedSummaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(l10n.t("Imported Summary", pl: "Zaimportowane podsumowanie"), systemImage: "doc.text.fill")
                    .font(.headline)
                Spacer()
                Text(session.source.badgeLabel(for: l10n.language))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.teal)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.teal.opacity(0.16), in: Capsule())
            }

            if let stages = session.importedStages, stages.hasAnyValue {
                VStack(alignment: .leading, spacing: 6) {
                    if let deep = stages.deepMinutes {
                        metadataRow(l10n.t("Deep (imported)", pl: "Sen głęboki (import)"), value: SleepFormatters.duration(minutes: deep, language: l10n.language))
                    }
                    if let light = stages.lightMinutes {
                        metadataRow(l10n.t("Light (imported)", pl: "Sen płytki (import)"), value: SleepFormatters.duration(minutes: light, language: l10n.language))
                    }
                    if let rem = stages.remMinutes {
                        metadataRow(l10n.t("REM (imported)", pl: "Faza REM (import)"), value: SleepFormatters.duration(minutes: rem, language: l10n.language))
                    }
                    if let awake = stages.awakeMinutes {
                        metadataRow(l10n.t("Awake (imported)", pl: "Czuwanie (import)"), value: SleepFormatters.duration(minutes: awake, language: l10n.language))
                    }
                }
            } else {
                Text(
                    l10n.t(
                        "This session came from an external import (no raw 2A37 telemetry; excluded from RHR statistics).",
                        pl: "Ta sesja pochodzi z zewnętrznego importu (brak surowych próbek 2A37; nie wpływa na statystyki RHR)."
                    )
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    private var sessionMetadataCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            metadataRow(l10n.t("Source", pl: "Źródło"), value: session.source.badgeLabel(for: l10n.language))
            metadataRow(l10n.t("Start", pl: "Początek"), value: SleepFormatters.stringDateTime(session.startDate, language: l10n.language))
            if let end = session.endDate {
                metadataRow(l10n.t("End", pl: "Koniec"), value: SleepFormatters.stringDateTime(end, language: l10n.language))
            }
            if let minutes = session.durationMinutes {
                metadataRow(l10n.t("Duration", pl: "Czas trwania"), value: SleepFormatters.duration(minutes: minutes, language: l10n.language))
            }
            if session.isRawBLEMeasurement {
                metadataRow(l10n.t("Average HR", pl: "Średnie tętno"), value: session.averageBPM.map { "\(Int($0.rounded())) BPM" } ?? "—")
                metadataRow(l10n.t("Lowest RHR", pl: "Najniższe RHR"), value: session.minBPM.map { "\($0) BPM" } ?? "—")
            }
            metadataRow(l10n.t("Sleep Quality", pl: "Jakość snu"), value: session.sleepQuality.map { "\($0)/5" } ?? "—")
            metadataRow(l10n.t("Morning Energy", pl: "Energia rano"), value: session.morningEnergy.map { "\($0)/5" } ?? "—")
        }
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    @ViewBuilder
    private var tagsAndNotesCard: some View {
        if !session.tags.isEmpty || !session.notes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if !session.tags.isEmpty {
                    TagFlowLayout(spacing: 8) {
                        ForEach(session.tags, id: \.self) { tag in
                            Text(tag)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color(.tertiarySystemBackground), in: Capsule())
                        }
                    }
                }
                if !session.notes.isEmpty {
                    Text(session.notes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .appleDarkCard(cornerRadius: 20)
        }
    }

    private var actionsSection: some View {
        VStack(spacing: 12) {
            Button {
                Task {
                    isSendingToHealth = true
                    let result = await healthKitManager.saveSession(session)
                    healthKitMessage = result.message
                    healthKitIsError = !result.success
                    isSendingToHealth = false
                }
            } label: {
                HStack(spacing: 8) {
                    if isSendingToHealth {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "heart.text.square.fill")
                    }
                    Text(
                        isSendingToHealth
                            ? l10n.t("Sending to Apple Health…", pl: "Wysyłanie do Zdrowia…")
                            : l10n.t("Send Session to Apple Health", pl: "Wyślij sesję do Zdrowie")
                    )
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))
            .disabled(isSendingToHealth)

            if let healthKitMessage {
                Label(
                    healthKitMessage,
                    systemImage: healthKitIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                )
                .font(.footnote)
                .foregroundStyle(healthKitIsError ? .orange : .green)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .appleDarkCard(cornerRadius: 12)
            }

            Button(action: onEditReview) {
                Label(l10n.t("Edit Morning Check-In", pl: "Edytuj ocenę poranną"), systemImage: "square.and.pencil")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .appleDarkCard(cornerRadius: 14)
            }
            .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))

            Button(role: .destructive) {
                showDeleteConfirm = true
            } label: {
                Label(l10n.t("Delete Session", pl: "Usuń sesję"), systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))
        }
    }

    private func metadataRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium).monospacedDigit())
        }
    }

    // MARK: - Animations & Styling

    private var springAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.2)
            : .spring(response: 0.45, dampingFraction: 0.82)
    }

    private func animateRingOnAppear() {
        let targetProgress = Double(report.score.totalScore) / 100.0
        if reduceMotion {
            animatedRingProgress = targetProgress
            animatedDisplayScore = report.score.totalScore
        } else {
            animatedRingProgress = 0
            animatedDisplayScore = 0
            withAnimation(.spring(response: 0.65, dampingFraction: 0.85)) {
                animatedRingProgress = targetProgress
                animatedDisplayScore = report.score.totalScore
            }
        }
    }

    private func scoreGradient(for score: Int) -> LinearGradient {
        let colors: [Color]
        if score >= 80 {
            colors = [.green, .mint]
        } else if score >= 60 {
            colors = [.orange, .yellow]
        } else {
            colors = [.red, .pink]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func componentTint(ratio: Double) -> Color {
        if ratio >= 0.80 { return .green }
        if ratio >= 0.55 { return .orange }
        return .red
    }

    private func shortComponentLabel(for component: SleepScoreComponent) -> String {
        switch component.id {
        case "duration": return l10n.t("Duration", pl: "Czas")
        case "continuity": return l10n.t("Continuity (SE%)", pl: "Ciągłość (SE%)")
        case "cardiac": return l10n.t("RHR Recovery", pl: "Regeneracja RHR")
        case "deep": return l10n.t("Stability (Deep)", pl: "Stabilność (Głęboki)")
        case "regularity": return l10n.t("Regularity", pl: "Regularność")
        default: return component.title
        }
    }
}
