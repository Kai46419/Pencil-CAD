import SwiftUI
import simd

// Build 200 (Kai: Generatoren nacheinander – hier Schellen und Kabelclips): Schnappclip und Sattelschelle für Rohre
// und Kabel (ClipGenerator.swift). Links das Info-Fenster mit Maßen, Öffnung und Material.

enum ClipKey {
    static let kind = "kind"
    static let diameter = "diameter"
    static let width = "width"
    static let wall = "wall"
    static let base = "base"
    static let count = "count"
    static let opening = "opening"
    static let screws = "screws"
    static let screw = "screw"
    static let countersink = "countersink"
}

enum ClipGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genClip
    static let title = "Schellen-Generator"
    static let icon = "paperclip"
    static var explanation: String? {
        "Halter für Rohre und Kabel: als Schnappclip, in den die Leitung einrastet, oder als Sattelschelle zum "
            + "Festschrauben. Durchmesser der Leitung, Breite und Wand eingeben. Das Teil liegt auf der Seite – genau "
            + "so wird es gedruckt, dann halten die Arme."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "clip.presets",
        valueKeys: [ClipKey.diameter, ClipKey.width, ClipKey.wall, ClipKey.base, ClipKey.count],
        choiceKeys: [ClipKey.kind, ClipKey.opening, ClipKey.screw],
        flagKeys: [ClipKey.screws, ClipKey.countersink])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(ClipKey.diameter, 16)
        cmd.putNumber(ClipKey.width, 12)
        cmd.putNumber(ClipKey.wall, 2)
        cmd.putNumber(ClipKey.base, 3)
        cmd.putNumber(ClipKey.count, 1)
        cmd.choices[ClipKey.kind] = ClipKind.snap.rawValue
        cmd.choices[ClipKey.opening] = "0.85"
        cmd.choices[ClipKey.screw] = HingeScrew.m4.rawValue
        cmd.flags[ClipKey.screws] = true
        cmd.flags[ClipKey.countersink] = true
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> ClipSpec {
        var spec = ClipSpec()
        spec.kind = ClipKind(rawValue: cmd.option(ClipKey.kind, default: "")) ?? .snap
        spec.diameter = cmd.number(ClipKey.diameter, default: 16)
        spec.width = cmd.number(ClipKey.width, default: 12)
        spec.wall = cmd.number(ClipKey.wall, default: 2)
        spec.base = cmd.number(ClipKey.base, default: 3)
        spec.count = spec.kind == .snap ? Int(cmd.number(ClipKey.count, default: 1).rounded()) : 1
        spec.opening = Double(cmd.option(ClipKey.opening, default: "0.85")) ?? 0.85
        spec.screws = cmd.isOn(ClipKey.screws, default: true)
        spec.screw = HingeScrew(rawValue: cmd.option(ClipKey.screw, default: "")) ?? .m4
        spec.countersink = cmd.isOn(ClipKey.countersink, default: true)
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: ClipSpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.half)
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
        let built = model.clipShape(spec, at: base)
        guard let shape = built.shape else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        let name: String = "\(spec.kind.rawValue) Ø \(number(spec.diameter))"
        model.showGenerator([GeneratorPart(shape: shape, name: name, cutColor: nil)], title: spec.kind.rawValue,
                            cut: false, planeY: base.y)
        cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, volume: shape.volume).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: ClipSpec, volume: Double) -> [String] {
        var lines: [String] = []
        let rings: String = spec.count > 1 ? "\(spec.count) Ringe für" : "Für"
        lines.append("\(rings) Ø \(number(spec.diameter)) mm · Breite \(number(spec.width)) mm")
        lines.append("Anschraubfläche \(number(2 * spec.half)) mm lang, \(number(spec.tall)) mm hoch")
        if spec.kind == .snap {
            lines.append("Öffnung \(number(spec.mouth)) mm · Dehnung beim Einrasten etwa \(number(spec.strain)) %")
        }
        if spec.screws {
            let sunk: String = spec.countersink ? ", gesenkt" : ""
            lines.append("2 Löcher Ø \(number(spec.screw.hole)) mm für \(spec.screw.rawValue)\(sunk)")
        }
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: ClipSpec) -> String? {
        if spec.kind == .snap, spec.strain > 2.5 {
            return "Die Arme dehnen sich beim Einrasten stark (\(number(spec.strain)) %). In PLA brechen sie dann leicht – "
                + "PETG nehmen, die Öffnung größer oder die Wand dünner wählen."
        }
        if spec.kind == .snap, spec.strain > 1.4 {
            return "Für häufiges Ein- und Ausclipsen besser PETG als PLA nehmen."
        }
        return "So drucken, wie es liegt. Stehend gedruckt bricht die Schelle an den Schichten."
    }

    /// Antippen im Modell ändert nichts: die Vorschau soll man gefahrlos drehen und antippen können.
    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        true
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.error == nil && ws.model.hasPreview
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        let spec = Self.spec(cmd)
        ws.model.commitPreview()
        ws.model.message = "\(spec.kind.rawValue) angelegt – liegt auf der Seite, so wird gedruckt."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(ClipRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        return "\(spec.kind.rawValue) Ø \(number(spec.diameter)), \(number(spec.width)) breit"
    }
}

private struct ClipRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = ClipKey

    private static let kinds = ClipKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let screwKinds = HingeScrew.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let openings = [CommandChoice(id: "0.75", title: "Fest"), CommandChoice(id: "0.85", title: "Mittel"),
                                   CommandChoice(id: "0.92", title: "Leicht")]

    private var kind: ClipKind {
        ClipKind(rawValue: cmd.option(Key.kind, default: "")) ?? .snap
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: ClipGenCommand.presets) { ClipGenCommand.presetName(cmd) }
            PaletteSection("Schelle", collapsible: false) { sizes }
            PaletteSection("Befestigung", collapsible: false) { fixing }
        }
    }

    @ViewBuilder private var sizes: some View {
        CommandOptionRow(title: "Art", cmd: cmd, key: Key.kind, options: Self.kinds, fallback: ClipKind.snap.rawValue,
                         workspace: ws)
        GeneratorSizeRow(title: "Ø von Rohr oder Kabel", cmd: cmd, key: Key.diameter, fallback: 16, range: 2...160,
                         step: 0.5, workspace: ws)
        CommandNumberRow(title: "Breite", cmd: cmd, key: Key.width, fallback: 12, workspace: ws,
                         adjust: { min(max($0, 4), 100) })
        CommandNumberRow(title: "Wand", cmd: cmd, key: Key.wall, fallback: 2, workspace: ws,
                         adjust: { min(max($0, 1), 8) })
        if kind == .snap {
            CommandNumberRow(title: "Grundplatte", cmd: cmd, key: Key.base, fallback: 3, workspace: ws,
                             adjust: { min(max($0, 1.2), 15) })
            CommandCountRow(title: "Ringe nebeneinander", cmd: cmd, key: Key.count, fallback: 1, range: 1...8, workspace: ws)
            CommandOptionRow(title: "Halt", cmd: cmd, key: Key.opening, options: Self.openings, fallback: "0.85",
                             workspace: ws)
        }
    }

    @ViewBuilder private var fixing: some View {
        CommandFlagRow(title: "Schraublöcher", cmd: cmd, key: Key.screws, fallback: true, workspace: ws)
        if cmd.isOn(Key.screws, default: true) {
            CommandOptionRow(title: "Schraube", cmd: cmd, key: Key.screw, options: Self.screwKinds,
                             fallback: HingeScrew.m4.rawValue, workspace: ws)
            CommandFlagRow(title: "Senkung für den Kopf", cmd: cmd, key: Key.countersink, fallback: true, workspace: ws)
        } else {
            PaletteHint(text: "Ohne Löcher: mit doppelseitigem Klebeband oder einem Kabelbinder befestigen.")
        }
    }
}
