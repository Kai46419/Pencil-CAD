import SwiftUI
import simd

// Build 194 (Kai: „Ich möchte auch einen Mustergenerator haben … Wabengitter … aus Dreiecken oder allen möglichen
// Formen“): Mustergenerator, erster Teil – neue Platte mit Rahmen (Rechteck oder Kreis) und Muster.
//
// Maße im Eigenschaften-Fenster, die Vorschau ist das echte Modell (GrilleGenerator.swift). Links das Info-Fenster
// mit Zahl der Öffnungen, offener Fläche, Material und Gewicht. OK legt die Platte als einen Körper an.
//
// Build 195, zweiter Teil (Kai: „ich habe jetzt einen viereckigen Rahmen und ich möchte das da reinmachen … vielleicht
// auch ein Kreis“ und „ich möchte die auch schneiden können“): Ziel „Form oder Fläche“. Eine geschlossene
// Skizzenform wird zur Gitterplatte; in eine ebene Fläche eines Körpers wird das Muster hineingeschnitten.

enum GrilleKey {
    static let frame = "frame"
    static let length = "length"
    static let width = "width"
    static let corner = "corner"
    static let diameter = "diameter"
    static let thickness = "thickness"
    static let border = "border"
    static let kind = "kind"
    static let opening = "opening"
    static let web = "web"
    static let stretch = "stretch"
    static let angle = "angle"
    static let rounding = "rounding"
    static let edge = "edge"
    /// Build 195: Ziel („plate“ = neue Platte, „shape“ = Form oder Fläche), Schnitt durch den ganzen Körper, Tiefe
    static let target = "target"
    static let through = "through"
    /// Build 223: Vorschau in einer Skizzenform als „lines“ (nur Umrisse, schnell) oder „solid“ (Körper)
    static let preview = "preview"
    static let depth = "depth"
    /// Auswahlfeld für die Form bzw. Fläche
    static let shape = "shape"
}

enum GrilleGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genGrille
    static let title = "Mustergenerator"
    static let icon = "circle.hexagongrid"
    static var explanation: String? {
        "Gitterplatte mit Rahmen: Form und Maße der Platte eingeben, Muster wählen (Wabe, Raute, Dreieck, Quadrat, "
            + "Ziegel, Rundloch, Langloch, Lamellen), dazu die Größe der Öffnungen und die Breite der Stege. Die Stege "
            + "sind überall gleich breit, auch bei gestreckten oder gedrehten Mustern. Am Rand bleiben nur ganze "
            + "Öffnungen – oder sie werden am Rahmen angeschnitten."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "grille.presets",
        valueKeys: [GrilleKey.length, GrilleKey.width, GrilleKey.corner, GrilleKey.diameter, GrilleKey.thickness,
                    GrilleKey.border, GrilleKey.opening, GrilleKey.web, GrilleKey.stretch, GrilleKey.angle,
                    GrilleKey.rounding],
        choiceKeys: [GrilleKey.frame, GrilleKey.kind, GrilleKey.edge],
        flagKeys: [])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.choices[GrilleKey.preview] = "lines"
        ws.model.patternLines = []
        cmd.putNumber(GrilleKey.length, 120)
        cmd.putNumber(GrilleKey.width, 80)
        cmd.putNumber(GrilleKey.corner, 4)
        cmd.putNumber(GrilleKey.diameter, 100)
        cmd.putNumber(GrilleKey.thickness, 2)
        cmd.putNumber(GrilleKey.border, 6)
        cmd.putNumber(GrilleKey.opening, 8)
        cmd.putNumber(GrilleKey.web, 1.6)
        cmd.putNumber(GrilleKey.stretch, 1)
        cmd.putNumber(GrilleKey.angle, 0)
        cmd.putNumber(GrilleKey.rounding, 0)
        cmd.choices[GrilleKey.frame] = GrilleFrame.rectangle.rawValue
        cmd.choices[GrilleKey.kind] = GrilleKind.honeycomb.rawValue
        // Build 215 (Kai: „Das Muster muss bis zum Rand gehen“): Öffnungen am Rahmen anschneiden ist die Vorgabe
        cmd.choices[GrilleKey.edge] = "clipped"
        cmd.choices[GrilleKey.target] = "plate"
        cmd.putNumber(GrilleKey.depth, 2)
        cmd.flags[GrilleKey.through] = true
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> GrilleSpec {
        var spec = GrilleSpec()
        spec.frame = GrilleFrame(rawValue: cmd.option(GrilleKey.frame, default: "")) ?? .rectangle
        spec.length = cmd.number(GrilleKey.length, default: 120)
        spec.width = cmd.number(GrilleKey.width, default: 80)
        spec.corner = cmd.number(GrilleKey.corner, default: 4)
        spec.diameter = cmd.number(GrilleKey.diameter, default: 100)
        spec.thickness = cmd.number(GrilleKey.thickness, default: 2)
        spec.border = cmd.number(GrilleKey.border, default: 6)
        spec.kind = GrilleKind(rawValue: cmd.option(GrilleKey.kind, default: "")) ?? .honeycomb
        spec.opening = cmd.number(GrilleKey.opening, default: 8)
        spec.web = cmd.number(GrilleKey.web, default: 1.6)
        spec.stretch = cmd.number(GrilleKey.stretch, default: 1)
        spec.angle = cmd.number(GrilleKey.angle, default: 0)
        spec.rounding = cmd.number(GrilleKey.rounding, default: 0)
        spec.clipped = cmd.option(GrilleKey.edge, default: "whole") == "clipped"
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: GrilleSpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.size.x / 2)
    }

    /// Liegt das Muster in einer vorhandenen Form oder Fläche (statt in einer neuen Platte)?
    static func usesShape(_ cmd: ModelCommand) -> Bool {
        cmd.option(GrilleKey.target, default: "plate") == "shape"
    }

    /// Auswahlfeld passend zum Ziel ein- oder ausbauen
    static func setTarget(_ cmd: ModelCommand, shape: Bool) {
        if shape {
            cmd.inputs = [PickInput(id: GrilleKey.shape, title: "Form oder Fläche", accepts: [.regions, .planarFaces],
                                    multiple: false,
                                    hint: "Geschlossene Skizzenform oder ebene Fläche eines Körpers antippen",
                                    isOptional: true)]
            cmd.activeInput = 0
        } else {
            cmd.inputs = []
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
        if usesShape(cmd) { return computeShape(cmd, spec: spec, model: model) }
        model.patternLines = []
        let base: SIMD3<Double> = origin(cmd, spec: spec)
        let started = Date()
        let built = model.grilleShape(spec, at: base)
        guard let plate = built.shape, let layout = built.layout else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        let solved = Date()
        let name: String = "Gitter \(spec.kind.rawValue)"
        model.showGenerator([GeneratorPart(shape: plate, name: name, cutColor: nil)], title: name, cut: false, planeY: base.y)
        let shown = Date()
        var lines: [String] = infoLines(spec, layout: layout, volume: plate.volume)
        let solving: Double = solved.timeIntervalSince(started)
        let drawing: Double = shown.timeIntervalSince(solved)
        if solving + drawing > 0.4 {
            lines.append("Rechenzeit: Körper \(number(solving)) s · Anzeige \(number(drawing)) s")
        }
        cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
        cmd.choices[GeneratorKey.info] = lines.joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec, layout: layout)
        return nil
    }

    /// Ziel „Form oder Fläche“: Skizzenform → neue Gitterplatte, Körperfläche → Muster hineinschneiden
    private static func computeShape(_ cmd: ModelCommand, spec: GrilleSpec, model: ModelStore) -> String? {
        let regions: [RegionRef] = CommandPicks.regions(cmd, GrilleKey.shape)
        let faces: [FaceRef] = CommandPicks.faces(cmd, GrilleKey.shape)
        let started = Date()
        var lines: [String] = []
        var layout: GrilleLayoutResult?
        var area: Double = 0
        var volume: Double = 0
        if let region = regions.first, showsLines(cmd) {
            // Build 223: nur die Umrisse des Musters – sofort da; der Körper entsteht beim Ziehen am Pfeil oder mit OK
            let drawn = model.grilleLines(in: region, spec: spec)
            guard let cells = drawn.layout else {
                model.patternLines = []
                cmd.choices[GeneratorKey.advice] = nil
                return drawn.error ?? "Maße ungültig."
            }
            model.dropPreview()
            model.patternLines = drawn.lines
            var text: [String] = ["Vorschau als Linien – am blauen Pfeil ziehen oder OK baut die Platte"]
            text.append("\(cells.cells.count) Öffnungen, Abstand zum Rand \(number(spec.border)) mm")
            if cells.cut > 0 { text.append("\(cells.cut) Öffnungen am Rand werden beim Bauen abgeschnitten") }
            text.append("\(spec.kind.openingName) \(number(spec.opening)) mm · Steg \(number(spec.web, 2)) mm")
            cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
            cmd.choices[GeneratorKey.info] = text.joined(separator: "\n")
            cmd.choices[GeneratorKey.advice] = nil
            return nil
        }
        model.patternLines = []
        if let region = regions.first {
            let built = model.grillePlate(in: region, spec: spec)
            guard let plate = built.shape, let cells = built.layout else {
                model.dropPreview()
                cmd.choices[GeneratorKey.info] = nil
                cmd.choices[GeneratorKey.advice] = nil
                return built.error ?? "Maße ungültig."
            }
            let name: String = "Gitter \(spec.kind.rawValue)"
            model.showGenerator([GeneratorPart(shape: plate, name: name, cutColor: nil)], title: name, cut: false, planeY: 0)
            layout = cells
            area = built.area
            volume = plate.volume
            lines.append("Skizzenform als Platte, \(number(spec.thickness)) mm dick")
        } else if let face = faces.first {
            let depth: Double = cmd.isOn(GrilleKey.through, default: true) ? 0 : cmd.number(GrilleKey.depth, default: 2)
            let built = model.grilleCut(face, spec: spec, depth: depth)
            guard let cut = built.shape, let cells = built.layout, model.bodies.indices.contains(face.body) else {
                model.dropPreview()
                cmd.choices[GeneratorKey.info] = nil
                cmd.choices[GeneratorKey.advice] = nil
                return built.error ?? "Maße ungültig."
            }
            var preview: [SceneBody] = model.bodies
            preview[face.body] = preview[face.body].with(cut)
            model.showPreview(preview, name: "Muster schneiden")
            layout = cells
            area = built.area
            volume = cut.volume
            lines.append(depth > 0 ? "In die Fläche geschnitten, \(number(depth)) mm tief" : "Durch den ganzen Körper geschnitten")
        } else {
            model.dropPreview()
            cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
            cmd.choices[GeneratorKey.info] = "Noch nichts gewählt: eine geschlossene Skizzenform oder eine ebene Fläche antippen."
            cmd.choices[GeneratorKey.advice] = nil
            return nil
        }
        guard let cells = layout else { return nil }
        let seconds: Double = Date().timeIntervalSince(started)
        if cells.cut > 0 {
            lines.append("\(cells.cells.count) Öffnungen, davon \(cells.cut) am Rand angeschnitten")
        } else {
            lines.append("\(cells.cells.count) Öffnungen, Abstand zum Rand \(number(spec.border)) mm")
        }
        if area > 0 {
            lines.append("Offene Fläche \(number(cells.open / 100)) cm² · \(number(cells.open / area * 100, 0)) % der Form")
        }
        lines.append("\(spec.kind.openingName) \(number(spec.opening)) mm · Steg \(number(spec.web, 2)) mm")
        if let material = GeneratorText.material(volume) { lines.append(material) }
        if seconds > 0.4 { lines.append("Rechenzeit \(number(seconds)) s") }
        cmd.choices[GeneratorKey.blocks] = "\(spec.kind.rawValue)\t\(spec.kind.purpose)"
        cmd.choices[GeneratorKey.info] = lines.joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec, layout: cells)
        return nil
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: GrilleSpec, layout: GrilleLayoutResult, volume: Double) -> [String] {
        var lines: [String] = []
        if spec.frame == .circle {
            lines.append("Platte Ø \(number(spec.diameter)) × \(number(spec.thickness)) mm, Rahmen \(number(spec.border)) mm")
        } else {
            let size: String = "\(number(spec.length)) × \(number(spec.width)) × \(number(spec.thickness))"
            lines.append("Platte \(size) mm, Rahmen \(number(spec.border)) mm")
        }
        let count: Int = layout.cells.count
        if layout.cut > 0 {
            lines.append("\(count) Öffnungen, davon \(layout.cut) am Rand angeschnitten")
        } else {
            lines.append("\(count) Öffnungen")
        }
        let field: Double = GrilleLayout.window(spec).area
        if field > 0 {
            let share: Double = layout.open / field * 100
            lines.append("Offene Fläche \(number(layout.open / 100)) cm² · \(number(share, 0)) % des Felds")
        }
        lines.append("\(spec.kind.openingName) \(number(spec.opening)) mm · Steg \(number(spec.web, 2)) mm")
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: GrilleSpec, layout: GrilleLayoutResult) -> String? {
        if spec.web < 0.9 {
            return "Unter 0,9 mm Steg sind es mit der 0,4er Düse weniger als zwei Bahnen – das Gitter wird zerbrechlich."
        }
        if spec.opening < 2 {
            return "Öffnungen unter 2 mm laufen beim Drucken leicht zu."
        }
        if layout.cells.count > 600 {
            return "Bei so vielen Öffnungen wird die Vorschau träge. Größere Öffnungen rechnen schneller."
        }
        if spec.kind == .louver, spec.thickness < 1.2 {
            return "Lange Schlitze machen eine dünne Platte weich – ab 1,6 mm Dicke bleibt sie gerade."
        }
        return nil
    }

    /// Neue Platte: Antippen im Modell ändert nichts. Form oder Fläche: das Antippen füllt das Auswahlfeld.
    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        !usesShape(cmd)
    }

    /// Build 223: Skizzenform gewählt und Vorschau als Linien?
    static func showsLines(_ cmd: ModelCommand) -> Bool {
        usesShape(cmd) && !CommandPicks.regions(cmd, GrilleKey.shape).isEmpty
            && cmd.option(GrilleKey.preview, default: "lines") == "lines"
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.error == nil && (ws.model.hasPreview || (showsLines(cmd) && !ws.model.patternLines.isEmpty))
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        let spec = Self.spec(cmd)
        let cutting: Bool = usesShape(cmd) && !CommandPicks.faces(cmd, GrilleKey.shape).isEmpty
            && CommandPicks.regions(cmd, GrilleKey.shape).isEmpty
        // Build 223: aus der Linien-Vorschau heraus wird die Platte erst jetzt gerechnet
        if showsLines(cmd), let region = CommandPicks.regions(cmd, GrilleKey.shape).first {
            let built = ws.model.grillePlate(in: region, spec: spec)
            ws.model.patternLines = []
            guard let plate = built.shape else {
                ws.model.message = built.error ?? "Die Platte ließ sich nicht rechnen."
                return
            }
            let name: String = "Gitter \(spec.kind.rawValue)"
            ws.model.showGenerator([GeneratorPart(shape: plate, name: name, cutColor: nil)], title: name, cut: false,
                                   planeY: 0)
        }
        ws.model.patternLines = []
        ws.model.commitPreview()
        if cutting {
            ws.model.message = "Muster \(spec.kind.rawValue) in den Körper geschnitten."
        } else {
            ws.model.message = "Gitterplatte mit \(spec.kind.rawValue) angelegt."
        }
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(GrilleRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        let size: String = spec.frame == .circle ? "Ø \(number(spec.diameter))"
                                                 : "\(number(spec.length)) × \(number(spec.width))"
        return "\(spec.kind.rawValue) \(number(spec.opening))/\(number(spec.web, 2)), \(size)"
    }
}

extension GrilleGenCommand {
    /// Build 220: wartet kurz, bevor nach dem Ziehen am Pfeil neu gerechnet wird (das Muster braucht Zeit)
    private static var pendingDrag: Task<Void, Never>?

    /// Build 220 (Kai: „beim Extrudieren … direkt die Waben aufziehen“): Mustergenerator mit einer Skizzenform und
    /// einem Muster beginnen – aus dem Fenster Extrudieren heraus.
    static func start(pattern id: String, region: RegionRef, thickness: Double, _ ws: Workspace) {
        ws.start(.genGrille)
        guard let cmd = ws.command, cmd.id == .genGrille else { return }
        cmd.choices[GrilleKey.target] = "shape"
        setTarget(cmd, shape: true)
        cmd.setItems(GrilleKey.shape, [.region(region)])
        if let kind = GrilleKind(rawValue: id) {
            cmd.choices[GrilleKey.kind] = kind.rawValue
            cmd.putNumber(GrilleKey.stretch, kind.usualStretch)
        }
        if thickness >= 0.4 { cmd.putNumber(GrilleKey.thickness, min(thickness, 50)) }
        CommandCache.refreshNow(cmd, ws)
    }

    /// Blauer Pfeil in der Mitte der gewählten Skizzenform: zieht die Dicke der Gitterplatte auf
    static func handles(_ cmd: ModelCommand, _ ws: Workspace) -> [DragHandle] {
        guard usesShape(cmd), let ref = CommandPicks.regions(cmd, GrilleKey.shape).first,
              ws.model.sketches.indices.contains(ref.sketch),
              ws.model.sketches[ref.sketch].regions.indices.contains(ref.region) else { return [] }
        let sketch = ws.model.sketches[ref.sketch]
        let polygon: [Point2] = sketch.regions[ref.region].polygon
        guard !polygon.isEmpty else { return [] }
        var sum = Point2(0, 0)
        for point in polygon { sum += point }
        let center: SIMD3<Double> = sketch.plane.world(sum / Double(polygon.count))
        let normal: SIMD3<Double> = simd_normalize(sketch.plane.normal)
        return [DragHandle(kind: .command(GrilleKey.thickness), axisOrigin: SIMD3<Float>(center),
                           direction: SIMD3<Float>(normal), value: cmd.number(GrilleKey.thickness, default: 2),
                           color: Workspace.handleBlue)]
    }

    static func apply(handle: HandleKind, value: Double, _ cmd: ModelCommand, _ ws: Workspace) {
        guard case .command(let key) = handle, key == GrilleKey.thickness else { return }
        let snapped: Double = min(max((value * 2).rounded() / 2, 0.5), 50)
        guard abs(snapped - cmd.number(key, default: 2)) > 1e-9 else { return }
        cmd.putNumber(key, snapped)
        // Build 223: mit dem Ziehen am Pfeil wird aus der Linien-Vorschau der Körper
        cmd.choices[GrilleKey.preview] = "solid"
        // Erst rechnen, wenn der Pfeil einen Moment stillsteht
        pendingDrag?.cancel()
        pendingDrag = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            CommandCache.refreshNow(cmd, ws)
        }
    }
}

private struct GrilleRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = GrilleKey

    private static let frames = GrilleFrame.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let kinds = GrilleKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let edges = [CommandChoice(id: "whole", title: "Nur ganze"), CommandChoice(id: "clipped", title: "Anschneiden")]
    private static let previews = [CommandChoice(id: "lines", title: "Linien (schnell)"), CommandChoice(id: "solid", title: "Körper")]
    private static let targets = [CommandChoice(id: "plate", title: "Neue Platte"), CommandChoice(id: "shape", title: "Form oder Fläche")]

    private var usesShape: Bool { GrilleGenCommand.usesShape(cmd) }
    /// Ist eine Körperfläche gewählt (dann wird geschnitten statt eine Platte angelegt)?
    private var cutsFace: Bool {
        CommandPicks.regions(cmd, Key.shape).isEmpty && !CommandPicks.faces(cmd, Key.shape).isEmpty
    }

    private var plateForm: GrilleFrame {
        GrilleFrame(rawValue: cmd.option(Key.frame, default: "")) ?? .rectangle
    }

    private var kind: GrilleKind {
        GrilleKind(rawValue: cmd.option(Key.kind, default: "")) ?? .honeycomb
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: GrilleGenCommand.presets) { GrilleGenCommand.presetName(cmd) }
            CommandOptionRow(title: "Muster kommt in", cmd: cmd, key: Key.target, options: Self.targets, fallback: "plate",
                             workspace: ws) { id in
                GrilleGenCommand.setTarget(cmd, shape: id == "shape")
            }
            if usesShape {
                PaletteSection("Form oder Fläche", collapsible: false) { shapeRows }
            } else {
                PaletteSection("Platte", collapsible: false) { plate }
            }
            PaletteSection("Muster", collapsible: false) { pattern }
            PaletteSection("Feinheiten", collapsible: false) { details }
        }
    }

    @ViewBuilder private var plate: some View {
        CommandOptionRow(title: "Form", cmd: cmd, key: Key.frame, options: Self.frames,
                         fallback: GrilleFrame.rectangle.rawValue, workspace: ws)
        if plateForm == .circle {
            GeneratorSizeRow(title: "Durchmesser", cmd: cmd, key: Key.diameter, fallback: 100, range: 10...400, step: 1,
                             workspace: ws)
        } else {
            GeneratorSizeRow(title: "Länge", cmd: cmd, key: Key.length, fallback: 120, range: 10...400, step: 1, workspace: ws)
            GeneratorSizeRow(title: "Breite", cmd: cmd, key: Key.width, fallback: 80, range: 10...400, step: 1, workspace: ws)
            CommandNumberRow(title: "Eckenradius", cmd: cmd, key: Key.corner, fallback: 4, workspace: ws,
                             adjust: { min(max($0, 0), 100) })
        }
        CommandNumberRow(title: "Dicke", cmd: cmd, key: Key.thickness, fallback: 2, workspace: ws,
                         adjust: { min(max($0, 0.4), 50) })
        CommandNumberRow(title: "Rahmenstärke", cmd: cmd, key: Key.border, fallback: 6, workspace: ws,
                         adjust: { min(max($0, 0.8), 100) })
    }

    @ViewBuilder private var shapeRows: some View {
        PaletteHint(text: "Eine geschlossene Skizzenform antippen: sie wird zur Gitterplatte. Oder eine ebene Fläche "
                    + "eines Körpers antippen: das Muster wird hineingeschnitten.")
        CommandNumberRow(title: "Abstand zum Rand", cmd: cmd, key: Key.border, fallback: 6, workspace: ws,
                         adjust: { min(max($0, 0.8), 100) })
        if !cutsFace {
            // Build 223: Linien sind sofort da; der Körper braucht bei vielen Öffnungen einige Sekunden
            CommandOptionRow(title: "Vorschau", cmd: cmd, key: Key.preview, options: Self.previews, fallback: "lines",
                             workspace: ws)
        }
        if cutsFace {
            CommandFlagRow(title: "Durch den ganzen Körper", cmd: cmd, key: Key.through, fallback: true, workspace: ws)
            if !cmd.isOn(Key.through, default: true) {
                CommandNumberRow(title: "Tiefe", cmd: cmd, key: Key.depth, fallback: 2, workspace: ws,
                                 adjust: { min(max($0, 0.2), 200) })
            }
        } else {
            CommandNumberRow(title: "Dicke der Platte", cmd: cmd, key: Key.thickness, fallback: 2, workspace: ws,
                             adjust: { min(max($0, 0.4), 50) })
        }
    }

    @ViewBuilder private var pattern: some View {
        CommandOptionRow(title: "Muster", cmd: cmd, key: Key.kind, options: Self.kinds,
                         fallback: GrilleKind.honeycomb.rawValue, workspace: ws) { id in
            // Jedes Muster bringt seine übliche Streckung mit
            if let picked = GrilleKind(rawValue: id) { cmd.putNumber(Key.stretch, picked.usualStretch) }
        }
        GeneratorSizeRow(title: kind.openingName, cmd: cmd, key: Key.opening, fallback: 8, range: 1...60, step: 0.5,
                         workspace: ws)
        CommandNumberRow(title: "Steg", cmd: cmd, key: Key.web, fallback: 1.6, workspace: ws,
                         adjust: { min(max($0, 0.4), 30) })
        if kind.stretches {
            CommandNumberRow(title: kind == .slot ? "Länge (× Breite)" : "Streckung", cmd: cmd, key: Key.stretch,
                             fallback: 1, unit: "×", workspace: ws, adjust: { min(max($0, 1), 6) })
        }
        // Build 215 (Kai: „spitzes Dreieck und abgerundetes Dreieck, wobei ich die Radien aussuchen kann“)
        if kind.polygonal {
            CommandNumberRow(title: "Eckenradius der Öffnungen (0 = spitz)", cmd: cmd, key: Key.rounding, fallback: 0,
                             workspace: ws, adjust: { min(max($0, 0), 20) })
        }
    }

    @ViewBuilder private var details: some View {
        CommandNumberRow(title: "Muster drehen", cmd: cmd, key: Key.angle, fallback: 0, unit: "°", workspace: ws,
                         adjust: { min(max($0, -180), 180) })
        // Build 218: in einer Skizzenform lassen sich alle Muster am Randabstand anschneiden
        if kind != .louver, usesShape || kind.polygonal {
            CommandOptionRow(title: "Öffnungen am Rand", cmd: cmd, key: Key.edge, options: Self.edges, fallback: "whole",
                             workspace: ws)
        }
    }
}
