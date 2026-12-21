import Foundation
import simd

// Build 196 (Kai: „Zahnrad“ – zweiter der vierzehn Generatoren): Stirnräder mit Evolventenverzahnung, einzeln, als
// Paar im Eingriff oder mit Zahnstange.
//
// Das Zahnprofil wird gerechnet, nicht gezeichnet: Evolvente aus Modul, Zähnezahl und Eingriffswinkel, mit
// Profilverschiebung bei wenigen Zähnen (kein Unterschnitt) und Flankenspiel für den 3D-Druck. Jede Flanke besteht
// aus zwei Kreisbögen durch fünf Punkte der Evolvente (Abweichung im Tausendstel-Bereich), dazu Kopfbogen, Fußbogen
// und Fußrundung. Das ganze Rad ist EIN Profil mit der Bohrung als Loch, einmal extrudiert.
//
// Alle Maße in mm; die Räder liegen flach, Rad 1 mit der Mitte unten auf origin.

/// Was erzeugt wird
enum GearMode: String, CaseIterable, Identifiable {
    case single = "Ein Rad"
    case pair = "Radpaar"
    case rack = "Rad + Zahnstange"

    var id: Self { self }
}

/// Form der Bohrung
enum GearBore: String, CaseIterable, Identifiable {
    case none = "Ohne"
    case round = "Rund"
    case flat = "D-Welle"
    case hex = "Sechskant"

    var id: Self { self }
}

/// Maße und Wahl des Zahnrad-Generators
struct GearSpec: Equatable {
    var mode: GearMode = .pair
    var module: Double = 1.5
    var teeth = 20
    var teeth2 = 40
    /// Eingriffswinkel in Grad
    var pressure: Double = 20
    var width: Double = 8
    /// Flankenspiel je Rad (am Teilkreis gemessen)
    var backlash: Double = 0.15
    var bore: GearBore = .round
    var boreSize: Double = 5
    var boreSize2: Double = 5
    /// Höhe der Nabe über dem Rad (0 = keine)
    var hub: Double = 0
    /// Zahnstange: Zähnezahl und Höhe des Rückens unter dem Zahnfuß
    var rackTeeth = 12
    var rackBack: Double = 6
    /// Räder im Eingriff zeigen (sonst mit Abstand nebeneinander)
    var meshed = true

    /// Durchmesser der Nabe um eine Bohrung
    func hubDiameter(bore size: Double) -> Double { max(size + 8, 12) }
}

/// Ein Stirnrad: Kenngrößen und Profil
struct GearProfile {
    let module: Double
    let teeth: Int
    /// Eingriffswinkel im Bogenmaß
    let alpha: Double
    /// Profilverschiebungsfaktor (bei wenigen Zähnen größer 0, damit kein Unterschnitt entsteht)
    let shift: Double
    /// Radien: Teilkreis, Grundkreis, Kopfkreis, Fußkreis
    let pitch: Double
    let base: Double
    var tip: Double
    let root: Double
    /// Halber Winkel der Zahndicke am Teilkreis
    let halfPitchAngle: Double
    /// Fußrundung: Radius, Radius des Übergangs zur Flanke, Beginn der Evolvente, Winkel der Flanke dort, Winkel
    /// des Übergangs zum Fußkreis
    var fillet: Double = 0
    var filletTop: Double = 0
    var flankStart: Double = 0
    var flankAngle: Double = 0
    var rootAngle: Double = 0

    static func involute(_ angle: Double) -> Double { tan(angle) - angle }

    init(module: Double, teeth: Int, pressure: Double, backlash: Double) {
        self.module = module
        self.teeth = teeth
        alpha = pressure * Double.pi / 180
        // Unter der Grenzzähnezahl (17 bei 20°) wird das Profil nach außen verschoben
        let least: Double = 2 / (sin(alpha) * sin(alpha))
        shift = max(0, (least - Double(teeth)) / least)
        pitch = module * Double(teeth) / 2
        base = pitch * cos(alpha)
        tip = pitch + module * (1 + shift)
        root = pitch - module * (1.25 - shift)
        let thickness: Double = module * (Double.pi / 2 + 2 * shift * tan(alpha)) - backlash
        halfPitchAngle = thickness / (2 * pitch)
        // Spitzer Zahn: Kopf kürzen, bis der Zahn am Kopf noch 0,25 × Modul dick ist
        if halfAngle(at: tip) * tip * 2 < 0.25 * module {
            var low: Double = pitch
            var high: Double = tip
            for _ in 0..<60 {
                let middle: Double = (low + high) / 2
                if halfAngle(at: middle) * middle * 2 < 0.25 * module { high = middle } else { low = middle }
            }
            tip = low
        }
        // Fußrundung so groß wie möglich (0,3 × Modul), kleiner, wenn die Lücke am Fuß zu eng ist
        var radius: Double = 0.3 * module
        let limit: Double = Double.pi / Double(teeth)
        while true {
            let top: Double = ((root + radius) * (root + radius) - radius * radius).squareRoot()
            let start: Double = max(base, top)
            let angle: Double = halfAngle(at: start)
            let turn: Double = angle + asin(radius / (root + radius))
            fillet = radius
            filletTop = top
            flankStart = start
            flankAngle = angle
            rootAngle = min(turn, limit)
            if turn < limit - 1e-4 || radius < 0.02 * module { break }
            radius *= 0.85
        }
    }

    /// Halber Winkel der Zahndicke auf dem Radius radius (ab dem Grundkreis)
    func halfAngle(at radius: Double) -> Double {
        let r: Double = max(radius, base)
        let angle: Double = acos(min(1, base / r))
        return halfPitchAngle + Self.involute(alpha) - Self.involute(angle)
    }

    /// Profil für PCKShape.prism(profileWires:): gegen den Uhrzeigersinn um center, in der Ebene z = center.z.
    /// rotation dreht das Rad (0 = ein Zahn zeigt nach +X).
    func wire(center: SIMD3<Double>, rotation: Double) -> [NSNumber] {
        var code: [NSNumber] = []
        func polar(_ radius: Double, _ angle: Double) -> SIMD2<Double> {
            SIMD2<Double>(radius * cos(angle + rotation), radius * sin(angle + rotation))
        }
        func add(_ kind: Int, _ points: [SIMD2<Double>]) {
            code.append(NSNumber(value: kind))
            for point in points {
                code.append(NSNumber(value: center.x + point.x))
                code.append(NSNumber(value: center.y + point.y))
                code.append(NSNumber(value: center.z))
            }
        }
        // Fußrundung eines Zahns um den Winkel middle; side −1 = rechte Flanke, +1 = linke. Liefert die Punkte am
        // Fußkreis, auf dem Bogen und an der Flanke.
        func rounding(_ middle: Double, _ side: Double) -> (root: SIMD2<Double>, arc: SIMD2<Double>, flank: SIMD2<Double>) {
            let angle: Double = middle + side * rootAngle
            let centre: SIMD2<Double> = polar(root + fillet, angle)
            let atRoot: SIMD2<Double> = polar(root, angle)
            let atFlank: SIMD2<Double> = polar(filletTop, middle + side * flankAngle)
            let sum: SIMD2<Double> = (atRoot - centre) + (atFlank - centre)
            let length: Double = simd_length(sum)
            let onArc: SIMD2<Double> = length > 1e-9 ? centre + sum / length * fillet : atRoot
            return (atRoot, onArc, atFlank)
        }
        var radii: [Double] = []
        for step in 0...4 {
            radii.append(flankStart + (tip - flankStart) * Double(step) / 4)
        }
        let hasLine: Bool = flankStart > filletTop + 1e-6
        let count: Int = teeth
        for index in 0..<count {
            let middle: Double = 2 * Double.pi * Double(index) / Double(count)
            let before: Double = 2 * Double.pi * Double(index - 1) / Double(count)
            // Fußbogen vom linken Fuß des Zahns davor zum rechten Fuß dieses Zahns
            let from: Double = before + rootAngle
            let to: Double = middle - rootAngle
            if to - from > 1e-6 {
                add(1, [polar(root, from), polar(root, (from + to) / 2), polar(root, to)])
            }
            // rechte Flanke hinauf
            let right = rounding(middle, -1)
            add(1, [right.root, right.arc, right.flank])
            if hasLine { add(0, [right.flank, polar(flankStart, middle - flankAngle)]) }
            var up: [SIMD2<Double>] = []
            for radius in radii { up.append(polar(radius, middle - halfAngle(at: radius))) }
            add(1, [up[0], up[1], up[2]])
            add(1, [up[2], up[3], up[4]])
            // Kopf
            let top: Double = halfAngle(at: tip)
            add(1, [polar(tip, middle - top), polar(tip, middle), polar(tip, middle + top)])
            // linke Flanke hinunter
            var down: [SIMD2<Double>] = []
            for radius in radii.reversed() { down.append(polar(radius, middle + halfAngle(at: radius))) }
            add(1, [down[0], down[1], down[2]])
            add(1, [down[2], down[3], down[4]])
            let left = rounding(middle, 1)
            if hasLine { add(0, [polar(flankStart, middle + flankAngle), left.flank]) }
            add(1, [left.flank, left.arc, left.root])
        }
        return code
    }

    /// Achsabstand zweier Räder mit gleichem Modul und Eingriffswinkel (mit Profilverschiebung)
    static func distance(_ first: GearProfile, _ second: GearProfile) -> Double {
        let alpha: Double = first.alpha
        let sum: Double = Double(first.teeth + second.teeth)
        let target: Double = involute(alpha) + 2 * tan(alpha) * (first.shift + second.shift) / sum
        // Betriebseingriffswinkel aus inv(αw) = target (Newton)
        var working: Double = alpha
        for _ in 0..<50 {
            let slope: Double = tan(working) * tan(working)
            guard slope > 1e-12 else { break }
            working -= (involute(working) - target) / slope
        }
        return first.module * sum / 2 * cos(alpha) / cos(working)
    }
}

/// Ergebnis des Generators
struct GearResult {
    var first: PCKShape
    var second: PCKShape?
    var rack: PCKShape?
    var firstProfile: GearProfile
    var secondProfile: GearProfile?
    /// Achsabstand des Paars (0 ohne zweites Rad)
    var distance: Double
}

extension ModelStore {
    /// Kontur der Bohrung um center (leer = keine Bohrung)
    private func gearBoreWire(_ kind: GearBore, size: Double, center: SIMD3<Double>) -> [NSNumber] {
        let radius: Double = size / 2
        func numbers(_ x: Double, _ y: Double) -> [NSNumber] {
            [NSNumber(value: center.x + x), NSNumber(value: center.y + y), NSNumber(value: center.z)]
        }
        switch kind {
        case .none:
            return []
        case .round:
            var code: [NSNumber] = [NSNumber(value: 3)]
            code += numbers(0, 0)
            code += [NSNumber(value: 0), NSNumber(value: 0), NSNumber(value: 1), NSNumber(value: radius)]
            return code
        case .flat:
            // Kreis mit einer Abflachung: die D-Welle ist dort 0,9 × Ø hoch
            let flat: Double = 0.4 * size
            let half: Double = (radius * radius - flat * flat).squareRoot()
            var code: [NSNumber] = [NSNumber(value: 1)]
            code += numbers(flat, half)
            code += numbers(-radius, 0)
            code += numbers(flat, -half)
            code.append(NSNumber(value: 0))
            code += numbers(flat, -half)
            code += numbers(flat, half)
            return code
        case .hex:
            // size = Schlüsselweite
            let corner: Double = size / 3.0.squareRoot()
            var code: [NSNumber] = []
            for index in 0..<6 {
                let a: Double = Double.pi / 3 * Double(index)
                let b: Double = Double.pi / 3 * Double(index + 1)
                code.append(NSNumber(value: 0))
                code += numbers(corner * cos(a), corner * sin(a))
                code += numbers(corner * cos(b), corner * sin(b))
            }
            return code
        }
    }

    /// Ein Rad als Körper: Profil mit Bohrung extrudiert; mit Nabe erst voll, Nabe angefügt, dann gebohrt.
    private func gearSolid(_ profile: GearProfile, spec: GearSpec, boreSize: Double, center: SIMD3<Double>,
                           rotation: Double) -> PCKShape? {
        let up = SIMD3<Double>(0, 0, 1)
        let outline: [NSNumber] = profile.wire(center: center, rotation: rotation)
        let bore: [NSNumber] = gearBoreWire(spec.bore, size: boreSize, center: center)
        guard spec.hub > 0.05 else {
            let wires: [[NSNumber]] = bore.isEmpty ? [outline] : [outline, bore]
            return PCKShape.prism(profileWires: wires, direction: up * spec.width)
        }
        // Die Nabe steckt 0,5 mm im Rad, damit keine Fläche auf einer anderen liegt
        let hubRadius: Double = spec.hubDiameter(bore: spec.bore == .none ? 0 : boreSize) / 2
        guard let wheel = PCKShape.prism(profileWires: [outline], direction: up * spec.width),
              let hub = PCKShape.cylinder(base: center + up * (spec.width - 0.5), axis: up, radius: hubRadius,
                                          height: spec.hub + 0.5),
              let joined = wheel.fusing(hub) else { return nil }
        guard !bore.isEmpty else { return joined }
        let low: SIMD3<Double> = center - up * 1
        let drillWire: [NSNumber] = gearBoreWire(spec.bore, size: boreSize, center: low)
        guard let drill = PCKShape.prism(profileWires: [drillWire], direction: up * (spec.width + spec.hub + 2)) else {
            return nil
        }
        return joined.cutting(drill)
    }

    /// Zahnstange unter Rad 1: Zähne zeigen nach +Y, die Teilungslinie berührt den Teilkreis des Rads.
    private func gearRack(_ profile: GearProfile, spec: GearSpec, center: SIMD3<Double>) -> PCKShape? {
        let module: Double = profile.module
        let step: Double = Double.pi * module
        let count: Int = spec.rackTeeth
        let length: Double = step * Double(count)
        let slope: Double = tan(profile.alpha)
        // Zahndicke an der Teilungslinie, um das Flankenspiel dünner
        let thickness: Double = step / 2 - spec.backlash
        let line: Double = -(profile.pitch + profile.shift * module)
        let top: Double = line + module
        let bottom: Double = line - 1.25 * module
        let halfTop: Double = thickness / 2 - module * slope
        let halfBottom: Double = thickness / 2 + 1.25 * module * slope
        guard halfTop > 0.05, step - 2 * halfBottom > 0.05 else { return nil }
        var points: [SIMD2<Double>] = [SIMD2<Double>(-length / 2, bottom - spec.rackBack),
                                       SIMD2<Double>(length / 2, bottom - spec.rackBack),
                                       SIMD2<Double>(length / 2, bottom)]
        // Zähne von rechts nach links
        for index in stride(from: count - 1, through: 0, by: -1) {
            let x: Double = (Double(index) - Double(count - 1) / 2) * step
            points.append(SIMD2<Double>(x + halfBottom, bottom))
            points.append(SIMD2<Double>(x + halfTop, top))
            points.append(SIMD2<Double>(x - halfTop, top))
            points.append(SIMD2<Double>(x - halfBottom, bottom))
        }
        points.append(SIMD2<Double>(-length / 2, bottom))
        var xyz: [NSNumber] = []
        for point in points {
            xyz.append(NSNumber(value: center.x + point.x))
            xyz.append(NSNumber(value: center.y + point.y))
            xyz.append(NSNumber(value: center.z))
        }
        return PCKShape.prism(pointsXYZ: xyz, direction: SIMD3<Double>(0, 0, spec.width))
    }

    /// Zahnräder rechnen. origin = Mitte von Rad 1 unten.
    func gearShapes(_ spec: GearSpec, at origin: SIMD3<Double>) -> (result: GearResult?, error: String?) {
        let failed = "Das Zahnrad ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.module >= 0.3, spec.module <= 20 else { return (nil, "Modul zwischen 0,3 und 20 wählen.") }
        guard spec.teeth >= 6, spec.teeth <= 300 else { return (nil, "Zähnezahl zwischen 6 und 300 wählen.") }
        guard spec.pressure >= 14, spec.pressure <= 30 else { return (nil, "Eingriffswinkel zwischen 14° und 30° wählen.") }
        guard spec.width >= 1, spec.width <= 200 else { return (nil, "Breite zwischen 1 und 200 mm wählen.") }
        guard spec.backlash >= 0, spec.backlash <= 0.3 * spec.module else {
            return (nil, "Das Flankenspiel ist für diesen Modul zu groß.")
        }
        let first = GearProfile(module: spec.module, teeth: spec.teeth, pressure: spec.pressure, backlash: spec.backlash)
        func boreError(_ profile: GearProfile, _ size: Double, _ name: String) -> String? {
            guard spec.bore != .none else { return nil }
            guard size >= 1 else { return "Die Bohrung muss mindestens 1 mm groß sein." }
            // Sechskant: Eckmaß zählt; um die Bohrung bleiben mindestens 1,5 mm bis zum Zahnfuß
            let reach: Double = spec.bore == .hex ? size / 3.0.squareRoot() : size / 2
            guard reach + 1.5 <= profile.root else {
                let most: Double = ((profile.root - 1.5) * (spec.bore == .hex ? 3.0.squareRoot() : 2)).rounded(.down)
                return "Die Bohrung ist für \(name) zu groß – höchstens \(Int(max(most, 0))) mm."
            }
            return nil
        }
        if let problem = boreError(first, spec.boreSize, "das Rad") { return (nil, problem) }
        if spec.hub > 0.05 {
            let hubRadius: Double = spec.hubDiameter(bore: spec.bore == .none ? 0 : spec.boreSize) / 2
            guard hubRadius < first.root - 0.5 else {
                return (nil, "Für eine Nabe ist das Rad zu klein – mehr Zähne, größerer Modul oder ohne Nabe.")
            }
        }
        // Rad 1: im Paar zeigt ein Zahn nach +X zum Gegenrad; über der Zahnstange zeigt eine Lücke bzw. ein Zahn nach −Y
        var rotation: Double = 0
        if spec.mode == .rack {
            rotation = -Double.pi / 2 + (spec.rackTeeth % 2 == 0 ? 0 : Double.pi / Double(spec.teeth))
        }
        guard let wheel = gearSolid(first, spec: spec, boreSize: spec.boreSize, center: origin, rotation: rotation),
              let checked = wheel.validatedSolid() else { return (nil, failed) }
        var result = GearResult(first: checked, second: nil, rack: nil, firstProfile: first, secondProfile: nil, distance: 0)
        switch spec.mode {
        case .single:
            break
        case .pair:
            guard spec.teeth2 >= 6, spec.teeth2 <= 300 else { return (nil, "Zähnezahl des zweiten Rads zwischen 6 und 300 wählen.") }
            let second = GearProfile(module: spec.module, teeth: spec.teeth2, pressure: spec.pressure,
                                     backlash: spec.backlash)
            if let problem = boreError(second, spec.boreSize2, "das zweite Rad") { return (nil, problem) }
            if spec.hub > 0.05 {
                let hubRadius: Double = spec.hubDiameter(bore: spec.bore == .none ? 0 : spec.boreSize2) / 2
                guard hubRadius < second.root - 0.5 else {
                    return (nil, "Für eine Nabe ist das zweite Rad zu klein – mehr Zähne oder ohne Nabe.")
                }
            }
            let distance: Double = GearProfile.distance(first, second)
            // Im Eingriff: Achsabstand, eine Lücke von Rad 2 zeigt zu Rad 1. Sonst mit 10 mm Luft daneben.
            let offset: Double = spec.meshed ? distance : first.tip + second.tip + 10
            let centre: SIMD3<Double> = origin + SIMD3<Double>(offset, 0, 0)
            let turn: Double = Double.pi + Double.pi / Double(spec.teeth2)
            guard let other = gearSolid(second, spec: spec, boreSize: spec.boreSize2, center: centre, rotation: turn),
                  let checkedOther = other.validatedSolid() else { return (nil, failed) }
            result.second = checkedOther
            result.secondProfile = second
            result.distance = distance
        case .rack:
            guard spec.rackTeeth >= 2, spec.rackTeeth <= 200 else { return (nil, "Zahnstange mit 2 bis 200 Zähnen wählen.") }
            guard spec.rackBack >= 1 else { return (nil, "Der Rücken der Zahnstange muss mindestens 1 mm hoch sein.") }
            // Nebeneinander: die Zahnstange rückt 10 mm vom Rad weg
            let gap: Double = spec.meshed ? 0 : first.tip - first.pitch + spec.module + 10
            guard let bar = gearRack(first, spec: spec, center: origin - SIMD3<Double>(0, gap, 0)),
                  let checkedBar = bar.validatedSolid() else { return (nil, failed) }
            result.rack = checkedBar
        }
        return (result, nil)
    }
}
