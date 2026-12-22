import SwiftUI
import UniformTypeIdentifiers

/// Importer for external sleep summaries from simple JSON or CSV files/text (tagged Source: Import).
struct ExternalSleepImportView: View {
    @EnvironmentObject private var dataStore: DataStore
    @EnvironmentObject private var l10n: LocalizationManager
    @Environment(\.dismiss) private var dismiss

    @State private var rawInputText = ""
    @State private var parsedSessions: [SleepSession] = []
    @State private var parseErrorMessage: String?
    @State private var importResultMessage: String?
    @State private var isFileImporterPresented = false

    private static let sampleCSV = """
    date,duration_minutes,deep_minutes,light_minutes,rem_minutes,awake_minutes,source
    2026-12-20 23:15,455,82,250,95,28,Samsung Health
    2026-12-21 23:40,420,70,235,88,27,Notes
    """

    private static let sampleJSON = """
    [
      {
        "date": "2026-12-20 23:15",
        "duration_minutes": 455,
        "deep_minutes": 82,
        "light_minutes": 250,
        "rem_minutes": 95,
        "awake_minutes": 28,
        "source": "Samsung Health"
      }
    ]
    """

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        isFileImporterPresented = true
                    } label: {
                        Label(l10n.t("Load JSON or CSV File", pl: "Wczytaj plik JSON lub CSV"), systemImage: "doc.badge.plus")
                    }

                    HStack {
                        Button(l10n.t("Sample CSV", pl: "Przykład CSV")) {
                            rawInputText = Self.sampleCSV
                            parseInput()
                        }
                        .font(.caption.weight(.medium))

                        Spacer()

                        Button(l10n.t("Sample JSON", pl: "Przykład JSON")) {
                            rawInputText = Self.sampleJSON
                            parseInput()
                        }
                        .font(.caption.weight(.medium))

                        Spacer()

                        Button(l10n.t("Clear", pl: "Wyczyść"), role: .destructive) {
                            rawInputText = ""
                            parsedSessions = []
                            parseErrorMessage = nil
                            importResultMessage = nil
                        }
                        .font(.caption.weight(.medium))
                    }
                } header: {
                    Text(l10n.t("File or Text Input", pl: "Źródło pliku lub tekstu"))
                } footer: {
                    Text(
                        l10n.t(
                            "Imported nights are tagged as \"Source: Import\" and are excluded from raw 2A37 night HR and RHR statistics.",
                            pl: "Zaimportowane noce otrzymają oznaczenie „źródło: import” i nie są mieszane ze statystykami tętna RHR z surowego 2A37."
                        )
                    )
                }

                Section(l10n.t("Paste JSON or CSV", pl: "Wklej JSON lub CSV")) {
                    TextEditor(text: $rawInputText)
                        .font(.caption.monospaced())
                        .frame(minHeight: 140)
                        .onChange(of: rawInputText) { _, _ in
                            importResultMessage = nil
                            parseInput()
                        }

                    Text(
                        l10n.t(
                            "Supported fields: date, duration_minutes, optional deep_minutes, light_minutes, rem_minutes, awake_minutes, source (PL aliases also supported).",
                            pl: "Obsługiwane pola: data/date, czas_trwania_min/duration_minutes, opcjonalnie gleboki_min, plytki_min, rem_min, czuwanie_min, zrodlo."
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                if let parseErrorMessage {
                    Section {
                        Label(parseErrorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }

                if !parsedSessions.isEmpty {
                    Section(l10n.t("Preview (\(parsedSessions.count))", pl: "Podgląd (\(parsedSessions.count))")) {
                        ForEach(parsedSessions) { session in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(SleepFormatters.stringDateTime(session.startDate, language: l10n.language))
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    if let minutes = session.durationMinutes {
                                        Text(SleepFormatters.duration(minutes: minutes, language: l10n.language))
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.teal)
                                    }
                                }

                                HStack(spacing: 8) {
                                    Text(session.source.badgeLabel(for: l10n.language))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.teal)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.teal.opacity(0.16), in: Capsule())

                                    if let stages = session.importedStages, stages.hasAnyValue {
                                        Text(stageSummaryText(stages))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        Button {
                            let result = dataStore.addExternalImportedSessions(parsedSessions)
                            importResultMessage = l10n.t(
                                "Added \(result.added) night(s) (skipped duplicates: \(result.skipped)).",
                                pl: "Dodano \(result.added) nocy (pominięto duplikaty: \(result.skipped))."
                            )
                        } label: {
                            Label(
                                l10n.t("Import \(parsedSessions.count) Night(s) to History", pl: "Importuj \(parsedSessions.count) nocy do historii"),
                                systemImage: "square.and.arrow.down.fill"
                            )
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                }

                if let importResultMessage {
                    Section {
                        Label(importResultMessage, systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }
            }
            .navigationTitle(l10n.t("Import Summaries", pl: "Import podsumowań"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.t("Done", pl: "Zamknij")) {
                        dismiss()
                    }
                }
            }
            .fileImporter(
                isPresented: $isFileImporterPresented,
                allowedContentTypes: [.json, .commaSeparatedText, .plainText],
                allowsMultipleSelection: false
            ) { result in
                loadFromFile(result)
            }
        }
    }

    // MARK: - Loading & Parsing

    private func loadFromFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                rawInputText = try String(contentsOf: url, encoding: .utf8)
                parseInput()
            } catch {
                parseErrorMessage = l10n.t(
                    "Failed to read file: \(error.localizedDescription)",
                    pl: "Nie udało się odczytać pliku: \(error.localizedDescription)"
                )
            }
        case .failure(let error):
            parseErrorMessage = l10n.t(
                "No file selected: \(error.localizedDescription)",
                pl: "Nie wybrano pliku: \(error.localizedDescription)"
            )
        }
    }

    private func parseInput() {
        let trimmed = rawInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            parsedSessions = []
            parseErrorMessage = nil
            return
        }

        do {
            if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
                parsedSessions = try ExternalSleepParser.parseJSON(trimmed)
            } else {
                parsedSessions = try ExternalSleepParser.parseCSV(trimmed)
            }
            parseErrorMessage = parsedSessions.isEmpty
                ? l10n.t("No valid sleep entries found.", pl: "Nie znaleziono poprawnych wpisów snu.")
                : nil
        } catch {
            parsedSessions = []
            parseErrorMessage = error.localizedDescription
        }
    }

    private func stageSummaryText(_ stages: ImportedStageMinutes) -> String {
        var parts: [String] = []
        if let deep = stages.deepMinutes { parts.append(l10n.t("D:\(deep)m", pl: "Gł:\(deep)m")) }
        if let light = stages.lightMinutes { parts.append(l10n.t("L:\(light)m", pl: "Pł:\(light)m")) }
        if let rem = stages.remMinutes { parts.append("REM:\(rem)m") }
        if let awake = stages.awakeMinutes { parts.append(l10n.t("W:\(awake)m", pl: "Cz:\(awake)m")) }
        return parts.joined(separator: " ")
    }
}

// MARK: - JSON / CSV Parser

private enum ExternalImportParserError: LocalizedError {
    case invalidEncoding
    case invalidJSON
    case emptyRows
    case invalidRow(Int, String)

    var errorDescription: String? {
        let l10n = LocalizationManager.shared
        switch self {
        case .invalidEncoding:
            return l10n.t("Invalid text encoding.", pl: "Nieprawidłowe kodowanie tekstu.")
        case .invalidJSON:
            return l10n.t(
                "Could not decode JSON. Expected an object or array containing date and duration_minutes.",
                pl: "Nie udało się odczytać JSON. Oczekiwano obiektu lub tablicy z polami data i czas_trwania_min."
            )
        case .emptyRows:
            return l10n.t("No data rows found to import.", pl: "Brak wierszy z danymi do zaimportowania.")
        case .invalidRow(let line, let reason):
            return l10n.t("Row \(line): \(reason)", pl: "Wiersz \(line): \(reason)")
        }
    }
}

private enum ExternalSleepParser {
    private struct FlexibleRow: Decodable {
        let dateString: String?
        let durationMinutes: Int?
        let deepMinutes: Int?
        let lightMinutes: Int?
        let remMinutes: Int?
        let awakeMinutes: Int?
        let sourceLabel: String?
        let notes: String?

        enum CodingKeys: String, CodingKey {
            case data, date, startDate
            case czas_trwania_min, czas_trwania, czasTrwania, durationMinutes, duration_minutes, duration
            case gleboki_min, gleboki, deepMinutes, deep_minutes, deep
            case plytki_min, plytki, lightMinutes, light_minutes, light
            case rem_min, rem, remMinutes, rem_minutes
            case czuwanie_min, czuwanie, awakeMinutes, awake_minutes, awake
            case zrodlo, source
            case notatka, notes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            dateString = Self.firstString(in: c, keys: [.date, .data, .startDate])
            durationMinutes = Self.firstInt(in: c, keys: [.durationMinutes, .duration_minutes, .duration, .czas_trwania_min, .czas_trwania, .czasTrwania])
            deepMinutes = Self.firstInt(in: c, keys: [.deepMinutes, .deep_minutes, .deep, .gleboki_min, .gleboki])
            lightMinutes = Self.firstInt(in: c, keys: [.lightMinutes, .light_minutes, .light, .plytki_min, .plytki])
            remMinutes = Self.firstInt(in: c, keys: [.remMinutes, .rem_minutes, .rem, .rem_min])
            awakeMinutes = Self.firstInt(in: c, keys: [.awakeMinutes, .awake_minutes, .awake, .czuwanie_min, .czuwanie])
            sourceLabel = Self.firstString(in: c, keys: [.source, .zrodlo])
            notes = Self.firstString(in: c, keys: [.notes, .notatka])
        }

        private static func firstString(in container: KeyedDecodingContainer<CodingKeys>, keys: [CodingKeys]) -> String? {
            for key in keys {
                if let val = try? container.decodeIfPresent(String.self, forKey: key), !val.isEmpty {
                    return val
                }
            }
            return nil
        }

        private static func firstInt(in container: KeyedDecodingContainer<CodingKeys>, keys: [CodingKeys]) -> Int? {
            for key in keys {
                if let val = try? container.decodeIfPresent(Int.self, forKey: key) {
                    return val
                }
                if let dbl = try? container.decodeIfPresent(Double.self, forKey: key) {
                    return Int(dbl.rounded())
                }
                if let str = try? container.decodeIfPresent(String.self, forKey: key), let parsed = Int(str.trimmingCharacters(in: .whitespaces)) {
                    return parsed
                }
            }
            return nil
        }
    }

    static func parseJSON(_ text: String) throws -> [SleepSession] {
        guard let data = text.data(using: .utf8) else {
            throw ExternalImportParserError.invalidEncoding
        }

        let decoder = JSONDecoder()
        let rows: [FlexibleRow]
        if let array = try? decoder.decode([FlexibleRow].self, from: data) {
            rows = array
        } else if let single = try? decoder.decode(FlexibleRow.self, from: data) {
            rows = [single]
        } else {
            throw ExternalImportParserError.invalidJSON
        }

        let l10n = LocalizationManager.shared
        var sessions: [SleepSession] = []
        for (idx, row) in rows.enumerated() {
            guard let dateStr = row.dateString, let startDate = parseDate(dateStr) else {
                throw ExternalImportParserError.invalidRow(idx + 1, l10n.t("missing or invalid date format.", pl: "brak lub błędny format pola data."))
            }
            guard let duration = row.durationMinutes, duration > 0 else {
                throw ExternalImportParserError.invalidRow(idx + 1, l10n.t("missing positive duration in minutes.", pl: "brak poprawnego czasu trwania w minutach."))
            }

            sessions.append(
                buildSession(
                    startDate: startDate,
                    durationMinutes: duration,
                    deep: row.deepMinutes,
                    light: row.lightMinutes,
                    rem: row.remMinutes,
                    awake: row.awakeMinutes,
                    sourceLabel: row.sourceLabel,
                    userNote: row.notes
                )
            )
        }
        return sessions
    }

    static func parseCSV(_ text: String) throws -> [SleepSession] {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else {
            throw ExternalImportParserError.emptyRows
        }

        let delimiter: Character = lines[0].contains(";") ? ";" : ","
        let firstCols = splitCSVLine(lines[0], delimiter: delimiter).map { $0.lowercased() }
        let hasHeader = firstCols.contains { $0.contains("data") || $0.contains("date") || $0.contains("czas") || $0.contains("duration") }

        let headers: [String]
        let dataStartIndex: Int
        if hasHeader {
            headers = firstCols
            dataStartIndex = 1
        } else {
            headers = ["date", "duration_minutes", "deep_minutes", "light_minutes", "rem_minutes", "awake_minutes", "source"]
            dataStartIndex = 0
        }

        guard dataStartIndex < lines.count else {
            throw ExternalImportParserError.emptyRows
        }

        let l10n = LocalizationManager.shared
        var sessions: [SleepSession] = []
        for lineIndex in dataStartIndex..<lines.count {
            let cols = splitCSVLine(lines[lineIndex], delimiter: delimiter)
            let rowDict = Dictionary(
                zip(headers, cols),
                uniquingKeysWith: { first, _ in first }
            )

            let dateValue = value(in: rowDict, keys: ["date", "data", "startdate"]) ?? cols.first
            guard let dateValue, let startDate = parseDate(dateValue) else {
                throw ExternalImportParserError.invalidRow(lineIndex + 1, l10n.t("unrecognized date.", pl: "nie rozpoznano daty."))
            }

            let durationStr = value(in: rowDict, keys: ["duration_minutes", "durationminutes", "duration", "czas_trwania_min", "czas_trwania", "czastrwania"])
                ?? (cols.count > 1 ? cols[1] : nil)
            guard let durationStr, let duration = Int(durationStr.trimmingCharacters(in: .whitespaces)), duration > 0 else {
                throw ExternalImportParserError.invalidRow(lineIndex + 1, l10n.t("invalid duration (minutes).", pl: "nieprawidłowy czas trwania (min)."))
            }

            let deep = intValue(in: rowDict, keys: ["deep_minutes", "deepminutes", "deep", "gleboki_min", "gleboki"])
            let light = intValue(in: rowDict, keys: ["light_minutes", "lightminutes", "light", "plytki_min", "plytki"])
            let rem = intValue(in: rowDict, keys: ["rem_minutes", "remminutes", "rem", "rem_min"])
            let awake = intValue(in: rowDict, keys: ["awake_minutes", "awakeminutes", "awake", "czuwanie_min", "czuwanie"])
            let src = value(in: rowDict, keys: ["source", "zrodlo"])

            sessions.append(
                buildSession(
                    startDate: startDate,
                    durationMinutes: duration,
                    deep: deep,
                    light: light,
                    rem: rem,
                    awake: awake,
                    sourceLabel: src,
                    userNote: nil
                )
            )
        }

        return sessions
    }

    private static func buildSession(
        startDate: Date,
        durationMinutes: Int,
        deep: Int?,
        light: Int?,
        rem: Int?,
        awake: Int?,
        sourceLabel: String?,
        userNote: String?
    ) -> SleepSession {
        let stages = ImportedStageMinutes(
            deepMinutes: deep,
            lightMinutes: light,
            remMinutes: rem,
            awakeMinutes: awake
        )

        var noteParts: [String] = []
        if let sourceLabel, !sourceLabel.trimmingCharacters(in: .whitespaces).isEmpty {
            let prefix = LocalizationManager.shared.t("External source", pl: "Źródło zewnętrzne")
            noteParts.append("\(prefix): \(sourceLabel.trimmingCharacters(in: .whitespaces))")
        }
        if let userNote, !userNote.trimmingCharacters(in: .whitespaces).isEmpty {
            noteParts.append(userNote.trimmingCharacters(in: .whitespaces))
        }

        return SleepSession(
            startDate: startDate,
            endDate: startDate.addingTimeInterval(TimeInterval(durationMinutes * 60)),
            samples: [],
            notes: noteParts.joined(separator: " • "),
            source: .imported,
            importedStages: stages.hasAnyValue ? stages : nil
        )
    }

    private static func splitCSVLine(_ line: String, delimiter: Character) -> [String] {
        line.split(separator: delimiter, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
    }

    private static func value(in dict: [String: String], keys: [String]) -> String? {
        for key in keys {
            if let v = dict[key], !v.isEmpty {
                return v
            }
        }
        return nil
    }

    private static func intValue(in dict: [String: String], keys: [String]) -> Int? {
        guard let str = value(in: dict, keys: keys) else { return nil }
        return Int(str)
    }

    private static func parseDate(_ raw: String) -> Date? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: cleaned) {
            return date
        }

        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd",
            "dd.MM.yyyy HH:mm",
            "dd.MM.yyyy"
        ]

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current

        for format in formats {
            formatter.dateFormat = format
            if let parsed = formatter.date(from: cleaned) {
                if format == "yyyy-MM-dd" || format == "dd.MM.yyyy" {
                    return Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: parsed) ?? parsed
                }
                return parsed
            }
        }

        return nil
    }
}
