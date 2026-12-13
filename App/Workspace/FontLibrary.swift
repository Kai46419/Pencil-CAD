import CoreText
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// Build 178 (Kai: „Schriften von DaFont und anderen Seiten hinzufügen, so ähnlich wie der Teilekatalog – und ich
// möchte selbst weitere Seiten hinzufügen können“). Eigene Schriften für Skizzentexte:
// - FontLibrary: Schriftdateien (TTF, OTF, TTC – auch in einer ZIP) liegen in Application Support/Fonts und werden
//   bei jedem Start angemeldet, damit gespeicherte Texte ihre Umrisse wiederfinden.
// - FontSitesView: Schriftseiten öffnen sich in der App (wie der Teilekatalog, PartCatalog.swift); ein Download
//   landet direkt in der Schriftliste. Eigene Seiten lassen sich hinzufügen, Dateien aus „Dateien“ ebenso.

enum FontLibrary {
    static let fontExtensions: Set<String> = ["ttf", "otf", "ttc"]

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Fonts", isDirectory: true)
    }

    private static var files: [URL] {
        let list = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return list.filter { fontExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Beim Start: alle eigenen Schriften anmelden (vor dem Öffnen von Projekten, deren Texte sie brauchen)
    static func registerAll() {
        for file in files { CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) }
    }

    /// Namen der Schriften in einer Datei (wie sie CTFontCreateWithName versteht)
    static func names(in file: URL) -> [String] {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] else {
            return []
        }
        var result: [String] = []
        for descriptor in descriptors {
            if let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String, !name.isEmpty {
                result.append(name)
            }
        }
        return result
    }

    private static var cached: [SketchText.Font]?

    /// Eigene Schriften, nach Anzeigenamen sortiert
    static var fonts: [SketchText.Font] {
        if let cached { return cached }
        var result: [SketchText.Font] = []
        var seen: Set<String> = []
        for file in files {
            for name in names(in: file) where !seen.contains(name) {
                seen.insert(name)
                let font = CTFontCreateWithName(name as CFString, 12, nil)
                let display = CTFontCopyDisplayName(font) as String
                result.append(SketchText.Font(name: name, title: display.isEmpty ? name : display))
            }
        }
        result.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        cached = result
        return result
    }

    private static func file(of name: String) -> URL? {
        files.first { names(in: $0).contains(name) }
    }

    /// Schriftdatei oder ZIP mit Schriften übernehmen; liefert die Namen der hinzugefügten Schriften
    @discardableResult
    static func add(_ url: URL) -> [String] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var added: [String] = []
        if fontExtensions.contains(url.pathExtension.lowercased()) {
            added += store(data, name: url.lastPathComponent)
        } else if data.count > 4, data[data.startIndex] == 0x50, data[data.startIndex + 1] == 0x4B {
            let bytes = [UInt8](data)
            guard let entries = Zip.entries(bytes) else { return [] }
            for path in entries.keys.sorted() where !path.hasPrefix("__MACOSX") {
                let inner = (path as NSString).lastPathComponent
                let ext = (inner as NSString).pathExtension.lowercased()
                guard !inner.hasPrefix("."), fontExtensions.contains(ext), let entry = entries[path],
                      let content = Zip.extract(entry, from: bytes) else { continue }
                added += store(content, name: inner)
            }
        }
        if !added.isEmpty { cached = nil }
        return added
    }

    private static func store(_ data: Data, name: String) -> [String] {
        let target = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: target.path) {
            CTFontManagerUnregisterFontsForURL(target as CFURL, .process, nil)
            try? FileManager.default.removeItem(at: target)
        }
        guard (try? data.write(to: target, options: .atomic)) != nil else { return [] }
        let found = names(in: target)
        guard !found.isEmpty else {
            // Keine lesbare Schrift (z. B. beschädigt oder ein anderes Format)
            try? FileManager.default.removeItem(at: target)
            return []
        }
        CTFontManagerRegisterFontsForURL(target as CFURL, .process, nil)
        return found
    }

    /// Eigene Schrift wieder entfernen (die ganze Datei, zu der sie gehört)
    static func remove(_ name: String) {
        guard let target = file(of: name) else { return }
        CTFontManagerUnregisterFontsForURL(target as CFURL, .process, nil)
        try? FileManager.default.removeItem(at: target)
        cached = nil
    }
}

/// Seite mit Schriften zum Herunterladen
struct FontSite: Identifiable, Hashable {
    let id: String
    let title: String
    let url: URL
    var isCustom = false

    static let builtIn: [FontSite] = [
        FontSite(id: "dafont", title: "DaFont", url: URL(string: "https://www.dafont.com/de/")!),
        FontSite(id: "googlefonts", title: "Google Fonts", url: URL(string: "https://fonts.google.com")!),
        FontSite(id: "fontsquirrel", title: "Font Squirrel", url: URL(string: "https://www.fontsquirrel.com")!),
        FontSite(id: "1001fonts", title: "1001 Fonts", url: URL(string: "https://www.1001fonts.com")!),
    ]

    /// UserDefaults-Schlüssel der selbst hinzugefügten Seiten (Adressen, durch Zeilenumbruch getrennt)
    static let customKey = "fontSites.custom"

    static func custom(_ raw: String) -> [FontSite] {
        var result: [FontSite] = []
        for line in raw.split(separator: "\n") {
            guard let url = URL(string: String(line)), let host = url.host else { continue }
            let title = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            result.append(FontSite(id: "custom:" + String(line), title: title, url: url, isCustom: true))
        }
        return result
    }

    /// Eingetippte Adresse in eine Webadresse verwandeln („dafont.com“ → https://dafont.com)
    static func address(_ text: String) -> URL? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        if !trimmed.lowercased().hasPrefix("http://"), !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "https://" + trimmed
        }
        guard let url = URL(string: trimmed), let host = url.host, host.contains(".") else { return nil }
        return url
    }
}

/// Schriften hinzufügen: Schriftseite in der App öffnen, Download landet in der Schriftliste
struct FontSitesView: View {
    /// Wird mit dem Namen der ersten neuen Schrift aufgerufen (um sie z. B. gleich zu wählen)
    var onAdded: ((String) -> Void)?
    let close: () -> Void

    @AppStorage("fontSites.source") private var sourceID = FontSite.builtIn[0].id
    @AppStorage(FontSite.customKey) private var customRaw = ""
    @State private var status: String?
    @State private var isBusy = false
    @State private var isImporting = false
    @State private var isAddingSite = false
    @State private var newSite = ""
    @State private var own: [SketchText.Font] = FontLibrary.fonts
    @StateObject private var browser = PartCatalogBrowser()

    private var sites: [FontSite] { FontSite.builtIn + FontSite.custom(customRaw) }

    private var source: FontSite {
        sites.first { $0.id == sourceID } ?? FontSite.builtIn[0]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                controls
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                Divider()
                PartCatalogWebView(browser: browser)
            }
            .navigationTitle("Schriften hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen", action: close)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        browser.webView.goBack()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .disabled(!browser.canGoBack)
                    .accessibilityLabel("Zurück")
                    Button {
                        browser.load(source.url)
                    } label: {
                        Image(systemName: "house")
                    }
                    .accessibilityLabel("Startseite der Schriftseite")
                    Button {
                        browser.webView.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Neu laden")
                }
            }
        }
        .onAppear {
            browser.onDownloadStarted = { name in
                isBusy = true
                status = "Lade \(name) …"
            }
            browser.onDownloadFinished = { url in
                isBusy = false
                take(url, label: url.lastPathComponent)
            }
            browser.onDownloadFailed = { text in
                isBusy = false
                status = text
            }
            if browser.webView.url == nil { browser.load(source.url) }
        }
        .onChange(of: sourceID) { _, _ in
            status = nil
            browser.load(source.url)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.font, .zip], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                take(url, label: url.lastPathComponent)
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
        }
        .alert("Seite hinzufügen", isPresented: $isAddingSite) {
            TextField("Adresse, z. B. fontspace.com", text: $newSite)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Abbrechen", role: .cancel) {}
            Button("Hinzufügen") { addSite() }
        } message: {
            Text("Die Seite steht danach in der Auswahl. Schriften, die du dort herunterlädst, landen in der Schriftliste.")
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Picker("Seite", selection: $sourceID) {
                    ForEach(sites) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.menu)
                Button {
                    newSite = ""
                    isAddingSite = true
                } label: {
                    Label("Seite hinzufügen", systemImage: "plus")
                }
                if source.isCustom {
                    Button(role: .destructive) {
                        removeSite(source)
                    } label: {
                        Label("Seite entfernen", systemImage: "minus.circle")
                    }
                }
                Spacer(minLength: 8)
                Button {
                    isImporting = true
                } label: {
                    Label("Aus Dateien", systemImage: "folder")
                }
                Menu {
                    if own.isEmpty {
                        Text("Noch keine eigenen Schriften")
                    }
                    ForEach(own) { font in
                        Button(role: .destructive) {
                            FontLibrary.remove(font.name)
                            own = FontLibrary.fonts
                            status = "„\(font.title)“ entfernt."
                        } label: {
                            Label("\(font.title) entfernen", systemImage: "trash")
                        }
                    }
                } label: {
                    Label("Eigene (\(own.count))", systemImage: "textformat")
                }
            }
            .buttonStyle(.bordered)
            Text("Schrift aussuchen und herunterladen (TTF, OTF oder ZIP): Sie wird automatisch hinzugefügt und steht im Textwerkzeug unter „Eigene Schriften“. Viele Schriften sind nur für private Zwecke frei – die Lizenz steht auf der jeweiligen Seite.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let status {
                Label(status, systemImage: isBusy ? "arrow.down.circle" : "info.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isBusy ? Color.accentColor : Color.orange)
            }
        }
    }

    /// Heruntergeladene bzw. gewählte Datei übernehmen
    private func take(_ url: URL, label: String) {
        let added = FontLibrary.add(url)
        own = FontLibrary.fonts
        guard let first = added.first else {
            status = "„\(label)“ enthält keine Schrift (TTF, OTF) – bitte den Schrift-Download der Seite wählen."
            return
        }
        let titles = added.prefix(3).map { FontCatalog.title(for: $0) }.joined(separator: ", ")
        status = added.count == 1 ? "Hinzugefügt: \(titles)"
                                  : "\(added.count) Schriften hinzugefügt: \(titles)\(added.count > 3 ? " …" : "")"
        FontCatalog.noteUsed(first)
        onAdded?(first)
    }

    private func addSite() {
        guard let url = FontSite.address(newSite) else {
            status = "Das ist keine Webadresse: „\(newSite)“"
            return
        }
        var lines = customRaw.split(separator: "\n").map(String.init)
        let text = url.absoluteString
        if !lines.contains(text) { lines.append(text) }
        customRaw = lines.joined(separator: "\n")
        sourceID = "custom:" + text
    }

    private func removeSite(_ site: FontSite) {
        let text = site.url.absoluteString
        customRaw = customRaw.split(separator: "\n").map(String.init).filter { $0 != text }.joined(separator: "\n")
        sourceID = FontSite.builtIn[0].id
    }
}
