import SwiftUI
import simd

// Build 207 (Kai: Generatoren nacheinander – hier Abstandshalter, Buchsen und Scheiben): Kleinteile rund um die
// Schraube (SpacerGenerator.swift). Die Schraubengröße setzt die üblichen Maße ein, alles bleibt änderbar.

enum SpacerKey {
    static let kind = "kind"
    static let screw = "screw"
    static let hole = "hole"
    static let outer = "outer"
    static let length = "length"
    static let hex = "hex"
    static let flange = "flange"
    static let flangeThickness = "flangeThickness"
    static let sink = "sink"
    static let sinkDiameter = "sinkDiameter"
    static let sinkDepth = "sinkDepth"
    static let count = "count"
}

enum SpacerGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genSpacer
    static let title = "Buchse / Scheibe"
    static let icon = "circle.dashed.inset.filled"
    static var explanation: String? {
        "Scheiben, Buchsen und Bundbuchsen: Schraubengröße wählen, dann stehen Loch und Außenmaß schon richtig – "
            + "alles lässt sich ändern. Außen rund oder Sechskant, oben auf Wunsch eine Senkung für den Schraubenkopf. "
            + "Mit „Anzahl“ liegen mehrere Teile druckfertig nebeneinander."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "spacer.presets",
        valueKeys: [SpacerKey.hole, SpacerKey.outer, SpacerKey.length, SpacerKey.flange, SpacerKey.flangeThickness,
                    SpacerKey.sinkDiameter, SpacerKey.sinkDepth, SpacerKey.count],
        choiceKeys: [SpacerKey.kind, SpacerKey.screw, SpacerKey.sink],
        flagKeys: [SpacerKey.hex])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.choices[SpacerKey.kind] = SpacerKind.sleeve.rawValue
        cmd.choices[SpacerKey.screw] = SpacerScrew.m4.rawValue
        cmd.choices[SpacerKey.sink] = SpacerSink.none.rawValue
        cmd.flags[SpacerKey.hex] = false
        cmd.putNumber(SpacerKey.length, 10)
        cmd.putNumber(SpacerKey.count, 1)
        cmd.putNumber(SpacerKey.flangeThickness, 1.6)
        applySizes(to: cmd, lengthToo: true)
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Übliche Maße für die gewählte Art und Schraube einsetzen. lengthToo = auch Länge bzw. Dicke neu setzen.
    static func applySizes(to cmd: ModelCommand, lengthToo: Bool) {
        let kind = SpacerKind(rawValue: cmd.option(SpacerKey.kind, default: "")) ?? .sleeve
        let screw = SpacerScrew(rawValue: cmd.option(SpacerKey.screw, default: "")) ?? .m4
        if screw != .free {
            let washer: SIMD3<Double> = screw.washer
            switch kind {
            case .washer:
                cmd.putNumber(SpacerKey.hole, washer.x)
                cmd.putNumber(SpacerKey.outer, washer.y)
                if lengthToo { cmd.putNumber(SpacerKey.length, washer.z) }
            case .sleeve, .flanged:
                cmd.putNumber(SpacerKey.hole, screw.hole)
                cmd.putNumber(SpacerKey.outer, washer.y)
                if lengthToo { cmd.putNumber(SpacerKey.length, 10) }
            }
        } else if lengthToo {
            cmd.putNumber(SpacerKey.length, kind == .washer ? 1 : 10)
        }
        if kind == .flanged {
            cmd.putNumber(SpacerKey.flange, cmd.number(SpacerKey.outer, default: 9) + 6)
        }
        applySink(to: cmd)
    }

    /// Maße der Senkung für die gewählte Schraube einsetzen und das Teil groß genug machen
    static func applySink(to cmd: ModelCommand) {
        let screw = SpacerScrew(rawValue: cmd.option(SpacerKey.screw, default: "")) ?? .m4
        let sink = SpacerSink(rawValue: cmd.option(SpacerKey.sink, default: "")) ?? .none
        guard sink != .none else { return }
        let hole: Double = cmd.number(SpacerKey.hole, default: 4.5)
        var diameter: Double = cmd.number(SpacerKey.sinkDiameter, default: 2 * hole)
        var depth: Double = cmd.number(SpacerKey.sinkDepth, default: hole)
        if screw != .free {
            diameter = sink == .counterbore ? screw.counterbore.x : screw.countersunk
            depth = screw.counterbore.y
        } else if diameter <= hole + 0.4 {
            diameter = 2 * hole
        }
        cmd.putNumber(SpacerKey.sinkDiameter, diameter)
        cmd.putNumber(SpacerKey.sinkDepth, depth)
        // Außenmaß und Länge wachsen mit, damit um die Senkung Wand bleibt
        let reach: Double = sink == .counterbore ? depth : diameter / 2 - hole / 2
        if cmd.number(SpacerKey.outer, default: 9) < diameter + 2.4 { cmd.putNumber(SpacerKey.outer, diameter + 2.4) }
        if cmd.number(SpacerKey.length, default: 10) < reach + 1.5 { cmd.putNumber(SpacerKey.length, reach + 1.5) }
        let kind = SpacerKind(rawValue: cmd.option(SpacerKey.kind, default: "")) ?? .sleeve
        if kind == .flanged, cmd.number(SpacerKey.flange, default: 15) < cmd.number(SpacerKey.outer, default: 9) + 3 {
            cmd.putNumber(SpacerKey.flange, cmd.number(SpacerKey.outer, default: 9) + 6)
        }
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> SpacerSpec {
        var spec = SpacerSpec()
        spec.kind = SpacerKind(rawValue: cmd.option(SpacerKey.kind, default: "")) ?? .sleeve
        spec.screw = SpacerScrew(rawValue: cmd.option(SpacerKey.screw, default: "")) ?? .m4
        spec.hole = cmd.number(SpacerKey.hole, default: 4.5)
        spec.outer = cmd.number(SpacerKey.outer, default: 9)
        spec.length = cmd.number(SpacerKey.length, default: 10)
        spec.hex = cmd.isOn(SpacerKey.hex, default: false)
        spec.flange = cmd.number(SpacerKey.flange, default: 15)
        spec.flangeThickness = cmd.number(SpacerKey.flangeThickness, default: 1.6)
        spec.sink = SpacerSink(rawValue: cmd.option(SpacerKey.sink, default: "")) ?? .none
        spec.sinkDiameter = cmd.number(SpacerKey.sinkDiameter, default: 8.25)
        spec.sinkDepth = cmd.number(SpacerKey.sinkDepth, default: 4)
        spec.count = Int(cmd.number(SpacerKey.count, default: 1).rounded())
        return spec
    }

    /// Halbe Ausdehnung in X für die Platzierung neben vorhandenen Körpern
    static func halfWidth(_ spec: SpacerSpec) -> Double {
        (Double(spec.columns - 1) * spec.gridStep + spec.footprint) / 2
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
        let built = model.spacerShapes(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        show(result, spec: spec, base: base, cut: GeneratorPlacement.showsCut(cmd), model: model)
        cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    private static func show(_ result: SpacerResult, spec: SpacerSpec, base: SIMD3<Double>, cut: Bool, model: ModelStore) {
        model.showGenerator([GeneratorPart(shape: result.shape, name: partName(spec), cutColor: nil)],
                            title: spec.kind.rawValue, cut: cut, planeY: cutPlane(spec, base: base))
    }

    /// Schnittebene durch die Mitte der vordersten Reihe
    static func cutPlane(_ spec: SpacerSpec, base: SIMD3<Double>) -> Double {
        base.y - Double(spec.rows - 1) / 2 * spec.gridStep
    }

    static func partName(_ spec: SpacerSpec) -> String {
        var name: String = spec.kind.rawValue
        if spec.screw != .free { name += " \(spec.screw.rawValue)" }
        if spec.count > 1 { name += " ×\(spec.count)" }
        return name
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: SpacerSpec, _ result: SpacerResult) -> [String] {
        var lines: [String] = []
        let outside: String = spec.hex ? "Schlüsselweite \(number(spec.outer))" : "außen Ø \(number(spec.outer))"
        let long: String = spec.kind == .washer ? "Dicke" : "Länge"
        lines.append("Loch Ø \(number(spec.hole, 2)) · \(outside) · \(long) \(number(spec.length, 2)) mm")
        if spec.hasFlange {
            lines.append("Bund Ø \(number(spec.flange)) × \(number(spec.flangeThickness, 2)) mm")
        }
        switch spec.sink {
        case .none:
            break
        case .counterbore:
            lines.append("Senkung Ø \(number(spec.sinkDiameter, 2)) × \(number(spec.sinkDepth)) mm für Zylinderkopf")
        case .countersunk:
            lines.append("Senkung 90° bis Ø \(number(spec.sinkDiameter, 2)) mm für Senkkopf")
        }
        if spec.count > 1 {
            lines.append("\(spec.count) Stück · je \(number(result.single / 1000, 2)) cm³")
        }
        if let material = GeneratorText.material(result.single * Double(spec.count)) { lines.append(material) }
        return lines
    }

    /// Hinweis zum Druck; nil = nichts zu sagen
    static func advice(_ spec: SpacerSpec) -> String? {
        if spec.length < 0.6 {
            return "Unter 0,6 mm sind das nur zwei bis drei Schichten – so dünne Scheiben reißen leicht."
        }
        if spec.wall < 1.2 {
            return "Die Wand ist nur \(number(spec.wall, 2)) mm dick. Unter 1,2 mm wird eine Buchse schnell zerdrückt."
        }
        return "Gedruckte Löcher fallen 0,1 bis 0,2 mm zu klein aus. Klemmt die Schraube, das Loch etwas größer wählen."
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
        // Die Schnittansicht ist nur Anzeige: angelegt werden die ganzen Teile
        if GeneratorPlacement.showsCut(cmd) {
            let base: SIMD3<Double> = GeneratorPlacement.origin(cmd, halfWidth: halfWidth(spec))
            if let result = ws.model.spacerShapes(spec, at: base).result {
                show(result, spec: spec, base: base, cut: false, model: ws.model)
            }
        }
        ws.model.commitPreview()
        ws.model.message = "\(partName(spec)) angelegt."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(SpacerRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        return "\(spec.kind.rawValue) \(number(spec.hole, 2)) × \(number(spec.outer)) × \(number(spec.length, 2))"
    }
}

private struct SpacerRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = SpacerKey

    private static let kinds = SpacerKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let screws = SpacerScrew.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let sinks = SpacerSink.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }

    private var kind: SpacerKind {
        SpacerKind(rawValue: cmd.option(Key.kind, default: "")) ?? .sleeve
    }
    private var sink: SpacerSink {
        SpacerSink(rawValue: cmd.option(Key.sink, default: "")) ?? .none
    }
    private var hex: Bool { cmd.isOn(Key.hex, default: false) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: SpacerGenCommand.presets) { SpacerGenCommand.presetName(cmd) }
            PaletteSection("Teil", collapsible: false) { part }
            PaletteSection("Bund und Senkung", collapsible: false) { extras }
            PaletteSection("Anzahl und Anzeige", collapsible: false) {
                CommandCountRow(title: "Anzahl", cmd: cmd, key: Key.count, fallback: 1, range: 1...50, workspace: ws)
                GeneratorViewRow(cmd: cmd, workspace: ws)
            }
        }
    }

    @ViewBuilder private var part: some View {
        CommandOptionRow(title: "Art", cmd: cmd, key: Key.kind, options: Self.kinds,
                         fallback: SpacerKind.sleeve.rawValue, workspace: ws,
                         then: { _ in SpacerGenCommand.applySizes(to: cmd, lengthToo: true) })
        CommandOptionRow(title: "Für Schraube", cmd: cmd, key: Key.screw, options: Self.screws,
                         fallback: SpacerScrew.m4.rawValue, workspace: ws,
                         then: { _ in SpacerGenCommand.applySizes(to: cmd, lengthToo: kind == .washer) })
        CommandNumberRow(title: "Loch Ø", cmd: cmd, key: Key.hole, fallback: 4.5, workspace: ws,
                         adjust: { min(max($0, 1), 100) })
        CommandNumberRow(title: hex ? "Schlüsselweite" : "Außen-Ø", cmd: cmd, key: Key.outer, fallback: 9, workspace: ws,
                         adjust: { min(max($0, 2.6), 200) })
        CommandNumberRow(title: kind == .washer ? "Dicke" : "Länge", cmd: cmd, key: Key.length, fallback: 10, workspace: ws,
                         adjust: { min(max($0, 0.4), 300) })
        CommandFlagRow(title: "Außen Sechskant", cmd: cmd, key: Key.hex, fallback: false, workspace: ws)
    }

    @ViewBuilder private var extras: some View {
        if kind == .flanged {
            CommandNumberRow(title: "Bund Ø", cmd: cmd, key: Key.flange, fallback: 15, workspace: ws,
                             adjust: { min(max($0, 4), 250) })
            CommandNumberRow(title: "Bund Dicke", cmd: cmd, key: Key.flangeThickness, fallback: 1.6, workspace: ws,
                             adjust: { min(max($0, 0.6), 50) })
        }
        CommandOptionRow(title: "Senkung oben", cmd: cmd, key: Key.sink, options: Self.sinks,
                         fallback: SpacerSink.none.rawValue, workspace: ws,
                         then: { _ in SpacerGenCommand.applySink(to: cmd) })
        if sink != .none {
            CommandNumberRow(title: sink == .counterbore ? "Senkung Ø" : "Kopf Ø", cmd: cmd, key: Key.sinkDiameter,
                             fallback: 8.25, workspace: ws, adjust: { min(max($0, 1.5), 150) })
        }
        if sink == .counterbore {
            CommandNumberRow(title: "Senkung Tiefe", cmd: cmd, key: Key.sinkDepth, fallback: 4, workspace: ws,
                             adjust: { min(max($0, 0.4), 100) })
        }
    }
}
