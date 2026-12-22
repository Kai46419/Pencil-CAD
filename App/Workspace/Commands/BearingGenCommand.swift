import SwiftUI
import simd

// Build 205 (Kai: Generatoren nacheinander – hier Lager und Drehteller): Rollenlager, das fertig zusammengebaut aus
// dem Drucker kommt (BearingGenerator.swift). Mit Schnittansicht und Info-Fenster.

enum BearingKey {
    static let kind = "kind"
    static let bore = "bore"
    static let outer = "outer"
    static let height = "height"
    static let wall = "wall"
    static let play = "play"
    static let holes = "holes"
    static let screw = "screw"
    static let raise = "raise"
}

enum BearingGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genBearing
    static let title = "Lager"
    static let icon = "smallcircle.filled.circle"
    static var explanation: String? {
        "Rollenlager zum Drucken: Innenring, Außenring und Rollen entstehen in einem Stück mit Spiel dazwischen – "
            + "nach dem Druck einmal kräftig drehen, dann läuft es. Der Drehteller ist dasselbe in groß, mit "
            + "Schraublöchern in beiden Ringen. Alles druckt ohne Stützen."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "bearing.presets",
        valueKeys: [BearingKey.bore, BearingKey.outer, BearingKey.height, BearingKey.wall, BearingKey.play,
                    BearingKey.holes, BearingKey.raise],
        choiceKeys: [BearingKey.kind, BearingKey.screw],
        flagKeys: [])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.choices[BearingKey.kind] = BearingKind.roller.rawValue
        cmd.choices[BearingKey.screw] = HingeScrew.m4.rawValue
        cmd.putNumber(BearingKey.play, 0.25)
        applyDefaults(.roller, to: cmd)
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Übliche Maße für die gewählte Art einsetzen
    static func applyDefaults(_ kind: BearingKind, to cmd: ModelCommand) {
        switch kind {
        case .roller:
            cmd.putNumber(BearingKey.bore, 8)
            cmd.putNumber(BearingKey.outer, 40)
            cmd.putNumber(BearingKey.height, 12)
            cmd.putNumber(BearingKey.wall, 2.5)
            cmd.putNumber(BearingKey.holes, 0)
            cmd.putNumber(BearingKey.raise, 0)
        case .turntable:
            cmd.putNumber(BearingKey.bore, 50)
            cmd.putNumber(BearingKey.outer, 110)
            cmd.putNumber(BearingKey.height, 10)
            cmd.putNumber(BearingKey.wall, 9)
            cmd.putNumber(BearingKey.holes, 4)
            cmd.putNumber(BearingKey.raise, 0.6)
        }
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> BearingSpec {
        var spec = BearingSpec()
        spec.kind = BearingKind(rawValue: cmd.option(BearingKey.kind, default: "")) ?? .roller
        spec.bore = cmd.number(BearingKey.bore, default: 8)
        spec.outer = cmd.number(BearingKey.outer, default: 40)
        spec.height = cmd.number(BearingKey.height, default: 12)
        spec.wall = cmd.number(BearingKey.wall, default: 2.5)
        spec.play = cmd.number(BearingKey.play, default: 0.25)
        spec.holes = Int(cmd.number(BearingKey.holes, default: 0).rounded())
        spec.screw = HingeScrew(rawValue: cmd.option(BearingKey.screw, default: "")) ?? .m4
        spec.raise = cmd.number(BearingKey.raise, default: 0)
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: BearingSpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.outer / 2)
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
        let built = model.bearingShapes(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        show(result, base: base, cut: GeneratorPlacement.showsCut(cmd), model: model)
        cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    private static func show(_ result: BearingResult, base: SIMD3<Double>, cut: Bool, model: ModelStore) {
        let parts: [GeneratorPart] = [
            GeneratorPart(shape: result.outer, name: "Lager Außenring", cutColor: nil),
            GeneratorPart(shape: result.inner, name: "Lager Innenring", cutColor: GeneratorColor.second),
            GeneratorPart(shape: result.rollers, name: "Lager Rollen", cutColor: GeneratorColor.third)
        ]
        model.showGenerator(parts, title: "Lager", cut: cut, planeY: base.y)
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: BearingSpec, _ result: BearingResult) -> [String] {
        var lines: [String] = []
        lines.append("\(number(spec.bore)) × \(number(spec.outer)) × \(number(spec.height)) mm (Bohrung × außen × Höhe)")
        lines.append("\(spec.count) Rollen Ø \(number(2 * spec.roller)) mm · Abstand \(number(spec.spacing)) mm · Spiel \(number(spec.play, 2)) mm")
        lines.append("Die Ringe greifen \(number(spec.grip)) mm über die Rollen")
        if spec.holes > 0 {
            lines.append("\(spec.holes) Löcher \(spec.screw.rawValue) je Ring · Lochkreis innen Ø \(number(2 * spec.innerHoles)), außen Ø \(number(2 * spec.outerHoles)) mm")
        }
        if let material = GeneratorText.material(result.volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zum Druck; nil = nichts zu sagen
    static func advice(_ spec: BearingSpec) -> String? {
        if spec.play < 0.2 {
            return "Unter 0,2 mm Spiel verschmelzen Rollen und Ringe leicht. Erst mit 0,25 mm probieren."
        }
        if spec.roller < 2.5 {
            return "Die Rollen sind sehr klein (Ø \(number(2 * spec.roller)) mm). Mit 0,4-mm-Düse wird das knapp – größer bauen, wenn es geht."
        }
        if spec.kind == .turntable, spec.raise < 0.3 {
            return "Ohne Überstand schleift eine aufgeschraubte Platte an Rollen und Außenring. 0,6 mm reichen."
        }
        if spec.kind == .turntable {
            return "Unter den Außenring beim Anschrauben Scheiben legen – sonst schleifen Innenring und Rollen auf der Unterlage."
        }
        return "Nach dem Druck die Ringe einmal kräftig gegeneinander drehen, damit sich die Rollen lösen. Die erste Schicht nicht zu stark quetschen."
    }

    /// Antippen im Modell ändert nichts: die Vorschau soll man gefahrlos drehen und antippen können.
    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        true
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.error == nil && ws.model.hasPreview
    }

    /// Build 226: Drehen der Vorschau ein- und ausschalten
    static func toggleSpin(_ cmd: ModelCommand, _ ws: Workspace) {
        let spec = Self.spec(cmd)
        BearingSpin.shared.toggle(spec: spec, base: origin(cmd, spec: spec), model: ws.model)
    }

    static func cancel(_ cmd: ModelCommand, _ ws: Workspace) {
        BearingSpin.shared.stop(ws.model)
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        BearingSpin.shared.stop(ws.model)
        let spec = Self.spec(cmd)
        // Die Schnittansicht ist nur Anzeige: angelegt werden die ganzen Teile
        if GeneratorPlacement.showsCut(cmd) {
            let base: SIMD3<Double> = origin(cmd, spec: spec)
            if let result = ws.model.bearingShapes(spec, at: base).result {
                show(result, base: base, cut: false, model: ws.model)
            }
        }
        ws.model.commitPreview()
        ws.model.message = "\(spec.kind.rawValue) angelegt – drei Körper, die zusammen gedruckt werden."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(BearingRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        return "\(spec.kind.rawValue) \(number(spec.bore)) × \(number(spec.outer)) × \(number(spec.height))"
    }
}

/// Build 226 (Kai: „bau mir da bei den Kugellager doch bitte auch die Drehfunktion ein“): das Lager in der Vorschau
/// laufen lassen. Nur Anzeige – das fertige Netz wird gedreht, gerechnet wird nichts. Der Innenring dreht sich, die
/// Rollen wandern mit knapp halber Geschwindigkeit mit, der Außenring steht.
@MainActor
final class BearingSpin: ObservableObject {
    static let shared = BearingSpin()
    @Published var playing = false
    private var task: Task<Void, Never>?

    /// Drehung um die Hochachse durch center
    static func turnMatrix(_ angle: Double, about center: SIMD3<Double>) -> simd_double4x4 {
        let c: Double = cos(angle)
        let s: Double = sin(angle)
        let tx: Double = center.x - c * center.x + s * center.y
        let ty: Double = center.y - s * center.x - c * center.y
        return simd_double4x4(columns: (SIMD4<Double>(c, s, 0, 0), SIMD4<Double>(-s, c, 0, 0),
                                        SIMD4<Double>(0, 0, 1, 0), SIMD4<Double>(tx, ty, 0, 1)))
    }

    func stop(_ model: ModelStore) {
        task?.cancel()
        task = nil
        if playing { playing = false }
        model.setDisplayMotions([:])
    }

    func toggle(spec: BearingSpec, base: SIMD3<Double>, model: ModelStore) {
        if playing {
            stop(model)
            return
        }
        // Die drei Teile des Lagers sind die letzten der Vorschau: Außenring, Innenring, Rollen
        let first: Int = model.shownBodies.count - 3
        guard model.hasPreview, first >= 0 else { return }
        let share: Double = spec.pitch > 1e-9 ? (spec.pitch - spec.roller) / (2 * spec.pitch) : 0.45
        playing = true
        task = Task { @MainActor [weak self] in
            // Zwei Umdrehungen des Innenrings in acht Sekunden
            let frames = 240
            for frame in 0...frames {
                if Task.isCancelled { return }
                let angle: Double = 4 * Double.pi * Double(frame) / Double(frames)
                model.setDisplayMotions([first + 1: BearingSpin.turnMatrix(angle, about: base),
                                         first + 2: BearingSpin.turnMatrix(angle * share, about: base)])
                try? await Task.sleep(nanoseconds: 33_000_000)
            }
            if !Task.isCancelled { self?.stop(model) }
        }
    }
}

private struct BearingRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace
    @ObservedObject private var spin = BearingSpin.shared

    private typealias Key = BearingKey

    private static let kinds = BearingKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let screws = HingeScrew.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }

    private var holes: Int {
        Int(cmd.number(Key.holes, default: 0).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: BearingGenCommand.presets) { BearingGenCommand.presetName(cmd) }
            PaletteSection("Lager", collapsible: false) { sizes }
            PaletteSection("Befestigung", collapsible: false) { fixing }
            PaletteSection("Anzeige", collapsible: false) {
                GeneratorViewRow(cmd: cmd, workspace: ws)
                PrimaryWideButton(title: spin.playing ? "Drehen anhalten" : "Drehen zeigen",
                                  systemImage: "arrow.triangle.2.circlepath", isPrimary: false, isActive: spin.playing) {
                    BearingGenCommand.toggleSpin(cmd, ws)
                }
            }
        }
    }

    @ViewBuilder private var sizes: some View {
        CommandOptionRow(title: "Art", cmd: cmd, key: Key.kind, options: Self.kinds,
                         fallback: BearingKind.roller.rawValue, workspace: ws,
                         then: { chosen in
                             if let kind = BearingKind(rawValue: chosen) { BearingGenCommand.applyDefaults(kind, to: cmd) }
                         })
        CommandNumberRow(title: "Bohrung Ø", cmd: cmd, key: Key.bore, fallback: 8, workspace: ws,
                         adjust: { min(max($0, 2), 400) })
        CommandNumberRow(title: "Außen-Ø", cmd: cmd, key: Key.outer, fallback: 40, workspace: ws,
                         adjust: { min(max($0, 12), 500) })
        CommandNumberRow(title: "Höhe", cmd: cmd, key: Key.height, fallback: 12, workspace: ws,
                         adjust: { min(max($0, 4), 100) })
        CommandNumberRow(title: "Wand der Ringe", cmd: cmd, key: Key.wall, fallback: 2.5, workspace: ws,
                         adjust: { min(max($0, 1.2), 60) })
        GeneratorSizeRow(title: "Spiel", cmd: cmd, key: Key.play, fallback: 0.25, range: 0.1...0.6, step: 0.05,
                         workspace: ws)
    }

    @ViewBuilder private var fixing: some View {
        CommandCountRow(title: "Schraublöcher je Ring", cmd: cmd, key: Key.holes, fallback: 0, range: 0...24, workspace: ws)
        if holes > 0 {
            CommandOptionRow(title: "Schraube", cmd: cmd, key: Key.screw, options: Self.screws,
                             fallback: HingeScrew.m4.rawValue, workspace: ws)
        }
        CommandNumberRow(title: "Innenring steht oben über", cmd: cmd, key: Key.raise, fallback: 0, workspace: ws,
                         adjust: { min(max($0, 0), 10) })
    }
}
