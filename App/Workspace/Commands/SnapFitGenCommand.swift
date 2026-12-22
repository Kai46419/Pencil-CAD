import SwiftUI
import simd

// Build 206 (Kai: Generatoren nacheinander – hier Schnapphaken und Steckverbindungen): Schnapphaken mit Gegenstück
// und Schwalbenschwanz (SnapFitGenerator.swift). Links das Info-Fenster mit Dehnung und Fügekraft.

enum SnapFitKey {
    static let kind = "kind"
    static let length = "length"
    static let thickness = "thickness"
    static let width = "width"
    static let undercut = "undercut"
    static let taper = "taper"
    static let release = "release"
    static let base = "base"
    static let counterpart = "counterpart"
    static let play = "play"
    static let tailWidth = "tailWidth"
    static let tailHeight = "tailHeight"
    static let angle = "angle"
    static let slide = "slide"
    static let bar = "bar"
    static let tailPlay = "tailPlay"
}

enum SnapFitGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genSnapFit
    static let title = "Schnapphaken"
    static let icon = "arrow.turn.right.down"
    static var explanation: String? {
        "Verbindungen ohne Schrauben: der Schnapphaken federt beim Einstecken und rastet hinter einer Kante ein – "
            + "dazu gibt es das passende Gegenstück. Der Schwalbenschwanz verbindet zwei Teile zum Zusammenschieben. "
            + "Das Info-Fenster zeigt, wie stark der Haken beim Einrasten gedehnt wird."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "snapfit.presets",
        valueKeys: [SnapFitKey.length, SnapFitKey.thickness, SnapFitKey.width, SnapFitKey.undercut, SnapFitKey.taper,
                    SnapFitKey.base, SnapFitKey.play, SnapFitKey.tailWidth, SnapFitKey.tailHeight, SnapFitKey.angle,
                    SnapFitKey.slide, SnapFitKey.bar, SnapFitKey.tailPlay],
        choiceKeys: [SnapFitKey.kind, SnapFitKey.release],
        flagKeys: [SnapFitKey.counterpart])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        let spec = SnapFitSpec()
        cmd.putNumber(SnapFitKey.length, spec.length)
        cmd.putNumber(SnapFitKey.thickness, spec.thickness)
        cmd.putNumber(SnapFitKey.width, spec.width)
        cmd.putNumber(SnapFitKey.undercut, spec.undercut)
        cmd.putNumber(SnapFitKey.taper, spec.taper)
        cmd.putNumber(SnapFitKey.base, spec.base)
        cmd.putNumber(SnapFitKey.play, spec.play)
        cmd.putNumber(SnapFitKey.tailWidth, spec.tailWidth)
        cmd.putNumber(SnapFitKey.tailHeight, spec.tailHeight)
        cmd.putNumber(SnapFitKey.angle, spec.angle)
        cmd.putNumber(SnapFitKey.slide, spec.slide)
        cmd.putNumber(SnapFitKey.bar, spec.bar)
        cmd.putNumber(SnapFitKey.tailPlay, 0.2)
        cmd.choices[SnapFitKey.kind] = spec.kind.rawValue
        cmd.choices[SnapFitKey.release] = spec.release.rawValue
        cmd.flags[SnapFitKey.counterpart] = true
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> SnapFitSpec {
        var spec = SnapFitSpec()
        spec.kind = SnapFitKind(rawValue: cmd.option(SnapFitKey.kind, default: "")) ?? .hook
        spec.length = cmd.number(SnapFitKey.length, default: spec.length)
        spec.thickness = cmd.number(SnapFitKey.thickness, default: spec.thickness)
        spec.width = cmd.number(SnapFitKey.width, default: spec.width)
        spec.undercut = cmd.number(SnapFitKey.undercut, default: spec.undercut)
        spec.taper = cmd.number(SnapFitKey.taper, default: spec.taper)
        spec.release = SnapFitRelease(rawValue: cmd.option(SnapFitKey.release, default: "")) ?? .releasable
        spec.base = cmd.number(SnapFitKey.base, default: spec.base)
        spec.counterpart = cmd.isOn(SnapFitKey.counterpart, default: true)
        spec.tailWidth = cmd.number(SnapFitKey.tailWidth, default: spec.tailWidth)
        spec.tailHeight = cmd.number(SnapFitKey.tailHeight, default: spec.tailHeight)
        spec.angle = cmd.number(SnapFitKey.angle, default: spec.angle)
        spec.slide = cmd.number(SnapFitKey.slide, default: spec.slide)
        spec.bar = cmd.number(SnapFitKey.bar, default: spec.bar)
        // Das Spiel hat je Art seinen eigenen Wert: 0,3 mm am Haken, 0,2 mm am Schwalbenschwanz
        spec.play = spec.kind == .hook ? cmd.number(SnapFitKey.play, default: 0.3) : cmd.number(SnapFitKey.tailPlay, default: 0.2)
        return spec
    }

    /// Halbe Ausdehnung in X für die Platzierung neben vorhandenen Körpern
    static func halfWidth(_ spec: SnapFitSpec) -> Double {
        switch spec.kind {
        case .hook:
            let side: Double = spec.thickness / 2 + spec.margin
            return spec.counterpart ? side + 8 + spec.windowSize.x + 10 : side
        case .dovetail:
            return spec.barWidth + 3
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
        let built = model.snapFitShapes(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        var parts: [GeneratorPart] = [GeneratorPart(shape: result.first, name: names(spec).0, cutColor: nil)]
        if let second = result.second {
            parts.append(GeneratorPart(shape: second, name: names(spec).1, cutColor: GeneratorColor.second))
        }
        model.showGenerator(parts, title: spec.kind.rawValue, cut: false, planeY: base.y)
        cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    /// Namen der beiden Körper
    static func names(_ spec: SnapFitSpec) -> (String, String) {
        switch spec.kind {
        case .hook: return ("Schnapphaken", "Schnapphaken Gegenstück")
        case .dovetail: return ("Schwalbenschwanz Zinken", "Schwalbenschwanz Nut")
        }
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: SnapFitSpec, _ result: SnapFitResult) -> [String] {
        var lines: [String] = []
        var volume: Double = result.first.volume
        if let second = result.second { volume += second.volume }
        switch spec.kind {
        case .hook:
            lines.append("Balken \(number(spec.length)) × \(number(spec.thickness)) × \(number(spec.width)) mm · Spitze \(number(spec.tip)) mm dick · Nase \(number(spec.undercut)) mm")
            lines.append("Dehnung beim Einrasten etwa \(number(spec.strain)) % · Kraft etwa \(number(spec.force(modulus: SpringMaterial.modulus), 0)) N (PLA)")
            let window: SIMD2<Double> = spec.windowSize
            lines.append("Gegenstück: Fenster \(number(window.x)) × \(number(window.y)) mm in einer \(number(spec.wallDepth)) mm starken Wand")
        case .dovetail:
            lines.append("Zinken oben \(number(spec.tailWidth)) mm, am Fuß \(number(spec.tailRoot)) mm, \(number(spec.tailHeight)) mm hoch · Führung \(number(spec.slide)) mm")
            lines.append("Hält quer mit \(number(spec.hold, 2)) mm je Seite · Luft beim Abheben etwa \(number(spec.lift, 2)) mm")
        }
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Haltbarkeit; nil = nichts zu sagen
    static func advice(_ spec: SnapFitSpec) -> String? {
        switch spec.kind {
        case .hook:
            if spec.strain > 2.5 {
                return "Der Haken wird beim Einrasten stark gedehnt (\(number(spec.strain)) %) und bricht in PLA leicht. Länger, dünner oder mit kleinerer Nase bauen."
            }
            if spec.strain > 1.4 {
                return "Für PLA ist das viel Dehnung (\(number(spec.strain)) %) – einmal einrasten geht, oft lösen nicht. PETG verträgt es besser."
            }
            if spec.release == .fixed {
                return "„Fest“ rastet mit gerader Kante ein und lässt sich nur lösen, wenn man die Nase von Hand zurückdrückt."
            }
            return "Der Haken liegt beim Drucken auf der Seite – so laufen die Schichten längs durch den Balken und er bricht nicht an der Wurzel."
        case .dovetail:
            if spec.lift > 0.6 {
                return "Bei kleinem Winkel hat die Verbindung viel Luft beim Abheben (\(number(spec.lift, 2)) mm). Mit 30° bis 45° sitzt sie strammer."
            }
            return "Beide Teile stehen beim Drucken auf der Stirnseite, die Flanken sind dann senkrechte Wände. Sitzt es zu stramm, das Spiel um 0,05 mm erhöhen."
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
        ws.model.message = "\(spec.kind.rawValue) angelegt."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(SnapFitRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        switch spec.kind {
        case .hook: return "Schnapphaken \(number(spec.length)) × \(number(spec.thickness)), Nase \(number(spec.undercut))"
        case .dovetail: return "Schwalbenschwanz \(number(spec.tailWidth)) × \(number(spec.tailHeight)), \(number(spec.angle, 0))°"
        }
    }
}

private struct SnapFitRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = SnapFitKey

    private static let kinds = SnapFitKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let releases = SnapFitRelease.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }

    private var kind: SnapFitKind {
        SnapFitKind(rawValue: cmd.option(Key.kind, default: "")) ?? .hook
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: SnapFitGenCommand.presets) { SnapFitGenCommand.presetName(cmd) }
            PaletteSection("Verbindung", collapsible: false) {
                CommandOptionRow(title: "Art", cmd: cmd, key: Key.kind, options: Self.kinds,
                                 fallback: SnapFitKind.hook.rawValue, workspace: ws)
            }
            PaletteSection("Maße", collapsible: false) {
                if kind == .hook {
                    hook
                } else {
                    dovetail
                }
            }
        }
    }

    @ViewBuilder private var hook: some View {
        CommandNumberRow(title: "Länge des Balkens", cmd: cmd, key: Key.length, fallback: 15, workspace: ws,
                         adjust: { min(max($0, 3), 200) })
        CommandNumberRow(title: "Dicke an der Wurzel", cmd: cmd, key: Key.thickness, fallback: 2, workspace: ws,
                         adjust: { min(max($0, 1), 10) })
        CommandNumberRow(title: "Breite", cmd: cmd, key: Key.width, fallback: 6, workspace: ws,
                         adjust: { min(max($0, 2), 100) })
        CommandNumberRow(title: "Nase (Hinterschnitt)", cmd: cmd, key: Key.undercut, fallback: 1, workspace: ws,
                         adjust: { min(max($0, 0.3), 15) })
        CommandNumberRow(title: "Dicke an der Spitze", cmd: cmd, key: Key.taper, fallback: 50, unit: "%", workspace: ws,
                         adjust: { min(max($0, 50), 100) })
        CommandOptionRow(title: "Rastkante", cmd: cmd, key: Key.release, options: Self.releases,
                         fallback: SnapFitRelease.releasable.rawValue, workspace: ws)
        CommandNumberRow(title: "Sockel", cmd: cmd, key: Key.base, fallback: 3, workspace: ws,
                         adjust: { min(max($0, 1.2), 30) })
        CommandFlagRow(title: "Gegenstück dazu", cmd: cmd, key: Key.counterpart, fallback: true, workspace: ws)
        GeneratorSizeRow(title: "Spiel", cmd: cmd, key: Key.play, fallback: 0.3, range: 0.1...1, step: 0.05, workspace: ws)
    }

    @ViewBuilder private var dovetail: some View {
        CommandNumberRow(title: "Zinken oben", cmd: cmd, key: Key.tailWidth, fallback: 10, workspace: ws,
                         adjust: { min(max($0, 3), 200) })
        CommandNumberRow(title: "Höhe des Zinkens", cmd: cmd, key: Key.tailHeight, fallback: 4, workspace: ws,
                         adjust: { min(max($0, 2), 30) })
        CommandNumberRow(title: "Flankenwinkel", cmd: cmd, key: Key.angle, fallback: 30, unit: "°", workspace: ws,
                         adjust: { min(max($0, 5), 45) })
        CommandNumberRow(title: "Länge der Führung", cmd: cmd, key: Key.slide, fallback: 20, workspace: ws,
                         adjust: { min(max($0, 3), 400) })
        CommandNumberRow(title: "Leiste", cmd: cmd, key: Key.bar, fallback: 3, workspace: ws,
                         adjust: { min(max($0, 1.2), 30) })
        GeneratorSizeRow(title: "Spiel", cmd: cmd, key: Key.tailPlay, fallback: 0.2, range: 0.05...1, step: 0.05, workspace: ws)
    }
}
