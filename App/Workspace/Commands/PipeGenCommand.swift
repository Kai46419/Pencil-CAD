import SwiftUI
import simd

// Build 198 (Kai: Generatoren nacheinander – hier Rohrverbinder und Adapter): gerader Verbinder zwischen zwei
// Rohren oder Schläuchen (PipeGenerator.swift). Links das Info-Fenster mit Länge, Durchlass und Material.

enum PipeKey {
    static let lowerKind = "lowerKind"
    static let lowerSize = "lowerSize"
    static let lowerLength = "lowerLength"
    static let upperKind = "upperKind"
    static let upperSize = "upperSize"
    static let upperLength = "upperLength"
    static let wall = "wall"
    static let clearance = "clearance"
    static let taper = "taper"
    static let ribs = "ribs"
    static let stop = "stop"
}

enum PipeGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genPipe
    static let title = "Rohrverbinder"
    static let icon = "arrow.up.and.down.circle"
    static var explanation: String? {
        "Gerader Verbinder zwischen zwei Rohren oder Schläuchen – Staubsauger-Adapter, Muffe, Reduzierung, "
            + "Schlauchtülle. Für jedes Ende wählen, ob es in das Gegenstück steckt, darüber geht oder eine "
            + "Schlauchtülle ist, und das Maß des Gegenstücks eingeben. Der Verbinder steht aufrecht und druckt ohne "
            + "Stützen. Der leichte Konus lässt ihn beim Einstecken klemmen."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "pipe.presets",
        valueKeys: [PipeKey.lowerSize, PipeKey.lowerLength, PipeKey.upperSize, PipeKey.upperLength, PipeKey.wall,
                    PipeKey.ribs],
        choiceKeys: [PipeKey.lowerKind, PipeKey.upperKind, PipeKey.clearance, PipeKey.taper],
        flagKeys: [PipeKey.stop])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(PipeKey.lowerSize, 35)
        cmd.putNumber(PipeKey.lowerLength, 30)
        cmd.putNumber(PipeKey.upperSize, 32)
        cmd.putNumber(PipeKey.upperLength, 30)
        cmd.putNumber(PipeKey.wall, 2)
        cmd.putNumber(PipeKey.ribs, 3)
        cmd.choices[PipeKey.lowerKind] = PipeEndKind.into.rawValue
        cmd.choices[PipeKey.upperKind] = PipeEndKind.over.rawValue
        cmd.choices[PipeKey.clearance] = "0.2"
        cmd.choices[PipeKey.taper] = "1"
        cmd.choices[GeneratorKey.view] = "full"
        cmd.flags[PipeKey.stop] = true
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> PipeSpec {
        var spec = PipeSpec()
        spec.lower = PipeEnd(kind: PipeEndKind(rawValue: cmd.option(PipeKey.lowerKind, default: "")) ?? .into,
                             size: cmd.number(PipeKey.lowerSize, default: 35),
                             length: cmd.number(PipeKey.lowerLength, default: 30))
        spec.upper = PipeEnd(kind: PipeEndKind(rawValue: cmd.option(PipeKey.upperKind, default: "")) ?? .over,
                             size: cmd.number(PipeKey.upperSize, default: 32),
                             length: cmd.number(PipeKey.upperLength, default: 30))
        spec.wall = cmd.number(PipeKey.wall, default: 2)
        spec.clearance = Double(cmd.option(PipeKey.clearance, default: "0.2")) ?? 0.2
        spec.taper = Double(cmd.option(PipeKey.taper, default: "1")) ?? 1
        spec.ribs = Int(cmd.number(PipeKey.ribs, default: 3).rounded())
        spec.stop = cmd.isOn(PipeKey.stop, default: true)
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: PipeSpec) -> SIMD3<Double> {
        // Halbe Breite: das größere der beiden Maße plus Wand
        GeneratorPlacement.origin(cmd, halfWidth: max(spec.lower.size, spec.upper.size) / 2 + spec.wall + 1)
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
        let built = model.pipeShape(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        show(result, base: base, cut: GeneratorPlacement.showsCut(cmd), model: model)
        cmd.choices[GeneratorKey.blocks] = "Ende unten\t\(sentence(spec.lower))\nEnde oben\t\(sentence(spec.upper))"
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec, result)
        return nil
    }

    private static func show(_ result: PipeResult, base: SIMD3<Double>, cut: Bool, model: ModelStore) {
        model.showGenerator([GeneratorPart(shape: result.shape, name: "Rohrverbinder", cutColor: nil)],
                            title: "Rohrverbinder", cut: cut, planeY: base.y)
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    /// Ein Satz, was dieses Ende tut
    private static func sentence(_ end: PipeEnd) -> String {
        switch end.kind {
        case .into:
            return "Steckt in ein Rohr oder eine Muffe mit \(number(end.size)) mm Innen-Ø, \(number(end.length)) mm tief."
        case .over:
            return "Geht über ein Rohr mit \(number(end.size)) mm Außen-Ø, \(number(end.length)) mm weit."
        case .barb:
            return "Schlauchtülle für einen Schlauch mit \(number(end.size)) mm Innen-Ø, \(number(end.length)) mm lang."
        }
    }

    static func infoLines(_ spec: PipeSpec, _ result: PipeResult) -> [String] {
        var lines: [String] = []
        lines.append("Länge \(number(result.length)) mm · größter Ø \(number(result.widest)) mm")
        lines.append("Durchlass innen Ø \(number(result.passage)) mm")
        lines.append("Wand \(number(spec.wall, 2)) mm · Spiel \(number(spec.clearance, 2)) mm · Konus \(number(spec.taper))°")
        if let material = GeneratorText.material(result.shape.volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: PipeSpec, _ result: PipeResult) -> String? {
        if spec.wall < 1.2 {
            return "Unter 1,2 mm Wand wird der Verbinder weich und undicht – ab 1,6 mm ist er stabil."
        }
        if spec.lower.kind == .barb || spec.upper.kind == .barb {
            return "Schlauchtüllen am besten aus PETG drucken. Sitzt der Schlauch zu locker, den Durchmesser 0,5 mm "
                + "größer wählen."
        }
        if result.length > 150 {
            return "Der Verbinder ist sehr hoch – mit Rand (Brim) drucken, damit er nicht umkippt."
        }
        return "Passt es zu stramm oder zu locker: das Spiel eine Stufe ändern und neu drucken."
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
        // Die Schnittansicht ist nur Anzeige: angelegt wird der ganze Körper
        if GeneratorPlacement.showsCut(cmd) {
            let base: SIMD3<Double> = origin(cmd, spec: spec)
            if let result = ws.model.pipeShape(spec, at: base).result {
                show(result, base: base, cut: false, model: ws.model)
            }
        }
        ws.model.commitPreview()
        ws.model.message = "Rohrverbinder angelegt – er steht aufrecht und druckt ohne Stützen."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(PipeRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        return "Verbinder \(spec.lower.kind.rawValue) \(number(spec.lower.size)) → \(spec.upper.kind.rawValue) \(number(spec.upper.size))"
    }
}

private struct PipeRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = PipeKey

    private static let kinds = PipeEndKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let plays = [("0", "0"), ("0.1", "0,1"), ("0.2", "0,2"), ("0.3", "0,3"), ("0.5", "0,5")]
        .map { CommandChoice(id: $0.0, title: $0.1) }
    private static let tapers = [CommandChoice(id: "0", title: "Ohne"), CommandChoice(id: "1", title: "1°"),
                                 CommandChoice(id: "2", title: "2°")]

    private func kind(_ key: String, _ fallback: PipeEndKind) -> PipeEndKind {
        PipeEndKind(rawValue: cmd.option(key, default: "")) ?? fallback
    }

    private var hasBarb: Bool {
        kind(Key.lowerKind, .into) == .barb || kind(Key.upperKind, .over) == .barb
    }

    private var hasSocket: Bool {
        kind(Key.lowerKind, .into) == .over || kind(Key.upperKind, .over) == .over
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: PipeGenCommand.presets) { PipeGenCommand.presetName(cmd) }
            PaletteSection("Ende unten", collapsible: false) {
                CommandOptionRow(title: "Art", cmd: cmd, key: Key.lowerKind, options: Self.kinds,
                                 fallback: PipeEndKind.into.rawValue, workspace: ws)
                GeneratorSizeRow(title: kind(Key.lowerKind, .into).sizeName, cmd: cmd, key: Key.lowerSize, fallback: 35,
                                 range: 3...200, step: 0.5, workspace: ws)
                CommandNumberRow(title: "Einstecklänge", cmd: cmd, key: Key.lowerLength, fallback: 30, workspace: ws,
                                 adjust: { min(max($0, 5), 150) })
            }
            PaletteSection("Ende oben", collapsible: false) {
                CommandOptionRow(title: "Art", cmd: cmd, key: Key.upperKind, options: Self.kinds,
                                 fallback: PipeEndKind.over.rawValue, workspace: ws)
                GeneratorSizeRow(title: kind(Key.upperKind, .over).sizeName, cmd: cmd, key: Key.upperSize, fallback: 32,
                                 range: 3...200, step: 0.5, workspace: ws)
                CommandNumberRow(title: "Einstecklänge", cmd: cmd, key: Key.upperLength, fallback: 30, workspace: ws,
                                 adjust: { min(max($0, 5), 150) })
            }
            PaletteSection("Wand und Passung", collapsible: false) { fit }
            PaletteSection("Anzeige", collapsible: false) {
                GeneratorViewRow(cmd: cmd, workspace: ws)
            }
        }
    }

    @ViewBuilder private var fit: some View {
        CommandNumberRow(title: "Wand", cmd: cmd, key: Key.wall, fallback: 2, workspace: ws,
                         adjust: { min(max($0, 0.8), 8) })
        CommandOptionRow(title: "Spiel im Radius (mm)", cmd: cmd, key: Key.clearance, options: Self.plays, fallback: "0.2",
                         workspace: ws)
        CommandOptionRow(title: "Konus der Steckflächen", cmd: cmd, key: Key.taper, options: Self.tapers, fallback: "1",
                         workspace: ws)
        if hasSocket {
            CommandFlagRow(title: "Anschlag innen", cmd: cmd, key: Key.stop, fallback: true, workspace: ws)
        }
        if hasBarb {
            CommandCountRow(title: "Rippen der Schlauchtülle", cmd: cmd, key: Key.ribs, fallback: 3, range: 1...6, workspace: ws)
        }
    }
}
