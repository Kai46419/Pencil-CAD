import Foundation
import simd

// Build 150 (Kai: „mach unsere KI besser als Extrudo“): weitere Werkzeuge für den KI-Assistenten. Bisher konnte er
// nur zeichnen, extrudieren, runden, Grundkörper, Bohrung von oben und Boolesch. Jetzt dazu:
// Drehen, Sweep, Loft, Muster (linear, kreisförmig), Spiegeln, Schale, Skalieren, Kopieren, Teilen, Kegel, Torus,
// Bohrung in beliebiger Richtung, Kanten und Flächen auflisten (gezielt runden bzw. öffnen), Passung prüfen,
// Rückgängig, Blech (Blechteil aus Skizze, Lasche, Kasten, Entfalten). Wo es eine Modellfunktion mit Verlauf gibt
// (previewRevolve, previewShell …), läuft der Schritt darüber und steht als echtes Feature im Verlauf.
// „view_model“ (Bild des Modells) führt das Panel selbst aus, weil es auf die Ansicht warten muss (AIPanel.swift).

extension AITools {
    private static let modeProperty: [String: Any] = ["type": "string", "enum": ["new", "join", "cut"],
                                                      "description": "new = neuer Körper (Standard), join = anfügen, cut = abziehen"]
    private static let axisProperty: [String: Any] = ["type": "string", "enum": ["x", "y", "z"]]
    private static let integers: [String: Any] = ["type": "array", "items": ["type": "integer"]]

    static let extraDefinitions: [[String: Any]] = [
        tool("revolve", "Bereiche einer Skizze um eine Achse drehen (Rotationsteil, echtes Feature). Die Achse geht durch "
             + "(ax, ay, az) in Richtung axis (Weltachse) und darf das Profil nicht schneiden – zeichne das halbe Profil "
             + "auf einer Seite der Achse. degrees: 360 = voll.",
             ["sketch": int("Skizzennummer"), "regions": integers, "axis": axisProperty, "ax": num("Achspunkt X"),
              "ay": num("Achspunkt Y"), "az": num("Achspunkt Z"), "degrees": num("Winkel, Standard 360"),
              "mode": modeProperty],
             required: ["sketch", "axis"]),
        tool("sweep", "Profil (Bereiche einer Skizze) entlang eines Pfads ziehen. Der Pfad ist eine zweite Skizze aus "
             + "zusammenhängenden Linien/Bögen/Spline, die am Profil beginnt und senkrecht zur Profilebene startet.",
             ["sketch": int("Profilskizze"), "regions": integers, "path_sketch": int("Pfadskizze"), "mode": modeProperty],
             required: ["sketch", "path_sketch"]),
        tool("loft", "Übergangskörper durch mehrere Querschnitte in dieser Reihenfolge. Jeder Querschnitt ist ein Bereich "
             + "einer eigenen Skizze auf einer versetzten Ebene (sketch_profile mit offset).",
             ["sections": ["type": "array", "items": ["type": "object",
                                                      "properties": ["sketch": ["type": "integer"],
                                                                     "region": ["type": "integer"]],
                                                      "required": ["sketch"]]],
              "mode": modeProperty],
             required: ["sections"]),
        tool("pattern_linear", "Körper als Reihe bzw. Raster kopieren: count Stück im Abstand spacing entlang direction; "
             + "optional zweite Richtung (count2, spacing2, direction2). Ohne join_with ist jede Kopie ein eigener "
             + "Körper; mit join_with werden Original und Kopien sofort mit diesem Körper zu EINEM Körper vereinigt.",
             ["body": int("Körpernummer"), "count": int("Anzahl in Richtung 1 (mit Original)"),
              "join_with": int("Träger-Körpernummer: Original und Kopien werden mit ihm zu einem Körper vereinigt"),
              "spacing": num("Abstand in Richtung 1"), "direction": axisProperty, "count2": int("Anzahl in Richtung 2"),
              "spacing2": num("Abstand in Richtung 2"), "direction2": axisProperty],
             required: ["body", "count", "spacing"]),
        tool("pattern_circular", "Körper im Kreis kopieren: count Stück (mit Original) um die Achse durch (ax, ay, az), "
             + "verteilt über degrees (360 = gleichmäßig rundum). Ohne join_with ist jede Kopie ein eigener Körper; "
             + "mit join_with (z. B. die Nabe eines Schaufelrads) werden Original und Kopien sofort mit diesem Körper "
             + "zu EINEM Körper vereinigt.",
             ["body": int("Körpernummer"), "count": int("Anzahl mit Original"), "axis": axisProperty,
              "join_with": int("Träger-Körpernummer: Original und Kopien werden mit ihm zu einem Körper vereinigt"),
              "ax": num("Achspunkt X"), "ay": num("Achspunkt Y"), "az": num("Achspunkt Z"), "degrees": num("Standard 360")],
             required: ["body", "count"]),
        tool("mirror_body", "Körper an einer Ebene spiegeln. plane: YZ (spiegelt in X), XZ (in Y), XY (in Z); position = "
             + "Lage der Ebene auf ihrer Achse. keep_original false ersetzt den Körper.",
             ["body": int("Körpernummer"), "plane": ["type": "string", "enum": ["YZ", "XZ", "XY"]],
              "position": num("Koordinate der Ebene, Standard 0"), "keep_original": ["type": "boolean"]],
             required: ["body", "plane"]),
        tool("shell", "Körper aushöhlen (Wandstärke nach innen). open: Seite, die offen bleibt (top, bottom, front = −Y, "
             + "back = +Y, left = −X, right = +X) oder none = geschlossener Hohlkörper. Statt open auch faces mit "
             + "Flächennummern aus list_faces.",
             ["body": int("Körpernummer"), "thickness": num("Wandstärke"),
              "open": ["type": "string", "enum": ["top", "bottom", "front", "back", "left", "right", "none"]],
              "faces": integers],
             required: ["body", "thickness"]),
        tool("scale_body", "Körper um seine Mitte skalieren: factor gleichmäßig oder fx, fy, fz je Achse.",
             ["body": int("Körpernummer"), "factor": num("gleichmäßig"), "fx": num("X"), "fy": num("Y"), "fz": num("Z")],
             required: ["body"]),
        tool("copy_body", "Körper kopieren und die Kopie um (dx, dy, dz) verschieben.",
             ["body": int("Körpernummer"), "dx": num("X"), "dy": num("Y"), "dz": num("Z"), "name": text],
             required: ["body"]),
        tool("split_body", "Körper an einer achsparallelen Ebene in zwei Körper teilen. axis = Normale der Ebene, "
             + "position = Koordinate auf dieser Achse.",
             ["body": int("Körpernummer"), "axis": axisProperty, "position": num("Koordinate")],
             required: ["body", "axis", "position"]),
        tool("add_cone", "Kegel bzw. Kegelstumpf: Grundkreis-Mitte (x, y, z), Achse x/y/z (Standard z).",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Grundfläche Z"), "diameter": num("Durchmesser unten"),
              "top_diameter": num("Durchmesser oben, 0 = spitz"), "height": num("Höhe"), "axis": axisProperty, "name": text],
             required: ["diameter", "height"]),
        tool("add_torus", "Torus (Ring) um (x, y, z), Achse x/y/z (Standard z).",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Mitte Z"), "diameter": num("Ringdurchmesser (Mitte Rohr)"),
              "tube_diameter": num("Rohrdurchmesser"), "axis": axisProperty, "name": text],
             required: ["diameter", "tube_diameter"]),
        tool("cut_cylinder", "Bohrung bzw. runder Ausschnitt in beliebiger Richtung: Zylinder ab (x, y, z) entlang axis "
             + "(Länge length, negativ = Gegenrichtung) von einem Körper abziehen.",
             ["body": int("Körpernummer"), "x": num("Start X"), "y": num("Start Y"), "z": num("Start Z"),
              "axis": axisProperty, "diameter": num("Durchmesser"), "length": num("Länge entlang der Achse")],
             required: ["body", "axis", "diameter", "length"]),
        tool("list_edges", "Kanten eines Körpers mit Nummer, Art, Länge und Lage (für fillet_edges mit edges und "
             + "sheet_flange). Höchstens 80.",
             ["body": int("Körpernummer")], required: ["body"]),
        tool("list_faces", "Flächen eines Körpers mit Nummer, Art, Fläche, Mitte und Normale (für shell mit faces). "
             + "Höchstens 60.",
             ["body": int("Körpernummer")], required: ["body"]),
        tool("check_fit", "Zwei Körper prüfen: Überschneidungsvolumen (0 = keine Kollision) und kleinster Abstand.",
             ["body_a": int("Körper A"), "body_b": int("Körper B")], required: ["body_a", "body_b"]),
        tool("undo_last", "Den letzten Schritt im Verlauf zurücknehmen (wenn er falsch war).", [:], required: []),
        tool("view_model", "Bild des Modells ansehen. view: iso (Standard), top, bottom, front (von −Y), back, left, right.",
             ["view": ["type": "string", "enum": ["iso", "top", "bottom", "front", "back", "left", "right"]]],
             required: []),
        tool("sheet_from_sketch", "Blechteil aus einem geschlossenen Skizzenbereich (flaches Blech mit Dicke). Danach "
             + "lassen sich mit sheet_flange Laschen ankanten und das Teil abwickeln.",
             ["sketch": int("Skizzennummer"), "region": int("Bereichsnummer, Standard 1"), "thickness": num("Blechdicke")],
             required: ["sketch"]),
        tool("sheet_flange", "Lasche an Kanten eines Blechteils ankanten. edges = Kantennummern aus list_edges (gerade "
             + "Außenkanten der Ober- oder Unterseite). angle 90 = rechtwinklig.",
             ["body": int("Blechkörper"), "edges": integers, "height": num("Laschenlänge"), "angle": num("Grad, Standard 90"),
              "flip": ["type": "boolean", "description": "zur anderen Seite kanten"]],
             required: ["body", "edges", "height"]),
        tool("sheet_box", "Gekanteter Blechkasten aus Maßen (Boden mit vier Laschen, Außenmaß).",
             ["length": num("Länge X"), "width": num("Breite Y"), "height": num("Laschenhöhe"),
              "thickness": num("Blechdicke"), "radius": num("Biegeradius innen")],
             required: ["length", "width", "height", "thickness"]),
        tool("sheet_unfold", "Blechteil entfalten (flach, für Zuschnitt und Löcher) bzw. wieder falten.",
             ["body": int("Blechkörper"), "unfold": ["type": "boolean", "description": "true = entfalten, false = falten"]],
             required: ["body"]),
        tool("stress_test", "Belastungsprüfung (lineare Festigkeitsabschätzung): Körper an einer Seite festhalten, an "
             + "einem Punkt mit einer Kraft belasten. fixed = Seite (bottom, top, front = −Y, back = +Y, left = −X, "
             + "right = +X) oder fixed_faces mit Flächennummern. Kraft als Vektor in Newton (1 kg ≈ 9,81 N; nach unten = "
             + "fz negativ). Ergebnis: höchste Vergleichsspannung mit Ort, Sicherheit gegen die Festigkeit, Durchbiegung, "
             + "Grenzkraft. material z. B. PLA, PETG, ABS, TPU, TPU85A, Aluminium, Stahl (Standard: Material des Körpers).",
             ["body": int("Körpernummer"),
              "fixed": ["type": "string", "enum": ["bottom", "top", "front", "back", "left", "right"]],
              "fixed_faces": integers, "x": num("Kraftstelle X"), "y": num("Kraftstelle Y"), "z": num("Kraftstelle Z"),
              "fx": num("Kraft X in N"), "fy": num("Kraft Y in N"), "fz": num("Kraft Z in N"),
              "patch": num("Durchmesser der Druckfläche in mm, Standard 10"), "material": text],
             required: ["body", "x", "y", "z"])
    ]
}

extension AIAgent {
    private func mode(_ i: [String: Any]) -> ExtrudeMode {
        switch i["mode"] as? String ?? "" {
        case "join": return .union
        case "cut": return .cut
        default: return .newBody
        }
    }

    private func integers(_ value: Any?) -> [Int] {
        (value as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }
    }

    /// Bereiche einer Skizze (regions weggelassen = alle)
    private func regionRefs(_ i: [String: Any], key: String = "sketch") -> (sketch: Int, refs: [RegionRef])? {
        let index = Int(d(i, key, -1)) - 1
        guard model.sketches.indices.contains(index) else { return nil }
        let all = model.sketches[index].regions.indices
        let wanted = integers(i["regions"]).map { $0 - 1 }
        let chosen = (wanted.isEmpty ? Array(all) : wanted).filter { all.contains($0) }
        guard !chosen.isEmpty else { return nil }
        return (index, chosen.map { RegionRef(sketch: index, region: $0) })
    }

    /// Vorschau der Modellfunktion übernehmen (ein Schritt im Verlauf) bzw. den Grund des Scheiterns melden
    private func finishPreview(_ title: String, previous: [SceneBody]) -> String {
        guard model.hasPreview else {
            let why = model.message ?? "kein Ergebnis"
            model.resetSelection()
            return fail("\(title): \(why)")
        }
        model.commitPreview()
        model.resetSelection()
        return ok(title, newAndChanged(since: previous))
    }

    /// Build 169 (Kai: 427 Körper, jede Schaufel blieb ein eigener Körper): Original und Kopien eines Musters
    /// gleich mit ihrem Träger (join_with, z. B. der Nabe) zu einem Körper vereinigen
    private func joinPattern(_ i: [String: Any], original: Int, previous: [SceneBody], result: String) -> String {
        guard i["join_with"] != nil, result.hasPrefix("OK"), model.bodies.count > previous.count else { return result }
        guard let target = bodyIndex(i, "join_with") else {
            return result + " Hinweis: join_with-Körper nicht gefunden – die Kopien sind einzelne Körper geblieben."
        }
        var tools = Array(previous.count..<model.bodies.count)
        if original != target { tools.insert(original, at: 0) }
        tools.removeAll { $0 == target }
        guard !tools.isEmpty else { return result }
        let countBefore = model.bodies.count
        let targetName = model.bodies[target].name
        model.applyBoolean(.union, target: target, tools: tools)
        guard model.bodies.count == countBefore - tools.count else {
            if model.bodies.count != countBefore { resetRoundNumbers() }
            return result + " Hinweis: Vereinigen mit „\(targetName)“ fehlgeschlagen"
                + (model.message.map { " (" + $0 + ")" } ?? "") + " – die Kopien sind einzelne Körper geblieben."
        }
        bodiesRemoved(tools)
        let newTarget = target - tools.filter { $0 < target }.count
        guard model.bodies.indices.contains(newTarget) else { return result }
        return ok("Vereinigt: \(tools.count) Körper → \(targetName)",
                  "Muster erstellt und mit „\(targetName)“ zu einem Körper vereinigt: " + measurement(newTarget)
                      + " (Original und Kopien sind darin aufgegangen, Nummern rücken auf)")
    }

    private func vec(_ p: SIMD3<Double>) -> String { "(\(fmt(p.x)), \(fmt(p.y)), \(fmt(p.z)))" }

    /// Ebene Fläche, die in eine Richtung zeigt und dort am weitesten außen liegt
    private func outerFace(_ shape: PCKShape, toward direction: SIMD3<Double>) -> Int? {
        var best: (face: Int, reach: Double)?
        for face in 1...max(shape.faceCount, 1) {
            guard let plane = shape.plane(ofFace: face)?.map(\.doubleValue), plane.count >= 6 else { continue }
            let normal = SIMD3(plane[3], plane[4], plane[5])
            guard simd_dot(normal, direction) > 0.99 else { continue }
            let reach = simd_dot(SIMD3(plane[0], plane[1], plane[2]), direction)
            if reach > (best?.reach ?? -.infinity) { best = (face, reach) }
        }
        return best?.face
    }

    /// Weitere Werkzeuge; nil = unbekannt
    func runExtra(_ call: AIToolCall) -> String? {
        let i = call.input
        switch call.name {
        case "revolve":
            guard let picked = regionRefs(i) else { return fail("Drehen: Skizze bzw. Bereich nicht gefunden") }
            let degrees = d(i, "degrees", 360)
            let previous = model.bodies
            model.resetSelection()
            model.selectRegions(picked.refs)
            model.previewRevolve(axisOrigin: [d(i, "ax"), d(i, "ay"), d(i, "az")], axis: axisVector(i["axis"] as? String),
                                 degrees: degrees == 0 ? 360 : degrees, mode: mode(i))
            return finishPreview("Drehen \(fmt(degrees == 0 ? 360 : degrees))° um \(i["axis"] as? String ?? "z")", previous: previous)
        case "sweep":
            guard let picked = regionRefs(i) else { return fail("Sweep: Profilskizze bzw. Bereich nicht gefunden") }
            let path = Int(d(i, "path_sketch", -1)) - 1
            guard model.sketches.indices.contains(path) else { return fail("Sweep: Pfadskizze nicht gefunden") }
            let previous = model.bodies
            model.resetSelection()
            model.selectRegions(picked.refs)
            model.previewSweep(pathSketch: path, mode: mode(i))
            return finishPreview("Sweep entlang \(model.sketches[path].name)", previous: previous)
        case "loft":
            var refs: [RegionRef] = []
            for raw in i["sections"] as? [[String: Any]] ?? [] {
                let sketch = Int(d(raw, "sketch", -1)) - 1
                let region = Int(d(raw, "region", 1)) - 1
                guard model.sketches.indices.contains(sketch), model.sketches[sketch].regions.indices.contains(region) else {
                    return fail("Loft: Querschnitt Skizze \(sketch + 1), Bereich \(region + 1) nicht gefunden")
                }
                refs.append(RegionRef(sketch: sketch, region: region))
            }
            guard refs.count >= 2 else { return fail("Loft braucht mindestens zwei Querschnitte") }
            let previous = model.bodies
            model.resetSelection()
            model.selectRegions(refs)
            model.previewLoft(mode: mode(i))
            return finishPreview("Loft durch \(refs.count) Querschnitte", previous: previous)
        case "pattern_linear":
            guard let index = bodyIndex(i) else { return fail("Muster: Körper nicht gefunden") }
            let count = max(1, Int(d(i, "count", 1))), count2 = max(1, Int(d(i, "count2", 1)))
            guard count * count2 >= 2, count * count2 <= 200 else { return fail("Muster: Anzahl 2 bis 200") }
            let previous = model.bodies
            model.selectBodies([index])
            model.previewLinearPattern(count: count, spacing: d(i, "spacing"), direction: axisVector(i["direction"] as? String ?? "x"),
                                       count2: count2, spacing2: d(i, "spacing2"),
                                       direction2: axisVector(i["direction2"] as? String ?? "y"))
            return joinPattern(i, original: index, previous: previous,
                               result: finishPreview("Muster \(count)×\(count2) von \(previous[index].name)", previous: previous))
        case "pattern_circular":
            guard let index = bodyIndex(i) else { return fail("Kreismuster: Körper nicht gefunden") }
            let count = Int(d(i, "count", 0))
            guard count >= 2, count <= 200 else { return fail("Kreismuster: Anzahl 2 bis 200") }
            let degrees = d(i, "degrees", 360)
            let previous = model.bodies
            model.selectBodies([index])
            model.previewCircularPattern(count: count, angle: degrees == 0 ? 360 : degrees,
                                         axisOrigin: [d(i, "ax"), d(i, "ay"), d(i, "az")],
                                         axis: axisVector(i["axis"] as? String))
            return joinPattern(i, original: index, previous: previous,
                               result: finishPreview("Kreismuster \(count)× von \(previous[index].name)", previous: previous))
        case "mirror_body":
            guard let index = bodyIndex(i), let plane = MirrorPlane(rawValue: (i["plane"] as? String ?? "YZ").uppercased()) else {
                return fail("Spiegeln: Körper bzw. Ebene nicht gefunden")
            }
            let keep = (i["keep_original"] as? Bool) ?? true
            let previous = model.bodies
            model.selectBodies([index])
            model.previewMirror(plane, keepOriginal: keep, at: (origin: plane.normal * d(i, "position"), normal: plane.normal))
            return finishPreview("Spiegeln an \(plane.rawValue) bei \(fmt(d(i, "position")))", previous: previous)
        case "shell":
            return shell(i)
        case "scale_body":
            guard let index = bodyIndex(i) else { return fail("Skalieren: Körper nicht gefunden") }
            let uniform = d(i, "factor", 1)
            let factors = SIMD3<Double>(d(i, "fx", uniform), d(i, "fy", uniform), d(i, "fz", uniform))
            guard factors.x > 0, factors.y > 0, factors.z > 0 else { return fail("Skalieren: Faktoren müssen > 0 sein") }
            let previous = model.bodies
            model.selectBodies([index])
            model.previewScale(factors: factors)
            return finishPreview("Skalieren × \(fmt(factors.x))/\(fmt(factors.y))/\(fmt(factors.z))", previous: previous)
        case "copy_body":
            guard let index = bodyIndex(i),
                  let moved = model.bodies[index].shape.translated(by: [d(i, "dx"), d(i, "dy"), d(i, "dz")]) else {
                return fail("Kopieren: Körper nicht gefunden")
            }
            var copy = model.bodies[index].with(moved).unlinked()
            let given = (i["name"] as? String) ?? ""
            copy.name = given.isEmpty ? copy.name + " (Kopie)" : given
            model.commit(model.bodies + [copy], name: "KI: Kopieren")
            return ok("Kopie von \(model.bodies[index].name) (Nr. \(model.bodies.count))", "neu: " + measurement(model.bodies.count - 1))
        case "split_body":
            guard let index = bodyIndex(i) else { return fail("Teilen: Körper nicht gefunden") }
            let normal = axisVector(i["axis"] as? String)
            guard let parts = model.bodies[index].shape.split(planeOrigin: normal * d(i, "position"), normal: normal),
                  parts.count >= 2 else {
                return fail("Teilen: die Ebene schneidet \(model.bodies[index].name) nicht")
            }
            var list = model.bodies
            let original = list[index]
            list[index] = original.with(parts[0])
            for (k, part) in parts.dropFirst().enumerated() {
                var piece = original.with(part).unlinked()
                piece.name = original.name + " (\(k + 2))"
                list.append(piece)
            }
            let previous = model.bodies
            model.commit(list, name: "KI: Teilen")
            return ok("\(original.name) in \(parts.count) Körper geteilt", newAndChanged(since: previous))
        case "add_cone":
            let dia = d(i, "diameter"), top = d(i, "top_diameter"), h = d(i, "height")
            guard dia > 0, top >= 0, h > 0 else { return fail("Kegel: Maße ungültig") }
            return addBody(PCKShape.cone(base: [d(i, "x"), d(i, "y"), d(i, "z")], axis: axisVector(i["axis"] as? String),
                                         bottomRadius: dia / 2, topRadius: top / 2, height: h),
                           name: i["name"], kind: "Kegel Ø\(fmt(dia))/\(fmt(top))×\(fmt(h))")
        case "add_torus":
            let dia = d(i, "diameter"), tube = d(i, "tube_diameter")
            guard dia > 0, tube > 0, tube < dia else { return fail("Torus: Rohrdurchmesser muss kleiner als der Ring sein") }
            return addBody(PCKShape.torus(center: [d(i, "x"), d(i, "y"), d(i, "z")], axis: axisVector(i["axis"] as? String),
                                          majorRadius: dia / 2, minorRadius: tube / 2),
                           name: i["name"], kind: "Torus Ø\(fmt(dia)), Rohr Ø\(fmt(tube))")
        case "cut_cylinder":
            guard let index = bodyIndex(i) else { return fail("Ausschnitt: Körper nicht gefunden") }
            let dia = d(i, "diameter"), length = d(i, "length")
            guard dia > 0, length != 0 else { return fail("Ausschnitt: Durchmesser und Länge angeben") }
            let axis = axisVector(i["axis"] as? String) * (length < 0 ? -1 : 1)
            let base = SIMD3<Double>(d(i, "x"), d(i, "y"), d(i, "z"))
            let shape = model.bodies[index].shape
            guard let tool = PCKShape.cylinder(base: base, axis: axis, radius: dia / 2, height: abs(length)),
                  let cut = shape.cutting(tool), cut.faceCount > 0, cut.volume < shape.volume - 1e-9 else {
                return fail("Ausschnitt Ø\(fmt(dia)) ab \(vec(base)) trifft \(model.bodies[index].name) nicht")
            }
            replace(index, with: cut, name: "Ausschnitt Ø\(fmt(dia))")
            return ok("Ausschnitt Ø\(fmt(dia)) × \(fmt(abs(length))) in \(model.bodies[index].name)", measurement(index))
        case "list_edges":
            guard let index = bodyIndex(i) else { return fail("Kanten: Körper nicht gefunden") }
            return listEdges(index)
        case "list_faces":
            guard let index = bodyIndex(i) else { return fail("Flächen: Körper nicht gefunden") }
            return listFaces(index)
        case "check_fit":
            guard let a = bodyIndex(i, "body_a"), let b = bodyIndex(i, "body_b"), a != b else {
                return fail("Passung: Körper nicht gefunden")
            }
            let first = model.bodies[a].shape, second = model.bodies[b].shape
            let overlap = first.intersecting(second)?.volume ?? 0
            var text = overlap > 1e-6 ? "KOLLISION: Überschneidung \(fmt(overlap)) mm³" : "keine Überschneidung"
            if let gap = first.minimumDistance(to: second)?.map(\.doubleValue), gap.count >= 7 {
                text += String(format: ", kleinster Abstand %.3f mm", gap[0])
                    + " zwischen \(vec(SIMD3(gap[1], gap[2], gap[3]))) und \(vec(SIMD3(gap[4], gap[5], gap[6])))"
            }
            log.append("· Passung \(model.bodies[a].name) / \(model.bodies[b].name): \(overlap > 1e-6 ? "Kollision" : "frei")")
            return text
        case "undo_last":
            guard model.canUndo else { return fail("Rückgängig: nichts zum Zurücknehmen") }
            model.undo()
            resetRoundNumbers()
            log.append("· Letzten Schritt zurückgenommen")
            return "Zurückgenommen. Aktuell: " + (model.bodies.isEmpty ? "keine Körper"
                : model.bodies.indices.map { measurement($0) }.joined(separator: "; "))
        case "sheet_from_sketch":
            guard model.sheetAvailable else { return fail("Blech: " + (model.sheetUnavailableReason ?? "Blechmodul fehlt")) }
            let sketch = Int(d(i, "sketch", -1)) - 1
            let region = Int(d(i, "region", 1)) - 1
            guard model.sketches.indices.contains(sketch), model.sketches[sketch].regions.indices.contains(region) else {
                return fail("Blechteil: Skizze bzw. Bereich nicht gefunden")
            }
            let thickness = d(i, "thickness")
            let previous = model.bodies
            guard model.createSheetBaseFlange(sketch: sketch, regions: [region], thickness: thickness > 0 ? thickness : nil) else {
                return fail("Blechteil: " + (model.message ?? model.sheetDocument.lastError ?? "nicht möglich"))
            }
            return ok("Blechteil aus \(model.sketches[sketch].name)" + (thickness > 0 ? ", \(fmt(thickness)) mm" : ""),
                      newAndChanged(since: previous))
        case "sheet_flange":
            return sheetFlange(i)
        case "sheet_box":
            guard model.sheetAvailable else { return fail("Blech: " + (model.sheetUnavailableReason ?? "Blechmodul fehlt")) }
            let height = d(i, "height"), thickness = d(i, "thickness")
            let spec = SheetBoxSpec(length: d(i, "length"), width: d(i, "width"), thickness: thickness,
                                    radius: d(i, "radius", thickness), outer: true,
                                    heights: [height, height, height, height])
            let previous = model.bodies
            guard spec.length > 0, spec.width > 0, height > 0, thickness > 0, model.createSheetBox(spec) else {
                return fail("Blechkasten: " + (model.message ?? model.sheetDocument.lastError ?? "Maße prüfen"))
            }
            return ok("Blechkasten \(fmt(spec.length))×\(fmt(spec.width))×\(fmt(height)), \(fmt(thickness)) mm",
                      newAndChanged(since: previous))
        case "sheet_unfold":
            guard let index = bodyIndex(i), model.isSheetBody(index) else { return fail("Entfalten: kein Blechteil") }
            let unfold = (i["unfold"] as? Bool) ?? true
            let previous = model.bodies
            guard model.setSheetUnfolded(unfold, body: index) else {
                return fail((unfold ? "Entfalten" : "Falten") + ": " + (model.message ?? model.sheetDocument.lastError
                    ?? "schon in diesem Zustand"))
            }
            return ok("\(model.bodies[index].name) \(unfold ? "entfaltet" : "gefaltet")", newAndChanged(since: previous))
        default:
            // Build 152: Baugruppe (AIAssistantAssembly.swift)
            return runAssembly(call)
        }
    }

    private func shell(_ i: [String: Any]) -> String {
        guard let index = bodyIndex(i) else { return fail("Schale: Körper nicht gefunden") }
        let thickness = d(i, "thickness")
        guard thickness > 0 else { return fail("Schale: Wandstärke muss > 0 sein") }
        let shape = model.bodies[index].shape
        var faces = integers(i["faces"]).filter { $0 >= 1 && $0 <= shape.faceCount }
        let open = i["open"] as? String ?? (faces.isEmpty ? "top" : "")
        let directions: [String: SIMD3<Double>] = ["top": [0, 0, 1], "bottom": [0, 0, -1], "front": [0, -1, 0],
                                                   "back": [0, 1, 0], "left": [-1, 0, 0], "right": [1, 0, 0]]
        if faces.isEmpty, let direction = directions[open] {
            guard let face = outerFace(shape, toward: direction) else {
                return fail("Schale: keine ebene Fläche auf der Seite „\(open)“ – Flächen mit list_faces wählen")
            }
            faces = [face]
        }
        let closed = faces.isEmpty
        let previous = model.bodies
        model.resetSelection()
        // Die Modellfunktion arbeitet auf der Flächenauswahl (auch für den geschlossenen Hohlkörper braucht sie eine)
        model.select(face: FaceRef(body: index, face: faces.first ?? 1))
        for face in faces.dropFirst() { model.toggleFace(FaceRef(body: index, face: face), commitsPreview: false) }
        model.previewShell(thickness: thickness, closed: closed)
        return finishPreview("Schale \(fmt(thickness)) mm, " + (closed ? "geschlossen" : "\(faces.count) Fläche(n) offen"),
                             previous: previous)
    }

    private func sheetFlange(_ i: [String: Any]) -> String {
        guard model.sheetAvailable else { return fail("Blech: " + (model.sheetUnavailableReason ?? "Blechmodul fehlt")) }
        guard let index = bodyIndex(i), model.isSheetBody(index) else {
            return fail("Lasche: Körper ist kein Blechteil (erst sheet_from_sketch)")
        }
        let height = d(i, "height"), angle = d(i, "angle", 90)
        guard height > 0 else { return fail("Lasche: Länge muss > 0 sein") }
        let points = integers(i["edges"]).compactMap { SheetEdgePicks.midpoint(EdgeRef(body: index, edge: $0), model: model) }
        guard !points.isEmpty else { return fail("Lasche: Kanten nicht gefunden (Nummern aus list_edges)") }
        let params: SheetJSON = [
            "type": "edge",
            "edges": .array(points.map { SheetJSON($0) }),
            "height": .number(height),
            "angle": SheetCommand.degrees(angle == 0 ? 90 : angle),
            "position": "inside",
            "flip": .bool((i["flip"] as? Bool) == true)
        ]
        let previous = model.bodies
        guard model.appendSheetCommand(SheetCommand("sheet.flange", params), to: index) else {
            return fail("Lasche: " + (model.message ?? model.sheetDocument.lastError ?? "an diesen Kanten nicht möglich"))
        }
        return ok("Lasche \(fmt(height)) mm, \(fmt(angle == 0 ? 90 : angle))° an \(points.count) Kante(n)",
                  newAndChanged(since: previous))
    }

    /// Belastungsprüfung für die KI (rechnet im Hintergrund, darum async – das Panel wartet darauf)
    func stressTest(_ i: [String: Any]) async -> String {
        guard let index = bodyIndex(i) else { return fail("Belastung: Körper nicht gefunden") }
        let shape = model.bodies[index].shape
        var faces = Set(integers(i["fixed_faces"]).filter { $0 >= 1 && $0 <= shape.faceCount })
        if faces.isEmpty {
            let side = i["fixed"] as? String ?? "bottom"
            let directions: [String: SIMD3<Double>] = ["top": [0, 0, 1], "bottom": [0, 0, -1], "front": [0, -1, 0],
                                                       "back": [0, 1, 0], "left": [-1, 0, 0], "right": [1, 0, 0]]
            guard let face = outerFace(shape, toward: directions[side] ?? [0, 0, -1]) else {
                return fail("Belastung: keine ebene Fläche auf der Seite „\(side)“ – fixed_faces aus list_faces angeben")
            }
            faces = [face]
        }
        let force = SIMD3<Double>(d(i, "fx"), d(i, "fy"), d(i, "fz"))
        guard simd_length(force) > 1e-9 else { return fail("Belastung: Kraft (fx, fy, fz in Newton) fehlt") }
        let material = StressMaterial.named((i["material"] as? String) ?? model.bodies[index].material)
        let setup = StressSetup(triangles: model.stressTriangles(body: index),
                                fixedTriangles: model.stressTriangles(body: index, faces: faces),
                                loadPoint: [d(i, "x"), d(i, "y"), d(i, "z")], force: force,
                                patchRadius: max(d(i, "patch", 10), 0.1) / 2, material: material, targetCells: 4000,
                                thinLayers: 1)
        let outcome = await Task.detached(priority: .userInitiated) { StressCheck.run(setup, cancel: nil) }.value
        switch outcome {
        case .failure(let failure):
            return fail("Belastung: " + failure.message)
        case .success(let result):
            let safety = result.safety
            let verdict = safety >= 2 ? "hält" : safety >= 1 ? "knapp" : "HÄLT NICHT"
            log.append("✓ Belastung \(fmt(simd_length(force))) N auf \(model.bodies[index].name) (\(material.name)): "
                       + "\(verdict), Sicherheit \(String(format: "%.1f", min(safety, 999)))")
            return "Belastungsprüfung \(material.name) (E \(fmt(material.modulus)) MPa, Festigkeit \(fmt(material.strength)) MPa): "
                + "höchste Vergleichsspannung \(String(format: "%.1f", result.peak)) MPa bei \(vec(result.peakPoint)), "
                + "Sicherheit \(String(format: "%.2f", min(safety, 999))) (\(verdict)), Durchbiegung "
                + "\(String(format: "%.2f", result.deflection)) mm, Grenzkraft etwa \(fmt(result.limitForce)) N. "
                + "Abschätzung für Vollmaterial; gedruckte Teile halten quer zu den Schichten weniger."
        }
    }

    private func listEdges(_ index: Int) -> String {
        let shape = model.bodies[index].shape
        var numbers = Set<Int>()
        for face in 1...max(shape.faceCount, 1) {
            for number in shape.edgeNumbers(ofFace: face) { numbers.insert(number.intValue) }
        }
        var lines: [String] = []
        for edge in numbers.sorted().prefix(80) {
            guard let g = shape.geometry(ofEdge: edge)?.map(\.doubleValue), g.count >= 15 else { continue }
            let start = SIMD3(g[2], g[3], g[4]), end = SIMD3(g[5], g[6], g[7])
            switch Int(g[0]) {
            case 0:
                lines.append("edge \(edge): Strecke \(fmt(g[1])) mm, \(vec(start)) → \(vec(end))")
            case 1:
                let closed = g.count > 17 && g[17] > 0.5
                lines.append("edge \(edge): \(closed ? "Kreis" : "Bogen") R \(fmt(g[14])), Mitte \(vec(SIMD3(g[8], g[9], g[10]))), "
                    + "Länge \(fmt(g[1])) mm")
            default:
                lines.append("edge \(edge): Kurve \(fmt(g[1])) mm, \(vec(start)) → \(vec(end))")
            }
        }
        log.append("· \(lines.count) Kanten von \(model.bodies[index].name) gelesen")
        let more = numbers.count > 80 ? " (weitere \(numbers.count - 80) nicht gezeigt)" : ""
        return lines.isEmpty ? "keine Kanten" : lines.joined(separator: "\n") + more
    }

    private func listFaces(_ index: Int) -> String {
        let shape = model.bodies[index].shape
        let kinds = ["eben", "Zylinder", "Kegel", "Kugel", "Torus", "Freiform"]
        var lines: [String] = []
        for face in 1...max(min(shape.faceCount, 60), 1) {
            let surface = shape.surface(ofFace: face)?.map(\.doubleValue) ?? []
            let kind = surface.first.map { Int($0) } ?? 5
            var line = "face \(face): \(kinds[min(max(kind, 0), 5)]), \(fmt(shape.area(ofFace: face))) mm²"
            if kind == 1, surface.count > 1 { line += ", R \(fmt(surface[1]))" }
            // Build 152: Achse runder Flächen – daraus nimmt die KI die Gelenkachse (add_joint)
            if kind == 1, let round = model.cylinder(of: FaceRef(body: index, face: face)) {
                line += ", Achse durch \(vec(round.origin)) Richtung \(vec(round.axis))"
            }
            if let center = model.mesh.centroid(of: FaceRef(body: index, face: face)) {
                line += ", Mitte \(vec(SIMD3<Double>(center)))"
            }
            if let plane = shape.plane(ofFace: face)?.map(\.doubleValue), plane.count >= 6 {
                line += ", Normale \(vec(SIMD3(plane[3], plane[4], plane[5])))"
            }
            lines.append(line)
        }
        log.append("· \(lines.count) Flächen von \(model.bodies[index].name) gelesen")
        let more = shape.faceCount > 60 ? " (weitere \(shape.faceCount - 60) nicht gezeigt)" : ""
        return lines.joined(separator: "\n") + more
    }
}
