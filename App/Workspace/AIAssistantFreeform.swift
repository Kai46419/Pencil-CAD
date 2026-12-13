import Foundation
import simd

// Build 177 (Kai: „vielleicht kann die KI dieses Werkzeug auch nutzen“): die KI formt Freiformen mit denselben
// Pinseln wie der Stift (Freeform.swift, MeshSculpt.swift).

extension AITools {
    private static let symmetryProperty: [String: Any] = [
        "type": "string", "enum": ["off", "x", "y", "z"],
        "description": "Spiegeln an der Ebene durch die Körpermitte: x = links/rechts, y = vorne/hinten, z = oben/unten",
    ]
    private static let numberArray: [String: Any] = ["type": "array", "items": ["type": "number"] as [String: Any]]
    private static let pathProperty: [String: Any] = [
        "type": "array", "items": numberArray,
        "description": "Weg des Pinsels: Punkte [x, y, z] in mm auf oder nahe der Oberfläche (1 Punkt = Tupfer)",
    ]

    static let freeformDefinitions: [[String: Any]] = [
        tool("freeform_add", "Freiform beginnen: Grundform als neuen Körper einfügen, der danach mit freeform_brush und "
             + "freeform_pull frei geformt wird (organische Formen, Skulpturen, Griffe – nichts mit exakten Maßen). "
             + "size = größte Ausdehnung in mm, (x, y, z) = Mitte. almond = flache Mandelform, disc = flache Scheibe.",
             ["shape": ["type": "string", "enum": ["sphere", "almond", "disc", "box", "cylinder", "ring"]],
              "size": num("größte Ausdehnung in mm"),
              "x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Mitte Z"), "name": text],
             required: ["shape", "size"]),
        tool("freeform_brush", "Mit einem Pinsel über einen Körper streichen (er wird dabei zum Netzkörper und verliert "
             + "exakte Flächen – nur für Freiformen). raise = anheben, lower = eindrücken, inflate = aufblasen, smooth = "
             + "glätten, flatten = abflachen, pinch = zusammenkneifen (Grat). Ein Durchgang mit strength 0.5 hebt etwa "
             + "0,15 × radius; repeat wiederholt den Weg. Danach view_model ansehen und nacharbeiten, zum Schluss glätten.",
             ["body": int("Körpernummer"),
              "brush": ["type": "string", "enum": ["raise", "lower", "inflate", "smooth", "flatten", "pinch"]],
              "path": pathProperty, "radius": num("Pinselradius in mm"),
              "strength": num("0.05 bis 1 (Standard 0.5)"), "repeat": int("Durchgänge, 1 bis 30 (Standard 4)"),
              "symmetry": symmetryProperty],
             required: ["body", "brush", "path", "radius"]),
        tool("freeform_pull", "Bereich eines Körpers greifen und verschieben (Beule herausziehen, Spitze formen, Rand "
             + "verbiegen): alle Punkte im radius um (x, y, z) wandern um (dx, dy, dz), zum Rand hin weich auslaufend.",
             ["body": int("Körpernummer"), "x": num("Griffpunkt X"), "y": num("Griffpunkt Y"), "z": num("Griffpunkt Z"),
              "dx": num("Verschiebung X"), "dy": num("Verschiebung Y"), "dz": num("Verschiebung Z"),
              "radius": num("Radius des gegriffenen Bereichs in mm"), "symmetry": symmetryProperty],
             required: ["body", "x", "y", "z", "radius"]),
    ]
}

extension AIAgent {
    private static let freeformBrushes: [String: SculptMode] = [
        "raise": .raise, "lower": .lower, "inflate": .inflate, "smooth": .smooth, "flatten": .flatten, "pinch": .pinch,
    ]
    private static let freeformSymmetries: [String: SculptSymmetry] = ["off": .off, "x": .x, "y": .y, "z": .z]

    private func freeformPath(_ value: Any?) -> [SIMD3<Float>] {
        guard let list = value as? [Any] else { return [] }
        var points: [SIMD3<Float>] = []
        for item in list {
            guard let triple = item as? [Any], triple.count >= 3,
                  let x = (triple[0] as? NSNumber)?.floatValue, let y = (triple[1] as? NSNumber)?.floatValue,
                  let z = (triple[2] as? NSNumber)?.floatValue else { continue }
            points.append(SIMD3<Float>(x, y, z))
        }
        return points
    }

    /// Werkzeuge der Freiform; nil = unbekannt
    func runFreeform(_ call: AIToolCall) -> String? {
        let i = call.input
        switch call.name {
        case "freeform_add":
            let key = (i["shape"] as? String) ?? ""
            guard let primitive = FreeformPrimitive.allCases.first(where: { $0.key == key }) else {
                return fail("Freiform: unbekannte Grundform „\(key)“")
            }
            let size = d(i, "size")
            guard size >= 1 else { return fail("Freiform: size muss mindestens 1 mm sein") }
            var center: SIMD3<Double>?
            if i["x"] != nil || i["y"] != nil || i["z"] != nil {
                center = SIMD3<Double>(d(i, "x"), d(i, "y"), d(i, "z"))
            }
            guard let index = model.addFreeform(primitive, size: size, center: center, name: i["name"] as? String) else {
                return fail("Freiform: " + (model.message ?? "Grundform ließ sich nicht erzeugen"))
            }
            return ok("Freiform \(primitive.rawValue) → \(model.bodies[index].name) (Nr. \(model.bodies.count))",
                      "neu: " + measurement(index) + " – jetzt mit freeform_brush / freeform_pull formen")
        case "freeform_brush":
            guard let index = bodyIndex(i) else { return fail("Freiform: Körper nicht gefunden") }
            let brushName = (i["brush"] as? String) ?? ""
            guard let mode = Self.freeformBrushes[brushName] else { return fail("Freiform: unbekannter Pinsel „\(brushName)“") }
            let points = freeformPath(i["path"])
            guard !points.isEmpty else { return fail("Freiform: path braucht mindestens einen Punkt [x, y, z]") }
            let radius = d(i, "radius")
            guard radius > 0 else { return fail("Freiform: radius muss > 0 sein") }
            let strength = Float(min(1, max(0.05, d(i, "strength", 0.5))))
            let symmetry = Self.freeformSymmetries[(i["symmetry"] as? String) ?? "off"] ?? .off
            var passes = max(1, min(30, Int(d(i, "repeat", 4))))
            let name = model.bodies[index].name
            let error = model.sculptBody(index, name: "KI: Freiform \(mode.rawValue)", detail: radius / 2) { mesh in
                let middle = mesh.boundsCenter
                let brush = Float(radius)
                let spacing: Float = max(brush * 0.25, 1e-3)
                // Weg auf die Oberfläche legen und in Pinselschritte teilen
                var centers: [SIMD3<Float>] = []
                var previous: SIMD3<Float>?
                for point in points {
                    let onSurface = mesh.nearestPoint(to: point)
                    if let previous {
                        let steps = max(1, min(120, Int(simd_distance(previous, onSurface) / spacing)))
                        for step in 1...steps {
                            let t = Float(step) / Float(steps)
                            let between: SIMD3<Float> = previous + (onSurface - previous) * t
                            centers.append(mesh.nearestPoint(to: between))
                        }
                    } else {
                        centers.append(onSurface)
                    }
                    previous = onSurface
                    if centers.count > 600 { break }
                }
                // Rechenzeit begrenzen
                passes = max(1, min(passes, 4000 / max(1, centers.count)))
                for _ in 0..<passes {
                    for center in centers {
                        mesh.dab(at: center, radius: brush, amount: strength, mode: mode)
                        if let twin = symmetry.mirrored(center, about: middle), simd_distance(twin, center) > brush * 0.05 {
                            mesh.dab(at: twin, radius: brush, amount: strength, mode: mode)
                        }
                    }
                }
            }
            if let error { return fail("Freiform \(name): \(error)") }
            return ok("\(name): \(mode.rawValue), Radius \(fmt(radius)), \(passes)×",
                      measurement(index) + " – mit view_model prüfen")
        case "freeform_pull":
            guard let index = bodyIndex(i) else { return fail("Freiform: Körper nicht gefunden") }
            let radius = d(i, "radius")
            guard radius > 0 else { return fail("Freiform: radius muss > 0 sein") }
            let offset = SIMD3<Float>(Float(d(i, "dx")), Float(d(i, "dy")), Float(d(i, "dz")))
            guard simd_length(offset) > 1e-4 else { return fail("Freiform: Verschiebung (dx, dy, dz) fehlt") }
            let grip = SIMD3<Float>(Float(d(i, "x")), Float(d(i, "y")), Float(d(i, "z")))
            let symmetry = Self.freeformSymmetries[(i["symmetry"] as? String) ?? "off"] ?? .off
            let name = model.bodies[index].name
            var moved = 0
            let error = model.sculptBody(index, name: "KI: Freiform ziehen", detail: radius / 2) { mesh in
                let middle = mesh.boundsCenter
                let anchor = mesh.nearestPoint(to: grip)
                let own = mesh.region(at: anchor, radius: Float(radius))
                var twin: (indices: [Int], weights: [Float]) = ([], [])
                if let mirror = symmetry.mirrored(anchor, about: middle), simd_distance(mirror, anchor) > Float(radius) * 0.05 {
                    twin = mesh.region(at: mirror, radius: Float(radius))
                }
                moved = own.indices.count
                for (k, point) in own.indices.enumerated() { mesh.positions[point] += offset * own.weights[k] }
                let twinOffset = symmetry.mirroredVector(offset)
                for (k, point) in twin.indices.enumerated() { mesh.positions[point] += twinOffset * twin.weights[k] }
            }
            if let error { return fail("Freiform \(name): \(error)") }
            guard moved > 0 else { return fail("Freiform \(name): kein Netzpunkt im Radius um den Griffpunkt") }
            return ok("\(name): Bereich gezogen um (\(fmt(Double(offset.x))), \(fmt(Double(offset.y))), \(fmt(Double(offset.z))))",
                      measurement(index) + " – mit view_model prüfen")
        default:
            return nil
        }
    }
}
