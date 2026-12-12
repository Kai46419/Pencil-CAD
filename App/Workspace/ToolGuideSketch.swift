import SwiftUI

// Build 148 (Kai): eigene Animation für jedes Skizzenwerkzeug und jede Variante (Draufsicht). Grau = vorhandene
// Geometrie, Blau = neu bzw. gewählt, Orange = Hilfspunkt/Bezug, Rot = fällt weg. Zuordnung: ToolGuideNamed.swift.

extension Sketch2D {
    typealias P = (Double, Double)

    func e(_ a: Double, _ b: Double) -> Double { drawing.e(a, b) }
    var f: Double { drawing.fade }
    var blue: Color { drawing.blue }
    var gray: Color { Color.secondary }
    var red: Color { drawing.red }
    var orange: Color { Color.orange }

    func ln(_ a: P, _ b: P, _ color: Color, _ width: Double = 2.2, dash: [CGFloat] = [], o: Double = 1) {
        guard o > 0.005 else { return }
        stroke(polyline([a, b], progress: 1), color, width, dash: dash, opacity: o)
    }

    func loop(_ pts: [P], _ color: Color, _ width: Double = 2.2, dash: [CGFloat] = [], o: Double = 1) {
        guard o > 0.005, pts.count > 1 else { return }
        stroke(polyline(pts, progress: 1, closed: true), color, width, dash: dash, opacity: o)
    }

    func circ(_ c: P, _ r: Double, _ color: Color, _ width: Double = 2.2, dash: [CGFloat] = [], o: Double = 1) {
        guard r > 0.05, o > 0.005 else { return }
        let m = q(c.0, c.1)
        let rr = Double(q(c.0 + r, c.1).x - m.x)
        stroke(Path(ellipseIn: CGRect(x: Double(m.x) - rr, y: Double(m.y) - rr, width: 2 * rr, height: 2 * rr)), color, width,
               dash: dash, opacity: o)
    }

    func pt(_ a: P, _ color: Color, r: Double = 3.5, o: Double = 1) {
        guard o > 0.005 else { return }
        let m = q(a.0, a.1)
        var c = context
        c.opacity = o
        c.fill(Path(ellipseIn: CGRect(x: Double(m.x) - r, y: Double(m.y) - r, width: 2 * r, height: 2 * r)), with: .color(color))
    }

    func fillPoly(_ pts: [P], _ color: Color, o: Double = 1) {
        guard o > 0.005, pts.count > 2 else { return }
        var path = Path()
        path.move(to: q(pts[0].0, pts[0].1))
        for p in pts.dropFirst() { path.addLine(to: q(p.0, p.1)) }
        path.closeSubpath()
        var c = context
        c.opacity = o
        c.fill(path, with: .color(color))
    }

    func arcPts(_ c: P, _ r: Double, _ a0: Double, _ a1: Double, n: Int = 24) -> [P] {
        var pts: [P] = []
        for k in 0...n {
            let a = a0 + (a1 - a0) * Double(k) / Double(n)
            pts.append((c.0 + cos(a) * r, c.1 + sin(a) * r))
        }
        return pts
    }

    func mix(_ a: P, _ b: P, _ k: Double) -> P { (a.0 + (b.0 - a.0) * k, a.1 + (b.1 - a.1) * k) }

    func rectPts(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [P] {
        [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    }

    func bezier(_ p0: P, _ p1: P, _ p2: P, _ p3: P, n: Int = 30) -> [P] {
        var pts: [P] = []
        for j in 0...n {
            let u = Double(j) / Double(n), v = 1 - u
            let b0 = v * v * v, b1 = 3 * v * v * u, b2 = 3 * v * u * u, b3 = u * u * u
            let x = b0 * p0.0 + b1 * p1.0 + b2 * p2.0 + b3 * p3.0
            let y = b0 * p0.1 + b1 * p1.1 + b2 * p2.1 + b3 * p3.1
            pts.append((x, y))
        }
        return pts
    }

    private func cr(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ u: Double) -> Double {
        let u2 = u * u, u3 = u2 * u
        let t1 = 2 * b
        let t2 = (c - a) * u
        let t3 = (2 * a - 5 * b + 4 * c - d) * u2
        let t4 = (3 * b - a - 3 * c + d) * u3
        return 0.5 * (t1 + t2 + t3 + t4)
    }

    /// Weiche Kurve genau durch die Punkte (Catmull-Rom)
    func catmull(_ pts: [P], n: Int = 16) -> [P] {
        guard pts.count > 1 else { return pts }
        var out: [P] = []
        for i in 0..<(pts.count - 1) {
            let p0 = pts[max(i - 1, 0)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[min(i + 2, pts.count - 1)]
            for j in 0..<n {
                let u = Double(j) / Double(n)
                out.append((cr(p0.0, p1.0, p2.0, p3.0, u), cr(p0.1, p1.1, p2.1, p3.1, u)))
            }
        }
        out.append(pts[pts.count - 1])
        return out
    }

    func slotPts(_ x0: Double, _ x1: Double, _ y: Double, _ w: Double) -> [P] {
        var pts: [P] = [(x0, y + w / 2), (x1, y + w / 2)]
        for j in 1...12 {
            let a = Double.pi / 2 - Double(j) / 12 * Double.pi
            pts.append((x1 + cos(a) * w / 2, y + sin(a) * w / 2))
        }
        pts.append((x0, y - w / 2))
        for j in 1...11 {
            let a = -Double.pi / 2 - Double(j) / 12 * Double.pi
            pts.append((x0 + cos(a) * w / 2, y + sin(a) * w / 2))
        }
        return pts
    }

    func starPts(_ c: P, _ outer: Double, _ inner: Double) -> [P] {
        var pts: [P] = []
        for j in 0..<10 {
            let a = Double(j) / 10 * 2 * Double.pi + Double.pi / 2
            let r = j % 2 == 0 ? outer : inner
            pts.append((c.0 + cos(a) * r, c.1 + sin(a) * r))
        }
        return pts
    }

    /// Stift tippt bei time auf die Stelle (kommt, Ring, geht)
    func tap(_ a: P, at time: Double) {
        let appear = e(time - 0.14, time - 0.03), leave = e(time + 0.06, time + 0.16)
        let alpha = appear * (1 - leave)
        if alpha > 0.01 {
            let off = (1 - appear) * 16 + leave * 10
            pen(a.0 + off, a.1 + off, opacity: alpha)
        }
        let k = e(time, time + 0.12)
        if k > 0, k < 1 {
            let m = q(a.0, a.1)
            let r = 4 + k * 14
            var c = context
            c.opacity = 1 - k
            c.stroke(Path(ellipseIn: CGRect(x: Double(m.x) - r, y: Double(m.y) - r, width: 2 * r, height: 2 * r)),
                     with: .color(blue), lineWidth: 2)
        }
    }

    /// Stift bleibt von from bis to an der (bewegten) Stelle – Ziehen
    func hold(_ a: P, from: Double, to: Double) {
        pen(a.0, a.1, opacity: e(from - 0.05, from) * (1 - e(to, to + 0.06)))
    }

    /// Farbe eines Elements: grau, ab time blau (angetippt)
    func picked(_ time: Double) -> Color { e(time, time + 0.05) > 0.5 ? blue : gray }

    // MARK: Szenen

    func drawNamed(_ key: String) {
        grid()
        switch key {
        case "s.finish":
            let pts = rectPts(-38, -28, 38, 22)
            fillPoly(pts, blue.opacity(0.2), o: e(0.4, 0.56) * f)
            loop(pts, blue, o: f)
            let b = q(-74, 48)
            let bx = Double(b.x), by = Double(b.y)
            var c = context
            c.opacity = f
            c.fill(Path(roundedRect: CGRect(x: bx - 11, y: by - 11, width: 22, height: 22), cornerRadius: 6), with: .color(.green))
            var check = Path()
            check.move(to: CGPoint(x: bx - 5, y: by))
            check.addLine(to: CGPoint(x: bx - 1, y: by + 4))
            check.addLine(to: CGPoint(x: bx + 6, y: by - 5))
            c.stroke(check, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            badge("Bereich fertig – extrudierbar", 0, -44, opacity: e(0.5, 0.58) * f)
            tap((-74, 48), at: 0.3)
        case "s.select":
            let on = e(0.24, 0.3)
            let dx = 24 * e(0.5, 0.76)
            ln((-60, -30), (-20, 30), gray)
            loop(rectPts(20, -35, 60, -5), gray)
            circ((-5 + dx, 12), 16, on > 0.5 ? blue : gray, 2.2 + on)
            pt((-5 + dx, 12), blue, o: on * f)
            tap((11, 12), at: 0.24)
            hold((11 + dx, 12), from: 0.46, to: 0.8)
        case "s.selBox":
            let k = e(0.22, 0.58)
            let a: P = (-62, 40)
            let b: P = mix(a, (22, -36), k)
            let done = e(0.58, 0.64)
            circ((-30, 10), 14, done > 0.5 ? blue : gray)
            ln((-45, -22), (5, -18), done > 0.5 ? blue : gray)
            loop(rectPts(38, -20, 70, 20), gray)
            if k > 0.01 {
                let frame: [P] = [a, (b.0, a.1), b, (a.0, b.1)]
                fillPoly(frame, blue.opacity(0.08), o: 1 - e(0.7, 0.8))
                loop(frame, blue, 1.3, dash: [4, 3], o: 1 - e(0.7, 0.8))
            }
            hold(b, from: 0.16, to: 0.62)
            badge("2 gewählt", -20, -48, opacity: done * f)
        case "s.selLasso":
            var lasso: [P] = []
            for j in 0...40 {
                let a = Double(j) / 40 * 2 * Double.pi + 2.4
                let r = 34 + 6 * sin(a * 3)
                lasso.append((-18 + cos(a) * r * 1.25, 2 + sin(a) * r))
            }
            let k = e(0.2, 0.6), done = e(0.6, 0.66)
            circ((-30, 12), 12, done > 0.5 ? blue : gray)
            loop(rectPts(-20, -22, 8, -2), done > 0.5 ? blue : gray)
            ln((54, -30), (76, 30), gray)
            stroke(polyline(lasso, progress: k), blue, 1.5, dash: [4, 3], opacity: 1 - e(0.72, 0.82))
            let tip = tipOf(lasso, progress: k, closed: false)
            hold(tip, from: 0.14, to: 0.62)
            badge("2 gewählt", -18, -54, opacity: done * f)
        case "s.rectCenter":
            let k = e(0.3, 0.7)
            let w = 44 * k, h = 28 * k
            pt((0, 0), blue, o: e(0.16, 0.2) * f)
            if k > 0.01 {
                loop(rectPts(-w, -h, w, h), blue, o: f)
                ln((-w, -h), (w, h), gray, 1, dash: [3, 3], o: 0.7 * f)
                ln((-w, h), (w, -h), gray, 1, dash: [3, 3], o: 0.7 * f)
            }
            badge("\(Int((2 * w).rounded())) × \(Int((2 * h).rounded()))", 0, h + 10, opacity: e(0.34, 0.4) * f)
            tap((0, 0), at: 0.18)
            hold((w, h), from: 0.3, to: 0.76)
        case "s.rect3":
            let a: P = (-45, -25), b: P = (30, -5)
            let k1 = e(0.26, 0.46), k2 = e(0.54, 0.76)
            let len = hypot(b.0 - a.0, b.1 - a.1)
            let nx = -(b.1 - a.1) / len, ny = (b.0 - a.0) / len
            let wd = 34 * k2
            pt(a, blue, o: e(0.14, 0.18) * f)
            if k2 > 0.01 {
                loop([a, b, (b.0 + nx * wd, b.1 + ny * wd), (a.0 + nx * wd, a.1 + ny * wd)], blue, o: f)
            } else {
                ln(a, mix(a, b, k1), blue, o: f)
            }
            tap(a, at: 0.16)
            tap(b, at: 0.46)
            hold((b.0 + nx * wd, b.1 + ny * wd), from: 0.54, to: 0.8)
        case "s.rectRound":
            let k = e(0.22, 0.5), r = 12 * e(0.56, 0.76)
            let sc = Double(q(1, 0).x - q(0, 0).x)
            let x0 = Double(q(-42, 0).x), yTop = Double(q(0, -26 + 52 * k).y)
            if k > 0.02 {
                stroke(Path(roundedRect: CGRect(x: x0, y: yTop, width: 84 * k * sc, height: 52 * k * sc), cornerRadius: r * sc),
                       blue, opacity: f)
            }
            badge("R \(Int(r.rounded()))", 30, 14, opacity: e(0.58, 0.62) * f)
            hold((-42 + 84 * k, -26 + 52 * k), from: 0.18, to: 0.52)
            hold((42 - r * 0.3, 26 - r * 0.3), from: 0.56, to: 0.8)
        case "s.circle2":
            let a: P = (-34, -12), b: P = (34, 12)
            let k = e(0.3, 0.62)
            let m = mix(a, b, k)
            let c: P = ((a.0 + m.0) / 2, (a.1 + m.1) / 2)
            let r = hypot(m.0 - a.0, m.1 - a.1) / 2
            pt(a, blue, o: e(0.16, 0.2) * f)
            circ(c, r, blue, o: f)
            if k > 0.01 { ln(a, m, gray, 1.2, dash: [4, 3], o: f) }
            pt(m, blue, o: e(0.6, 0.64) * f)
            badge("Ø \(Int((2 * r).rounded()))", c.0, c.1 + r + 9, opacity: e(0.34, 0.4) * f)
            tap(a, at: 0.18)
            hold(m, from: 0.3, to: 0.66)
        case "s.circle3":
            let angles: [Double] = [3.5, 1.4, -0.5]
            for (k, angle) in angles.enumerated() {
                let p: P = (cos(angle) * 32, sin(angle) * 32)
                let time = 0.16 + Double(k) * 0.16
                pt(p, blue, o: e(time, time + 0.04) * f)
                tap(p, at: time)
            }
            stroke(polyline(arcPts((0, 0), 32, 3.5, 3.5 - 2 * Double.pi, n: 48), progress: e(0.56, 0.78)), blue, opacity: f)
        case "s.circleTT":
            ln((-62, -34), (66, -34), picked(0.2))
            ln((-50, -46), (-50, 50), picked(0.38))
            let r = 12 + 20 * e(0.52, 0.76)
            circ((-50 + r, -34 + r), r, blue, o: e(0.44, 0.5) * f)
            pt((-50 + r, -34), blue, r: 3, o: e(0.46, 0.5) * f)
            pt((-50, -34 + r), blue, r: 3, o: e(0.46, 0.5) * f)
            badge("R \(Int(r.rounded()))", -50 + r, -34 + r, opacity: e(0.52, 0.56) * f)
            tap((20, -34), at: 0.2)
            tap((-50, 24), at: 0.38)
        case "s.circleTTT":
            let a: P = (-52, -38), b: P = (52, -38), c: P = (0, 46)
            ln(a, b, picked(0.16))
            ln(b, c, picked(0.3))
            ln(c, a, picked(0.44))
            circ((0, -9.03), 28.97 * e(0.54, 0.72), blue, o: f)
            tap((0, -38), at: 0.16)
            tap((26, 4), at: 0.3)
            tap((-26, 4), at: 0.44)
        case "s.arcCenter":
            let c: P = (0, -18)
            let r = 40.0
            let sweep = e(0.44, 0.76) * 2.3
            let end: P = (c.0 + cos(sweep) * r, c.1 + sin(sweep) * r)
            pt(c, blue, o: e(0.14, 0.18) * f)
            ln(c, (c.0 + r, c.1), gray, 1.2, dash: [4, 3], o: e(0.3, 0.34) * f)
            pt((c.0 + r, c.1), blue, o: e(0.3, 0.34) * f)
            if sweep > 0.01 {
                stroke(polyline(arcPts(c, r, 0, sweep), progress: 1), blue, opacity: f)
                ln(c, end, gray, 1.2, dash: [4, 3], o: f)
            }
            badge("\(Int((sweep * 180 / Double.pi).rounded()))°", c.0 + 14, c.1 + 10, opacity: e(0.46, 0.5) * f)
            tap(c, at: 0.16)
            tap((c.0 + r, c.1), at: 0.32)
            hold(end, from: 0.44, to: 0.8)
        case "s.arcTangent":
            ln((-62, -24), (-12, -24), gray)
            let radius = 34.0
            let sweep = e(0.36, 0.74) * 1.9
            let c: P = (-12, -24 + radius)
            let start = -Double.pi / 2
            if sweep > 0.01 { stroke(polyline(arcPts(c, radius, start, start + sweep), progress: 1), blue, opacity: f) }
            pt((-12, -24), blue, o: e(0.2, 0.24) * f)
            badge("tangential", -12, -38, opacity: e(0.3, 0.36) * f)
            let end: P = (c.0 + cos(start + sweep) * radius, c.1 + sin(start + sweep) * radius)
            tap((-12, -24), at: 0.22)
            hold(end, from: 0.36, to: 0.8)
        case "s.polyIn", "s.polyOut":
            let inscribed = key == "s.polyIn"
            let k = e(0.3, 0.7)
            let rc = 32 * k
            let rCorner = inscribed ? rc : rc / cos(Double.pi / 6)
            var pts: [P] = []
            for j in 0..<6 {
                let a = Double(j) / 6 * 2 * Double.pi + (inscribed ? 0 : Double.pi / 6)
                pts.append((cos(a) * rCorner, sin(a) * rCorner))
            }
            pt((0, 0), blue, o: e(0.14, 0.18) * f)
            if k > 0.02 {
                circ((0, 0), rc, gray, 1.2, dash: [4, 3], o: f)
                loop(pts, blue, o: f)
                ln((0, 0), (rc, 0), orange, 1.4, o: f)
            }
            badge(inscribed ? "Radius bis Ecke" : "Radius bis Kantenmitte", 0, -rCorner - 12, opacity: e(0.34, 0.4) * f)
            tap((0, 0), at: 0.16)
            hold((rc, 0), from: 0.3, to: 0.76)
        case "s.slotOverall":
            let k1 = e(0.26, 0.48), w = 22 * e(0.54, 0.74)
            let left = -42.0, right = -42 + 84 * k1
            pt((left, 0), blue, o: e(0.14, 0.18) * f)
            if w > 0.5, right - left > w + 1 {
                loop(slotPts(left + w / 2, right - w / 2, 0, w), blue, o: f)
            } else if k1 > 0.01 {
                ln((left, 0), (right, 0), blue, o: f)
            }
            let dimOn = e(0.3, 0.36) * f
            ln((left, 24), (right, 24), orange, 1.2, o: dimOn)
            ln((left, 0), (left, 28), orange, 1, o: dimOn)
            ln((right, 0), (right, 28), orange, 1, o: dimOn)
            badge("Gesamt \(Int((right - left).rounded()))", (left + right) / 2, 34, opacity: dimOn)
            tap((left, 0), at: 0.16)
            hold((right, 0), from: 0.26, to: 0.5)
            hold((0, w / 2), from: 0.54, to: 0.78)
        case "s.slotCenter":
            let half = 30 * e(0.26, 0.48), w = 22 * e(0.54, 0.74)
            pt((0, 0), orange, r: 4, o: e(0.14, 0.18) * f)
            if w > 0.5, half > 1 {
                loop(slotPts(-half, half, 0, w), blue, o: f)
            } else if half > 0.5 {
                ln((-half, 0), (half, 0), blue, o: f)
            }
            if half > 1 {
                pt((-half, 0), blue, r: 3, o: f)
                pt((half, 0), blue, r: 3, o: f)
            }
            badge("wächst von der Mitte", 0, -28, opacity: e(0.3, 0.36) * f)
            tap((0, 0), at: 0.16)
            hold((half, 0), from: 0.26, to: 0.5)
            hold((0, w / 2), from: 0.54, to: 0.78)
        case "s.splineControl":
            let cp: [P] = [(-50, -20), (-20, 38), (20, -38), (52, 18)]
            for (k, p) in cp.enumerated() {
                let time = 0.12 + Double(k) * 0.12
                let on = e(time, time + 0.04) * f
                pt(p, gray, r: 3.5, o: on)
                if k > 0 { ln(cp[k - 1], p, gray, 1.2, dash: [4, 3], o: on) }
                tap(p, at: time)
            }
            stroke(polyline(bezier(cp[0], cp[1], cp[2], cp[3]), progress: e(0.56, 0.8)), blue, opacity: f)
            badge("Kurve läuft zwischen den Punkten", 0, -54, opacity: e(0.62, 0.68) * f)
        case "s.splinePoints":
            let pts: [P] = [(-52, -18), (-22, 22), (10, -12), (46, 20)]
            let curve = catmull(pts)
            let grown = (e(0.3, 0.38) + e(0.46, 0.54) + e(0.62, 0.7)) / 3
            stroke(polyline(curve, progress: grown), blue, opacity: f)
            for (k, p) in pts.enumerated() {
                let time = 0.14 + Double(k) * 0.16
                pt(p, blue, o: e(time, time + 0.04) * f)
                tap(p, at: time)
            }
        case "s.splineFreehand":
            var rough: [P] = [], smooth: [P] = []
            for j in 0...60 {
                let x = -52 + Double(j) / 60 * 104
                let y = sin(x / 16) * 22
                smooth.append((x, y))
                rough.append((x, y + sin(Double(j) * 1.9) * 2.6 + cos(Double(j) * 0.83) * 1.8))
            }
            let k = e(0.16, 0.56), m = e(0.62, 0.76)
            stroke(polyline(rough, progress: k), gray, 2, opacity: (1 - m) * f)
            stroke(polyline(smooth, progress: 1), blue, 2.4, opacity: m * f)
            hold(tipOf(rough, progress: k, closed: false), from: 0.12, to: 0.58)
            badge("geglättet", 0, -40, opacity: m * f)
        case "s.splineInsert":
            let base: [P] = [(-52, -10), (-18, 16), (48, -6)]
            let baseCurve = catmull(base)
            let ins0 = baseCurve[24]
            let drag = 18 * e(0.5, 0.76)
            let ins: P = (ins0.0, ins0.1 + drag)
            let added = e(0.3, 0.34) > 0.5
            let curve = added ? catmull([base[0], base[1], ins, base[2]]) : baseCurve
            stroke(polyline(curve, progress: 1), blue, opacity: f)
            for p in base { pt(p, blue, o: f) }
            pt(ins, orange, r: 4, o: e(0.3, 0.34) * f)
            badge("neuer Punkt", ins.0, ins.1 + 14, opacity: e(0.32, 0.38) * f)
            tap(ins0, at: 0.3)
            hold(ins, from: 0.48, to: 0.8)
        case "s.ellipse":
            let a = 44 * e(0.26, 0.48), b = 24 * e(0.54, 0.76)
            pt((0, 0), blue, o: e(0.14, 0.18) * f)
            if a > 0.5 { ln((-a, 0), (a, 0), gray, 1.2, dash: [4, 3], o: f) }
            if b > 0.5 {
                var pts: [P] = []
                for j in 0..<48 {
                    let u = Double(j) / 48 * 2 * Double.pi
                    pts.append((cos(u) * a, sin(u) * b))
                }
                loop(pts, blue, o: f)
                ln((0, 0), (0, b), gray, 1.2, dash: [4, 3], o: f)
            }
            tap((0, 0), at: 0.16)
            hold((a, 0), from: 0.26, to: 0.5)
            hold((0, b), from: 0.54, to: 0.8)
        case "s.point":
            let pts: [P] = [(-30, -10), (24, 18)]
            for (k, p) in pts.enumerated() {
                let time = 0.22 + Double(k) * 0.3
                let on = e(time, time + 0.04) * f
                pt(p, blue, r: 4, o: on)
                ln((p.0 - 9, p.1), (p.0 + 9, p.1), blue, 1.2, o: on)
                ln((p.0, p.1 - 9), (p.0, p.1 + 9), blue, 1.2, o: on)
                tap(p, at: time)
            }
            badge("X 24 · Y 18", 24, 34, opacity: e(0.58, 0.64) * f)
        case "s.text":
            let full = "PencilCAD"
            let count = Int(e(0.3, 0.74) * Double(full.count) + 0.001)
            let shown = String(full.prefix(count))
            let m = q(-52, -4)
            var c = context
            c.opacity = f
            let resolved = c.resolve(Text(shown.isEmpty ? " " : shown).font(.system(size: 26, weight: .bold)).foregroundStyle(blue))
            c.draw(resolved, at: m, anchor: .leading)
            let width = shown.isEmpty ? 0 : Double(resolved.measure(in: CGSize(width: 400, height: 60)).width)
            if Int(t * 14) % 2 == 0, e(0.2, 0.24) > 0.5 {
                var caret = Path()
                caret.move(to: CGPoint(x: Double(m.x) + width + 2, y: Double(m.y) - 14))
                caret.addLine(to: CGPoint(x: Double(m.x) + width + 2, y: Double(m.y) + 14))
                c.stroke(caret, with: .color(blue), lineWidth: 2)
            }
            tap((-52, -4), at: 0.2)
            badge("Schrift · Höhe 10 mm", 0, -38, opacity: e(0.5, 0.56) * f)
        case "s.construction":
            loop(rectPts(-40, -26, 40, 26), blue)
            let k = e(0.36, 0.44)
            ln((-40, -26), (40, 26), blue, 2.2, o: (1 - k) * f)
            ln((-40, -26), (40, 26), orange, 1.6, dash: [6, 4], o: k * f)
            tap((0, 0), at: 0.24)
            badge("Hilfslinie – zählt nicht zum Bereich", 0, -44, opacity: e(0.46, 0.52) * f)
        case "s.splitAt":
            let k = e(0.36, 0.44), gap = 5 * e(0.5, 0.7)
            let s: P = (0, 8)
            let dx = 0.94, dy = 0.342
            ln((-55, -12), (s.0 - dx * gap, s.1 - dy * gap), k > 0.5 ? blue : gray)
            ln((s.0 + dx * gap, s.1 + dy * gap), (55, 28), k > 0.5 ? Color.teal : gray)
            pt(s, orange, r: 4, o: k * (1 - e(0.5, 0.6)) * f)
            tap(s, at: 0.3)
            badge("2 Stücke", 0, -24, opacity: e(0.56, 0.62) * f)
        case "s.break":
            let gone = e(0.5, 0.6)
            ln((-58, 0), (-14, 0), gray)
            ln((18, 0), (58, 0), gray)
            ln((-14, 0), (18, 0), gone > 0.01 ? red : gray, 2.2 + gone, o: 1 - gone)
            pt((-14, 0), orange, o: e(0.2, 0.24) * f)
            pt((18, 0), orange, o: e(0.38, 0.42) * f)
            tap((-14, 0), at: 0.2)
            tap((18, 0), at: 0.38)
            badge("Stück dazwischen entfernt", 0, -24, opacity: gone * f)
        case "s.extend":
            ln((40, -40), (40, 40), gray)
            let end = -5 + 45 * e(0.36, 0.66)
            ln((-55, 0), (-5, 0), gray)
            ln((-5, 0), (end, 0), blue, o: f)
            pt((40, 0), blue, o: e(0.66, 0.7) * f)
            tap((-10, 0), at: 0.26)
            badge("bis zur nächsten Kurve", -8, -24, opacity: e(0.4, 0.46) * f)
        case "s.fillet", "s.chamfer":
            let round = key == "s.fillet"
            let r = 18 * e(0.4, 0.72)
            ln((-50, -26), (32 - r, -26), gray)
            ln((32, -26 + r), (32, 38), gray)
            if r > 0.3 {
                if round {
                    stroke(polyline(arcPts((32 - r, -26 + r), r, -Double.pi / 2, 0), progress: 1), blue, opacity: f)
                } else {
                    ln((32 - r, -26), (32, -26 + r), blue, o: f)
                }
                ln((32 - r, -26), (32, -26), red, 1, dash: [3, 3], o: 0.6 * f)
                ln((32, -26), (32, -26 + r), red, 1, dash: [3, 3], o: 0.6 * f)
            }
            badge(round ? "R \(Int(r.rounded()))" : "\(Int(r.rounded())) × 45°", 4, 4, opacity: e(0.44, 0.5) * f)
            tap((32, -26), at: 0.26)
        case "s.scale":
            let k = 1 + 0.6 * e(0.44, 0.74)
            let o0: P = (-46, -30)
            let shape: [P] = [(0, 0), (40, 0), (40, 24), (20, 36), (0, 24)]
            var before: [P] = [], after: [P] = []
            for p in shape {
                before.append((o0.0 + p.0, o0.1 + p.1))
                after.append((o0.0 + p.0 * k, o0.1 + p.1 * k))
            }
            loop(before, gray, 1.2, dash: [3, 3], o: e(0.44, 0.5) * f)
            loop(after, blue, o: f)
            pt(o0, orange, r: 4, o: e(0.3, 0.34) * f)
            badge(String(format: "× %.1f", k), o0.0 + 20 * k, o0.1 + 36 * k + 10, opacity: e(0.46, 0.5) * f)
            tap((o0.0 + 20, o0.1), at: 0.16)
            tap(o0, at: 0.32)
            hold((o0.0 + 40 * k, o0.1 + 24 * k), from: 0.44, to: 0.78)
        case "s.bridge":
            ln((-62, -31), (-22, -12), picked(0.18))
            ln((24, 14), (62, 2), picked(0.34))
            let bridge = bezier((-22, -12), (-5.7, -4.3), (6.9, 19.7), (24, 14))
            stroke(polyline(bridge, progress: e(0.48, 0.74)), orange, 2.4, opacity: f)
            tap((-42, -21.5), at: 0.18)
            tap((43, 8), at: 0.34)
            badge("weicher Übergang", 0, -38, opacity: e(0.62, 0.68) * f)
        case "s.delete":
            let k = e(0.3, 0.36), gone = e(0.48, 0.66)
            ln((-58, -28), (-10, 30), gray)
            loop(rectPts(26, -34, 64, -4), gray)
            circ((8, 14), 15, k > 0.5 ? red : gray, 2.2 + k, o: 1 - gone)
            tap((23, 14), at: 0.26)
            badge("gelöscht", 8, 14, opacity: gone * (1 - e(0.8, 0.88)) * f)
        case "s.mirror":
            let shape: [P] = [(-58, -28), (-22, -28), (-22, -8), (-40, -8), (-40, 26), (-58, 26)]
            var mirrored: [P] = []
            for p in shape { mirrored.append((-p.0, p.1)) }
            loop(shape, picked(0.18))
            ln((0, -46), (0, 46), e(0.36, 0.4) > 0.5 ? orange : gray, 1.5, dash: [8, 4, 2, 4])
            loop(mirrored, blue, o: e(0.5, 0.7) * f)
            tap((-40, 10), at: 0.18)
            tap((0, 20), at: 0.36)
        case "s.circPattern":
            pt((0, 0), orange, r: 4, o: e(0.3, 0.34) * f)
            circ((0, 0), 32, gray, 1, dash: [3, 4], o: e(0.4, 0.46) * 0.7 * f)
            for j in 0..<6 {
                let a = Double(j) / 6 * 2 * Double.pi + Double.pi / 2
                let time = 0.42 + Double(j) * 0.06
                let on = j == 0 ? 1.0 : e(time, time + 0.06) * f
                circ((cos(a) * 32, sin(a) * 32), 8, j == 0 ? picked(0.18) : blue, o: on)
            }
            tap((8, 32), at: 0.18)
            tap((0, 0), at: 0.32)
            badge("6 ×", 0, -52, opacity: e(0.46, 0.52) * f)
        case "s.rectPattern":
            for j in 0..<2 {
                for i in 0..<4 {
                    let first = i == 0 && j == 0
                    let time = 0.36 + Double(i + j * 4) * 0.05
                    let on = first ? 1.0 : e(time, time + 0.06) * f
                    let x = -54 + Double(i) * 30, y = -24 + Double(j) * 34
                    loop(rectPts(x, y, x + 16, y + 16), first ? picked(0.18) : blue, o: on)
                }
            }
            ln((-46, -36), (56, -36), orange, 1.2, o: e(0.3, 0.36) * f)
            ln((-64, -16), (-64, 30), orange, 1.2, o: e(0.3, 0.36) * f)
            badge("4 × 2 · Abstand 30", 0, 46, opacity: e(0.4, 0.46) * f)
            tap((-46, -16), at: 0.18)
        case "s.shapes":
            for j in 0..<3 {
                let b = q(-70, 30 - Double(j) * 30)
                var c = context
                c.opacity = f
                c.fill(Path(roundedRect: CGRect(x: Double(b.x) - 14, y: Double(b.y) - 14, width: 28, height: 28), cornerRadius: 6),
                       with: .color(j == 1 ? blue.opacity(0.12 + 0.3 * e(0.24, 0.3)) : Color.secondary.opacity(0.1)))
            }
            circ((-70, 30), 6, gray, 1.5)
            loop(starPts((-70, 0), 7, 3.2), gray, 1.5)
            loop(rectPts(-76, -34, -64, -26), gray, 1.5)
            let k = e(0.36, 0.62)
            if k > 0.02 { loop(starPts((14, 0), 34 * k, 15 * k), blue, o: f) }
            tap((-70, 0), at: 0.26)
            badge("Stern · 5 Zacken", 14, -48, opacity: e(0.5, 0.56) * f)
        case "s.project":
            let body = rectPts(-48, -32, 48, 32)
            fillPoly(body, Color.secondary.opacity(0.14))
            loop(body, gray, 1, o: 0.6)
            circ((14, 0), 13, gray, 1, o: 0.6)
            stroke(polyline(body, progress: e(0.34, 0.66), closed: true), Color.purple, 2.4, opacity: f)
            circ((14, 0), 13, Color.purple, 2.4, o: e(0.66, 0.74) * f)
            tap((0, -32), at: 0.24)
            badge("Umriss des Körpers als Bezug", 0, 46, opacity: e(0.44, 0.5) * f)
        case "s.sectionCurve":
            circ((0, 0), 36, gray, 1, dash: [4, 3], o: 0.7)
            circ((0, 0), 16, gray, 1, dash: [4, 3], o: 0.7)
            for j in 0..<24 {
                let a = Double(j) / 24 * 2 * Double.pi
                ln((cos(a) * 19, sin(a) * 19), (cos(a + 0.25) * 33, sin(a + 0.25) * 33), orange, 1, o: e(0.5, 0.62) * 0.8 * f)
            }
            stroke(polyline(arcPts((0, 0), 36, 0, 2 * Double.pi, n: 48), progress: e(0.3, 0.6)), Color.purple, 2.4, opacity: f)
            stroke(polyline(arcPts((0, 0), 16, 0, 2 * Double.pi, n: 32), progress: e(0.46, 0.66)), Color.purple, 2.4, opacity: f)
            badge("Schnitt Körper / Skizzenebene", 0, -52, opacity: e(0.4, 0.46) * f)
            tap((60, 46), at: 0.2)
        case "s.imageFile":
            drawing.fileCard("PDF", at: q(-66, 28), opacity: e(0.06, 0.14) * f)
            let k = e(0.34, 0.52)
            fillPoly(rectPts(-30, -34, 62, 34), orange.opacity(0.18), o: k * f)
            loop(rectPts(-16, -18, 40, 14), orange, 1.3, o: k * f)
            circ((12, -2), 9, orange, 1.3, o: k * f)
            tap((-66, 28), at: 0.2)
            stroke(polyline([(-16, -26), (40, -26)], progress: e(0.6, 0.72)), blue, 1.8, opacity: f)
            badge("56 mm", 12, -36, opacity: e(0.72, 0.78) * f)
        case "s.camera":
            let taken = e(0.44, 0.56)
            for sx in [-1.0, 1.0] {
                for sy in [-1.0, 1.0] {
                    ln((sx * 54, sy * 36), (sx * 42, sy * 36), Color.primary, 2.5, o: (1 - taken) * f)
                    ln((sx * 54, sy * 36), (sx * 54, sy * 24), Color.primary, 2.5, o: (1 - taken) * f)
                }
            }
            pt((0, -52), Color.primary.opacity(0.8), r: 9, o: (1 - taken) * f)
            tap((0, -52), at: 0.32)
            fillPoly(rectPts(-90, -70, 90, 70), Color.white, o: e(0.32, 0.36) * (1 - e(0.36, 0.46)) * 0.9)
            fillPoly(rectPts(-50, -32, 50, 32), orange.opacity(0.18), o: taken * f)
            loop([(-30, -16), (26, -18), (28, 14), (-28, 16)], orange, 1.4, o: taken * f)
            stroke(polyline([(-30, -16), (26, -18), (28, 14), (-28, 16)], progress: e(0.64, 0.86), closed: true), blue, 2.2,
                   opacity: f)
            badge("nachzeichnen", 0, 44, opacity: e(0.66, 0.72) * f)
        case "s.measure":
            ln((-55, -30), (-55, 34), picked(0.18))
            circ((30, 4), 16, picked(0.36))
            pt((30, 4), blue, r: 3, o: e(0.36, 0.4) * f)
            ln((-55, 4), (30, 4), orange, 1.4, dash: [4, 3], o: e(0.46, 0.54) * f)
            badge("85,0 mm", -12, 14, opacity: e(0.52, 0.58) * f)
            tap((-55, 20), at: 0.18)
            tap((42, 14), at: 0.36)
        case "s.cCollinear":
            let k = e(0.46, 0.68)
            ln((-60, -8), (-10, -8), picked(0.18))
            ln(mix((8, 14), (8, -8), k), mix((56, 26), (56, -8), k), picked(0.34))
            ln((-10, -8), (8, -8), gray, 1, dash: [3, 3], o: k * f)
            tap((-35, -8), at: 0.18)
            tap((32, 20), at: 0.34)
            badge("auf einer Geraden", 0, -26, opacity: e(0.66, 0.72) * f)
        case "s.cPerp":
            let k = e(0.46, 0.68)
            ln((-55, -22), (45, -22), picked(0.18))
            let ang = (55 + 35 * k) * Double.pi / 180
            ln((-10, -22), (-10 + cos(ang) * 56, -22 + sin(ang) * 56), picked(0.34))
            stroke(polyline([(-10, -12), (0, -12), (0, -22)], progress: 1), blue, 1.3, opacity: e(0.66, 0.72) * f)
            tap((20, -22), at: 0.18)
            tap((8, 4), at: 0.34)
            badge("90°", 16, -6, opacity: e(0.66, 0.72) * f)
        case "s.cTangent":
            let k = e(0.46, 0.68)
            circ((10, 8), 24, picked(0.18))
            let y = -40 + 24 * k
            ln((-58, y), (58, y), picked(0.34))
            pt((10, -16), blue, r: 3.5, o: e(0.66, 0.7) * f)
            tap((34, 8), at: 0.18)
            tap((-30, -40), at: 0.34)
            badge("berührt ohne Knick", 10, -30, opacity: e(0.68, 0.74) * f)
        case "s.cCoincident":
            let k = e(0.46, 0.68)
            ln((-58, -20), (-8, 4), picked(0.18))
            let end = mix((14, 26), (-8, 4), k)
            ln(end, (56, 10), picked(0.34))
            pt((-8, 4), blue, o: f)
            pt(end, orange, o: (1 - e(0.66, 0.7)) * f)
            tap((-8, 4), at: 0.18)
            tap((14, 26), at: 0.34)
            badge("Punkte fallen zusammen", 0, -34, opacity: e(0.66, 0.72) * f)
        case "s.cMidpoint":
            let k = e(0.46, 0.68)
            ln((-50, -24), (50, -24), picked(0.34))
            let end = mix((28, 2), (0, -24), k)
            ln(end, (10, 42), picked(0.18))
            pt(end, orange, o: f)
            loop([(-5, -32), (5, -32), (0, -24)], blue, 1.5, o: e(0.66, 0.72) * f)
            tap((28, 2), at: 0.18)
            tap((-24, -24), at: 0.34)
            badge("genau in der Mitte", 0, -44, opacity: e(0.66, 0.72) * f)
        case "s.cConcentric":
            let k = e(0.46, 0.68)
            circ((-8, 0), 30, picked(0.18))
            let c = mix((24, 14), (-8, 0), k)
            circ(c, 13, picked(0.34))
            pt((-8, 0), blue, r: 3, o: f)
            pt(c, orange, r: 3, o: (1 - e(0.66, 0.7)) * f)
            tap((-8, 30), at: 0.18)
            tap((24, 27), at: 0.34)
            badge("gleicher Mittelpunkt", -8, -44, opacity: e(0.66, 0.72) * f)
        case "s.cHV":
            let k1 = e(0.3, 0.46), k2 = e(0.6, 0.76)
            let a1 = 18 * (1 - k1) * Double.pi / 180
            ln((-58, -20), (-58 + cos(a1) * 58, -20 + sin(a1) * 58), picked(0.18))
            let a2 = (90 - 20 * (1 - k2)) * Double.pi / 180
            ln((34, -32), (34 + cos(a2) * 60, -32 + sin(a2) * 60), picked(0.48))
            badge("waagerecht", -30, -34, opacity: e(0.44, 0.5) * f)
            badge("senkrecht", 34, 38, opacity: e(0.74, 0.8) * f)
            tap((-30, -12), at: 0.18)
            tap((40, 0), at: 0.48)
        case "s.cEqual":
            let k = e(0.46, 0.68)
            ln((-50, 14), (30, 14), picked(0.18))
            let len = 44 + 36 * k
            ln((-50, -18), (-50 + len, -18), picked(0.34))
            let mark = e(0.66, 0.72) * f
            for m in [(-10.0, 14.0), (-50 + len / 2, -18.0)] {
                ln((m.0 - 2, m.1 - 5), (m.0 - 2, m.1 + 5), blue, 1.4, o: mark)
                ln((m.0 + 2, m.1 - 5), (m.0 + 2, m.1 + 5), blue, 1.4, o: mark)
            }
            tap((-10, 14), at: 0.18)
            tap((-30, -18), at: 0.34)
            badge("80 = \(Int(len.rounded()))", 0, -38, opacity: e(0.46, 0.5) * f)
        case "s.cEqualAngle":
            let k = e(0.46, 0.68)
            let o0: P = (-40, -32)
            let top = 70.0 * Double.pi / 180
            let mid = (20 + 15 * k) * Double.pi / 180
            ln(o0, (o0.0 + 90, o0.1), gray)
            ln(o0, (o0.0 + cos(top) * 80, o0.1 + sin(top) * 80), picked(0.18))
            ln(o0, (o0.0 + cos(mid) * 86, o0.1 + sin(mid) * 86), picked(0.34))
            let mark = e(0.66, 0.72) * f
            stroke(polyline(arcPts(o0, 26, 0, mid), progress: 1), blue, 1.4, opacity: mark)
            stroke(polyline(arcPts(o0, 32, mid, top), progress: 1), blue, 1.4, opacity: mark)
            tap((o0.0 + cos(top) * 50, o0.1 + sin(top) * 50), at: 0.18)
            tap((o0.0 + cos(mid) * 60, o0.1 + sin(mid) * 60), at: 0.34)
            badge("35° = 35°", 34, 34, opacity: mark)
        case "s.cSymmetric":
            let k = e(0.56, 0.76)
            ln((0, -46), (0, 46), e(0.46, 0.5) > 0.5 ? orange : gray, 1.5, dash: [8, 4, 2, 4])
            circ((-34, 6), 12, picked(0.16))
            let c = mix((50, -16), (34, 6), k)
            circ(c, 12, picked(0.3))
            ln((-34, 6), c, gray, 1, dash: [3, 3], o: e(0.74, 0.8) * f)
            tap((-34, 18), at: 0.16)
            tap((50, -4), at: 0.3)
            tap((0, 30), at: 0.44)
            badge("gespiegelt zur Mittellinie", 0, -54, opacity: e(0.74, 0.8) * f)
        case "s.cLock":
            let a: P = (-36, -14)
            let drag = e(0.46, 0.78)
            let b: P = (30 + 16 * sin(drag * Double.pi * 2), 10 + 22 * sin(drag * Double.pi))
            ln(a, b, blue)
            pt(a, blue, r: 4)
            // Schloss über dem verankerten Punkt
            let m = q(a.0, a.1 + 16)
            let mx = Double(m.x), my = Double(m.y)
            var c = context
            c.opacity = e(0.24, 0.3) * f
            c.fill(Path(roundedRect: CGRect(x: mx - 7, y: my - 3, width: 14, height: 11), cornerRadius: 2.5), with: .color(orange))
            var shackle = Path()
            shackle.move(to: CGPoint(x: mx - 4, y: my - 3))
            shackle.addQuadCurve(to: CGPoint(x: mx + 4, y: my - 3), control: CGPoint(x: mx, y: my - 14))
            c.stroke(shackle, with: .color(orange), lineWidth: 2.2)
            tap(a, at: 0.2)
            hold(b, from: 0.44, to: 0.82)
            badge("bleibt stehen", a.0, a.1 - 14, opacity: e(0.5, 0.56) * f)
        case "s.detach":
            let k = e(0.4, 0.66)
            ln((-52, -26), (-4, 6), gray)
            let s = mix((-4, 6), (10, 22), k)
            ln(s, (s.0 + 52, s.1 - 26), blue)
            pt((-4, 6), blue, o: f)
            pt(s, orange, o: k * f)
            tap((-4, 6), at: 0.26)
            badge("Verbindung gelöst", 10, -38, opacity: e(0.6, 0.66) * f)
        case "s.showBadges", "s.showDims":
            let dims = key == "s.showDims"
            let on = e(0.3, 0.38) * (1 - e(0.68, 0.76)) * f
            loop(rectPts(-40, -26, 40, 22), blue)
            if dims {
                ln((-40, -36), (40, -36), orange, 1.2, o: on)
                ln((-40, -26), (-40, -40), orange, 1, o: on)
                ln((40, -26), (40, -40), orange, 1, o: on)
                badge("80", 0, -36, opacity: on)
                ln((50, -26), (50, 22), orange, 1.2, o: on)
                badge("48", 50, -2, opacity: on)
            } else {
                badge("∥", 0, 30, opacity: on)
                badge("∥", 0, -34, opacity: on)
                badge("⊥", 48, -2, opacity: on)
                badge("⊥", -48, -2, opacity: on)
            }
            drawing.eye(at: q(-74, 48), slash: 0, opacity: f)
            tap((-74, 48), at: 0.28)
            tap((-74, 48), at: 0.66)
        default:
            loop(rectPts(-40, -26, 40, 26), blue, o: f)
        }
    }
}
