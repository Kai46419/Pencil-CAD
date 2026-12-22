import SwiftUI
import simd

// Build 191 (Kai: „Generator für Generator“): gemeinsame Grundlage der Generatoren – Box, Zahnrad, Scharnier …
//
// Jeder Generator ist ein Befehl ohne Auswahlfelder: Maße im Eigenschaften-Fenster, die Vorschau ist das echte
// Modell. Hier liegen die Teile, die alle gleich brauchen: Platz neben den vorhandenen Körpern, Info-Fenster links
// (kurzer Text „wofür“, Werte, Hinweise), Maß-Zeile mit Schieber, Vorlagen, Schnittansicht als echter Schnitt
// (Kai: „als wenn es ein Vollkörper wäre“) und die Zeile mit Material und Gewicht.

extension ModelCommandID {
    /// Generatoren fangen Antippen selbst ab (ohne Auswahlfeld ginge es sonst ans Auswahlwerkzeug) und zeigen das
    /// Info-Fenster links.
    var isGenerator: Bool {
        switch self {
        case .genBox, .genBin, .genGrille, .genGear, .genHinge, .genPipe, .genKnob, .genClip, .genHook, .genPulley, .genVent, .genSpring, .genBearing, .genSnapFit, .genSpacer, .genSign: return true
        default: return false
        }
    }
}

enum GeneratorKey {
    /// Wertezeilen der letzten Vorschau (mit Zeilenumbruch getrennt)
    static let info = "gen.info"
    /// Erklärblöcke: je Zeile „Titel<Tab>Text“
    static let blocks = "gen.blocks"
    static let advice = "gen.advice"
    /// Fußpunkt: rechte Kante der vorhandenen Körper (fehlt = Ursprung)
    static let edgeX = "gen.edgeX"
    static let baseY = "gen.baseY"
    static let baseZ = "gen.baseZ"
    /// Anzeige: „full“ oder „cut“
    static let view = "gen.view"
}

enum GeneratorText {
    static func number(_ value: Double, _ digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    /// „Material 65,3 cm³ · ca. 81 g PLA“ (PLA 1,24 g/cm³); volume in mm³
    static func material(_ volume: Double) -> String? {
        let cubic: Double = volume / 1000
        guard cubic > 0 else { return nil }
        return "Material \(number(cubic)) cm³ · ca. \(number(cubic * 1.24, 0)) g PLA"
    }

    /// Inhalt in ml bzw. Litern; volume in mm³
    static func content(_ volume: Double) -> String {
        let millilitres: Double = volume / 1000
        if millilitres >= 1000 { return "\(number(millilitres / 1000, 2)) l" }
        return "\(number(millilitres, millilitres < 20 ? 1 : 0)) ml"
    }
}

@MainActor
enum GeneratorPlacement {
    /// Beim Start merken, wo neben den vorhandenen Körpern Platz ist (die Vorschau selbst verschiebt dann nichts)
    static func remember(_ cmd: ModelCommand, _ ws: Workspace) {
        let model = ws.model
        guard model.bodies.contains(where: { !$0.isHidden }), let box = model.mesh.bounds else { return }
        cmd.putNumber(GeneratorKey.edgeX, Double(box.max.x) + 12)
        cmd.putNumber(GeneratorKey.baseY, Double(box.min.y + box.max.y) / 2)
        cmd.putNumber(GeneratorKey.baseZ, Double(box.min.z))
    }

    /// Mitte der Grundfläche des neuen Teils; halfWidth = halbe Breite in X
    static func origin(_ cmd: ModelCommand, halfWidth: Double) -> SIMD3<Double> {
        guard cmd.values[GeneratorKey.edgeX] != nil else { return .zero }
        let x: Double = cmd.number(GeneratorKey.edgeX, default: 0) + halfWidth
        return SIMD3<Double>(x, cmd.number(GeneratorKey.baseY, default: 0), cmd.number(GeneratorKey.baseZ, default: 0))
    }

    static func showsCut(_ cmd: ModelCommand) -> Bool {
        cmd.option(GeneratorKey.view, default: "full") == "cut"
    }
}

/// Ein Körper, den ein Generator anlegt
struct GeneratorPart {
    var shape: PCKShape
    var name: String
    /// Farbe in der Schnittansicht, damit sich die Teile voneinander abheben (nil = Standardfarbe)
    var cutColor: SIMD3<Float>?
}

extension ModelStore {
    /// Vordere Hälfte (y kleiner als planeY) wegnehmen – echter Schnitt mit ebenen Schnittflächen. Scheitert der
    /// Schnitt, bleibt der Körper ganz.
    func generatorHalf(_ shape: PCKShape, planeY: Double) -> PCKShape {
        guard let bounds = shape.boundingBox, bounds.count == 6 else { return shape }
        let low = SIMD3<Double>(bounds[0].doubleValue, bounds[1].doubleValue, bounds[2].doubleValue)
        let high = SIMD3<Double>(bounds[3].doubleValue, bounds[4].doubleValue, bounds[5].doubleValue)
        // Liegt der Körper ganz hinter der Ebene, gibt es nichts zu schneiden
        guard low.y < planeY - 1e-6, high.y > planeY + 1e-6 else { return shape }
        let width: Double = high.x - low.x + 20
        let depth: Double = planeY - low.y + 10
        let height: Double = high.z - low.z + 20
        let shift = SIMD3<Double>((low.x + high.x) / 2, planeY - depth / 2, low.z - 10)
        guard let block = PCKShape.box(width: width, depth: depth, height: height).translated(by: shift),
              let cut = shape.cutting(block), cut.volume > 1e-6 else { return shape }
        return cut
    }

    /// Vorschau eines Generators: die Teile als neue Körper. cut = Schnittansicht (Teile halbiert und eingefärbt).
    func showGenerator(_ parts: [GeneratorPart], title: String, cut: Bool, planeY: Double) {
        var added: [SceneBody] = []
        for part in parts {
            let shape: PCKShape = cut ? generatorHalf(part.shape, planeY: planeY) : part.shape
            var body = newBody(shape, name: part.name)
            body.name = part.name
            if cut, let color = part.cutColor { body.color = color }
            added.append(body)
        }
        showPreview(bodies + added, name: title)
    }
}

/// Farben der Teile in der Schnittansicht
enum GeneratorColor {
    static let second = SIMD3<Float>(0.36, 0.62, 0.93)
    static let third = SIMD3<Float>(0.95, 0.66, 0.30)
}

/// Info-Fenster links oben: Erklärblöcke, Werte, Hinweis. Nur Anzeige – Berührungen gehen durch zum Modell.
struct GeneratorInfoCard: View {
    @ObservedObject var cmd: ModelCommand

    private var blocks: [(title: String, text: String)] {
        cmd.option(GeneratorKey.blocks, default: "").split(separator: "\n").compactMap { line -> (title: String, text: String)? in
            let pieces = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard pieces.count == 2 else { return nil }
            return (pieces[0], pieces[1])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                VStack(alignment: .leading, spacing: 2) {
                    Text(block.title)
                        .font(.subheadline.weight(.semibold))
                    Text(block.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            failure
            values
            warning
        }
        .padding(12)
        .frame(width: 270, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var values: some View {
        let lines: [String] = cmd.option(GeneratorKey.info, default: "").split(separator: "\n").map(String.init)
        if lines.isEmpty {
            if cmd.error == nil {
                Text("Wird gerechnet …")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.footnote)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Build 212 (Kai: „verschwindet einfach das Bauteil“): passen die Maße nicht, steht hier, warum – das Bauteil
    /// bleibt im letzten gültigen Stand stehen, statt zu verschwinden.
    @ViewBuilder private var failure: some View {
        if let error = cmd.error {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "xmark.octagon.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.footnote.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !cmd.option(GeneratorKey.info, default: "").isEmpty {
                    Text("Zu sehen ist der letzte gültige Stand. OK geht erst wieder, wenn die Maße passen.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    @ViewBuilder private var warning: some View {
        if let advice = cmd.choices[GeneratorKey.advice] {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text(advice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Maß mit Zahlenfeld und Schieber; der Schieber rechnet erst beim Loslassen neu.
struct GeneratorSizeRow: View {
    let title: String
    @ObservedObject var cmd: ModelCommand
    let key: String
    let fallback: Double
    let range: ClosedRange<Double>
    var step: Double = 0.5
    let workspace: Workspace

    private func snapped(_ value: Double) -> Double {
        let limited: Double = min(max(value, range.lowerBound), range.upperBound)
        guard step > 0 else { return limited }
        return (limited / step).rounded() * step
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CommandNumberRow(title: title, cmd: cmd, key: key, fallback: fallback, workspace: workspace,
                             adjust: { value in min(max(value, range.lowerBound), range.upperBound) })
            Slider(value: Binding(get: { min(max(cmd.number(key, default: fallback), range.lowerBound), range.upperBound) },
                                  set: { value in cmd.putNumber(key, snapped(value)) }), in: range) { editing in
                if !editing { CommandCache.refreshNow(cmd, workspace) }
            }
            .accessibilityLabel(title)
        }
    }
}

/// Umschalter „Ganz / Schnitt“ für die Anzeige
struct GeneratorViewRow: View {
    @ObservedObject var cmd: ModelCommand
    let workspace: Workspace

    private static let views = [CommandChoice(id: "full", title: "Ganz"), CommandChoice(id: "cut", title: "Schnitt")]

    var body: some View {
        CommandOptionRow(title: "Ansicht", cmd: cmd, key: GeneratorKey.view, options: Self.views, fallback: "full",
                         workspace: workspace)
    }
}

/// Eine gespeicherte Vorlage eines Generators
struct GeneratorPreset: Codable, Identifiable, Equatable {
    var name: String
    var values: [String: String]
    var choices: [String: String]
    var flags: [String: Bool]

    var id: String { name }
}

/// Vorlagen eines Generators in den Einstellungen des Geräts
struct GeneratorPresetStore {
    let storageKey: String
    let valueKeys: [String]
    let choiceKeys: [String]
    let flagKeys: [String]

    func load() -> [GeneratorPreset] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let list = try? JSONDecoder().decode([GeneratorPreset].self, from: data) else { return [] }
        return list
    }

    private func store(_ list: [GeneratorPreset]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    func capture(_ cmd: ModelCommand, name: String) -> GeneratorPreset {
        var preset = GeneratorPreset(name: name, values: [:], choices: [:], flags: [:])
        for key in valueKeys { preset.values[key] = cmd.values[key] }
        for key in choiceKeys { preset.choices[key] = cmd.choices[key] }
        for key in flagKeys { preset.flags[key] = cmd.flags[key] }
        return preset
    }

    func apply(_ preset: GeneratorPreset, to cmd: ModelCommand) {
        for key in valueKeys { if let value = preset.values[key] { cmd.values[key] = value } }
        for key in choiceKeys { if let value = preset.choices[key] { cmd.choices[key] = value } }
        for key in flagKeys { cmd.flags[key] = preset.flags[key] ?? false }
    }

    /// Gleicher Name ersetzt die alte Vorlage; die neueste steht oben
    func adding(_ preset: GeneratorPreset, to list: [GeneratorPreset]) -> [GeneratorPreset] {
        var next = list.filter { $0.name != preset.name }
        next.insert(preset, at: 0)
        store(next)
        return next
    }

    func removing(_ preset: GeneratorPreset, from list: [GeneratorPreset]) -> [GeneratorPreset] {
        let next = list.filter { $0.name != preset.name }
        store(next)
        return next
    }
}

/// Menü „Vorlagen“: aktuelle Maße speichern, laden, löschen
struct GeneratorPresetMenu: View {
    @ObservedObject var cmd: ModelCommand
    let workspace: Workspace
    let store: GeneratorPresetStore
    /// Name für die Vorlage aus dem aktuellen Stand
    let name: () -> String

    @State private var presets: [GeneratorPreset]

    init(cmd: ModelCommand, workspace: Workspace, store: GeneratorPresetStore, name: @escaping () -> String) {
        self.cmd = cmd
        self.workspace = workspace
        self.store = store
        self.name = name
        _presets = State(initialValue: store.load())
    }

    var body: some View {
        Menu {
            Button {
                let preset = store.capture(cmd, name: name())
                presets = store.adding(preset, to: presets)
                workspace.model.message = "Vorlage „\(preset.name)“ gespeichert."
            } label: {
                Label("Aktuelle Maße als Vorlage speichern", systemImage: "plus")
            }
            if !presets.isEmpty {
                Section("Vorlage laden") {
                    ForEach(presets) { preset in
                        Button(preset.name) {
                            store.apply(preset, to: cmd)
                            CommandCache.refreshNow(cmd, workspace)
                        }
                    }
                }
                Menu("Vorlage löschen") {
                    ForEach(presets) { preset in
                        Button(preset.name, role: .destructive) {
                            presets = store.removing(preset, from: presets)
                        }
                    }
                }
            }
        } label: {
            Label(presets.isEmpty ? "Vorlagen" : "Vorlagen (\(presets.count))", systemImage: "bookmark")
                .frame(maxWidth: .infinity, minHeight: PaletteStyle.touch)
        }
        .buttonStyle(.bordered)
    }
}
