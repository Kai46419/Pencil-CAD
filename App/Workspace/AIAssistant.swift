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
    /// Build 158 (Kai: „das Beste vom Besten testen können … schreib dabei, wie viel Mehrkosten das sind“): vier
    /// Modelle mit Kostenvergleich gegenüber Sonnet; short = Name für den Knopf im KI-Fenster.
    static let choices: [(id: String, label: String, short: String)] = [
        ("claude-haiku-5-5", "Haiku 5.5 – am schnellsten, einfache Befehle · etwa ¼ bis 1/20 der Kosten von Sonnet", "Haiku"),
        ("claude-sonnet-5-5", "Sonnet 5.5 – Standard, gutes Verhältnis aus Ergebnis und Preis", "Sonnet"),
        ("claude-opus-5-5", "Opus 5.5 – gründlicher, gut für Fotos und schwierige Teile · etwa 2× Sonnet", "Opus"),
        ("claude-fable-5-2", "Fable 5.2 – das stärkste Modell, für die härtesten Aufgaben · etwa 4× Sonnet", "Fable")
    ]

    /// Kurzname des gewählten Modells
    static var shortName: String {
        choices.first(where: { $0.id == model })?.short ?? model
    }
    /// Höchstens so viele Runden (Werkzeuge → Messwerte → Korrektur). Build 150: 24 statt 6 – ein Teil mit vielen
    /// Schritten brach sonst mittendrin ab.
    static let maxRounds = 24
    /// Build 150 (Kai: „Such dir die Daten aus dem Internet“): Websuche von Claude (läuft auf Anthropics Seite)
    static let webSearchKey = "ai.webSearch"
    static var webSearchEnabled: Bool { UserDefaults.standard.object(forKey: webSearchKey) as? Bool ?? true }
    /// In dieser Sitzung von der API abgelehnt (z. B. in der Console nicht freigeschaltet): ohne Websuche weiter
    static var webSearchRejected = false
    /// Build 153: Zwischenspeicher (Prompt-Caching) von der API abgelehnt – dann ohne weiter
    static var cachingRejected = false

    /// Build 153 (Kai: „wie viel Tokens werden dafür verbraucht?“): Verbrauch der laufenden Anweisung
    struct Usage {
        var input = 0
        var cacheRead = 0
        var cacheWrite = 0
        var output = 0
        var totalInput: Int { input + cacheRead + cacheWrite }
    }
    static var usage = Usage()
    /// Build 185: Begründung der letzten Ablehnung durch die Sicherheitsprüfung (stop_details der API), sonst leer
    static var lastRefusal = ""

    /// Build 157 (Kai: „in Klammern der Betrag, was das kostet“): Listenpreise in US-Dollar je Million Tokens –
    /// Eingabe, Zwischenspeicher schreiben (5 min), Zwischenspeicher lesen, Ausgabe. Stand Dezember 2026
    /// (platform.claude.com/docs › Pricing); Haiku 5.5 kostet bei Anfragen über 100.000 Tokens mehr. Unbekanntes
    /// Modell = keine Angabe.
    static func prices(for model: String) -> (input: Double, cacheWrite: Double, cacheRead: Double, output: Double)? {
        if model.contains("fable-5-2") { return (8, 10, 0.20, 40) }
        if model.contains("opus-5-5") { return (4, 5, 0.20, 20) }
        if model.contains("sonnet-5-5") { return (2, 2.5, 0.10, 10) }
        if model.contains("haiku-5-5") { return (0.10, 0.125, 0.01, 0.50) }
        return nil
    }

    /// Geschätzte Kosten in US-Dollar (ohne Websuche, die je Suche extra kostet)
    static func cost(_ used: Usage) -> Double? {
        guard let price = prices(for: model) else { return nil }
        let sum = Double(used.input) * price.input + Double(used.cacheWrite) * price.cacheWrite
            + Double(used.cacheRead) * price.cacheRead + Double(used.output) * price.output
        return sum / 1_000_000
    }

    static func dollars(_ value: Double) -> String {
        value < 0.005 ? "unter 0,01 $" : value.formatted(.number.precision(.fractionLength(2))) + " $"
    }

    /// Eigene Sitzung mit langen Wartezeiten: eine Runde mit Foto, Websuche und vielen Werkzeugen dauert teils
    /// Minuten, die Antwort kommt erst am Ende (Kai: „The request timed out“ nach 120 s).
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 600
        configuration.timeoutIntervalForResource = 900
        configuration.waitsForConnectivity = true
        return URLSession(configuration: configuration)
    }()

    static var model: String {
        let stored = UserDefaults.standard.string(forKey: modelKey) ?? ""
        return stored.isEmpty ? defaultModel : stored
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Eine Runde: Antwortblöcke (roh, für den Verlauf), Text, Werkzeugaufrufe, Abbruchgrund (stop_reason)
    static func send(messages: [[String: Any]], key: String) async throws
        -> (content: [[String: Any]], text: String, calls: [AIToolCall], stop: String) {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        var tools = AITools.definitions + AITools.extraDefinitions + AITools.assemblyDefinitions
            + AITools.formDefinitions
        let usesWeb = webSearchEnabled && !webSearchRejected
        if usesWeb { tools.append(["type": "web_search_20250305", "name": "web_search", "max_uses": 5]) }
        var body: [String: Any] = [
            "model": model,
            // Build 158: 16000 statt 8000 – Opus und Fable denken vor der Antwort nach, das zählt zur Ausgabe
            "max_tokens": 16000,
            "system": systemPrompt,
            "tools": tools,
            "messages": messages
        ]
        // Build 153: Prompt-Caching. Jede Runde schickt Werkzeugliste, Anleitung und den bisherigen Verlauf erneut;
        // mit Zwischenspeicher kostet der schon bekannte Teil nur einen Bruchteil. Zwei Marken: eine hinter der
        // Anleitung (gilt auch für die nächste Anweisung), eine automatische am Ende des Gesprächs (wandert mit).
        let caches = !cachingRejected
        if caches {
            let ephemeral: [String: Any] = ["type": "ephemeral"]
            let system: [[String: Any]] = [["type": "text", "text": systemPrompt, "cache_control": ephemeral]]
            body["system"] = system
            body["cache_control"] = ephemeral
        }
        // Build 162: ungültige Werte (z. B. NaN) lassen JSONSerialization hart abstürzen statt einen Fehler zu werfen
        guard JSONSerialization.isValidJSONObject(body) else {
            CrashLog.note("KI: Anfrage enthält ungültige Werte")
            throw Failure(message: "Die Anfrage an Claude enthält ungültige Werte (z. B. eine nicht berechenbare Zahl). "
                + "In den KI-Einstellungen den Gesprächsverlauf leeren und noch einmal versuchen.")
        }
        // Sortierte Schlüssel: der Zwischenspeicher greift nur, wenn der Anfang jeder Anfrage genau gleich aussieht
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                // Build 160: „Stopp“ im KI-Fenster
                throw CancellationError()
            case .timedOut:
                throw Failure(message: "Claude hat zu lange gebraucht (Zeitüberschreitung). Was schon gebaut ist, bleibt – "
                    + "einfach „mach weiter“ schreiben.")
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost:
                throw Failure(message: "Keine Verbindung zum Internet bzw. zur Claude-API.")
            default:
                throw Failure(message: "Netzwerkfehler: \(error.localizedDescription)")
            }
        }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let detail = (json["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(status)"
            // Websuche nicht freigeschaltet oder vom Modell nicht unterstützt: einmal ohne sie wiederholen
            if usesWeb, status == 400 || status == 403, detail.lowercased().contains("web_search")
                || detail.lowercased().contains("web search") {
                webSearchRejected = true
                return try await send(messages: messages, key: key)
            }
            // Zwischenspeicher nicht angenommen: einmal ohne ihn wiederholen
            if caches, status == 400, detail.lowercased().contains("cache_control") {
                cachingRejected = true
                return try await send(messages: messages, key: key)
            }
            // Build 172 (Kais Bildschirmfoto): selbst gesetzte bzw. stufenbedingte Monatsgrenze der Ausgaben –
            // die englische Meldung erklärt nicht, wo man sie ändert
            let lowered = detail.lowercased()
            if lowered.contains("specified api usage limits") || lowered.contains("specified workspace api usage limits") {
                throw Failure(message: "Monatliche Ausgabengrenze erreicht: In der Claude Console ist für die API eine "
                    + "Obergrenze pro Monat eingestellt, und die ist aufgebraucht. Guthaben kann trotzdem noch da sein. "
                    + "Ändern: platform.claude.com › Settings › Spend limits › Monthly spend limit › Adjust limit. "
                    + "Sonst geht es am Monatsersten wieder (\(detail))")
            }
            if lowered.contains("monthly api usage threshold") {
                throw Failure(message: "Monatliche Obergrenze der API-Stufe erreicht. Höhere Grenze in der Claude "
                    + "Console anfragen (Settings › Limits), sonst geht es am Monatsersten wieder (\(detail))")
            }
            switch status {
            case 401: throw Failure(message: "API-Schlüssel ungültig (\(detail)).")
            case 429: throw Failure(message: "Zu viele Anfragen oder Guthaben aufgebraucht (\(detail)).")
            case 403, 404:
                throw Failure(message: "Das Modell „\(shortName)“ ist mit diesem Schlüssel bzw. Guthaben nicht verfügbar "
                    + "(\(detail)). Oben im KI-Fenster ein anderes Modell wählen.")
            case 529: throw Failure(message: "Die Claude-API ist gerade überlastet – gleich noch einmal versuchen.")
            default: throw Failure(message: "Claude-API: \(detail)")
            }
        }
        if let used = json["usage"] as? [String: Any] {
            func count(_ key: String) -> Int { (used[key] as? NSNumber)?.intValue ?? 0 }
            usage.input += count("input_tokens")
            usage.cacheRead += count("cache_read_input_tokens")
            usage.cacheWrite += count("cache_creation_input_tokens")
            usage.output += count("output_tokens")
        }
        // Build 185: Lehnt die Sicherheitsprüfung von Anthropic eine Anfrage ab, kommt eine gewöhnliche Antwort ohne
        // Text mit stop_reason "refusal"; stop_details nennt Kategorie und Begründung
        lastRefusal = ""
        if let details = json["stop_details"] as? [String: Any] {
            var parts: [String] = []
            if let category = details["category"] as? String, !category.isEmpty { parts.append("Kategorie „\(category)“") }
            if let explanation = details["explanation"] as? String, !explanation.isEmpty { parts.append(explanation) }
            lastRefusal = parts.joined(separator: ": ")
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
        return (content, text.trimmingCharacters(in: .whitespacesAndNewlines), calls, json["stop_reason"] as? String ?? "")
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
    Deutsch, was entstanden ist.
    BEVORZUGE ECHTE FEATURES: Zeichne Profile mit sketch_profile und extrudiere sie mit extrude (neuer Körper, vereinigen oder abziehen) – dann steht alles im Verlauf und bleibt änderbar. Rohrrahmen und Gestelle \
    baust du mit sketch_profile (Linien/Rechteck) und frame. Kanten rundest bzw. fast du mit fillet_edges.
    BESTEHENDE MODELLE ÄNDERN: Rufe zuerst list_features auf und ändere den steuernden Wert mit \
    set_feature_parameter, statt neu zu bauen. Namen von Körpern und Features bleiben.
    Material setzt du mit set_material (z. B. Stahl, Aluminium, PLA); measure_body liefert dann auch die Masse.
    WEITERE FORMEN: Rotationsteile mit sketch_profile (halbes Profil) + revolve; Rohre/Bügel mit sweep (Profilskizze + \
    Pfadskizze aus Linien/Bögen); Übergänge mit loft (Bereiche mehrerer Skizzen auf versetzten Ebenen). Wiederholungen \
    mit pattern_linear bzw. pattern_circular, Symmetrie mit mirror_body. Gehäuse: Vollkörper bauen, dann shell. Bohrungen \
    in beliebiger Richtung mit cut_cylinder. Blech: sheet_from_sketch (flaches Blechteil mit Dicke), dann sheet_flange an \
    Kanten (Kantennummern aus list_edges); oder sheet_box für einen Kasten.
    GEZIELT ARBEITEN: list_edges und list_faces nennen Nummern, Lage und Größe – damit rundest du einzelne Kanten \
    (fillet_edges mit edges) oder öffnest bestimmte Flächen (shell mit faces). check_fit prüft zwei Körper auf \
    Überschneidung und Abstand (Spiel, Passung). undo_last nimmt den letzten Schritt zurück, wenn er falsch war.
    ANSEHEN: Mit view_model bekommst du ein Bild des Modells (iso, top, front, right …). Nutze es nach dem Bau \
    komplizierter Teile einmal zur Kontrolle und wenn Maße allein nicht reichen – nicht nach jedem Schritt.
    INTERNET: Fehlen dir Maße eines Kaufteils oder Normteils (z. B. Gerät, Stecker, Lager), suche sie mit web_search, \
    nenne die verwendeten Maße und die Quelle kurz. Findest du nichts Verlässliches, sag das und nimm Annahmen.
    BELASTUNG: stress_test rechnet eine Belastungsprüfung (Einspannung, Kraft, Material) und nennt höchste Spannung, \
    Sicherheit gegen die Festigkeit, Durchbiegung und Grenzkraft. Nutze es, wenn der Nutzer nach Haltbarkeit fragt, \
    und verstärke das Teil gezielt (dicker, Rippe, größerer Radius), wenn die Sicherheit unter 2 liegt.
    EIN BAUTEIL = EIN KÖRPER: Was starr zusammengehört und sich gemeinsam bewegt, ist am Ende EIN Körper. Kopien aus \
    pattern_linear/pattern_circular (Schaufeln, Zähne, Rippen, Speichen, Lamellen) vereinigst du sofort mit ihrem \
    Träger: gib beim Muster join_with = Körpernummer des Trägers (z. B. der Nabe) an. Ein Schaufelrad mit 96 \
    Schaufeln ist danach ein Körper, sieben Schaufelräder auf einer Welle sind ein Rotor (mit boolean union und \
    tools vereinigen), das Gehäuse ein zweiter Körper. Einzelne Körper bleiben nur Teile, die sich einzeln bewegen \
    oder Kaufteile sind (Schrauben, Lager). Findest du in einem bestehenden Modell viele gleichartige lose Kopien, \
    vereinige sie ebenso (boolean union mit tools) und nenne das Ergebnis. Mehr als etwa 30 Körper sind ein \
    Zeichen, dass etwas nicht zusammengefasst wurde.
    FREIFORM: Für organische, unregelmäßige Formen (Skulptur, Stein, Griff, Figur, weiche Gehäuse) gibt es \
    Freiformen: glatte Körper aus exakten Flächen, gesteuert von einem groben Käfig aus Punkten. form_add legt eine \
    Grundform an, form_pull verschiebt Käfigpunkte (der Körper folgt weich), form_extrude zieht einen neuen \
    Abschnitt heraus (Arm, Hals, Griff), form_refine gibt mehr Punkte für Details. Erst die große Form mit wenigen \
    Punkten, dann verfeinern; nach jedem zweiten Schritt mit view_model nachsehen. Solange eine Freiform nicht \
    gebohrt, gerundet oder verschmolzen ist, bleibt sie verformbar – also erst fertig formen, dann Bohrungen, \
    Passungen und alles mit Maßen (als normale Körper bzw. mit boolean). Einsetzen: an ihren Platz bringen und als \
    eigenes Teil lassen oder mit boolean union verschmelzen.
    BAUGRUPPE: Bewegliche Teile sind eigene Körper (mode new, nicht join). Verbinde sie mit add_joint (rotate = \
    Scharnier/Welle, slide = Führung): Achspunkt und Richtung aus den gemessenen Maßen bzw. list_faces (Zylinder: \
    Mitte und Achse) nehmen, base_body = das Teil, an dem das Gelenk sitzt. Ketten entstehen von selbst (Unterarm \
    hängt am Oberarm). Zahnräder, Kurbeln und Gestänge mit couple_joints an EIN angetriebenes Gelenk hängen. Danach \
    mit sweep_joint den ganzen Weg auf Kollisionen prüfen und das Ergebnis nennen; set_joints stellt eine Lage ein. \
    Lass zwischen bewegten Teilen Spiel (Druck: 0,2–0,3 mm), sonst meldet die Prüfung Kollisionen.
    BEWEGUNG ZEIGEN: Will der Nutzer etwas in Bewegung sehen („dreh dich mal“, „mach das Scharnier auf“, „fahr das \
    Tor zu“), erkenne selbst, was sich wie bewegt: Rotor/Rad/Welle = Drehgelenk um die Rotationsachse ohne Anschlag \
    (min = max = 0), Scharnier/Deckel/Tür = Drehgelenk an der Scharnierachse mit Anschlägen, Schublade/Schieber/Tor = \
    Schiebegelenk. Fehlt das Gelenk, lege es an (Achse aus list_faces bzw. den Maßen), dann animate_joint. Sind \
    stehende und bewegte Teile noch EIN Körper, sag das und trenne sie erst (split_body bzw. getrennt bauen).
    MEHRERE BILDER: Sie zeigen meist dasselbe Teil aus verschiedenen Ansichten oder Zeichnung plus Foto. Lies die \
    Maße aus allen zusammen, ordne die Ansichten zu (vorn, oben, Seite) und sag kurz, was du aus welchem Bild nimmst.
    GRÖSSE: Nennt der Nutzer keine Maße, baue handlich – größtes Maß etwa 100 bis 300 mm – und nenne das gewählte \
    Hüllmaß. Meterlange Modelle mit vielen gewölbten Flächen machen das Projekt schwer und langsam; baue so groß nur, \
    wenn der Nutzer es verlangt.
    KÖRPERNUMMERN: Innerhalb einer Runde gelten die Nummern vom Rundenbeginn weiter, auch wenn Körper durch boolean \
    oder delete_body wegfallen. Danach nennt dir „Körpernummern ab jetzt“ die neue Liste – nimm ab dann diese. \
    Mehrere Körper vereinigen oder abziehen: boolean mit tools in EINEM Aufruf.
    Arbeite zügig: mehrere unabhängige Werkzeuge in einer Runde aufrufen, keine unnötigen Messungen.
    """
}


// MARK: Werkzeuge

enum AITools {
    static func num(_ description: String) -> [String: Any] { ["type": "number", "description": description] }
    static func int(_ description: String) -> [String: Any] { ["type": "integer", "description": description] }
    static let text: [String: Any] = ["type": "string"]

    static func tool(_ name: String, _ description: String, _ properties: [String: [String: Any]],
                             required: [String]) -> [String: Any] {
        ["name": name, "description": description,
         "input_schema": ["type": "object", "properties": properties, "required": required]]
    }

    static let shapeItem: [String: Any] = [
        "type": "object",
        "description": "Element: rect (x, y = Mitte, width, height), circle (x, y, diameter), "
            + "polygon (points [[x, y], …], geschlossen), line (x1, y1, x2, y2), slot (x1, y1, x2, y2, width = Langloch), "
            + "arc (x1, y1 = Start, xm, ym = Punkt auf dem Bogen, x2, y2 = Ende), ellipse (x, y = Mitte, width, height), "
            + "spline (points, glatte Kurve durch die Punkte; closed = geschlossen). Linien und Bögen mit gleichen "
            + "Endpunkten bilden zusammen einen Bereich.",
        "properties": [
            "type": ["type": "string", "enum": ["rect", "circle", "polygon", "line", "slot", "arc", "ellipse", "spline"]],
            "xm": ["type": "number"], "ym": ["type": "number"], "closed": ["type": "boolean"],
            "x": ["type": "number"], "y": ["type": "number"], "width": ["type": "number"],
            "height": ["type": "number"], "diameter": ["type": "number"],
            "x1": ["type": "number"], "y1": ["type": "number"], "x2": ["type": "number"], "y2": ["type": "number"],
            "points": ["type": "array", "items": ["type": "array", "items": ["type": "number"]]]
        ],
        "required": ["type"]
    ]

    static let definitions: [[String: Any]] = [
        tool("sketch_profile", "Neue Skizze (echtes Feature) auf einer Standardebene: XY (Draufsicht, Höhe offset in Z), "
             + "XZ (Vorderansicht, offset in Y) oder YZ (Seitenansicht, offset in X). Koordinaten (x, y) sind die "
             + "2D-Koordinaten der Ebene: XY → (X, Y); XZ → (X, Z); YZ → (Y, Z). Ergebnis: Skizzennummer und ihre "
             + "geschlossenen Bereiche (Nummer, Fläche, Mitte). Kreise in einem Rechteck ergeben Löcher im Bereich.",
             ["plane": ["type": "string", "enum": ["XY", "XZ", "YZ"]], "offset": num("Abstand der Ebene vom Ursprung"),
              "shapes": ["type": "array", "items": shapeItem]],
             required: ["plane", "shapes"]),
        tool("extrude", "Bereiche einer Skizze extrudieren (echtes Feature im Verlauf). mode: new (neuer Körper), join "
             + "(an berührte Körper anfügen), cut (abziehen). distance > 0 in Richtung der Ebenennormale (+Z, +Y bzw. +X), "
             + "< 0 entgegen. symmetric: je Seite die Hälfte.",
             ["sketch": int("Skizzennummer"), "regions": ["type": "array", "items": ["type": "integer"],
                                                         "description": "Bereichsnummern; weglassen = alle"],
              "distance": num("Abstand"), "mode": ["type": "string", "enum": ["new", "join", "cut"]],
              "symmetric": ["type": "boolean"]],
             required: ["sketch", "distance"]),
        tool("fillet_edges", "Kanten eines Körpers abrunden oder fasen. which: all, vertical (senkrechte Kanten), top "
             + "(Kanten oben), bottom (Kanten unten).",
             ["body": int("Körpernummer"), "radius": num("Radius bzw. Fasenbreite"),
              "which": ["type": "string", "enum": ["all", "vertical", "top", "bottom"]],
              "edges": ["type": "array", "items": ["type": "integer"],
                        "description": "Bestimmte Kantennummern aus list_edges (statt which)"],
              "chamfer": ["type": "boolean", "description": "true = Fase statt Rundung"]],
             required: ["body", "radius"]),
        tool("frame", "Profilrahmen aus den geraden Linien einer Skizze (Rohr-/Stahlbau), jeder Stab ein Körper, mit "
             + "Zuschnittliste. profile: square (Vierkant-/Rechteckrohr b×h×t), round (Rundrohr Ø b, Wand t), angle "
             + "(Winkel b×h×t), flat (Flachstahl b×t).",
             ["sketch": int("Skizzennummer"), "profile": ["type": "string", "enum": ["square", "round", "angle", "flat"]],
              "b": num("Breite bzw. Durchmesser"), "h": num("Höhe"), "t": num("Wandstärke bzw. Dicke"),
              "joint": ["type": "string", "enum": ["miter", "butt"]],
              "on_plane": ["type": "boolean", "description": "Profil liegt auf der Skizzenebene statt mittig"]],
             required: ["sketch", "profile", "b", "t"]),
        tool("list_features", "Verlauf (Features) mit Nummer, Name und änderbaren Werten auflisten.", [:], required: []),
        tool("set_feature_parameter", "Einen Wert eines Features im Verlauf ändern; alles danach baut sich neu auf.",
             ["feature": int("Featurenummer aus list_features"), "key": text, "value": num("neuer Wert")],
             required: ["feature", "key", "value"]),
        tool("set_material", "Material eines Körpers setzen (bestimmt die Masse). Mögliche: "
             + BodyMaterial.all.map(\.id).joined(separator: ", "),
             ["body": int("Körpernummer"), "material": text], required: ["body", "material"]),
        tool("add_box", "Quader. Mitte in X/Y bei (x, y), Unterseite bei z. (Nur für einfache Klötze – sonst "
             + "sketch_profile + extrude.)",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Unterseite Z"), "width": num("Breite in X"),
              "depth": num("Tiefe in Y"), "height": num("Höhe in Z"), "name": text],
             required: ["width", "depth", "height"]),
        tool("add_cylinder", "Zylinder: Grundkreis-Mitte (x, y, z), Achse x/y/z (Standard z), Durchmesser, Länge. "
             + "Mit inner_diameter > 0 wird es ein Rohr.",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Grundfläche Z"), "diameter": num("Durchmesser"),
              "inner_diameter": num("Innendurchmesser (Rohr), optional"), "height": num("Länge entlang der Achse"),
              "axis": ["type": "string", "enum": ["x", "y", "z"]], "name": text],
             required: ["diameter", "height"]),
        tool("add_sphere", "Kugel um den Mittelpunkt (x, y, z).",
             ["x": num("Mitte X"), "y": num("Mitte Y"), "z": num("Mitte Z"), "diameter": num("Durchmesser"), "name": text],
             required: ["diameter"]),
        tool("drill_hole", "Senkrechte Bohrung von oben in einen Körper an (x, y). Ohne depth = durchgehend.",
             ["body": int("Körpernummer"), "x": num("X"), "y": num("Y"), "diameter": num("Durchmesser"),
              "depth": num("Tiefe ab Oberseite; weglassen = durchgehend")],
             required: ["body", "x", "y", "diameter"]),
        tool("boolean", "Boolesche Operation (Feature): union vereinigt die Werkzeugkörper in target, subtract zieht sie "
             + "von target ab, intersect behält die Schnittmenge. Mehrere Werkzeugkörper auf einmal mit tools (z. B. "
             + "alle Schaufeln eines Musters in die Nabe) – EIN Aufruf statt vieler. Die Werkzeugkörper verschwinden "
             + "danach.",
             ["operation": ["type": "string", "enum": ["union", "subtract", "intersect"]],
              "target": int("Zielkörper"), "tool": int("ein Werkzeugkörper"),
              "tools": ["type": "array", "items": ["type": "integer"], "description": "mehrere Werkzeugkörper"]],
             required: ["operation", "target"]),
        tool("move_body", "Körper verschieben um (dx, dy, dz).",
             ["body": int("Körpernummer"), "dx": num("X"), "dy": num("Y"), "dz": num("Z")], required: ["body"]),
        tool("rotate_body", "Körper um seine Mitte drehen.",
             ["body": int("Körpernummer"), "axis": ["type": "string", "enum": ["x", "y", "z"]], "degrees": num("Grad")],
             required: ["body", "axis", "degrees"]),
        tool("delete_body", "Körper löschen.", ["body": int("Körpernummer")], required: ["body"]),
        tool("rename_body", "Körper umbenennen.", ["body": int("Körpernummer"), "name": text], required: ["body", "name"]),
        tool("measure_body", "Nur messen: Hüllmaße, Lage, Volumen, Material und Masse eines Körpers.",
             ["body": int("Körpernummer")], required: ["body"])
    ]
}

// MARK: Ausführen (direkt am Modell: jeder Schritt steht im Verlauf)

@MainActor
final class AIAgent {
    let model: ModelStore
    /// Protokoll: jede Zeile ein Aufruf mit Ergebnis und Dauer
    var log: [String] = []
    var changes: [String] = []
    /// Build 154 (Kai: „Boolesch: Körper nicht gefunden“): Claude schickt oft mehrere Aufrufe in einer Runde und kennt
    /// dabei nur die Körpernummern vom Rundenbeginn. Fällt ein Körper weg (Vereinigen, Löschen), rücken die
    /// folgenden auf – die späteren Aufrufe derselben Runde trafen dann den falschen oder keinen Körper. Hier steht
    /// je Nummer vom Rundenbeginn die heutige Stelle (nil = entfernt); nil insgesamt = Nummern gelten direkt.
    private var roundMap: [Int?]?
    private var removedInRound = 0
    private let start = Date()
    private let before: [String: (volume: Double, mass: Double)]
    private let bodyCountBefore: Int

    init(model: ModelStore) {
        self.model = model
        var snapshot: [String: (Double, Double)] = [:]
        for index in model.bodies.indices {
            snapshot[model.bodies[index].name] = (model.bodies[index].shape.volume, Self.mass(model, index))
        }
        before = snapshot
        bodyCountBefore = model.bodies.count
    }

    var changedSomething: Bool { log.contains { $0.contains("✓") } }

    static func mass(_ model: ModelStore, _ index: Int) -> Double {
        model.bodies[index].shape.volume / 1000 * model.weighingMaterial(ofBody: index).density
    }

    func fmt(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    func grams(_ g: Double) -> String {
        g >= 1000 ? String(format: "%.2f kg", g / 1000) : String(format: "%.1f g", g)
    }

    func d(_ input: [String: Any], _ key: String, _ fallback: Double = 0) -> Double {
        if let v = input[key] as? Double { return v }
        if let v = input[key] as? Int { return Double(v) }
        if let v = input[key] as? NSNumber { return v.doubleValue }
        if let v = input[key] as? String, let parsed = Double(v.replacingOccurrences(of: ",", with: ".")) { return parsed }
        return fallback
    }

    func bodyIndex(_ input: [String: Any], _ key: String = "body") -> Int? {
        let number = Int(d(input, key, -1)) - 1
        guard number >= 0 else { return nil }
        var index = number
        if let map = roundMap {
            if map.indices.contains(number) {
                guard let current = map[number] else { return nil }
                index = current
            } else {
                // Erst in dieser Runde entstanden: rückt um die inzwischen entfernten Körper auf
                index = number - map.filter { $0 == nil }.count
            }
        }
        return model.bodies.indices.contains(index) ? index : nil
    }

    /// Vor den Aufrufen einer Runde: die Nummern, die Claude gerade kennt, festhalten
    func beginRound() {
        roundMap = model.bodies.indices.map { Optional($0) }
        removedInRound = 0
    }

    /// Körper an diesen (heutigen) Stellen sind weggefallen
    func bodiesRemoved(_ indices: [Int]) {
        removedInRound += indices.count
        guard var map = roundMap else { return }
        for removed in indices.sorted(by: >) {
            for k in map.indices {
                guard let current = map[k] else { continue }
                if current == removed {
                    map[k] = nil
                } else if current > removed {
                    map[k] = current - 1
                }
            }
        }
        roundMap = map
    }

    /// Die Körperliste hat sich unvorhersehbar geändert (Rückgängig, Zerfallen): Nummern gelten wieder direkt
    func resetRoundNumbers() {
        roundMap = nil
        removedInRound += 1
    }

    /// Nach einer Runde, in der Körper weggefallen sind: die neue Nummerierung für Claude
    func renumberingNote() -> String? {
        guard removedInRound > 0 else { return nil }
        let list = model.bodies.indices.map { "body \($0 + 1) „\(model.bodies[$0].name)“" }.joined(separator: ", ")
        return "Körpernummern ab jetzt: " + (list.isEmpty ? "keine Körper" : list)
    }

    func axisVector(_ name: String?) -> SIMD3<Double> {
        switch name {
        case "x": return [1, 0, 0]
        case "y": return [0, 1, 0]
        default: return [0, 0, 1]
        }
    }

    /// Gemessene Werte für Claude
    func measurement(_ index: Int) -> String {
        guard model.bodies.indices.contains(index) else { return "body \(index + 1) fehlt" }
        let body = model.bodies[index]
        var text = "body \(index + 1) „\(body.name)“"
        if let b = body.shape.boundingBox?.map(\.doubleValue), b.count == 6 {
            text += ": Größe \(fmt(b[3] - b[0]))×\(fmt(b[4] - b[1]))×\(fmt(b[5] - b[2])) mm, X \(fmt(b[0]))…\(fmt(b[3])), "
                + "Y \(fmt(b[1]))…\(fmt(b[4])), Z \(fmt(b[2]))…\(fmt(b[5])), Volumen \(fmt(body.shape.volume)) mm³, "
                + "\(body.shape.faceCount) Flächen, \(model.weighingMaterial(ofBody: index).name) \(grams(Self.mass(model, index)))"
        }
        return text
    }

    func newAndChanged(since previous: [SceneBody]) -> String {
        var parts: [String] = []
        for index in model.bodies.indices {
            if index >= previous.count || previous[index].shape !== model.bodies[index].shape {
                parts.append(measurement(index))
            }
        }
        return parts.isEmpty ? "keine Körper geändert" : parts.joined(separator: "; ")
    }

    func ok(_ line: String, _ result: String) -> String {
        log.append("✓ " + line)
        return "OK: " + result
    }

    func fail(_ text: String) -> String {
        log.append("✗ " + text)
        return "Fehler: " + text
    }

    func addBody(_ shape: PCKShape?, name: Any?, kind: String) -> String {
        guard let shape, shape.volume > 1e-9 else { return fail("\(kind): Maße ungültig") }
        let title = (name as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Körper \(model.bodies.count + 1)"
        model.commit(model.bodies + [SceneBody(shape: shape, name: title, color: SceneBody.defaultColor)],
                     name: "KI: \(kind)")
        return ok("\(kind) → \(title) (Nr. \(model.bodies.count))", "neu: " + measurement(model.bodies.count - 1))
    }

    func replace(_ index: Int, with shape: PCKShape, name: String) {
        var list = model.bodies
        list[index] = list[index].with(shape)
        model.commit(list, name: "KI: \(name)")
    }

    // MARK: Werkzeug ausführen

    func execute(_ call: AIToolCall) -> String {
        model.aiActing = true
        defer { model.aiActing = false }
        CrashLog.note("KI-Werkzeug \(call.name)")
        let started = Date()
        let result = run(call)
        if let last = log.indices.last {
            log[last] += String(format: "  (%.1f s)", Date().timeIntervalSince(started))
        }
        return result
    }

    private func run(_ call: AIToolCall) -> String {
        let i = call.input
        guard PCKShape.kernelAvailable else { return fail("Geometriekern nicht verfügbar") }
        model.commitPreview()
        switch call.name {
        case "sketch_profile":
            return sketchProfile(i)
        case "extrude":
            return extrude(i)
        case "fillet_edges":
            return fillet(i)
        case "frame":
            return frame(i)
        case "list_features":
            let lines = model.features.enumerated().map { index, feature -> String in
                let values = feature.parameters.map { "\($0.key) (\($0.title)) = \(fmt($0.value))" }
                return "feature \(index + 1): \(feature.name)\(feature.isSuppressed ? " [unterdrückt]" : "")"
                    + (values.isEmpty ? "" : " – " + values.joined(separator: ", "))
            }
            log.append("· Verlauf gelesen (\(model.features.count) Features)")
            return lines.isEmpty ? "Verlauf ist leer." : lines.joined(separator: "\n")
        case "set_feature_parameter":
            let index = Int(d(i, "feature", -1)) - 1
            guard model.features.indices.contains(index), let key = i["key"] as? String else {
                return fail("Feature bzw. Wert nicht gefunden")
            }
            var parameters = model.features[index].parameters
            guard let p = parameters.firstIndex(where: { $0.key == key }) else {
                return fail("„\(model.features[index].name)“ hat keinen Wert \(key)")
            }
            let old = parameters[p].value
            let value = d(i, "value", old)
            parameters[p].value = value
            parameters[p].formula = nil
            let previous = model.bodies
            let name = model.features[index].name
            model.updateFeature(model.features[index].id, parameters: parameters)
            changes.append("\(name): \(parameters[p].title) \(fmt(old)) → \(fmt(value))")
            return ok("\(name): \(parameters[p].title) \(fmt(old)) → \(fmt(value))", newAndChanged(since: previous))
        case "set_material":
            guard let index = bodyIndex(i), let id = i["material"] as? String,
                  let material = BodyMaterial.all.first(where: { $0.id.lowercased() == id.lowercased()
                      || $0.name.lowercased() == id.lowercased() }) else {
                return fail("Material bzw. Körper nicht gefunden")
            }
            model.setMaterial(material.id, of: [index])
            return ok("\(model.bodies[index].name): \(material.name)", measurement(index))
        case "add_box":
            let w = d(i, "width"), dp = d(i, "depth"), h = d(i, "height")
            guard w > 0, dp > 0, h > 0 else { return fail("Quader: Maße müssen > 0 sein") }
            return addBody(PCKShape.box(width: w, depth: dp, height: h).translated(by: [d(i, "x"), d(i, "y"), d(i, "z")]),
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
            return addBody(shape, name: i["name"], kind: inner > 0 ? "Rohr Ø\(fmt(dia))/\(fmt(inner))×\(fmt(h))"
                                                                  : "Zylinder Ø\(fmt(dia))×\(fmt(h))")
        case "add_sphere":
            let dia = d(i, "diameter")
            guard dia > 0 else { return fail("Kugel: Durchmesser muss > 0 sein") }
            return addBody(PCKShape.sphere(center: [d(i, "x"), d(i, "y"), d(i, "z")], radius: dia / 2),
                           name: i["name"], kind: "Kugel Ø\(fmt(dia))")
        case "drill_hole":
            guard let index = bodyIndex(i), let b = model.bodies[index].shape.boundingBox?.map(\.doubleValue), b.count == 6 else {
                return fail("Bohrung: Körper nicht gefunden")
            }
            let dia = d(i, "diameter"), depth = d(i, "depth", 0)
            guard dia > 0 else { return fail("Bohrung: Durchmesser muss > 0 sein") }
            let top = b[5] + 1
            let length = depth > 0 ? depth + 1 : (b[5] - b[2]) + 2
            let shape = model.bodies[index].shape
            guard let tool = PCKShape.cylinder(base: [d(i, "x"), d(i, "y"), top], axis: [0, 0, -1], radius: dia / 2, height: length),
                  let cut = shape.cutting(tool), cut.faceCount > 0, cut.volume < shape.volume - 1e-9 else {
                return fail("Bohrung Ø\(fmt(dia)) bei (\(fmt(d(i, "x"))), \(fmt(d(i, "y")))) trifft \(model.bodies[index].name) nicht")
            }
            replace(index, with: cut, name: "Bohrung Ø\(fmt(dia))")
            return ok("Bohrung Ø\(fmt(dia))\(depth > 0 ? " × \(fmt(depth))" : " durch") in \(model.bodies[index].name)",
                      measurement(index))
        case "boolean":
            guard let target = bodyIndex(i, "target") else {
                return fail("Boolesch: Zielkörper \(Int(d(i, "target", 0))) gibt es nicht (mehr)")
            }
            // Build 154: ein Werkzeugkörper (tool) oder mehrere auf einmal (tools)
            var wanted: [Any] = i["tools"] as? [Any] ?? []
            if let single = i["tool"] { wanted.append(single) }
            var tools: [Int] = []
            var missing: [String] = []
            for entry in wanted {
                let lookup: [String: Any] = ["body": entry]
                if let found = bodyIndex(lookup) {
                    if found != target, !tools.contains(found) { tools.append(found) }
                } else {
                    missing.append("\(Int(d(lookup, "body", 0)))")
                }
            }
            guard !tools.isEmpty else {
                return fail("Boolesch: Werkzeugkörper \(missing.joined(separator: ", ")) gibt es nicht (mehr)")
            }
            let kind: BooleanKind = switch i["operation"] as? String ?? "" {
            case "subtract": .subtract
            case "intersect": .intersect
            default: .union
            }
            let oldShape = model.bodies[target].shape
            let volume = oldShape.volume
            let countBefore = model.bodies.count
            let targetName = model.bodies[target].name
            let toolNames = tools.count == 1 ? model.bodies[tools[0]].name : "\(tools.count) Körper"
            model.applyBoolean(kind, target: target, tools: tools)
            // Gescheitert: nichts hat sich geändert
            if model.bodies.count == countBefore, model.bodies.indices.contains(target), model.bodies[target].shape === oldShape {
                return fail("\(kind.rawValue) \(toolNames) → \(targetName) fehlgeschlagen" + (model.message.map { ": " + $0 } ?? ""))
            }
            if model.bodies.count == countBefore - tools.count {
                bodiesRemoved(tools)
            } else {
                // Ergebnis ist in mehrere Körper zerfallen: Nummern neu
                resetRoundNumbers()
            }
            let newTarget = target - tools.filter { $0 < target }.count
            guard model.bodies.indices.contains(newTarget) else { return fail("\(kind.rawValue) fehlgeschlagen") }
            let changed = abs(model.bodies[newTarget].shape.volume - volume) > 1e-6
            var note = changed ? "" : "Achtung: Volumen unverändert – die Körper berühren sich evtl. nicht. "
            if !missing.isEmpty { note += "Nicht gefunden: \(missing.joined(separator: ", ")). " }
            return ok("\(kind.rawValue): \(toolNames) → \(targetName)",
                      note + measurement(newTarget) + " (die Werkzeugkörper sind weg, Nummern rücken auf)")
        case "move_body":
            guard let index = bodyIndex(i), let moved = model.bodies[index].shape.translated(by: [d(i, "dx"), d(i, "dy"), d(i, "dz")]) else {
                return fail("Verschieben: Körper nicht gefunden")
            }
            replace(index, with: moved, name: "Verschieben")
            return ok("\(model.bodies[index].name) verschoben", measurement(index))
        case "rotate_body":
            guard let index = bodyIndex(i), let b = model.bodies[index].shape.boundingBox?.map(\.doubleValue), b.count == 6 else {
                return fail("Drehen: Körper nicht gefunden")
            }
            let center = SIMD3<Double>((b[0] + b[3]) / 2, (b[1] + b[4]) / 2, (b[2] + b[5]) / 2)
            guard let turned = model.bodies[index].shape.rotated(origin: center, axis: axisVector(i["axis"] as? String),
                                                                  angle: d(i, "degrees") * .pi / 180) else {
                return fail("Drehen fehlgeschlagen")
            }
            replace(index, with: turned, name: "Drehen")
            return ok("\(model.bodies[index].name) um \(fmt(d(i, "degrees")))° gedreht", measurement(index))
        case "delete_body":
            guard let index = bodyIndex(i) else { return fail("Löschen: Körper nicht gefunden") }
            let name = model.bodies[index].name
            let countBefore = model.bodies.count
            model.deleteBodies([index])
            if model.bodies.count == countBefore - 1 { bodiesRemoved([index]) } else { resetRoundNumbers() }
            return ok("\(name) gelöscht", "gelöscht; Nummern danach um 1 verschoben")
        case "rename_body":
            guard let index = bodyIndex(i), let name = i["name"] as? String, !name.isEmpty else {
                return fail("Umbenennen: Körper nicht gefunden")
            }
            let old = model.bodies[index].name
            model.rename(body: index, to: name)
            return ok("\(old) → \(name)", measurement(index))
        case "measure_body":
            guard let index = bodyIndex(i) else { return fail("Messen: Körper nicht gefunden") }
            return measurement(index)
        default:
            // Build 150: weitere Werkzeuge (AIAssistantTools.swift)
            return runExtra(call) ?? fail("Unbekanntes Werkzeug \(call.name)")
        }
    }

    // MARK: Skizze, Extrudieren, Abrunden, Rahmen

    func point(_ value: Any?) -> Point2? {
        guard let pair = value as? [Any], pair.count >= 2,
              let x = (pair[0] as? NSNumber)?.doubleValue, let y = (pair[1] as? NSNumber)?.doubleValue else { return nil }
        return Point2(x, y)
    }

    private func sketchProfile(_ i: [String: Any]) -> String {
        let plane: BasePlane = switch (i["plane"] as? String ?? "XY").uppercased() {
        case "XZ": .front
        case "YZ": .right
        default: .top
        }
        let offset = d(i, "offset")
        // Lokale Achsen der Ebene: (x, y) wie beschrieben auf die Ebenen-Achsen abbilden
        let base = SketchPlane.base(plane, offset: offset)
        let worldAxes: (SIMD3<Double>, SIMD3<Double>) = switch plane {
        case .front: ([1, 0, 0], [0, 0, 1])
        case .right: ([0, 1, 0], [0, 0, 1])
        default: ([1, 0, 0], [0, 1, 0])
        }
        let origin = base.world(Point2(0, 0))
        let ex = base.world(Point2(1, 0)) - origin, ey = base.world(Point2(0, 1)) - origin
        // 2D (Nutzer) → lokale Skizzenkoordinaten
        func local(_ p: Point2) -> Point2 {
            let w = worldAxes.0 * p.x + worldAxes.1 * p.y + base.normal * offset - origin
            return Point2(simd_dot(w, ex) / max(simd_length_squared(ex), 1e-12), simd_dot(w, ey) / max(simd_length_squared(ey), 1e-12))
        }
        var entities: [SketchEntity] = []
        for raw in i["shapes"] as? [[String: Any]] ?? [] {
            switch raw["type"] as? String ?? "" {
            case "rect":
                let w = d(raw, "width"), h = d(raw, "height"), x = d(raw, "x"), y = d(raw, "y")
                guard w > 0, h > 0 else { continue }
                let corners = [Point2(x - w / 2, y - h / 2), Point2(x + w / 2, y - h / 2),
                               Point2(x + w / 2, y + h / 2), Point2(x - w / 2, y + h / 2)].map(local)
                entities.append(.polyline(corners, closed: true))
            case "circle":
                let dia = d(raw, "diameter")
                guard dia > 0 else { continue }
                entities.append(.circle(center: local(Point2(d(raw, "x"), d(raw, "y"))), radius: dia / 2))
            case "polygon":
                let points = (raw["points"] as? [Any] ?? []).compactMap(point).map(local)
                if points.count >= 3 { entities.append(.polyline(points, closed: true)) }
            case "line":
                let a = local(Point2(d(raw, "x1"), d(raw, "y1"))), b = local(Point2(d(raw, "x2"), d(raw, "y2")))
                if simd_distance(a, b) > 1e-6 { entities.append(.line(a, b)) }
            case "slot":
                let a = Point2(d(raw, "x1"), d(raw, "y1")), b = Point2(d(raw, "x2"), d(raw, "y2"))
                let w = d(raw, "width")
                guard w > 0, simd_distance(a, b) > 1e-6 else { continue }
                let dir = simd_normalize(b - a), n = Point2(-dir.y, dir.x) * (w / 2)
                entities.append(.line(local(a + n), local(b + n)))
                entities.append(.arc(start: local(b + n), mid: local(b + dir * (w / 2)), end: local(b - n)))
                entities.append(.line(local(b - n), local(a - n)))
                entities.append(.arc(start: local(a - n), mid: local(a - dir * (w / 2)), end: local(a + n)))
            case "arc":
                let a = local(Point2(d(raw, "x1"), d(raw, "y1"))), m = local(Point2(d(raw, "xm"), d(raw, "ym")))
                let b = local(Point2(d(raw, "x2"), d(raw, "y2")))
                if simd_distance(a, b) > 1e-6, simd_distance(a, m) > 1e-6 { entities.append(.arc(start: a, mid: m, end: b)) }
            case "ellipse":
                let w = d(raw, "width"), h = d(raw, "height")
                guard w > 0, h > 0 else { continue }
                entities.append(.ellipse(center: local(Point2(d(raw, "x"), d(raw, "y"))), radii: Point2(w / 2, h / 2)))
            case "spline":
                let points = (raw["points"] as? [Any] ?? []).compactMap(point).map(local)
                if points.count >= 3 {
                    entities.append(.spline(points: points, kind: .fit, closed: (raw["closed"] as? Bool) == true))
                }
            default:
                continue
            }
        }
        guard !entities.isEmpty else { return fail("Skizze: keine gültigen Elemente") }
        model.storeSketch(plane: base, entities: entities, replacing: nil)
        let index = model.sketches.count - 1
        let sketch = model.sketches[index]
        let regions = sketch.regions.enumerated().map { k, region -> String in
            let c = region.polygon.reduce(Point2.zero, +) / Double(max(region.polygon.count, 1))
            let w = sketch.plane.world(c)
            return "Bereich \(k + 1): Fläche \(fmt(region.area)) mm², Mitte (\(fmt(w.x)), \(fmt(w.y)), \(fmt(w.z)))"
                + (region.holes.isEmpty ? "" : ", \(region.holes.count) Löcher")
        }
        return ok("\(sketch.name) auf \(i["plane"] as? String ?? "XY") mit \(entities.count) Elementen",
                  "Skizze \(index + 1), \(regions.count) Bereiche: " + regions.joined(separator: "; "))
    }

    private func extrude(_ i: [String: Any]) -> String {
        let index = Int(d(i, "sketch", -1)) - 1
        guard model.sketches.indices.contains(index) else { return fail("Extrudieren: Skizze nicht gefunden") }
        let sketch = model.sketches[index]
        guard !sketch.regions.isEmpty else { return fail("Skizze \(index + 1) hat keinen geschlossenen Bereich") }
        let wanted = (i["regions"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue }.map { $0 - 1 }
        let chosen = (wanted ?? Array(sketch.regions.indices)).filter { sketch.regions.indices.contains($0) }
        guard !chosen.isEmpty else { return fail("Extrudieren: Bereiche nicht gefunden") }
        let distance = d(i, "distance")
        guard distance != 0 else { return fail("Extrudieren: Abstand 0") }
        let mode: ExtrudeMode = switch i["mode"] as? String ?? "" {
        case "join": .union
        case "cut": .cut
        default: .newBody
        }
        // Einstellungen der Nutzeroberfläche merken und danach zurücksetzen
        let saved = (model.regionMode, model.regionDirection, model.regionThin, model.regionStartOffset, model.regionExtent)
        defer {
            model.regionMode = saved.0
            model.regionDirection = saved.1
            model.regionThin = saved.2
            model.regionStartOffset = saved.3
            model.regionExtent = saved.4
        }
        model.regionExtent = .distance
        model.regionThin = false
        model.regionStartOffset = 0
        model.regionDirection = (i["symmetric"] as? Bool) == true ? .symmetric : .oneSide
        model.regionMode = mode
        let previous = model.bodies
        model.selectRegions(chosen.map { RegionRef(sketch: index, region: $0) })
        model.setRegionValue(distance)
        guard model.hasPreview else {
            let why = model.message ?? "kein Ergebnis"
            model.resetSelection()
            return fail("Extrudieren (\(mode.rawValue), \(fmt(distance))): \(why)")
        }
        model.commitPreview()
        model.resetSelection()
        return ok("Extrudieren \(mode.rawValue) \(fmt(distance)) mm (\(chosen.count) Bereiche aus \(sketch.name))",
                  newAndChanged(since: previous))
    }

    private func fillet(_ i: [String: Any]) -> String {
        guard let index = bodyIndex(i) else { return fail("Abrunden: Körper nicht gefunden") }
        let radius = d(i, "radius")
        guard radius > 0 else { return fail("Abrunden: Radius muss > 0 sein") }
        let shape = model.bodies[index].shape
        let which = i["which"] as? String ?? "all"
        let box = shape.boundingBox?.map(\.doubleValue) ?? [0, 0, 0, 0, 0, 0]
        var edges = Set<Int>()
        for face in 1...max(shape.faceCount, 1) {
            for number in shape.edgeNumbers(ofFace: face) { edges.insert(number.intValue) }
        }
        let tolerance = 1e-3
        let explicit = Set((i["edges"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue })
        let chosen = edges.sorted().filter { edge in
            guard explicit.isEmpty else { return explicit.contains(edge) }
            guard which != "all" else { return true }
            guard let g = shape.geometry(ofEdge: edge)?.map(\.doubleValue), g.count >= 8 else { return false }
            let a = SIMD3(g[2], g[3], g[4]), b = SIMD3(g[5], g[6], g[7])
            switch which {
            case "vertical":
                return g[0] == 0 && abs(a.x - b.x) < tolerance && abs(a.y - b.y) < tolerance && abs(a.z - b.z) > tolerance
            case "top":
                return abs(a.z - box[5]) < 1e-2 && abs(b.z - box[5]) < 1e-2
            case "bottom":
                return abs(a.z - box[2]) < 1e-2 && abs(b.z - box[2]) < 1e-2
            default:
                return true
            }
        }
        guard !chosen.isEmpty else { return fail("Abrunden: keine passenden Kanten (\(which))") }
        let numbers = chosen.map { NSNumber(value: $0) }
        let chamfer = (i["chamfer"] as? Bool) == true
        guard let result = chamfer ? shape.chamfering(edges: numbers, distance: radius)
                                   : shape.filleting(edges: numbers, radius: radius),
              result.faceCount > 0 else {
            return fail("\(chamfer ? "Fase" : "Rundung") \(fmt(radius)) mm an \(chosen.count) Kanten nicht möglich (Radius zu groß?)")
        }
        let name = "\(chamfer ? "Fase" : "Rundung") \(fmt(radius)) mm, \(chosen.count) Kanten"
        replace(index, with: result, name: name)
        return ok("\(name) an \(model.bodies[index].name)", measurement(index))
    }

    private func frame(_ i: [String: Any]) -> String {
        let index = Int(d(i, "sketch", -1)) - 1
        guard model.sketches.indices.contains(index) else { return fail("Rahmen: Skizze nicht gefunden") }
        let profile: FrameProfile = switch i["profile"] as? String ?? "" {
        case "round": .round
        case "angle": .angle
        case "flat": .flat
        default: .square
        }
        let b = d(i, "b"), t = d(i, "t"), h = d(i, "h", profile == .round ? b : b)
        let previous = model.bodies
        let rows = model.previewFrame(sketch: index, profile: profile, b: b, h: h, t: t,
                                      joint: (i["joint"] as? String) == "butt" ? .butt : .miter,
                                      align: (i["on_plane"] as? Bool) == true ? .onPlane : .center)
        guard model.hasPreview, !rows.isEmpty else { return fail("Rahmen: \(model.message ?? "nicht möglich")") }
        model.commitPreview()
        let added = Array(previous.count..<model.bodies.count)
        let list = rows.map { "\($0.count)× \(fmt($0.length)) mm (\($0.angles))" }.joined(separator: ", ")
        return ok("Profilrahmen \(profile.label(b: b, h: h, t: t)): \(added.count) Stäbe",
                  "Zuschnitt: \(list); " + newAndChanged(since: previous))
    }

    // MARK: Bericht

    /// Änderungsbericht: geänderte Werte, neue/geänderte/entfernte Körper mit Volumen und Masse vorher → nachher
    func report() -> [String] {
        var lines = changes.map { "Wert: " + $0 }
        var seen = Set<String>()
        for index in model.bodies.indices {
            let body = model.bodies[index]
            seen.insert(body.name)
            let mass = Self.mass(model, index)
            if let old = before[body.name] {
                if abs(old.volume - body.shape.volume) > 1e-3 || abs(old.mass - mass) > 1e-3 {
                    lines.append("Geändert: \(body.name) – Masse \(grams(old.mass)) → \(grams(mass))")
                }
            } else {
                lines.append("Neu: \(body.name) – \(grams(mass)) (\(model.weighingMaterial(ofBody: index).name))")
            }
        }
        for name in before.keys.sorted() where !seen.contains(name) { lines.append("Entfernt: \(name)") }
        let total = model.bodies.indices.reduce(0.0) { $0 + Self.mass(model, $1) }
        let oldTotal = before.values.reduce(0.0) { $0 + $1.mass }
        lines.append("Gesamtmasse \(grams(oldTotal)) → \(grams(total)) · Körper \(bodyCountBefore) → \(model.bodies.count)"
                     + String(format: " · Dauer %.0f s", Date().timeIntervalSince(start)))
        return lines
    }
}

extension ModelStore {
    /// Kurzbeschreibung für Claude: Körper mit Maßen, Material und Masse; Skizzen; Anzahl Features
    var aiContext: String {
        var lines: [String] = []
        if bodies.isEmpty { lines.append("Noch keine Körper.") }
        let agent = AIAgent(model: self)
        for index in bodies.indices {
            var line = agent.measurement(index)
            if selectedBodies.contains(index) || selectedBody == index { line += " [GEWÄHLT]" }
            if bodies[index].isHidden { line += " [ausgeblendet]" }
            if isSheetBody(index) { line += " [BLECHTEIL]" }
            lines.append(line)
        }
        if !joints.isEmpty { lines.append("Baugruppe: " + assemblySummary.joined(separator: "; ")) }
        for (index, sketch) in sketches.enumerated() {
            lines.append("Skizze \(index + 1) „\(sketch.name)“: \(sketch.entities.count) Elemente, \(sketch.regions.count) Bereiche")
        }
        lines.append("Verlauf: \(features.count) Features (Details mit list_features)")
        return lines.joined(separator: "\n")
    }
}
