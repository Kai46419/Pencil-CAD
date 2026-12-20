import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Build 154 (Kai: „das Fenster liegt mittig, ich sehe nicht live, was er konstruiert“): Das Fenster ist kein Blatt
// mehr, sondern eine schmale Karte unten im Arbeitsbereich (WorkspaceView.bottomArea) – das Modell bleibt sichtbar
// und bedienbar. Klein: Eingabe und der laufende Schritt; aufgeklappt: der ganze Verlauf. Die Zeitleiste weicht
// solange (Knopf „Zeitleiste“ blendet sie wieder ein).
// Build 142: Fenster des KI-Assistenten (Knopf „KI“ oben in der Titelleiste). Text (gern per Diktier-Mikrofon der
// Tastatur), optional ein Foto bzw. eine Handskizze. Claude baut in Runden und misst nach jedem Schritt nach;
// der Verlauf zeigt Antwort und jeden ausgeführten Schritt. Jeder Schritt steht als eigenes Feature im Verlauf.

struct AIPanel: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore
    /// Build 158: Gespräch und laufende Anweisung gehören zum Projekt (AISession.swift), nicht zu diesem Fenster
    @ObservedObject var session: AISession
    /// Aufgeklappt: ganzer Verlauf mit Protokoll statt nur des laufenden Schritts
    @AppStorage("ai.dockExpanded") private var expanded = false
    /// Build 157: geschätzte Kosten aller Anweisungen seit dem letzten Zurücksetzen (US-Dollar)
    @AppStorage("ai.costTotal") private var costTotal = 0.0

    @State private var prompt = ""
    @State private var hasKey = AIKeychain.apiKey != nil
    @State private var showsSettings = false
    @State private var keyInput = ""
    /// Build 156 (Kai: „mehrere Bilder auswählen“): bis zu sechs Bilder je Anweisung (Ansichten, Zeichnung + Foto)
    static let maxImages = 6
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var attachments: [UIImage] = []
    @State private var takesPhoto = false
    /// Build 143: Zeichnung als PDF bzw. Bild aus Dateien (Zeichnung → Teil)
    @State private var importsFile = false
    @AppStorage(ClaudeClient.modelKey) private var modelName = ""
    /// Build 150: Websuche (Maße von Kaufteilen aus dem Internet)
    @AppStorage(ClaudeClient.webSearchKey) private var webSearch = true

    var body: some View {
        VStack(spacing: 10) {
            header
            if !hasKey || showsSettings {
                settings
                    .scrollContentBackground(.hidden)
                    .frame(height: 340)
            } else {
                input
                if expanded {
                    history
                        .frame(height: 300)
                } else {
                    latest
                }
            }
        }
        .padding(12)
        .frame(maxWidth: 860)
        .floatingSurface(in: RoundedRectangle(cornerRadius: 18, style: .continuous), elevation: .floating)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        attach(image)
                    }
                }
                photoItems = []
            }
        }
        .fileImporter(isPresented: $importsFile, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if let image = Self.firstPageImage(url) ?? (try? Data(contentsOf: url)).flatMap(UIImage.init(data:)) {
                    attach(image)
                    if prompt.isEmpty { prompt = "Bau das Teil aus dieser Zeichnung nach." }
                }
            }
        }
        .fullScreenCover(isPresented: $takesPhoto) {
            CameraCapture { image in
                if let image { attach(image) }
                takesPhoto = false
            }
            .ignoresSafeArea()
        }
    }

    /// Bild anhängen (höchstens maxImages)
    private func attach(_ image: UIImage) {
        guard attachments.count < Self.maxImages else { return }
        attachments.append(image)
    }

    // MARK: Kopfzeile

    private func headerButton(_ systemImage: String, _ label: String, isOn: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .frame(width: 36, height: 36)
                .background(isOn ? Color.accentColor : Color.secondary.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .foregroundStyle(Color.accentColor)
            Text("KI-Assistent")
                .font(.callout.weight(.semibold))
            if session.isSending {
                ProgressView()
                    .controlSize(.small)
            }
            if hasKey {
                // Build 158: Modell direkt hier wechseln (Kostenvergleich steht in jeder Zeile)
                Menu {
                    ForEach(ClaudeClient.choices, id: \.id) { choice in
                        Button {
                            modelName = choice.id == ClaudeClient.defaultModel ? "" : choice.id
                        } label: {
                            if choice.id == ClaudeClient.model {
                                Label(choice.label, systemImage: "checkmark")
                            } else {
                                Text(choice.label)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(ClaudeClient.shortName)
                            .font(.caption.weight(.semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(Color.secondary.opacity(0.14), in: Capsule())
                }
                .disabled(session.isSending)
                .accessibilityLabel("KI-Modell wählen, jetzt \(ClaudeClient.shortName)")
            }
            if session.costTotal > 0 {
                // Build 175 (Kai): nur die Kosten dieses Projekts; die Summe über alle steht in den Einstellungen
                Text("Projekt ≈ \(ClaudeClient.dollars(session.costTotal))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Group {
                // Build 159: Raster ist beim Bauen mit der KI aus – hier wieder einblenden
                headerButton("grid", "Raster ein- oder ausblenden", isOn: !workspace.aiHidesGrid) {
                    workspace.aiHidesGrid.toggle()
                }
                headerButton("timeline.selection", "Zeitleiste ein- oder ausblenden", isOn: workspace.aiShowsTimeline) {
                    workspace.aiShowsTimeline.toggle()
                }
            }
            if hasKey {
                headerButton(expanded ? "chevron.down" : "chevron.up", expanded ? "Verlauf einklappen" : "Verlauf aufklappen") {
                    expanded.toggle()
                }
                headerButton(showsSettings ? "xmark.circle" : "gearshape", "Einstellungen") {
                    showsSettings.toggle()
                }
            }
            headerButton("xmark", "KI-Assistent schließen") {
                workspace.showsAI = false
            }
        }
    }

    /// Klein: nur die laufende bzw. letzte Anweisung – Stand, die letzten Schritte, Antwort
    @ViewBuilder private var latest: some View {
        if let entry = session.entries.last {
            VStack(alignment: .leading, spacing: 3) {
                if !entry.done && !entry.failed {
                    Text(entry.rounds == 0 ? "Claude denkt nach …" : "Runde \(entry.rounds + 1): baut, misst nach, korrigiert …")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(entry.log.suffix(entry.done ? 2 : 4).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .foregroundStyle(line.hasPrefix("✗") ? Color.red : Color.secondary)
                }
                if !entry.answer.isEmpty {
                    Text(entry.answer)
                        .font(.callout)
                        .lineLimit(4)
                        .foregroundStyle(entry.failed ? Color.red : Color.primary)
                }
                if let stats = Self.stats(entry) {
                    Text(stats)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                retryButton(entry)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text("Schreib oder diktiere, was entstehen soll – gern mit Maßen, Foto oder Zeichnung. Das Modell bleibt "
                 + "dabei sichtbar; der Pfeil nach oben zeigt den ganzen Verlauf.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Kennzahlen einer fertigen Anweisung: Schritte, Fehlversuche, Dauer, Kosten
    private static func stats(_ entry: AISession.Entry) -> String? {
        guard entry.done, let seconds = entry.seconds else { return nil }
        let good = entry.log.filter { $0.hasPrefix("✓") }.count
        let bad = entry.log.filter { $0.hasPrefix("✗") }.count
        var parts = ["\(good) Schritt\(good == 1 ? "" : "e")"]
        if bad > 0 { parts.append("\(bad) fehlgeschlagen") }
        let total = Int(seconds.rounded())
        parts.append(total >= 60 ? "\(total / 60):" + String(format: "%02d", total % 60) + " min" : "\(total) s")
        if let cost = entry.cost { parts.append("≈ " + ClaudeClient.dollars(cost)) }
        return parts.joined(separator: " · ")
    }

    /// Build 158: nach einem Neustart weitermachen. Build 159 (Kai: „kein Internet – Prompt wiederholen“): nach einem
    /// Fehler erneut senden bzw. weitermachen, wenn schon etwas gebaut ist. Build 173: der Knopf steht auch im
    /// aufgeklappten Verlauf unter jeder gescheiterten Anweisung und schickt ihre Bilder wieder mit.
    @ViewBuilder private func retryButton(_ entry: AISession.Entry) -> some View {
        if entry.interrupted == true || entry.failed, !session.isSending {
            let partly = entry.interrupted == true || entry.log.contains { $0.hasPrefix("✓") }
            if entry.id == session.entries.last?.id || !partly {
                Button {
                    resume(entry, partly: partly)
                } label: {
                    Label(Self.retryTitle(entry, partly: partly, hasImages: session.hasImages(for: entry)),
                          systemImage: partly ? "play.fill" : "arrow.clockwise")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .padding(.top, 4)
            }
        }
    }

    private static func retryTitle(_ entry: AISession.Entry, partly: Bool, hasImages: Bool) -> String {
        if partly { return "Weitermachen" }
        guard entry.imageCount > 0 else { return "Erneut senden" }
        if !hasImages { return "Erneut senden – Bilder neu anhängen" }
        return entry.imageCount == 1 ? "Erneut senden (mit Bild)" : "Erneut senden (mit \(entry.imageCount) Bildern)"
    }

    /// Fehlgeschlagene bzw. unterbrochene Anweisung noch einmal: ganz neu senden oder dort weitermachen
    private func resume(_ entry: AISession.Entry, partly: Bool) {
        if partly {
            prompt = "Mach weiter."
            send()
            return
        }
        let kept = session.images(for: entry)
        if entry.imageCount > 0, kept.isEmpty {
            // Bilder aus der Zeit vor Build 173 sind nicht gespeichert: Text zurück ins Feld, Bilder neu anhängen
            prompt = entry.prompt
            model.message = "Die Bilder dieser Anweisung sind nicht mehr gespeichert. Bitte neu anhängen und dann senden."
            return
        }
        prompt = entry.prompt
        attachments = kept
        send()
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
                Text("Den Schlüssel bekommst du in der Claude Console (platform.claude.com → Settings → API keys). Er wird nur "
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
            } footer: {
                Text("Kostenvergleich an einer größeren Anweisung (rund 350.000 Tokens hinein, davon das meiste aus dem "
                     + "Zwischenspeicher, 11.000 heraus): Haiku etwa 0,07 $, Sonnet 0,25 $, Opus 0,50 $, Fable 0,95 $. "
                     + "Opus und Fable denken vor jeder Antwort länger nach – das zählt als Ausgabe und kann den Betrag "
                     + "erhöhen. Das Modell lässt sich auch oben im KI-Fenster wechseln.")
            }
            Section {
                LabeledContent("Dieses Projekt", value: "≈ " + ClaudeClient.dollars(session.costTotal))
                LabeledContent("Alle Projekte zusammen", value: "≈ " + ClaudeClient.dollars(costTotal))
                Button("Zähler für alle Projekte zurücksetzen") { costTotal = 0 }
                    .disabled(costTotal <= 0)
                Button("Gesprächsverlauf dieses Projekts leeren", role: .destructive) { session.clear() }
                    .disabled(session.entries.isEmpty || session.isSending)
            } header: {
                Text("Kosten")
            } footer: {
                Text("Schätzung aus den Token-Zahlen und den Listenpreisen (Stand Dezember 2026), ohne Websuche. "
                     + "Maßgeblich ist die Abrechnung in der Claude Console.")
            }
            Section {
                Toggle("Im Internet nachsehen", isOn: $webSearch)
            } footer: {
                Text("Claude darf Maße von Kaufteilen und Normteilen im Internet suchen (z. B. „Gehäuse für …“). Die Suche "
                     + "läuft bei Anthropic und kostet pro Suche extra. Nicht jedes Konto hat sie freigeschaltet – dann "
                     + "arbeitet Claude ohne.")
            }
        }
    }

    // MARK: Eingabe

    private var input: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                HStack(spacing: 6) {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: Self.maxImages, matching: .images) {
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
                    if !attachments.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(attachments.indices, id: \.self) { k in
                                    Image(uiImage: attachments[k])
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 56, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .overlay(alignment: .topTrailing) {
                                            Button {
                                                if attachments.indices.contains(k) { attachments.remove(at: k) }
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.system(size: 18))
                                                    .foregroundStyle(Color.white, Color.black.opacity(0.6))
                                            }
                                            .buttonStyle(.plain)
                                            .offset(x: 5, y: -5)
                                            .accessibilityLabel("Bild \(k + 1) entfernen")
                                        }
                                }
                                Text(attachments.count == 1 ? "1 Bild – weitere möglich (bis \(Self.maxImages))"
                                                            : "\(attachments.count) Bilder")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 5)
                            .padding(.trailing, 5)
                        }
                    }
                    // Build 157: kurzer Platzhalter – der lange wurde in der schmalen Karte abgeschnitten
                    TextField("Was soll entstehen? Mit Maßen, gern mit Foto oder Zeichnung", text: $prompt, axis: .vertical)
                        .lineLimit(1...5)
                }
                .padding(10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                // Build 160: während die KI baut, ist der Sendeknopf ein Stopp-Knopf (Kosten im Griff behalten)
                Button {
                    if session.isSending {
                        session.stop()
                    } else {
                        send()
                    }
                } label: {
                    Image(systemName: session.isSending ? "stop.fill" : "arrow.up")
                        .font(.system(size: session.isSending ? 16 : 20, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(session.isSending ? Color.red : (canSend ? Color.accentColor : Color.gray.opacity(0.5)),
                                    in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend && !session.isSending)
                .accessibilityLabel(session.isSending ? "Anhalten" : "Senden")
            }
        }
    }

    private var canSend: Bool {
        !session.isSending && (!prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    // MARK: Verlauf

    private var history: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if session.entries.isEmpty {
                    Text("Schreib, was entstehen soll, oder häng ein Foto bzw. eine Handskizze mit Maßen an. Claude kann "
                         + "zeichnen, extrudieren, drehen, Sweep und Loft, Muster, Spiegeln, Schale, runden und fasen, "
                         + "Bohrungen in jeder Richtung, Boolesch, Profilrahmen, Blechteile mit Laschen, Material setzen "
                         + "und vorhandene Werte im Verlauf ändern („mach die Platte 30 mm länger“). Claude misst nach "
                         + "jedem Schritt nach, kann sich das Modell ansehen und Maße von Kaufteilen im Internet suchen. "
                         + "Jeder Schritt steht im Verlauf; danach kommt ein Änderungsbericht.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(session.entries.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            if let thumbnail = session.thumbnails[entry.id] {
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            Text((entry.prompt.isEmpty ? "Foto nachbauen" : entry.prompt)
                                 + (entry.imageCount > 1 ? "  · \(entry.imageCount) Bilder" : ""))
                                .font(.callout.weight(.semibold))
                        }
                        if !entry.done && !entry.failed {
                            HStack(spacing: 6) {
                                ProgressView()
                                Text(entry.rounds == 0 ? "Claude denkt nach …" : "Runde \(entry.rounds + 1): baut, misst nach, korrigiert …")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if !entry.answer.isEmpty {
                            Text(entry.answer)
                                .font(.callout)
                                .foregroundStyle(entry.failed ? Color.red : Color.primary)
                        }
                        retryButton(entry)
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
        var images = attachments
        // Build 173: Die vorige Anweisung ist gescheitert, bevor Claude ihre Bilder gesehen hat, und die neue hat
        // keine eigenen (z. B. „Versuche es erneut“): ihre Bilder gehen wieder mit
        if images.isEmpty, let last = session.entries.last, last.failed, last.imageCount > 0,
           !last.log.contains(where: { $0.hasPrefix("✓") }) {
            images = session.images(for: last)
        }
        prompt = ""
        attachments = []
        session.isSending = true
        let index = session.begin(prompt: text, thumbnail: images.first, imageCount: images.count)
        if images.isEmpty {
            session.retryImages = nil
        } else {
            session.retryImages = (id: session.entries[index].id, images: images)
        }
        let started = Date()
        var content: [[String: Any]] = []
        var stored: [Data] = []
        for (k, image) in images.enumerated() {
            guard let data = Self.jpeg(image) else { continue }
            stored.append(data)
            // Mehrere Bilder nummerieren, damit Claude und der Nutzer sich auf „Bild 2“ beziehen können
            if images.count > 1 { content.append(["type": "text", "text": "Bild \(k + 1):"]) }
            let source: [String: Any] = ["type": "base64", "media_type": "image/jpeg", "data": data.base64EncodedString()]
            content.append(["type": "image", "source": source])
        }
        // Verkleinert im Projekt ablegen, damit „Erneut senden“ sie auch nach einem Neustart noch hat
        session.storeImages(stored, for: session.entries[index].id)
        let fallback = images.count > 1 ? "Bau das Teil nach – die Bilder zeigen es aus mehreren Ansichten."
                                        : "Bau das Teil auf dem Foto nach."
        let instruction = text.isEmpty ? fallback : text
        content.append(["type": "text", "text": "AKTUELLES MODELL:\n\(model.aiContext)\n\nANWEISUNG:\n\(instruction)"])
        let agent = AIAgent(model: model)
        model.aiBusy = true
        // Build 165: Speichern einmal je Runde statt nach jedem Einzelschritt
        model.savesDeferred = true
        session.task = Task { @MainActor in
            defer {
                model.savesDeferred = false
                model.flushDeferredSave()
                model.aiBusy = false
                session.isSending = false
                session.entries[index].seconds = Date().timeIntervalSince(started)
                session.entries[index].done = true
                session.save()
            }
            // Gespräch: die letzten drei Anweisungen (ohne ihre Bilder), dann die neue
            let first: [String: Any] = ["role": "user", "content": content]
            // Build 185: Runden mit leerer Antwort (früher gemerkte Ablehnungen) nicht mitschicken – die API lehnte
            // sonst auch die folgenden Anweisungen ab
            let usable = session.pastTurns.filter { Self.isUsableTurn($0) }
            var messages: [[String: Any]] = usable.suffix(3).flatMap { $0 } + [first]
            let turnStart = messages.count - 1
            var answer = ""
            var finished = false
            var refused = false
            var lastStop = ""
            ClaudeClient.usage = ClaudeClient.Usage()
            do {
                for round in 0..<ClaudeClient.maxRounds {
                    try Task.checkCancellation()
                    CrashLog.note("KI: Runde \(round + 1), Modell \(ClaudeClient.shortName), \(model.bodies.count) Körper")
                    session.entries[index].rounds = round
                    let reply = try await ClaudeClient.send(messages: messages, key: key)
                    lastStop = reply.stop
                    // Build 185 (Kai: „keine Antwort“ auf eine Anweisung): Die Sicherheitsprüfung von Anthropic hat
                    // abgelehnt – das sagen, statt nichts zu zeigen, und die Anweisung nicht ins Gespräch übernehmen
                    if reply.stop == "refusal" {
                        refused = true
                        answer = Self.refusalMessage(ClaudeClient.lastRefusal, partial: reply.text)
                        break
                    }
                    if !reply.text.isEmpty { answer = reply.text }
                    messages.append(["role": "assistant", "content": reply.content])
                    // Websuche läuft bei Anthropic weiter: dieselbe Unterhaltung ohne neue Nachricht erneut senden
                    if reply.stop == "pause_turn" { continue }
                    guard !reply.calls.isEmpty else {
                        finished = true
                        break
                    }
                    var results: [[String: Any]] = []
                    // Build 154: Körpernummern dieser Runde festhalten (mehrere Aufrufe, Körper fallen weg)
                    agent.beginRound()
                    for call in reply.calls {
                        if call.name == "view_model" {
                            let blocks = await viewModel(call.input)
                            agent.log.append(blocks.count > 1 ? "· Modell angesehen (\(call.input["view"] as? String ?? "iso"))"
                                                              : "✗ Bild des Modells nicht verfügbar")
                            results.append(["type": "tool_result", "tool_use_id": call.id, "content": blocks,
                                            "is_error": blocks.count < 2])
                        } else if call.name == "animate_joint" {
                            // Build 159: Bewegung zeigen – wartet, bis die Animation durch ist
                            let result = await agent.animateJoint(call.input)
                            results.append(["type": "tool_result", "tool_use_id": call.id, "content": result,
                                            "is_error": result.hasPrefix("Fehler")])
                        } else if call.name == "stress_test" {
                            // Belastungsprüfung rechnet im Hintergrund
                            let result = await agent.stressTest(call.input)
                            results.append(["type": "tool_result", "tool_use_id": call.id, "content": result,
                                            "is_error": result.hasPrefix("Fehler")])
                        } else {
                            let result = agent.execute(call)
                            results.append(["type": "tool_result", "tool_use_id": call.id, "content": result,
                                            "is_error": result.hasPrefix("Fehler")])
                        }
                        session.entries[index].log = agent.log
                    }
                    if round == ClaudeClient.maxRounds - 1 {
                        answer += answer.isEmpty ? "" : " "
                        answer += "(Nach \(ClaudeClient.maxRounds) Runden beendet – mit „mach weiter“ geht es weiter.)"
                    }
                    if let note = agent.renumberingNote() { results.append(["type": "text", "text": note]) }
                    // Stand sichern: wird die App jetzt beendet, stehen Modell und Protokoll bis hierher im Projekt
                    model.flushDeferredSave()
                    session.save()
                    messages.append(["role": "user", "content": results])
                }
                if answer.isEmpty && agent.log.isEmpty {
                    // Build 185: sagen, warum nichts kam
                    if lastStop == "max_tokens" {
                        answer = "Keine Antwort: Die KI hat ihre Längengrenze schon beim Nachdenken erreicht. "
                            + "Die Anweisung kürzer fassen oder in Schritte teilen."
                    } else {
                        answer = "Keine Antwort (Abbruchgrund der KI: \(lastStop.isEmpty ? "unbekannt" : lastStop))."
                    }
                }
                session.entries[index].answer = answer
            } catch is CancellationError {
                // Build 160: angehalten – kein Fehler; „Weitermachen“ setzt fort
                session.entries[index].answer = (answer.isEmpty ? "" : answer + "\n")
                    + "Angehalten. Was schon gebaut ist, bleibt – „Weitermachen“ setzt fort."
                session.entries[index].interrupted = true
            } catch {
                session.entries[index].answer = error.localizedDescription
                session.entries[index].failed = true
            }
            session.entries[index].log = agent.log
            // Build 153: Verbrauch dieser Anweisung im Protokoll
            let used = ClaudeClient.usage
            if used.totalInput + used.output > 0 {
                var line = "· Verbrauch: \(used.totalInput.formatted()) Tokens hinein"
                if used.cacheRead > 0 { line += " (davon \(used.cacheRead.formatted()) günstig aus dem Zwischenspeicher)" }
                line += ", \(used.output.formatted()) heraus"
                // Build 157: Betrag dazu, Summe läuft mit
                if let cost = ClaudeClient.cost(used) {
                    line += " (≈ \(ClaudeClient.dollars(cost)))"
                    costTotal += cost
                    session.addCost(cost)
                    session.entries[index].cost = cost
                }
                session.entries[index].log.append(line)
            }
            if agent.changedSomething {
                session.entries[index].report = agent.report()
                workspace.send(.fitAll)
            }
            // Für die nächste Anweisung merken – nur vollständig beendete Runden (sonst fehlten Werkzeug-Ergebnisse
            // und die API lehnte das Gespräch ab); nach Abbruch oder Fehler steht stattdessen eine kurze Notiz
            if refused {
                // Abgelehnte Anweisung nicht merken (sonst lehnt die API auch die nächsten ab)
            } else if finished {
                session.pastTurns.append(Self.withoutImages(Array(messages[turnStart...])))
            } else {
                let done = agent.log.filter { $0.hasPrefix("✓") }.joined(separator: "\n")
                let note = "Vorige Anweisung: \(instruction)\nSie wurde nicht fertig. Erledigt:\n\(done.isEmpty ? "nichts" : done)"
                session.pastTurns.append([["role": "user", "content": note],
                                  ["role": "assistant", "content": "Verstanden – ich mache dort weiter."]])
            }
            if session.pastTurns.count > 6 { session.pastTurns.removeFirst(session.pastTurns.count - 6) }
        }
    }

    /// Bild des Modells für Claude: Ansicht einschwenken, einpassen, aufnehmen (Werkzeug „view_model“).
    private func viewModel(_ input: [String: Any]) async -> [[String: Any]] {
        let name = input["view"] as? String ?? "iso"
        let normals: [String: SIMD3<Float>] = ["iso": [1, -1, 0.85], "top": [0, 0, 1], "bottom": [0, 0, -1],
                                               "front": [0, -1, 0], "back": [0, 1, 0], "left": [-1, 0, 0],
                                               "right": [1, 0, 0]]
        workspace.send(.look(normals[name] ?? SIMD3<Float>(1, -1, 0.85)))
        try? await Task.sleep(for: .milliseconds(600))
        workspace.send(.fitAll)
        try? await Task.sleep(for: .milliseconds(300))
        guard let image = workspace.snapshot?(CGSize(width: 1000, height: 750)), let encoded = Self.encode(image) else {
            return [["type": "text", "text": "Fehler: Bild des Modells nicht verfügbar."]]
        }
        return [["type": "text", "text": "Ansicht „\(name)“ (Kamera auf der Seite \(name), Modell eingepasst). Z zeigt nach oben."],
                ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": encoded]]]
    }

    /// Nachrichten ohne Bilder (Fotos, Modellbilder) – für das Gedächtnis des Gesprächs, damit es klein bleibt.
    /// Build 185: Meldung, wenn die Sicherheitsprüfung von Anthropic eine Anweisung ablehnt
    static func refusalMessage(_ detail: String, partial: String) -> String {
        var message = "Abgelehnt: Die Sicherheitsprüfung des KI-Dienstes (Anthropic) hat diese Anweisung nicht zugelassen"
        message += detail.isEmpty ? "." : " – \(detail)."
        message += " Es wurde nichts gebaut. Das entscheidet der KI-Dienst, nicht PencilCAD; meist liegt es am Thema "
            + "der Anweisung (z. B. Waffen). Die Anweisung wird nicht ins Gespräch übernommen – du kannst normal "
            + "weiterarbeiten oder das Teil mit den Werkzeugen von Hand konstruieren."
        return partial.isEmpty ? message : partial + "\n" + message
    }

    /// Build 185: Eine gemerkte Runde taugt nur, wenn jede Nachricht darin Inhalt hat
    static func isUsableTurn(_ turn: [[String: Any]]) -> Bool {
        for message in turn {
            if let text = message["content"] as? String {
                if text.isEmpty { return false }
            } else if let blocks = message["content"] as? [Any] {
                if blocks.isEmpty { return false }
            } else {
                return false
            }
        }
        return !turn.isEmpty
    }

    private static func withoutImages(_ messages: [[String: Any]]) -> [[String: Any]] {
        func strip(_ blocks: [[String: Any]]) -> [[String: Any]] {
            blocks.map { block -> [String: Any] in
                if block["type"] as? String == "image" { return ["type": "text", "text": "[Bild, nicht mehr angehängt]"] }
                if block["type"] as? String == "tool_result", let inner = block["content"] as? [[String: Any]] {
                    var copy = block
                    copy["content"] = strip(inner)
                    return copy
                }
                return block
            }
        }
        return messages.map { message -> [String: Any] in
            guard let blocks = message["content"] as? [[String: Any]] else { return message }
            var copy = message
            copy["content"] = strip(blocks)
            return copy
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
        jpeg(image)?.base64EncodedString()
    }

    /// Bild auf höchstens 1568 Punkte Kantenlänge verkleinert als JPEG
    static func jpeg(_ image: UIImage) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 1568 / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}
