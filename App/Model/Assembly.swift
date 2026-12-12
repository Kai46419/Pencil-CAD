import Foundation
import simd

// Build 152 (Kai: „echte Baugruppen mit Gelenken“, Vorbild Extrudo „Mates und Bewegung“): Gelenke zwischen Körpern.
// Ein Gelenk verbindet ein bewegtes Teil mit einer Basis (anderes Teil oder die Welt) über eine Achse:
// Drehgelenk (Scharnier, Welle) oder Schiebegelenk (Schublade, Führung), mit Grenzen. Hängt an einem bewegten Teil
// ein weiteres Gelenk, bewegt sich dessen Teil samt Achse mit (Kette: Arm → Unterarm → Greifer). Gelenke lassen sich
// koppeln (Übersetzung: Zahnrad dreht doppelt so schnell, Zahnstange schiebt je Grad). Die Körper selbst bleiben
// normale Körper – eine Stellung ist ein Schritt im Verlauf.
// Grenze: keine geschlossenen Ketten (Kurbel + Pleuel + Kolben als Schleife) – dafür koppelt man die Gelenke.

struct AssemblyJoint: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case rotate, slide

        var title: String { self == .rotate ? "Drehgelenk" : "Schiebegelenk" }
        var unit: String { self == .rotate ? "°" : "mm" }
    }

    var id = UUID()
    var name: String
    var kind: Kind
    /// Bewegtes Teil (SceneBody.partID)
    var moving: UUID
    /// Basis: Teil, an dem das Gelenk sitzt; nil = Welt (fest)
    var base: UUID?
    /// Achse in Weltkoordinaten in der jetzigen Stellung (Punkt und Richtung, je drei Werte)
    var origin: [Double]
    var axis: [Double]
    /// Jetzige Stellung: Winkel in Grad bzw. Weg in mm, 0 = wie beim Anlegen
    var value: Double = 0
    var minimum: Double
    var maximum: Double
    /// Gekoppelt: Stellung = ratio × Stellung dieses Gelenks (nil = frei)
    var driver: UUID?
    var ratio: Double = 1
    /// Bewegung der Basis (SceneBody.partMotion), zu der die Achse passt: wird die Basis später mit Verschieben oder
    /// Drehen bewegt, wandert die Achse beim nächsten Gebrauch mit
    var baseMotion: [Double]?

    var originVector: SIMD3<Double> {
        origin.count == 3 ? SIMD3(origin[0], origin[1], origin[2]) : SIMD3(0, 0, 0)
    }

    var axisVector: SIMD3<Double> {
        let v = axis.count == 3 ? SIMD3(axis[0], axis[1], axis[2]) : SIMD3<Double>(0, 0, 1)
        return simd_length(v) > 1e-12 ? simd_normalize(v) : SIMD3<Double>(0, 0, 1)
    }

    func clamped(_ value: Double) -> Double {
        minimum < maximum ? min(max(value, minimum), maximum) : value
    }
}

/// Eine Stellung der Baugruppe: Körper und Gelenke danach, bewegte Körper, Hinweise
struct AssemblyPose {
    var bodies: [SceneBody]
    var joints: [AssemblyJoint]
    var moved: Set<Int>
    var problems: [String]
}

extension ModelStore {
    func bodyIndex(part: UUID?) -> Int? {
        guard let part else { return nil }
        return bodies.firstIndex { $0.partID == part }
    }

    /// Erster Körper je Teil-Kennung: Kopien (Kopieren, Muster, Spiegeln) tragen dieselbe Kennung wie ihr Original –
    /// zum Gelenk gehört nur das Original.
    static func partOwners(_ list: [SceneBody]) -> [UUID: Int] {
        var owners: [UUID: Int] = [:]
        for (index, body) in list.enumerated() {
            if let part = body.partID, owners[part] == nil { owners[part] = index }
        }
        return owners
    }

    func joint(_ id: UUID?) -> AssemblyJoint? {
        guard let id else { return nil }
        return joints.first { $0.id == id }
    }

    /// Name eines Teils für die Anzeige („Welt“ ohne Basis, „fehlt“ wenn der Körper gelöscht wurde)
    func partName(_ part: UUID?) -> String {
        guard let part else { return "Welt (fest)" }
        return bodyIndex(part: part).map { bodies[$0].name } ?? "Körper fehlt"
    }

    /// Gelenkachsen nachführen, deren Basis seit dem letzten Gebrauch mit Verschieben/Drehen bewegt wurde
    static func syncedJoints(_ joints: [AssemblyJoint], bodies: [SceneBody]) -> [AssemblyJoint] {
        let owners = partOwners(bodies)
        return joints.map { joint in
            guard let base = joint.base, let index = owners[base] else { return joint }
            let now = bodies[index].partMotion
            var copy = joint
            copy.baseMotion = now.flatValues
            guard let then = simd_double4x4(flatValues: joint.baseMotion) else { return copy }
            let drift = now * then.inverse
            var off = 0.0
            for column in 0..<4 {
                off = max(off, simd_reduce_max(simd_abs(drift[column] - matrix_identity_double4x4[column])))
            }
            guard off > 1e-9, off.isFinite else { return joint }
            let p = drift * SIMD4<Double>(joint.originVector, 1)
            let d = drift * SIMD4<Double>(joint.axisVector, 0)
            copy.origin = [p.x, p.y, p.z]
            copy.axis = [d.x, d.y, d.z]
            return copy
        }
    }

    /// Stellung eines gekoppelten Gelenks aus seinem Antrieb (über mehrere Stufen), sonst der gewünschte Wert
    private func resolvedValue(_ joint: AssemblyJoint, targets: [UUID: Double], list: [AssemblyJoint], depth: Int = 0) -> Double {
        if let driverID = joint.driver, depth < 16, let driver = list.first(where: { $0.id == driverID }), driver.id != joint.id {
            return joint.clamped(resolvedValue(driver, targets: targets, list: list, depth: depth + 1) * joint.ratio)
        }
        return joint.clamped(targets[joint.id] ?? joint.value)
    }

    /// Teile, die sich mit einem Teil mitbewegen: es selbst und alles, was über Gelenke daran hängt
    func attachedParts(to part: UUID, in list: [AssemblyJoint]) -> Set<UUID> {
        var parts: Set<UUID> = [part]
        var grew = true
        while grew {
            grew = false
            for joint in list {
                if let base = joint.base, parts.contains(base), !parts.contains(joint.moving) {
                    parts.insert(joint.moving)
                    grew = true
                }
            }
        }
        return parts
    }

    /// Baugruppe in eine Stellung bringen: targets = gewünschte Werte je Gelenk (fehlende bleiben). Rechnet von den
    /// jetzigen Körpern aus und ändert das Modell nicht. list/with: andere Körper bzw. Gelenke (Probe eines Gelenks,
    /// das es noch nicht gibt).
    func assemblyPose(_ targets: [UUID: Double], list: [SceneBody]? = nil, with other: [AssemblyJoint]? = nil) -> AssemblyPose {
        let start = list ?? bodies
        var pose = AssemblyPose(bodies: start, joints: ModelStore.syncedJoints(other ?? joints, bodies: start), moved: [],
                                problems: [])
        let owners = ModelStore.partOwners(pose.bodies)
        for index in pose.joints.indices {
            let joint = pose.joints[index]
            let value = resolvedValue(joint, targets: targets, list: pose.joints)
            let delta = value - joint.value
            guard abs(delta) > 1e-9 else { continue }
            guard owners[joint.moving] != nil else {
                pose.problems.append("\(joint.name): der bewegte Körper fehlt.")
                continue
            }
            let parts = attachedParts(to: joint.moving, in: pose.joints)
            // Ein Gelenk, dessen Basis an seinem eigenen Teil hängt, wäre eine Schleife
            if let base = joint.base, parts.contains(base) {
                pose.problems.append("\(joint.name): Basis und bewegtes Teil hängen im Kreis aneinander.")
                continue
            }
            let origin = joint.originVector, axis = joint.axisVector
            let angle = delta * .pi / 180
            let motion: simd_double4x4 = joint.kind == .rotate ? .rotation(origin: origin, axis: axis, angle: angle)
                                                               : .translation(axis * delta)
            var failed = false
            for body in pose.bodies.indices {
                guard let part = pose.bodies[body].partID, parts.contains(part), owners[part] == body else { continue }
                let shape = pose.bodies[body].shape
                let movedShape = joint.kind == .rotate ? shape.rotated(origin: origin, axis: axis, angle: angle)
                                                       : shape.translated(by: axis * delta)
                guard let movedShape else {
                    failed = true
                    continue
                }
                pose.bodies[body] = pose.bodies[body].with(movedShape, moving: motion)
                pose.moved.insert(body)
            }
            if failed { pose.problems.append("\(joint.name): ein Körper ließ sich nicht bewegen.") }
            // Achsen der Gelenke, die an bewegten Teilen sitzen, wandern mit
            for other in pose.joints.indices {
                guard let base = pose.joints[other].base, parts.contains(base) else { continue }
                let p = motion * SIMD4<Double>(pose.joints[other].originVector, 1)
                let d = motion * SIMD4<Double>(pose.joints[other].axisVector, 0)
                pose.joints[other].origin = [p.x, p.y, p.z]
                pose.joints[other].axis = [d.x, d.y, d.z]
                if let owner = owners[base] { pose.joints[other].baseMotion = pose.bodies[owner].partMotion.flatValues }
            }
            pose.joints[index].value = value
        }
        return pose
    }

    /// Wie assemblyPose, aber nur die Bewegung je Körper als Matrix (für die Animation: ohne Geometriekern)
    func assemblyMotions(_ targets: [UUID: Double]) -> [Int: simd_double4x4] {
        var list = ModelStore.syncedJoints(joints, bodies: bodies)
        let owners = ModelStore.partOwners(bodies)
        var motions: [Int: simd_double4x4] = [:]
        for index in list.indices {
            let joint = list[index]
            let value = resolvedValue(joint, targets: targets, list: list)
            let delta = value - joint.value
            guard abs(delta) > 1e-9, owners[joint.moving] != nil else { continue }
            let parts = attachedParts(to: joint.moving, in: list)
            if let base = joint.base, parts.contains(base) { continue }
            let axis = joint.axisVector
            let motion: simd_double4x4 = joint.kind == .rotate
                ? .rotation(origin: joint.originVector, axis: axis, angle: delta * .pi / 180)
                : .translation(axis * delta)
            for part in parts {
                guard let body = owners[part] else { continue }
                motions[body] = motion * (motions[body] ?? matrix_identity_double4x4)
            }
            for other in list.indices {
                guard let base = list[other].base, parts.contains(base) else { continue }
                let p = motion * SIMD4<Double>(list[other].originVector, 1)
                let d = motion * SIMD4<Double>(list[other].axisVector, 0)
                list[other].origin = [p.x, p.y, p.z]
                list[other].axis = [d.x, d.y, d.z]
            }
            list[index].value = value
        }
        return motions
    }

    /// Gelenk bewegt zeigen (nur Darstellung, das Modell bleibt): von from nach to, cycles-mal; pingPong = hin und
    /// zurück mit weichem Anlauf, sonst gleichmäßig durchlaufend (Rotor, Rad). Gekoppelte Gelenke laufen mit.
    func playJoint(_ id: UUID, from: Double, to: Double, cycles: Int, seconds: Double, pingPong: Bool) async {
        dropPreview()
        let frames = max(Int(seconds * 30), 2)
        outer: for _ in 0..<max(cycles, 1) {
            for k in 0...frames {
                if Task.isCancelled { break outer }
                var t = Double(k) / Double(frames)
                if pingPong {
                    t = t <= 0.5 ? t * 2 : 2 - t * 2
                    t = 0.5 - 0.5 * cos(t * .pi)
                }
                setDisplayMotions(assemblyMotions([id: from + (to - from) * t]))
                try? await Task.sleep(nanoseconds: 33_000_000)
            }
        }
        setDisplayMotions([:])
    }

    /// Überschneidungen der bewegten Körper mit allen anderen sichtbaren Körpern: Paar → Volumen in mm³
    func assemblyOverlaps(_ list: [SceneBody], moved: Set<Int>) -> [String: Double] {
        var result: [String: Double] = [:]
        for a in moved.sorted() where list.indices.contains(a) && !list[a].isHidden && !list[a].isNegative {
            for b in list.indices where b != a && !list[b].isHidden && !list[b].isNegative {
                if moved.contains(b), b < a { continue }
                guard ModelStore.boxesOverlap(list[a].shape, list[b].shape),
                      let common = list[a].shape.intersecting(list[b].shape) else { continue }
                let volume = common.volume
                if volume > 0.01 { result["\(min(a, b))|\(max(a, b))"] = volume }
            }
        }
        return result
    }

    /// Überschneidungen im jetzigen Zustand zwischen allen Teilen, die an Gelenken hängen, und dem Rest
    func assemblyBaseline() -> [String: Double] {
        var parts: Set<UUID> = []
        for joint in joints { parts.formUnion(attachedParts(to: joint.moving, in: joints)) }
        let owners = ModelStore.partOwners(bodies)
        let moved = Set(parts.compactMap { owners[$0] })
        return assemblyOverlaps(bodies, moved: moved)
    }

    /// Neue Kollisionen einer Stellung gegenüber dem Ausgangszustand (Teile, die schon vorher ineinander steckten –
    /// z. B. ein Bolzen im Scharnier – zählen nur, wenn die Überschneidung wächst). Liefert Namenspaare.
    func assemblyCollisions(_ pose: AssemblyPose, baseline: [String: Double]) -> [String] {
        let now = assemblyOverlaps(pose.bodies, moved: pose.moved)
        var hits: [String] = []
        for (key, volume) in now where volume > (baseline[key] ?? 0) * 1.05 + 0.05 {
            let pair = key.split(separator: "|").compactMap { Int($0) }
            guard pair.count == 2, pose.bodies.indices.contains(pair[0]), pose.bodies.indices.contains(pair[1]) else { continue }
            hits.append("\(pose.bodies[pair[0]].name) / \(pose.bodies[pair[1]].name)")
        }
        return hits.sorted()
    }

    /// Körpern eine eigene Teil-Kennung geben (neu, wenn sie keine haben oder nur die ihres Originals geerbt haben)
    static func withParts(_ bodies: [SceneBody], for indices: [Int]) -> [SceneBody] {
        var list = bodies
        let owners = partOwners(list)
        for index in indices where list.indices.contains(index) {
            if let part = list[index].partID, owners[part] == index { continue }
            list[index].partID = UUID()
            list[index].partMotion = matrix_identity_double4x4
        }
        return list
    }

    /// Gelenk anlegen: gibt den beteiligten Körpern eine Teil-Kennung (ein Schritt im Verlauf). nil = nicht möglich.
    @discardableResult
    func addJoint(name: String?, kind: AssemblyJoint.Kind, moving: Int, base: Int?, origin: SIMD3<Double>,
                  axis: SIMD3<Double>, minimum: Double, maximum: Double) -> AssemblyJoint? {
        commitPreview()
        guard bodies.indices.contains(moving), simd_length(axis) > 1e-9, moving != base else {
            message = "Gelenk: bewegtes Teil und Basis müssen verschiedene Körper sein."
            return nil
        }
        if let base, !bodies.indices.contains(base) { return nil }
        let list = ModelStore.withParts(bodies, for: [moving] + (base.map { [$0] } ?? []))
        guard let movingPart = list[moving].partID else { return nil }
        let basePart = base.flatMap { list[$0].partID }
        // Schleife verhindern: die Basis darf nicht schon am bewegten Teil hängen
        if let basePart, attachedParts(to: movingPart, in: joints).contains(basePart) {
            message = "Gelenk: die Basis hängt schon am bewegten Teil – das gäbe eine Schleife. Stattdessen Gelenke koppeln."
            return nil
        }
        let direction = simd_normalize(axis)
        let joint = AssemblyJoint(name: (name ?? "").isEmpty ? "Gelenk \(joints.count + 1)" : (name ?? ""), kind: kind,
                                  moving: movingPart, base: basePart, origin: [origin.x, origin.y, origin.z],
                                  axis: [direction.x, direction.y, direction.z], minimum: min(minimum, maximum),
                                  maximum: max(minimum, maximum), baseMotion: base.map { list[$0].partMotion.flatValues })
        commit(list, name: "Gelenk")
        joints.append(joint)
        saveAssembly()
        message = nil
        return joint
    }

    /// Stellung übernehmen (ein Schritt im Verlauf; Rückgängig stellt Körper und Gelenke zurück)
    func commitAssembly(_ pose: AssemblyPose, name: String = "Baugruppe bewegen") {
        dropPreview()
        commit(pose.bodies, name: name)
        joints = pose.joints
        saveAssembly()
    }

    /// Gelenk ändern (Name, Grenzen, Kopplung) bzw. löschen – ohne die Körper zu bewegen
    func updateJoint(_ joint: AssemblyJoint) {
        guard let index = joints.firstIndex(where: { $0.id == joint.id }) else { return }
        var changed = joint
        if changed.minimum > changed.maximum { swap(&changed.minimum, &changed.maximum) }
        // Kopplung im Kreis (A folgt B, B folgt A) nicht zulassen
        var seen: Set<UUID> = [changed.id]
        var next = changed.driver
        while let id = next {
            if seen.contains(id) {
                changed.driver = nil
                message = "Kopplung im Kreis – nicht übernommen."
                break
            }
            seen.insert(id)
            next = joints.first { $0.id == id }?.driver
        }
        joints[index] = changed
        saveAssembly()
    }

    func removeJoint(_ id: UUID) {
        joints.removeAll { $0.id == id }
        for index in joints.indices where joints[index].driver == id { joints[index].driver = nil }
        saveAssembly()
    }

    /// Kurzbeschreibung der Gelenke (KI, Anzeige)
    var assemblySummary: [String] {
        joints.enumerated().map { index, joint in
            var line: String = "joint \(index + 1) „\(joint.name)“: \(joint.kind.title), \(partName(joint.moving)) an \(partName(joint.base)), "
                + "Stellung \(joint.value.formatted(.number.precision(.fractionLength(0...1))))\(joint.kind.unit) "
                + "(\(joint.minimum.formatted())…\(joint.maximum.formatted()))"
            if let driver = self.joint(joint.driver) { line += ", gekoppelt an „\(driver.name)“ × \(joint.ratio.formatted())" }
            return line
        }
    }
}
