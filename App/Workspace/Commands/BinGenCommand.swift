import SwiftUI
import simd

// Build 192 (Kai: „Schraubendosen … dafür möchte ich auch so eine Art Generator haben“): Stapelkasten.
//
// Maße im Eigenschaften-Fenster, die Vorschau ist das echte Modell (BinGenerator.swift). Links das Info-Fenster mit
// Fachgröße, Inhalt, Stapelmaß, Schild, Material und Gewicht. OK legt den Kasten an, dazu Schild und Einlage als
// eigene Körper.

enum BinKey {
    static let width = "width"
    static let depth = "depth"
    static let height = "height"
    static let wall = "wall"
    static let floor = "floor"
    static let radius = "radius"
    static let lip = "lip"
    static let slope = "slope"
    static let cells = "cells"
    static let tabs = "tabs"
    static let clearance = "clearance"
    static let label = "label"
    static let labelText = "labelText"
    static let labelEngraved = "labelEngraved"
    static let liner = "liner"
    static let parts = "parts"
    static let stack = "stack"
    static let texture = "texture"
    static let chamfered = "chamfered"
}

enum BinGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genBin
    static let title = "Stapelkasten"
    static let icon = "tray.2"
    static var explanation: String? {
        "Vorn offener Kasten für Schrauben und Kleinteile. Breite, Tiefe und Höhe eingeben, dazu die Höhe der "
            + "Frontlippe und die Neigung der Öffnung. Mit Stapelnasen lassen sich Kästen gleicher Breite stapeln – auch "
            + "mit verschiedener Tiefe, sie stehen dann hinten bündig. Der Etikettenhalter nimmt ein Schild auf, das als "
            + "eigener Körper daneben liegt. Alles druckt ohne Stützen."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "bin.presets",
        valueKeys: [BinKey.width, BinKey.depth, BinKey.height, BinKey.wall, BinKey.floor, BinKey.radius, BinKey.lip,
                    BinKey.slope, BinKey.cells],
        choiceKeys: [BinKey.clearance, BinKey.texture, BinKey.labelText],
        flagKeys: [BinKey.tabs, BinKey.label, BinKey.liner, BinKey.chamfered, BinKey.labelEngraved])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(BinKey.width, 100)
        cmd.putNumber(BinKey.depth, 160)
        cmd.putNumber(BinKey.height, 75)
        cmd.putNumber(BinKey.wall, 3)
        cmd.flags[BinKey.chamfered] = false
        cmd.putNumber(BinKey.floor, 1.6)
        cmd.putNumber(BinKey.radius, 3)
        cmd.putNumber(BinKey.lip, 28)
        cmd.putNumber(BinKey.slope, 55)
        cmd.putNumber(BinKey.cells, 1)
        cmd.choices[BinKey.clearance] = "0.3"
        cmd.choices[BinKey.parts] = "beside"
        cmd.choices[GeneratorKey.view] = "full"
        cmd.flags[BinKey.tabs] = true
        cmd.choices[BinKey.texture] = BinTexture.plain.rawValue
        cmd.flags[BinKey.label] = true
        cmd.flags[BinKey.liner] = false
        cmd.flags[BinKey.stack] = false
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> BinSpec {
        var spec = BinSpec()
        spec.width = cmd.number(BinKey.width, default: 100)
        spec.depth = cmd.number(BinKey.depth, default: 160)
        spec.height = cmd.number(BinKey.height, default: 75)
        spec.wall = cmd.number(BinKey.wall, default: 3)
        spec.chamferedCorners = cmd.isOn(BinKey.chamfered, default: false)
        spec.floor = cmd.number(BinKey.floor, default: 1.6)
        spec.radius = cmd.number(BinKey.radius, default: 3)
        spec.lip = cmd.number(BinKey.lip, default: 28)
        spec.slope = cmd.number(BinKey.slope, default: 55)
        spec.cells = min(max(Int(cmd.number(BinKey.cells, default: 1).rounded()), 1), 4)
        spec.tabs = cmd.isOn(BinKey.tabs, default: true)
        spec.texture = BinTexture(rawValue: cmd.option(BinKey.texture, default: "")) ?? .plain
        spec.clearance = Double(cmd.option(BinKey.clearance, default: "0.3")) ?? 0.3
        spec.label = cmd.isOn(BinKey.label, default: true)
        spec.labelText = cmd.option(BinKey.labelText, default: "")
        spec.labelEngraved = cmd.isOn(BinKey.labelEngraved, default: false)
        spec.liner = cmd.isOn(BinKey.liner, default: false)
        spec.seated = cmd.option(BinKey.parts, default: "beside") == "seated"
        spec.stacked = spec.tabs && cmd.isOn(BinKey.stack, default: false)
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: BinSpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.depth / 2)
    }

    /// Schnittebene der Schnittansicht: mitten durch ein Fach (bei gerader Fachzahl läge sie sonst in einer Trennwand)
    static func cutPlane(_ spec: BinSpec, base: SIMD3<Double>) -> Double {
        guard spec.cells % 2 == 0 else { return base.y }
        return base.y + (spec.cellWidth + BinSpec.divider) / 2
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
        let built = model.binShapes(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        show(result, spec: spec, base: base, cut: GeneratorPlacement.showsCut(cmd), model: model)
        var blocks: [String] = ["Stapelkasten\tVorn offener Kasten für Kleinteile. Durch die schräge Öffnung greift man "
            + "hinein, auch wenn ein Kasten darüber steht."]
        if spec.tabs {
            blocks.append("Stapeln\tNasen oben auf dem Rand greifen in Kerben unten im nächsten Kasten. Gleiche Breite "
                + "genügt – verschieden tiefe Kästen stehen hinten bündig.")
        }
        cmd.choices[GeneratorKey.blocks] = blocks.joined(separator: "\n")
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    private static func show(_ result: BinResult, spec: BinSpec, base: SIMD3<Double>, cut: Bool, model: ModelStore) {
        var parts: [GeneratorPart] = [GeneratorPart(shape: result.body, name: "Stapelkasten", cutColor: nil)]
        if let label = result.label {
            parts.append(GeneratorPart(shape: label, name: "Schild", cutColor: GeneratorColor.second))
        }
        if let letters = result.labelLetters {
            parts.append(GeneratorPart(shape: letters, name: "Schild Schrift", cutColor: GeneratorColor.third))
        }
        for (index, liner) in result.liners.enumerated() {
            let name: String = result.liners.count > 1 ? "Einlage \(index + 1)" : "Einlage"
            parts.append(GeneratorPart(shape: liner, name: name, cutColor: GeneratorColor.third))
        }
        if let upper = result.upper {
            parts.append(GeneratorPart(shape: upper, name: "Stapelkasten oben", cutColor: GeneratorColor.second))
        }
        model.showGenerator(parts, title: "Stapelkasten", cut: cut, planeY: cutPlane(spec, base: base))
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: BinSpec, _ result: BinResult) -> [String] {
        var lines: [String] = []
        lines.append("Außen \(number(spec.depth)) tief × \(number(spec.width)) breit × \(number(spec.height)) hoch")
        if spec.cells > 1 {
            lines.append("\(spec.cells) Fächer je \(number(spec.innerLength)) × \(number(spec.cellWidth)) mm")
        } else {
            lines.append("Innen \(number(spec.innerLength)) × \(number(spec.cellWidth)) mm")
        }
        lines.append("Inhalt bis zur Frontlippe \(GeneratorText.content(spec.volume))")
        lines.append("Öffnung vorn \(number(spec.height - spec.lip)) mm hoch, gerader Rand \(number(spec.flat)) mm")
        if spec.tabs {
            let count: Int = 2 * spec.sideTabs.count + spec.backTabs.count
            lines.append("Stapeln: \(count) Nasen, \(number(spec.tabThickness)) mm stark · je Kasten \(number(spec.height)) mm")
        }
        if spec.label {
            let thickness: String = number(BinSpec.labelThickness)
            lines.append("Schild \(number(spec.labelWidth)) × \(number(spec.labelHeight)) × \(thickness) mm")
            if result.labelCap > 0 {
                let kind: String = spec.labelEngraved ? "vertieft" : "erhaben"
                lines.append("Schrift \(number(result.labelCap)) mm hoch, \(kind)")
            }
        }
        var volume: Double = result.body.volume + (result.label?.volume ?? 0) + (result.labelLetters?.volume ?? 0)
        for liner in result.liners { volume += liner.volume }
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: BinSpec) -> String? {
        if spec.stacked {
            return "Der zweite Kasten ist nur Vorschau. Mit OK entsteht ein Kasten – für einen Stapel mehrmals drucken."
        }
        if spec.wall < 1.6 {
            return "Unter 1,6 mm Wand sind es mit der 0,4er Düse weniger als vier Bahnen – der Kasten wird weich."
        }
        if spec.tabs, spec.tabThickness < 0.9 {
            return "Die Stapelnasen sind nur \(number(spec.tabThickness, 2)) mm stark, weil ihre Taschen ganz in der Wand liegen. Ab 3 mm Wand werden sie stabiler."
        }
        if spec.tabs, spec.sideTabs.count < 2, spec.depth >= 140 {
            return "Auf dem geraden Rand hat je Seite nur eine Nase Platz. Mit steilerer Neigung werden es zwei."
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
        // Schnittansicht und Stapel-Vorschau sind nur Anzeige: angelegt werden die ganzen Körper eines Kastens
        if GeneratorPlacement.showsCut(cmd) || spec.stacked {
            var plain = spec
            plain.stacked = false
            let base: SIMD3<Double> = origin(cmd, spec: plain)
            if let result = ws.model.binShapes(plain, at: base).result {
                show(result, spec: plain, base: base, cut: false, model: ws.model)
            }
        }
        ws.model.commitPreview()
        var extras: [String] = []
        if spec.label { extras.append("Schild") }
        if spec.liner { extras.append("Einlage") }
        if extras.isEmpty {
            ws.model.message = "Stapelkasten angelegt."
        } else {
            ws.model.message = "Stapelkasten angelegt, dazu als eigene Körper: \(extras.joined(separator: " und "))."
        }
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(BinRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        let size: String = "\(number(spec.width)) × \(number(spec.depth)) × \(number(spec.height))"
        let compartments: String = spec.cells > 1 ? ", \(spec.cells) Fächer" : ""
        return "Stapelkasten \(size)\(compartments)"
    }
}

private struct BinRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = BinKey

    private static let clearances = [("0.2", "0,2"), ("0.3", "0,3"), ("0.4", "0,4"), ("0.5", "0,5")]
        .map { CommandChoice(id: $0.0, title: $0.1) }
    private static let places = [CommandChoice(id: "beside", title: "Daneben"), CommandChoice(id: "seated", title: "Eingesetzt")]
    private static let textures = BinTexture.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }

    private var hasTabs: Bool { cmd.isOn(Key.tabs, default: true) }
    private var hasParts: Bool { cmd.isOn(Key.label, default: true) || cmd.isOn(Key.liner, default: false) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: BinGenCommand.presets) { BinGenCommand.presetName(cmd) }
            PaletteSection("Kasten", collapsible: false) { box }
            PaletteSection("Öffnung und Fächer", collapsible: false) { opening }
            PaletteSection("Stapeln und Schild", collapsible: false) { extras }
            PaletteSection("Wände außen", collapsible: false) {
                CommandOptionRow(title: "Struktur", cmd: cmd, key: BinKey.texture, options: Self.textures,
                                 fallback: BinTexture.plain.rawValue, workspace: ws)
            }
            PaletteSection("Anzeige", collapsible: false) { display }
            if hasParts, cmd.option(Key.parts, default: "beside") == "seated" {
                PaletteHint(text: "Zum Drucken „Daneben“ wählen: dort liegen Schild und Einlage flach auf dem Druckbett.")
            }
        }
    }

    @ViewBuilder private var box: some View {
        GeneratorSizeRow(title: "Breite", cmd: cmd, key: Key.width, fallback: 100, range: 40...300, step: 1, workspace: ws)
        GeneratorSizeRow(title: "Tiefe", cmd: cmd, key: Key.depth, fallback: 160, range: 60...400, step: 1, workspace: ws)
        GeneratorSizeRow(title: "Höhe", cmd: cmd, key: Key.height, fallback: 75, range: 25...250, step: 1, workspace: ws)
        CommandFlagRow(title: "Ecken gefast statt rund", cmd: cmd, key: Key.chamfered, fallback: false, workspace: ws)
        CommandNumberRow(title: "Wand", cmd: cmd, key: Key.wall, fallback: 3, workspace: ws,
                         adjust: { min(max($0, 1.2), 6) })
        CommandNumberRow(title: "Boden", cmd: cmd, key: Key.floor, fallback: 1.6, workspace: ws,
                         adjust: { min(max($0, 0.8), 6) })
        CommandNumberRow(title: "Eckenradius", cmd: cmd, key: Key.radius, fallback: 3, workspace: ws,
                         adjust: { min(max($0, 0), 40) })
    }

    @ViewBuilder private var opening: some View {
        GeneratorSizeRow(title: "Frontlippe", cmd: cmd, key: Key.lip, fallback: 28, range: 8...200, step: 1, workspace: ws)
        CommandNumberRow(title: "Neigung", cmd: cmd, key: Key.slope, fallback: 55, unit: "°", workspace: ws,
                         adjust: { min(max($0, 30), 85) })
        CommandCountRow(title: "Fächer nebeneinander", cmd: cmd, key: Key.cells, fallback: 1, range: 1...4, workspace: ws)
    }

    @ViewBuilder private var extras: some View {
        CommandFlagRow(title: "Stapelnasen", cmd: cmd, key: Key.tabs, fallback: true, workspace: ws)
        if hasTabs {
            CommandOptionRow(title: "Spiel je Seite (mm)", cmd: cmd, key: Key.clearance, options: Self.clearances,
                             fallback: "0.3", workspace: ws)
        }
        CommandFlagRow(title: "Etikettenhalter mit Schild", cmd: cmd, key: Key.label, fallback: true, workspace: ws)
        if cmd.isOn(Key.label, default: true) {
            SignTextRow(title: "Text auf dem Schild", cmd: cmd, key: Key.labelText, workspace: ws)
            CommandFlagRow(title: "Text vertieft statt erhaben", cmd: cmd, key: Key.labelEngraved, fallback: false, workspace: ws)
        }
        CommandFlagRow(title: "Lose Einlage für den Boden", cmd: cmd, key: Key.liner, workspace: ws)
    }

    @ViewBuilder private var display: some View {
        if hasParts {
            CommandOptionRow(title: "Schild und Einlage", cmd: cmd, key: Key.parts, options: Self.places,
                             fallback: "beside", workspace: ws)
        }
        if hasTabs {
            CommandFlagRow(title: "Zweiten Kasten gestapelt zeigen", cmd: cmd, key: Key.stack, workspace: ws)
        }
        GeneratorViewRow(cmd: cmd, workspace: ws)
    }
}
