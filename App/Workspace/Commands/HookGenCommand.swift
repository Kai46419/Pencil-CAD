import SwiftUI
import simd

// Build 201 (Kai: Generatoren nacheinander – hier Haken und Wandhalter): Wandhaken aus einem Seitenprofil
// (HookGenerator.swift). Links das Info-Fenster mit Maßen und Material.

enum HookKey {
    static let opening = "opening"
    static let lip = "lip"
    static let thickness = "thickness"
    static let width = "width"
    static let plate = "plate"
    static let rounding = "rounding"
    static let screws = "screws"
    static let screw = "screw"
    static let countersink = "countersink"
}

enum HookGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genHook
    static let title = "Haken-Generator"
    static let icon = "arrow.turn.right.up"
    static var explanation: String? {
        "Wandhaken aus einem Stück: Weite zwischen Wand und Lippe, Höhe der Lippe, Stärke und Breite eingeben. Mit "
            + "großer Rundung innen wird daraus eine Gabel für Stangen oder Werkzeugstiele. Der Haken liegt auf der "
            + "Seite – so gedruckt laufen die Schichten durch Arm und Platte und er trägt am meisten."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "hook.presets",
        valueKeys: [HookKey.opening, HookKey.lip, HookKey.thickness, HookKey.width, HookKey.plate, HookKey.rounding,
                    HookKey.screws],
        choiceKeys: [HookKey.screw],
        flagKeys: [HookKey.countersink])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(HookKey.opening, 25)
        cmd.putNumber(HookKey.lip, 10)
        cmd.putNumber(HookKey.thickness, 5)
        cmd.putNumber(HookKey.width, 20)
        cmd.putNumber(HookKey.plate, 60)
        cmd.putNumber(HookKey.rounding, 4)
        cmd.putNumber(HookKey.screws, 2)
        cmd.choices[HookKey.screw] = HingeScrew.m4.rawValue
        cmd.flags[HookKey.countersink] = true
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> HookSpec {
        var spec = HookSpec()
        spec.opening = cmd.number(HookKey.opening, default: 25)
        spec.lip = cmd.number(HookKey.lip, default: 10)
        spec.thickness = cmd.number(HookKey.thickness, default: 5)
        spec.width = cmd.number(HookKey.width, default: 20)
        spec.plate = cmd.number(HookKey.plate, default: 60)
        spec.rounding = cmd.number(HookKey.rounding, default: 4)
        spec.screws = Int(cmd.number(HookKey.screws, default: 2).rounded())
        spec.screw = HingeScrew(rawValue: cmd.option(HookKey.screw, default: "")) ?? .m4
        spec.countersink = cmd.isOn(HookKey.countersink, default: true)
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: HookSpec) -> SIMD3<Double> {
        // Das Profil beginnt an der Wandkante: halbe Breite 0, der Haken liegt rechts vom gemerkten Platz
        GeneratorPlacement.origin(cmd, halfWidth: 0)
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
        let built = model.hookShape(spec, at: base)
        guard let shape = built.shape else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        let name: String = "Haken \(number(spec.opening)) mm"
        model.showGenerator([GeneratorPart(shape: shape, name: name, cutColor: nil)], title: "Haken", cut: false,
                            planeY: base.y)
        cmd.choices[GeneratorKey.blocks] = "Wandhaken\tRückplatte an die Wand schrauben, die Last hängt in der Öffnung zwischen Platte und Lippe."
        cmd.choices[GeneratorKey.info] = infoLines(spec, volume: shape.volume).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: HookSpec, volume: Double) -> [String] {
        var lines: [String] = []
        lines.append("Weite \(number(spec.opening)) mm · Lippe \(number(spec.lip)) mm · Ausladung \(number(spec.reach)) mm")
        lines.append("Platte \(number(spec.plate)) × \(number(spec.width)) mm, \(number(spec.thickness)) mm stark")
        if spec.screws > 0 {
            let sunk: String = spec.countersink ? ", gesenkt" : ""
            let word: String = spec.screws == 1 ? "Loch" : "Löcher"
            lines.append("\(spec.screws) \(word) Ø \(number(spec.screw.hole)) mm für \(spec.screw.rawValue)\(sunk)")
        }
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: HookSpec) -> String? {
        if spec.thickness < 3.5, spec.opening > 30 {
            return "Bei dieser Ausladung ist der Arm recht dünn – ab 5 mm Stärke trägt der Haken deutlich mehr."
        }
        if spec.screws == 0 {
            return "Ohne Schraublöcher: mit Montageklebeband befestigen, das hält nur leichte Dinge."
        }
        return "So drucken, wie er liegt – stehend gedruckt trägt ein Haken nicht einmal die Hälfte. Für schwere "
            + "Dinge PETG nehmen."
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
        ws.model.message = "Haken angelegt – liegt auf der Seite, so wird gedruckt."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(HookRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        return "Haken \(number(spec.opening)) weit, \(number(spec.width)) breit"
    }
}

private struct HookRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = HookKey

    private static let screwKinds = HingeScrew.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: HookGenCommand.presets) { HookGenCommand.presetName(cmd) }
            PaletteSection("Haken", collapsible: false) { sizes }
            PaletteSection("Befestigung", collapsible: false) { fixing }
        }
    }

    @ViewBuilder private var sizes: some View {
        GeneratorSizeRow(title: "Weite der Öffnung", cmd: cmd, key: Key.opening, fallback: 25, range: 3...150, step: 1,
                         workspace: ws)
        GeneratorSizeRow(title: "Höhe der Lippe", cmd: cmd, key: Key.lip, fallback: 10, range: 0...100, step: 1,
                         workspace: ws)
        CommandNumberRow(title: "Stärke", cmd: cmd, key: Key.thickness, fallback: 5, workspace: ws,
                         adjust: { min(max($0, 2), 20) })
        CommandNumberRow(title: "Breite", cmd: cmd, key: Key.width, fallback: 20, workspace: ws,
                         adjust: { min(max($0, 4), 150) })
        CommandNumberRow(title: "Höhe der Rückplatte", cmd: cmd, key: Key.plate, fallback: 60, workspace: ws,
                         adjust: { min(max($0, 10), 300) })
        CommandNumberRow(title: "Rundung innen", cmd: cmd, key: Key.rounding, fallback: 4, workspace: ws,
                         adjust: { min(max($0, 0), 100) })
    }

    @ViewBuilder private var fixing: some View {
        CommandCountRow(title: "Schraublöcher", cmd: cmd, key: Key.screws, fallback: 2, range: 0...4, workspace: ws)
        if cmd.number(Key.screws, default: 2) > 0.5 {
            CommandOptionRow(title: "Schraube", cmd: cmd, key: Key.screw, options: Self.screwKinds,
                             fallback: HingeScrew.m4.rawValue, workspace: ws)
            CommandFlagRow(title: "Senkung für den Kopf", cmd: cmd, key: Key.countersink, fallback: true, workspace: ws)
        }
    }
}
