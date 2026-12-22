import SwiftUI
import simd

// Build 204 (Kai: Generatoren nacheinander – hier Federn): Zickzack-Feder, Flachspirale und Schraubenfeder
// (SpringGenerator.swift). Links das Info-Fenster mit geschätzter Federrate und Federweg.

enum SpringKey {
    static let kind = "kind"
    static let length = "length"
    static let width = "width"
    static let blade = "blade"
    static let height = "height"
    static let blades = "blades"
    static let plate = "plate"
    static let hub = "hub"
    static let bore = "bore"
    static let boreSize = "boreSize"
    static let gap = "gap"
    static let turns = "turns"
    static let hook = "hook"
    static let coilOuter = "coilOuter"
    static let wire = "wire"
    static let coilTurns = "coilTurns"
    static let coilLength = "coilLength"
    static let square = "square"
    static let rings = "rings"
}

/// Richtwerte für PLA: Elastizitätsmodul und Schubmodul in MPa, zulässige Dehnung der Randfaser
enum SpringMaterial {
    static let modulus: Double = 2300
    static let shear: Double = 850
    static let strain: Double = 0.01
}

enum SpringGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genSpring
    static let title = "Feder"
    static let icon = "alternatingcurrent"
    static var explanation: String? {
        "Federn zum Drucken: die Zickzack-Feder für Druck und Zug (liegt flach, ohne Stützen), die Flachspirale "
            + "als Drehfeder mit Nabe und Haken, und die klassische Schraubenfeder. Das Info-Fenster schätzt "
            + "Federrate und Federweg für PLA – gedruckte Federn streuen, also als Richtwert nehmen."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "spring.presets",
        valueKeys: [SpringKey.length, SpringKey.width, SpringKey.blade, SpringKey.height, SpringKey.blades,
                    SpringKey.plate, SpringKey.hub, SpringKey.boreSize, SpringKey.gap, SpringKey.turns, SpringKey.hook,
                    SpringKey.coilOuter, SpringKey.wire, SpringKey.coilTurns, SpringKey.coilLength],
        choiceKeys: [SpringKey.kind, SpringKey.bore],
        flagKeys: [SpringKey.square, SpringKey.rings])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        let spec = SpringSpec()
        cmd.putNumber(SpringKey.length, spec.length)
        cmd.putNumber(SpringKey.width, spec.width)
        cmd.putNumber(SpringKey.blade, spec.blade)
        cmd.putNumber(SpringKey.height, spec.height)
        cmd.putNumber(SpringKey.blades, Double(spec.blades))
        cmd.putNumber(SpringKey.plate, spec.plate)
        cmd.putNumber(SpringKey.hub, spec.hub)
        cmd.putNumber(SpringKey.boreSize, spec.boreSize)
        cmd.putNumber(SpringKey.gap, spec.gap)
        cmd.putNumber(SpringKey.turns, spec.turns)
        cmd.putNumber(SpringKey.hook, spec.hook)
        cmd.putNumber(SpringKey.coilOuter, spec.coilOuter)
        cmd.putNumber(SpringKey.wire, spec.wire)
        cmd.putNumber(SpringKey.coilTurns, spec.coilTurns)
        cmd.putNumber(SpringKey.coilLength, spec.coilLength)
        cmd.choices[SpringKey.kind] = spec.kind.rawValue
        cmd.choices[SpringKey.bore] = spec.bore.rawValue
        cmd.flags[SpringKey.square] = spec.square
        cmd.flags[SpringKey.rings] = spec.rings
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> SpringSpec {
        var spec = SpringSpec()
        spec.kind = SpringKind(rawValue: cmd.option(SpringKey.kind, default: "")) ?? .zigzag
        spec.length = cmd.number(SpringKey.length, default: spec.length)
        spec.width = cmd.number(SpringKey.width, default: spec.width)
        spec.blade = cmd.number(SpringKey.blade, default: spec.blade)
        spec.height = cmd.number(SpringKey.height, default: spec.height)
        spec.blades = Int(cmd.number(SpringKey.blades, default: Double(spec.blades)).rounded())
        spec.plate = cmd.number(SpringKey.plate, default: spec.plate)
        spec.hub = cmd.number(SpringKey.hub, default: spec.hub)
        spec.bore = GearBore(rawValue: cmd.option(SpringKey.bore, default: "")) ?? .round
        spec.boreSize = cmd.number(SpringKey.boreSize, default: spec.boreSize)
        spec.gap = cmd.number(SpringKey.gap, default: spec.gap)
        spec.turns = cmd.number(SpringKey.turns, default: spec.turns)
        spec.hook = cmd.number(SpringKey.hook, default: spec.hook)
        spec.coilOuter = cmd.number(SpringKey.coilOuter, default: spec.coilOuter)
        spec.wire = cmd.number(SpringKey.wire, default: spec.wire)
        spec.coilTurns = cmd.number(SpringKey.coilTurns, default: spec.coilTurns)
        spec.coilLength = cmd.number(SpringKey.coilLength, default: spec.coilLength)
        spec.square = cmd.isOn(SpringKey.square, default: true)
        spec.rings = cmd.isOn(SpringKey.rings, default: true)
        return spec
    }

    /// Halbe Ausdehnung in X für die Platzierung neben vorhandenen Körpern
    static func halfWidth(_ spec: SpringSpec) -> Double {
        switch spec.kind {
        case .zigzag: return spec.length / 2
        case .spiral: return spec.spiralOuter / 2
        case .coil: return spec.coilOuter / 2
        }
    }

    static func preview(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        CommandCache.run(cmd) { compute(cmd, ws) }
    }

    private static func compute(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        let model = ws.model
        let spec = Self.spec(cmd)
        model.message = nil
        guard model.requireKernel() else { return model.message }
        let base: SIMD3<Double> = GeneratorPlacement.origin(cmd, halfWidth: halfWidth(spec))
        let built = model.springShape(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        model.showGenerator([GeneratorPart(shape: result.shape, name: partName(spec), cutColor: nil)], title: "Feder",
                            cut: false, planeY: base.y)
        cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    static func partName(_ spec: SpringSpec) -> String {
        switch spec.kind {
        case .zigzag: return "Zickzack-Feder"
        case .spiral: return "Spiralfeder"
        case .coil: return "Schraubenfeder"
        }
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    /// Federrate mit sinnvoller Stellenzahl
    private static func rate(_ value: Double) -> String {
        number(value, value < 1 ? 2 : 1)
    }

    static func infoLines(_ spec: SpringSpec, _ result: SpringResult) -> [String] {
        var lines: [String] = []
        switch spec.kind {
        case .zigzag:
            lines.append("\(number(spec.length)) × \(number(spec.width)) × \(number(spec.height)) mm · \(spec.blades) Blätter, Spalt \(number(spec.pitch - spec.blade)) mm")
            let stiffness: Double = spec.zigzagRate(modulus: SpringMaterial.modulus)
            let travel: Double = spec.zigzagTravel(strain: SpringMaterial.strain)
            lines.append("Federrate etwa \(rate(stiffness)) N/mm · federt elastisch etwa ± \(number(travel)) mm")
            lines.append("Auf Druck höchstens \(number(spec.zigzagBlock)) mm, dann liegen die Blätter an")
        case .spiral:
            lines.append("Ø \(number(spec.spiralOuter)) × \(number(spec.height)) mm · \(number(spec.turns, 2)) Windungen · Band \(number(spec.bandLength, 0)) mm lang")
            let stiffness: Double = spec.spiralRate(modulus: SpringMaterial.modulus) * 10
            let angle: Double = spec.spiralAngle(strain: SpringMaterial.strain)
            lines.append("Drehmoment etwa \(rate(stiffness)) N·mm je 10° · elastisch bis etwa \(number(angle, 0))°")
        case .coil:
            lines.append("Ø \(number(spec.coilOuter)) × \(number(spec.coilLength)) mm · Steigung \(number(spec.coilPitch)) mm, Spalt \(number(spec.coilPitch - spec.wire)) mm")
            let stiffness: Double = spec.coilRate(shear: SpringMaterial.shear)
            lines.append("Federrate etwa \(rate(stiffness)) N/mm · Weg bis Block \(number(spec.coilBlock)) mm")
        }
        if let material = GeneratorText.material(result.shape.volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zum Druck; nil = nichts zu sagen
    static func advice(_ spec: SpringSpec) -> String? {
        switch spec.kind {
        case .zigzag:
            if spec.zigzagTravel(strain: SpringMaterial.strain) < 1 {
                return "Diese Feder ist sehr steif und federt kaum 1 mm. Mehr Blätter, breiter oder dünneres Band macht sie weicher."
            }
            return "Die Werte sind Richtwerte für PLA. PLA gibt unter Dauerlast nach – für Federn, die gespannt bleiben, PETG nehmen."
        case .spiral:
            return "Die Werte sind Richtwerte für PLA. Für die andere Drehrichtung die Feder beim Einbau einfach wenden."
        case .coil:
            if spec.rings {
                return "Schraubenfedern drucken nur mit Stützen sauber. Ohne Stützen geht die Zickzack-Feder besser."
            }
            return "Ohne Endringe steht die Feder schief auf dem Druckbett. Sie druckt nur mit Stützen sauber."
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
        ws.model.commitPreview()
        ws.model.message = "\(partName(spec)) angelegt."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(SpringRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        switch spec.kind {
        case .zigzag: return "Zickzack \(number(spec.length)) × \(number(spec.width)), \(spec.blades) Blätter"
        case .spiral: return "Spirale Nabe \(number(spec.hub)), \(number(spec.turns, 2)) Windungen"
        case .coil: return "Schraubenfeder Ø \(number(spec.coilOuter)) × \(number(spec.coilLength))"
        }
    }
}

private struct SpringRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = SpringKey

    private static let kinds = SpringKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let bores = GearBore.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }

    private var kind: SpringKind {
        SpringKind(rawValue: cmd.option(Key.kind, default: "")) ?? .zigzag
    }
    private var bore: GearBore {
        GearBore(rawValue: cmd.option(Key.bore, default: "")) ?? .round
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: SpringGenCommand.presets) { SpringGenCommand.presetName(cmd) }
            PaletteSection("Feder", collapsible: false) {
                CommandOptionRow(title: "Art", cmd: cmd, key: Key.kind, options: Self.kinds,
                                 fallback: SpringKind.zigzag.rawValue, workspace: ws)
            }
            PaletteSection("Maße", collapsible: false) {
                switch kind {
                case .zigzag: zigzag
                case .spiral: spiral
                case .coil: coil
                }
            }
        }
    }

    @ViewBuilder private var zigzag: some View {
        CommandNumberRow(title: "Länge", cmd: cmd, key: Key.length, fallback: 40, workspace: ws,
                         adjust: { min(max($0, 8), 400) })
        CommandNumberRow(title: "Breite", cmd: cmd, key: Key.width, fallback: 16, workspace: ws,
                         adjust: { min(max($0, 4), 200) })
        CommandCountRow(title: "Blätter", cmd: cmd, key: Key.blades, fallback: 6, range: 1...40, workspace: ws)
        CommandNumberRow(title: "Bandstärke", cmd: cmd, key: Key.blade, fallback: 1.2, workspace: ws,
                         adjust: { min(max($0, 0.6), 5) })
        CommandNumberRow(title: "Endplatten", cmd: cmd, key: Key.plate, fallback: 3, workspace: ws,
                         adjust: { min(max($0, 0.6), 30) })
        CommandNumberRow(title: "Höhe (beim Drucken)", cmd: cmd, key: Key.height, fallback: 6, workspace: ws,
                         adjust: { min(max($0, 1), 100) })
    }

    @ViewBuilder private var spiral: some View {
        CommandNumberRow(title: "Nabe Ø", cmd: cmd, key: Key.hub, fallback: 10, workspace: ws,
                         adjust: { min(max($0, 4), 100) })
        CommandOptionRow(title: "Bohrung", cmd: cmd, key: Key.bore, options: Self.bores,
                         fallback: GearBore.round.rawValue, workspace: ws)
        if bore != .none {
            CommandNumberRow(title: bore == .hex ? "Schlüsselweite" : "Bohrung Ø", cmd: cmd, key: Key.boreSize,
                             fallback: 5, workspace: ws, adjust: { min(max($0, 1), 80) })
        }
        CommandNumberRow(title: "Bandstärke", cmd: cmd, key: Key.blade, fallback: 1.2, workspace: ws,
                         adjust: { min(max($0, 0.6), 5) })
        CommandNumberRow(title: "Spalt", cmd: cmd, key: Key.gap, fallback: 1, workspace: ws,
                         adjust: { min(max($0, 0.3), 20) })
        CommandNumberRow(title: "Windungen", cmd: cmd, key: Key.turns, fallback: 4, unit: "", workspace: ws,
                         adjust: { min(max($0, 1.5), 20) })
        CommandNumberRow(title: "Haken außen (0 = ohne)", cmd: cmd, key: Key.hook, fallback: 4, workspace: ws,
                         adjust: { min(max($0, 0), 30) })
        CommandNumberRow(title: "Höhe (beim Drucken)", cmd: cmd, key: Key.height, fallback: 6, workspace: ws,
                         adjust: { min(max($0, 1), 100) })
    }

    @ViewBuilder private var coil: some View {
        CommandNumberRow(title: "Außen-Ø", cmd: cmd, key: Key.coilOuter, fallback: 20, workspace: ws,
                         adjust: { min(max($0, 4), 200) })
        CommandNumberRow(title: "Drahtstärke", cmd: cmd, key: Key.wire, fallback: 2.4, workspace: ws,
                         adjust: { min(max($0, 1), 10) })
        CommandNumberRow(title: "Windungen", cmd: cmd, key: Key.coilTurns, fallback: 5, unit: "", workspace: ws,
                         adjust: { min(max($0, 1.5), 40) })
        CommandNumberRow(title: "Länge", cmd: cmd, key: Key.coilLength, fallback: 30, workspace: ws,
                         adjust: { min(max($0, 5), 400) })
        CommandFlagRow(title: "Vierkantdraht (druckt besser)", cmd: cmd, key: Key.square, fallback: true, workspace: ws)
        CommandFlagRow(title: "Endringe", cmd: cmd, key: Key.rings, fallback: true, workspace: ws)
    }
}
