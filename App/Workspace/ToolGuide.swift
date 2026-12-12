import SwiftUI
import simd

// Build 144 (Kai): Anleitung zum Werkzeug. Im aufgeklappten Menü steht oben das Werkzeug unter dem Stift; der Knopf
// „Anleitung“ daneben öffnet rechts eine Spalte mit einer kurzen Animation in Schleife (ca. 4 s) und den drei
// Schritten – der gerade gezeigte ist hervorgehoben. Gezeichnet statt Video: bleibt scharf, folgt Hell/Dunkel und
// kostet keinen Speicher. Zuerst für KONSTR. (alle Ebenen, Achsen, Punkt) und die meistgenutzten Werkzeuge
// Extrudieren, Abrunden, Fasen, Verschieben.

enum GuideScene {
    case offsetPlane, midPlane, threePoints, normalToEdge, edgeAngle, parallelThroughPoint, onCurve
    case axisPick, axisTwoPoints, axisTwoPlanes, axisCylinder, axisNormalAtPoint, axisNormalToFace, point
    case extrude, fillet, chamfer, move
}

struct ToolGuide {
    let scene: GuideScene
    let steps: [String]
}

enum ToolGuides {
    static func guide(for item: TopMenuItem) -> ToolGuide? {
        switch item.id {
        case "plane.\(PlaneMethod.offset.rawValue)":
            return ToolGuide(scene: .offsetPlane, steps: ["Fläche oder Ebene antippen", "Am Pfeil ziehen oder Abstand eintippen",
                                                          "OK – die Ebene steht im Verlauf"])
        case "plane.\(PlaneMethod.midplane.rawValue)":
            return ToolGuide(scene: .midPlane, steps: ["Erste Fläche antippen", "Gegenüberliegende Fläche antippen",
                                                       "OK – die Ebene liegt genau in der Mitte"])
        case "plane.\(PlaneMethod.threePoints.rawValue)":
            return ToolGuide(scene: .threePoints, steps: ["Ersten Punkt antippen (Ecke, Kantenmitte …)",
                                                          "Zweiten und dritten Punkt antippen", "OK – Ebene durch alle drei"])
        case "plane.\(PlaneMethod.normalToEdge.rawValue)":
            return ToolGuide(scene: .normalToEdge, steps: ["Gerade Kante antippen", "Ebene entlang der Kante schieben (Position in %)",
                                                           "OK – darauf skizzieren oder schneiden"])
        case "plane.\(PlaneMethod.edgeAngle.rawValue)":
            return ToolGuide(scene: .edgeAngle, steps: ["Kante antippen (wird zur Drehachse)", "Winkel ziehen oder eintippen",
                                                        "OK – schräge Ebene durch die Kante"])
        case "plane.\(PlaneMethod.parallelThroughPoint.rawValue)":
            return ToolGuide(scene: .parallelThroughPoint, steps: ["Fläche oder Ebene antippen (gibt die Richtung)",
                                                                   "Punkt antippen, durch den sie gehen soll",
                                                                   "OK – parallele Ebene durch den Punkt"])
        case "plane.\(PlaneMethod.onCurve.rawValue)":
            return ToolGuide(scene: .onCurve, steps: ["Kante oder Kurve antippen (auch gebogen)", "Stelle auf der Kurve wählen",
                                                      "OK – Ebene steht quer zur Kurve"])
        case "axis.\(AxisMethod.pick.rawValue)":
            return ToolGuide(scene: .axisPick, steps: ["Gerade Kante oder Linie antippen", "Achse liegt auf der Kante",
                                                       "OK – für Drehen, Muster, Bewegung"])
        case "axis.\(AxisMethod.twoPoints.rawValue)":
            return ToolGuide(scene: .axisTwoPoints, steps: ["Ersten Punkt antippen", "Zweiten Punkt antippen",
                                                            "OK – Achse durch beide Punkte"])
        case "axis.\(AxisMethod.twoPlanes.rawValue)":
            return ToolGuide(scene: .axisTwoPlanes, steps: ["Erste Fläche oder Ebene antippen", "Zweite antippen",
                                                            "OK – Achse auf der Schnittlinie"])
        case "axis.\(AxisMethod.cylinder.rawValue)":
            return ToolGuide(scene: .axisCylinder, steps: ["Runde Fläche (Zylinder, Bohrung) antippen",
                                                           "Achse liegt in der Mitte", "OK – z. B. zum Drehen oder Kreismuster"])
        case "axis.\(AxisMethod.normalAtPoint.rawValue)":
            return ToolGuide(scene: .axisNormalAtPoint, steps: ["Ebene Fläche antippen", "Punkt auf der Fläche antippen",
                                                                "OK – Achse steht senkrecht darauf"])
        case "axis.normal":
            return ToolGuide(scene: .axisNormalToFace, steps: ["Fläche wählen", "Achse senkrecht durch die Flächenmitte",
                                                               "Sofort fertig – steht im Verlauf"])
        case ModelCommandID.constructPoint.rawValue:
            return ToolGuide(scene: .point, steps: ["Stelle im Modell antippen (Ecke, Mitte, Fläche)",
                                                    "Oder X/Y/Z eintippen", "OK – Punkt zum Fangen und Messen"])
        case ModelCommandID.extrude.rawValue:
            return ToolGuide(scene: .extrude, steps: ["Skizzenbereich oder Fläche antippen", "Am Pfeil ziehen oder Höhe eintippen",
                                                      "OK – neuer Körper, anfügen oder abziehen"])
        case ModelCommandID.fillet.rawValue:
            return ToolGuide(scene: .fillet, steps: ["Kante(n) antippen", "Am Pfeil ziehen oder Radius eintippen",
                                                     "OK – Kante ist abgerundet"])
        case ModelCommandID.chamfer.rawValue:
            return ToolGuide(scene: .chamfer, steps: ["Kante(n) antippen", "Am Pfeil ziehen oder Abstand eintippen",
                                                      "OK – Kante ist gefast"])
        case ModelCommandID.move.rawValue:
            return ToolGuide(scene: .move, steps: ["Körper antippen", "Am Pfeil ziehen (oder Ring zum Drehen)",
                                                   "OK – Körper steht an der neuen Stelle"])
        default:
            return nil
        }
    }
}

/// Spalte rechts im Menü: Animation + Schritte
struct ToolGuidePanel: View {
    let title: String
    let guide: ToolGuide
    let close: () -> Void

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4.5) / 4.5
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("SO GEHT'S")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(Color.secondary.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Anleitung schließen")
                }
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(2)
                Canvas { ctx, size in
                    GuideDrawing(context: ctx, size: size, t: t).draw(guide.scene)
                }
                .frame(height: 190)
                .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Animation: \(guide.steps.joined(separator: ", "))")
                let active = t < 0.34 ? 0 : (t < 0.72 ? 1 : 2)
                ForEach(guide.steps.indices, id: \.self) { k in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(k + 1)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(k == active ? Color.white : Color.accentColor)
                            .frame(width: 22, height: 22)
                            .background(k == active ? Color.accentColor : Color.accentColor.opacity(0.12), in: Circle())
                        Text(guide.steps[k])
                            .font(.system(size: 13, weight: k == active ? .semibold : .regular))
                            .foregroundStyle(k == active ? Color.primary : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .animation(.easeOut(duration: 0.2), value: active)
                }
            }
        }
        .padding(12)
        .frame(width: 290)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.secondary.opacity(0.15)))
    }
}

// MARK: Zeichnen

/// Kleine Isometrie: X nach rechts unten, Y nach links unten, Z nach oben. t = Phase 0…1 der Schleife.
private struct GuideDrawing {
    let context: GraphicsContext
    let size: CGSize
    let t: Double

    let blue = Color(red: 0.15, green: 0.39, blue: 0.92)
    let soft = Color(red: 0.58, green: 0.77, blue: 0.99)
    let line = Color.secondary.opacity(0.75)
    let fill = Color.secondary.opacity(0.10)

    /// Übergang 0…1 zwischen a und b (weich)
    func e(_ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Ein- und Ausblenden am Schleifenende
    var fade: Double { 1 - e(0.9, 1.0) }

    func p(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
        let s = min(size.width, size.height) / 150
        let cx = size.width / 2 - 8 * s, cy = size.height * 0.62
        return CGPoint(x: cx + (x - y) * 0.866 * s, y: cy + (x + y) * 0.5 * s - z * s)
    }

    func poly(_ points: [SIMD3<Double>], fill color: Color, stroke: Color? = nil, width: Double = 1.5, opacity: Double = 1) {
        guard let first = points.first else { return }
        var path = Path()
        path.move(to: p(first.x, first.y, first.z))
        for q in points.dropFirst() { path.addLine(to: p(q.x, q.y, q.z)) }
        path.closeSubpath()
        var c = context
        c.opacity = opacity
        c.fill(path, with: .color(color))
        if let stroke { c.stroke(path, with: .color(stroke), lineWidth: width) }
    }

    func seg(_ a: SIMD3<Double>, _ b: SIMD3<Double>, color: Color, width: Double = 1.5, dash: [CGFloat] = [], opacity: Double = 1) {
        var path = Path()
        path.move(to: p(a.x, a.y, a.z))
        path.addLine(to: p(b.x, b.y, b.z))
        var c = context
        c.opacity = opacity
        c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dash))
    }

    func dot(_ a: SIMD3<Double>, radius: Double = 4, color: Color? = nil, opacity: Double = 1) {
        let q = p(a.x, a.y, a.z)
        var c = context
        c.opacity = opacity
        c.fill(Path(ellipseIn: CGRect(x: q.x - radius, y: q.y - radius, width: 2 * radius, height: 2 * radius)),
               with: .color(color ?? blue))
    }

    /// Quader mit sichtbaren Kanten
    func box(_ o: SIMD3<Double>, _ s: SIMD3<Double>, top: Color? = nil, front: Color? = nil, side: Color? = nil,
             opacity: Double = 1) {
        let x0 = o.x, y0 = o.y, z0 = o.z, x1 = o.x + s.x, y1 = o.y + s.y, z1 = o.z + s.z
        poly([[x0, y1, z0], [x1, y1, z0], [x1, y1, z1], [x0, y1, z1]], fill: front ?? fill, stroke: line, opacity: opacity)
        poly([[x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1]], fill: side ?? fill.opacity(0.6), stroke: line, opacity: opacity)
        poly([[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]], fill: top ?? Color.secondary.opacity(0.05), stroke: line,
             opacity: opacity)
    }

    /// Stift: kommt an, tippt bei tapAt, geht wieder
    func pen(at a: SIMD3<Double>, tapAt: Double) {
        let appear = e(tapAt - 0.16, tapAt - 0.03), leave = e(tapAt + 0.08, tapAt + 0.2)
        let alpha = appear * (1 - leave)
        guard alpha > 0.01 else { return }
        let q = p(a.x, a.y, a.z)
        let offset = (1 - appear) * 28 + leave * 18
        let tip = CGPoint(x: q.x + offset, y: q.y - offset)
        var body = Path()
        body.move(to: tip)
        body.addLine(to: CGPoint(x: tip.x + 6, y: tip.y - 9))
        body.addLine(to: CGPoint(x: tip.x + 26, y: tip.y - 36))
        body.addLine(to: CGPoint(x: tip.x + 34, y: tip.y - 30))
        body.addLine(to: CGPoint(x: tip.x + 13, y: tip.y - 3))
        body.closeSubpath()
        var c = context
        c.opacity = alpha
        c.fill(body, with: .color(Color.primary.opacity(0.85)))
        c.fill(Path(ellipseIn: CGRect(x: tip.x - 2, y: tip.y - 2, width: 4, height: 4)), with: .color(.orange))
        // Antipp-Ring
        let ring = e(tapAt, tapAt + 0.12)
        if ring > 0, ring < 1 {
            let r = 4 + ring * 16
            var rc = context
            rc.opacity = 1 - ring
            rc.stroke(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r)), with: .color(blue), lineWidth: 2)
        }
    }

    func label(_ text: String, at a: SIMD3<Double>, opacity: Double) {
        guard opacity > 0.01 else { return }
        var c = context
        c.opacity = opacity
        let q = p(a.x, a.y, a.z)
        let resolved = c.resolve(Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white))
        let s = resolved.measure(in: CGSize(width: 200, height: 40))
        let rect = CGRect(x: q.x - s.width / 2 - 6, y: q.y - s.height / 2 - 3, width: s.width + 12, height: s.height + 6)
        c.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(blue))
        c.draw(resolved, at: q)
    }

    func arrow(from a: SIMD3<Double>, to b: SIMD3<Double>, opacity: Double) {
        guard opacity > 0.01 else { return }
        seg(a, b, color: blue, width: 2.5, opacity: opacity)
        let pa = p(a.x, a.y, a.z), pb = p(b.x, b.y, b.z)
        let d = CGVector(dx: pb.x - pa.x, dy: pb.y - pa.y)
        let len = max(hypot(d.dx, d.dy), 1e-6)
        let u = CGVector(dx: d.dx / len, dy: d.dy / len), n = CGVector(dx: -u.dy, dy: u.dx)
        var head = Path()
        head.move(to: CGPoint(x: pb.x + u.dx * 6, y: pb.y + u.dy * 6))
        head.addLine(to: CGPoint(x: pb.x - u.dx * 6 + n.dx * 6, y: pb.y - u.dy * 6 + n.dy * 6))
        head.addLine(to: CGPoint(x: pb.x - u.dx * 6 - n.dx * 6, y: pb.y - u.dy * 6 - n.dy * 6))
        head.closeSubpath()
        var c = context
        c.opacity = opacity
        c.fill(head, with: .color(blue))
    }

    // MARK: Szenen

    func draw(_ scene: GuideScene) {
        let f = fade
        switch scene {
        case .offsetPlane:
            let glow = e(0.25, 0.32) * f
            box([0, 0, 0], [70, 50, 30], top: soft.opacity(0.25 + 0.5 * glow))
            let h = 30 + 30 * e(0.38, 0.7)
            poly([[-6, -6, h], [76, -6, h], [76, 56, h], [-6, 56, h]], fill: soft.opacity(0.45), stroke: blue,
                 opacity: e(0.34, 0.42) * f)
            arrow(from: [35, 25, 30], to: [35, 25, h + 4], opacity: e(0.36, 0.44) * f * (1 - e(0.75, 0.85)))
            label("\(Int((h - 30).rounded())) mm", at: [70, 0, h + 10], opacity: e(0.45, 0.5) * f)
            pen(at: [35, 25, 30], tapAt: 0.26)
        case .midPlane:
            box([0, 0, 0], [12, 50, 40], side: soft.opacity(0.2 + 0.6 * e(0.2, 0.26) * f))
            box([68, 0, 0], [12, 50, 40], front: nil, side: nil)
            poly([[68, 0, 0], [68, 50, 0], [68, 50, 40], [68, 0, 40]], fill: soft.opacity(0.7 * e(0.42, 0.48) * f), stroke: line)
            poly([[40, -6, -4], [40, 56, -4], [40, 56, 46], [40, -6, 46]], fill: soft.opacity(0.5), stroke: blue,
                 opacity: e(0.52, 0.66) * f)
            label("Mitte", at: [40, 0, 54], opacity: e(0.6, 0.66) * f)
            pen(at: [12, 25, 20], tapAt: 0.2)
            pen(at: [68, 25, 20], tapAt: 0.44)
        case .threePoints:
            box([0, 0, 0], [70, 50, 30])
            let points: [SIMD3<Double>] = [[0, 50, 30], [70, 50, 0], [70, 0, 30]]
            for (k, q) in points.enumerated() {
                dot(q, radius: 4.5, opacity: e(0.16 + Double(k) * 0.14, 0.2 + Double(k) * 0.14) * f)
            }
            poly(points, fill: soft.opacity(0.55), stroke: blue, opacity: e(0.55, 0.68) * f)
            pen(at: points[0], tapAt: 0.18)
            pen(at: points[1], tapAt: 0.32)
            pen(at: points[2], tapAt: 0.46)
        case .normalToEdge:
            box([0, 0, 0], [80, 40, 35])
            seg([0, 40, 35], [80, 40, 35], color: blue, width: 1.5 + 3 * e(0.26, 0.32) * f, opacity: e(0.22, 0.3) * f + 0.0001)
            let x = 30 + 30 * e(0.48, 0.72)
            poly([[x, -8, -6], [x, 52, -6], [x, 52, 50], [x, -8, 50]], fill: soft.opacity(0.5), stroke: blue,
                 opacity: e(0.34, 0.44) * f)
            label("\(Int((x / 80 * 100).rounded())) %", at: [x, 52, 58], opacity: e(0.48, 0.52) * f)
            pen(at: [30, 40, 35], tapAt: 0.28)
        case .edgeAngle:
            box([0, 0, 0], [80, 40, 30])
            seg([0, 40, 30], [80, 40, 30], color: blue, width: 4, opacity: e(0.26, 0.32) * f)
            let a = e(0.45, 0.72) * Double.pi / 4
            let reach = 45.0
            let dy = -cos(a) * reach, dz = sin(a) * reach
            poly([[0, 40, 30], [80, 40, 30], [80, 40 + dy, 30 + dz], [0, 40 + dy, 30 + dz]], fill: soft.opacity(0.5),
                 stroke: blue, opacity: e(0.36, 0.44) * f)
            label("\(Int((a * 180 / .pi).rounded()))°", at: [80, 40 + dy, 30 + dz + 8], opacity: e(0.45, 0.5) * f)
            pen(at: [40, 40, 30], tapAt: 0.28)
        case .parallelThroughPoint:
            box([0, 0, 0], [70, 50, 50], top: soft.opacity(0.15 + 0.6 * e(0.2, 0.26) * f))
            let point: SIMD3<Double> = [70, 50, 22]
            dot(point, opacity: e(0.42, 0.46) * f)
            poly([[-6, -6, 22], [76, -6, 22], [76, 56, 22], [-6, 56, 22]], fill: soft.opacity(0.45), stroke: blue,
                 opacity: e(0.52, 0.66) * f)
            pen(at: [35, 25, 50], tapAt: 0.2)
            pen(at: point, tapAt: 0.44)
        case .onCurve:
            // Viertelbogen in der Grundebene
            var curve: [SIMD3<Double>] = []
            for k in 0...24 {
                let a = Double(k) / 24 * .pi / 2
                curve.append([cos(a) * 60, sin(a) * 60, 0])
            }
            for k in 1..<curve.count {
                seg(curve[k - 1], curve[k], color: k > 0 && e(0.24, 0.3) > 0 ? blue : line, width: 1.5 + 2 * e(0.24, 0.3) * f)
            }
            let a = (0.2 + 0.55 * e(0.42, 0.74)) * .pi / 2
            let c: SIMD3<Double> = [cos(a) * 60, sin(a) * 60, 0]
            let tangent: SIMD3<Double> = [-sin(a), cos(a), 0]
            let normal: SIMD3<Double> = [cos(a), sin(a), 0]
            let w = 18.0
            poly([c - normal * w, c + normal * w, c + normal * w + [0, 0, 36], c - normal * w + [0, 0, 36]],
                 fill: soft.opacity(0.5), stroke: blue, opacity: e(0.34, 0.44) * f)
            arrow(from: c + [0, 0, 18], to: c + tangent * 14 + [0, 0, 18], opacity: e(0.4, 0.46) * f * (1 - e(0.78, 0.86)))
            dot(c, opacity: e(0.3, 0.34) * f)
            pen(at: [cos(0.2 * .pi / 2) * 60, sin(0.2 * .pi / 2) * 60, 0], tapAt: 0.27)
        case .axisPick:
            box([0, 0, 0], [70, 45, 30])
            seg([70, 0, 0], [70, 0, 30], color: blue, width: 4, opacity: e(0.26, 0.32) * f)
            seg([70, 0, -25], [70, 0, 60], color: blue, width: 1.8, dash: [6, 4], opacity: e(0.42, 0.56) * f)
            label("Achse", at: [70, 0, 68], opacity: e(0.5, 0.56) * f)
            pen(at: [70, 0, 15], tapAt: 0.28)
        case .axisTwoPoints:
            let a: SIMD3<Double> = [0, 40, 0], b: SIMD3<Double> = [60, 0, 40]
            box([0, 0, 0], [60, 40, 40], opacity: 0.6)
            dot(a, opacity: e(0.16, 0.2) * f)
            dot(b, opacity: e(0.38, 0.42) * f)
            let d = b - a
            seg(a - d * 0.35, a - d * 0.35 + d * 1.7 * e(0.48, 0.7), color: blue, width: 2, dash: [6, 4], opacity: f)
            pen(at: a, tapAt: 0.18)
            pen(at: b, tapAt: 0.4)
        case .axisTwoPlanes:
            box([0, 0, 0], [70, 50, 35], top: soft.opacity(0.1 + 0.55 * e(0.18, 0.24) * f),
                front: Color.secondary.opacity(0.1).opacity(1), side: nil)
            poly([[0, 50, 0], [70, 50, 0], [70, 50, 35], [0, 50, 35]], fill: soft.opacity(0.65 * e(0.4, 0.46) * f), stroke: line)
            seg([-25, 50, 35], [95, 50, 35], color: blue, width: 2.2, dash: [6, 4], opacity: e(0.52, 0.66) * f)
            pen(at: [35, 25, 35], tapAt: 0.2)
            pen(at: [35, 50, 18], tapAt: 0.42)
        case .axisCylinder:
            let r = 22.0, h = 50.0
            var bottom: [SIMD3<Double>] = [], top: [SIMD3<Double>] = []
            for k in 0..<32 {
                let a = Double(k) / 32 * 2 * .pi
                bottom.append([cos(a) * r + 30, sin(a) * r + 20, 0])
                top.append([cos(a) * r + 30, sin(a) * r + 20, h])
            }
            poly(bottom, fill: fill, stroke: line)
            // Mantel: Umriss links/rechts
            seg([30 + r * cos(2.36), 20 + r * sin(2.36), 0], [30 + r * cos(2.36), 20 + r * sin(2.36), h], color: line)
            seg([30 + r * cos(-0.79), 20 + r * sin(-0.79), 0], [30 + r * cos(-0.79), 20 + r * sin(-0.79), h], color: line)
            poly(top, fill: soft.opacity(0.15 + 0.45 * e(0.26, 0.32) * f), stroke: line)
            seg([30, 20, -20], [30, 20, h + 25], color: blue, width: 2.2, dash: [6, 4], opacity: e(0.42, 0.58) * f)
            pen(at: [30 + r * cos(0.8), 20 + r * sin(0.8), 30], tapAt: 0.28)
        case .axisNormalAtPoint, .axisNormalToFace:
            box([0, 0, 0], [70, 50, 25], top: soft.opacity(0.15 + 0.5 * e(0.2, 0.26) * f))
            let q: SIMD3<Double> = scene == .axisNormalToFace ? [35, 25, 25] : [48, 18, 25]
            dot(q, opacity: e(scene == .axisNormalToFace ? 0.28 : 0.42, 0.46) * f)
            seg(q - [0, 0, 20], q + [0, 0, 60 * e(0.5, 0.68)], color: blue, width: 2.2, dash: [6, 4], opacity: f)
            pen(at: [20, 30, 25], tapAt: 0.2)
            if scene == .axisNormalAtPoint { pen(at: q, tapAt: 0.42) }
        case .point:
            box([0, 0, 0], [70, 50, 30], opacity: 0.7)
            let q: SIMD3<Double> = [70, 0, 30]
            dot(q, radius: 5, opacity: e(0.28, 0.32) * f)
            seg(q - [12, 0, 0], q + [12, 0, 0], color: blue, width: 1.5, opacity: e(0.3, 0.36) * f)
            seg(q - [0, 0, 12], q + [0, 0, 12], color: blue, width: 1.5, opacity: e(0.3, 0.36) * f)
            label("X 70 · Y 0 · Z 30", at: q + [0, 0, 24], opacity: e(0.45, 0.52) * f)
            pen(at: q, tapAt: 0.28)
        case .extrude:
            let h = 40 * e(0.4, 0.72)
            poly([[0, 0, 0], [70, 0, 0], [70, 50, 0], [0, 50, 0]], fill: soft.opacity(0.2 + 0.5 * e(0.24, 0.3) * f), stroke: blue)
            if h > 0.5 { box([0, 0, 0], [70, 50, h], top: soft.opacity(0.45), opacity: f) }
            arrow(from: [35, 25, h], to: [35, 25, h + 22], opacity: e(0.34, 0.4) * f * (1 - e(0.8, 0.88)))
            label("\(Int(h.rounded())) mm", at: [70, 0, h + 12], opacity: e(0.42, 0.48) * f)
            pen(at: [35, 25, 0], tapAt: 0.26)
        case .fillet, .chamfer:
            let r = 14 * e(0.42, 0.72) * f
            let chamfer = scene == .chamfer
            // Quader 80×50×36 mit bearbeiteter oberer Vorderkante (y = 50, z = 36)
            let x1 = 80.0, y1 = 50.0, z1 = 36.0
            var profile: [SIMD2<Double>] = [[0, 0], [y1, 0], [y1, z1 - r]]   // (y, z) im Querschnitt
            if r > 0.3 {
                if chamfer {
                    profile.append([y1 - r, z1])
                } else {
                    for k in 1...8 {
                        let a = Double(k) / 8 * .pi / 2
                        profile.append([y1 - r + r * cos(a), z1 - r + r * sin(a)])
                    }
                }
            }
            profile.append([0, z1])
            // Seitenfläche bei x = x1, oben, Vorderflächen
            poly(profile.map { [x1, $0.x, $0.y] }, fill: fill.opacity(0.6), stroke: line)
            poly([[0, 0, z1], [x1, 0, z1], [x1, y1 - r, z1], [0, y1 - r, z1]], fill: Color.secondary.opacity(0.05), stroke: line)
            poly([[0, y1, 0], [x1, y1, 0], [x1, y1, z1 - r], [0, y1, z1 - r]], fill: fill, stroke: line)
            if r > 0.3 {
                for k in 1..<profile.count - 2 where k >= 2 {
                    let a = profile[k], b = profile[k + 1]
                    poly([[0, a.x, a.y], [x1, a.x, a.y], [x1, b.x, b.y], [0, b.x, b.y]], fill: soft.opacity(0.45), stroke: nil)
                }
            }
            seg([0, y1, z1], [x1, y1, z1], color: blue, width: 4, opacity: e(0.26, 0.32) * (1 - e(0.42, 0.5)) * f)
            arrow(from: [40, y1 - r * 0.3, z1 - r * 0.3], to: [40, y1 + 6, z1 + 14], opacity: e(0.36, 0.42) * f * (1 - e(0.8, 0.88)))
            label(chamfer ? "\(Int(r.rounded())) mm" : "R \(Int(r.rounded()))", at: [x1, y1, z1 + 16], opacity: e(0.45, 0.5) * f)
            pen(at: [40, y1, z1], tapAt: 0.28)
        case .move:
            let dx = 40 * e(0.42, 0.74)
            box([0, 0, 0], [40, 40, 30], opacity: 0.25 * e(0.42, 0.5))
            box([dx, 0, 0], [40, 40, 30], top: soft.opacity(0.2 + 0.4 * e(0.24, 0.3) * f), opacity: f)
            arrow(from: [dx + 40, 20, 15], to: [dx + 62, 20, 15], opacity: e(0.32, 0.38) * f * (1 - e(0.8, 0.88)))
            label("\(Int(dx.rounded())) mm", at: [dx + 20, 0, 44], opacity: e(0.44, 0.5) * f)
            pen(at: [20, 20, 30], tapAt: 0.26)
        }
    }
}
