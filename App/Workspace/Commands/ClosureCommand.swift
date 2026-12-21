import SwiftUI
import simd

// Build 186 (Kai: „so ein Werkzeug … Röhrengenerator oder Verschlussgenerator. Wenn ich darauf klicke, möchte ich
// die ganzen Eigenschaften sehen und … direkt eine Vorschau, wie das fertig aussehen würde“).
//
// Eigenschaften stehen im Eigenschaften-Fenster wie bei jedem Werkzeug; die Vorschau ist das echte Modell in der
// 3D-Ansicht (Rohr und Deckel als zwei Körper, gerechnet in ClosureGenerator.swift). Darunter Wand, Deckel-Ø,
// Inhalt, Material und Gewicht. OK legt beide Körper an.

enum ClosureKey {
    static let inner = "inner"
    static let outer = "outer"
    static let length = "length"
    static let pitch = "pitch"
    static let kind = "kind"
    static let thread = "thread"
    static let starts = "starts"
    static let grip = "grip"
    static let clearance = "clearance"
    static let bottom = "bottom"
    static let place = "place"
    static let seal = "seal"
    static let lugs = "lugs"
    /// Fußpunkt des Rohrs: rechte Kante der vorhandenen Körper (leer = Ursprung)
    static let edgeX = "edgeX"
    static let baseY = "baseY"
    static let baseZ = "baseZ"
    /// Angetippter Fußpunkt (Feld „Position“)
    static let pointX = "px"
    static let pointY = "py"
    static let pointZ = "pz"
    static let position = "position"
    /// Ergebniszeilen der letzten Vorschau (mit Zeilenumbruch getrennt)
    static let info = "info"
    static let advice = "advice"
}

enum ClosureCommand: ModelCommandDriver {
    static let id: ModelCommandID = .closure
    static let title = "Verschlussgenerator"
    static let icon = "cylinder.split.1x2"
    static var explanation: String? {
        "Maße des Rohrs eingeben, Verschluss wählen (Schraubdeckel, Bajonett, Steckdeckel, Schnappdeckel, Stopfen) – Rohr und passender Deckel entstehen als zwei Körper. Der Deckel "
            + "liegt druckfertig daneben (Öffnung nach oben). Eine Fläche oder Ecke antippen setzt das Rohr dorthin. "
            + "Das Spiel ist der Abstand zwischen Rohr und Deckel für "
            + "den 3D-Druck: 0,3 mm passt bei den meisten Druckern, bei strammem Sitz 0,4 wählen."
    }

    static func make(_ ws: Workspace) -> ModelCommand {
        // Mit Auswahlfeld läuft Antippen über tapped (ohne Feld ginge es ans Auswahlwerkzeug)
        let input = PickInput(id: ClosureKey.position, title: "Position", accepts: [.points], multiple: false,
                              hint: "Fläche, Ecke oder Kante antippen – dort steht das Rohr", isOptional: true)
        let cmd = ModelCommand(id, inputs: [input])
        let model = ws.model
        cmd.putNumber(ClosureKey.inner, 40)
        cmd.putNumber(ClosureKey.outer, 46)
        cmd.putNumber(ClosureKey.length, 120)
        cmd.putNumber(ClosureKey.pitch, 4)
        cmd.choices[ClosureKey.kind] = ClosureKind.screw.rawValue
        cmd.choices[ClosureKey.thread] = ClosureThread.printable.rawValue
        cmd.choices[ClosureKey.starts] = "2"
        cmd.choices[ClosureKey.grip] = ClosureGrip.scallops.rawValue
        cmd.choices[ClosureKey.clearance] = "0.3"
        cmd.choices[ClosureKey.bottom] = "closed"
        cmd.choices[ClosureKey.place] = "beside"
        cmd.choices[ClosureKey.lugs] = "3"
        // Neben die vorhandenen Körper stellen (rechte Kante gemerkt, damit die Vorschau selbst nichts verschiebt)
        if model.bodies.contains(where: { !$0.isHidden }), let box = model.mesh.bounds {
            cmd.putNumber(ClosureKey.edgeX, Double(box.max.x) + 12)
            cmd.putNumber(ClosureKey.baseY, Double(box.min.y + box.max.y) / 2)
            cmd.putNumber(ClosureKey.baseZ, Double(box.min.z))
        }
        cmd.autoOperation = false
        model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> ClosureSpec {
        var spec = ClosureSpec()
        spec.inner = cmd.number(ClosureKey.inner, default: 40)
        spec.outer = cmd.number(ClosureKey.outer, default: 46)
        spec.length = cmd.number(ClosureKey.length, default: 120)
        spec.pitch = cmd.number(ClosureKey.pitch, default: 4)
        spec.kind = ClosureKind(rawValue: cmd.option(ClosureKey.kind, default: "")) ?? .screw
        spec.thread = ClosureThread(rawValue: cmd.option(ClosureKey.thread, default: "")) ?? .printable
        spec.starts = Int(cmd.option(ClosureKey.starts, default: "2")) ?? 2
        spec.grip = ClosureGrip(rawValue: cmd.option(ClosureKey.grip, default: "")) ?? .scallops
        spec.clearance = Double(cmd.option(ClosureKey.clearance, default: "0.3")) ?? 0.3
        spec.closedBottom = cmd.option(ClosureKey.bottom, default: "closed") == "closed"
        spec.capAbove = cmd.option(ClosureKey.place, default: "beside") == "above"
        spec.seal = cmd.isOn(ClosureKey.seal, default: false)
        spec.lugs = Int(cmd.option(ClosureKey.lugs, default: "3")) ?? 3
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: ClosureSpec) -> SIMD3<Double> {
        if !cmd.items(ClosureKey.position).isEmpty, cmd.values[ClosureKey.pointX] != nil {
            return SIMD3<Double>(cmd.number(ClosureKey.pointX, default: 0), cmd.number(ClosureKey.pointY, default: 0),
                                 cmd.number(ClosureKey.pointZ, default: 0))
        }
        guard cmd.values[ClosureKey.edgeX] != nil else { return .zero }
        let x: Double = cmd.number(ClosureKey.edgeX, default: 0) + spec.outer / 2
        return SIMD3<Double>(x, cmd.number(ClosureKey.baseY, default: 0), cmd.number(ClosureKey.baseZ, default: 0))
    }

    static func preview(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        CommandCache.run(cmd) { compute(cmd, ws) }
    }

    private static func compute(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        let model = ws.model
        let spec = Self.spec(cmd)
        model.message = nil
        let built = model.previewClosure(spec, at: origin(cmd, spec: spec))
        guard let result = built.result else {
            cmd.choices[ClosureKey.info] = nil
            cmd.choices[ClosureKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        cmd.choices[ClosureKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[ClosureKey.advice] = advice(spec, result)
        return nil
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    /// Wand, Deckel, Inhalt, Material und Gewicht (PLA 1,24 g/cm³)
    static func infoLines(_ spec: ClosureSpec, _ result: ClosureResult) -> [String] {
        var lines: [String] = []
        lines.append("Wand \(number(spec.wall, 2)) mm · Deckel Ø \(number(result.capDiameter)) mm")
        if spec.kind == .screw {
            let turns: Double = result.engaged / (spec.pitch * Double(max(spec.starts, 1)))
            lines.append("Gewinde \(number(result.engaged)) mm im Eingriff, \(number(result.threadDepth, 2)) mm tief · "
                         + "zu nach \(number(turns)) Umdrehungen")
        }
        if spec.kind == .bayonet {
            let layout = ClosureBayonet(lugs: spec.lugs)
            let degrees: Double = layout.turn * 180 / Double.pi
            lines.append("Bajonett mit \(layout.lugs) Nocken · zu nach \(number(degrees, 0))° Drehung im Uhrzeigersinn")
        }
        let content: Double = spec.innerVolume / 1000
        lines.append(spec.closedBottom ? "Inhalt \(number(content, content < 20 ? 1 : 0)) ml"
                                       : "Inhalt \(number(content, content < 20 ? 1 : 0)) ml (Boden offen)")
        let material: Double = (result.tube.volume + result.cap.volume) / 1000
        if material > 0 {
            lines.append("Material \(number(material)) cm³ · ca. \(number(material * 1.24, 0)) g PLA")
        }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: ClosureSpec, _ result: ClosureResult) -> String? {
        if spec.kind == .screw {
            let rest: Double = spec.wall - spec.clearance / 2 - result.threadDepth
            if rest < 1.2 {
                return "Unter dem Gewinde bleibt nur \(number(rest, 2)) mm Wand – dickere Wand oder kleinere Steigung wählen."
            }
            if spec.thread == .trapezoidal || spec.thread == .round {
                let play: String = spec.thread == .round && spec.clearance < 0.45 ? " und 0,5 mm Spiel" : ""
                return "Die Flanken stehen nur 15° schräg und hängen beim Drucken stark über: sauber nur mit feiner "
                    + "Schichthöhe (0,1–0,15 mm)\(play). „Druck 45°“ ist die sichere Wahl."
            }
            if spec.thread == .metric {
                return "Metrisch 60° druckt mit 60° Überhang – klappt mit 0,2 mm Schichthöhe, „Druck 45°“ ist unempfindlicher."
            }
        }
        if spec.kind == .bayonet {
            return "Rastet die Nocke zu streng oder gar nicht ein: Spiel eine Stufe ändern und nur den Deckel neu drucken."
        }
        if spec.kind == .snap {
            return "Der Deckel muss sich beim Aufdrücken leicht dehnen – PETG schnappt besser als PLA. Zu stramm: Spiel 0,4 wählen."
        }
        if spec.kind == .slip, spec.wall < 2.4 {
            return "Die Deckelwand wird \(number(spec.wall / 2 - spec.clearance / 2, 2)) mm dünn – ab 3 mm Rohrwand hält der Steckdeckel besser."
        }
        return nil
    }

    /// Antippen setzt den Fußpunkt des Rohrs. Die Vorschau selbst zählt nicht – sonst spränge das Rohr auf sich.
    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        guard let p = tap.point, !tap.isEmpty else { return true }
        let spec = Self.spec(cmd)
        if ws.model.hasPreview {
            let base: SIMD3<Double> = origin(cmd, spec: spec)
            let reach: Double = spec.outer + 20
            let low = SIMD3<Double>(base.x - reach, base.y - reach, base.z - 1)
            let high = SIMD3<Double>(base.x + 3 * reach, base.y + reach, base.z + spec.length + 60)
            if p.x >= low.x, p.x <= high.x, p.y >= low.y, p.y <= high.y, p.z >= low.z, p.z <= high.z { return true }
        }
        let snapped = ws.model.snappedModelPoint(p, tolerance: ws.pickTolerance)
        cmd.putNumber(ClosureKey.pointX, (snapped.x * 1000).rounded() / 1000)
        cmd.putNumber(ClosureKey.pointY, (snapped.y * 1000).rounded() / 1000)
        cmd.putNumber(ClosureKey.pointZ, (snapped.z * 1000).rounded() / 1000)
        cmd.setItems(ClosureKey.position, [.point(snapped)])
        cmd.error = nil
        ws.refreshCommandPreview()
        return true
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.error == nil && ws.model.hasPreview
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        let spec = Self.spec(cmd)
        ws.model.commitPreview()
        ws.model.message = spec.capAbove
            ? "Rohr und \(spec.kind.rawValue) angelegt – der Deckel steht über dem Rohr."
            : "Rohr und \(spec.kind.rawValue) angelegt – beide stehen druckfertig nebeneinander."
    }

    /// Außen- und Innen-Ø halten Abstand: wer geändert wird, schiebt den anderen mit (mindestens 1,5 mm Wand)
    static func keepWall(_ cmd: ModelCommand, changed key: String, to value: Double) {
        if key == ClosureKey.inner {
            let outer: Double = cmd.number(ClosureKey.outer, default: 46)
            if outer < value + 3 { cmd.putNumber(ClosureKey.outer, value + 3) }
        } else if key == ClosureKey.outer {
            let inner: Double = cmd.number(ClosureKey.inner, default: 40)
            if inner > value - 3 { cmd.putNumber(ClosureKey.inner, max(value - 3, 4)) }
        }
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(ClosureRows(cmd: cmd, ws: ws))
    }
}

/// Maß mit Zahlenfeld und Schieber; der Schieber rechnet erst beim Loslassen neu (das Gewinde braucht einen Moment).
private struct ClosureSizeRow: View {
    let title: String
    @ObservedObject var cmd: ModelCommand
    let key: String
    let fallback: Double
    let range: ClosedRange<Double>
    let workspace: Workspace

    private func clamped(_ value: Double) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CommandNumberRow(title: title, cmd: cmd, key: key, fallback: fallback, workspace: workspace,
                             adjust: { value in
                                 let limited: Double = clamped(value)
                                 ClosureCommand.keepWall(cmd, changed: key, to: limited)
                                 return limited
                             })
            Slider(value: Binding(get: { clamped(cmd.number(key, default: fallback)) },
                                  set: { value in
                                      let stepped: Double = (value * 2).rounded() / 2
                                      cmd.putNumber(key, stepped)
                                      ClosureCommand.keepWall(cmd, changed: key, to: stepped)
                                  }), in: range) { editing in
                if !editing { CommandCache.refreshNow(cmd, workspace) }
            }
            .accessibilityLabel(title)
        }
    }
}

private struct ClosureRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = ClosureKey

    private static let kinds = ClosureKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let threads = ClosureThread.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let grips = ClosureGrip.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let starts = ["1", "2", "3", "4"].map { CommandChoice(id: $0, title: $0) }
    private static let lugs = ["2", "3", "4"].map { CommandChoice(id: $0, title: $0) }
    private static let clearances = [("0.2", "0,2"), ("0.3", "0,3"), ("0.4", "0,4"), ("0.5", "0,5")]
        .map { CommandChoice(id: $0.0, title: $0.1) }
    private static let bottoms = [CommandChoice(id: "closed", title: "Geschlossen"), CommandChoice(id: "open", title: "Offen")]
    private static let places = [CommandChoice(id: "beside", title: "Daneben"), CommandChoice(id: "above", title: "Über dem Rohr")]

    private var kind: ClosureKind {
        ClosureKind(rawValue: cmd.option(Key.kind, default: "")) ?? .screw
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PaletteSection("Rohr", collapsible: false) { tube }
            PaletteSection("Verschluss", collapsible: false) { closure }
            PaletteSection("Vorschau", collapsible: false) { result }
        }
    }

    @ViewBuilder private var tube: some View {
        ClosureSizeRow(title: "Innen-Ø", cmd: cmd, key: Key.inner, fallback: 40, range: 4...200, workspace: ws)
        ClosureSizeRow(title: "Außen-Ø", cmd: cmd, key: Key.outer, fallback: 46, range: 7...210, workspace: ws)
        ClosureSizeRow(title: "Länge", cmd: cmd, key: Key.length, fallback: 120, range: 15...400, workspace: ws)
        CommandOptionRow(title: "Boden", cmd: cmd, key: Key.bottom, options: Self.bottoms, fallback: "closed", workspace: ws)
    }

    @ViewBuilder private var closure: some View {
        CommandOptionRow(title: "Art", cmd: cmd, key: Key.kind, options: Self.kinds, fallback: ClosureKind.screw.rawValue,
                         workspace: ws)
        switch kind {
        case .screw:
            CommandOptionRow(title: "Gewinde", cmd: cmd, key: Key.thread, options: Self.threads,
                             fallback: ClosureThread.printable.rawValue, workspace: ws)
            CommandNumberRow(title: "Steigung", cmd: cmd, key: Key.pitch, fallback: 4, workspace: ws,
                             adjust: { min(max(($0 * 2).rounded() / 2, 2), 8) })
            CommandOptionRow(title: "Gänge", cmd: cmd, key: Key.starts, options: Self.starts, fallback: "2", workspace: ws)
            CommandOptionRow(title: "Griff am Deckel", cmd: cmd, key: Key.grip, options: Self.grips,
                             fallback: ClosureGrip.scallops.rawValue, workspace: ws)
        case .bayonet:
            CommandOptionRow(title: "Nocken", cmd: cmd, key: Key.lugs, options: Self.lugs, fallback: "3", workspace: ws)
            CommandOptionRow(title: "Griff am Deckel", cmd: cmd, key: Key.grip, options: Self.grips,
                             fallback: ClosureGrip.scallops.rawValue, workspace: ws)
            PaletteHint(text: "Deckel aufsetzen und im Uhrzeigersinn drehen, bis die Nocken einrasten.")
        case .slip:
            PaletteHint(text: "Das Rohr bekommt oben einen Absatz, der Deckel sitzt außen bündig und hält durch Reibung.")
        case .snap:
            PaletteHint(text: "Wie der Steckdeckel, dazu eine Wulst am Rohr und eine Rille im Deckel: er schnappt hörbar ein.")
        case .plug:
            CommandFlagRow(title: "Nut für Dichtring (2 mm Schnur)", cmd: cmd, key: Key.seal, workspace: ws)
            PaletteHint(text: "Der Stopfen steckt im Rohr, sein Rand liegt oben auf.")
        }
        CommandOptionRow(title: "Spiel für den Druck (mm)", cmd: cmd, key: Key.clearance, options: Self.clearances,
                         fallback: "0.3", workspace: ws)
        CommandOptionRow(title: "Deckel zeigen", cmd: cmd, key: Key.place, options: Self.places, fallback: "beside",
                         workspace: ws)
    }

    @ViewBuilder private var result: some View {
        let lines: [String] = cmd.option(Key.info, default: "").split(separator: "\n").map(String.init)
        if lines.isEmpty {
            Text(cmd.error == nil ? "Wird gerechnet …" : "Keine Vorschau – siehe Meldung unten.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.callout)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let advice = cmd.choices[Key.advice] {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text(advice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if cmd.option(Key.place, default: "beside") == "above" {
            PaletteHint(text: "Zum Drucken „Daneben“ wählen: dort liegt der Deckel mit der Öffnung nach oben.")
        }
    }
}
