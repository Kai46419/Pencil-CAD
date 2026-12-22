import SwiftUI
import simd

// Build 203 (Kai: „Lüftungsgitter“): Schutzgitter für Lüfter in den üblichen Größen (VentGenerator.swift). Links
// das Info-Fenster mit Lochabstand, offener Fläche und Material.

enum VentKey {
    static let fan = "fan"
    static let pattern = "pattern"
    static let thickness = "thickness"
    static let corner = "corner"
    static let opening = "opening"
    static let web = "web"
    static let spokes = "spokes"
    static let countersink = "countersink"
}

enum VentGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genVent
    static let title = "Lüftungsgitter"
    static let icon = "fanblades"
    static var explanation: String? {
        "Schutzgitter für Lüfter: Größe des Lüfters wählen, die vier Schraublöcher sitzen im passenden Lochabstand. "
            + "Als Muster das klassische Ringgitter mit Speichen oder Wabe, Rundloch, Raute, Quadrat. Die Platte "
            + "liegt flach und druckt ohne Stützen. Für andere Formen und freie Maße den Mustergenerator nehmen."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "vent.presets",
        valueKeys: [VentKey.thickness, VentKey.corner, VentKey.opening, VentKey.web, VentKey.spokes],
        choiceKeys: [VentKey.fan, VentKey.pattern],
        flagKeys: [VentKey.countersink])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(VentKey.thickness, 2)
        cmd.putNumber(VentKey.corner, 4)
        cmd.putNumber(VentKey.opening, 6)
        cmd.putNumber(VentKey.web, 1.6)
        cmd.putNumber(VentKey.spokes, 4)
        cmd.choices[VentKey.fan] = VentSize.s80.rawValue
        cmd.choices[VentKey.pattern] = VentPattern.rings.rawValue
        cmd.flags[VentKey.countersink] = false
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> VentSpec {
        var spec = VentSpec()
        spec.fan = VentSize(rawValue: cmd.option(VentKey.fan, default: "")) ?? .s80
        spec.pattern = VentPattern(rawValue: cmd.option(VentKey.pattern, default: "")) ?? .rings
        spec.thickness = cmd.number(VentKey.thickness, default: 2)
        spec.corner = cmd.number(VentKey.corner, default: 4)
        spec.opening = cmd.number(VentKey.opening, default: 6)
        spec.web = cmd.number(VentKey.web, default: 1.6)
        spec.spokes = Int(cmd.number(VentKey.spokes, default: 4).rounded())
        spec.countersink = cmd.isOn(VentKey.countersink, default: false)
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: VentSpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.size / 2)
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
        let built = model.ventShape(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        let name: String = "Lüftungsgitter \(spec.fan.rawValue) mm"
        model.showGenerator([GeneratorPart(shape: result.shape, name: name, cutColor: nil)], title: "Lüftungsgitter",
                            cut: false, planeY: base.y)
        cmd.choices[GeneratorKey.blocks] = "\(spec.pattern.rawValue)\t\(spec.pattern.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: VentSpec, _ result: VentResult) -> [String] {
        var lines: [String] = []
        lines.append("Für \(spec.fan.rawValue)-mm-Lüfter · Platte \(number(spec.size)) × \(number(spec.size)) × \(number(spec.thickness)) mm")
        lines.append("Lochabstand \(number(spec.fan.spacing)) mm · 4 Löcher Ø \(number(spec.fan.hole)) mm")
        let field: Double = Double.pi * spec.field * spec.field
        let share: Double = field > 0 ? result.open / field * 100 : 0
        lines.append("\(result.openings) Öffnungen · offene Fläche \(number(result.open / 100)) cm², \(number(share, 0)) % des Felds")
        if let material = GeneratorText.material(result.shape.volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: VentSpec) -> String? {
        if spec.web < 1.2 {
            return "Stege unter 1,2 mm brechen bei einem Fingerschutz leicht – 1,6 mm sind ein guter Wert."
        }
        if spec.pattern == .rings, spec.opening > 8 {
            return "Bei mehr als 8 mm Ringabstand passt eine Fingerkuppe durch – als Fingerschutz enger wählen."
        }
        if spec.pattern != .rings {
            return "Ringe mit Speichen lassen am meisten Luft durch. Feine Muster machen den Lüfter lauter."
        }
        return nil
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
        ws.model.message = "Lüftungsgitter für \(spec.fan.rawValue)-mm-Lüfter angelegt."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(VentRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        return "Lüftungsgitter \(spec.fan.rawValue), \(spec.pattern.rawValue) \(number(spec.opening))/\(number(spec.web, 2))"
    }
}

private struct VentRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = VentKey

    private static let sizes = VentSize.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let patterns = VentPattern.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }

    private var pattern: VentPattern {
        VentPattern(rawValue: cmd.option(Key.pattern, default: "")) ?? .rings
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: VentGenCommand.presets) { VentGenCommand.presetName(cmd) }
            PaletteSection("Lüfter", collapsible: false) { plate }
            PaletteSection("Muster", collapsible: false) { field }
        }
    }

    @ViewBuilder private var plate: some View {
        CommandOptionRow(title: "Größe des Lüfters (mm)", cmd: cmd, key: Key.fan, options: Self.sizes,
                         fallback: VentSize.s80.rawValue, workspace: ws)
        CommandNumberRow(title: "Dicke", cmd: cmd, key: Key.thickness, fallback: 2, workspace: ws,
                         adjust: { min(max($0, 0.8), 10) })
        CommandNumberRow(title: "Eckenradius", cmd: cmd, key: Key.corner, fallback: 4, workspace: ws,
                         adjust: { min(max($0, 0), 60) })
        CommandFlagRow(title: "Schraublöcher senken", cmd: cmd, key: Key.countersink, workspace: ws)
    }

    @ViewBuilder private var field: some View {
        CommandOptionRow(title: "Muster", cmd: cmd, key: Key.pattern, options: Self.patterns,
                         fallback: VentPattern.rings.rawValue, workspace: ws)
        GeneratorSizeRow(title: pattern == .rings ? "Abstand der Ringe" : "Öffnung", cmd: cmd, key: Key.opening, fallback: 6,
                         range: 2...30, step: 0.5, workspace: ws)
        CommandNumberRow(title: "Steg", cmd: cmd, key: Key.web, fallback: 1.6, workspace: ws,
                         adjust: { min(max($0, 0.8), 10) })
        if pattern == .rings {
            CommandCountRow(title: "Speichen", cmd: cmd, key: Key.spokes, fallback: 4, range: 3...12, workspace: ws)
        }
    }
}
