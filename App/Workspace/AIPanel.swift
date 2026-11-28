import SwiftUI

// Build 115 (Kai): Fenster der KI-Schnittstelle (Knopf ✨ oben in der Titelleiste). Mikrofon oder Text, Senden,
// darunter der Verlauf: was Claude gesagt und was die App ausgeführt hat. Alles ist ein Rückgängig-Schritt.

struct AIPanel: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var speech = AISpeechInput()

    private struct Entry: Identifiable {
        let id = UUID()
        let prompt: String
        var answer: String = ""
        var log: [String] = []
        var failed = false
    }

    @State private var prompt = ""
    @State private var entries: [Entry] = []
    @State private var isSending = false
    @State private var hasKey = AIKeychain.apiKey != nil
    @State private var showsSettings = false
    @State private var keyInput = ""
    @AppStorage(ClaudeClient.modelKey) private var modelName = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if !hasKey || showsSettings {
                    settings
                } else {
                    input
                    history
                }
            }
            .padding()
            .navigationTitle("KI-Assistent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") {
                        speech.stop()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    if hasKey {
                        Button {
                            showsSettings.toggle()
                        } label: {
                            Image(systemName: showsSettings ? "xmark.circle" : "gearshape")
                        }
                        .accessibilityLabel("Einstellungen")
                    }
                }
            }
        }
        .onChange(of: speech.isRecording) { _, recording in
            // Ende der Aufnahme: erkannten Text übernehmen
            if !recording, !speech.text.isEmpty { prompt = speech.text }
        }
        .onChange(of: speech.text) { _, text in
            if speech.isRecording { prompt = text }
        }
    }

    // MARK: Einstellungen

    private var settings: some View {
        Form {
            Section {
                SecureField("sk-ant-…", text: $keyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(hasKey ? "Schlüssel ersetzen" : "Schlüssel speichern") {
                    AIKeychain.save(keyInput)
                    keyInput = ""
                    hasKey = AIKeychain.apiKey != nil
                    showsSettings = false
                }
                .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                if hasKey {
                    Button("Schlüssel entfernen", role: .destructive) {
                        AIKeychain.save("")
                        hasKey = false
                    }
                }
            } header: {
                Text("Claude-API-Schlüssel")
            } footer: {
                Text("Den Schlüssel bekommst du in der Anthropic Console (console.anthropic.com → API Keys). Er wird nur "
                     + "im Schlüsselbund dieses iPads gespeichert. Jede Anfrage wird über dein Konto abgerechnet.")
            }
            Section {
                // Build 120 (Kai): Auswahl statt Textfeld (das leere Feld sah gesperrt aus)
                Picker("Modell", selection: Binding(
                    get: { modelName.isEmpty ? ClaudeClient.defaultModel : modelName },
                    set: { modelName = $0 == ClaudeClient.defaultModel ? "" : $0 })) {
                    ForEach(ClaudeClient.choices, id: \.id) { choice in
                        Text(choice.label).tag(choice.id)
                    }
                    if !modelName.isEmpty, !ClaudeClient.choices.contains(where: { $0.id == modelName }) {
                        Text(modelName).tag(modelName)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Modell")
            }
        }
    }

    // MARK: Eingabe

    private var input: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Button {
                    speech.toggle(keeping: prompt)
                } label: {
                    Image(systemName: speech.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(speech.isRecording ? Color.red : Color.accentColor, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(speech.isRecording ? "Aufnahme beenden" : "Sprechen")
                Group {
                    if speech.isRecording {
                        // Build 119: beim Sprechen mitlaufende Anzeige, scrollt immer zum Ende (vorher wurde nach
                        // 5 Zeilen nichts Neues mehr sichtbar)
                        ScrollViewReader { proxy in
                            ScrollView {
                                Text(prompt.isEmpty ? "…" : prompt)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id("end")
                            }
                            .frame(minHeight: 60, maxHeight: 220)
                            .onChange(of: prompt) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                        }
                    } else {
                        TextField("z. B. „Quader 40 mal 20 mal 10, in die Mitte eine 6er Bohrung durch“", text: $prompt,
                                  axis: .vertical)
                            .lineLimit(2...10)
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                Button {
                    send()
                } label: {
                    Group {
                        if isSending {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 20, weight: .bold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(canSend ? Color.accentColor : Color.gray.opacity(0.5), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Senden")
            }
            if speech.isRecording {
                Label("Höre zu … Pausen sind kein Problem – zum Beenden auf ■ tippen", systemImage: "waveform")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if let error = speech.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var canSend: Bool {
        !isSending && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Verlauf

    private var history: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if entries.isEmpty {
                    Text("Sag oder schreib, was entstehen soll. Claude kann Quader, Zylinder, Kugeln, Bohrungen, "
                         + "Vereinigen/Abziehen/Schneiden, Verschieben, Drehen, Löschen und Umbenennen. Jede Anweisung "
                         + "ist ein Schritt im Verlauf und lässt sich rückgängig machen.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(entries.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(entry.prompt)
                            .font(.callout.weight(.semibold))
                        if entry.answer.isEmpty && entry.log.isEmpty && !entry.failed {
                            ProgressView()
                        }
                        if !entry.answer.isEmpty {
                            Text(entry.answer)
                                .font(.callout)
                                .foregroundStyle(entry.failed ? Color.red : Color.primary)
                        }
                        ForEach(entry.log, id: \.self) { line in
                            Text(line)
                                .font(.caption.monospaced())
                                .foregroundStyle(line.hasPrefix("✗") ? Color.red : Color.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    // MARK: Senden

    private func send() {
        speech.stop()
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let key = AIKeychain.apiKey else { return }
        prompt = ""
        isSending = true
        entries.append(Entry(prompt: text))
        let index = entries.count - 1
        let context = model.aiContext
        Task { @MainActor in
            defer { isSending = false }
            do {
                let reply = try await ClaudeClient.send(prompt: text, context: context, key: key)
                let log = model.runAICalls(reply.calls, title: text)
                entries[index].answer = reply.text.isEmpty && log.isEmpty ? "Keine Antwort." : reply.text
                entries[index].log = log
                if log.contains(where: { $0.hasPrefix("✓") }) { workspace.send(.fitAll) }
            } catch {
                entries[index].answer = error.localizedDescription
                entries[index].failed = true
            }
        }
    }
}
