import Foundation
import simd

// Build 177 (Kai: „mir fehlt das wirkliche Modellieren – ziehen, drücken, glätten“, „Neue Freiform“ neben „Neue
// Skizze“ und „Mit KI bauen“): Freiform.
//
// Eine Freiform ist ein gewöhnlicher Körper, der in den Ebenen im Ordner „Freiformen“ liegt und mit den Pinseln aus
// MeshSculpt.swift geformt wird (Anheben, Absenken, Glätten, Abflachen, Ziehen, Aufblasen, Kneifen, mit
// Spiegelsymmetrie). Beim ersten Pinselstrich wird aus dem exakten Körper ein Netzkörper. Einsetzen in eine
// Konstruktion: verschieben und als eigenes Teil lassen oder mit einem Körper verschmelzen (mergeFreeform).
// Die KI hat dieselben Werkzeuge (AIAssistantFreeform.swift).

/// Grundformen, aus denen eine Freiform beginnt
enum FreeformPrimitive: String, CaseIterable, Identifiable {
    case sphere = "Kugel"
    case almond = "Mandel"
    case disc = "Scheibe"
    case box = "Quader"
    case cylinder = "Zylinder"
    case ring = "Ring"

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .sphere: return "circle"
        case .almond: return "oval"
        case .disc: return "circle.dashed"
        case .box: return "cube"
        case .cylinder: return "cylinder"
        case .ring: return "circle.circle"
        }
    }

    /// Name für die KI (freeform_add)
    var key: String {
        switch self {
        case .sphere: return "sphere"
        case .almond: return "almond"
        case .disc: return "disc"
        case .box: return "box"
        case .cylinder: return "cylinder"
        case .ring: return "ring"
        }
    }

    /// Körper, dessen größte Ausdehnung size ist (Lage beliebig – addFreeform setzt ihn auf seine Mitte)
    func shape(size: Double) -> PCKShape? {
        let r = size / 2
        let origin = SIMD3<Double>(0, 0, 0)
        let up = SIMD3<Double>(0, 0, 1)
        switch self {
        case .sphere:
            return PCKShape.sphere(center: origin, radius: r)
        case .almond:
            // Mandel: Kugel, in zwei Richtungen gestaucht
            return PCKShape.sphere(center: origin, radius: r)?.scaled(center: origin, factors: SIMD3<Double>(1, 0.6, 0.38))
        case .disc:
            return PCKShape.cylinder(base: origin, axis: up, radius: r, height: max(size * 0.12, 0.5))
        case .box:
            return PCKShape.box(width: size, depth: size * 0.7, height: size * 0.5)
        case .cylinder:
            return PCKShape.cylinder(base: origin, axis: up, radius: r * 0.5, height: size)
        case .ring:
            return PCKShape.torus(center: origin, axis: up, majorRadius: r * 0.75, minorRadius: r * 0.25)
        }
    }
}

extension ModelStore {
    /// Ordner der Ebenen, in dem Freiformen liegen
    static let freeformFolder = "Freiformen"

    func isFreeform(_ index: Int) -> Bool {
        bodies.indices.contains(index) && bodies[index].folder == Self.freeformFolder
    }

    /// Grundform als neue Freiform einfügen. center nil = rechts neben dem Modell (leere Szene: auf dem Ursprung).
    /// Liefert den Index des neuen Körpers.
    @discardableResult
    func addFreeform(_ primitive: FreeformPrimitive, size: Double, center: SIMD3<Double>? = nil,
                     name: String? = nil) -> Int? {
        guard requireKernel() else { return nil }
        guard size >= 1, let raw = primitive.shape(size: size),
              let b = raw.boundingBox?.map(\.doubleValue), b.count == 6 else {
            message = "Freiform: Die Grundform ließ sich nicht erzeugen."
            return nil
        }
        let middle = SIMD3<Double>((b[0] + b[3]) / 2, (b[1] + b[4]) / 2, (b[2] + b[5]) / 2)
        let target: SIMD3<Double>
        if let center {
            target = center
        } else if bodies.contains(where: { !$0.isHidden }), let box = mesh.bounds {
            let low = SIMD3<Double>(box.min), high = SIMD3<Double>(box.max)
            target = SIMD3<Double>(high.x + size * 0.75, (low.y + high.y) / 2, (low.z + high.z) / 2)
        } else {
            target = SIMD3<Double>(0, 0, (b[5] - b[2]) / 2)
        }
        guard let placed = raw.translated(by: target - middle) else {
            message = "Freiform: Die Grundform ließ sich nicht platzieren."
            return nil
        }
        commitPreview()
        var body = newBody(placed, name: "Freiform")
        if let name, !name.isEmpty { body.name = name }
        body.folder = Self.freeformFolder
        commit(bodies + [body], name: "Freiform \(primitive.rawValue)")
        message = "\(body.name) eingefügt – mit dem Stift darauf formen. Sie liegt in den Ebenen unter „Freiformen“."
        return bodies.count - 1
    }

    /// Freiform fest mit einem Körper verschmelzen (Vereinigen). true = gelungen.
    @discardableResult
    func mergeFreeform(_ index: Int, into target: Int) -> Bool {
        guard bodies.indices.contains(index), bodies.indices.contains(target), index != target else { return false }
        let before = bodies.count
        applyBoolean(.union, target: target, tools: [index])
        return bodies.count == before - 1
    }

    /// Netz eines Körpers formen und als Körper übernehmen (Werkzeuge der KI). detail = gewünschte Kantenlänge des
    /// Netzes im bearbeiteten Bereich. nil = gelungen, sonst der Grund.
    func sculptBody(_ index: Int, name: String, detail: Double, edit: (inout SculptMesh) -> Void) -> String? {
        guard bodies.indices.contains(index) else { return "Körper nicht gefunden" }
        commitPreview()
        let scene = bodies[index]
        guard !scene.isHidden else { return "Körper ist ausgeblendet" }
        guard var sculpted = SculptMesh(body: index, shape: scene.shape, color: scene.renderColor, from: mesh) else {
            return "Körper hat kein bearbeitbares Netz (ausgeblendet oder nur als Kanten gezeigt)"
        }
        let fineLimit = 20_000
        if sculpted.triangleCount < fineLimit {
            let refined = MeshRepair.refine(sculpted.indexed, maxEdge: max(detail, 0.2), limit: fineLimit)
            if refined.triangles.count > sculpted.triangleCount {
                sculpted = SculptMesh(body: index, shape: scene.shape, color: scene.renderColor, indexed: refined)
            }
        }
        edit(&sculpted)
        let snapshot: IndexedMesh = sculpted.indexed
        CrashLog.note("Freiform: \(snapshot.triangles.count) Dreiecke werden zum Körper")
        // Umwandeln auf dem großen Stapel (KernelThread), der Aufrufer wartet
        let result = KernelThread.wait("PencilCAD.freeform", limit: 90) { () -> UncheckedBox<PCKShape?> in
            var cleaned = snapshot
            _ = MeshRepair.removeDegenerate(&cleaned)
            return UncheckedBox(MeshSolid.shape(from: cleaned))
        }
        guard let result else { return "Umwandeln des Netzes dauerte zu lange" }
        guard let shape = result.value else { return "Netz ließ sich nicht in einen Körper umwandeln" }
        var list = bodies
        list[index] = list[index].with(shape)
        if list[index].folder == nil { list[index].folder = Self.freeformFolder }
        commit(list, name: name)
        return nil
    }
}
