import Foundation
import simd

// Build 180 (Kai: „vielleicht kann die KI dieses Werkzeug auch nutzen“): die KI formt Freiformen über denselben Käfig
// wie der Stift (FormCage.swift, FormEditor.swift) – das Ergebnis sind exakte, glatte Flächen.

extension AITools {
    private static let formSymmetry: [String: Any] = [
        "type": "string", "enum": ["off", "x", "y", "z"],
        "description": "Spiegeln an der Ebene durch die Mitte der Form: x = links/rechts, y = vorne/hinten, z = oben/unten",
    ]

    static let formDefinitions: [[String: Any]] = [
        tool("form_add", "Freiform beginnen: glatter Körper aus exakten Flächen, der von einem groben Käfig aus Punkten "
             + "gesteuert wird (wie die Form-Umgebung von Fusion). Für organische Formen: Skulptur, Stein, Griff, "
             + "Figur, Gehäuse mit weichen Übergängen. size = größte Ausdehnung in mm, (x, y, z) = Mitte. almond = "
             + "flache Mandelform, disc = flache Scheibe. Danach mit form_pull, form_extrude und form_refine formen.",
             ["shape": ["type": "string", "enum": ["sphere", "almond", "disc", "box", "cylinder", "ring"]],
              "size": num("größte Ausdehnung in mm"),
              "x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Mitte Z"), "name": text],
             required: ["shape", "size"]),
        tool("form_pull", "Freiform verformen: alle Käfigpunkte im radius um (x, y, z) wandern um (dx, dy, dz), zum Rand "
             + "hin weich auslaufend; der Körper folgt glatt. Der radius muss mindestens einen Käfigpunkt erreichen "
             + "(Abstand der Käfigpunkte steht im Ergebnis von form_add) – für feinere Details vorher form_refine.",
             ["body": int("Körpernummer der Freiform"),
              "x": num("Griffpunkt X"), "y": num("Griffpunkt Y"), "z": num("Griffpunkt Z"),
              "dx": num("Verschiebung X"), "dy": num("Verschiebung Y"), "dz": num("Verschiebung Z"),
              "radius": num("Radius des gegriffenen Bereichs in mm"), "symmetry": formSymmetry],
             required: ["body", "x", "y", "z", "radius"]),
        tool("form_extrude", "Aus einer Freiform einen neuen Abschnitt herausziehen (Arm, Hals, Griff, Beule) bzw. mit "
             + "negativem distance eine Mulde eindrücken: das Käfig-Viereck, das (x, y, z) am nächsten liegt, wächst um "
             + "distance mm senkrecht heraus. Danach den neuen Abschnitt mit form_pull in Form bringen.",
             ["body": int("Körpernummer der Freiform"),
              "x": num("Stelle X"), "y": num("Stelle Y"), "z": num("Stelle Z"),
              "distance": num("Weg in mm (negativ = eindrücken)"), "symmetry": formSymmetry],
             required: ["body", "x", "y", "z", "distance"]),
        tool("form_refine", "Käfig einer Freiform verfeinern: jedes Viereck wird zu vier. Die Form bleibt gleich, es "
             + "gibt mehr Käfigpunkte für Details (der Abstand der Punkte halbiert sich).",
             ["body": int("Körpernummer der Freiform")],
             required: ["body"]),
    ]
}

extension AIAgent {
    private func formSummary(_ cage: FormCage) -> String {
        "Käfig: \(cage.points.count) Punkte, \(cage.faces.count) Vierecke, Abstand der Punkte ≈ \(fmt(cage.averageEdge)) mm"
    }

    /// Käfig eines Körpers oder die Fehlermeldung dazu
    private func formCage(_ input: [String: Any]) -> (index: Int, cage: FormCage)? {
        guard let index = bodyIndex(input), let cage = model.formCage(of: index) else { return nil }
        return (index, cage)
    }

    private static let formMissing = "Freiform: Dieser Körper ist keine (unveränderte) Freiform – mit form_add beginnen. "
        + "Gebohrte, gerundete oder verschmolzene Freiformen lassen sich nicht weiter verformen."

    /// Werkzeuge der Freiform; nil = unbekannt
    func runForm(_ call: AIToolCall) -> String? {
        let i = call.input
        switch call.name {
        case "form_add":
            let key = (i["shape"] as? String) ?? ""
            guard let primitive = FormPrimitive.allCases.first(where: { $0.key == key }) else {
                return fail("Freiform: unbekannte Grundform „\(key)“")
            }
            let size = d(i, "size")
            guard size >= 1 else { return fail("Freiform: size muss mindestens 1 mm sein") }
            var cage = FormCage.primitive(primitive, size: size)
            if i["x"] != nil || i["y"] != nil || i["z"] != nil {
                cage.translate(by: SIMD3<Double>(d(i, "x"), d(i, "y"), d(i, "z")))
            } else {
                let height: Double = (cage.surfaceBounds().map { $0.max.z - $0.min.z }) ?? size
                cage.translate(by: model.formPlace(size: size, height: height))
            }
            guard let index = model.addForm(cage, name: i["name"] as? String, step: "KI: Freiform \(primitive.rawValue)") else {
                return fail("Freiform: " + (model.message ?? "Grundform ließ sich nicht erzeugen"))
            }
            return ok("Freiform \(primitive.rawValue) → \(model.bodies[index].name) (Nr. \(index + 1))",
                      "neu: " + measurement(index) + " · " + formSummary(cage))
        case "form_pull":
            guard let found = formCage(i) else { return fail(Self.formMissing) }
            let radius = d(i, "radius")
            guard radius > 0 else { return fail("Freiform: radius muss > 0 sein") }
            let offset = SIMD3<Double>(d(i, "dx"), d(i, "dy"), d(i, "dz"))
            guard simd_length(offset) > 1e-6 else { return fail("Freiform: Verschiebung (dx, dy, dz) fehlt") }
            let grip = SIMD3<Double>(d(i, "x"), d(i, "y"), d(i, "z"))
            var cage = found.cage
            var moved = cage.pull(at: grip, offset: offset, radius: radius)
            if let axis = FormSymmetry.named(i["symmetry"] as? String).axis {
                let box = found.cage.bounds
                let middle: Double = (box.min[axis] + box.max[axis]) / 2
                var twin = grip
                twin[axis] = 2 * middle - grip[axis]
                if simd_distance(twin, grip) > radius * 0.05 {
                    var mirrored = offset
                    mirrored[axis] = -mirrored[axis]
                    moved += cage.pull(at: twin, offset: mirrored, radius: radius)
                }
            }
            guard moved > 0 else {
                var nearest = Double.infinity
                for p in found.cage.points { nearest = min(nearest, simd_distance(p, grip)) }
                return fail("Freiform: kein Käfigpunkt im Radius – der nächste liegt \(fmt(nearest)) mm vom Griffpunkt. "
                            + "radius größer wählen oder vorher form_refine.")
            }
            let name = model.bodies[found.index].name
            if let error = model.applyForm(cage, to: found.index, step: "KI: Freiform ziehen") {
                return fail("Freiform \(name): \(error)")
            }
            return ok("\(name): \(moved) Käfigpunkte gezogen um (\(fmt(offset.x)), \(fmt(offset.y)), \(fmt(offset.z)))",
                      measurement(found.index) + " – mit view_model prüfen")
        case "form_extrude":
            guard let found = formCage(i) else { return fail(Self.formMissing) }
            let distance = d(i, "distance")
            guard abs(distance) > 1e-6 else { return fail("Freiform: distance fehlt") }
            let spot = SIMD3<Double>(d(i, "x"), d(i, "y"), d(i, "z"))
            var cage = found.cage
            guard let face = cage.nearestFace(to: spot) else { return fail("Freiform: kein Viereck gefunden") }
            var chosen: [Int] = [face]
            if let axis = FormSymmetry.named(i["symmetry"] as? String).axis {
                let box = found.cage.bounds
                let middle: Double = (box.min[axis] + box.max[axis]) / 2
                var twin = spot
                twin[axis] = 2 * middle - spot[axis]
                if let partner = cage.nearestFace(to: twin), partner != face { chosen.append(partner) }
            }
            guard cage.faces.count + chosen.count * 4 <= FormEditor.maxFaces else {
                return fail("Freiform: Der Käfig hat schon \(cage.faces.count) Vierecke – mehr werden zu schwer")
            }
            // Liegen Viereck und Spiegelbild aneinander, wachsen sie gemeinsam heraus (sonst entstünde eine Kerbe)
            var groups: [Set<Int>] = chosen.map { Set([$0]) }
            if chosen.count == 2, !Set(cage.faces[chosen[0]]).isDisjoint(with: cage.faces[chosen[1]]) {
                groups = [Set(chosen)]
            }
            for group in groups {
                guard cage.extrude(group, distance: distance) else {
                    return fail("Freiform: Herausziehen ging an dieser Stelle nicht")
                }
            }
            let name = model.bodies[found.index].name
            if let error = model.applyForm(cage, to: found.index, step: "KI: Freiform herausziehen") {
                return fail("Freiform \(name): \(error)")
            }
            return ok("\(name): \(chosen.count) Viereck(e) um \(fmt(distance)) mm herausgezogen",
                      measurement(found.index) + " · " + formSummary(cage))
        case "form_refine":
            guard let found = formCage(i) else { return fail(Self.formMissing) }
            guard found.cage.faces.count * 4 <= FormEditor.maxFaces else {
                return fail("Freiform: Der Käfig hat schon \(found.cage.faces.count) Vierecke – noch feiner wird zu schwer")
            }
            let finer = found.cage.refined()
            let name = model.bodies[found.index].name
            if let error = model.applyForm(finer, to: found.index, step: "KI: Freiform verfeinern") {
                return fail("Freiform \(name): \(error)")
            }
            return ok("\(name): Käfig verfeinert", formSummary(finer))
        default:
            return nil
        }
    }
}
