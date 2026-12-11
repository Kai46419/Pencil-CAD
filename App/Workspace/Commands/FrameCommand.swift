import SwiftUI
import simd

// Build 142 (Kai, Idee von extrudo „Weldments“): Profilrahmen. Die geraden Linien einer Skizze (Linien,
// Rechtecke, Linienzüge, Vielecke) werden zu Stahlprofilen – Vierkant-/Rechteckrohr, Rundrohr, Winkel oder
// Flachstahl. An Ecken, an denen genau zwei Stäbe zusammentreffen, wird auf Gehrung geschnitten oder stumpf
// gestoßen. Jeder Stab wird ein eigener Körper; die Zuschnittliste (Stückzahl, Profil, Länge, Schnittwinkel)
// steht im Panel und lässt sich kopieren.

enum FrameProfile: String, CaseIterable {
    case square = "Vierkantrohr"
    case round = "Rundrohr"
    case angle = "Winkel"
    case flat = "Flachstahl"

    var short: String {
        switch self {
        case .square: "Rohr"
        case .round: "Rund"
        case .angle: "Winkel"
        case .flat: "Flach"
        }
    }

    /// Gängige Größen: Breite, Höhe, Wandstärke (Rundrohr: Außendurchmesser, –, Wand)
    var presets: [(b: Double, h: Double, t: Double)] {
        switch self {
        case .square:
            [(20, 20, 2), (25, 25, 2), (30, 30, 2), (40, 40, 2), (40, 40, 3), (50, 50, 3), (60, 60, 3),
             (80, 80, 4), (40, 20, 2), (60, 40, 3), (80, 40, 3), (100, 50, 4)]
        case .round:
            [(21.3, 21.3, 2), (26.9, 26.9, 2.3), (33.7, 33.7, 2.6), (42.4, 42.4, 2.6), (48.3, 48.3, 2.9),
             (60.3, 60.3, 2.9)]
        case .angle:
            [(20, 20, 3), (30, 30, 3), (40, 40, 4), (50, 50, 5), (60, 60, 6), (60, 40, 5)]
        case .flat:
            [(20, 3, 3), (30, 5, 5), (40, 5, 5), (50, 8, 8), (60, 10, 10)]
        }
    }

    func label(b: Double, h: Double, t: Double) -> String {
        let n = { (v: Double) in v.formatted(.number.precision(.fractionLength(0...1))) }
        switch self {
        case .square: return "\(rawValue) \(n(b))×\(n(h))×\(n(t))"
        case .round: return "\(rawValue) Ø\(n(b))×\(n(t))"
        case .angle: return "\(rawValue) \(n(b))×\(n(h))×\(n(t))"
        case .flat: return "\(rawValue) \(n(b))×\(n(t))"
        }
    }
}

enum FrameJoint: String, CaseIterable {
    case miter = "Gehrung"
    case butt = "Stumpf"
}

enum FrameAlign: String, CaseIterable {
    case center = "Mitte"
    case onPlane = "Auf der Ebene"
}

/// Eine Zeile der Zuschnittliste
struct FrameCutRow: Identifiable, Hashable {
    var id: String { "\(profile)|\(length)|\(angles)" }
    var count: Int
    var profile: String
    var length: Double
    var angles: String
    /// Build 143: Masse je Stück in g (Stahl 7,85 g/cm³)
    var mass: Double = 0
}

final class FrameState: ObservableObject {
    static let shared = FrameState()
    @Published var cutList: [FrameCutRow] = []
}

extension ModelStore {
    /// Gerade Stücke (Welt-Anfang, Welt-Ende, 2D-Enden) einer Skizze, ohne Hilfslinien.
    func frameSegments(ofSketch index: Int) -> [(a: SIMD3<Double>, b: SIMD3<Double>, p: Point2, q: Point2)] {
        guard sketches.indices.contains(index) else { return [] }
        let sketch = sketches[index]
        var lines: [(Point2, Point2)] = []
        for k in sketch.entities.indices where !sketch.construction.contains(k) {
            switch sketch.entities[k] {
            case .line(let a, let b):
                lines.append((a, b))
            case .rectangle(let c, let s):
                let corners = [c, c + Point2(s.x, 0), c + s, c + Point2(0, s.y)]
                for i in 0..<4 { lines.append((corners[i], corners[(i + 1) % 4])) }
            case .polyline(let points, let closed):
                for i in 0..<max(points.count - 1, 0) { lines.append((points[i], points[i + 1])) }
                if closed, let first = points.first, let last = points.last, points.count > 2 { lines.append((last, first)) }
            case .regularPolygon(let center, let radius, let sides, let angle):
                let corners = SketchEntity.polygonCorners(center: center, radius: radius, sides: sides, angle: angle)
                for i in corners.indices { lines.append((corners[i], corners[(i + 1) % corners.count])) }
            default:
                continue
            }
        }
        let plane = sketch.plane
        return lines.filter { simd_distance($0.0, $0.1) > 1e-6 }.map { (plane.world($0.0), plane.world($0.1), $0.0, $0.1) }
    }

    /// Vorschau des Profilrahmens; gibt die Zuschnittliste zurück (leer bei Fehler, message gesetzt).
    @discardableResult
    func previewFrame(sketch index: Int, profile: FrameProfile, b: Double, h: Double, t: Double,
                      joint: FrameJoint, align: FrameAlign) -> [FrameCutRow] {
        guard requireKernel(), sketches.indices.contains(index) else {
            dropPreview()
            return []
        }
        let segments = frameSegments(ofSketch: index)
        guard !segments.isEmpty else {
            message = "Diese Skizze hat keine geraden Linien."
            dropPreview()
            return []
        }
        let n = simd_normalize(sketches[index].plane.normal)
        let height = profile == .flat ? t : (profile == .round ? b : h)
        let width = b
        let lift = align == .onPlane ? height / 2 : 0
        let scene = 10 * (segments.reduce(0) { $0 + simd_distance($1.a, $1.b) } + width + height) + 100

        // Ecken: Enden, an denen genau zwei Stäbe zusammentreffen
        struct End { var member: Int; var atStart: Bool }
        var joints: [[End]] = []
        var jointPoints: [Point2] = []
        for (i, s) in segments.enumerated() {
            for (atStart, p) in [(true, s.p), (false, s.q)] {
                if let k = jointPoints.firstIndex(where: { simd_distance($0, p) < 1e-6 }) {
                    joints[k].append(End(member: i, atStart: atStart))
                } else {
                    jointPoints.append(p)
                    joints.append([End(member: i, atStart: atStart)])
                }
            }
        }
        // Je Stab und Ende: Verlängerung (mm) und Schnittebene (Punkt, Normale nach außen = wegschneiden)
        var extend = Array(repeating: (start: 0.0, end: 0.0), count: segments.count)
        var cuts = Array(repeating: [(point: SIMD3<Double>, normal: SIMD3<Double>)](), count: segments.count)
        var angleText = Array(repeating: (start: "90°", end: "90°"), count: segments.count)
        for ends in joints where ends.count == 2 {
            let e0 = ends[0], e1 = ends[1]
            guard e0.member != e1.member else { continue }
            let s0 = segments[e0.member], s1 = segments[e1.member]
            let point = e0.atStart ? s0.a : s0.b
            // Richtungen vom Eckpunkt in den jeweiligen Stab hinein
            let u = simd_normalize(e0.atStart ? s0.b - s0.a : s0.a - s0.b)
            let v = simd_normalize(e1.atStart ? s1.b - s1.a : s1.a - s1.b)
            let cosine = max(-1, min(1, simd_dot(u, v)))
            let alpha = acos(cosine)                      // Innenwinkel zwischen den Stäben
            guard alpha < .pi - 0.02, alpha > 0.26 else { continue }   // gerade weiter bzw. zu spitz: offen lassen
            let degrees = (180 - alpha * 180 / .pi) / 2
            switch joint {
            case .miter:
                let ext = width / 2 / tan(alpha / 2) + 1
                let m = simd_normalize(u - v)             // Gehrungsebene: Stab 0 liegt auf der +m-Seite
                let lifted = point + n * lift
                let text = "\(degrees.formatted(.number.precision(.fractionLength(0...1))))°"
                if e0.atStart { extend[e0.member].start = ext; angleText[e0.member].start = text }
                else { extend[e0.member].end = ext; angleText[e0.member].end = text }
                if e1.atStart { extend[e1.member].start = ext; angleText[e1.member].start = text }
                else { extend[e1.member].end = ext; angleText[e1.member].end = text }
                cuts[e0.member].append((lifted, -m))
                cuts[e1.member].append((lifted, m))
            case .butt:
                // Erster Stab läuft durch (+ halbe Breite), der zweite endet davor (– halbe Breite)
                let half = width / 2
                if e0.atStart { extend[e0.member].start = half } else { extend[e0.member].end = half }
                if e1.atStart { extend[e1.member].start = -half } else { extend[e1.member].end = -half }
            }
        }

        var added: [SceneBody] = []
        var rows: [FrameCutRow] = []
        let label = profile.label(b: b, h: h, t: t)
        for (i, s) in segments.enumerated() {
            let d = simd_normalize(s.b - s.a)
            let side = simd_normalize(simd_cross(n, d))
            let start = s.a - d * extend[i].start + n * lift
            let length = simd_distance(s.a, s.b) + extend[i].start + extend[i].end
            guard length > 0.1,
                  var solid = frameMember(profile: profile, b: b, h: h, t: t, origin: start, axis: d, side: side, up: n,
                                          length: length) else {
                message = "Profil an Stab \(i + 1) nicht möglich (Maße prüfen)."
                dropPreview()
                return []
            }
            for cut in cuts[i] {
                guard let halfSpace = Self.halfSpace(point: cut.point, normal: cut.normal, up: n, size: scene),
                      let trimmed = solid.cutting(halfSpace), trimmed.faceCount > 0 else { continue }
                solid = trimmed
            }
            var body = newBody(solid, name: label)
            body.name = "\(label) – \(i + 1)"
            body.color = SceneBody.palette[(bodies.count + i) % SceneBody.palette.count]
            body.sketchID = sketches[index].id
            // Build 143: Profile sind Stahl (Masse in Zuschnittliste und Stückliste)
            if let steel = BodyMaterial.named("Stahl") {
                body.material = steel.id
                body.color = steel.color
            }
            added.append(body)
            // Zuschnitt: Außenlänge (Gehrung: längste Kante)
            let outer = (length * 2).rounded() / 2
            let angles = angleText[i].start == "90°" && angleText[i].end == "90°"
                ? "90° / 90°" : "\(angleText[i].start) / \(angleText[i].end)"
            if let k = rows.firstIndex(where: { $0.length == outer && $0.angles == angles && $0.profile == label }) {
                rows[k].count += 1
            } else {
                rows.append(FrameCutRow(count: 1, profile: label, length: outer, angles: angles,
                                        mass: solid.volume / 1000 * (BodyMaterial.named("Stahl")?.density ?? 7.85)))
            }
        }
        message = nil
        showPreview(bodies + added, name: "Profilrahmen")
        return rows.sorted { $0.length > $1.length }
    }

    /// Ein Stab: Profil im Anfangspunkt quer zur Achse, entlang der Achse gezogen.
    private func frameMember(profile: FrameProfile, b: Double, h: Double, t: Double, origin: SIMD3<Double>,
                             axis: SIMD3<Double>, side: SIMD3<Double>, up: SIMD3<Double>, length: Double) -> PCKShape? {
        let world = { (s: Double, u: Double) -> [NSNumber] in
            let p = origin + side * s + up * u
            return [NSNumber(value: p.x), NSNumber(value: p.y), NSNumber(value: p.z)]
        }
        func loop(_ points: [(Double, Double)]) -> [NSNumber] {
            var code: [NSNumber] = []
            for k in points.indices {
                let a = points[k], c = points[(k + 1) % points.count]
                code += [NSNumber(value: 0)] + world(a.0, a.1) + world(c.0, c.1)
            }
            return code
        }
        func rect(_ w: Double, _ hh: Double) -> [(Double, Double)] {
            [(-w / 2, -hh / 2), (w / 2, -hh / 2), (w / 2, hh / 2), (-w / 2, hh / 2)]
        }
        let direction = axis * length
        switch profile {
        case .square:
            guard b > 2 * t, h > 2 * t, t > 0 else { return nil }
            return PCKShape.prism(profileWires: [loop(rect(b, h)), loop(rect(b - 2 * t, h - 2 * t))], direction: direction)
        case .round:
            guard b > 2 * t, t > 0 else { return nil }
            let normal = [NSNumber(value: axis.x), NSNumber(value: axis.y), NSNumber(value: axis.z)]
            let outer = [NSNumber(value: 3)] + world(0, 0) + normal + [NSNumber(value: b / 2)]
            let inner = [NSNumber(value: 3)] + world(0, 0) + normal + [NSNumber(value: b / 2 - t)]
            return PCKShape.prism(profileWires: [outer, inner], direction: direction)
        case .angle:
            guard b > t, h > t, t > 0 else { return nil }
            let points: [(Double, Double)] = [(-b / 2, -h / 2), (b / 2, -h / 2), (b / 2, -h / 2 + t),
                                              (-b / 2 + t, -h / 2 + t), (-b / 2 + t, h / 2), (-b / 2, h / 2)]
            return PCKShape.prism(profileWires: [loop(points)], direction: direction)
        case .flat:
            guard b > 0, t > 0 else { return nil }
            return PCKShape.prism(profileWires: [loop(rect(b, t))], direction: direction)
        }
    }

    /// Großer Quader auf der Seite der Normale (zum Wegschneiden)
    static func halfSpace(point: SIMD3<Double>, normal: SIMD3<Double>, up: SIMD3<Double>, size: Double) -> PCKShape? {
        let m = simd_normalize(normal)
        var e1 = simd_cross(m, up)
        if simd_length(e1) < 1e-9 { e1 = simd_cross(m, [1, 0, 0]) }
        if simd_length(e1) < 1e-9 { e1 = simd_cross(m, [0, 1, 0]) }
        e1 = simd_normalize(e1)
        let e2 = simd_normalize(simd_cross(e1, m))
        let corners = [point + (e1 + e2) * size, point + (-e1 + e2) * size, point + (-e1 - e2) * size,
                       point + (e1 - e2) * size]
        let xyz = corners.flatMap { [NSNumber(value: $0.x), NSNumber(value: $0.y), NSNumber(value: $0.z)] }
        return PCKShape.prism(pointsXYZ: xyz, direction: m * size)
    }
}

/// Profilrahmen aus den geraden Linien einer Skizze
enum FrameCommand: ModelCommandDriver {
    static let id: ModelCommandID = .frame
    static let title = "Profilrahmen"
    static let icon = "square.dashed"
    static var explanation: String? {
        "Gerade Linien einer Skizze werden zu Stahlprofilen (Rohr, Winkel, Flachstahl). Ecken auf Gehrung oder "
            + "stumpf, jeder Stab ein eigener Körper, darunter die Zuschnittliste."
    }

    static func make(_ ws: Workspace) -> ModelCommand {
        let input = PickInput(id: "sketch", title: "Skizze", accepts: [.sketches], multiple: false,
                              hint: "Bereich der Skizze antippen oder unten wählen")
        let cmd = ModelCommand(.frame, inputs: [input])
        cmd.choices["profile"] = FrameProfile.square.rawValue
        cmd.choices["joint"] = FrameJoint.miter.rawValue
        cmd.choices["align"] = FrameAlign.center.rawValue
        cmd.values["b"] = "40"
        cmd.values["h"] = "40"
        cmd.values["t"] = "2"
        let model = ws.model
        let candidate = model.selectedRegions.first?.sketch
            ?? model.sketches.indices.last { !model.sketches[$0].isHidden && !model.frameSegments(ofSketch: $0).isEmpty }
        if let candidate { cmd.setItems("sketch", [.sketch(candidate)]) }
        cmd.advance()
        return cmd
    }

    static func settings(_ cmd: ModelCommand) -> (FrameProfile, Double, Double, Double, FrameJoint, FrameAlign) {
        let profile = FrameProfile(rawValue: cmd.choices["profile"] ?? "") ?? .square
        let joint = FrameJoint(rawValue: cmd.choices["joint"] ?? "") ?? .miter
        let align = FrameAlign(rawValue: cmd.choices["align"] ?? "") ?? .center
        return (profile, cmd.number("b", default: 40), cmd.number("h", default: 40), cmd.number("t", default: 2),
                joint, align)
    }

    static func preview(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        guard let pick = cmd.items("sketch").first, case .sketch(let index) = pick else {
            FrameState.shared.cutList = []
            ws.model.dropPreview()
            return nil
        }
        let s = settings(cmd)
        ws.model.message = nil
        FrameState.shared.cutList = ws.model.previewFrame(sketch: index, profile: s.0, b: s.1, h: s.2, t: s.3,
                                                          joint: s.4, align: s.5)
        return ws.model.hasPreview ? nil : (ws.model.message ?? "Kein Rahmen möglich.")
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.error == nil && ws.model.hasPreview
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        let count = FrameState.shared.cutList.reduce(0) { $0 + $1.count }
        ws.model.commitPreview()
        ws.model.message = "Profilrahmen: \(count) Stäbe als eigene Körper."
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(FrameRows(cmd: cmd, ws: ws, model: ws.model, state: FrameState.shared))
    }
}

private struct FrameRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace
    @ObservedObject var model: ModelStore
    @ObservedObject var state: FrameState

    private var profile: FrameProfile { FrameProfile(rawValue: cmd.choices["profile"] ?? "") ?? .square }

    private var sketchName: String {
        guard let pick = cmd.items("sketch").first, case .sketch(let index) = pick,
              model.sketches.indices.contains(index) else { return "Wählen" }
        return model.sketches[index].name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelMenuRow(title: "Skizze", value: sketchName) {
                ForEach(model.sketches.indices, id: \.self) { index in
                    Button(model.sketches[index].name) {
                        cmd.setItems("sketch", [.sketch(index)])
                        cmd.advance()
                        ws.refreshCommandPreview()
                    }
                }
            }
            PanelSegmentRow(title: "Profil", options: FrameProfile.allCases.map { SegmentOption(id: $0.rawValue, label: $0.short) },
                            selected: profile.rawValue) { id in
                guard let chosen = FrameProfile(rawValue: id), chosen != profile else { return }
                cmd.choices["profile"] = id
                if let first = chosen.presets.first(where: { $0.b == 40 }) ?? chosen.presets.first { apply(first) }
                ws.refreshCommandPreview()
            }
            PanelMenuRow(title: "Größe", value: profile.label(b: cmd.number("b", default: 40), h: cmd.number("h", default: 40),
                                                             t: cmd.number("t", default: 2))
                .replacingOccurrences(of: profile.rawValue + " ", with: "")) {
                ForEach(profile.presets.indices, id: \.self) { k in
                    let preset = profile.presets[k]
                    Button(profile.label(b: preset.b, h: preset.h, t: preset.t)) {
                        apply(preset)
                        ws.refreshCommandPreview()
                    }
                }
            }
            value(profile == .round ? "Durchmesser" : "Breite", "b", 40)
            if profile == .square || profile == .angle { value("Höhe", "h", 40) }
            value(profile == .flat ? "Dicke" : "Wand", "t", 2)
            PanelSegmentRow(title: "Ecken", options: FrameJoint.allCases.map { SegmentOption(id: $0.rawValue, label: $0.rawValue) },
                            selected: cmd.choices["joint"] ?? FrameJoint.miter.rawValue) { id in
                cmd.choices["joint"] = id
                ws.refreshCommandPreview()
            }
            PanelSegmentRow(title: "Lage zur Skizze", options: FrameAlign.allCases.map { SegmentOption(id: $0.rawValue, label: $0.rawValue) },
                            selected: cmd.choices["align"] ?? FrameAlign.center.rawValue) { id in
                cmd.choices["align"] = id
                ws.refreshCommandPreview()
            }
            if !state.cutList.isEmpty { cutList }
        }
    }

    private var cutList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("ZUSCHNITTLISTE")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = Self.text(state.cutList)
                    model.message = "Zuschnittliste kopiert."
                } label: {
                    Label("Kopieren", systemImage: "doc.on.doc").font(.caption)
                }
                .buttonStyle(.borderless)
            }
            ForEach(state.cutList) { row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(row.count)×").font(.callout.monospacedDigit().weight(.semibold)).frame(width: 30, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(row.length.formatted(.number.precision(.fractionLength(0...1)))) mm")
                            .font(.callout.monospacedDigit())
                        Text("\(row.profile) · \(row.angles) · \(FrameRows.kilograms(row.mass)) je Stück")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            let total = state.cutList.reduce(0.0) { $0 + Double($1.count) * $1.length }
            let weight = state.cutList.reduce(0.0) { $0 + Double($1.count) * $1.mass }
            Text("Gesamt \((total / 1000).formatted(.number.precision(.fractionLength(2)))) m · \(Self.kilograms(weight)) (Stahl)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    static func kilograms(_ grams: Double) -> String {
        (grams / 1000).formatted(.number.precision(.fractionLength(2))) + " kg"
    }

    static func text(_ rows: [FrameCutRow]) -> String {
        var lines = ["Stück\tProfil\tLänge (mm)\tSchnittwinkel\tMasse je Stück"]
        for row in rows {
            lines.append("\(row.count)\t\(row.profile)\t\(row.length.formatted(.number.precision(.fractionLength(0...1))))\t\(row.angles)\t\(kilograms(row.mass))")
        }
        return lines.joined(separator: "\n")
    }

    private func apply(_ preset: (b: Double, h: Double, t: Double)) {
        cmd.setNumber("b", preset.b)
        cmd.setNumber("h", preset.h)
        cmd.setNumber("t", preset.t)
    }

    private func value(_ title: String, _ key: String, _ fallback: Double) -> some View {
        CommandValueRow(title: title, key: key, command: cmd, value: cmd.number(key, default: fallback)) { newValue in
            guard newValue > 0 else { return }
            cmd.setNumber(key, newValue)
            if profile == .round, key == "b" { cmd.setNumber("h", newValue) }
            ws.refreshCommandPreview()
        }
    }
}
