import SwiftUI
import simd

// Build 202 (Kai: Generatoren nacheinander – hier Riemenscheiben und Zahnriemenräder): Zahnriemenscheiben GT2 und
// HTD, glatte Umlenkrollen und Keilrillen-Scheiben (PulleyGenerator.swift).

enum PulleyKey {
    static let kind = "kind"
    static let teeth = "teeth"
    static let belt = "belt"
    static let allowance = "allowance"
    static let flanges = "flanges"
    static let diameter = "diameter"
    static let bore = "bore"
    static let boreSize = "boreSize"
    static let hub = "hub"
    static let setScrew = "setScrew"
}

enum PulleyGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genPulley
    static let title = "Riemenscheiben-Generator"
    static let icon = "circle.circle"
    static var explanation: String? {
        "Zahnriemenscheiben für GT2- und HTD-Riemen: Profil und Zähnezahl wählen, Riemenbreite und Bohrung eingeben. "
            + "Der Außen-Ø folgt aus Teilung und Zähnezahl. Dazu glatte Umlenkrollen und Scheiben mit Keilrille. Die "
            + "Zahnzugabe macht die Nuten etwas weiter, weil gedruckte Nuten enger ausfallen."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "pulley.presets",
        valueKeys: [PulleyKey.teeth, PulleyKey.belt, PulleyKey.flanges, PulleyKey.diameter, PulleyKey.boreSize,
                    PulleyKey.hub],
        choiceKeys: [PulleyKey.kind, PulleyKey.allowance, PulleyKey.bore],
        flagKeys: [PulleyKey.setScrew])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(PulleyKey.teeth, 20)
        cmd.putNumber(PulleyKey.belt, 6)
        cmd.putNumber(PulleyKey.flanges, 2)
        cmd.putNumber(PulleyKey.diameter, 30)
        cmd.putNumber(PulleyKey.boreSize, 5)
        cmd.putNumber(PulleyKey.hub, 6)
        cmd.choices[PulleyKey.kind] = PulleyKind.gt2.rawValue
        cmd.choices[PulleyKey.allowance] = "0.05"
        cmd.choices[PulleyKey.bore] = GearBore.round.rawValue
        cmd.choices[GeneratorKey.view] = "full"
        cmd.flags[PulleyKey.setScrew] = true
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> PulleySpec {
        var spec = PulleySpec()
        spec.kind = PulleyKind(rawValue: cmd.option(PulleyKey.kind, default: "")) ?? .gt2
        spec.teeth = Int(cmd.number(PulleyKey.teeth, default: 20).rounded())
        spec.belt = cmd.number(PulleyKey.belt, default: 6)
        spec.allowance = Double(cmd.option(PulleyKey.allowance, default: "0.05")) ?? 0.05
        spec.flanges = Int(cmd.number(PulleyKey.flanges, default: 2).rounded())
        spec.diameter = cmd.number(PulleyKey.diameter, default: 30)
        spec.bore = GearBore(rawValue: cmd.option(PulleyKey.bore, default: "")) ?? .round
        spec.boreSize = cmd.number(PulleyKey.boreSize, default: 5)
        spec.hub = cmd.number(PulleyKey.hub, default: 6)
        spec.setScrew = cmd.isOn(PulleyKey.setScrew, default: true)
        // Die Keilrille hat keine Borde
        if spec.kind == .vee { spec.flanges = 0 }
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: PulleySpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.radius + PulleySpec.flangeHeight)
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
        let built = model.pulleyShape(spec, at: base)
        guard let shape = built.shape else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        show(shape, spec: spec, base: base, cut: GeneratorPlacement.showsCut(cmd), model: model)
        cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, volume: shape.volume).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    private static func show(_ shape: PCKShape, spec: PulleySpec, base: SIMD3<Double>, cut: Bool, model: ModelStore) {
        let name: String = spec.kind.timing ? "Riemenscheibe \(spec.kind.rawValue) z\(spec.teeth)"
                                            : "Scheibe \(spec.kind.rawValue) Ø \(number(spec.diameter))"
        model.showGenerator([GeneratorPart(shape: shape, name: name, cutColor: nil)], title: "Riemenscheibe", cut: cut,
                            planeY: base.y)
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: PulleySpec, volume: Double) -> [String] {
        var lines: [String] = []
        if spec.kind.timing {
            lines.append("\(spec.teeth) Zähne · Wirk-Ø \(number(spec.pitchDiameter, 2)) mm · Außen-Ø \(number(2 * spec.radius, 2)) mm")
            let used: Double = PulleyProfile.allowance(spec)
            if used < spec.allowance - 0.005 {
                lines.append("Zahnzugabe auf \(number(used, 2)) mm begrenzt, damit zwischen den Nuten Stege bleiben")
            } else {
                lines.append("Zahnzugabe \(number(used, 2)) mm")
            }
            lines.append("Riemen \(number(spec.belt)) mm breit, je Umdrehung \(number(Double(spec.teeth) * spec.kind.pitch)) mm Weg")
        } else {
            lines.append("Lauffläche Ø \(number(spec.diameter)) mm für \(number(spec.belt)) mm Riemen")
        }
        let high: Double = (spec.kind == .vee ? spec.belt + 2 * PulleySpec.flangeThickness : spec.height) + max(spec.hub, 0)
        lines.append("Gesamthöhe \(number(high)) mm" + (spec.flanges > 0 ? ", Borde Ø \(number(2 * (spec.radius + PulleySpec.flangeHeight)))" : ""))
        if spec.bore != .none {
            let screw: String = spec.setScrew && spec.hub >= 5 ? ", Querloch 2,8 mm für Madenschraube M3" : ""
            lines.append("Bohrung \(spec.bore.rawValue) \(number(spec.boreSize, 2)) mm\(screw)")
        }
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: PulleySpec) -> String? {
        if spec.kind == .vee {
            return "Die obere Flanke der Keilrille hängt beim Drucken über – mit Stützen in der Rille drucken."
        }
        if spec.kind.timing, spec.teeth < 16 {
            return "Kleine Scheiben biegen den Riemen stark. Ab 16 Zähnen läuft er ruhiger und hält länger."
        }
        if spec.kind.timing {
            return "Läuft der Riemen stramm in die Nuten, die Zahnzugabe eine Stufe größer wählen. Mit feiner "
                + "Schichthöhe (0,1–0,15 mm) werden die Nuten sauberer."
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
        if GeneratorPlacement.showsCut(cmd) {
            let base: SIMD3<Double> = origin(cmd, spec: spec)
            if let shape = ws.model.pulleyShape(spec, at: base).shape {
                show(shape, spec: spec, base: base, cut: false, model: ws.model)
            }
        }
        ws.model.commitPreview()
        ws.model.message = "Riemenscheibe angelegt – sie steht aufrecht, die Nabe oben."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(PulleyRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        if spec.kind.timing { return "\(spec.kind.rawValue), \(spec.teeth) Zähne, Riemen \(number(spec.belt))" }
        return "\(spec.kind.rawValue) Ø \(number(spec.diameter)), Riemen \(number(spec.belt))"
    }
}

private struct PulleyRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = PulleyKey

    private static let kinds = PulleyKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let bores = GearBore.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let allowances = [("0", "0"), ("0.05", "0,05"), ("0.1", "0,1"), ("0.15", "0,15"), ("0.2", "0,2")]
        .map { CommandChoice(id: $0.0, title: $0.1) }

    private var kind: PulleyKind {
        PulleyKind(rawValue: cmd.option(Key.kind, default: "")) ?? .gt2
    }

    private var bore: GearBore {
        GearBore(rawValue: cmd.option(Key.bore, default: "")) ?? .round
    }

    private static func whole(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value.rounded(), low), high)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: PulleyGenCommand.presets) { PulleyGenCommand.presetName(cmd) }
            PaletteSection("Scheibe", collapsible: false) { wheel }
            PaletteSection("Bohrung und Nabe", collapsible: false) { boreRows }
            PaletteSection("Anzeige", collapsible: false) {
                GeneratorViewRow(cmd: cmd, workspace: ws)
            }
        }
    }

    @ViewBuilder private var wheel: some View {
        CommandOptionRow(title: "Profil", cmd: cmd, key: Key.kind, options: Self.kinds, fallback: PulleyKind.gt2.rawValue,
                         workspace: ws)
        if kind.timing {
            CommandNumberRow(title: "Zähne", cmd: cmd, key: Key.teeth, fallback: 20, unit: "", workspace: ws,
                             adjust: { Self.whole($0, 10, 200) })
            CommandOptionRow(title: "Zahnzugabe (mm)", cmd: cmd, key: Key.allowance, options: Self.allowances,
                             fallback: "0.05", workspace: ws)
        } else {
            GeneratorSizeRow(title: "Durchmesser der Lauffläche", cmd: cmd, key: Key.diameter, fallback: 30, range: 8...200,
                             step: 1, workspace: ws)
        }
        CommandNumberRow(title: "Riemenbreite", cmd: cmd, key: Key.belt, fallback: 6, workspace: ws,
                         adjust: { min(max($0, 2), 60) })
        if kind != .vee {
            CommandCountRow(title: "Borde", cmd: cmd, key: Key.flanges, fallback: 2, range: 0...2, workspace: ws)
        }
    }

    @ViewBuilder private var boreRows: some View {
        CommandOptionRow(title: "Bohrung", cmd: cmd, key: Key.bore, options: Self.bores, fallback: GearBore.round.rawValue,
                         workspace: ws)
        if bore != .none {
            CommandNumberRow(title: bore == .hex ? "Schlüsselweite" : "Bohrung Ø", cmd: cmd, key: Key.boreSize, fallback: 5,
                             workspace: ws, adjust: { min(max($0, 1), 100) })
        }
        CommandNumberRow(title: "Nabe: Höhe über der Scheibe", cmd: cmd, key: Key.hub, fallback: 6, workspace: ws,
                         adjust: { min(max($0, 0), 60) })
        if bore != .none {
            CommandFlagRow(title: "Querloch für Madenschraube M3", cmd: cmd, key: Key.setScrew, fallback: true, workspace: ws)
        }
    }
}
