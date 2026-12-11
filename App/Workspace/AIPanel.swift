import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Build 142: Fenster des KI-Assistenten (Knopf „KI“ oben in der Titelleiste). Text (gern per Diktier-Mikrofon der
// Tastatur), optional ein Foto bzw. eine Handskizze. Claude baut in Runden und misst nach jedem Schritt nach;
// der Verlauf zeigt Antwort und jeden ausgeführten Schritt. Jeder Schritt steht als eigenes Feature im Verlauf.

struct AIPanel: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore
    @Environment(\.dismiss) private var dismiss

    private struct Entry: Identifiable {
        let id = UUID()
        let prompt: String
        var thumbnail: UIImage?
        var answer: String = ""
        var log: [String] = []
        var rounds = 0
        var failed = false
        var done = false
        /// Änderungsbericht (Werte, Körper, Masse vorher → nachher)
        var report: [String] = []
    }

    @State private var prompt = ""
    @State private var entries: [Entry] = []
    @State private var isSending = false
    @State private var hasKey = AIKeychain.apiKey != nil
    @State private var showsSettings = false
    @State private var keyInput = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var attachment: UIImage?
    @State private var takesPhoto = false
    /// Build 143: Zeichnung als PDF bzw. Bild aus Dateien (Zeichnung → Teil)
    @State private var importsFile = false
    @AppStorage(ClaudeClient.modelKey) private var modelName = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if !hasKey || showsSettings {
                    settings
                } else {
                    input
                    history
                }
            }
            .padding()
            .navigationTitle("KI-Assistent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if hasKey {
                        Button {
                            showsSettings.toggle()
                        } label: {
                            Image(systemName: showsSettings ? "xmark.circle" : "gearshape")
                        }
                        .accessibilityLabel("Einstellungen")
                    }
                }
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    attachment = image
                }
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $importsFile, allowedContentTypes: [.pdf, .image]) { result in
            guard case .success(let url) = result else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            if let image = Self.firstPageImage(url) ?? (try? Data(contentsOf: url)).flatMap(UIImage.init(data:)) {
                attachment = image
                if prompt.isEmpty { prompt = "Bau das Teil aus dieser Zeichnung nach." }
            }
        }
        .fullScreenCover(isPresented: $takesPhoto) {
            CameraCapture { image in
                attachment = image
                takesPhoto = false
            }
            .ignoresSafeArea()
        }
    }

    // MARK: Einstellungen

    private var settings: some View {
        Form {
            Section {
                SecureField("sk-ant-…", text: $keyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(hasKey ? "Schlüssel ersetzen" : "Schlüssel speichern") {
                    AIKeychain.save(keyInput)
                    keyInput = ""
                    hasKey = AIKeychain.apiKey != nil
                    showsSettings = false
                }
                .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                if hasKey {
                    Button("Schlüssel entfernen", role: .destructive) {
                        AIKeychain.save("")
                        hasKey = false
                    }
                }
            } header: {
                Text("Claude-API-Schlüssel")
            } footer: {
                Text("Den Schlüssel bekommst du in der Anthropic Console (console.anthropic.com → API Keys). Er wird nur "
                     + "im Schlüsselbund dieses iPads gespeichert. Jede Anfrage wird über dein Konto abgerechnet; "
                     + "eine Anweisung kann mehrere Runden brauchen (Bauen, Nachmessen, Korrigieren).")
            }
            Section {
                Picker("Modell", selection: Binding(
                    get: { modelName.isEmpty ? ClaudeClient.defaultModel : modelName },
                    set: { modelName = $0 == ClaudeClient.defaultModel ? "" : $0 })) {
                    ForEach(ClaudeClient.choices, id: \.id) { choice in
                        Text(choice.label).tag(choice.id)
                    }
                    if !modelName.isEmpty, !ClaudeClient.choices.contains(where: { $0.id == modelName }) {
                        Text(modelName).tag(modelName)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Modell")
            }
        }
    }

    // MARK: Eingabe

    private var input: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 8) {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Image(systemName: "photo")
                            .font(.system(size: 20, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(Color(.secondarySystemBackground), in: Circle())
                    }
                    .accessibilityLabel("Foto oder Skizze anhängen")
                    Button {
                        importsFile = true
                    } label: {
                        Image(systemName: "doc.richtext")
                            .font(.system(size: 20, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(Color(.secondarySystemBackground), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Zeichnung (PDF) anhängen")
                    if CameraCapture.isAvailable {
                        Button {
                            takesPhoto = true
                        } label: {
                            Image(systemName: "camera")
                                .font(.system(size: 20, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .background(Color(.secondarySystemBackground), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Skizze fotografieren")
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    if let attachment {
                        HStack(spacing: 8) {
                            Image(uiImage: attachment)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Text("Foto angehängt – Claude liest Form und Maße daraus.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Button {
                                self.attachment = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    TextField("z. B. „Quader 40 mal 20 mal 10, in die Mitte eine 6er Bohrung durch“ – oder Skizze anhängen "
                              + "und „bau das nach“", text: $prompt, axis: .vertical)
                        .lineLimit(2...10)
                }
                .padding(10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                Button {
                    send()
                } label: {
                    Group {
                        if isSending {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 20, weight: .bold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(canSend ? Color.accentColor : Color.gray.opacity(0.5), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Senden")
            }
            Text("Tipp: Mit dem Mikrofon der Bildschirmtastatur kannst du diktieren.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var canSend: Bool {
        !isSending && (!prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachment != nil)
    }

    // MARK: Verlauf

    private var history: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if entries.isEmpty {
                    Text("Schreib, was entstehen soll, oder häng ein Foto bzw. eine Handskizze mit Maßen an. Claude kann "
                         + "Skizzen zeichnen und extrudieren, abrunden und fasen, Profilrahmen, Bohrungen, Boolesch, "
                         + "Material setzen und vorhandene Werte im Verlauf ändern („mach die Platte 30 mm länger“) – und "
                         + "misst nach jedem Schritt nach. Jeder Schritt steht als Feature im Verlauf; danach kommt ein "
                         + "Änderungsbericht mit Masse vorher und nachher.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(entries.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            if let thumbnail = entry.thumbnail {
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            Text(entry.prompt.isEmpty ? "Foto nachbauen" : entry.prompt)
                                .font(.callout.weight(.semibold))
                        }
                        if !entry.done && !entry.failed {
                            HStack(spacing: 6) {
                                ProgressView()
                                Text(entry.rounds == 0 ? "Claude denkt nach …" : "Runde \(entry.rounds + 1): misst nach und korrigiert …")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if !entry.answer.isEmpty {
                            Text(entry.answer)
                                .font(.callout)
                                .foregroundStyle(entry.failed ? Color.red : Color.primary)
                        }
                        if !entry.report.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ÄNDERUNGSBERICHT")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(entry.report.indices, id: \.self) { k in
                                    Text(entry.report[k]).font(.caption)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        }
                        if !entry.log.isEmpty {
                            // Build 143: ausführliches Protokoll (jeder Aufruf, Ergebnis, Dauer) zum Aufklappen
                            DisclosureGroup("Protokoll · \(entry.log.filter { $0.hasPrefix("✓") }.count) ok, "
                                            + "\(entry.log.filter { $0.hasPrefix("✗") }.count) fehlgeschlagen") {
                                ForEach(entry.log.indices, id: \.self) { k in
                                    let line = entry.log[k]
                                    Text(line)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(line.hasPrefix("✗") ? Color.red : Color.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .font(.caption)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    // MARK: Senden

    private func send() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend, let key = AIKeychain.apiKey else { return }
        let image = attachment
        prompt = ""
        attachment = nil
        isSending = true
        entries.append(Entry(prompt: text, thumbnail: image))
        let index = entries.count - 1
        var content: [[String: Any]] = []
        if let image, let encoded = Self.encode(image) {
            content.append(["type": "image",
                            "source": ["type": "base64", "media_type": "image/jpeg", "data": encoded]])
        }
        let instruction = text.isEmpty ? "Bau das Teil auf dem Foto nach." : text
        content.append(["type": "text", "text": "AKTUELLES MODELL:\n\(model.aiContext)\n\nANWEISUNG:\n\(instruction)"])
        let agent = AIAgent(model: model)
        Task { @MainActor in
            defer {
                isSending = false
                entries[index].done = true
            }
            var messages: [[String: Any]] = [["role": "user", "content": content]]
            var answer = ""
            do {
                for round in 0..<ClaudeClient.maxRounds {
                    entries[index].rounds = round
                    let reply = try await ClaudeClient.send(messages: messages, key: key)
                    if !reply.text.isEmpty { answer = reply.text }
                    messages.append(["role": "assistant", "content": reply.content])
                    guard !reply.calls.isEmpty else { break }
                    var results: [[String: Any]] = []
                    for call in reply.calls {
                        let result = agent.execute(call)
                        results.append(["type": "tool_result", "tool_use_id": call.id, "content": result,
                                        "is_error": result.hasPrefix("Fehler")])
                        entries[index].log = agent.log
                    }
                    if round == ClaudeClient.maxRounds - 1 {
                        answer += answer.isEmpty ? "" : " "
                        answer += "(Nach \(ClaudeClient.maxRounds) Runden beendet – bitte prüfen.)"
                    }
                    messages.append(["role": "user", "content": results])
                }
                entries[index].answer = answer.isEmpty && agent.log.isEmpty ? "Keine Antwort." : answer
            } catch {
                entries[index].answer = error.localizedDescription
                entries[index].failed = true
            }
            entries[index].log = agent.log
            if agent.changedSomething {
                entries[index].report = agent.report()
                workspace.send(.fitAll)
            }
        }
    }

    /// Erste Seite einer PDF als Bild (lange Seite 2000 px)
    static func firstPageImage(_ url: URL) -> UIImage? {
        guard url.pathExtension.lowercased() == "pdf", let document = CGPDFDocument(url as CFURL),
              let page = document.page(at: 1) else { return nil }
        let box = page.getBoxRect(.mediaBox)
        let scale = 2000 / max(box.width, box.height, 1)
        let size = CGSize(width: box.width * scale, height: box.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.translateBy(x: 0, y: size.height)
            context.cgContext.scaleBy(x: scale, y: -scale)
            context.cgContext.drawPDFPage(page)
        }
    }

    /// Foto verkleinert (lange Seite höchstens 1568 px, wie von der API empfohlen) als JPEG in Base64
    static func encode(_ image: UIImage) -> String? {
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 1568 / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)?.base64EncodedString()
    }
}
