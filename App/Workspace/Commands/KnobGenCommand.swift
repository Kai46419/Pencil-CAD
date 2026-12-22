import SwiftUI
import simd

// Build 199 (Kai: Generatoren nacheinander – hier Knäufe und Drehgriffe): Sterngriff, Rändelknopf oder glatter Knopf
// mit Tasche für Mutter oder Schraubenkopf (KnobGenerator.swift). Links das Info-Fenster mit Maßen und Material.

enum KnobKey {
    static let style = "style"
    static let diameter = "diameter"
    static let height = "height"
    static let lobes = "lobes"
    static let hub = "hub"
    static let mount = "mount"
    static let screw = "screw"
    static let shaft = "shaft"
    static let shaftDepth = "shaftDepth"
    static let chamfer = "chamfer"
}

enum KnobGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genKnob
    static let title = "Knauf-Generator"
    static let icon = "seal"
    static var explanation: String? {
        "Drehknauf für eine Schraube oder Mutter: Form wählen (Stern, Rändel, glatt), Durchmesser und Höhe eingeben, "
            + "dazu die Schraubengröße. Die Mutter bzw. der Schraubenkopf sitzt in einer Sechskant-Tasche auf der "
            + "Außenseite. Der Knauf liegt mit der Außenseite auf dem Druckbett, die Nabe zeigt nach oben – so druckt "
            + "er ohne Stützen."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "knob.presets",
        valueKeys: [KnobKey.diameter, KnobKey.height, KnobKey.lobes, KnobKey.hub, KnobKey.shaft, KnobKey.shaftDepth],
        choiceKeys: [KnobKey.style, KnobKey.mount, KnobKey.screw],
        flagKeys: [KnobKey.chamfer])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(KnobKey.diameter, 40)
        cmd.putNumber(KnobKey.height, 14)
        cmd.putNumber(KnobKey.lobes, 5)
        cmd.putNumber(KnobKey.hub, 10)
        cmd.putNumber(KnobKey.shaft, 6)
        cmd.putNumber(KnobKey.shaftDepth, 12)
        cmd.choices[KnobKey.style] = KnobStyle.star.rawValue
        cmd.choices[KnobKey.mount] = KnobMount.nut.rawValue
        cmd.choices[KnobKey.screw] = KnobScrew.m6.rawValue
        cmd.choices[GeneratorKey.view] = "full"
        cmd.flags[KnobKey.chamfer] = true
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> KnobSpec {
        var spec = KnobSpec()
        spec.style = KnobStyle(rawValue: cmd.option(KnobKey.style, default: "")) ?? .star
        spec.diameter = cmd.number(KnobKey.diameter, default: 40)
        spec.height = cmd.number(KnobKey.height, default: 14)
        spec.lobes = Int(cmd.number(KnobKey.lobes, default: 5).rounded())
        spec.hub = cmd.number(KnobKey.hub, default: 10)
        spec.mount = KnobMount(rawValue: cmd.option(KnobKey.mount, default: "")) ?? .nut
        spec.screw = KnobScrew(rawValue: cmd.option(KnobKey.screw, default: "")) ?? .m6
        spec.shaft = cmd.number(KnobKey.shaft, default: 6)
        spec.shaftDepth = cmd.number(KnobKey.shaftDepth, default: 12)
        spec.chamfer = cmd.isOn(KnobKey.chamfer, default: true)
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: KnobSpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.radius)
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
        let built = model.knobShape(spec, at: base)
        guard let shape = built.shape else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        show(shape, spec: spec, base: base, cut: GeneratorPlacement.showsCut(cmd), model: model)
        cmd.choices[GeneratorKey.blocks] = "\(spec.style.rawValue)\t\(spec.style.purpose)\n\(spec.mount.rawValue)\t\(spec.mount.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, volume: shape.volume).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    private static func show(_ shape: PCKShape, spec: KnobSpec, base: SIMD3<Double>, cut: Bool, model: ModelStore) {
        let name: String = spec.mount == .shaft ? "Knauf \(spec.style.rawValue)" : "Knauf \(spec.style.rawValue) \(spec.screw.rawValue)"
        model.showGenerator([GeneratorPart(shape: shape, name: name, cutColor: nil)], title: "Knauf", cut: cut,
                            planeY: base.y)
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: KnobSpec, volume: Double) -> [String] {
        var lines: [String] = []
        lines.append("Griff Ø \(number(spec.diameter)) × \(number(spec.height)) mm, gesamt \(number(spec.total)) mm hoch")
        if spec.hub > 0.05 {
            lines.append("Nabe Ø \(number(spec.hubSize)) × \(number(spec.hub)) mm")
        }
        let sizes = spec.screw.sizes
        switch spec.mount {
        case .nut:
            lines.append("\(spec.screw.rawValue): Loch Ø \(number(sizes.hole)) mm, Tasche für Mutter SW \(number(sizes.flats)), \(number(spec.pocketDepth)) mm tief")
        case .head:
            lines.append("\(spec.screw.rawValue): Loch Ø \(number(sizes.hole)) mm, Tasche für Sechskantkopf SW \(number(sizes.flats)), \(number(spec.pocketDepth)) mm tief")
        case .hole:
            lines.append("\(spec.screw.rawValue): Durchgangsloch Ø \(number(sizes.hole)) mm")
        case .shaft:
            lines.append("D-Welle Ø \(number(spec.shaft)) mm, \(number(spec.shaftDepth)) mm tief")
        }
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: KnobSpec) -> String? {
        switch spec.mount {
        case .nut, .head:
            return "Die Tasche liegt auf dem Druckbett, ihre Decke wird als Brücke gedruckt. Sitzt die Mutter locker, "
                + "mit einem Tropfen Kleber sichern."
        case .shaft:
            return "Sitzt der Knauf zu stramm auf der Welle, den Wellen-Ø 0,1 mm größer eingeben."
        case .hole:
            return nil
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
        let spec = Self.spec(cmd)
        if GeneratorPlacement.showsCut(cmd) {
            let base: SIMD3<Double> = origin(cmd, spec: spec)
            if let shape = ws.model.knobShape(spec, at: base).shape {
                show(shape, spec: spec, base: base, cut: false, model: ws.model)
            }
        }
        ws.model.commitPreview()
        ws.model.message = "Knauf angelegt – Außenseite unten, so druckt er ohne Stützen."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(KnobRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        let fixing: String = spec.mount == .shaft ? "D-Welle \(number(spec.shaft))" : "\(spec.screw.rawValue) \(spec.mount.rawValue)"
        return "Knauf \(spec.style.rawValue) Ø \(number(spec.diameter)), \(fixing)"
    }
}

private struct KnobRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = KnobKey

    private static let styles = KnobStyle.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let mounts = KnobMount.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let screws = KnobScrew.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }

    private var style: KnobStyle {
        KnobStyle(rawValue: cmd.option(Key.style, default: "")) ?? .star
    }

    private var mount: KnobMount {
        KnobMount(rawValue: cmd.option(Key.mount, default: "")) ?? .nut
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: KnobGenCommand.presets) { KnobGenCommand.presetName(cmd) }
            PaletteSection("Griff", collapsible: false) { grip }
            PaletteSection("Befestigung", collapsible: false) { fixing }
            PaletteSection("Anzeige", collapsible: false) {
                GeneratorViewRow(cmd: cmd, workspace: ws)
            }
        }
    }

    @ViewBuilder private var grip: some View {
        CommandOptionRow(title: "Form", cmd: cmd, key: Key.style, options: Self.styles, fallback: KnobStyle.star.rawValue,
                         workspace: ws)
        GeneratorSizeRow(title: "Durchmesser", cmd: cmd, key: Key.diameter, fallback: 40, range: 10...120, step: 1,
                         workspace: ws)
        CommandNumberRow(title: "Höhe des Griffs", cmd: cmd, key: Key.height, fallback: 14, workspace: ws,
                         adjust: { min(max($0, 4), 80) })
        if style == .star {
            CommandCountRow(title: "Lappen", cmd: cmd, key: Key.lobes, fallback: 5, range: 3...12, workspace: ws)
        }
        CommandNumberRow(title: "Nabe: Höhe über dem Griff", cmd: cmd, key: Key.hub, fallback: 10, workspace: ws,
                         adjust: { min(max($0, 0), 80) })
        CommandFlagRow(title: "Kanten anfasen", cmd: cmd, key: Key.chamfer, fallback: true, workspace: ws)
    }

    @ViewBuilder private var fixing: some View {
        CommandOptionRow(title: "Art", cmd: cmd, key: Key.mount, options: Self.mounts, fallback: KnobMount.nut.rawValue,
                         workspace: ws)
        if mount == .shaft {
            CommandNumberRow(title: "Wellen-Ø", cmd: cmd, key: Key.shaft, fallback: 6, workspace: ws,
                             adjust: { min(max($0, 2), 20) })
            CommandNumberRow(title: "Tiefe des Lochs", cmd: cmd, key: Key.shaftDepth, fallback: 12, workspace: ws,
                             adjust: { min(max($0, 3), 100) })
        } else {
            CommandOptionRow(title: "Schraube", cmd: cmd, key: Key.screw, options: Self.screws,
                             fallback: KnobScrew.m6.rawValue, workspace: ws)
        }
    }
}
