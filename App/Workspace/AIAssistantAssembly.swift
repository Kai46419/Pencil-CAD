import Foundation
import simd

// Build 152 (Kai: „echte Baugruppen mit Gelenken“, Vorbild Extrudo „Mates“): die KI kann Gelenke anlegen, die
// Baugruppe in eine Stellung bringen, Gelenke koppeln und einen Bereich auf Kollisionen durchfahren.

extension AITools {
    static let assemblyDefinitions: [[String: Any]] = [
        tool("add_joint", "Gelenk zwischen zwei Körpern anlegen (Baugruppe). kind rotate = Drehgelenk um die Achse "
             + "(Scharnier, Welle), slide = Schiebegelenk entlang der Achse (Schublade, Führung). Die Achse geht durch "
             + "(x, y, z) in Richtung axis (Weltachse) oder (dx, dy, dz). base_body = Körper, an dem das Gelenk sitzt; "
             + "weglassen = fest im Raum. Hängt base_body selbst an einem Gelenk, wandert dieses Gelenk mit (Kette). "
             + "min/max = Anschläge in Grad bzw. mm, 0 = jetzige Lage. min = max = 0: ohne Anschlag, frei drehend "
             + "(Rotor, Rad, Welle).",
             ["moving_body": int("Körper, der sich bewegt"), "base_body": int("Körper, an dem das Gelenk sitzt (optional)"),
              "kind": ["type": "string", "enum": ["rotate", "slide"]],
              "x": num("Achspunkt X"), "y": num("Achspunkt Y"), "z": num("Achspunkt Z"),
              "axis": ["type": "string", "enum": ["x", "y", "z"]],
              "dx": num("Richtung X (statt axis)"), "dy": num("Richtung Y"), "dz": num("Richtung Z"),
              "min": num("unterer Anschlag"), "max": num("oberer Anschlag"), "name": text],
             required: ["moving_body", "kind", "x", "y", "z"]),
        tool("list_joints", "Alle Gelenke der Baugruppe mit Nummer, Art, Teilen, Stellung, Anschlägen und Kopplung.",
             [:], required: []),
        tool("set_joints", "Baugruppe in eine Stellung bringen: je Gelenk ein Wert (Grad bzw. mm, absolut, 0 = Lage beim "
             + "Anlegen). Teile, die an einem bewegten Teil hängen, und gekoppelte Gelenke laufen mit. Meldet neue "
             + "Kollisionen. check_only true = nur prüfen, Modell bleibt.",
             ["values": ["type": "array",
                         "items": ["type": "object",
                                   "properties": ["joint": ["type": "integer"], "value": ["type": "number"]],
                                   "required": ["joint", "value"]]],
              "check_only": ["type": "boolean"]],
             required: ["values"]),
        tool("sweep_joint", "Ein Gelenk von Anschlag zu Anschlag (oder from…to) in Schritten durchfahren und sagen, in "
             + "welchem Bereich Teile kollidieren. Ändert das Modell nicht.",
             ["joint": int("Gelenknummer"), "from": num("Start, Standard unterer Anschlag"),
              "to": num("Ende, Standard oberer Anschlag"), "steps": int("Schritte, Standard 12, höchstens 36")],
             required: ["joint"]),
        tool("couple_joints", "Gelenk an ein anderes koppeln: Stellung = ratio × Stellung von driver (Zahnradpaar: "
             + "ratio = −Zähne_Antrieb/Zähne_Abtrieb; Zahnstange: mm je Grad). driver 0 = Kopplung lösen.",
             ["joint": int("Gelenk, das folgt"), "driver": int("Gelenk, das antreibt (0 = lösen)"),
              "ratio": num("Übersetzung, Standard 1")],
             required: ["joint", "driver"]),
        tool("animate_joint", "Bewegung ZEIGEN: das Gelenk läuft sichtbar im Modell (nur Darstellung, das Modell bleibt, wie "
             + "es ist). Für „dreh dich mal“, „zeig, wie es aufgeht“, „fahr das Tor zu“. Gelenk mit Anschlägen: fährt "
             + "zwischen ihnen hin und zurück. Gelenk ohne Anschlag (min = max): läuft durch, z. B. 360° je Durchgang. "
             + "Gekoppelte Gelenke und alles, was daran hängt, laufen mit.",
             ["joint": int("Gelenknummer"), "from": num("Start (Standard: unterer Anschlag bzw. jetzige Lage)"),
              "to": num("Ende (Standard: oberer Anschlag bzw. +360°/+100 mm)"),
              "cycles": int("Durchgänge, Standard 2 bzw. 3"), "seconds": num("Dauer eines Durchgangs, Standard 3"),
              "back_and_forth": ["type": "boolean", "description": "hin und zurück statt durchlaufend"]],
             required: ["joint"]),
        tool("remove_joint", "Gelenk löschen (die Körper bleiben, wo sie sind).", ["joint": int("Gelenknummer")],
             required: ["joint"])
    ]
}

extension AIAgent {
    private func jointIndex(_ input: [String: Any], _ key: String = "joint") -> Int? {
        let index = Int(d(input, key, -1)) - 1
        return model.joints.indices.contains(index) ? index : nil
    }

    private func point(_ p: SIMD3<Double>) -> String { "(\(fmt(p.x)), \(fmt(p.y)), \(fmt(p.z)))" }

    /// Gelenk bewegt zeigen (wartet, bis die Animation fertig ist)
    func animateJoint(_ i: [String: Any]) async -> String {
        guard let index = jointIndex(i) else { return fail("Animation: Gelenk nicht gefunden – erst add_joint") }
        var shown = model.joints[index]
        // Gekoppeltes Gelenk: der Antrieb läuft, es folgt von selbst
        if let driver = model.joint(shown.driver) { shown = driver }
        let free = shown.minimum >= shown.maximum
        let from = d(i, "from", free ? shown.value : shown.minimum)
        let to = d(i, "to", free ? shown.value + (shown.kind == .rotate ? 360 : 100) : shown.maximum)
        let seconds = max(0.5, min(10, d(i, "seconds", 3)))
        let cycles = max(1, min(Int(30 / seconds), Int(d(i, "cycles", free ? 3 : 2))))
        let pingPong = (i["back_and_forth"] as? Bool) ?? !free
        await model.playJoint(shown.id, from: from, to: to, cycles: cycles, seconds: seconds, pingPong: pingPong)
        log.append("✓ „\(shown.name)“ bewegt gezeigt: \(fmt(from)) → \(fmt(to)) \(shown.kind.unit), \(cycles)×")
        return "Animation gezeigt (\(fmt(from)) → \(fmt(to)) \(shown.kind.unit), \(cycles) Durchgänge). Das Modell steht "
            + "unverändert in der Ausgangslage."
    }

    /// Werkzeuge der Baugruppe; nil = unbekannt
    func runAssembly(_ call: AIToolCall) -> String? {
        let i = call.input
        switch call.name {
        case "add_joint":
            guard let moving = bodyIndex(i, "moving_body") else { return fail("Gelenk: bewegter Körper nicht gefunden") }
            var base: Int?
            if Int(d(i, "base_body", 0)) > 0 {
                guard let found = bodyIndex(i, "base_body"), found != moving else {
                    return fail("Gelenk: base_body nicht gefunden oder gleich dem bewegten Körper")
                }
                base = found
            }
            let kind: AssemblyJoint.Kind = (i["kind"] as? String) == "slide" ? .slide : .rotate
            var axis = axisVector(i["axis"] as? String)
            let custom = SIMD3<Double>(d(i, "dx"), d(i, "dy"), d(i, "dz"))
            if simd_length(custom) > 1e-9 { axis = simd_normalize(custom) }
            let origin = SIMD3<Double>(d(i, "x"), d(i, "y"), d(i, "z"))
            let low = d(i, "min", kind == .rotate ? -180 : 0), high = d(i, "max", kind == .rotate ? 180 : 100)
            let wanted = (i["name"] as? String) ?? "\(model.bodies[moving].name) \(kind == .rotate ? "drehen" : "schieben")"
            guard let joint = model.addJoint(name: wanted, kind: kind, moving: moving, base: base, origin: origin,
                                             axis: axis, minimum: low, maximum: high) else {
                return fail("Gelenk: " + (model.message ?? "nicht möglich"))
            }
            return ok("\(joint.kind.title) „\(joint.name)“ angelegt",
                      "joint \(model.joints.count): \(joint.kind.title), \(model.partName(joint.moving)) an "
                          + "\(model.partName(joint.base)), Achse durch \(point(origin)) Richtung \(point(axis)), "
                          + "\(fmt(joint.minimum))…\(fmt(joint.maximum)) \(joint.kind.unit)")
        case "list_joints":
            let lines = model.assemblySummary
            log.append("· \(lines.count) Gelenke gelesen")
            return lines.isEmpty ? "keine Gelenke" : lines.joined(separator: "\n")
        case "set_joints":
            var targets: [UUID: Double] = [:]
            for entry in i["values"] as? [[String: Any]] ?? [] {
                guard let index = jointIndex(entry) else { return fail("Stellung: Gelenk \(Int(d(entry, "joint", 0))) gibt es nicht") }
                targets[model.joints[index].id] = d(entry, "value")
            }
            guard !targets.isEmpty else { return fail("Stellung: keine Werte") }
            let baseline = model.assemblyBaseline()
            let pose = model.assemblyPose(targets)
            let hits = model.assemblyCollisions(pose, baseline: baseline)
            var text = pose.joints.enumerated().map { index, joint in
                "joint \(index + 1) = \(fmt(joint.value)) \(joint.kind.unit)"
            }.joined(separator: ", ")
            text += hits.isEmpty ? "; keine neue Kollision" : "; KOLLISION: " + hits.joined(separator: ", ")
            if !pose.problems.isEmpty { text += "; Hinweis: " + pose.problems.joined(separator: " ") }
            if (i["check_only"] as? Bool) == true {
                log.append("· Stellung geprüft: \(hits.isEmpty ? "frei" : "Kollision")")
                return "Nur geprüft (Modell unverändert): " + text
            }
            guard !pose.moved.isEmpty else { return fail("Stellung: nichts hat sich bewegt (\(text))") }
            model.commitAssembly(pose)
            return ok("Baugruppe bewegt\(hits.isEmpty ? "" : " – Kollision")", text)
        case "sweep_joint":
            guard let index = jointIndex(i) else { return fail("Durchfahren: Gelenk nicht gefunden") }
            let joint = model.joints[index]
            guard joint.driver == nil else { return fail("Durchfahren: „\(joint.name)“ ist gekoppelt – das antreibende Gelenk durchfahren") }
            let from = d(i, "from", joint.minimum), to = d(i, "to", joint.maximum)
            let steps = max(1, min(36, Int(d(i, "steps", 12))))
            let baseline = model.assemblyBaseline()
            var results: [MotionStep] = []
            for k in 0...steps {
                let value = from + (to - from) * Double(k) / Double(steps)
                let pose = model.assemblyPose([joint.id: value])
                results.append((value: value, hits: model.assemblyCollisions(pose, baseline: baseline)))
            }
            let summary = MotionCommand.summary(results, rotate: joint.kind == .rotate)
            log.append("· „\(joint.name)“ \(fmt(from))…\(fmt(to)) \(joint.kind.unit) durchfahren: \(summary.hasPrefix("Frei") ? "frei" : "Kollision")")
            return summary
        case "couple_joints":
            guard let index = jointIndex(i) else { return fail("Koppeln: Gelenk nicht gefunden") }
            var joint = model.joints[index]
            if Int(d(i, "driver", 0)) <= 0 {
                joint.driver = nil
                model.updateJoint(joint)
                return ok("Kopplung von „\(joint.name)“ gelöst", "joint \(index + 1) ist frei")
            }
            guard let driver = jointIndex(i, "driver"), driver != index else { return fail("Koppeln: antreibendes Gelenk nicht gefunden") }
            joint.driver = model.joints[driver].id
            joint.ratio = d(i, "ratio", 1)
            model.message = nil
            model.updateJoint(joint)
            guard model.joints[index].driver != nil else { return fail("Koppeln: " + (model.message ?? "Kopplung im Kreis")) }
            return ok("„\(joint.name)“ folgt „\(model.joints[driver].name)“ × \(fmt(joint.ratio))",
                      "joint \(index + 1) = \(fmt(joint.ratio)) × joint \(driver + 1)")
        case "remove_joint":
            guard let index = jointIndex(i) else { return fail("Gelenk löschen: nicht gefunden") }
            let name = model.joints[index].name
            model.removeJoint(model.joints[index].id)
            return ok("Gelenk „\(name)“ gelöscht", "noch \(model.joints.count) Gelenke")
        default:
            // Build 180: Freiform mit Käfig (AIAssistantForm.swift)
            return runForm(call)
        }
    }
}
