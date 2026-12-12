import SwiftUI

// Build 158 (Kai: „wenn ich versehentlich die App beende – merkt er sich, wo er ist?“): Das Gespräch mit der KI
// gehört jetzt zum Projekt statt zum Fenster. Es bleibt erhalten, wenn das KI-Fenster geschlossen wird (eine laufende
// Anweisung baut weiter), und wird im Projektordner gespeichert (ai-chat.json): nach einem Neustart stehen Verlauf
// und Protokoll wieder da. Eine unterbrochene Anweisung wird als solche markiert; „Weitermachen“ setzt sie fort –
// absichtlich nicht von selbst, weil jede Runde Geld kostet.

/// Build 175 (Kai: „unter jede Zeichnung die Kosten für dieses Projekt“): KI-Kosten eines Projekts in einer kleinen
/// eigenen Datei, damit die Startseite sie lesen kann, ohne das ganze Gespräch zu laden. Sie zählt weiter, auch wenn
/// der Verlauf geleert oder gekürzt wird.
enum AIProjectCost {
    private struct Chat: Decodable {
        var entries: [Item]
    }

    private struct Item: Decodable {
        var cost: Double?
    }

    static func url(in folder: URL) -> URL { folder.appending(path: "ai-cost.txt") }

    static func read(in folder: URL) -> Double {
        if let text = try? String(contentsOf: url(in: folder), encoding: .utf8),
           let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)), value.isFinite, value >= 0 {
            return value
        }
        // Projekte aus der Zeit davor: aus dem gespeicherten Verlauf zusammenzählen
        guard let data = try? Data(contentsOf: folder.appending(path: "ai-chat.json")),
              let chat = try? JSONDecoder().decode(Chat.self, from: data) else { return 0 }
        var sum = 0.0
        for item in chat.entries { sum += item.cost ?? 0 }
        return sum
    }

    static func write(_ value: Double, in folder: URL) {
        try? String(value).write(to: url(in: folder), atomically: true, encoding: .utf8)
    }
}

@MainActor
final class AISession: ObservableObject {
    struct Entry: Identifiable, Codable {
        var id = UUID()
        var prompt: String
        /// Zahl der angehängten Bilder (seit Build 173 liegen sie verkleinert im Projektordner, Unterordner ai-images)
        var imageCount = 0
        var answer = ""
        var log: [String] = []
        var rounds = 0
        var failed = false
        var done = false
        /// Änderungsbericht (Werte, Körper, Masse vorher → nachher)
        var report: [String] = []
        /// Die App wurde mitten in dieser Anweisung beendet
        var interrupted: Bool?
        /// Build 159: Dauer und geschätzte Kosten der Anweisung
        var seconds: Double?
        var cost: Double?
    }

    @Published var entries: [Entry] = []
    @Published var isSending = false
    /// Build 175: bisherige KI-Kosten dieses Projekts (geschätzt, in Dollar)
    @Published private(set) var costTotal = 0.0

    func addCost(_ cost: Double) {
        guard cost.isFinite, cost > 0 else { return }
        costTotal += cost
        if let folder = url?.deletingLastPathComponent() { AIProjectCost.write(costTotal, in: folder) }
    }
    /// Vorschaubild je Anweisung (nur solange die App läuft)
    var thumbnails: [UUID: UIImage] = [:]
    /// Bilder der letzten Anweisung, damit „Erneut senden“ sie wieder mitschickt (nur solange die App läuft)
    var retryImages: (id: UUID, images: [UIImage])?
    /// Je Anweisung ihre Nachrichten; gesendet werden die letzten drei ohne ihre Bilder
    var pastTurns: [[[String: Any]]] = []
    /// Build 160: laufende Anweisung – „Stopp“ bricht sie ab (die laufende Anfrage und alle weiteren Runden)
    var task: Task<Void, Never>?

    func stop() {
        task?.cancel()
    }

    // MARK: Bilder einer Anweisung (Build 173)

    // Kai: Anweisung mit 6 Fotos scheiterte an der Ausgabengrenze, danach ließ sie sich nicht erneut senden und die
    // Fotos mussten neu aufgenommen werden. Die Bilder lagen nur im Arbeitsspeicher und nur für die letzte Anweisung.
    // Jetzt liegen sie verkleinert im Projekt und bleiben, solange die Anweisung im Verlauf steht.

    private var imagesFolder: URL? { url?.deletingLastPathComponent().appending(path: "ai-images") }

    private func imageURL(_ id: UUID, _ number: Int) -> URL? {
        imagesFolder?.appending(path: "\(id.uuidString)-\(number).jpg")
    }

    /// Bilder (schon verkleinert, als JPEG) zu einer Anweisung ablegen
    func storeImages(_ images: [Data], for id: UUID) {
        guard let folder = imagesFolder, !images.isEmpty else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (number, data) in images.enumerated() {
            guard let file = imageURL(id, number) else { continue }
            try? data.write(to: file, options: .atomic)
        }
    }

    /// Sind die Bilder dieser Anweisung noch da (im Speicher oder im Projekt)?
    func hasImages(for entry: Entry) -> Bool {
        guard entry.imageCount > 0 else { return false }
        if let kept = retryImages, kept.id == entry.id, !kept.images.isEmpty { return true }
        guard let file = imageURL(entry.id, 0) else { return false }
        return FileManager.default.fileExists(atPath: file.path)
    }

    /// Bilder einer Anweisung für „Erneut senden“
    func images(for entry: Entry) -> [UIImage] {
        guard entry.imageCount > 0 else { return [] }
        if let kept = retryImages, kept.id == entry.id, !kept.images.isEmpty { return kept.images }
        var result: [UIImage] = []
        for number in 0..<entry.imageCount {
            if let file = imageURL(entry.id, number), let image = UIImage(contentsOfFile: file.path) {
                result.append(image)
            }
        }
        return result
    }

    /// Bilder von Anweisungen entfernen, die nicht mehr im Verlauf stehen
    private func pruneImages() {
        guard let folder = imagesFolder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        var keep: Set<String> = []
        for entry in entries { keep.insert(entry.id.uuidString) }
        for file in files where !keep.contains(String(file.lastPathComponent.prefix(36))) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private let url: URL?

    private struct Saved: Codable {
        var entries: [Entry]
        /// pastTurns als JSON-Text
        var turns: String
    }

    init(folder: URL?) {
        url = folder?.appending(path: "ai-chat.json")
        if let folder { costTotal = AIProjectCost.read(in: folder) }
        load()
    }

    /// Neue Anweisung anlegen; liefert ihre Stelle in entries
    func begin(prompt: String, thumbnail: UIImage?, imageCount: Int) -> Int {
        // Alte Einträge nur hier kürzen – nie während eine Anweisung läuft (sie merkt sich ihre Stelle)
        if entries.count > 30 {
            entries.removeFirst(entries.count - 30)
            pruneImages()
        }
        let entry = Entry(prompt: prompt, imageCount: imageCount)
        if let thumbnail { thumbnails[entry.id] = thumbnail }
        entries.append(entry)
        save()
        return entries.count - 1
    }

    func save() {
        guard let url else { return }
        var turns = "[]"
        if JSONSerialization.isValidJSONObject(pastTurns),
           let data = try? JSONSerialization.data(withJSONObject: pastTurns), let text = String(data: data, encoding: .utf8) {
            turns = text
        }
        guard let data = try? JSONEncoder().encode(Saved(entries: entries, turns: turns)) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func load() {
        guard let url, let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        entries = saved.entries
        if let raw = saved.turns.data(using: .utf8),
           let turns = (try? JSONSerialization.jsonObject(with: raw)) as? [[[String: Any]]] {
            pastTurns = turns
        }
        // Beim letzten Mal mitten in einer Anweisung beendet: markieren und Claude für „mach weiter“ eine Notiz geben
        for index in entries.indices where !entries[index].done {
            entries[index].done = true
            entries[index].interrupted = true
            if entries[index].answer.isEmpty {
                entries[index].answer = "Unterbrochen – die App wurde beendet. Was schon gebaut ist, bleibt erhalten."
            }
            let finished = entries[index].log.filter { $0.hasPrefix("✓") }.joined(separator: "\n")
            let note = "Vorige Anweisung: \(entries[index].prompt)\nSie wurde unterbrochen (App beendet). Erledigt:\n"
                + (finished.isEmpty ? "unbekannt – sieh dir das aktuelle Modell an" : finished)
            pastTurns.append([["role": "user", "content": note],
                              ["role": "assistant", "content": "Verstanden – ich mache dort weiter."]])
        }
        if pastTurns.count > 6 { pastTurns.removeFirst(pastTurns.count - 6) }
    }

    /// Verlauf leeren (neues Thema)
    func clear() {
        guard !isSending else { return }
        entries = []
        thumbnails = [:]
        pastTurns = []
        retryImages = nil
        pruneImages()
        save()
    }
}
