import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var dataStore: DataStore
    @EnvironmentObject private var healthKitManager: HealthKitManager
    @EnvironmentObject private var l10n: LocalizationManager

    @AppStorage("fit3pulse.sideloadlyLastInstallTimestamp") private var lastInstallTimestamp: Double = 0

    @State private var exportedURL: URL?
    @State private var isImporterPresented = false
    @State private var isExternalImportPresented = false
    @State private var isLanguagePickerPresented = false
    @State private var showEntitlementDiagnostics = false
    @State private var pendingOverwriteImport = false
    @State private var pendingOverwriteURL: URL?
    @State private var showOverwriteConfirm = false
    @State private var feedbackMessage: String?
    @State private var isErrorFeedback = false

    private static let sideloadlyValidityDays = 7

    var body: some View {
        NavigationStack {
            Form {
                languageSection
                backupSection
                healthKitSection
                sideloadlySection
                databaseSection
                disclaimerSection
            }
            .navigationTitle(l10n.t("Settings", pl: "Ustawienia"))
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                if lastInstallTimestamp == 0 {
                    lastInstallTimestamp = Date().timeIntervalSince1970
                }
                refreshExportURL()
            }
            .sheet(isPresented: $isExternalImportPresented) {
                ExternalSleepImportView()
                    .environmentObject(dataStore)
                    .environmentObject(l10n)
            }
            .sheet(isPresented: $isLanguagePickerPresented) {
                LanguagePickerView(isModalFromSettings: true)
                    .environmentObject(l10n)
            }
            .fileImporter(
                isPresented: $isImporterPresented,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                handleImportSelection(result)
            }
            .confirmationDialog(
                l10n.t("Overwrite all local data?", pl: "Nadpisać wszystkie lokalne dane?"),
                isPresented: $showOverwriteConfirm,
                titleVisibility: .visible
            ) {
                Button(l10n.t("Overwrite with Backup", pl: "Nadpisz dane kopią"), role: .destructive) {
                    if let url = pendingOverwriteURL {
                        performImport(from: url, overwrite: true)
                    }
                    pendingOverwriteURL = nil
                }
                Button(l10n.t("Cancel", pl: "Anuluj"), role: .cancel) {
                    pendingOverwriteURL = nil
                }
            } message: {
                Text(
                    l10n.t(
                        "Your existing sleep sessions and goal will be replaced with the contents of the selected JSON backup.",
                        pl: "Obecne sesje i cel snu zostaną zastąpione zawartością wybranego pliku JSON."
                    )
                )
            }
        }
    }

    // MARK: - Language Selection

    private var languageSection: some View {
        Section {
            Picker(l10n.t("App Language", pl: "Język aplikacji"), selection: $l10n.language) {
                ForEach(AppLanguage.allCases) { option in
                    Text("\(option.flag) \(option.nativeName)").tag(option)
                }
            }
            .pickerStyle(.segmented)

            Button {
                isLanguagePickerPresented = true
            } label: {
                Label(
                    l10n.t("Open Flag Language Picker", pl: "Otwórz wybór języka (Flagi)"),
                    systemImage: "globe"
                )
            }
        } header: {
            Text(l10n.t("Language • Język", pl: "Język • Language"))
        }
    }

    // MARK: - Backup & Restore

    private var backupSection: some View {
        Section {
            if let url = exportedURL {
                ShareLink(
                    item: url,
                    preview: SharePreview(
                        url.lastPathComponent,
                        image: Image(systemName: "doc.text")
                    )
                ) {
                    Label(l10n.t("Export Backup (.json)", pl: "Eksportuj kopię zapasową (.json)"), systemImage: "square.and.arrow.up")
                }
            } else {
                Button {
                    refreshExportURL()
                } label: {
                    Label(l10n.t("Prepare Backup (.json)", pl: "Przygotuj kopię zapasową (.json)"), systemImage: "square.and.arrow.up")
                }
            }

            Button {
                pendingOverwriteImport = false
                isImporterPresented = true
            } label: {
                Label(l10n.t("Import & Merge Backup (.json)", pl: "Importuj i połącz kopię (.json)"), systemImage: "square.and.arrow.down")
            }

            Button(role: .destructive) {
                pendingOverwriteImport = true
                isImporterPresented = true
            } label: {
                Label(l10n.t("Import & Overwrite All Data", pl: "Importuj i nadpisz wszystkie dane"), systemImage: "arrow.triangle.2.circlepath")
            }

            Button {
                isExternalImportPresented = true
            } label: {
                Label(l10n.t("Import External Summaries (JSON/CSV)", pl: "Importuj zewnętrzne podsumowania (JSON/CSV)"), systemImage: "doc.badge.plus")
            }

            if let feedbackMessage {
                Label(
                    feedbackMessage,
                    systemImage: isErrorFeedback ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                )
                .font(.footnote)
                .foregroundStyle(isErrorFeedback ? .red : .green)
            }
        } header: {
            Text(l10n.t("Backup & Restore", pl: "Kopia zapasowa"))
        } footer: {
            Text(
                l10n.t(
                    "Export a JSON backup to Files or iCloud Drive before refreshing the app. Merge imports deduplicate sessions by UUID so no nights are lost across 7-day Sideloadly re-signs.",
                    pl: "Wyeksportuj plik JSON do aplikacji Pliki lub iCloud Drive przed ponownym podpisaniem. Import z łączeniem deduplikuje sesje po UUID."
                )
            )
        }
    }

    // MARK: - Apple Health (HealthKit)

    private var healthKitSection: some View {
        Section {
            HStack {
                Label(
                    l10n.t("Connection Status", pl: "Status połączenia"),
                    systemImage: healthKitManager.isAuthorized ? "heart.text.square.fill" : "heart.text.square"
                )
                .foregroundStyle(healthKitManager.isAuthorized ? .green : .secondary)
                Spacer()
                Text(healthKitStatusText)
                    .font(.subheadline)
                    .foregroundStyle(healthKitManager.isAuthorized ? .green : .secondary)
            }

            Button {
                Task {
                    await healthKitManager.requestAuthorization()
                }
            } label: {
                HStack {
                    Label(l10n.t("Connect Apple Health", pl: "Połącz z Apple Zdrowie"), systemImage: "heart.fill")
                        .foregroundStyle(.red)
                    Spacer()
                    if healthKitManager.isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
            .disabled(healthKitManager.isWorking || !healthKitManager.isAvailable)

            if let statusMessage = healthKitManager.statusMessage {
                Label(
                    statusMessage,
                    systemImage: healthKitManager.isErrorStatus ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                )
                .font(.footnote)
                .foregroundStyle(healthKitManager.isErrorStatus ? .orange : .green)
            }

            Toggle(l10n.t("Entitlement Diagnostics", pl: "Diagnostyka entitlements"), isOn: $showEntitlementDiagnostics)
                .onChange(of: showEntitlementDiagnostics) { _, isOn in
                    if isOn {
                        healthKitManager.refreshAuthorizationStatus()
                    }
                }

            if showEntitlementDiagnostics {
                LabeledContent("HKHealthStore", value: healthKitManager.isAvailable ? l10n.t("Available", pl: "Dostępny") : l10n.t("Unavailable", pl: "Niedostępny"))
                LabeledContent(l10n.t("HealthKit Entitlement", pl: "Entitlement HealthKit"), value: healthKitManager.entitlementStatus.label)
                LabeledContent(l10n.t("Sleep (.sleepAnalysis)", pl: "Zapis snu (.sleepAnalysis)"), value: HealthKitManager.describeAuthorization(healthKitManager.sleepAuthStatus))
                LabeledContent(l10n.t("Heart Rate (.heartRate)", pl: "Zapis tętna (.heartRate)"), value: HealthKitManager.describeAuthorization(healthKitManager.heartRateAuthStatus))
            }
        } header: {
            Text(l10n.t("Apple Health (Optional)", pl: "Apple Zdrowie (opcjonalne)"))
        } footer: {
            Text(
                l10n.t(
                    "HealthKit integration is optional. Free Apple ID profiles used with Sideloadly, AltStore, or SideStore do not support the HealthKit entitlement—your sleep data stays safe in local JSON.",
                    pl: "Integracja jest opcjonalna. Darmowe profile Apple ID (Sideloadly, AltStore, SideStore) nie obsługują uprawnienia HealthKit — Twoje dane pozostają bezpieczne w lokalnym JSON."
                )
            )
        }
    }

    private var healthKitStatusText: String {
        if !healthKitManager.isAvailable {
            return l10n.t("Unavailable", pl: "Niedostępne")
        }
        return healthKitManager.isAuthorized
            ? l10n.t("Connected", pl: "Połączono")
            : l10n.t("Not Connected", pl: "Niepołączono")
    }

    // MARK: - Sideloadly 7-Day Refresh Tracker

    private var sideloadlySection: some View {
        let info = sideloadlyStatus

        return Section {
            DatePicker(
                l10n.t("Last sideloaded", pl: "Data ostatniego wgrania"),
                selection: lastInstallDateBinding,
                in: ...Date(),
                displayedComponents: .date
            )

            HStack {
                Label(l10n.t("Time until re-sign", pl: "Pozostało do odświeżenia"), systemImage: info.symbol)
                    .foregroundStyle(info.tint)
                Spacer()
                Text(info.remainingText)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(info.tint)
            }

            LabeledContent(l10n.t("Expires on", pl: "Wygasa dnia"), value: SleepFormatters.stringDate(info.expirationDate, language: l10n.language))

            Button(l10n.t("Refreshed Today", pl: "Odświeżono dzisiaj")) {
                lastInstallTimestamp = Date().timeIntervalSince1970
            }
        } header: {
            Text(l10n.t("7-Day Sideload Limit", pl: "Limit 7 dni (Sideloadly)"))
        } footer: {
            Text(
                l10n.t(
                    "Free Apple ID signing certificates expire every 7 days in Sideloadly, AltStore, and SideStore. Export a JSON backup before re-signing or reinstalling.",
                    pl: "Darmowy profil Apple ID wygasa co 7 dni w Sideloadly, AltStore i SideStore. Przed odświeżeniem zawsze wyeksportuj kopię zapasową JSON."
                )
            )
        }
    }

    // MARK: - Local Database

    private var databaseSection: some View {
        let totalSamples = dataStore.sessions.reduce(0) { $0 + $1.samples.count }

        return Section(l10n.t("Local Storage", pl: "Lokalna baza danych")) {
            LabeledContent(l10n.t("Database file", pl: "Plik bazy"), value: DataStore.dataFileName)
            LabeledContent(l10n.t("Saved sessions", pl: "Zapisane sesje"), value: "\(dataStore.sessions.count)")
            LabeledContent(l10n.t("Heart rate samples", pl: "Próbki tętna"), value: "\(totalSamples)")
            if let savedAt = dataStore.lastSavedAt {
                LabeledContent(l10n.t("Last saved", pl: "Ostatni zapis"), value: SleepFormatters.stringDateTime(savedAt, language: l10n.language))
            }
        }
    }

    // MARK: - Disclaimer

    private var disclaimerSection: some View {
        Section(l10n.t("About & Scientific Disclaimer", pl: "O aplikacji i zastrzeżenia")) {
            Text(
                l10n.t(
                    "Fit3Pulse reads standard unencrypted GATT Heart Rate Service (180D / 2A37) notifications from Samsung Galaxy Fit3 (SM-R390). Sleep stages, nadir, and 0–100 Sleep Scores are heuristic estimates derived solely from heart rate and skin-contact flags—not official Samsung Health staging, EEG/PSG, or HRV/RR intervals.",
                    pl: "Fit3Pulse odczytuje standardowe nieszyfrowane powiadomienia GATT Heart Rate Service (180D / 2A37) z opaski Samsung Galaxy Fit3 (SM-R390). Fazy snu, nadir i ocena 0–100 są wyłącznie szacunkami z tętna i flag kontaktu ze skórą — nie są oficjalnymi fazami Samsung Health, EEG/PSG ani HRV/RR."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Text(
                l10n.t(
                    "All data stays locally on your device with zero telemetry or cloud backend. Fit3Pulse is not affiliated with Samsung or Apple and is not a medical device.",
                    pl: "Wszystkie dane pozostają wyłącznie na urządzeniu bez telemetrii ani serwera. Aplikacja nie jest powiązana z firmami Samsung ani Apple i nie jest wyrobem medycznym."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Helpers

    private var lastInstallDateBinding: Binding<Date> {
        Binding(
            get: {
                let ts = lastInstallTimestamp == 0 ? Date().timeIntervalSince1970 : lastInstallTimestamp
                return Date(timeIntervalSince1970: ts)
            },
            set: { newDate in
                lastInstallTimestamp = newDate.timeIntervalSince1970
            }
        )
    }

    private var sideloadlyStatus: (remainingText: String, expirationDate: Date, tint: Color, symbol: String) {
        let calendar = Calendar.current
        let installDate = lastInstallDateBinding.wrappedValue
        let startDay = calendar.startOfDay(for: installDate)
        let today = calendar.startOfDay(for: Date())
        let expiration = calendar.date(byAdding: .day, value: Self.sideloadlyValidityDays, to: startDay) ?? installDate
        let daysLeft = calendar.dateComponents([.day], from: today, to: expiration).day ?? 0

        if daysLeft <= 0 {
            return (l10n.t("Expired (0 days)", pl: "Wygasło (0 dni)"), expiration, .red, "exclamationmark.triangle.fill")
        } else if daysLeft <= 2 {
            let unitEN = daysLeft == 1 ? "day" : "days"
            let unitPL = daysLeft == 1 ? "dzień" : "dni"
            return ("\(daysLeft) \(l10n.t(unitEN, pl: unitPL))", expiration, .orange, "clock.badge.exclamationmark")
        } else {
            return ("\(daysLeft) \(l10n.t("days", pl: "dni"))", expiration, .green, "checkmark.shield.fill")
        }
    }

    private func refreshExportURL() {
        exportedURL = dataStore.exportBackupURL()
    }

    private func handleImportSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            if pendingOverwriteImport {
                pendingOverwriteURL = url
                showOverwriteConfirm = true
            } else {
                performImport(from: url, overwrite: false)
            }
        case .failure(let error):
            feedbackMessage = l10n.t(
                "No file selected: \(error.localizedDescription)",
                pl: "Nie wybrano pliku: \(error.localizedDescription)"
            )
            isErrorFeedback = true
        }
    }

    private func performImport(from url: URL, overwrite: Bool) {
        do {
            let summary = try dataStore.importBackup(from: url, overwrite: overwrite)
            refreshExportURL()
            isErrorFeedback = false
            if summary.didOverwrite {
                feedbackMessage = l10n.t(
                    "Database overwritten. Imported \(summary.importedCount) session(s).",
                    pl: "Nadpisano bazę. Zaimportowano \(summary.importedCount) sesji."
                )
            } else {
                feedbackMessage = l10n.t(
                    "Merged backup: added/updated \(summary.importedCount), skipped duplicates: \(summary.skippedDuplicateCount).",
                    pl: "Połączono kopię: dodano/zaktualizowano \(summary.importedCount), pominięto duplikaty: \(summary.skippedDuplicateCount)."
                )
            }
        } catch {
            isErrorFeedback = true
            feedbackMessage = error.localizedDescription
        }
    }
}
