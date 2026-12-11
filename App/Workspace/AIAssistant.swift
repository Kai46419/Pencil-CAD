import Foundation
import Security
import SwiftUI

// Build 142 (Kai, nach extrudo): KI-Assistent wieder da, diesmal ohne eigene Spracherkennung (das Diktier-Mikrofon
// der iPad-Tastatur geht trotzdem). Neu: ein Foto oder eine Handskizze anhängen, und Claude baut in mehreren
// Runden – nach jedem Werkzeug bekommt Claude die gemessenen Maße des Ergebnisses zurück (Hüllmaße, Lage, Volumen)
// und korrigiert selbst, bis es zur Anweisung passt („bauen und nachmessen“). Alles zusammen ist EIN Schritt im
// Verlauf (ein Rückgängig). Der API-Schlüssel liegt im Schlüsselbund des iPads.

// MARK: Schlüsselbund

enum AIKeychain {
    private static let service = "PencilCAD.ClaudeAPI"
    private static let account = "apiKey"

    static var apiKey: String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    static func save(_ key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK: Claude-API

struct AIToolCall {
    let id: String
    let name: String
    let input: [String: Any]
}

enum ClaudeClient {
    static let modelKey = "ai.model"
    static let defaultModel = "claude-sonnet-5-5"
    static let choices: [(id: String, label: String)] = [
        ("claude-sonnet-5-5", "Sonnet 5.5 – schnell, günstig (empfohlen)"),
        ("claude-opus-5-5", "Opus 5.5 – gründlicher, teurer (gut für Fotos)"),
        ("claude-haiku-5-5", "Haiku 5.5 – am schnellsten, einfache Befehle")
    ]
    /// Höchstens so viele Runden (Werkzeuge → Messwerte → Korrektur)
    static let maxRounds = 6

    static var model: String {
        let stored = UserDefaults.standard.string(forKey: modelKey) ?? ""
        return stored.isEmpty ? defaultModel : stored
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Eine Runde: Antwortblöcke (roh, für den Verlauf), Text, Werkzeugaufrufe
    static func send(messages: [[String: Any]], key: String) async throws
        -> (content: [[String: Any]], text: String, calls: [AIToolCall]) {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "system": systemPrompt,
            "tools": AITools.definitions,
            "messages": messages
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let detail = (json["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(status)"
            switch status {
            case 401: throw Failure(message: "API-Schlüssel ungültig (\(detail)).")
            case 429: throw Failure(message: "Zu viele Anfragen oder Guthaben aufgebraucht (\(detail)).")
            default: throw Failure(message: "Claude-API: \(detail)")
            }
        }
        let content = json["content"] as? [[String: Any]] ?? []
        var text = ""
        var calls: [AIToolCall] = []
        for block in content {
            switch block["type"] as? String {
            case "text":
                text += (block["text"] as? String ?? "")
            case "tool_use":
                if let name = block["name"] as? String, let id = block["id"] as? String {
                    calls.append(AIToolCall(id: id, name: name, input: block["input"] as? [String: Any] ?? [:]))
                }
            default:
                break
            }
        }
        return (content, text.trimmingCharacters(in: .whitespacesAndNewlines), calls)
    }

    static let systemPrompt = """
    Du bist der Konstruktionsassistent der iPad-CAD-App PencilCAD. Der Nutzer schreibt Deutsch (oft diktiert, also \
    mit Erkennungsfehlern wie „mal“ statt „×“ oder ausgeschriebenen Zahlen). Setze seine Anweisung mit den Werkzeugen \
    um. Alle Maße in Millimetern. Koordinaten: X nach rechts, Y nach hinten, Z nach oben; die Grundebene ist Z = 0. \
    Körper werden über ihre Nummer (body) angesprochen, wie in der Liste. „Der gewählte Körper“ = der als gewählt \
    markierte. Neue Körper bekommen die nächste freie Nummer; das Ergebnis jedes Werkzeugs nennt sie dir.
    Ist ein Foto oder eine Skizze angehängt, lies Form und Maße daraus ab. Fehlende Maße nimmst du sinnvoll an und \
    nennst sie am Ende kurz.
    Nach jedem Werkzeug bekommst du die GEMESSENEN Werte des Ergebnisses (Hüllmaße, Lage, Volumen). Prüfe sie gegen \
    die Anweisung bzw. die Skizze. Stimmt etwas nicht (falsche Lage, falsches Maß, Bohrung verfehlt), korrigiere es \
    mit weiteren Werkzeugen. Stimmt alles, antworte ohne weitere Werkzeuge mit höchstens zwei kurzen Sätzen auf \
    Deutsch, was entstanden ist. Rundungen und Fasen kannst du noch nicht – sag das dann ehrlich.
    """
}

// MARK: Werkzeuge

enum AITools {
    private static func num(_ description: String) -> [String: Any] { ["type": "number", "description": description] }
    private static func int(_ description: String) -> [String: Any] { ["type": "integer", "description": description] }

    private static func tool(_ name: String, _ description: String, _ properties: [String: [String: Any]],
                             required: [String]) -> [String: Any] {
        ["name": name, "description": description,
         "input_schema": ["type": "object", "properties": properties, "required": required]]
    }

    static let definitions: [[String: Any]] = [
        tool("add_box", "Quader. Mitte in X/Y bei (x, y), Unterseite bei z.",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Unterseite Z"), "width": num("Breite in X"),
              "depth": num("Tiefe in Y"), "height": num("Höhe in Z"), "name": ["type": "string"]],
             required: ["width", "depth", "height"]),
        tool("add_cylinder", "Zylinder: Grundkreis-Mitte (x, y, z), Achse x/y/z (Standard z), Durchmesser, Länge. "
             + "Mit inner_diameter > 0 wird es ein Rohr.",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Grundfläche Z"), "diameter": num("Durchmesser"),
              "inner_diameter": num("Innendurchmesser (Rohr), optional"),
              "height": num("Länge entlang der Achse"),
              "axis": ["type": "string", "enum": ["x", "y", "z"]], "name": ["type": "string"]],
             required: ["diameter", "height"]),
        tool("add_sphere", "Kugel um den Mittelpunkt (x, y, z).",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Mitte Z"), "diameter": num("Durchmesser"),
              "name": ["type": "string"]],
             required: ["diameter"]),
        tool("add_prism", "Beliebiger Umriss (z. B. aus einer Skizze): geschlossenes Polygon in der XY-Ebene bei Höhe z, "
             + "nach oben extrudiert. Punkte gegen den Uhrzeigersinn oder im Uhrzeigersinn, ohne den ersten am Ende zu wiederholen.",
             ["points": ["type": "array", "description": "Eckpunkte [[x, y], …]",
                         "items": ["type": "array", "items": ["type": "number"]]],
              "z": num("Unterseite Z"), "height": num("Höhe"), "name": ["type": "string"]],
             required: ["points", "height"]),
        tool("drill_hole", "Senkrechte Bohrung von oben in einen Körper an (x, y). Ohne depth = durchgehend.",
             ["body": int("Körpernummer"), "x": num("X"), "y": num("Y"), "diameter": num("Durchmesser"),
              "depth": num("Tiefe ab Oberseite; weglassen = durchgehend")],
             required: ["body", "x", "y", "diameter"]),
        tool("boolean", "Boolesche Operation: union vereinigt tool in target, subtract zieht tool von target ab, "
             + "intersect behält die Schnittmenge. Der Werkzeugkörper verschwindet danach.",
             ["operation": ["type": "string", "enum": ["union", "subtract", "intersect"]],
              "target": int("Zielkörper"), "tool": int("Werkzeugkörper")],
             required: ["operation", "target", "tool"]),
        tool("move_body", "Körper verschieben um (dx, dy, dz).",
             ["body": int("Körpernummer"), "dx": num("X"), "dy": num("Y"), "dz": num("Z")],
             required: ["body"]),
        tool("rotate_body", "Körper um seine Mitte drehen.",
             ["body": int("Körpernummer"), "axis": ["type": "string", "enum": ["x", "y", "z"]],
              "degrees": num("Winkel in Grad")],
             required: ["body", "axis", "degrees"]),
        tool("delete_body", "Körper löschen.", ["body": int("Körpernummer")], required: ["body"]),
        tool("rename_body", "Körper umbenennen.", ["body": int("Körpernummer"), "name": ["type": "string"]],
             required: ["body", "name"]),
        tool("measure_body", "Nur messen: Hüllmaße, Lage und Volumen eines Körpers.",
             ["body": int("Körpernummer")], required: ["body"])
    ]
}

// MARK: Ausführen

/// Arbeitsstand einer Anweisung: alle Runden rechnen hierauf, am Ende ein Verlaufsschritt.
final class AIBuildSession {
    var list: [SceneBody]
    var removed = Set<Int>()
    var log: [String] = []

    init(bodies: [SceneBody]) { list = bodies }

    var result: [SceneBody] { list.indices.filter { !removed.contains($0) }.map { list[$0] } }
    var changedSomething: Bool { log.contains { $0.hasPrefix("✓") } }

    private func fmt(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    private func d(_ input: [String: Any], _ key: String, _ fallback: Double = 0) -> Double {
        if let v = input[key] as? Double { return v }
        if let v = input[key] as? Int { return Double(v) }
        if let v = input[key] as? NSNumber { return v.doubleValue }
        if let v = input[key] as? String, let parsed = Double(v.replacingOccurrences(of: ",", with: ".")) { return parsed }
        return fallback
    }

    private func bodyIndex(_ input: [String: Any], _ key: String = "body") -> Int? {
        let index = Int(d(input, key, -1)) - 1
        return list.indices.contains(index) && !removed.contains(index) ? index : nil
    }

    private func axisVector(_ name: String?) -> SIMD3<Double> {
        switch name {
        case "x": return [1, 0, 0]
        case "y": return [0, 1, 0]
        default: return [0, 0, 1]
        }
    }

    /// Gemessene Werte für Claude
    func measurement(_ index: Int) -> String {
        let body = list[index]
        var text = "body \(index + 1) „\(body.name)“"
        if let b = body.shape.boundingBox?.map(\.doubleValue), b.count == 6 {
            text += ": Größe \(fmt(b[3] - b[0]))×\(fmt(b[4] - b[1]))×\(fmt(b[5] - b[2])) mm, X \(fmt(b[0]))…\(fmt(b[3])), "
                + "Y \(fmt(b[1]))…\(fmt(b[4])), Z \(fmt(b[2]))…\(fmt(b[5])), Volumen \(fmt(body.shape.volume)) mm³, "
                + "\(body.shape.faceCount) Flächen"
        }
        return text
    }

    private func append(_ shape: PCKShape?, name: Any?, kind: String) -> String {
        guard let shape, shape.volume > 1e-9 else {
            log.append("✗ \(kind): Maße ungültig")
            return "Fehler: \(kind) – Maße ungültig."
        }
        let title = (name as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Körper \(list.count + 1)"
        list.append(SceneBody(shape: shape, name: title, color: SceneBody.defaultColor))
        log.append("✓ \(kind) → \(title) (Nr. \(list.count))")
        return "OK, neu: " + measurement(list.count - 1)
    }

    private func fail(_ text: String) -> String {
        log.append("✗ " + text)
        return "Fehler: " + text
    }

    /// Ein Werkzeug ausführen; Rückgabe = Ergebnis mit Messwerten (geht als tool_result an Claude)
    func execute(_ call: AIToolCall) -> String {
        let i = call.input
        switch call.name {
        case "add_box":
            let w = d(i, "width"), dp = d(i, "depth"), h = d(i, "height")
            guard w > 0, dp > 0, h > 0 else { return fail("Quader: Maße müssen > 0 sein") }
            return append(PCKShape.box(width: w, depth: dp, height: h).translated(by: [d(i, "x"), d(i, "y"), d(i, "z")]),
                          name: i["name"], kind: "Quader \(fmt(w))×\(fmt(dp))×\(fmt(h))")
        case "add_cylinder":
            let dia = d(i, "diameter"), h = d(i, "height"), inner = d(i, "inner_diameter")
            guard dia > 0, h > 0 else { return fail("Zylinder: Maße müssen > 0 sein") }
            let base = SIMD3<Double>(d(i, "x"), d(i, "y"), d(i, "z"))
            let axis = axisVector(i["axis"] as? String)
            var shape = PCKShape.cylinder(base: base, axis: axis, radius: dia / 2, height: h)
            if inner > 0, inner < dia, let outer = shape,
               let core = PCKShape.cylinder(base: base - axis, axis: axis, radius: inner / 2, height: h + 2) {
                shape = outer.cutting(core)
            }
            return append(shape, name: i["name"], kind: inner > 0 ? "Rohr Ø\(fmt(dia))/\(fmt(inner))×\(fmt(h))"
                                                                  : "Zylinder Ø\(fmt(dia))×\(fmt(h))")
        case "add_sphere":
            let dia = d(i, "diameter")
            guard dia > 0 else { return fail("Kugel: Durchmesser muss > 0 sein") }
            return append(PCKShape.sphere(center: [d(i, "x"), d(i, "y"), d(i, "z")], radius: dia / 2),
                          name: i["name"], kind: "Kugel Ø\(fmt(dia))")
        case "add_prism":
            let h = d(i, "height"), z = d(i, "z")
            let raw = i["points"] as? [Any] ?? []
            let points: [SIMD2<Double>] = raw.compactMap { entry in
                guard let pair = entry as? [Any], pair.count >= 2 else { return nil }
                let x = (pair[0] as? NSNumber)?.doubleValue ?? Double(pair[0] as? String ?? "")
                let y = (pair[1] as? NSNumber)?.doubleValue ?? Double(pair[1] as? String ?? "")
                guard let x, let y else { return nil }
                return SIMD2(x, y)
            }
            guard points.count >= 3, h > 0 else { return fail("Umriss: mindestens 3 Punkte und Höhe > 0") }
            let xyz = points.flatMap { [NSNumber(value: $0.x), NSNumber(value: $0.y), NSNumber(value: z)] }
            return append(PCKShape.prism(pointsXYZ: xyz, direction: [0, 0, h]), name: i["name"],
                          kind: "Umriss mit \(points.count) Ecken, Höhe \(fmt(h))")
        case "drill_hole":
            guard let index = bodyIndex(i), let b = list[index].shape.boundingBox?.map(\.doubleValue), b.count == 6 else {
                return fail("Bohrung: Körper nicht gefunden")
            }
            let dia = d(i, "diameter")
            let depth = d(i, "depth", 0)
            guard dia > 0 else { return fail("Bohrung: Durchmesser muss > 0 sein") }
            let top = b[5] + 1
            let length = depth > 0 ? depth + 1 : (b[5] - b[2]) + 2
            guard let tool = PCKShape.cylinder(base: [d(i, "x"), d(i, "y"), top], axis: [0, 0, -1],
                                               radius: dia / 2, height: length),
                  let cut = list[index].shape.cutting(tool), cut.faceCount > 0,
                  cut.volume < list[index].shape.volume - 1e-9 else {
                return fail("Bohrung Ø\(fmt(dia)) bei (\(fmt(d(i, "x"))), \(fmt(d(i, "y")))) trifft \(list[index].name) nicht")
            }
            list[index] = list[index].with(cut)
            log.append("✓ Bohrung Ø\(fmt(dia))\(depth > 0 ? " × \(fmt(depth))" : " durch") in \(list[index].name)")
            return "OK: " + measurement(index)
        case "boolean":
            guard let target = bodyIndex(i, "target"), let toolIndex = bodyIndex(i, "tool"), target != toolIndex else {
                return fail("Boolesch: Körper nicht gefunden")
            }
            let operation = i["operation"] as? String ?? "union"
            let a = list[target].shape, b = list[toolIndex].shape
            let result: PCKShape? = switch operation {
            case "subtract": a.cutting(b)
            case "intersect": a.intersecting(b)
            default: a.fusing(b)
            }
            guard let result, result.faceCount > 0 else { return fail("Boolesch (\(operation)) fehlgeschlagen") }
            let changed = abs(result.volume - a.volume) > 1e-6
            list[target] = list[target].with(result)
            removed.insert(toolIndex)
            let word = ["subtract": "abgezogen von", "intersect": "geschnitten mit"][operation] ?? "vereinigt mit"
            log.append("✓ \(list[toolIndex].name) \(word) \(list[target].name)")
            return "OK\(changed ? "" : " (Achtung: Volumen unverändert – die Körper berühren sich evtl. nicht)"): "
                + measurement(target) + "; body \(toolIndex + 1) ist verbraucht"
        case "move_body":
            guard let index = bodyIndex(i), let moved = list[index].shape.translated(by: [d(i, "dx"), d(i, "dy"), d(i, "dz")]) else {
                return fail("Verschieben: Körper nicht gefunden")
            }
            list[index] = list[index].with(moved)
            log.append("✓ \(list[index].name) verschoben")
            return "OK: " + measurement(index)
        case "rotate_body":
            guard let index = bodyIndex(i), let b = list[index].shape.boundingBox?.map(\.doubleValue), b.count == 6 else {
                return fail("Drehen: Körper nicht gefunden")
            }
            let center = SIMD3<Double>((b[0] + b[3]) / 2, (b[1] + b[4]) / 2, (b[2] + b[5]) / 2)
            guard let turned = list[index].shape.rotated(origin: center, axis: axisVector(i["axis"] as? String),
                                                          angle: d(i, "degrees") * .pi / 180) else {
                return fail("Drehen fehlgeschlagen")
            }
            list[index] = list[index].with(turned)
            log.append("✓ \(list[index].name) um \(fmt(d(i, "degrees")))° gedreht")
            return "OK: " + measurement(index)
        case "delete_body":
            guard let index = bodyIndex(i) else { return fail("Löschen: Körper nicht gefunden") }
            removed.insert(index)
            log.append("✓ \(list[index].name) gelöscht")
            return "OK, gelöscht"
        case "rename_body":
            guard let index = bodyIndex(i), let name = i["name"] as? String, !name.isEmpty else {
                return fail("Umbenennen: Körper nicht gefunden")
            }
            log.append("✓ \(list[index].name) → \(name)")
            list[index].name = name
            return "OK"
        case "measure_body":
            guard let index = bodyIndex(i) else { return fail("Messen: Körper nicht gefunden") }
            return measurement(index)
        default:
            return fail("Unbekanntes Werkzeug \(call.name)")
        }
    }
}

extension ModelStore {
    /// Kurzbeschreibung für Claude: Nummer, Name, Maße, Lage, gewählt/ausgeblendet
    var aiContext: String {
        if bodies.isEmpty { return "Noch keine Körper." }
        let session = AIBuildSession(bodies: bodies)
        return bodies.indices.map { index -> String in
            var line = session.measurement(index)
            if selectedBodies.contains(index) || selectedBody == index { line += " [GEWÄHLT]" }
            if bodies[index].isHidden { line += " [ausgeblendet]" }
            return line
        }.joined(separator: "\n")
    }

    /// Ergebnis einer Anweisung als ein Verlaufsschritt übernehmen
    func commitAISession(_ session: AIBuildSession, title: String) {
        guard session.changedSomething else { return }
        commitPreview()
        commit(session.result, name: "KI: \(title.prefix(40))")
    }
}
