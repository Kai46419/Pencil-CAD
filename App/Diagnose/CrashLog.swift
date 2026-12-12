import SwiftUI
import UIKit

// Build 162 (Kai: „lege dir einen Speicher für Abstürze an, dass du die selbst auslesen kannst“).
//
// Drei Teile:
// 1. Brotkrumen: Die App schreibt laufend kurze Zeilen in eine Datei – was gerade passiert (Projekt geöffnet,
//    Werkzeug, KI-Schritt, Schritt im Verlauf, großes Netz, Speicherwarnung) samt belegtem Speicher. Jede Zeile
//    geht sofort an das System, sie übersteht also einen Absturz.
// 2. Signal-Fänger (Kernel/PCKCrash.c): schreibt beim Absturz Signal und Aufrufliste in eine zweite Datei.
// 3. Beim nächsten Start: Lief die App zuletzt im Vordergrund und wurde nicht sauber verlassen, entsteht ein Bericht
//    (Kopf, Signal, letzte Brotkrumen). Ist ein GitHub-Zugang hinterlegt, wird er als Issue ins Projekt-Repository
//    gestellt – dort kann Claude ihn lesen. Sonst bleibt er auf dem iPad und lässt sich von der Startseite teilen.
//
// In den Berichten stehen keine Projektnamen, keine Texte an die KI und keine Bilder – nur Namen von Werkzeugen und
// Schritten, Zahlen und Speicherstände.

enum CrashLog {
    private static let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appending(path: "Diagnose")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    private static let crumbsURL = folder.appending(path: "brotkrumen.txt")
    private static let signalURL = folder.appending(path: "signal.txt")
    private static let stateURL = folder.appending(path: "zustand.txt")
    static let reportsFolder: URL = {
        let url = folder.appending(path: "Berichte")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private static let lock = NSLock()
    private static var handle: FileHandle?
    private static var started = false
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    static var build: Int { Changelog.entries.first?.build ?? 0 }

    /// Belegter Speicher der App in MB (so, wie iOS ihn für das Speicherlimit zählt)
    static var memoryMB: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    /// Einmal beim App-Start: letzten Lauf auswerten, Signal-Fänger einrichten, neue Brotkrumen beginnen
    @MainActor static func start() {
        lock.lock()
        let first = !started
        started = true
        lock.unlock()
        guard first else { return }
        collectPreviousRun()
        try? Data().write(to: crumbsURL)
        handle = try? FileHandle(forWritingTo: crumbsURL)
        signalURL.path(percentEncoded: false).withCString { pck_crash_install($0) }
        setState("start")
        let device = UIDevice.current
        note("Start Build \(build), \(device.systemName) \(device.systemVersion), \(modelIdentifier), "
            + "Arbeitsspeicher \(ProcessInfo.processInfo.physicalMemory / 1_048_576) MB, freier Speicherplatz \(freeDiskGB) GB")
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil,
                                               queue: .main) { _ in note("SPEICHERWARNUNG von iOS") }
    }

    /// Kurze Zeile festhalten. Keine Projektnamen, keine Nutzertexte.
    static func note(_ text: String) {
        let line = "\(clock.string(from: Date()))  \(memoryMB) MB  \(text)\n"
        lock.lock()
        defer { lock.unlock() }
        guard let handle, let data = line.data(using: .utf8) else { return }
        try? handle.write(contentsOf: data)
    }

    /// „aktiv“ = im Vordergrund; „hintergrund“ = verlassen (ein Ende danach ist kein Absturz)
    static func setState(_ state: String) {
        try? Data(state.utf8).write(to: stateURL, options: .atomic)
    }

    /// Freier Speicherplatz des iPads in GB (eine Stelle), „?“ wenn unbekannt
    static var freeDiskGB: String {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let bytes = values?.volumeAvailableCapacityForImportantUsage else { return "?" }
        return String(format: "%.1f", Double(bytes) / 1_073_741_824)
    }

    /// Größe eines Ordners in MB und Zahl seiner Dateien (Projektordner: zeigt, ob gespeicherte Stände ausufern)
    static func folderSize(_ folder: URL) -> (megabytes: Int, files: Int) {
        var total = 0
        var count = 0
        if let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let file as URL in walker {
                guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize else { continue }
                total += size
                count += 1
            }
        }
        return (total / 1_048_576, count)
    }

    /// Bericht aus dem laufenden Verlauf – ohne Absturz (langsames Öffnen, „jetzt festhalten“ in der Diagnose)
    static func snapshot(_ title: String) {
        lock.lock()
        try? handle?.synchronize()
        lock.unlock()
        let crumbs = (try? String(contentsOf: crumbsURL, encoding: .utf8)) ?? ""
        let lines = crumbs.split(separator: "\n", omittingEmptySubsequences: true)
        var report = "PencilCAD – Diagnose: \(title)\n"
        report += "Erstellt: \(Date().formatted(date: .numeric, time: .standard))\n"
        report += "Erste Zeile des Laufs: \(lines.first ?? "–")\n\n"
        report += "LETZTE SCHRITTE (Zeit, belegter Speicher, Ereignis):\n"
        report += lines.suffix(200).joined(separator: "\n") + "\n"
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        try? Data(report.utf8).write(to: reportsFolder.appending(path: "Diagnose-\(stamp).txt"), options: .atomic)
    }

    private static var modelIdentifier: String {
        var system = utsname()
        uname(&system)
        return withUnsafePointer(to: &system.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
        }
    }

    /// Letzter Lauf: endete er im Vordergrund oder mit einem Signal, wird ein Bericht daraus
    private static func collectPreviousRun() {
        let state = (try? String(contentsOf: stateURL, encoding: .utf8)) ?? ""
        let signal = ((try? String(contentsOf: signalURL, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let crumbs = (try? String(contentsOf: crumbsURL, encoding: .utf8)) ?? ""
        guard !signal.isEmpty || state == "aktiv", !crumbs.isEmpty else { return }
        let lines = crumbs.split(separator: "\n", omittingEmptySubsequences: true)
        var report = "PencilCAD – Absturzbericht\n"
        report += "Erstellt: \(Date().formatted(date: .numeric, time: .standard))\n"
        report += "Erste Zeile des Laufs: \(lines.first ?? "–")\n\n"
        if signal.isEmpty {
            report += "KEIN SIGNAL: Die App wurde im Vordergrund beendet, ohne selbst abzustürzen. Meist beendet iOS sie dann "
                + "wegen zu viel Speicher oder weil sie zu lange nicht reagiert hat (Speicherstand der letzten Zeilen ansehen).\n\n"
        } else {
            report += "SIGNAL UND AUFRUFLISTE:\n\(signal)\n\n"
        }
        report += "LETZTE SCHRITTE (Zeit, belegter Speicher, Ereignis):\n"
        report += lines.suffix(160).joined(separator: "\n") + "\n"
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        try? Data(report.utf8).write(to: reportsFolder.appending(path: "Absturz-\(stamp).txt"), options: .atomic)
        // Höchstens zwölf Berichte aufheben
        let kept = reports
        for old in kept.dropFirst(12) { try? FileManager.default.removeItem(at: old) }
    }

    /// Berichte auf dem iPad, neueste zuerst
    static var reports: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: reportsFolder,
                                                                  includingPropertiesForKeys: [.creationDateKey])) ?? []
        // Build 169 (Kai): nach Uhrzeit, nicht nach Namen – vorher standen alle „Diagnose“ vor allen „Absturz“
        return files.filter { $0.pathExtension == "txt" }.sorted { reportDate($0) > reportDate($1) }
    }

    /// Zeitpunkt, zu dem der Bericht geschrieben wurde
    static func reportDate(_ file: URL) -> Date {
        let values = try? file.resourceValues(forKeys: [.creationDateKey])
        return values?.creationDate ?? .distantPast
    }

    /// Zeile in der Liste: Datum und Uhrzeit zuerst, dann die Art
    static func reportLabel(_ file: URL) -> String {
        let name = file.deletingPathExtension().lastPathComponent
        let date = reportDate(file)
        guard date != .distantPast else { return name }
        let kind = name.hasPrefix("Absturz") ? "Absturz" : "Diagnose"
        return date.formatted(date: .numeric, time: .standard) + " · " + kind
    }

    // MARK: Hochladen (GitHub-Issue im Projekt-Repository)

    static let repository = "Kai46419/Pencil-CAD"
    private static let service = "PencilCAD.GitHubDiagnose"
    private static let account = "token"

    /// Zugang nur für Issues dieses Repositorys; liegt im Schlüsselbund des iPads
    static var token: String? {
        get {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service,
                                        kSecAttrAccount as String: account,
                                        kSecReturnData as String: true,
                                        kSecMatchLimit as String: kSecMatchLimitOne]
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
                  let value = String(data: data, encoding: .utf8), !value.isEmpty else { return nil }
            return value
        }
        set {
            let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                       kSecAttrService as String: service,
                                       kSecAttrAccount as String: account]
            SecItemDelete(base as CFDictionary)
            let trimmed = (newValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            var add = base
            add[kSecValueData as String] = Data(trimmed.utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    /// Alle Berichte als Issues hochladen; hochgeladene werden gelöscht. Liefert eine kurze Meldung.
    @discardableResult
    static func upload() async -> String {
        guard let token else { return "Kein GitHub-Zugang hinterlegt." }
        let pending = reports
        guard !pending.isEmpty else { return "Keine Berichte vorhanden." }
        var sent = 0
        var problem = ""
        for file in pending.reversed() {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/issues")!)
            request.httpMethod = "POST"
            request.timeoutInterval = 30
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let title = "Build \(build) – \(file.deletingPathExtension().lastPathComponent)"
            let body: [String: Any] = ["title": title, "body": "```\n" + String(text.prefix(60000)) + "\n```"]
            guard let payload = try? JSONSerialization.data(withJSONObject: body) else { continue }
            request.httpBody = payload
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 201 {
                    try? FileManager.default.removeItem(at: file)
                    sent += 1
                } else {
                    problem = status == 401 || status == 403 || status == 404
                        ? "GitHub lehnt den Zugang ab (\(status)) – Token prüfen (nur dieses Repository, Issues: Lesen und Schreiben)."
                        : "GitHub antwortet mit \(status)."
                    break
                }
            } catch {
                problem = "Keine Verbindung zu GitHub."
                break
            }
        }
        if sent > 0, problem.isEmpty { return "\(sent) Bericht\(sent == 1 ? "" : "e") gesendet." }
        return problem.isEmpty ? "Nichts gesendet." : (sent > 0 ? "\(sent) gesendet, dann: " : "") + problem
    }
}

/// Startseite: Hinweis auf Absturzberichte, Ansehen, Teilen, Zugang für das automatische Senden
struct CrashReportsButton: View {
    @State private var count = CrashLog.reports.count
    @State private var showsSheet = false

    var body: some View {
        Button {
            showsSheet = true
        } label: {
            Label(count > 0 ? "\(count) Bericht\(count == 1 ? "" : "e") zur Diagnose" : "Diagnose",
                  systemImage: count > 0 ? "exclamationmark.triangle.fill" : "stethoscope")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(count > 0 ? Color.orange : Color.secondary)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showsSheet, onDismiss: { count = CrashLog.reports.count }) {
            CrashReportsSheet()
        }
        .task {
            // Mit hinterlegtem Zugang gehen neue Berichte beim Start von selbst raus
            if count > 0, CrashLog.token != nil {
                await CrashLog.upload()
                count = CrashLog.reports.count
            }
        }
    }
}

struct CrashReportsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var files = CrashLog.reports
    @State private var tokenInput = ""
    @State private var hasToken = CrashLog.token != nil
    @State private var status = ""
    @State private var isSending = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if files.isEmpty {
                        Text("Keine Absturzberichte auf diesem iPad.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(files, id: \.self) { file in
                        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                        DisclosureGroup(CrashLog.reportLabel(file)) {
                            Text(text)
                                .font(.caption2.monospaced())
                                .textSelection(.enabled)
                            ShareLink(item: text) {
                                Label("Teilen (z. B. in den Chat mit Claude)", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                    Button("Jetzigen Verlauf als Bericht festhalten") {
                        CrashLog.snapshot("von Hand festgehalten")
                        files = CrashLog.reports
                    }
                    if !files.isEmpty {
                        Button("Alle Berichte löschen", role: .destructive) {
                            for file in files { try? FileManager.default.removeItem(at: file) }
                            files = CrashLog.reports
                        }
                    }
                } header: {
                    Text("Berichte")
                } footer: {
                    Text("Ein Bericht entsteht beim nächsten Start nach einem Absturz. Er enthält die letzten Schritte der "
                         + "App mit Speicherstand und, wenn vorhanden, das Absturzsignal – keine Projektnamen, keine Texte "
                         + "an die KI, keine Bilder.")
                }
                Section {
                    SecureField("github_pat_…", text: $tokenInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(hasToken ? "Zugang ersetzen" : "Zugang speichern") {
                        CrashLog.token = tokenInput
                        tokenInput = ""
                        hasToken = CrashLog.token != nil
                    }
                    .disabled(tokenInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    if hasToken {
                        Button(isSending ? "Sendet …" : "Berichte jetzt senden") {
                            isSending = true
                            Task {
                                status = await CrashLog.upload()
                                files = CrashLog.reports
                                isSending = false
                            }
                        }
                        .disabled(isSending || files.isEmpty)
                        Button("Zugang entfernen", role: .destructive) {
                            CrashLog.token = nil
                            hasToken = false
                        }
                    }
                    if !status.isEmpty {
                        Text(status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Automatisch an Claude senden")
                } footer: {
                    Text("Mit einem GitHub-Zugang (fein abgestuftes Token, nur für das Repository \(CrashLog.repository), "
                         + "Berechtigung „Issues: Lesen und Schreiben“) stellt die App jeden Bericht als Issue ins Repository. "
                         + "Dort kann Claude ihn lesen. Das Token liegt nur im Schlüsselbund dieses iPads. Solange das "
                         + "Repository öffentlich ist, sind auch die Berichte öffentlich.")
                }
            }
            .navigationTitle("Diagnose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }
}
