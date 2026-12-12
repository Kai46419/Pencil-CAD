import SwiftUI

// Build 158 (Kai: „wenn ich versehentlich die App beende – merkt er sich, wo er ist?“): Das Gespräch mit der KI
// gehört jetzt zum Projekt statt zum Fenster. Es bleibt erhalten, wenn das KI-Fenster geschlossen wird (eine laufende
// Anweisung baut weiter), und wird im Projektordner gespeichert (ai-chat.json): nach einem Neustart stehen Verlauf
// und Protokoll wieder da. Eine unterbrochene Anweisung wird als solche markiert; „Weitermachen“ setzt sie fort –
// absichtlich nicht von selbst, weil jede Runde Geld kostet.

@MainActor
final class AISession: ObservableObject {
    struct Entry: Identifiable, Codable {
        var id = UUID()
        var prompt: String
        /// Zahl der angehängten Bilder (die Bilder selbst werden nicht gespeichert)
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

    private let url: URL?

    private struct Saved: Codable {
        var entries: [Entry]
        /// pastTurns als JSON-Text
        var turns: String
    }

    init(folder: URL?) {
        url = folder?.appending(path: "ai-chat.json")
        load()
    }

    /// Neue Anweisung anlegen; liefert ihre Stelle in entries
    func begin(prompt: String, thumbnail: UIImage?, imageCount: Int) -> Int {
        // Alte Einträge nur hier kürzen – nie während eine Anweisung läuft (sie merkt sich ihre Stelle)
        if entries.count > 30 { entries.removeFirst(entries.count - 30) }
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
        save()
    }
}
