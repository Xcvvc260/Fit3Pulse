import Charts
import SwiftUI

struct LivePulseView: View {
    @EnvironmentObject private var bleManager: BLEManager
    @EnvironmentObject private var recorder: SleepSessionRecorder
    @EnvironmentObject private var l10n: LocalizationManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isLogsExpanded = false
    @State private var pulseScale: CGFloat = 1.0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    deviceStatusHeader
                    heartRateCard
                    liveChartCard
                    primaryActionButton
                    logsSection
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(l10n.t("Pulse", pl: "Puls"))
            .navigationBarTitleDisplayMode(.large)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: bleManager.connectionState)
        .onChange(of: bleManager.lastMeasurementDate) { _, _ in
            triggerHeartBeat()
        }
    }

    // MARK: - Device Header

    private var deviceStatusHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 10, height: 10)
                    .overlay {
                        if bleManager.connectionState == .scanning && !reduceMotion {
                            Circle()
                                .stroke(statusDotColor.opacity(0.45), lineWidth: 4)
                                .scaleEffect(1.6)
                        }
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(bleManager.deviceName ?? "Samsung Galaxy Fit3")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(bleManager.connectionState.label)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if bleManager.connectionState == .scanning || bleManager.connectionState == .connecting {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if let warning = bleManager.bluetoothStatusMessage {
                Label(warning, systemImage: "exclamationmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding(.top, 2)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appleDarkCard(cornerRadius: 20)
    }

    // MARK: - Live Heart Rate Card

    private var heartRateCard: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                Image(systemName: bleManager.heartRate != nil ? "heart.fill" : "heart")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(heartAccentColor)
                    .scaleEffect(pulseScale)

                Text(l10n.t("Live Heart Rate", pl: "Tętno na żywo"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(bleManager.heartRate.map(String.init) ?? "—")
                    .font(.system(size: 84, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .tracking(-1.5)
                    .foregroundStyle(bleManager.heartRate != nil ? .primary : .tertiary)
                    .contentTransition(.numericText())
                    .animation(
                        reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 1.0),
                        value: bleManager.heartRate
                    )

                Text("BPM")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(bpmAccessibilityLabel)

            skinContactBadge
        }
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .appleDarkCard(cornerRadius: 26)
    }

    private var skinContactBadge: some View {
        Label {
            Text(bleManager.skinContact.label)
                .font(.footnote.weight(.medium))
        } icon: {
            Image(systemName: bleManager.skinContact.systemImage)
                .font(.footnote.weight(.semibold))
        }
        .foregroundStyle(skinContactForeground)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(skinContactBackground, in: Capsule())
        .animation(
            reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 1.0),
            value: bleManager.skinContact
        )
    }

    // MARK: - Live Chart (Swift Charts)

    private var liveChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(l10n.t("Recent Minutes", pl: "Przebieg z ostatnich minut"), systemImage: "waveform.path.ecg")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer()

                if let rangeText = liveRangeSummary {
                    Text(rangeText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if recorder.liveChartSamples.count >= 2 {
                Chart(recorder.liveChartSamples) { sample in
                    AreaMark(
                        x: .value("Time", sample.timestamp),
                        yStart: .value("Min", chartYDomain.lowerBound),
                        yEnd: .value("BPM", sample.bpm)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.red.opacity(0.32), Color.red.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("BPM", sample.bpm)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.red)
                }
                .chartYScale(domain: chartYDomain)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                            .foregroundStyle(Color.secondary.opacity(0.25))
                        AxisValueLabel(format: .dateTime.hour().minute())
                            .font(.caption2)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                            .foregroundStyle(Color.secondary.opacity(0.25))
                        AxisValueLabel()
                            .font(.caption2.monospacedDigit())
                    }
                }
                .frame(height: 150)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                    Text(
                        l10n.t(
                            "The live heart rate chart appears once the first 2A37 notifications arrive.",
                            pl: "Wykres pojawi się automatycznie po odebraniu pierwszych próbek tętna z opaski."
                        )
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            }
        }
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    // MARK: - Primary Action Button

    private var primaryActionButton: some View {
        Button {
            bleManager.handlePrimaryAction()
        } label: {
            Label(primaryButtonTitle, systemImage: primaryButtonSymbol)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(.white)
                .background(primaryButtonColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))
        .disabled(!bleManager.isBluetoothReady && bleManager.connectionState == .idle)
        .opacity((!bleManager.isBluetoothReady && bleManager.connectionState == .idle) ? 0.55 : 1.0)
    }

    // MARK: - Collapsible Event Log

    private var logsSection: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(
                    reduceMotion
                        ? .easeInOut(duration: 0.2)
                        : .spring(response: 0.35, dampingFraction: 1.0)
                ) {
                    isLogsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.plaintext")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)

                    Text("\(l10n.t("BLE Event Log", pl: "Logi zdarzeń")) (\(bleManager.logs.count)/40)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isLogsExpanded ? 90 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isLogsExpanded {
                Divider()
                    .padding(.leading, 16)

                VStack(alignment: .leading, spacing: 10) {
                    if bleManager.logs.isEmpty {
                        Text(l10n.t("No BLE events recorded yet.", pl: "Brak zarejestrowanych zdarzeń."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    } else {
                        HStack {
                            Text(l10n.t("Latest events", pl: "Ostatnie zdarzenia"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(l10n.t("Clear", pl: "Wyczyść")) {
                                bleManager.clearLogs()
                            }
                            .font(.caption.weight(.medium))
                        }

                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(bleManager.logs) { entry in
                                HStack(alignment: .top, spacing: 8) {
                                    Circle()
                                        .fill(logColor(for: entry.level))
                                        .frame(width: 6, height: 6)
                                        .padding(.top, 5)

                                    Text(entry.formattedTimestamp)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)

                                    Text(entry.message)
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .move(edge: .top))
                )
            }
        }
        .appleDarkCard(cornerRadius: 18)
    }

    // MARK: - Visual Helpers

    private var chartYDomain: ClosedRange<Int> {
        let bpms = recorder.liveChartSamples.map(\.bpm)
        guard let minBPM = bpms.min(), let maxBPM = bpms.max() else {
            return 45...120
        }
        let lower = max(30, minBPM - 8)
        let upper = min(220, max(maxBPM + 8, lower + 15))
        return lower...upper
    }

    private var liveRangeSummary: String? {
        let bpms = recorder.liveChartSamples.map(\.bpm)
        guard let minBPM = bpms.min(), let maxBPM = bpms.max(), !bpms.isEmpty else {
            return nil
        }
        return "\(minBPM)–\(maxBPM) BPM"
    }

    private var statusDotColor: Color {
        switch bleManager.connectionState {
        case .idle:
            return bleManager.isBluetoothReady ? .secondary : .orange
        case .scanning:
            return .blue
        case .connecting:
            return .orange
        case .connected:
            return .green
        }
    }

    private var heartAccentColor: Color {
        bleManager.heartRate != nil ? .red : .secondary
    }

    private var skinContactForeground: Color {
        switch bleManager.skinContact {
        case .detected:
            return .green
        case .notDetected:
            return .orange
        case .unknown, .unsupported:
            return .secondary
        }
    }

    private var skinContactBackground: Color {
        switch bleManager.skinContact {
        case .detected:
            return Color.green.opacity(0.14)
        case .notDetected:
            return Color.orange.opacity(0.14)
        case .unknown, .unsupported:
            return Color(.tertiarySystemFill)
        }
    }

    private var primaryButtonTitle: String {
        switch bleManager.connectionState {
        case .idle:
            return l10n.t("Scan for Band", pl: "Szukaj opaski")
        case .scanning:
            return l10n.t("Stop Scanning", pl: "Zatrzymaj")
        case .connecting, .connected:
            return l10n.t("Disconnect", pl: "Rozłącz")
        }
    }

    private var primaryButtonSymbol: String {
        switch bleManager.connectionState {
        case .idle:
            return "dot.radiowaves.left.and.right"
        case .scanning:
            return "stop.circle.fill"
        case .connecting, .connected:
            return "xmark.circle.fill"
        }
    }

    private var primaryButtonColor: Color {
        switch bleManager.connectionState {
        case .idle:
            return .blue
        case .scanning:
            return .orange
        case .connecting, .connected:
            return .red
        }
    }

    private var bpmAccessibilityLabel: String {
        if let heartRate = bleManager.heartRate {
            return l10n.t("Heart rate \(heartRate) beats per minute", pl: "Tętno \(heartRate) uderzeń na minutę")
        }
        return l10n.t("No heart rate reading", pl: "Brak odczytu tętna")
    }

    private func logColor(for level: BLELogEntry.Level) -> Color {
        switch level {
        case .info:
            return .secondary
        case .success:
            return .green
        case .warning:
            return .orange
        case .error:
            return .red
        }
    }

    private func triggerHeartBeat() {
        guard !reduceMotion else { return }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) {
            pulseScale = 1.16
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 1.0).delay(0.12)) {
            pulseScale = 1.0
        }
    }
}
