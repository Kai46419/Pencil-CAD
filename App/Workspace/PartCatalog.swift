import SwiftUI
import WebKit

// Build 123 (Kai): Teilekatalog wie „McMaster-Carr-Komponente einfügen“ in Fusion 360. Die Katalogseite öffnet sich
// in PencilCAD; wird dort ein CAD-Modell heruntergeladen (STEP, STL, 3MF – auch in einer ZIP), landet es direkt als
// Körper im Projekt. Anmeldungen (TraceParts, PARTcommunity) bleiben im Browser-Speicher der App erhalten.

struct PartCatalogSource: Identifiable, Hashable {
    let id: String
    let title: String
    let note: String
    let url: URL

    static let all: [PartCatalogSource] = [
        PartCatalogSource(id: "mcmaster", title: "McMaster-Carr", note: "Ohne Anmeldung · Format „3-D STEP“",
                          url: URL(string: "https://www.mcmaster.com")!),
        PartCatalogSource(id: "traceparts", title: "TraceParts", note: "Kostenloses Konto · Format STEP AP214",
                          url: URL(string: "https://www.traceparts.com/de")!),
        PartCatalogSource(id: "partcommunity", title: "PARTcommunity", note: "Kostenloses Konto · viele DE-Hersteller",
                          url: URL(string: "https://b2b.partcommunity.com/community/")!)
    ]
}

/// Download aus dem Katalog in eine importierbare Datei verwandeln (ZIP wird entpackt)
enum PartCatalogFile {
    static let modelExtensions: Set<String> = ["step", "stp", "stl", "3mf"]

    static func importable(_ url: URL) -> URL? {
        let ext = url.pathExtension.lowercased()
        if modelExtensions.contains(ext) { return url }
        guard ext == "zip" || sniffZip(url), let data = try? Data(contentsOf: url) else { return nil }
        let bytes = [UInt8](data)
        guard let entries = Zip.entries(bytes) else { return nil }
        // STEP bevorzugen, sonst STL/3MF
        let names = entries.keys.filter { !$0.hasPrefix("__MACOSX") }.sorted()
        let pick = names.first { ["step", "stp"].contains(($0 as NSString).pathExtension.lowercased()) }
            ?? names.first { modelExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
        guard let pick, let entry = entries[pick], let content = Zip.extract(entry, from: bytes) else { return nil }
        let target = url.deletingLastPathComponent().appendingPathComponent((pick as NSString).lastPathComponent)
        try? FileManager.default.removeItem(at: target)
        guard (try? content.write(to: target)) != nil else { return nil }
        return target
    }

    private static func sniffZip(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let head = handle.readData(ofLength: 2)
        return head == Data([0x50, 0x4B])
    }
}

struct PartCatalogView: View {
    @ObservedObject var model: ModelStore
    let close: () -> Void

    @AppStorage("partCatalog.source") private var sourceID = PartCatalogSource.all[0].id
    @State private var status: String?
    @State private var isBusy = false
    @StateObject private var browser = PartCatalogBrowser()

    private var source: PartCatalogSource {
        PartCatalogSource.all.first { $0.id == sourceID } ?? PartCatalogSource.all[0]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Picker("Katalog", selection: $sourceID) {
                        ForEach(PartCatalogSource.all) { Text($0.title).tag($0.id) }
                    }
                    .pickerStyle(.segmented)
                    Text("\(source.note) – Teil suchen, CAD-Modell herunterladen: es wird automatisch eingefügt.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let status {
                        Label(status, systemImage: isBusy ? "arrow.down.circle" : "info.circle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isBusy ? Color.accentColor : Color.orange)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                Divider()
                PartCatalogWebView(browser: browser)
            }
            .navigationTitle("Teilekatalog")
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
                    .accessibilityLabel("Startseite des Katalogs")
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
                insert(url)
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
    }

    private func insert(_ downloaded: URL) {
        guard let file = PartCatalogFile.importable(downloaded) else {
            status = "„\(downloaded.lastPathComponent)“ ist kein 3D-Modell – bitte STEP wählen (nicht PDF/DWG/2D)."
            return
        }
        let before = model.bodies.count
        switch file.pathExtension.lowercased() {
        case "stl", "3mf":
            model.importMesh(from: file)
            close()
        default:
            model.importSTEP(from: file)
            if model.bodies.count > before {
                model.message = "„\(file.deletingPathExtension().lastPathComponent)“ aus dem Teilekatalog eingefügt."
                close()
            } else {
                status = model.message ?? "STEP-Datei konnte nicht gelesen werden."
            }
        }
    }
}

/// Hält die WebView über SwiftUI-Neuzeichnungen hinweg und behandelt Downloads
@MainActor
final class PartCatalogBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKDownloadDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var canGoBack = false
    var onDownloadStarted: ((String) -> Void)?
    var onDownloadFinished: ((URL) -> Void)?
    var onDownloadFailed: ((String) -> Void)?
    private var destinations: [ObjectIdentifier: URL] = [:]
    private var observation: NSKeyValueObservation?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        // Build 124 (Kai): ohne „Version/… Safari/…“ halten Seiten wie TraceParts die App für einen veralteten
        // Browser – wie Safari auf dem iPad melden (Safari-Version = iOS-Version)
        let major = UIDevice.current.systemVersion.split(separator: ".").first.map(String.init) ?? "18"
        configuration.applicationNameForUserAgent = "Version/\(major).0 Safari/605.1.15"
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        observation = webView.observe(\.canGoBack, options: [.new]) { [weak self] view, _ in
            Task { @MainActor in self?.canGoBack = view.canGoBack }
        }
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    // Links mit target="_blank" (Download-Fenster) im selben Fenster öffnen
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        navigationAction.shouldPerformDownload ? .download : .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let response = navigationResponse.response
        let ext = (response.suggestedFilename as NSString?)?.pathExtension.lowercased() ?? ""
        let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        if !navigationResponse.canShowMIMEType || disposition.lowercased().contains("attachment")
            || PartCatalogFile.modelExtensions.contains(ext) || ext == "zip" {
            return .download
        }
        return .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PartCatalog", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = suggestedFilename.isEmpty ? "Teil.step" : suggestedFilename
        let target = folder.appendingPathComponent(name)
        destinations[ObjectIdentifier(download)] = target
        onDownloadStarted?(name)
        return target
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let target = destinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        onDownloadFinished?(target)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        destinations.removeValue(forKey: ObjectIdentifier(download))
        onDownloadFailed?("Download fehlgeschlagen: \(error.localizedDescription)")
    }
}

struct PartCatalogWebView: UIViewRepresentable {
    let browser: PartCatalogBrowser

    func makeUIView(context: Context) -> WKWebView { browser.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
