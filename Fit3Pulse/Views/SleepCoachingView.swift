import SwiftUI

struct SleepCoachingView: View {
    @EnvironmentObject private var dataStore: DataStore
    @EnvironmentObject private var l10n: LocalizationManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("fit3pulse.checklistDate") private var storedChecklistDate = ""
    @AppStorage("fit3pulse.checklistItems") private var storedChecklistIDs = ""

    private var eveningChecklistItems: [(id: String, title: String, subtitle: String, symbol: String)] {
        [
            (
                "notifications",
                l10n.t("Silence notifications", pl: "Wyciszenie powiadomień"),
                l10n.t("Enable Sleep Focus on your iPhone and band", pl: "Włącz tryb Skupienia / Sen na iPhonie i opasce"),
                "bell.slash.fill"
            ),
            (
                "screens",
                l10n.t("No screens 45 min before bed", pl: "Brak ekranów 45 min przed snem"),
                l10n.t("Put down devices and dim bedroom lighting", pl: "Odkładaj telefon i przyciemnij światło w pokoju"),
                "iphone.slash"
            ),
            (
                "airing",
                l10n.t("Ventilate & cool the room", pl: "Przewietrzenie pokoju"),
                l10n.t("Cooler ambient air supports lower resting HR", pl: "Optymalna temperatura sprzyja niższemu tętnu w nocy"),
                "wind"
            ),
            (
                "schedule",
                l10n.t("Consistent bedtime", pl: "Stała godzina zaśnięcia"),
                l10n.t("Aim close to your target sleep window", pl: "Połóż się możliwie blisko wyznaczonego celu"),
                "clock.fill"
            )
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    goalCard
                    recommendedBedtimeCard
                    eveningChecklistCard
                    morningPlanCard
                    insightsCard
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(l10n.t("Coaching", pl: "Trening"))
            .navigationBarTitleDisplayMode(.large)
            .onAppear(perform: resetChecklistIfNewDay)
        }
    }

    // MARK: - Sleep Goal

    private var goalCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l10n.t("Sleep Goal", pl: "Cel snu"), systemImage: "target")
                .font(.headline)

            DatePicker(
                l10n.t("Target bedtime", pl: "Docelowa godzina snu"),
                selection: bedtimeBinding,
                displayedComponents: .hourAndMinute
            )
            .font(.subheadline)

            Divider()

            Stepper(value: durationBinding, in: 300...660, step: 15) {
                HStack {
                    Text(l10n.t("Target duration", pl: "Docelowy czas snu"))
                        .font(.subheadline)
                    Spacer()
                    Text(SleepFormatters.duration(minutes: dataStore.goal.targetDurationMinutes, language: l10n.language))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.indigo)
                }
            }

            Divider()

            Stepper(value: caffeineBinding, in: 4...12, step: 1) {
                HStack {
                    Text(l10n.t("Caffeine cutoff", pl: "Odcięcie kofeiny"))
                        .font(.subheadline)
                    Spacer()
                    Text(
                        l10n.t(
                            "\(dataStore.goal.caffeineCutoffHoursBeforeBed)h before bed",
                            pl: "\(dataStore.goal.caffeineCutoffHoursBeforeBed) godz. przed snem"
                        )
                    )
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.orange)
                }
            }

            Text(
                l10n.t(
                    "Last caffeine by \(caffeineCutoffTimeString) helps keep overnight resting heart rate lower.",
                    pl: "Ostatnia kawa najpóźniej o \(caffeineCutoffTimeString) pomaga obniżyć nocne tętno spoczynkowe."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    // MARK: - Recommended Bedtime Window

    private var recommendedBedtimeCard: some View {
        let recommendation = SleepStagingEstimator.recommendBedtimeWindow(
            goal: dataStore.goal,
            sessions: dataStore.sessions,
            language: l10n.language
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(l10n.t("Recommended Window", pl: "Rekomendowane okno snu"), systemImage: "bed.double.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.indigo)
                Spacer()
                Text("\(recommendation.windowStartFormatted)–\(recommendation.windowEndFormatted)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.indigo)
            }

            Text(recommendation.guidanceText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appleDarkCard(cornerRadius: 20)
    }

    // MARK: - Evening Checklist

    private var eveningChecklistCard: some View {
        let checked = activeCheckedSet

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(l10n.t("Evening Wind-Down Checklist", pl: "Wieczorna checklista"), systemImage: "checklist")
                    .font(.headline)
                Spacer()
                Text("\(checked.count)/\(eveningChecklistItems.count)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(checked.count == eveningChecklistItems.count ? .green : .secondary)
            }

            VStack(spacing: 10) {
                ForEach(eveningChecklistItems, id: \.id) { item in
                    let isDone = checked.contains(item.id)
                    Button {
                        toggleChecklistItem(item.id)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isDone ? .green : .secondary)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(isDone ? .secondary : .primary)
                                    .strikethrough(isDone)

                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: item.symbol)
                                .font(.subheadline)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .appleDarkCard(cornerRadius: 20)
    }

    // MARK: - Morning Routine

    private var morningPlanCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(l10n.t("Morning Routine", pl: "Poranny plan"), systemImage: "sunrise.fill")
                .font(.headline)
                .foregroundStyle(.primary)

            morningStep(
                number: "1",
                title: l10n.t("Finish your sleep session in the Sleep tab", pl: "Zakończ sesję snu w zakładce Sen"),
                detail: l10n.t("Log quality (1–5), energy, and evening factor tags.", pl: "Zapisz ocenę jakości (1–5), energię i tagi czynników.")
            )
            morningStep(
                number: "2",
                title: l10n.t("Get daylight within 15 minutes", pl: "Światło dzienne w ciągu 15 minut"),
                detail: l10n.t("Morning light anchors your circadian rhythm for tonight.", pl: "Naturalne światło stabilizuje rytm dobowy na kolejną noc.")
            )
            morningStep(
                number: "3",
                title: l10n.t("Hydrate before your first coffee", pl: "Nawodnienie przed pierwszą kawą"),
                detail: l10n.t("Keep your caffeine cutoff before \(caffeineCutoffTimeString).", pl: "Pamiętaj o limicie kofeiny do godz. \(caffeineCutoffTimeString).")
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appleDarkCard(cornerRadius: 20)
    }

    private func morningStep(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.black)
                .frame(width: 22, height: 22)
                .background(Color.orange, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Data-Driven Insights

    private var insightsCard: some View {
        let insights = generateInsights()

        return VStack(alignment: .leading, spacing: 12) {
            Label(l10n.t("Insights from Your Data", pl: "Wnioski z Twoich danych"), systemImage: "sparkles")
                .font(.headline)

            if insights.isEmpty {
                Text(
                    l10n.t(
                        "Record your first sleep sessions in the Sleep tab to unlock automatic analysis of caffeine impact, bedtime regularity, and 7-day RHR trends.",
                        pl: "Zapisz pierwsze sesje snu w zakładce Sen, aby zobaczyć automatyczne analizy wpływu kofeiny, regularności i trendu RHR."
                    )
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(insights) { insight in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: insight.symbol)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(insight.tint)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(insight.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(insight.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appleDarkCard(cornerRadius: 20)
    }

    // MARK: - Insight Computation

    private struct SleepInsight: Identifiable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        let tint: Color
    }

    private func generateInsights() -> [SleepInsight] {
        let finished = dataStore.sessions.filter { $0.endDate != nil }
        guard !finished.isEmpty else { return [] }

        var results: [SleepInsight] = []

        let caffeineSessions = finished.filter { session in
            session.tags.contains {
                $0.localizedCaseInsensitiveContains("Caffeine") || $0.localizedCaseInsensitiveContains("Kofeina")
            }
        }
        let noCaffeineSessions = finished.filter { session in
            !session.tags.contains {
                $0.localizedCaseInsensitiveContains("Caffeine") || $0.localizedCaseInsensitiveContains("Kofeina")
            }
        }

        if !caffeineSessions.isEmpty && !noCaffeineSessions.isEmpty {
            let cafHR = caffeineSessions.compactMap(\.averageBPM)
            let noCafHR = noCaffeineSessions.compactMap(\.averageBPM)
            let cafQual = caffeineSessions.compactMap(\.sleepQuality).map(Double.init)
            let noCafQual = noCaffeineSessions.compactMap(\.sleepQuality).map(Double.init)

            var parts: [String] = []
            if !cafHR.isEmpty && !noCafHR.isEmpty {
                let cafAvg = cafHR.reduce(0, +) / Double(cafHR.count)
                let noCafAvg = noCafHR.reduce(0, +) / Double(noCafHR.count)
                let diff = Int((cafAvg - noCafAvg).rounded())
                let sign = diff > 0 ? "+\(diff)" : "\(diff)"
                parts.append(l10n.t("HR \(Int(cafAvg.rounded())) vs \(Int(noCafAvg.rounded())) BPM (\(sign))", pl: "tętno \(Int(cafAvg.rounded())) vs \(Int(noCafAvg.rounded())) BPM (\(sign))"))
            }
            if !cafQual.isEmpty && !noCafQual.isEmpty {
                let q1 = cafQual.reduce(0, +) / Double(cafQual.count)
                let q2 = noCafQual.reduce(0, +) / Double(noCafQual.count)
                parts.append(String(format: l10n.t("quality %.1f vs %.1f/5", pl: "jakość %.1f vs %.1f/5"), q1, q2))
            }

            let detailText = parts.isEmpty
                ? l10n.t(
                    "Logged \(caffeineSessions.count) night(s) with Late Caffeine and \(noCaffeineSessions.count) without. Keep collecting 2A37 HR and ratings to compare.",
                    pl: "Zapisano \(caffeineSessions.count) nocy z tagiem Kofeina i \(noCaffeineSessions.count) bez niego. Zbieraj próbki tętna i oceny, aby porównać."
                )
                : l10n.t(
                    "Late Caffeine (\(caffeineSessions.count)) vs none (\(noCaffeineSessions.count)): \(parts.joined(separator: ", ")).",
                    pl: "Noce z Kofeiną (\(caffeineSessions.count)) vs bez (\(noCaffeineSessions.count)): \(parts.joined(separator: ", "))."
                )

            results.append(
                SleepInsight(
                    id: "caffeine",
                    title: l10n.t("Caffeine Impact on Sleep", pl: "Wpływ kofeiny na sen"),
                    detail: detailText,
                    symbol: "cup.and.saucer.fill",
                    tint: .orange
                )
            )
        } else {
            results.append(
                SleepInsight(
                    id: "caffeine-pending",
                    title: l10n.t("Caffeine Comparison Pending", pl: "Porównanie kofeiny w toku"),
                    detail: l10n.t(
                        "Tag nights with \"Late Caffeine\" in the morning check-in to compare overnight HR and quality against caffeine-free nights.",
                        pl: "Oznaczaj noce tagiem „Kofeina”, aby aplikacja porównała tętno nocne i jakość snu względem nocy bez kofeiny."
                    ),
                    symbol: "cup.and.saucer.fill",
                    tint: .secondary
                )
            )
        }

        let recommendation = SleepStagingEstimator.recommendBedtimeWindow(
            goal: dataStore.goal,
            sessions: dataStore.sessions,
            language: l10n.language
        )
        if let rounded = recommendation.averageDeviationMinutes {
            let direction: String
            if abs(rounded) <= 5 {
                direction = l10n.t("very close to your \(dataStore.goal.formattedBedtime) target", pl: "bardzo blisko celu (\(dataStore.goal.formattedBedtime))")
            } else if rounded > 0 {
                direction = l10n.t("an average of \(rounded)m later than target (\(dataStore.goal.formattedBedtime))", pl: "średnio o \(rounded) min później niż cel (\(dataStore.goal.formattedBedtime))")
            } else {
                direction = l10n.t("an average of \(abs(rounded))m earlier than target (\(dataStore.goal.formattedBedtime))", pl: "średnio o \(abs(rounded)) min wcześniej niż cel (\(dataStore.goal.formattedBedtime))")
            }

            results.append(
                SleepInsight(
                    id: "bedtime-deviation",
                    title: l10n.t("Bedtime Offset", pl: "Odchylenie od godziny snu"),
                    detail: l10n.t(
                        "You go to sleep \(direction) across \(recommendation.analyzedNightsCount) recent night(s).",
                        pl: "Kładziesz się \(direction) na podstawie \(recommendation.analyzedNightsCount) ostatnich nocy."
                    ),
                    symbol: "clock.arrow.circlepath",
                    tint: abs(rounded) <= 20 ? .green : .indigo
                )
            )
        }

        let stats7 = dataStore.last7DaysStatistics
        let stats30 = dataStore.last30DaysStatistics
        let rawFinished = finished.filter(\.isRawBLEMeasurement)
        if let rhr7 = stats7.lowestRestingHeartRate {
            let trendText = rhrTrendSummary(
                last7Sessions: sessionsInLastDays(7, from: rawFinished),
                fallbackRHR7: rhr7,
                rhr30: stats30.lowestRestingHeartRate
            )
            results.append(
                SleepInsight(
                    id: "rhr-trend",
                    title: l10n.t("7-Day RHR Trend (Raw 2A37)", pl: "Trend RHR (7 dni, surowe 2A37)"),
                    detail: trendText,
                    symbol: "arrow.down.circle.fill",
                    tint: .red
                )
            )
        }

        if let avgMin = stats7.averageDurationMinutes {
            let avgRounded = Int(avgMin.rounded())
            let diff = avgRounded - dataStore.goal.targetDurationMinutes
            let diffLabel = diff >= 0
                ? l10n.t("+\(diff)m vs target", pl: "+\(diff) min względem celu")
                : l10n.t("\(diff)m vs target", pl: "\(diff) min względem celu")
            let avgStr = SleepFormatters.duration(minutes: avgRounded, language: l10n.language)
            results.append(
                SleepInsight(
                    id: "duration-7d",
                    title: l10n.t("7-Day Sleep Duration", pl: "Czas snu z ostatnich 7 dni"),
                    detail: l10n.t("Averaging \(avgStr) (\(diffLabel)).", pl: "Średnio \(avgStr) (\(diffLabel))."),
                    symbol: "bed.double.fill",
                    tint: diff >= -15 ? .green : .orange
                )
            )
        }

        return results
    }

    private func sessionsInLastDays(_ days: Int, from sessions: [SleepSession]) -> [SleepSession] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        return sessions.filter { $0.startDate >= cutoff }.sorted { $0.startDate < $1.startDate }
    }

    private func rhrTrendSummary(last7Sessions: [SleepSession], fallbackRHR7: Int, rhr30: Int?) -> String {
        let sessionMins = last7Sessions.compactMap(\.minBPM)
        if sessionMins.count >= 4 {
            let mid = sessionMins.count / 2
            let early = sessionMins.prefix(mid)
            let recent = sessionMins.suffix(sessionMins.count - mid)
            let earlyAvg = Double(early.reduce(0, +)) / Double(early.count)
            let recentAvg = Double(recent.reduce(0, +)) / Double(recent.count)
            let delta = Int((recentAvg - earlyAvg).rounded())
            if delta < 0 {
                return l10n.t(
                    "7-day lowest RHR is \(fallbackRHR7) BPM. Mean nightly minimum dropped by \(abs(delta)) BPM vs earlier this week.",
                    pl: "Najniższe nocne RHR z 7 dni to \(fallbackRHR7) BPM. Średnie minimum spada o \(abs(delta)) BPM względem początku tygodnia."
                )
            } else if delta > 0 {
                return l10n.t(
                    "7-day lowest RHR is \(fallbackRHR7) BPM. Mean nightly minimum rose by \(delta) BPM vs earlier this week.",
                    pl: "Najniższe nocne RHR z 7 dni to \(fallbackRHR7) BPM. Średnie minimum wzrosło o \(delta) BPM względem początku tygodnia."
                )
            }
            return l10n.t(
                "7-day lowest RHR is \(fallbackRHR7) BPM — steady across the week.",
                pl: "Najniższe nocne RHR z 7 dni to \(fallbackRHR7) BPM — poziom stabilny w całym tygodniu."
            )
        }

        if let rhr30 {
            return l10n.t(
                "7-day lowest nocturnal RHR: \(fallbackRHR7) BPM (30-day lowest: \(rhr30) BPM).",
                pl: "Najniższe nocne RHR z ostatnich 7 dni: \(fallbackRHR7) BPM (30 dni: \(rhr30) BPM)."
            )
        }
        return l10n.t(
            "7-day lowest nocturnal RHR: \(fallbackRHR7) BPM.",
            pl: "Najniższe nocne RHR z ostatnich 7 dni: \(fallbackRHR7) BPM."
        )
    }

    // MARK: - Bindings & Daily Checklist

    private var bedtimeBinding: Binding<Date> {
        Binding(
            get: {
                var components = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                components.hour = dataStore.goal.targetBedtimeHour
                components.minute = dataStore.goal.targetBedtimeMinute
                return Calendar.current.date(from: components) ?? Date()
            },
            set: { newDate in
                let comp = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                dataStore.goal.targetBedtimeHour = comp.hour ?? 23
                dataStore.goal.targetBedtimeMinute = comp.minute ?? 0
            }
        )
    }

    private var durationBinding: Binding<Int> {
        Binding(
            get: { dataStore.goal.targetDurationMinutes },
            set: { dataStore.goal.targetDurationMinutes = $0 }
        )
    }

    private var caffeineBinding: Binding<Int> {
        Binding(
            get: { dataStore.goal.caffeineCutoffHoursBeforeBed },
            set: { dataStore.goal.caffeineCutoffHoursBeforeBed = $0 }
        )
    }

    private var caffeineCutoffTimeString: String {
        let totalMinutes = dataStore.goal.targetBedtimeHour * 60 + dataStore.goal.targetBedtimeMinute
        let cutoffMinutes = (totalMinutes - dataStore.goal.caffeineCutoffHoursBeforeBed * 60 + 1440) % 1440
        return String(format: "%02d:%02d", cutoffMinutes / 60, cutoffMinutes % 60)
    }

    private var todayKey: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private var activeCheckedSet: Set<String> {
        guard storedChecklistDate == todayKey, !storedChecklistIDs.isEmpty else { return [] }
        return Set(storedChecklistIDs.split(separator: ",").map(String.init))
    }

    private func resetChecklistIfNewDay() {
        let today = todayKey
        if storedChecklistDate != today {
            storedChecklistDate = today
            storedChecklistIDs = ""
        }
    }

    private func toggleChecklistItem(_ id: String) {
        resetChecklistIfNewDay()
        var current = activeCheckedSet
        if current.contains(id) {
            current.remove(id)
        } else {
            current.insert(id)
        }
        withAnimation(
            reduceMotion
                ? .easeInOut(duration: 0.15)
                : .spring(response: 0.3, dampingFraction: 1.0)
        ) {
            storedChecklistIDs = current.sorted().joined(separator: ",")
        }
    }
}
