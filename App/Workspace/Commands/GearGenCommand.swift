import SwiftUI
import simd

// Build 196 (Kai: Generatoren „alle bitte nacheinander abarbeiten“ – hier das Zahnrad): Stirnräder mit
// Evolventenverzahnung, einzeln, als Paar im Eingriff oder mit Zahnstange (GearGenerator.swift).
//
// Links das Info-Fenster mit Übersetzung, Achsabstand, Durchmessern und Material. OK legt die Räder als Körper an.

enum GearKey {
    static let mode = "mode"
    static let module = "module"
    static let teeth = "teeth"
    static let teeth2 = "teeth2"
    static let pressure = "pressure"
    static let width = "width"
    static let backlash = "backlash"
    static let bore = "bore"
    static let boreSize = "boreSize"
    static let boreSize2 = "boreSize2"
    static let hub = "hub"
    static let rackTeeth = "rackTeeth"
    static let rackBack = "rackBack"
    static let place = "place"
}

enum GearGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genGear
    static let title = "Zahnrad-Generator"
    static let icon = "gearshape"
    static var explanation: String? {
        "Stirnräder mit echter Evolventenverzahnung: Modul und Zähnezahl eingeben, als einzelnes Rad, als Paar im "
            + "Eingriff oder mit Zahnstange. Räder greifen ineinander, wenn Modul und Eingriffswinkel gleich sind. Der "
            + "Modul ist der Teilkreis-Ø geteilt durch die Zähnezahl – für den 3D-Druck sind 1,5 bis 2 üblich. Das "
            + "Flankenspiel macht jeden Zahn etwas schmaler, damit gedruckte Räder nicht klemmen."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "gear.presets",
        valueKeys: [GearKey.module, GearKey.teeth, GearKey.teeth2, GearKey.width, GearKey.boreSize, GearKey.boreSize2,
                    GearKey.hub, GearKey.rackTeeth, GearKey.rackBack],
        choiceKeys: [GearKey.mode, GearKey.pressure, GearKey.backlash, GearKey.bore],
        flagKeys: [])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(GearKey.module, 1.5)
        cmd.putNumber(GearKey.teeth, 20)
        cmd.putNumber(GearKey.teeth2, 40)
        cmd.putNumber(GearKey.width, 8)
        cmd.putNumber(GearKey.boreSize, 5)
        cmd.putNumber(GearKey.boreSize2, 5)
        cmd.putNumber(GearKey.hub, 0)
        cmd.putNumber(GearKey.rackTeeth, 12)
        cmd.putNumber(GearKey.rackBack, 6)
        cmd.choices[GearKey.mode] = GearMode.pair.rawValue
        cmd.choices[GearKey.pressure] = "20"
        cmd.choices[GearKey.backlash] = "0.15"
        cmd.choices[GearKey.bore] = GearBore.round.rawValue
        cmd.choices[GearKey.place] = "meshed"
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> GearSpec {
        var spec = GearSpec()
        spec.mode = GearMode(rawValue: cmd.option(GearKey.mode, default: "")) ?? .pair
        spec.module = cmd.number(GearKey.module, default: 1.5)
        spec.teeth = Int(cmd.number(GearKey.teeth, default: 20).rounded())
        spec.teeth2 = Int(cmd.number(GearKey.teeth2, default: 40).rounded())
        spec.pressure = Double(cmd.option(GearKey.pressure, default: "20")) ?? 20
        spec.width = cmd.number(GearKey.width, default: 8)
        spec.backlash = Double(cmd.option(GearKey.backlash, default: "0.15")) ?? 0.15
        spec.bore = GearBore(rawValue: cmd.option(GearKey.bore, default: "")) ?? .round
        spec.boreSize = cmd.number(GearKey.boreSize, default: 5)
        spec.boreSize2 = cmd.number(GearKey.boreSize2, default: 5)
        spec.hub = cmd.number(GearKey.hub, default: 0)
        spec.rackTeeth = Int(cmd.number(GearKey.rackTeeth, default: 12).rounded())
        spec.rackBack = cmd.number(GearKey.rackBack, default: 6)
        spec.meshed = cmd.option(GearKey.place, default: "meshed") == "meshed"
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: GearSpec) -> SIMD3<Double> {
        // Halbe Breite von Rad 1: Kopfkreis, grob aus Modul und Zähnezahl
        GeneratorPlacement.origin(cmd, halfWidth: spec.module * (Double(spec.teeth) / 2 + 2))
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
        let started = Date()
        let built = model.gearShapes(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        let solved = Date()
        var parts: [GeneratorPart] = [GeneratorPart(shape: result.first, name: gearName(spec.module, spec.teeth), cutColor: nil)]
        if let second = result.second {
            parts.append(GeneratorPart(shape: second, name: gearName(spec.module, spec.teeth2), cutColor: nil))
        }
        if let rack = result.rack {
            parts.append(GeneratorPart(shape: rack, name: "Zahnstange m\(number(spec.module, 2))", cutColor: nil))
        }
        model.showGenerator(parts, title: spec.mode == .single ? "Zahnrad" : spec.mode.rawValue, cut: false, planeY: base.y)
        let shown = Date()
        var lines: [String] = infoLines(spec, result)
        let solving: Double = solved.timeIntervalSince(started)
        let drawing: Double = shown.timeIntervalSince(solved)
        if solving + drawing > 0.4 {
            lines.append("Rechenzeit: Körper \(number(solving)) s · Anzeige \(number(drawing)) s")
        }
        cmd.choices[GeneratorKey.blocks] = blocks(spec)
        cmd.choices[GeneratorKey.info] = lines.joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec, result)
        return nil
    }

    private static func gearName(_ module: Double, _ teeth: Int) -> String {
        "Zahnrad z\(teeth) m\(number(module, 2))"
    }

    private static func blocks(_ spec: GearSpec) -> String {
        switch spec.mode {
        case .single:
            return "Ein Rad\tPasst zu jedem Rad mit gleichem Modul und Eingriffswinkel."
        case .pair:
            return "Radpaar\tZwei Räder im richtigen Achsabstand. Das kleine dreht schneller, das große hat mehr Kraft."
        case .rack:
            return "Rad + Zahnstange\tMacht aus der Drehung des Rads eine gerade Bewegung der Stange – und umgekehrt."
        }
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    private static func diameters(_ profile: GearProfile, _ label: String) -> String {
        "\(label): Teilkreis Ø \(number(2 * profile.pitch, 2)) · Kopfkreis Ø \(number(2 * profile.tip, 2)) mm"
    }

    static func infoLines(_ spec: GearSpec, _ result: GearResult) -> [String] {
        var lines: [String] = []
        let first: GearProfile = result.firstProfile
        if let second = result.secondProfile {
            let ratio: Double = Double(second.teeth) / Double(first.teeth)
            lines.append("Übersetzung \(first.teeth) : \(second.teeth) = 1 : \(number(ratio, 2))")
            lines.append("Achsabstand \(number(result.distance, 2)) mm")
            lines.append(diameters(first, "Rad 1"))
            lines.append(diameters(second, "Rad 2"))
        } else {
            lines.append(diameters(first, "Rad"))
        }
        if spec.mode == .rack {
            let travel: Double = Double.pi * spec.module * Double(first.teeth)
            let length: Double = Double.pi * spec.module * Double(spec.rackTeeth)
            lines.append("Zahnstange \(number(length)) mm lang · \(number(travel)) mm Weg je Umdrehung")
        }
        var shifted: [String] = []
        if first.shift > 0.001 { shifted.append("Rad 1 +\(number(first.shift * spec.module, 2)) mm") }
        if let second = result.secondProfile, second.shift > 0.001 {
            shifted.append("Rad 2 +\(number(second.shift * spec.module, 2)) mm")
        }
        if !shifted.isEmpty {
            lines.append("Profil verschoben (wenige Zähne): \(shifted.joined(separator: ", "))")
        }
        var volume: Double = result.first.volume + (result.second?.volume ?? 0)
        volume += result.rack?.volume ?? 0
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: GearSpec, _ result: GearResult) -> String? {
        if spec.module < 1 {
            return "Unter Modul 1 werden die Zähne für eine 0,4er Düse sehr fein – ab 1,5 drucken sie sauber."
        }
        let fewest: Int = min(spec.teeth, result.secondProfile?.teeth ?? spec.teeth)
        if fewest < 10 {
            return "Unter 10 Zähnen läuft ein Rad unruhig, die Zähne sind am Kopf gekürzt. Ab 12 Zähnen läuft es rund."
        }
        if spec.backlash < 0.05 {
            return "Ohne Flankenspiel klemmen gedruckte Räder meist – 0,1 bis 0,2 mm sind üblich."
        }
        if spec.bore != .none {
            return "Die Bohrung ist genau so groß wie angegeben. Für eine Welle, die sich leicht stecken lässt, 0,2 mm "
                + "zugeben."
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
        ws.model.commitPreview()
        switch spec.mode {
        case .single:
            ws.model.message = "Zahnrad angelegt – es liegt flach und druckt ohne Stützen."
        case .pair:
            ws.model.message = spec.meshed ? "Radpaar angelegt – beide Räder stehen im Eingriff."
                                           : "Radpaar angelegt – beide Räder liegen nebeneinander."
        case .rack:
            ws.model.message = "Zahnrad und Zahnstange angelegt."
        }
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(GearRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        switch spec.mode {
        case .single: return "Zahnrad m\(number(spec.module, 2)), \(spec.teeth) Zähne"
        case .pair: return "Radpaar m\(number(spec.module, 2)), \(spec.teeth) : \(spec.teeth2)"
        case .rack: return "Zahnstange m\(number(spec.module, 2)), Rad \(spec.teeth) Zähne"
        }
    }
}

private struct GearRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = GearKey

    private static let modes = GearMode.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let bores = GearBore.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let pressures = [CommandChoice(id: "14.5", title: "14,5°"), CommandChoice(id: "20", title: "20°"),
                                    CommandChoice(id: "25", title: "25°")]
    private static let backlashes = [("0", "0"), ("0.1", "0,1"), ("0.15", "0,15"), ("0.2", "0,2"), ("0.3", "0,3")]
        .map { CommandChoice(id: $0.0, title: $0.1) }
    private static let places = [CommandChoice(id: "meshed", title: "Im Eingriff"), CommandChoice(id: "apart", title: "Nebeneinander")]

    private var mode: GearMode {
        GearMode(rawValue: cmd.option(Key.mode, default: "")) ?? .pair
    }

    private var bore: GearBore {
        GearBore(rawValue: cmd.option(Key.bore, default: "")) ?? .round
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: GearGenCommand.presets) { GearGenCommand.presetName(cmd) }
            PaletteSection("Verzahnung", collapsible: false) { toothing }
            PaletteSection("Bohrung und Nabe", collapsible: false) { boreRows }
            if mode != .single {
                PaletteSection("Anzeige", collapsible: false) {
                    CommandOptionRow(title: "Lage", cmd: cmd, key: Key.place, options: Self.places, fallback: "meshed",
                                     workspace: ws)
                }
            }
        }
    }

    private static func whole(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value.rounded(), low), high)
    }

    @ViewBuilder private var toothing: some View {
        CommandOptionRow(title: "Art", cmd: cmd, key: Key.mode, options: Self.modes, fallback: GearMode.pair.rawValue,
                         workspace: ws)
        CommandNumberRow(title: "Modul", cmd: cmd, key: Key.module, fallback: 1.5, unit: "", workspace: ws,
                         adjust: { min(max($0, 0.3), 20) })
        CommandNumberRow(title: mode == .pair ? "Zähne Rad 1" : "Zähne", cmd: cmd, key: Key.teeth, fallback: 20, unit: "",
                         workspace: ws, adjust: { Self.whole($0, 6, 300) })
        if mode == .pair {
            CommandNumberRow(title: "Zähne Rad 2", cmd: cmd, key: Key.teeth2, fallback: 40, unit: "", workspace: ws,
                             adjust: { Self.whole($0, 6, 300) })
        }
        if mode == .rack {
            CommandNumberRow(title: "Zähne der Zahnstange", cmd: cmd, key: Key.rackTeeth, fallback: 12, unit: "",
                             workspace: ws, adjust: { Self.whole($0, 2, 200) })
            CommandNumberRow(title: "Rücken der Zahnstange", cmd: cmd, key: Key.rackBack, fallback: 6, workspace: ws,
                             adjust: { min(max($0, 1), 100) })
        }
        CommandNumberRow(title: "Breite", cmd: cmd, key: Key.width, fallback: 8, workspace: ws,
                         adjust: { min(max($0, 1), 200) })
        CommandOptionRow(title: "Eingriffswinkel", cmd: cmd, key: Key.pressure, options: Self.pressures, fallback: "20",
                         workspace: ws)
        CommandOptionRow(title: "Flankenspiel je Rad (mm)", cmd: cmd, key: Key.backlash, options: Self.backlashes,
                         fallback: "0.15", workspace: ws)
    }

    @ViewBuilder private var boreRows: some View {
        CommandOptionRow(title: "Bohrung", cmd: cmd, key: Key.bore, options: Self.bores, fallback: GearBore.round.rawValue,
                         workspace: ws)
        if bore != .none {
            CommandNumberRow(title: boreTitle(mode == .pair ? " Rad 1" : ""), cmd: cmd, key: Key.boreSize, fallback: 5,
                             workspace: ws, adjust: { min(max($0, 1), 200) })
            if mode == .pair {
                CommandNumberRow(title: boreTitle(" Rad 2"), cmd: cmd, key: Key.boreSize2, fallback: 5, workspace: ws,
                                 adjust: { min(max($0, 1), 200) })
            }
        }
        CommandNumberRow(title: "Nabe: Höhe über dem Rad", cmd: cmd, key: Key.hub, fallback: 0, workspace: ws,
                         adjust: { min(max($0, 0), 100) })
    }

    private func boreTitle(_ suffix: String) -> String {
        (bore == .hex ? "Schlüsselweite" : "Bohrung Ø") + suffix
    }
}
