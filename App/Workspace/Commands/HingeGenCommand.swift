import SwiftUI
import simd

// Build 197 (Kai: Generatoren nacheinander – hier das Scharnier): Rollenscharnier, am Stück gedruckt oder mit
// eigenem Stift (HingeGenerator.swift). Links das Info-Fenster mit Maßen, Spiel und Material. OK legt beide
// Blätter flach an, so wie sie gedruckt werden.

enum HingeKey {
    static let kind = "kind"
    static let length = "length"
    static let leaf = "leaf"
    static let thickness = "thickness"
    static let barrel = "barrel"
    static let knuckles = "knuckles"
    static let clearance = "clearance"
    static let gap = "gap"
    static let pin = "pin"
    static let screws = "screws"
    static let screw = "screw"
    static let countersink = "countersink"
    static let angle = "angle"
}

enum HingeGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genHinge
    static let title = "Scharnier-Generator"
    static let icon = "book"
    static var explanation: String? {
        "Rollenscharnier mit zwei Blättern: Länge, Blattbreite und Dicke eingeben, dazu die Zahl der Rollenstücke. "
            + "„Am Stück gedruckt“ kommt beweglich vom Drucker, „Mit Stift“ bekommt eine durchgehende Bohrung für "
            + "Filament, Nagel oder Schraube. Das Scharnier liegt flach und druckt ohne Stützen; mit dem Winkel lässt "
            + "sich prüfen, wie es zuklappt."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "hinge.presets",
        valueKeys: [HingeKey.length, HingeKey.leaf, HingeKey.thickness, HingeKey.barrel, HingeKey.knuckles,
                    HingeKey.screws],
        choiceKeys: [HingeKey.kind, HingeKey.clearance, HingeKey.gap, HingeKey.pin, HingeKey.screw],
        flagKeys: [HingeKey.countersink])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(HingeKey.length, 40)
        cmd.putNumber(HingeKey.leaf, 15)
        cmd.putNumber(HingeKey.thickness, 3)
        cmd.putNumber(HingeKey.barrel, 6)
        cmd.putNumber(HingeKey.knuckles, 5)
        cmd.putNumber(HingeKey.screws, 2)
        cmd.putNumber(HingeKey.angle, 180)
        cmd.choices[HingeKey.kind] = HingeKind.inPlace.rawValue
        cmd.choices[HingeKey.clearance] = "0.3"
        cmd.choices[HingeKey.gap] = "0.3"
        cmd.choices[HingeKey.pin] = HingePin.filament.rawValue
        cmd.choices[HingeKey.screw] = HingeScrew.m3.rawValue
        cmd.flags[HingeKey.countersink] = true
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> HingeSpec {
        var spec = HingeSpec()
        spec.kind = HingeKind(rawValue: cmd.option(HingeKey.kind, default: "")) ?? .inPlace
        spec.length = cmd.number(HingeKey.length, default: 40)
        spec.leaf = cmd.number(HingeKey.leaf, default: 15)
        spec.thickness = cmd.number(HingeKey.thickness, default: 3)
        spec.barrel = cmd.number(HingeKey.barrel, default: 6)
        spec.knuckles = Int(cmd.number(HingeKey.knuckles, default: 5).rounded())
        spec.clearance = Double(cmd.option(HingeKey.clearance, default: "0.3")) ?? 0.3
        spec.gap = Double(cmd.option(HingeKey.gap, default: "0.3")) ?? 0.3
        spec.pin = HingePin(rawValue: cmd.option(HingeKey.pin, default: "")) ?? .filament
        spec.screws = Int(cmd.number(HingeKey.screws, default: 2).rounded())
        spec.screw = HingeScrew(rawValue: cmd.option(HingeKey.screw, default: "")) ?? .m3
        spec.countersink = cmd.isOn(HingeKey.countersink, default: true)
        spec.angle = cmd.number(HingeKey.angle, default: 180)
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: HingeSpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.length / 2)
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
        let built = model.hingeShapes(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        show(result, base: base, model: model)
        cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    private static func show(_ result: HingeResult, base: SIMD3<Double>, model: ModelStore) {
        let parts: [GeneratorPart] = [GeneratorPart(shape: result.first, name: "Scharnier Blatt A", cutColor: nil),
                                      GeneratorPart(shape: result.second, name: "Scharnier Blatt B",
                                                    cutColor: GeneratorColor.second)]
        model.showGenerator(parts, title: "Scharnier", cut: false, planeY: base.y)
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: HingeSpec, _ result: HingeResult) -> [String] {
        var lines: [String] = []
        lines.append("Flach \(number(spec.length)) × \(number(spec.span)) mm, Blätter \(number(spec.thickness)) mm dick")
        let own: Int = (spec.knuckles + 1) / 2
        lines.append("Rolle Ø \(number(spec.barrel)) mm in \(spec.knuckles) Stücken (\(own) + \(spec.knuckles - own)), je \(number(spec.segment)) mm")
        if spec.kind == .inPlace {
            lines.append("Stift Ø \(number(2 * spec.pinRadius)) mm, gedruckt · Spiel \(number(spec.clearance, 2)) mm rundum")
        } else {
            lines.append("Bohrung Ø \(number(2 * spec.boreRadius)) mm für \(spec.pin.rawValue)")
        }
        if spec.screws > 0 {
            let sunk: String = spec.countersink ? ", gesenkt" : ""
            lines.append("Je Blatt \(spec.screws) Löcher Ø \(number(spec.screw.hole)) mm für \(spec.screw.rawValue)\(sunk)")
        }
        lines.append("Bewegt sich von flach (180°) bis zugeklappt (0°)")
        if let material = GeneratorText.material(result.first.volume + result.second.volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: HingeSpec) -> String? {
        if spec.angle < 179.5 {
            return "Der Winkel dient nur zur Ansicht. Mit OK entsteht das Scharnier flach – so wird es gedruckt."
        }
        if spec.kind == .inPlace {
            if spec.segment > 12 {
                return "Der Stift überbrückt beim Drucken \(number(spec.segment)) mm je Rollenstück. Mit mehr Stücken "
                    + "werden die Brücken kürzer und der Stift sauberer."
            }
            if spec.knuckles >= 7, spec.clearance < 0.35 {
                return "Ab 7 Rollenstücken backt ein am Stück gedrucktes Scharnier leichter fest – 0,4 mm Spiel wählen."
            }
            return "Klemmt es nach dem Druck: Spiel eine Stufe größer wählen. Wackelt es: eine Stufe kleiner."
        }
        return "Den Stift an einem Ende leicht anschmelzen oder mit einem Tropfen Kleber sichern."
    }

    /// Antippen im Modell ändert nichts: die Vorschau soll man gefahrlos drehen und antippen können.
    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        true
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.error == nil && ws.model.hasPreview
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        var spec = Self.spec(cmd)
        // Der Winkel ist nur Anzeige: angelegt wird flach, so wie gedruckt wird
        if spec.angle < 179.5 {
            spec.angle = 180
            let base: SIMD3<Double> = origin(cmd, spec: spec)
            if let result = ws.model.hingeShapes(spec, at: base).result {
                show(result, base: base, model: ws.model)
            }
        }
        ws.model.commitPreview()
        if spec.kind == .inPlace {
            ws.model.message = "Scharnier angelegt – beide Blätter zusammen drucken, sie sind danach beweglich."
        } else {
            ws.model.message = "Scharnier angelegt – nach dem Druck den Stift (\(spec.pin.rawValue)) durchstecken."
        }
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(HingeRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        return "Scharnier \(number(spec.length)) × \(number(spec.leaf)), \(spec.kind.rawValue)"
    }
}

private struct HingeRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = HingeKey

    private static let kinds = HingeKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let pins = HingePin.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let screwKinds = HingeScrew.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let plays = [("0.2", "0,2"), ("0.3", "0,3"), ("0.4", "0,4"), ("0.5", "0,5")]
        .map { CommandChoice(id: $0.0, title: $0.1) }

    private var kind: HingeKind {
        HingeKind(rawValue: cmd.option(Key.kind, default: "")) ?? .inPlace
    }

    private static func odd(_ value: Double) -> Double {
        let whole: Double = min(max(value.rounded(), 3), 21)
        return whole.truncatingRemainder(dividingBy: 2) == 0 ? whole + 1 : whole
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: HingeGenCommand.presets) { HingeGenCommand.presetName(cmd) }
            PaletteSection("Scharnier", collapsible: false) { sizes }
            PaletteSection("Achse", collapsible: false) { axle }
            PaletteSection("Schrauben", collapsible: false) { screwRows }
            PaletteSection("Anzeige", collapsible: false) {
                GeneratorSizeRow(title: "Öffnung zeigen", cmd: cmd, key: Key.angle, fallback: 180, range: 0...180, step: 5,
                                 workspace: ws)
            }
        }
    }

    @ViewBuilder private var sizes: some View {
        GeneratorSizeRow(title: "Länge", cmd: cmd, key: Key.length, fallback: 40, range: 10...300, step: 1, workspace: ws)
        GeneratorSizeRow(title: "Blattbreite", cmd: cmd, key: Key.leaf, fallback: 15, range: 4...100, step: 1, workspace: ws)
        CommandNumberRow(title: "Blattdicke", cmd: cmd, key: Key.thickness, fallback: 3, workspace: ws,
                         adjust: { value in
                             // Die Rolle wächst mit, damit die Blätter flach zuklappen
                             let limited: Double = min(max(value, 1.2), 15)
                             if cmd.number(Key.barrel, default: 6) < 2 * limited { cmd.putNumber(Key.barrel, 2 * limited) }
                             return limited
                         })
        CommandNumberRow(title: "Rolle Ø", cmd: cmd, key: Key.barrel, fallback: 6, workspace: ws,
                         adjust: { value in
                             let least: Double = max(4, 2 * cmd.number(Key.thickness, default: 3))
                             return min(max(value, least), 40)
                         })
        CommandNumberRow(title: "Rollenstücke (ungerade)", cmd: cmd, key: Key.knuckles, fallback: 5, unit: "", workspace: ws,
                         adjust: { Self.odd($0) })
    }

    @ViewBuilder private var axle: some View {
        CommandOptionRow(title: "Art", cmd: cmd, key: Key.kind, options: Self.kinds, fallback: HingeKind.inPlace.rawValue,
                         workspace: ws)
        if kind == .pin {
            CommandOptionRow(title: "Stift", cmd: cmd, key: Key.pin, options: Self.pins, fallback: HingePin.filament.rawValue,
                             workspace: ws)
        }
        CommandOptionRow(title: "Spiel rundum (mm)", cmd: cmd, key: Key.clearance, options: Self.plays, fallback: "0.3",
                         workspace: ws)
        CommandOptionRow(title: "Spalt zwischen den Stücken (mm)", cmd: cmd, key: Key.gap, options: Self.plays,
                         fallback: "0.3", workspace: ws)
    }

    @ViewBuilder private var screwRows: some View {
        CommandCountRow(title: "Löcher je Blatt", cmd: cmd, key: Key.screws, fallback: 2, range: 0...6, workspace: ws)
        if cmd.number(Key.screws, default: 2) > 0.5 {
            CommandOptionRow(title: "Schraube", cmd: cmd, key: Key.screw, options: Self.screwKinds,
                             fallback: HingeScrew.m3.rawValue, workspace: ws)
            CommandFlagRow(title: "Senkung für den Kopf", cmd: cmd, key: Key.countersink, fallback: true, workspace: ws)
        }
    }
}
