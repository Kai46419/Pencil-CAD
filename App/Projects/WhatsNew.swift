import SwiftUI

// Build 144 (Kai): „Was ist neu“ auf der Startseite. Die letzten 20 Änderungen als Einzeiler, neueste oben; antippen
// öffnet rechts die Spalte mit der ganzen Zeitleiste (Build, Datum, Titel, Einzelheiten). Neu seit dem letzten
// Ansehen ist blau markiert. Die Einträge stehen in App/Resources/Changelog.json und werden mit jedem Build ergänzt.

struct ChangeEntry: Codable, Identifiable, Hashable {
    let build: Int
    let date: String
    let title: String
    let details: [String]
    var id: Int { build }
}

enum Changelog {
    static let entries: [ChangeEntry] = {
        guard let url = Bundle.main.url(forResource: "Changelog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([ChangeEntry].self, from: data) else { return [] }
        return Array(list.sorted { $0.build > $1.build }.prefix(20))
    }()
    static let seenKey = "whatsNew.seenBuild"
}

/// Bereich auf der Startseite: Einzeiler der letzten Änderungen
struct WhatsNewSection: View {
    @Binding var opened: ChangeEntry?
    @AppStorage(Changelog.seenKey) private var seenBuild = 0
    @State private var showsAll = false

    var body: some View {
        let entries = Changelog.entries
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(Color.accentColor)
                    Text("Was ist neu")
                        .font(.title2.weight(.semibold))
                    let fresh = entries.filter { $0.build > seenBuild }.count
                    if fresh > 0 {
                        Text("\(fresh) neu")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.accentColor, in: Capsule())
                    }
                    Spacer()
                    Button(showsAll ? "Weniger" : "Alle \(entries.count)") {
                        withAnimation(.snappy) { showsAll.toggle() }
                    }
                    .font(.callout)
                }
                VStack(spacing: 0) {
                    let shown = showsAll ? entries : Array(entries.prefix(5))
                    ForEach(shown.indices, id: \.self) { index in
                        let entry = shown[index]
                        if index > 0 { Divider().padding(.leading, 16) }
                        Button {
                            withAnimation(.snappy) { opened = entry }
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(entry.build > seenBuild ? Color.accentColor : Color.clear)
                                    .frame(width: 8, height: 8)
                                Text("Build \(entry.build)")
                                    .font(.callout.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 84, alignment: .leading)
                                Text(entry.title)
                                    .font(.callout)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(entry.date)
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 46)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(opened?.id == entry.id ? Color.accentColor.opacity(0.08) : Color.clear)
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

/// Spalte rechts: ganze Zeitleiste, der angetippte Eintrag ist aufgeklappt und wird angesprungen
struct WhatsNewPanel: View {
    @Binding var opened: ChangeEntry?
    @AppStorage(Changelog.seenKey) private var seenBuild = 0
    @State private var expanded: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Änderungen")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button {
                    withAnimation(.snappy) { opened = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.callout.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .background(Color.secondary.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Schließen")
            }
            .padding(16)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Changelog.entries) { entry in
                            row(entry).id(entry.id)
                        }
                    }
                    .padding(.vertical, 12)
                }
                .onAppear {
                    if let opened {
                        expanded.insert(opened.id)
                        proxy.scrollTo(opened.id, anchor: .top)
                    }
                    // Angesehen: Markierungen „neu“ verschwinden beim nächsten Öffnen der Startseite
                    seenBuild = max(seenBuild, Changelog.entries.first?.build ?? 0)
                }
                .onChange(of: opened) { _, entry in
                    guard let entry else { return }
                    expanded.insert(entry.id)
                    withAnimation { proxy.scrollTo(entry.id, anchor: .top) }
                }
            }
        }
        .frame(width: 420)
        .frame(maxHeight: .infinity)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 20, x: -4)
    }

    private func row(_ entry: ChangeEntry) -> some View {
        let isOpen = expanded.contains(entry.id)
        return HStack(alignment: .top, spacing: 12) {
            // Zeitleiste: Punkt und Linie
            VStack(spacing: 0) {
                Circle()
                    .fill(entry.id == opened?.id ? Color.accentColor : Color.secondary.opacity(0.4))
                    .frame(width: 12, height: 12)
                    .padding(.top, 4)
                Rectangle()
                    .fill(Color.secondary.opacity(0.2))
                    .frame(width: 2)
            }
            .frame(width: 12)
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.snappy) {
                        if isOpen { expanded.remove(entry.id) } else { expanded.insert(entry.id) }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Build \(entry.build) · \(entry.date)")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if isOpen {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(entry.details, id: \.self) { line in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("•").foregroundStyle(Color.accentColor)
                                Text(line)
                                    .font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 18)
        }
        .padding(.horizontal, 16)
    }
}
