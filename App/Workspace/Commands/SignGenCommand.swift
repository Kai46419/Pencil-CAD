import SwiftUI
import simd

// Build 208 (Kai: Generatoren nacheinander – hier Schilder mit Text): Namens-, Tür- und Typenschilder
// (SignGenerator.swift). Bis zu drei Zeilen, Schrift wird auf Wunsch eingepasst.

enum SignKey {
    static let line1 = "line1"
    static let line2 = "line2"
    static let line3 = "line3"
    static let template = "template"
    static let width = "width"
    static let height = "height"
    static let plate = "plate"
    static let corner = "corner"
    static let shape = "shape"
    static let style = "style"
    static let relief = "relief"
    static let font = "font"
    static let fit = "fit"
    static let capHeight = "capHeight"
    static let margin = "margin"
    static let frame = "frame"
    static let frameWidth = "frameWidth"
    static let holes = "holes"
    static let holeSize = "holeSize"
}

enum SignGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genSign
    static let title = "Schild"
    static let icon = "textformat.abc"
    static var explanation: String? {
        "Schilder mit Text: bis zu drei Zeilen eintippen, die Schrift wird auf Wunsch so groß wie möglich eingepasst. "
            + "Die Schrift steht erhaben auf der Platte, ist vertieft, liegt bündig als zweite Farbe darin oder ist "
            + "ganz ausgeschnitten. Dazu Rahmen und Befestigungslöcher."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "sign.presets",
        valueKeys: [SignKey.width, SignKey.height, SignKey.plate, SignKey.corner, SignKey.relief, SignKey.capHeight,
                    SignKey.margin, SignKey.frameWidth, SignKey.holeSize],
        choiceKeys: [SignKey.line1, SignKey.line2, SignKey.line3, SignKey.template, SignKey.shape, SignKey.style,
                     SignKey.font, SignKey.holes],
        flagKeys: [SignKey.fit, SignKey.frame])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.choices[SignKey.line1] = "Werkstatt"
        cmd.choices[SignKey.line2] = ""
        cmd.choices[SignKey.line3] = ""
        cmd.choices[SignKey.template] = "name"
        cmd.choices[SignKey.shape] = SignShape.rounded.rawValue
        cmd.choices[SignKey.style] = SignStyle.raised.rawValue
        cmd.choices[SignKey.font] = "Helvetica-Bold"
        cmd.choices[SignKey.holes] = "0"
        cmd.flags[SignKey.fit] = true
        cmd.flags[SignKey.frame] = false
        cmd.putNumber(SignKey.width, 76)
        cmd.putNumber(SignKey.height, 25)
        cmd.putNumber(SignKey.plate, 2)
        cmd.putNumber(SignKey.corner, 3)
        cmd.putNumber(SignKey.relief, 0.6)
        cmd.putNumber(SignKey.capHeight, 8)
        cmd.putNumber(SignKey.margin, 3)
        cmd.putNumber(SignKey.frameWidth, 1.5)
        cmd.putNumber(SignKey.holeSize, 4)
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße einer Vorlage einsetzen
    static func applyTemplate(_ template: String, to cmd: ModelCommand) {
        switch template {
        case "door":
            cmd.putNumber(SignKey.width, 149)
            cmd.putNumber(SignKey.height, 52.5)
            cmd.putNumber(SignKey.plate, 3)
            cmd.putNumber(SignKey.corner, 4)
            cmd.putNumber(SignKey.margin, 6)
            cmd.choices[SignKey.shape] = SignShape.rounded.rawValue
            cmd.choices[SignKey.holes] = "2"
        case "label":
            cmd.putNumber(SignKey.width, 36)
            cmd.putNumber(SignKey.height, 11)
            cmd.putNumber(SignKey.plate, 1)
            cmd.putNumber(SignKey.corner, 1)
            cmd.putNumber(SignKey.margin, 1.5)
            cmd.putNumber(SignKey.relief, 0.4)
            cmd.choices[SignKey.shape] = SignShape.rounded.rawValue
            cmd.choices[SignKey.holes] = "0"
        case "tag":
            cmd.putNumber(SignKey.width, 55)
            cmd.putNumber(SignKey.height, 20)
            cmd.putNumber(SignKey.plate, 2)
            cmd.putNumber(SignKey.margin, 2.5)
            cmd.choices[SignKey.shape] = SignShape.pill.rawValue
            cmd.choices[SignKey.holes] = "1"
        default:
            cmd.putNumber(SignKey.width, 76)
            cmd.putNumber(SignKey.height, 25)
            cmd.putNumber(SignKey.plate, 2)
            cmd.putNumber(SignKey.corner, 3)
            cmd.putNumber(SignKey.margin, 3)
            cmd.choices[SignKey.shape] = SignShape.rounded.rawValue
            cmd.choices[SignKey.holes] = "0"
        }
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> SignSpec {
        var spec = SignSpec()
        var lines: [String] = []
        for key in [SignKey.line1, SignKey.line2, SignKey.line3] {
            let line: String = cmd.option(key, default: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty { lines.append(String(line.prefix(40))) }
        }
        spec.lines = lines
        spec.width = cmd.number(SignKey.width, default: 76)
        spec.height = cmd.number(SignKey.height, default: 25)
        spec.plate = cmd.number(SignKey.plate, default: 2)
        spec.corner = cmd.number(SignKey.corner, default: 3)
        spec.shape = SignShape(rawValue: cmd.option(SignKey.shape, default: "")) ?? .rounded
        spec.style = SignStyle(rawValue: cmd.option(SignKey.style, default: "")) ?? .raised
        spec.relief = cmd.number(SignKey.relief, default: 0.6)
        spec.fontName = cmd.option(SignKey.font, default: "Helvetica-Bold")
        spec.fit = cmd.isOn(SignKey.fit, default: true)
        spec.capHeight = cmd.number(SignKey.capHeight, default: 8)
        spec.margin = cmd.number(SignKey.margin, default: 3)
        spec.frame = cmd.isOn(SignKey.frame, default: false)
        spec.frameWidth = cmd.number(SignKey.frameWidth, default: 1.5)
        spec.holes = Int(cmd.option(SignKey.holes, default: "0")) ?? 0
        spec.holeSize = cmd.number(SignKey.holeSize, default: 4)
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: SignSpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.width / 2)
    }

    static func preview(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        CommandCache.run(cmd) { compute(cmd, ws) }
    }

    private static func compute(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        let model = ws.model
        let spec = Self.spec(cmd)
        model.message = nil
        guard model.requireKernel() else { return model.message }
        let base: SIMD3<Double> = origin(cmd, spec: spec)
        let built = model.signShapes(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        // Die Schrift ist ein eigener, eingefärbter Körper – so sieht man gleich, was die zweite Farbe wird
        var added: [SceneBody] = []
        var plateBody = model.newBody(result.plate, name: "Schild")
        plateBody.name = "Schild"
        added.append(plateBody)
        if let letters = result.letters {
            var letterBody = model.newBody(letters, name: "Schild Schrift")
            letterBody.name = "Schild Schrift"
            letterBody.color = GeneratorColor.second
            added.append(letterBody)
        }
        model.showPreview(model.bodies + added, name: "Schild")
        cmd.choices[GeneratorKey.blocks] = "\(spec.style.rawValue)\t\(spec.style.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec, result)
        return nil
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: SignSpec, _ result: SignResult) -> [String] {
        var lines: [String] = []
        lines.append("\(number(spec.width)) × \(number(spec.height)) × \(number(spec.plate)) mm")
        if result.characters > 0 {
            let rows: String = spec.lines.count == 1 ? "einer Zeile" : "\(spec.lines.count) Zeilen"
            lines.append("\(result.characters) Zeichen in \(rows) · Schrifthöhe \(number(result.capHeight)) mm (Großbuchstaben)")
            switch spec.style {
            case .raised: lines.append("Schrift \(number(spec.relief, 2)) mm erhaben")
            case .engraved: lines.append("Schrift \(number(spec.relief, 2)) mm vertieft")
            case .inlay: lines.append("Schrift \(number(spec.relief, 2)) mm tief eingelegt · zwei Körper")
            case .cut: lines.append("Schrift durchgehend ausgeschnitten")
            }
        } else {
            lines.append("Ohne Text")
        }
        if spec.holeCount > 0 {
            let word: String = spec.holeCount == 1 ? "Loch" : "Löcher"
            lines.append("\(spec.holeCount) \(word) Ø \(number(spec.holeSize)) mm")
        }
        var volume: Double = result.plate.volume
        if let letters = result.letters { volume += letters.volume }
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zum Druck; nil = nichts zu sagen
    static func advice(_ spec: SignSpec, _ result: SignResult) -> String? {
        if result.characters > 0, result.capHeight < 4 {
            return "Schrift unter 4 mm Höhe wird mit einer 0,4-mm-Düse kaum lesbar. Kürzerer Text, weniger Zeilen oder ein größeres Schild helfen."
        }
        switch spec.style {
        case .raised:
            return "Für zwei Farben: im Slicer bei \(number(spec.plate)) mm Höhe eine Pause zum Filamentwechsel setzen."
        case .engraved:
            if spec.relief < 0.8 { return "Vertiefte Schrift liest sich ab etwa 0,8 mm Tiefe gut (vier Schichten bei 0,2 mm)." }
            return nil
        case .inlay:
            return "Schild und Schrift sind zwei Körper – im Slicer jedem eine Farbe zuweisen."
        case .cut:
            return "Bei „Ausgeschnitten“ fallen die Innenteile von Buchstaben wie O, A und B heraus – wie bei einer Schablone."
        }
    }

    /// Antippen im Modell ändert nichts: die Vorschau soll man gefahrlos drehen und antippen können.
    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        true
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.error == nil && ws.model.hasPreview
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        ws.model.commitPreview()
        ws.model.message = "Schild angelegt."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(SignRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        let label: String = spec.lines.first ?? "Schild"
        return "\(label) \(number(spec.width)) × \(number(spec.height))"
    }
}

/// Textzeile des Schilds: tippen, kurz warten, dann rechnet die Vorschau neu
private struct SignTextRow: View {
    let title: String
    @ObservedObject var cmd: ModelCommand
    let key: String
    let workspace: Workspace

    @State private var text = ""
    @State private var pending: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(title, text: $text)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { apply() }
                .onChange(of: text) { _, _ in schedule() }
        }
        .onAppear { text = cmd.option(key, default: "") }
        .onChange(of: cmd.choices[key]) { _, stored in
            // Vorlage geladen: das Feld folgt dem gespeicherten Text
            let value: String = stored ?? ""
            if value != text { text = value }
        }
    }

    private func schedule() {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            apply()
        }
    }

    private func apply() {
        pending?.cancel()
        guard cmd.option(key, default: "") != text else { return }
        cmd.choices[key] = text
        CommandCache.refreshNow(cmd, workspace)
    }
}

private struct SignRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = SignKey

    private static let templates = [CommandChoice(id: "name", title: "Namensschild"), CommandChoice(id: "door", title: "Türschild"),
                                    CommandChoice(id: "label", title: "Etikett"), CommandChoice(id: "tag", title: "Anhänger")]
    private static let shapes = SignShape.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let styles = SignStyle.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let fonts = SketchText.fonts.map { CommandChoice(id: $0.name, title: $0.title) }
    private static let holeChoices = [CommandChoice(id: "0", title: "Keine"), CommandChoice(id: "1", title: "1"),
                                      CommandChoice(id: "2", title: "2"), CommandChoice(id: "4", title: "4")]

    private var shape: SignShape {
        SignShape(rawValue: cmd.option(Key.shape, default: "")) ?? .rounded
    }
    private var style: SignStyle {
        SignStyle(rawValue: cmd.option(Key.style, default: "")) ?? .raised
    }
    private var fits: Bool { cmd.isOn(Key.fit, default: true) }
    private var framed: Bool { cmd.isOn(Key.frame, default: false) }
    private var hasHoles: Bool { cmd.option(Key.holes, default: "0") != "0" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: SignGenCommand.presets) { SignGenCommand.presetName(cmd) }
            PaletteSection("Text", collapsible: false) { words }
            PaletteSection("Schild", collapsible: false) { board }
            PaletteSection("Ausführung", collapsible: false) { finish }
        }
    }

    @ViewBuilder private var words: some View {
        SignTextRow(title: "Zeile 1", cmd: cmd, key: Key.line1, workspace: ws)
        SignTextRow(title: "Zeile 2", cmd: cmd, key: Key.line2, workspace: ws)
        SignTextRow(title: "Zeile 3", cmd: cmd, key: Key.line3, workspace: ws)
        CommandOptionRow(title: "Schrift", cmd: cmd, key: Key.font, options: Self.fonts, fallback: "Helvetica-Bold",
                         workspace: ws)
        CommandFlagRow(title: "Schrift einpassen", cmd: cmd, key: Key.fit, fallback: true, workspace: ws)
        if !fits {
            CommandNumberRow(title: "Schrifthöhe", cmd: cmd, key: Key.capHeight, fallback: 8, workspace: ws,
                             adjust: { min(max($0, 1.5), 100) })
        }
    }

    @ViewBuilder private var board: some View {
        CommandOptionRow(title: "Vorlage", cmd: cmd, key: Key.template, options: Self.templates, fallback: "name",
                         workspace: ws, then: { chosen in SignGenCommand.applyTemplate(chosen, to: cmd) })
        CommandOptionRow(title: "Form", cmd: cmd, key: Key.shape, options: Self.shapes,
                         fallback: SignShape.rounded.rawValue, workspace: ws)
        CommandNumberRow(title: "Breite", cmd: cmd, key: Key.width, fallback: 76, workspace: ws,
                         adjust: { min(max($0, 10), 400) })
        CommandNumberRow(title: "Höhe", cmd: cmd, key: Key.height, fallback: 25, workspace: ws,
                         adjust: { min(max($0, 6), 400) })
        CommandNumberRow(title: "Dicke der Platte", cmd: cmd, key: Key.plate, fallback: 2, workspace: ws,
                         adjust: { min(max($0, 0.6), 20) })
        if shape == .rounded {
            CommandNumberRow(title: "Eckenradius", cmd: cmd, key: Key.corner, fallback: 3, workspace: ws,
                             adjust: { min(max($0, 0), 100) })
        }
        CommandNumberRow(title: "Rand um die Schrift", cmd: cmd, key: Key.margin, fallback: 3, workspace: ws,
                         adjust: { min(max($0, 0.5), 50) })
    }

    @ViewBuilder private var finish: some View {
        CommandOptionRow(title: "Art der Schrift", cmd: cmd, key: Key.style, options: Self.styles,
                         fallback: SignStyle.raised.rawValue, workspace: ws)
        if style != .cut {
            CommandNumberRow(title: style == .raised ? "Höhe der Schrift" : "Tiefe der Schrift", cmd: cmd, key: Key.relief,
                             fallback: 0.6, workspace: ws, adjust: { min(max($0, 0.2), 10) })
        }
        if style == .raised {
            CommandFlagRow(title: "Rahmen", cmd: cmd, key: Key.frame, fallback: false, workspace: ws)
        }
        if style == .raised, framed {
            CommandNumberRow(title: "Rahmenbreite", cmd: cmd, key: Key.frameWidth, fallback: 1.5, workspace: ws,
                             adjust: { min(max($0, 0.8), 10) })
        }
        CommandOptionRow(title: "Befestigungslöcher", cmd: cmd, key: Key.holes, options: Self.holeChoices, fallback: "0",
                         workspace: ws)
        if hasHoles {
            CommandNumberRow(title: "Loch Ø", cmd: cmd, key: Key.holeSize, fallback: 4, workspace: ws,
                             adjust: { min(max($0, 1.5), 12) })
        }
    }
}
