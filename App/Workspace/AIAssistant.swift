import Foundation
import Security
import Speech
import AVFoundation
import SwiftUI

// Build 115 (Kai): KI-Schnittstelle. Sprache (Apple-Spracherkennung, auf dem Gerät) bzw. Text → Claude-API mit
// festen Werkzeugen (Quader, Zylinder, Kugel, Bohrung, Boolesch, Verschieben, Drehen, Löschen, Umbenennen) → die App
// führt alles als EINEN Verlaufsschritt aus (ein Rückgängig). Der API-Schlüssel liegt im Schlüsselbund des iPads.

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

// MARK: Spracheingabe

/// Aktuelle Erkennungsanfrage, aus dem Audio-Thread erreichbar (wird nach jeder Pause ersetzt)
private final class SpeechRequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: SFSpeechAudioBufferRecognitionRequest?

    func set(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); current = request; lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let request = current; lock.unlock()
        request?.append(buffer)
    }
}

@MainActor
final class AISpeechInput: ObservableObject {
    @Published var text = ""
    @Published var isRecording = false
    @Published var error: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Build 118 (Kai): schon gesprochener Text vor einer Pause. Die Erkennung fängt nach einer Pause (bzw. bei
    /// langem Sprechen) intern neu an – der bisherige Text wird hier festgehalten und vorne angehängt.
    private var committed = ""
    private var lastPartial = ""
    private var userStopped = false
    private var emptyRounds = 0
    /// Build 119: Nummer der aktuellen Erkennungsrunde – Rückmeldungen alter Runden (z. B. ihr Abbruch nach dem
    /// Neustart) werden ignoriert, sonst startete die Erkennung mehrfach neu und hörte dann ganz auf
    private var round = 0
    private let box = SpeechRequestBox()

    /// Vorhandener Text im Feld bleibt stehen; Neues wird angehängt
    private var keep = ""

    func toggle(keeping existing: String = "") {
        if isRecording {
            stop()
        } else {
            keep = existing.trimmingCharacters(in: .whitespacesAndNewlines)
            start()
        }
    }

    func start() {
        error = nil
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else {
                    self.error = "Spracherkennung nicht erlaubt – in den Einstellungen unter PencilCAD freigeben."
                    return
                }
                AVAudioApplication.requestRecordPermission { granted in
                    Task { @MainActor in
                        if granted { self.begin() } else { self.error = "Mikrofon nicht erlaubt – in den Einstellungen freigeben." }
                    }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            error = "Spracherkennung gerade nicht verfügbar."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            let box = self.box
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                // Puffer an die jeweils aktuelle Anfrage (wird nach einer Pause erneuert)
                box.append(buffer)
            }
            engine.prepare()
            try engine.start()
            committed = keep
            text = committed
            lastPartial = ""
            userStopped = false
            emptyRounds = 0
            isRecording = true
            startTask()
        } catch {
            self.error = "Aufnahme fehlgeschlagen: \(error.localizedDescription)"
            stop()
        }
    }

    /// Neue Erkennungsrunde; der bisherige Text bleibt in `committed`.
    private func startTask() {
        guard let recognizer else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request
        box.set(request)
        lastPartial = ""
        round += 1
        let myRound = round
        task = recognizer.recognitionTask(with: request) { [weak self] result, failure in
            Task { @MainActor in
                guard let self, self.isRecording, myRound == self.round else { return }
                if let result {
                    let partial = result.bestTranscription.formattedString
                    // Interner Neubeginn nach einer Pause: neuer Text ist kein Fortsetzen des alten
                    if !self.lastPartial.isEmpty, !partial.hasPrefix(String(self.lastPartial.prefix(8))),
                       partial.count < self.lastPartial.count {
                        self.commit(self.lastPartial)
                    }
                    self.lastPartial = partial
                    self.text = self.joined(partial)
                }
                if failure != nil || (result?.isFinal ?? false) {
                    // Runde zu Ende (Pause, Zeitlimit): Text sichern und weiter zuhören, bis ■ gedrückt wird
                    self.emptyRounds = self.lastPartial.isEmpty ? self.emptyRounds + 1 : 0
                    if self.emptyRounds >= 4 {
                        // Lange nichts erkannt (oder Erkennung meldet nur Fehler): Aufnahme beenden
                        self.stop()
                        return
                    }
                    self.commit(self.lastPartial)
                    self.lastPartial = ""
                    self.text = self.committed
                    self.request?.endAudio()
                    self.task = nil
                    if !self.userStopped {
                        // kurz warten, damit die alte Runde sauber zu Ende ist
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            if self.isRecording, !self.userStopped, myRound == self.round { self.startTask() }
                        }
                    }
                }
            }
        }
    }

    private func commit(_ partial: String) {
        let trimmed = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        committed = committed.isEmpty ? trimmed : committed + " " + trimmed
    }

    private func joined(_ partial: String) -> String {
        committed.isEmpty ? partial : (partial.isEmpty ? committed : committed + " " + partial)
    }

    func stop() {
        userStopped = true
        guard isRecording || task != nil else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        // Zuletzt Erkanntes behalten
        text = joined(lastPartial)
        request?.endAudio()
        box.set(nil)
        task?.finish()
        task = nil
        request = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

// MARK: Claude-API

struct AIToolCall {
    let name: String
    let input: [String: Any]
}

enum ClaudeClient {
    static let modelKey = "ai.model"
    static let defaultModel = "claude-sonnet-5-5"
    /// Auswahl im Zahnrad-Menü (Build 120)
    static let choices: [(id: String, label: String)] = [
        ("claude-sonnet-5-5", "Sonnet 5.5 – schnell, günstig (empfohlen)"),
        ("claude-opus-5-5", "Opus 5.5 – gründlicher, teurer"),
        ("claude-haiku-5-5", "Haiku 5.5 – am schnellsten, einfache Befehle")
    ]

    static var model: String {
        let stored = UserDefaults.standard.string(forKey: modelKey) ?? ""
        return stored.isEmpty ? defaultModel : stored
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Eine Anfrage: Antworttext und Werkzeugaufrufe
    static func send(prompt: String, context: String, key: String) async throws -> (text: String, calls: [AIToolCall]) {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 2048,
            "system": systemPrompt,
            "tools": AITools.definitions,
            "messages": [["role": "user", "content": "AKTUELLES MODELL:\n\(context)\n\nANWEISUNG:\n\(prompt)"]]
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
        var text = ""
        var calls: [AIToolCall] = []
        for block in json["content"] as? [[String: Any]] ?? [] {
            switch block["type"] as? String {
            case "text":
                text += (block["text"] as? String ?? "")
            case "tool_use":
                if let name = block["name"] as? String {
                    calls.append(AIToolCall(name: name, input: block["input"] as? [String: Any] ?? [:]))
                }
            default:
                break
            }
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), calls)
    }

    static let systemPrompt = """
    Du bist der Konstruktionsassistent der iPad-CAD-App PencilCAD. Der Nutzer spricht Deutsch (oft per \
    Spracherkennung, also mit Erkennungsfehlern wie „mal“ statt „×“ oder ausgeschriebenen Zahlen). Setze seine \
    Anweisung mit den Werkzeugen um. Alle Maße in Millimetern. Koordinaten: X nach rechts, Y nach hinten, Z nach \
    oben; die Grundebene ist Z = 0. Körper werden über ihre Nummer (body) angesprochen, wie in der Liste. \
    „Der gewählte Körper“ = der in der Liste als gewählt markierte. Neue Körper bekommen die nächste freie Nummer \
    (Liste + Reihenfolge deiner Aufrufe), darauf darfst du dich in späteren Aufrufen derselben Antwort beziehen. \
    Fehlen Maße, nimm sinnvolle Standardwerte und sag kurz welche. Rufe alle nötigen Werkzeuge in EINER Antwort \
    auf. Antworte zusätzlich mit höchstens zwei kurzen Sätzen auf Deutsch, was du gemacht hast. Rundungen und \
    Fasen kannst du (noch) nicht – sag das dann ehrlich.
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
        tool("add_cylinder", "Zylinder: Grundkreis-Mitte (x, y, z), Achse x/y/z (Standard z), Durchmesser, Länge.",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Grundfläche Z"), "diameter": num("Durchmesser"),
              "height": num("Länge entlang der Achse"),
              "axis": ["type": "string", "enum": ["x", "y", "z"]], "name": ["type": "string"]],
             required: ["diameter", "height"]),
        tool("add_sphere", "Kugel um den Mittelpunkt (x, y, z).",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Mitte Z"), "diameter": num("Durchmesser"),
              "name": ["type": "string"]],
             required: ["diameter"]),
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
             required: ["body", "name"])
    ]
}

// MARK: Ausführen

extension ModelStore {
    /// Kurzbeschreibung für Claude: Nummer, Name, Maße, Lage, gewählt/ausgeblendet
    var aiContext: String {
        if bodies.isEmpty { return "Noch keine Körper." }
        return bodies.indices.map { index -> String in
            let body = bodies[index]
            var line = "body \(index + 1): \(body.name)"
            if let b = body.shape.boundingBox?.map(\.doubleValue), b.count == 6 {
                func f(_ v: Double) -> String { String(format: "%.1f", v) }
                line += " – Größe \(f(b[3] - b[0]))×\(f(b[4] - b[1]))×\(f(b[5] - b[2])) mm, X \(f(b[0]))…\(f(b[3])), "
                    + "Y \(f(b[1]))…\(f(b[4])), Z \(f(b[2]))…\(f(b[5]))"
            }
            if selectedBodies.contains(index) || selectedBody == index { line += " [GEWÄHLT]" }
            if body.isHidden { line += " [ausgeblendet]" }
            return line
        }.joined(separator: "\n")
    }

    /// Führt die Aufrufe als ein Verlaufsschritt aus; Rückgabe: Protokollzeilen
    func runAICalls(_ calls: [AIToolCall], title: String) -> [String] {
        guard !calls.isEmpty else { return [] }
        guard requireKernel() else { return ["Geometriekern nicht verfügbar."] }
        commitPreview()
        var list = bodies
        // Gelöschte bzw. verbrauchte Körper erst am Ende entfernen, damit die Nummern stabil bleiben
        var removed = Set<Int>()
        var log: [String] = []

        func d(_ input: [String: Any], _ key: String, _ fallback: Double = 0) -> Double {
            if let v = input[key] as? Double { return v }
            if let v = input[key] as? Int { return Double(v) }
            if let v = input[key] as? NSNumber { return v.doubleValue }
            if let v = input[key] as? String, let parsed = Double(v.replacingOccurrences(of: ",", with: ".")) { return parsed }
            return fallback
        }
        func bodyIndex(_ input: [String: Any], _ key: String = "body") -> Int? {
            let number = Int(d(input, key, -1))
            let index = number - 1
            return list.indices.contains(index) && !removed.contains(index) ? index : nil
        }
        func axisVector(_ name: String?) -> SIMD3<Double> {
            switch name {
            case "x": return [1, 0, 0]
            case "y": return [0, 1, 0]
            default: return [0, 0, 1]
            }
        }
        func append(_ shape: PCKShape?, name: Any?, kind: String) {
            guard let shape, shape.volume > 1e-9 else {
                log.append("✗ \(kind): Maße ungültig")
                return
            }
            let title = (name as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Körper \(list.count + 1)"
            list.append(SceneBody(shape: shape, name: title, color: SceneBody.defaultColor))
            log.append("✓ \(kind) → \(title) (Nr. \(list.count))")
        }

        for call in calls {
            let i = call.input
            switch call.name {
            case "add_box":
                let w = d(i, "width"), dp = d(i, "depth"), h = d(i, "height")
                guard w > 0, dp > 0, h > 0 else { log.append("✗ Quader: Maße müssen > 0 sein"); continue }
                append(PCKShape.box(width: w, depth: dp, height: h).translated(by: [d(i, "x"), d(i, "y"), d(i, "z")]),
                       name: i["name"], kind: "Quader \(fmt(w))×\(fmt(dp))×\(fmt(h))")
            case "add_cylinder":
                let dia = d(i, "diameter"), h = d(i, "height")
                guard dia > 0, h > 0 else { log.append("✗ Zylinder: Maße müssen > 0 sein"); continue }
                append(PCKShape.cylinder(base: [d(i, "x"), d(i, "y"), d(i, "z")], axis: axisVector(i["axis"] as? String),
                                         radius: dia / 2, height: h),
                       name: i["name"], kind: "Zylinder Ø\(fmt(dia))×\(fmt(h))")
            case "add_sphere":
                let dia = d(i, "diameter")
                guard dia > 0 else { log.append("✗ Kugel: Durchmesser muss > 0 sein"); continue }
                append(PCKShape.sphere(center: [d(i, "x"), d(i, "y"), d(i, "z")], radius: dia / 2),
                       name: i["name"], kind: "Kugel Ø\(fmt(dia))")
            case "drill_hole":
                guard let index = bodyIndex(i), let b = list[index].shape.boundingBox?.map(\.doubleValue), b.count == 6 else {
                    log.append("✗ Bohrung: Körper nicht gefunden"); continue
                }
                let dia = d(i, "diameter")
                let depth = d(i, "depth", 0)
                guard dia > 0 else { log.append("✗ Bohrung: Durchmesser muss > 0 sein"); continue }
                let top = b[5] + 1
                let length = depth > 0 ? depth + 1 : (b[5] - b[2]) + 2
                guard let tool = PCKShape.cylinder(base: [d(i, "x"), d(i, "y"), top], axis: [0, 0, -1],
                                                   radius: dia / 2, height: length),
                      let cut = list[index].shape.cutting(tool), cut.faceCount > 0,
                      cut.volume < list[index].shape.volume - 1e-9 else {
                    log.append("✗ Bohrung Ø\(fmt(dia)): trifft \(list[index].name) nicht"); continue
                }
                list[index] = list[index].with(cut)
                log.append("✓ Bohrung Ø\(fmt(dia))\(depth > 0 ? " × \(fmt(depth))" : " durch") in \(list[index].name)")
            case "boolean":
                guard let target = bodyIndex(i, "target"), let toolIndex = bodyIndex(i, "tool"), target != toolIndex else {
                    log.append("✗ Boolesch: Körper nicht gefunden"); continue
                }
                let operation = i["operation"] as? String ?? "union"
                let a = list[target].shape, b = list[toolIndex].shape
                let result: PCKShape? = switch operation {
                case "subtract": a.cutting(b)
                case "intersect": a.intersecting(b)
                default: a.fusing(b)
                }
                guard let result, result.faceCount > 0 else { log.append("✗ Boolesch (\(operation)) fehlgeschlagen"); continue }
                list[target] = list[target].with(result)
                removed.insert(toolIndex)
                let word = ["subtract": "abgezogen von", "intersect": "geschnitten mit"][operation] ?? "vereinigt mit"
                log.append("✓ \(list[toolIndex].name) \(word) \(list[target].name)")
            case "move_body":
                guard let index = bodyIndex(i), let moved = list[index].shape.translated(by: [d(i, "dx"), d(i, "dy"), d(i, "dz")]) else {
                    log.append("✗ Verschieben: Körper nicht gefunden"); continue
                }
                list[index] = list[index].with(moved)
                log.append("✓ \(list[index].name) verschoben")
            case "rotate_body":
                guard let index = bodyIndex(i), let b = list[index].shape.boundingBox?.map(\.doubleValue), b.count == 6 else {
                    log.append("✗ Drehen: Körper nicht gefunden"); continue
                }
                let center = SIMD3<Double>((b[0] + b[3]) / 2, (b[1] + b[4]) / 2, (b[2] + b[5]) / 2)
                guard let turned = list[index].shape.rotated(origin: center, axis: axisVector(i["axis"] as? String),
                                                              angle: d(i, "degrees") * .pi / 180) else {
                    log.append("✗ Drehen fehlgeschlagen"); continue
                }
                list[index] = list[index].with(turned)
                log.append("✓ \(list[index].name) um \(fmt(d(i, "degrees")))° gedreht")
            case "delete_body":
                guard let index = bodyIndex(i) else { log.append("✗ Löschen: Körper nicht gefunden"); continue }
                removed.insert(index)
                log.append("✓ \(list[index].name) gelöscht")
            case "rename_body":
                guard let index = bodyIndex(i), let name = i["name"] as? String, !name.isEmpty else {
                    log.append("✗ Umbenennen: Körper nicht gefunden"); continue
                }
                log.append("✓ \(list[index].name) → \(name)")
                list[index].name = name
            default:
                log.append("✗ Unbekanntes Werkzeug \(call.name)")
            }
        }
        let result = list.indices.filter { !removed.contains($0) }.map { list[$0] }
        if log.contains(where: { $0.hasPrefix("✓") }) {
            commit(result, name: "KI: \(title.prefix(40))")
        }
        return log
    }

    private func fmt(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}
