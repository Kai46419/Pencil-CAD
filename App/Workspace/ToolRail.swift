import SwiftUI

/// Gruppen der linken Werkzeugleiste im 3D-Modus nach dem SolidCraft-Ribbon (B.1): Skizze · Erstellen · Ändern ·
/// Anordnen · Konstruieren · Prüfen · Einfügen · Ansicht. Inhalt der Gruppen: ModelRibbon.swift.
/// Schnittansicht, Isolieren und Löschen liegen zusätzlich als direkte Knöpfe in der rechten Leiste.
enum ToolGroup: String, CaseIterable, Identifiable {
    case sketch = "Skizze"
    case create = "Erstellen"
    case modify = "Ändern"
    case arrange = "Anordnen"
    case construct = "Konstruieren"
    case inspect = "Prüfen"
    case insert = "Einfügen"
    case visualize = "Ansicht"
    /// Blech (Punkt 16, App/Sheet/SheetUI.swift)
    case sheetMetal = "Blech"

    // Frühere Gruppen (PartTools, Befehlssuche, Karten): zeigen auf die neue Gruppe
    static let extrude = ToolGroup.create
    static let shapes = ToolGroup.create
    static let holes = ToolGroup.create
    static let fillets = ToolGroup.modify
    static let faces = ToolGroup.modify
    static let combine = ToolGroup.modify
    static let move = ToolGroup.arrange
    static let pattern = ToolGroup.arrange

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .sketch: "sc.sketch"
        case .create: "sc.extrude"
        case .modify: "sc.fillet"
        case .arrange: "sc.move"
        case .construct: "sc.plane"
        case .inspect: "sc.measure"
        case .insert: "sc.import"
        case .visualize: "sc.appearance"
        case .sheetMetal: "sc.sheet"
        }
    }

    /// Farbfamilie: Erzeugen blau, Ändern orange, Anordnen violett
    var category: ToolCategory {
        switch self {
        case .sketch, .create: .create
        case .modify: .modify
        case .arrange: .arrange
        case .construct: .construct
        case .inspect: .inspect
        case .insert: .insert
        case .visualize: .view
        case .sheetMetal: .create
        }
    }

    /// Erklärung im Schild (eigene Texte, weil manche Namen auch in der Skizze vorkommen)
    var tip: String {
        switch self {
        case .sketch: "Einstieg: neue Skizze zeichnen, ein Teil von der KI bauen lassen oder Teile mit Gelenken zur Baugruppe verbinden."
        case .create: "Körper erzeugen: Extrudieren, Drehen, Sweep, Loft, Bohrung und Gewinde, Grundkörper."
        case .modify: "Kanten abrunden oder fasen, Flächen ziehen, versetzen, ersetzen oder neigen, Schale, Körper kombinieren, teilen oder skalieren."
        case .arrange: "Körper verschieben, drehen, kopieren, ausrichten, spiegeln oder als Muster vervielfältigen."
        case .construct: "Hilfsebenen, -achsen und -punkte, z. B. eine versetzte Ebene zum Skizzieren."
        case .inspect: "Messen, Schnittansicht, Druckprüfung (Überhang, dünne Wände) und Isolieren."
        case .insert: "Normteile (Schrauben, Muttern, Lager), Vorlagen (Gehäuse, Stirnrad), STEP-, STL- und 3MF-Dateien, Bild als Vorlage (aus Fotos, Dateien oder direkt mit der Kamera), Körper eines anderen Projekts, eine Variable, Netze bearbeiten."
        case .visualize: "Anzeigemodus, orthografische Projektion, Körperfarbe, Zeichnung und Kontextvorschläge."
        case .sheetMetal: "Blech wie SolidCraft: Blechteil aus Skizze, Lasche, Profil biegen, Pfadflansch, Umkantung, Falten, Perforieren, In Blech umwandeln (offene Kanten wählbar), Entfalten, Flachmuster mit DXF und Biegetabelle, Blechregeln."
        }
    }

    /// Skizze ist eine direkte Aktion ohne Untermenü; jede andere Gruppe öffnet ihre vollständige Liste.
    var hasFlyout: Bool { self != .sketch }
}

/// Werkzeugkategorien wie die Abschnitte der Fusion-360-Werkzeugleiste – jede mit eigener Symbolfarbe.
enum ToolCategory: String {
    case neutral = ""
    case finish = "Fertig"
    case create = "Erstellen"
    case hole = "Löcher"
    case modify = "Ändern"
    case combine = "Kombinieren"
    case arrange = "Verschieben"
    case pattern = "Vervielfältigen"
    case construct = "Konstruieren"
    case inspect = "Prüfen"
    case insert = "Einfügen"
    case view = "Ansicht"
    // Skizzenmodus nach SolidCraft (Create / Modify / Pattern / Constrain / Reference / Inspect)
    case sketchPattern = "Muster"
    case constrain = "Bedingungen"
    case reference = "Referenz"

    /// Symbolfarbe (inaktiv) und Füllung (aktiv)
    var color: Color {
        switch self {
        case .neutral: .primary
        case .finish: Color(red: 0.16, green: 0.62, blue: 0.30)
        case .create: Color(red: 0.10, green: 0.45, blue: 0.86)
        case .hole: Color(red: 0.02, green: 0.60, blue: 0.88)
        case .modify: Color(red: 0.92, green: 0.50, blue: 0.08)
        case .combine: Color(red: 0.86, green: 0.33, blue: 0.20)
        case .arrange: Color(red: 0.43, green: 0.35, blue: 0.86)
        case .pattern: Color(red: 0.68, green: 0.32, blue: 0.78)
        case .construct: Color(red: 0.80, green: 0.56, blue: 0.0)
        case .inspect: Color(red: 0.0, green: 0.56, blue: 0.60)
        case .insert, .view: Color(red: 0.38, green: 0.44, blue: 0.53)
        case .sketchPattern: Color(red: 0.68, green: 0.32, blue: 0.78)
        // SolidCraft-Akzent der Bedingungen #C16358 bzw. der projizierten Geometrie #963CBE
        case .constrain: Color(red: 0.76, green: 0.39, blue: 0.35)
        case .reference: Color(red: 0.59, green: 0.24, blue: 0.75)
        }
    }

    var fill: Color { self == .neutral ? .accentColor : color }
}

/// Eintrag in einem Untermenü der Werkzeugleiste.
struct ToolItem: Identifiable {
    let id: String
    let title: String
    var subtitle: String?
    let systemImage: String
    var isEnabled = true
    var isActive = false
    var action: () -> Void = {}
    /// Zwischenüberschrift im Untermenü (ÄNDERN: KANTEN, FLÄCHEN, KÖRPER, SPEZIAL)
    var heading: String?
    /// Tastenkürzel rechts
    var shortcut: String?
    /// Stecknadel: Schlüssel zum Anheften in die Leiste (nil = nicht anheftbar)
    var pinID: String?
}

/// Größe der zweispaltigen Werkzeugleiste im 3D-Modus.
private struct RibbonSize: Equatable {
    let tile: CGFloat
    let gap: CGFloat
    /// Vier Zeilen mit je zwei Kacheln vor dem Aufklappen.
    let tiles: Int

    static let model = RibbonSize(tile: 44, gap: 4, tiles: 8)
}

/// Eintrag der linken Leiste im Skizzen- und Kontextmodus: Aktion oder Untermenü.
private struct RailEntry: Identifiable {
    let id: String
    let title: String
    var subtitle: String?
    let systemImage: String
    /// Farbe und Abschnitt (Überschrift erscheint, wenn die Kategorie wechselt)
    var category: ToolCategory = .neutral
    var isActive = false
    /// Ausgegraut und nicht antippbar (z. B. „Löschen“ ohne Auswahl)
    var isEnabled = true
    var flyout: [ToolItem]?
    /// Bei Werkzeugen mit Varianten: Antippen startet das Werkzeug (zuletzt gewählte Variante),
    /// langes Drücken öffnet die Varianten. Ohne primary öffnet Antippen das Untermenü (Gruppen wie „Mehr“).
    var primary: (() -> Void)?
    var action: () -> Void = {}
    /// Statt einer Kachel ein Raster aus Bildknöpfen in zwei Spalten (Bedingungen wie im SolidCraft-Mockup)
    var grid: [RailGridCell]?
    /// Kurze Beschriftung unter der Kachel in der Skizzenleiste (nil = title)
    var label: String?
}

/// Knopf im Raster der linken Leiste (Bedingung): passend = farbig, wartend = getönt mit Rahmen.
private struct RailGridCell: Identifiable {
    let id: String
    let title: String
    let icon: String
    var detail: String?
    var isApplicable = false
    var isPending = false
    var action: () -> Void = {}
}

/// Abschnitt der Skizzenleiste (category nil = obere Zeile mit „Beenden“ und „Auswählen“).
private struct RailSection: Identifiable {
    let id: String
    let category: ToolCategory?
    var entries: [RailEntry]
}

/// Zelle im Zwei-Spalten-Raster der Skizzenleiste: Werkzeugkachel oder Bedingungsknopf.
private enum RailCell: Identifiable {
    case entry(RailEntry)
    case grid(RailGridCell, isEnabled: Bool)

    var id: String {
        switch self {
        case .entry(let entry): "entry.\(entry.id)"
        case .grid(let cell, _): "grid.\(cell.id)"
        }
    }
}

/// Lage der Kacheln mit Untermenü in der Skizzenleiste
private struct RailEntryFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Linke Werkzeugleiste (Aufbau wie bei Shapr3D, Symbole und Abschnitte wie Fusion 360):
/// im Skizzenmodus die Skizzenwerkzeuge, mit Auswahl die passenden Aktionen, sonst die Werkzeuggruppen.
struct ToolRail: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore
    @ObservedObject var sketch: SketchController
    @Binding var openGroup: ToolGroup?
    /// Build 84: als Werkzeugleiste oben (Variante A) statt als linke Leiste
    var onTop = false
    let importSTEP: () -> Void

    @State private var openEntry: String?
    /// Build 86: offenes Rubrik-Feld der Werkzeugleiste oben (Titel der Rubrik)
    @State private var openTopMenu: String?
    /// Breite des Inhalts der Leiste oben (Leiste schmiegt sich an, wischt erst, wenn es nicht passt)
    @State private var topRowWidth: CGFloat = 0
    /// Zuletzt gewählte Variante unter „Schneiden“ (Antippen startet sie wieder)
    @State private var cutTool: SketchTool = .trim
    /// Zugeklappte Abschnitte im Skizzenmodus. „Ändern“ ist anfangs offen (Kai fand „Beschneiden“ im zugeklappten
    /// Abschnitt nicht), „Prüfen“ zu, „Erstellen“ immer offen.
    @State private var collapsedSections: Set<ToolCategory> = [.inspect]
    /// Auswahl ins Leere gezogen: Lasso statt Rahmen (lange drücken auf „Auswählen“)
    @AppStorage(LassoSelection.key) private var lassoSelects = false

    private let headerHeight: CGFloat = 18
    /// Lage der Skizzenkacheln mit Untermenü (Koordinatenraum „sketchRail“) und Höhe der Skizzenleiste
    @State private var sketchFrames: [String: CGRect] = [:]
    @State private var sketchRailHeight: CGFloat = 0
    /// Angeheftete Befehle (Stecknadel im Gruppenmenü, ModelRibbon.pinsKey)
    @AppStorage("ribbon.pins") private var pinsText = ""
    /// Letzte und häufige 3D-Werkzeuge erscheinen vor den übrigen in der Gruppe.
    @AppStorage("ribbon.usage") private var usageText = ""
    /// Kontextvorschläge (Shapr3D): mit Auswahl Aktionen statt Gruppen links (Std. aus, ModelRibbon.contextKey)
    @AppStorage("model.contextSuggestions") private var contextSuggestions = false
    /// Platz unten links für Rückgängig/Wiederholen
    private let bottomReserve: CGFloat = 70

    var body: some View {
        if onTop {
            topToolbar
        } else if sketch.isActive {
            sketchRail
        } else if showsContext {
            entryRail(contextEntries, tile: 44, header: nil)
        } else {
            modelTools
        }
    }

    // MARK: Leiste mit Einträgen

    /// Abschnittsüberschrift vor dem Eintrag, wenn dort eine neue Kategorie beginnt.
    private func sectionStart(_ entries: [RailEntry], _ index: Int) -> ToolCategory? {
        let category = entries[index].category
        guard category != .neutral, category != .finish else { return nil }
        return index == 0 || entries[index - 1].category != category ? category : nil
    }

    /// Eintrag ausgeblendet, weil sein Abschnitt zugeklappt ist (das aktive Werkzeug bleibt sichtbar).
    private func isHidden(_ entry: RailEntry, collapsible: Bool) -> Bool {
        collapsible && collapsedSections.contains(entry.category) && !entry.isActive && openEntry != entry.id
    }

    private func entryRail(_ entries: [RailEntry], tile: CGFloat, header: String?, collapsible: Bool = false) -> some View {
        let gap: CGFloat = 6
        let list = VStack(alignment: .leading, spacing: gap) {
            if let header {
                Text(header)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .floatingSurface(.regularMaterial, in: Capsule(), elevation: .flat)
            }
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                if let section = sectionStart(entries, index) {
                    sectionHeader(section, collapsible: collapsible && section != .create)
                }
                if !isHidden(entry, collapsible: collapsible), let cells = entry.grid {
                    RailGrid(cells: cells, size: tile, isEnabled: entry.isEnabled)
                } else if !isHidden(entry, collapsible: collapsible) {
                RailTile(title: entry.title, subtitle: entry.subtitle, systemImage: entry.systemImage,
                         category: entry.category, isActive: entry.isActive, isOpen: openEntry == entry.id,
                         size: tile, hasVariants: entry.flyout != nil && entry.primary != nil)
                    .onTapGesture { tapEntry(entry) }
                    .onLongPressGesture(minimumDuration: 0.35) { pressEntry(entry) }
                    .allowsHitTesting(entry.isEnabled)
                    .opacity(entry.isEnabled ? 1 : 0.45)
                    .accessibilityAddTraits(.isButton)
                    .hoverTip(entry.title, entry.primary == nil ? nil
                              : (ToolTips.detail(for: entry.title).map { $0 + " " } ?? "") + "Lange drücken: alle Varianten.")
                }
            }
        }
        return HStack(alignment: .top, spacing: 12) {
            ViewThatFits(in: .vertical) {
                list
                // Nur so breit wie die Leiste: sonst nimmt die ScrollView die ganze Bildschirmbreite ein und fängt
                // jeden Strich auf der Zeichenfläche als Scrollen ab
                ScrollView(showsIndicators: false) { list }
                    .fixedSize(horizontal: true, vertical: false)
            }
            if let openEntry, let index = entries.firstIndex(where: { $0.id == openEntry }),
               let items = entries[index].flyout {
                let sections = (0...index).filter { sectionStart(entries, $0) != nil }.count
                let heightAbove = (0..<index).filter { !isHidden(entries[$0], collapsible: collapsible) }
                    .reduce(CGFloat(0)) { sum, k in sum + entryHeight(entries[k], tile: tile) + gap }
                Flyout(title: entries[index].title, category: entries[index].category, items: items) {
                    self.openEntry = nil
                }
                .padding(.top, heightAbove + CGFloat(sections) * (headerHeight + gap) + (header == nil ? 0 : 30))
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
        }
        .animation(Theme.spring, value: openEntry)
    }

    /// Abschnittskopf (ERSTELLEN, ÄNDERN …), auf Wunsch zuklappbar.
    @ViewBuilder private func sectionHeader(_ section: ToolCategory, collapsible: Bool) -> some View {
        if collapsible {
            SectionHeader(category: section, isCollapsed: collapsedSections.contains(section))
                .frame(height: headerHeight)
                .contentShape(Rectangle())
                .onTapGesture {
                    if collapsedSections.contains(section) {
                        collapsedSections.remove(section)
                    } else {
                        collapsedSections.insert(section)
                    }
                }
                .accessibilityAddTraits(.isButton)
                .hoverTip(collapsedSections.contains(section) ? "Aufklappen" : "Zuklappen")
        } else {
            SectionHeader(category: section)
                .frame(height: headerHeight)
        }
    }

    /// Antippen: Werkzeug starten (zuletzt gewählte Variante), Untermenü öffnen bzw. Aktion ausführen.
    private func tapEntry(_ entry: RailEntry) {
        if let primary = entry.primary {
            openEntry = nil
            primary()
        } else if entry.flyout != nil {
            openEntry = openEntry == entry.id ? nil : entry.id
        } else {
            openEntry = nil
            entry.action()
        }
    }

    /// Langes Drücken: Varianten zeigen; ohne Varianten eine kurze Erklärung als Kapsel unten.
    private func pressEntry(_ entry: RailEntry) {
        guard entry.flyout != nil else {
            if let text = ToolTips.detail(for: entry.title) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                workspace.explain(ToolExplanation(title: entry.title, text: text))
            }
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        openEntry = entry.id
    }

    /// Höhe eines Eintrags in der Leiste (Kachel bzw. Raster), für die Lage des Untermenüs.
    private func entryHeight(_ entry: RailEntry, tile: CGFloat) -> CGFloat {
        guard let cells = entry.grid else { return tile }
        return RailGrid.height(count: cells.count, size: tile)
    }

    // MARK: Skizzenmodus

    /// Kachelgröße, Spaltenbreite (Kachel + Platz für die Beschriftung), Abstand und Innenabstand der Skizzenleiste
    private let sketchTile: CGFloat = 44
    private let sketchColumn: CGFloat = 48
    private let sketchGap: CGFloat = 4
    private let sketchPadding: CGFloat = 5

    /// Feste Breite der Skizzenleiste: zwei Spalten. Breiter wird sie nie (sonst fängt sie Striche über dem Viewport ab).
    private var sketchRailWidth: CGFloat { 2 * sketchColumn + sketchGap + 2 * sketchPadding }

    /// Skizzenname (ersetzt die frühere Kachel „Aktive Ebene“)
    private var sketchName: String {
        if let index = workspace.editingSketchIndex, model.sketches.indices.contains(index) {
            return model.sketches[index].name
        }
        return "Skizze \(model.sketches.count + 1)"
    }

    /// Skizzenname und Ebene, zweizeilig in Leistenbreite
    private var sketchTitle: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(sketchName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Text(sketch.isChoosingPlane ? "Ebene wählen" : activePlaneName)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .floatingSurface(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.label, style: .continuous),
                         elevation: .flat)
    }

    /// Skizzenleiste: zwei Kacheln je Zeile auf einer gemeinsamen schmalen Fläche, Abschnitte zuklappbar.
    /// Das Untermenü (Varianten) liegt rechts daneben auf Höhe der Kachel und verbreitert die Leiste nicht.
    private var sketchRail: some View {
        let entries = sketchEntries
        let sections = railSections(entries)
        let list = VStack(alignment: .leading, spacing: 8) {
            ForEach(sections) { section in
                sketchSection(section)
            }
        }
        .padding(sketchPadding)
        .frame(width: sketchRailWidth, alignment: .leading)
        return VStack(alignment: .leading, spacing: 6) {
            sketchTitle
            ViewThatFits(in: .vertical) {
                list
                ScrollView(showsIndicators: false) { list }
                    .frame(width: sketchRailWidth)
            }
            .frame(width: sketchRailWidth)
            .floatingSurface(in: RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        }
        .frame(width: sketchRailWidth, alignment: .leading)
        .coordinateSpace(name: "sketchRail")
        .onPreferenceChange(RailEntryFramesKey.self) { frames in
            sketchFrames = frames
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { sketchRailHeight = proxy.size.height }
                    .onChange(of: proxy.size.height) { _, height in
                        sketchRailHeight = height
                    }
            }
        }
        .overlay(alignment: .topLeading) {
            sketchFlyout(entries)
        }
        // Build 59 (Kai): unten Platz für Rückgängig/Wiederholen wie im 3D-Modus (die Skizzenleiste reichte bis
        // an den unteren Rand und lag über den Knöpfen)
        .padding(.bottom, bottomReserve)
        .animation(Theme.spring, value: openEntry)
    }

    /// Untermenü des offenen Eintrags: obere Kacheln öffnen es nach unten, untere nach oben.
    @ViewBuilder private func sketchFlyout(_ entries: [RailEntry]) -> some View {
        if let openEntry, let entry = entries.first(where: { $0.id == openEntry }), let items = entry.flyout {
            let frame = sketchFrames[openEntry] ?? .zero
            let fromTop = frame.midY * 2 < max(sketchRailHeight, 1)
            Flyout(title: entry.title, category: entry.category, items: items) {
                self.openEntry = nil
            }
            .padding(.top, fromTop ? max(frame.minY, 0) : 0)
            .padding(.bottom, fromTop ? 0 : max(sketchRailHeight - frame.maxY, 0))
            .frame(maxHeight: .infinity, alignment: fromTop ? .top : .bottom)
            .offset(x: sketchRailWidth + 10)
            .transition(.opacity.combined(with: .move(edge: .leading)))
        }
    }

    /// Aufeinanderfolgende Einträge gleicher Kategorie bilden einen Abschnitt; „Beenden“ und „Auswählen“ die obere Zeile.
    private func railSections(_ entries: [RailEntry]) -> [RailSection] {
        var result: [RailSection] = []
        for entry in entries {
            let category: ToolCategory? = entry.category == .neutral || entry.category == .finish ? nil : entry.category
            let id = category?.rawValue ?? "top"
            if let last = result.last, last.id == id {
                result[result.count - 1].entries.append(entry)
            } else {
                result.append(RailSection(id: id, category: category, entries: [entry]))
            }
        }
        return result
    }

    /// Zeilen zu je zwei Zellen; ein Raster (Bedingungen) beginnt in einer neuen Zeile.
    private func sketchRows(_ entries: [RailEntry]) -> [[RailCell]] {
        var rows: [[RailCell]] = []
        var current: [RailCell] = []
        for entry in entries where !isHidden(entry, collapsible: true) {
            if let cells = entry.grid {
                if !current.isEmpty {
                    rows.append(current)
                    current = []
                }
                for cell in cells {
                    current.append(.grid(cell, isEnabled: entry.isEnabled))
                    if current.count == 2 {
                        rows.append(current)
                        current = []
                    }
                }
                if !current.isEmpty {
                    rows.append(current)
                    current = []
                }
            } else {
                current.append(.entry(entry))
                if current.count == 2 {
                    rows.append(current)
                    current = []
                }
            }
        }
        if !current.isEmpty {
            rows.append(current)
        }
        return rows
    }

    private func sketchSection(_ section: RailSection) -> some View {
        let rows = sketchRows(section.entries)
        return VStack(alignment: .leading, spacing: sketchGap) {
            if let category = section.category {
                sectionHeader(category, collapsible: category != .create)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: sketchGap) {
                    ForEach(row) { cell in
                        railCell(cell)
                    }
                }
            }
        }
    }

    @ViewBuilder private func railCell(_ cell: RailCell) -> some View {
        switch cell {
        case .entry(let entry):
            compactTile(entry)
        case .grid(let item, let isEnabled):
            Button(action: item.action) {
                RailGridIcon(cell: item, size: sketchTile, isEnabled: isEnabled)
            }
            .buttonStyle(.pressable)
            .disabled(!isEnabled)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(item.isPending ? .isSelected : [])
            .hoverTip(item.title, item.detail)
            .frame(width: sketchColumn)
        }
    }

    /// Kachel mit kleiner Beschriftung darunter; Variante und Erklärung im Schild.
    private func compactTile(_ entry: RailEntry) -> some View {
        RailTile(title: entry.label ?? entry.title, subtitle: entry.subtitle, systemImage: entry.systemImage,
                 category: entry.category, isActive: entry.isActive, isOpen: openEntry == entry.id,
                 size: sketchTile, hasVariants: entry.flyout != nil && entry.primary != nil, labelBelow: true)
            .frame(width: sketchColumn)
            .contentShape(Rectangle())
            .onTapGesture { tapEntry(entry) }
            .onLongPressGesture(minimumDuration: 0.35) { pressEntry(entry) }
            .allowsHitTesting(entry.isEnabled)
            .opacity(entry.isEnabled ? 1 : 0.45)
            .accessibilityLabel(entry.title)
            .accessibilityAddTraits(.isButton)
            .hoverTip(entry.title, entryTip(entry))
            .background {
                if entry.flyout != nil {
                    GeometryReader { proxy in
                        Color.clear.preference(key: RailEntryFramesKey.self,
                                               value: [entry.id: proxy.frame(in: .named("sketchRail"))])
                    }
                }
            }
    }

    /// Schild: gewählte Variante, Erklärung und Hinweis auf die Varianten
    private func entryTip(_ entry: RailEntry) -> String? {
        var parts: [String] = []
        if let subtitle = entry.subtitle {
            parts.append(subtitle + ".")
        }
        if let detail = ToolTips.detail(for: entry.title) {
            parts.append(detail)
        }
        if entry.primary != nil {
            parts.append("Lange drücken: alle Varianten.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func toolEntry(_ tool: SketchTool, category: ToolCategory, subtitle: String? = nil) -> RailEntry {
        RailEntry(id: "sketch.\(tool.rawValue)", title: tool.rawValue, subtitle: subtitle,
                  systemImage: tool.systemImage, category: category, isActive: sketch.tool == tool, action: {
            sketch.tool = tool
        })
    }

    private func toolItem(_ tool: SketchTool, title: String? = nil, subtitle: String? = nil, icon: String? = nil,
                          isActive: Bool? = nil, then: @escaping () -> Void = {}) -> ToolItem {
        ToolItem(id: "item.\(tool.rawValue).\(title ?? "")", title: title ?? tool.rawValue,
                 subtitle: subtitle ?? tool.subtitle, systemImage: icon ?? tool.systemImage,
                 isActive: isActive ?? (sketch.tool == tool)) {
            sketch.tool = tool
            then()
        }
    }

    private static func polygonName(_ sides: Int) -> String {
        switch sides {
        case 3: "Dreieck"
        case 4: "Viereck"
        case 5: "Fünfeck"
        case 6: "Sechseck"
        case 8: "Achteck"
        default: "\(sides)-Eck"
        }
    }

    /// Name der Skizzenebene: Standardebene, sonst Fläche bzw. Konstruktionsebene.
    private var activePlaneName: String {
        guard !sketch.plane.isOnFace else { return "Fläche" }
        return BasePlane.allCases.first { $0.normal == sketch.plane.normal }?.rawValue ?? "Ebene"
    }

    private var arcItems: [ToolItem] {
        ArcMode.allCases.map { mode in
            ToolItem(id: "arc.\(mode.rawValue)", title: "Bogen", subtitle: mode.rawValue, systemImage: mode.systemImage,
                     isActive: sketch.tool == .arc && sketch.arcMode == mode) {
                sketch.tool = .arc
                sketch.arcMode = mode
            }
        }
    }

    private var circleItems: [ToolItem] {
        CircleMode.allCases.map { mode in
            ToolItem(id: "circle.\(mode.rawValue)", title: mode.rawValue, subtitle: "Kreis", systemImage: mode.systemImage,
                     isActive: sketch.tool == .circle && sketch.circleMode == mode) {
                sketch.tool = .circle
                sketch.circleMode = mode
            }
        }
    }

    private var polygonItems: [ToolItem] {
        PolygonMode.allCases.map { mode in
            ToolItem(id: "polygon.\(mode.rawValue)", title: "Radius bis \(mode.rawValue)",
                     subtitle: mode == .inscribed ? "Innen (Umkreis)" : "Außen (Inkreis)",
                     systemImage: SketchTool.polygon.systemImage,
                     isActive: sketch.tool == .polygon && sketch.generatedShape == nil && sketch.polygonMode == mode) {
                sketch.generatedShape = nil
                sketch.tool = .polygon
                sketch.polygonMode = mode
            }
        }
    }

    private var slotItems: [ToolItem] {
        SlotMode.allCases.map { mode in
            ToolItem(id: "slot.\(mode.rawValue)", title: mode.rawValue, subtitle: "Langloch", systemImage: mode.systemImage,
                     isActive: sketch.tool == .slot && sketch.slotMode == mode) {
                sketch.tool = .slot
                sketch.slotMode = mode
            }
        }
    }

    /// Bedingungen als Raster 2 × 6 wie im SolidCraft-Mockup (`sketch.png`): erst Symbol, dann Elemente antippen;
    /// passt die Auswahl schon, wirkt die Bedingung sofort (Ablauf wie die frühere ConstraintColumn rechts).
    private var constraintCells: [RailGridCell] {
        let kinds = [ConstraintKind.lock] + ConstraintKind.allCases.filter { $0 != .lock && $0 != .dimension }
        return kinds.map { kind in
            RailGridCell(id: kind.rawValue, title: kind.rawValue, icon: kind.systemImage, detail: kind.selectionHint,
                         isApplicable: sketch.canApply(kind), isPending: sketch.pendingAction == .constraint(kind)) {
                sketch.start(.constraint(kind))
            }
        }
    }

    /// Aufteilung wie die Registerkarte SKETCH in SolidCraft: Fertig stellen, Erstellen, Ändern, Muster, Bedingen,
    /// Referenz, Prüfen. Die Eigenschaften des gewählten Werkzeugs stehen rechts in der Skizzenpalette.
    private var sketchEntries: [RailEntry] {
        let polygonSubtitle = "\(Self.polygonName(sketch.polygonSides)) · \(sketch.polygonMode.rawValue)"
        // Schneiden: Beschneiden (antippen oder wischen), Teilen an Punkt, Unterbrechen, Verlängern
        let cutTools: [SketchTool] = [.trim, .splitAtPoint, .breakCurve, .extend]
        let shownCut: SketchTool = cutTools.contains(sketch.tool) ? sketch.tool : cutTool
        // Spline: Fit-/Kontrollpunkte setzen, Freihand, Punkt einfügen
        let splineKindItems: [ToolItem] = SplineKind.allCases.map { kind -> ToolItem in
            let icon: String? = kind == .control ? "sc.spline_cv" : nil
            return toolItem(.spline, title: kind.rawValue, subtitle: "Spline", icon: icon,
                            isActive: sketch.tool == .spline && sketch.splineInput == .points && sketch.splineKind == kind) {
                sketch.splineInput = .points
                sketch.splineKind = kind
            }
        }
        let splineInputItems: [ToolItem] = [SplineInput.freehand, SplineInput.insert].map { input in
            ToolItem(id: "spline.\(input.rawValue)", title: input.rawValue,
                     subtitle: input == .freehand ? "Strich wird glatte Spline" : "Spline antippen",
                     systemImage: input.systemImage,
                     isActive: sketch.tool == .spline && sketch.splineInput == input) {
                sketch.tool = .spline
                sketch.splineInput = input
            }
        }
        let splineItems = splineKindItems + splineInputItems
        let planeReady = !sketch.isChoosingPlane
        let detachPending = sketch.pendingAction == .detach
        return [
            RailEntry(id: "sketch.finish", title: "Skizzieren beenden", systemImage: "checkmark", category: .finish, action: {
                workspace.finishSketch()
            }, label: "Beenden"),
            // Pfeil: zeichnet nicht, sondern wählt, verschiebt und zieht Eck- und Endpunkte
            // Ins Leere ziehen wählt mit Rahmen bzw. Lasso (lange drücken: Variante wählen)
            RailEntry(id: "sketch.select", title: SketchTool.select.rawValue,
                      subtitle: lassoSelects ? "Lasso" : SketchTool.select.subtitle,
                      systemImage: lassoSelects ? "lasso" : SketchTool.select.systemImage, isActive: sketch.tool == .select,
                      flyout: [
                          ToolItem(id: "select.box", title: "Rahmen", subtitle: "Nach rechts umschlossen, nach links berührt",
                                   systemImage: "rectangle.dashed", isActive: sketch.tool == .select && !lassoSelects) {
                              lassoSelects = false
                              sketch.tool = .select
                          },
                          ToolItem(id: "select.lasso", title: "Lasso", subtitle: "Frei umfahren, Umschlossenes wählen",
                                   systemImage: "lasso", isActive: sketch.tool == .select && lassoSelects) {
                              lassoSelects = true
                              sketch.tool = .select
                          },
                      ], primary: { sketch.tool = .select }),
            // ERSTELLEN
            toolEntry(.polyline, category: .create),
            RailEntry(id: "sketch.rectangle", title: "Rechteck", subtitle: sketch.rectangleMode.rawValue,
                      systemImage: sketch.rectangleMode.systemImage, category: .create,
                      isActive: sketch.tool == .rectangle,
                      flyout: RectangleMode.allCases.map { mode in
                          ToolItem(id: "rect.\(mode.rawValue)", title: mode.rawValue, subtitle: "Rechteck",
                                   systemImage: mode.systemImage,
                                   isActive: sketch.tool == .rectangle && sketch.rectangleMode == mode) {
                              sketch.tool = .rectangle
                              sketch.rectangleMode = mode
                          }
                      }, primary: { sketch.tool = .rectangle }),
            RailEntry(id: "sketch.circle", title: "Kreis", subtitle: sketch.circleMode.rawValue,
                      systemImage: sketch.circleMode.systemImage, category: .create, isActive: sketch.tool == .circle,
                      flyout: circleItems, primary: { sketch.tool = .circle }),
            // Bogen als eigene Familie (Kai: „von A nach B, dann den Bogen aufziehen“)
            RailEntry(id: "sketch.arc", title: "Bogen", subtitle: sketch.arcMode.rawValue,
                      systemImage: sketch.arcMode.systemImage, category: .create, isActive: sketch.tool == .arc,
                      flyout: arcItems, primary: { sketch.tool = .arc }),
            RailEntry(id: "sketch.polygon", title: "Polygon", subtitle: polygonSubtitle,
                      systemImage: SketchTool.polygon.systemImage, category: .create,
                      isActive: sketch.tool == .polygon && sketch.generatedShape == nil,
                      flyout: polygonItems, primary: {
                          sketch.generatedShape = nil
                          sketch.tool = .polygon
                      }),
            RailEntry(id: "sketch.slot", title: "Langloch", subtitle: sketch.slotMode.rawValue,
                      systemImage: sketch.slotMode.systemImage, category: .create, isActive: sketch.tool == .slot,
                      flyout: slotItems, primary: { sketch.tool = .slot }),
            RailEntry(id: "sketch.spline", title: "Spline",
                      subtitle: sketch.splineInput == .points ? sketch.splineKind.rawValue : sketch.splineInput.rawValue,
                      systemImage: sketch.splineInput.systemImage, category: .create, isActive: sketch.tool == .spline,
                      flyout: splineItems, primary: { sketch.tool = .spline }),
            toolEntry(.ellipse, category: .create),
            toolEntry(.point, category: .create),
            toolEntry(.text, category: .create),
            RailEntry(id: "sketch.construction", title: "Konstruktion", subtitle: sketch.constructionMode ? "Ein" : "Aus",
                      systemImage: "sc.construction", category: .create, isActive: sketch.constructionMode, action: {
                sketch.constructionMode.toggle()
                sketch.options.lineType = sketch.constructionMode ? .construction : .normal
            }),
            // ÄNDERN
            // Schneiden mit der Schere zuoberst: Antippen startet die zuletzt gewählte Variante, lange drücken zeigt alle
            RailEntry(id: "sketch.cut", title: "Schneiden", subtitle: shownCut.rawValue,
                      systemImage: shownCut.systemImage, category: .modify,
                      isActive: cutTools.contains(sketch.tool),
                      flyout: cutTools.map { tool in toolItem(tool) { cutTool = tool } },
                      primary: { sketch.tool = cutTool }),
            toolEntry(.offset, category: .modify),
            toolEntry(.fillet, category: .modify),
            toolEntry(.chamfer, category: .modify),
            toolEntry(.scale, category: .modify),
            // Build 129 (nach Shapr3D): zwei gewählte Kurven weich verbinden
            RailEntry(id: "sketch.bridge", title: "Kurvenbrücke", subtitle: "2 Kurven wählen",
                      systemImage: "point.topleft.down.to.point.bottomright.curvepath", category: .modify, action: {
                if sketch.canBridgeCurves {
                    sketch.bridgeSelectedCurves()
                } else {
                    sketch.tool = .select
                    sketch.notice = "Kurvenbrücke: zwei offene Kurven antippen, dann nochmal „Kurvenbrücke“."
                }
            }),
            RailEntry(id: "sketch.delete", title: "Löschen", subtitle: sketch.selection.isEmpty ? nil : "Auswahl",
                      systemImage: "sc.delete", category: .modify, isEnabled: !sketch.selection.isEmpty, action: {
                sketch.deleteSelection()
            }),
            // MUSTER
            toolEntry(.mirror, category: .sketchPattern),
            toolEntry(.circPattern, category: .sketchPattern),
            toolEntry(.rectPattern, category: .sketchPattern),
            // Formgenerator: Bibliothek fertiger Formen rechts, im Viewport aufziehen wie ein Polygon
            RailEntry(id: "sketch.shapes", title: "Formen", subtitle: sketch.isGeneratingShape ? sketch.generatedShape?.title : "Bibliothek",
                      systemImage: "star.square.on.square", category: .sketchPattern,
                      isActive: sketch.isGeneratingShape, action: {
                sketch.startShapeGenerator()
            }),
            // Build 63 (Kai): Bemaßung, Trennen und die Bedingungen stehen rechts im Fenster „Bedingungen“
            // (SketchConstraintWindow.swift)
            // REFERENZ
            toolEntry(.project, category: .reference),
            // Build 129 (nach Shapr3D): Schnittkurve der Körper mit der Skizzenebene
            RailEntry(id: "sketch.sectionCurve", title: "Schnittkurve", subtitle: "Körper ∩ Skizzenebene",
                      systemImage: "square.split.diagonal", category: .reference, action: {
                workspace.addSectionCurve()
            }),
            // Build 136 (Kai): Foto direkt in der Skizze einfügen, auf die Skizzenebene, zum Nachkonstruieren
            RailEntry(id: "sketch.image", title: "Bild aus Fotos", subtitle: "Vorlage auf der Skizzenebene",
                      systemImage: "photo", category: .reference, action: {
                workspace.isPickingImage = true
            }, label: "Foto"),
            RailEntry(id: "sketch.imageFile", title: "Bild aus Dateien", subtitle: "PNG, JPEG, HEIC, PDF",
                      systemImage: "folder", category: .reference, action: {
                workspace.isImportingImageFile = true
            }, label: "Datei"),
            RailEntry(id: "sketch.camera", title: "Foto aufnehmen",
                      subtitle: CameraCapture.isAvailable ? "Kamera, als Vorlage" : "Keine Kamera verfügbar",
                      systemImage: "camera", category: .reference, isEnabled: CameraCapture.isAvailable, action: {
                workspace.isTakingPhoto = true
            }, label: "Kamera"),
            // PRÜFEN
            toolEntry(.measure, category: .inspect),
            RailEntry(id: "sketch.section", title: "Schnittansicht", subtitle: workspace.sketchSection ? "Ein" : "Aus",
                      systemImage: "sc.section", category: .inspect, isActive: workspace.sketchSection, action: {
                workspace.sketchSection.toggle()
            }, label: "Schnitt"),
            // Build 149 (Kai): Skizze in 3D ansehen wie in Fusion/Shapr3D
            RailEntry(id: "sketch.view3D", title: "3D-Ansicht", subtitle: workspace.sketch3D ? "Ein" : "Aus",
                      systemImage: "rotate.3d", category: .inspect, isActive: workspace.sketch3D, action: {
                workspace.setSketch3D(!workspace.sketch3D)
            }, label: "3D"),
        ]
    }

    // MARK: Kontext (Auswahl im 3D-Modus)

    private var hasSelection: Bool {
        model.selection != nil || !model.selectedEdges.isEmpty || !model.selectedBodies.isEmpty
            || !model.selectedRegions.isEmpty
    }

    /// Frühere Kontextleiste nur mit der Einstellung „Kontextvorschläge (Shapr3D)“; sonst stehen die Aktionen im
    /// Kontextmenü bzw. Werkzeugrad (ModelRibbon.contextCommands).
    private var showsContext: Bool {
        contextSuggestions && workspace.tool == .select && hasSelection && !workspace.showsAllTools
    }

    private var selectionSummary: String {
        if !model.selectedRegions.isEmpty {
            return model.selectedRegions.count == 1 ? "1 Bereich" : "\(model.selectedRegions.count) Bereiche"
        }
        if !model.selectedEdges.isEmpty {
            return model.selectedEdges.count == 1 ? "1 Kante" : "\(model.selectedEdges.count) Kanten"
        }
        if model.selection != nil {
            return model.selectedFaces.count == 1 ? "1 Außenfläche" : "\(model.selectedFaces.count) Außenflächen"
        }
        return model.selectedBodies.count == 1 ? "1 Körper" : "\(model.selectedBodies.count) Körper"
    }

    /// Nach Kategorien sortiert wie die Werkzeuggruppen: Erstellen, Kombinieren, Ändern, Verschieben, Vervielfältigen,
    /// Konstruieren, Prüfen.
    private var contextEntries: [RailEntry] {
        let hasRegions = !model.selectedRegions.isEmpty
        let face = model.selection
        let planarFace = face != nil && model.faceHandle != nil
        var entries = [
            RailEntry(id: "context.clear", title: "Alle abwählen", subtitle: "(\(selectionSummary))",
                      systemImage: "xmark.circle", action: {
                model.resetSelection()
            }),
        ]
        if hasRegions, let sketchIndex = model.selectedRegions.first?.sketch, model.sketches.indices.contains(sketchIndex) {
            entries.append(RailEntry(id: "context.editSketch", title: "Skizze bearbeiten",
                                     subtitle: model.sketches[sketchIndex].name, systemImage: "pencil.line", action: {
                workspace.editSketch(sketchIndex)
            }))
        }

        // ERSTELLEN
        if hasRegions || planarFace {
            entries.append(RailEntry(id: "context.extrude", title: "Extrudieren", subtitle: "Pfeil ziehen",
                                     systemImage: ToolGroup.extrude.systemImage, category: .create, isActive: true, action: {
                model.message = "Am blauen Pfeil ziehen oder den Abstand unten eingeben."
            }))
        }
        if hasRegions {
            entries.append(RailEntry(id: "context.revolve", title: "Achsendrehung",
                                     systemImage: "sc.revolve", category: .create, action: {
                workspace.activate(.revolve)
            }))
            // Wie Shapr3D nach beendeter Skizze: Profil weiterverarbeiten oder die Skizze öffnen
            entries.append(RailEntry(id: "context.sweep", title: "Sweep",
                                     systemImage: "sc.sweep", category: .create, action: {
                workspace.activate(.sweep)
            }))
            entries.append(RailEntry(id: "context.loft", title: "Loft", systemImage: "sc.loft",
                                     category: .create, action: {
                workspace.activate(.loft)
            }))
        }
        entries.append(RailEntry(id: "context.sketch", title: "Skizze", systemImage: ToolGroup.sketch.systemImage,
                                 category: .create, action: {
            workspace.startSketch()
        }))
        if hasRegions || planarFace {
            entries.append(RailEntry(id: "context.text", title: "Text", systemImage: "sc.text", category: .create, action: {
                if let region = model.selectedRegions.first, model.sketches.indices.contains(region.sketch) {
                    workspace.startSketch(on: model.sketches[region.sketch].plane)
                } else {
                    workspace.startSketch()
                }
                sketch.tool = .text
            }))
        }

        // KOMBINIEREN
        if model.selectedBodies.count > 1 {
            entries += BooleanKind.allCases.map { kind in
                RailEntry(id: "context.\(kind.rawValue)", title: kind.rawValue,
                          subtitle: kind == .union ? "\(model.selectedBodies.count) → 1" : nil,
                          systemImage: kind.systemImage, category: .combine, action: {
                    workspace.combineSelectedBodies(kind)
                })
            }
        }

        // ÄNDERN (Flächen)
        if face != nil {
            entries.append(RailEntry(id: "context.offsetFace", title: "Fläche versetzen",
                                     subtitle: model.selectedFaces.count > 1 ? "\(model.selectedFaces.count) Flächen" : nil,
                                     systemImage: "sc.offset_face", category: .modify, action: {
                workspace.activate(.offsetFace)
            }))
        }
        if planarFace {
            entries.append(RailEntry(id: "context.replaceFace", title: "Fläche ersetzen",
                                     systemImage: "sc.replace_face", category: .modify, action: {
                workspace.activate(.replaceFace)
            }))
            entries.append(RailEntry(id: "context.offsetEdges", title: "Kante versetzen",
                                     systemImage: SketchTool.offset.systemImage, category: .modify, action: {
                workspace.activate(.offsetEdges)
            }))
        }
        if hasRegions {
            entries.append(RailEntry(id: "context.wrap", title: "Umhüllen und Prägen",
                                     systemImage: "sc.emboss", category: .modify, action: {
                workspace.activate(.wrap)
            }))
            entries.append(RailEntry(id: "context.imprint", title: "Kante abdrücken",
                                     systemImage: "sc.project_surface", category: .modify, action: {
                workspace.activate(.imprint)
            }))
        }

        // VERSCHIEBEN (mit Kopieren)
        entries.append(RailEntry(id: "context.move", title: "Verschieben/Rotieren", systemImage: "sc.move",
                                 category: .arrange, action: {
            startMove(copies: false)
        }))
        if model.selectedBody != nil, !hasRegions {
            entries.append(RailEntry(id: "context.copy", title: "Kopieren", subtitle: "Verschieben mit Kopie",
                                     systemImage: "sc.copy", category: .arrange, action: {
                startMove(copies: true)
            }))
        }
        if !model.selectedBodies.isEmpty || face != nil || !model.selectedEdges.isEmpty {
            entries.append(RailEntry(id: "context.translate", title: "Übersetzen", subtitle: "Punkt zu Punkt",
                                     systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                     category: .arrange, action: {
                workspace.activate(.translate)
            }))
        }
        if hasRegions {
            entries.append(RailEntry(id: "context.scaleSketch", title: "Skizze skalieren",
                                     systemImage: "sc.sketch_scale", category: .arrange, action: {
                workspace.activate(.scaleSketch)
            }))
        } else {
            entries.append(RailEntry(id: "context.scale", title: "Skalieren",
                                     systemImage: "sc.scale", category: .arrange, action: {
                workspace.activate(.scale)
            }))
        }

        // VERVIELFÄLTIGEN
        entries += PatternKind.allCases.map { kind in
            RailEntry(id: "context.\(kind.rawValue)", title: kind.rawValue, systemImage: kind.systemImage,
                      category: .pattern, action: {
                workspace.activate(.pattern(kind))
            })
        }

        // KONSTRUIEREN
        if planarFace {
            entries.append(RailEntry(id: "context.axis", title: "Achse senkrecht", systemImage: "sc.axis_normal_to_face",
                                     category: .construct, action: {
                workspace.createNormalAxis()
            }))
            entries.append(RailEntry(id: "context.plane", title: "Ebene Versatz", systemImage: ConstructionKind.plane.systemImage,
                                     category: .construct, action: {
                workspace.activate(.construct(.plane))
            }))
        }

        // PRÜFEN
        entries += [
            RailEntry(id: "context.measure", title: "Messen", systemImage: "sc.measure", category: .inspect, action: {
                workspace.activate(.measure)
            }),
            RailEntry(id: "context.section", title: "Schnittansicht", subtitle: workspace.section == nil ? "Aus" : "Ein",
                      systemImage: "sc.section", category: .inspect, isActive: workspace.section != nil, action: {
                workspace.activate(.section)
            }),
            RailEntry(id: "context.isolate", title: "Isolieren", subtitle: model.isIsolated ? "Ein" : "Aus",
                      systemImage: "scope", category: .inspect, isActive: model.isIsolated, action: {
                workspace.toggleIsolate()
            }),
        ]

        if hasRegions, let sketchIndex = model.selectedRegions.first?.sketch, model.sketches.indices.contains(sketchIndex) {
            entries.append(RailEntry(id: "context.hideSketch", title: "Ausblenden", systemImage: "eye.slash", action: {
                model.resetSelection()
                model.setSketchHidden(true, sketch: sketchIndex)
            }))
        }
        entries += [
            RailEntry(id: "context.more", title: "Alle Werkzeuge", systemImage: "square.grid.2x2", action: {
                workspace.showsAllTools = true
            }),
            RailEntry(id: "context.delete", title: "Löschen", systemImage: "sc.delete", action: {
                if let region = model.selectedRegions.first {
                    model.deleteSketch(region.sketch)
                } else {
                    model.deleteBodies(model.deletableBodies)
                }
            }),
        ]
        return entries
    }

    // MARK: Werkzeuggruppen (senkrechtes Ribbon)

    /// „Zurück“ (zur Auswahl) steht über den Gruppen, wenn die Kontextvorschläge an sind
    private var showsBackTile: Bool { contextSuggestions && workspace.showsAllTools && hasSelection }

    private var pins: Set<String> { ModelRibbon.pins(pinsText) }
    private var usage: RibbonUsage { RibbonUsage(usageText) }

    private func ribbonCommands(_ group: ToolGroup) -> [RibbonCommand] {
        ModelRibbon.commands(for: group, ws: workspace, importFile: importSTEP)
    }

    private var modelTools: some View {
        ScrollView(showsIndicators: false) {
            ribbonColumn(.model)
                .padding(sketchPadding)
                .frame(width: sketchRailWidth, alignment: .leading)
        }
        .frame(width: sketchRailWidth)
        .fixedSize(horizontal: true, vertical: false)
        .floatingSurface(in: RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        .padding(.bottom, bottomReserve)
        .animation(Theme.spring, value: openGroup)
    }

    private func ribbonColumn(_ size: RibbonSize) -> some View {
        VStack(alignment: .leading, spacing: size.gap + 4) {
            if showsBackTile {
                Button {
                    workspace.showsAllTools = false
                } label: {
                    RailTile(title: "Zurück", subtitle: "Auswahl", systemImage: "chevron.backward",
                             size: size.tile, labelBelow: true)
                        .frame(width: sketchColumn)
                }
                .buttonStyle(.plain)
            }
            // Kontextmenü zur Auswahl (früher die Kontextleiste): Aktionen nach ModelRibbon.contextCommands
            if hasSelection, !showsBackTile, workspace.command == nil {
                selectionMenu(size)
            }
            ForEach(ToolGroup.allCases) { group in
                ribbonGroup(group, size: size)
            }
        }
    }

    /// Kachel „Auswahl“: Menü mit den Befehlen zur jetzigen Auswahl (Extrudieren, Abrunden, Verschieben …).
    private func selectionMenu(_ size: RibbonSize) -> some View {
        let actions = ModelRibbon.contextCommands(workspace)
        return Menu {
            Section(selectionSummary) {
                ForEach(actions) { command in
                    Button {
                        openGroup = nil
                        command.run()
                    } label: {
                        ToolLabel(command.title, icon: command.icon)
                    }
                    .disabled(!command.isEnabled)
                }
            }
            Button(role: .destructive) {
                model.resetSelection()
            } label: {
                Label("Alle abwählen", systemImage: "xmark.circle")
            }
        } label: {
            RailTile(title: "Auswahl", subtitle: selectionSummary, systemImage: "contextualmenu.and.cursorarrow",
                     isActive: true, size: size.tile, labelBelow: true)
                .frame(width: sketchColumn)
        }
        .accessibilityLabel("Aktionen zur Auswahl")
        .hoverTip("Auswahl", "Befehle zur gewählten Auswahl")
    }

    /// Jede Gruppe zeigt vier Zeilen mit zwei Werkzeugen. Antippen des Kopfs klappt die restlichen auf.
    private func ribbonGroup(_ group: ToolGroup, size: RibbonSize) -> some View {
        let commands = ribbonCommands(group)
        let tiles = ModelRibbon.tiles(commands, pins: pins, usage: usage, limit: size.tiles)
        let tileIDs = Set(tiles.map(\.id))
        let extra = usage.ordered(commands.filter { !tileIDs.contains($0.id) })
        return VStack(alignment: .leading, spacing: size.gap) {
            RibbonGroupHeader(group: group, isOpen: openGroup == group,
                              isActive: isActive(group) || commands.contains(where: \.isActive))
                .contentShape(Rectangle())
                .onTapGesture { tapped(group) }
                .accessibilityAddTraits(.isButton)
                .hoverTip(group.rawValue, group.tip)
            ribbonGrid(tiles, group: group, size: size)
            if openGroup == group, !extra.isEmpty {
                Text("WEITERE WERKZEUGE · HÄUFIGE ZUERST")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                ribbonGrid(extra, group: group, size: size)
            }
        }
    }

    private func ribbonGrid(_ commands: [RibbonCommand], group: ToolGroup, size: RibbonSize) -> some View {
        let columns = [GridItem(.fixed(sketchColumn), spacing: size.gap),
                       GridItem(.fixed(sketchColumn), spacing: size.gap)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: size.gap) {
            ForEach(commands) { command in
                Button {
                    var next = usage
                    next.record(command.id)
                    usageText = next.text
                    openGroup = nil
                    command.run()
                } label: {
                    RailTile(title: command.title, systemImage: command.icon,
                             category: group.category, isActive: command.isActive,
                             size: size.tile, labelBelow: true)
                        .frame(width: sketchColumn)
                }
                .buttonStyle(.plain)
                .disabled(!command.isEnabled)
                .opacity(command.isEnabled ? 1 : 0.45)
                .accessibilityLabel(command.title)
                .hoverTip(command.shortcut.map { "\(command.title) (\($0))" } ?? command.title,
                          ToolTips.detail(for: command.title) ?? command.subtitle)
                .contextMenu {
                    Button(pins.contains(command.id) ? "Aus Leiste lösen" : "In Leiste anheften",
                           systemImage: pins.contains(command.id) ? "pin.slash" : "pin") {
                        pinsText = ModelRibbon.toggled(command.id, in: pinsText)
                    }
                }
            }
        }
        .frame(width: 2 * sketchColumn + size.gap)
    }

    private func tapped(_ group: ToolGroup) {
        guard group.hasFlyout else {
            openGroup = nil
            workspace.startSketch()
            return
        }
        openGroup = openGroup == group ? nil : group
    }

    private func isActive(_ group: ToolGroup) -> Bool {
        switch workspace.tool {
        case .insert, .revolve, .sweep, .loft, .hole:
            return group == .create
        case .part(let kind):
            return group == kind.group
        case .boolean, .split, .mold, .shell, .offsetEdges, .offsetFace, .replaceFace, .wrap, .imprint:
            return group == .modify
        case .scale:
            return group == .modify
        case .move, .translate, .align, .scaleSketch, .mirror, .pattern:
            return group == .arrange
        case .construct:
            return group == .construct
        case .measure, .printCheck, .section:
            return group == .inspect
        case .canvas, .meshSculpt:
            return group == .insert
        case .color:
            return group == .visualize
        case .select:
            switch group {
            case .sketch: return sketch.isActive
            case .modify: return !model.selectedEdges.isEmpty
            case .create: return !model.selectedRegions.isEmpty || model.faceHandle != nil
            default: return false
            }
        }
    }

    /// Verschieben ohne bzw. mit Kopie aus der Kontextleiste (Kai: „Kopieren kommt beim Verschieben rein“).
    private func startMove(copies: Bool) {
        workspace.startCommand(copies ? .copy : .move)
    }
}

/// Kopf einer Ribbon-Gruppe: Kategoriefarbe, Name in Großbuchstaben und ▾ (öffnet die vollständige Liste).
private struct RibbonGroupHeader: View {
    let group: ToolGroup
    var isOpen = false
    var isActive = false

    var body: some View {
        let color = group.category.color
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(group.rawValue.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(isActive ? Color.primary : color)
            if group.hasFlyout {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(color)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 22)
        .floatingSurface(.regularMaterial, in: Capsule(), elevation: .flat)
        .overlay {
            if isOpen {
                Capsule().strokeBorder(group.category.fill, lineWidth: 1.5)
            }
        }
        .animation(Theme.snappy, value: isOpen)
    }
}

/// Abschnittsüberschrift der Leiste (ERSTELLEN, ÄNDERN …) mit Kategoriefarbe.
private struct SectionHeader: View {
    let category: ToolCategory
    /// nil = nicht aufklappbar; sonst Pfeil nach rechts (zu) bzw. unten (offen)
    var isCollapsed: Bool?

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(category.color)
                .frame(width: 6, height: 6)
            Text(category.rawValue.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(category.color)
            if let isCollapsed {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(category.color)
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
            }
        }
        .padding(.horizontal, 7)
        .frame(maxHeight: .infinity)
        .floatingSurface(.regularMaterial, in: Capsule(), elevation: .flat)
    }
}

/// Kachel der Werkzeugleiste mit Beschriftung daneben.
/// SF Symbols zweifarbig in der Kategoriefarbe (wie die Werkzeugsymbole in Fusion 360), aktiv farbig gefüllt;
/// mehrfarbige SolidCraft-Bilder („sc.“) aktiv auf hellem Grund in Kategoriefarbe mit Rahmen, damit sie lesbar bleiben.
struct RailTile: View {
    let title: String
    var subtitle: String?
    let systemImage: String
    var category: ToolCategory = .neutral
    var isActive = false
    var isOpen = false
    var size: CGFloat = 52
    /// Kleines Dreieck unten rechts: lange drücken zeigt weitere Varianten (wie Shapr3D/Fusion 360)
    var hasVariants = false
    /// Schmale Form (Skizzenleiste): kleine Beschriftung unter der Kachel statt der Kapsel daneben
    var labelBelow = false
    /// Breite der Beschriftung unter der Kachel (Leiste oben: breiter als die Kachel)
    var labelWidth: CGFloat?
    /// Build 147: Zeilen der Beschriftung (aufgeklapptes Menü: 2, damit lange Namen ganz lesbar sind)
    var labelLines = 1

    private var isCustom: Bool { ToolIcon.isCustom(systemImage) }

    /// Vollfarbe mit weißem Symbol: aktives SF Symbol bzw. „Skizzieren beenden“ (wie in Fusion 360 immer ein grüner Haken)
    private var filled: Bool { category == .finish || (isActive && !isCustom) }

    /// Aktives SolidCraft-Bild: heller Grund in Kategoriefarbe und kräftiger Rahmen
    private var tinted: Bool { isActive && isCustom && category != .finish }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size * 0.27, style: .continuous) }

    var body: some View {
        if labelBelow {
            VStack(spacing: labelLines > 1 ? 5 : 2) {
                tile
                if labelLines > 1 {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isActive ? category.fill : Color.primary.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .lineLimit(labelLines)
                        .minimumScaleFactor(0.85)
                        .lineSpacing(-1)
                        .frame(width: labelWidth ?? size + 4, height: CGFloat(labelLines) * 15, alignment: .top)
                } else {
                    Text(title)
                        .font(.system(size: labelWidth == nil ? 9 : 13, weight: .medium))
                        .foregroundStyle(isActive ? category.fill : Color.primary.opacity(0.7))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(0.8)
                        .frame(width: labelWidth ?? size + 4)
                }
            }
            .contentShape(Rectangle())
            .animation(Theme.snappy, value: isActive)
        } else {
            besideBody
        }
    }

    private var besideBody: some View {
        HStack(spacing: 8) {
            tile
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(Theme.labelFont)
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .floatingSurface(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.label, style: .continuous),
                             elevation: .flat)
        }
        .contentShape(Rectangle())
        .animation(Theme.snappy, value: isActive)
    }

    private var tile: some View {
        glyph
            .frame(width: size, height: size)
            .background { tileBackground }
            .overlay(alignment: .bottomTrailing) { variantMark }
            .overlay { border }
            .tileShadow(filled || tinted ? category.fill : nil)
    }

    @ViewBuilder private var glyph: some View {
        if isCustom {
            ToolIcon(systemImage, size: size * 0.62)
        } else {
            Image(systemName: systemImage)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: size * 0.4, weight: category == .finish ? .bold : .medium))
                .foregroundStyle(filled ? Color.white : category.color)
        }
    }

    @ViewBuilder private var tileBackground: some View {
        if filled {
            shape.fill(LinearGradient(colors: [category.fill.opacity(0.82), category.fill],
                                      startPoint: .top, endPoint: .bottom))
        } else if tinted {
            shape.fill(Color(.systemBackground))
                .overlay(shape.fill(category.fill.opacity(0.22)))
        } else {
            shape.fill(Color(.systemBackground))
                .overlay(shape.fill(LinearGradient(colors: [category.color.opacity(0.0), category.color.opacity(0.10)],
                                                   startPoint: .top, endPoint: .bottom)))
        }
    }

    @ViewBuilder private var variantMark: some View {
        if hasVariants {
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 6, weight: .bold))
                .rotationEffect(.degrees(-45))
                .foregroundStyle(filled ? Color.white.opacity(0.85) : category.color.opacity(0.8))
                .padding(5)
        }
    }

    @ViewBuilder private var border: some View {
        if isOpen || tinted {
            shape.strokeBorder(category.fill, lineWidth: 2)
        } else if !filled, category != .neutral {
            shape.strokeBorder(category.color.opacity(0.18), lineWidth: 1)
        } else if !filled {
            shape.strokeBorder(Theme.hairline, lineWidth: Theme.hairlineWidth)
        }
    }
}

/// Raster aus Bildknöpfen in zwei Spalten auf gemeinsamem Grund (Bedingungen im Skizzenmodus).
private struct RailGrid: View {
    let cells: [RailGridCell]
    let size: CGFloat
    var isEnabled = true

    static let spacing: CGFloat = 4

    /// Höhe für count Knöpfe in zwei Spalten (mit Innenabstand)
    static func height(count: Int, size: CGFloat) -> CGFloat {
        let rows = CGFloat((count + 1) / 2)
        return rows * size + max(0, rows - 1) * spacing + 2 * spacing
    }

    var body: some View {
        let columns = [GridItem(.fixed(size), spacing: Self.spacing), GridItem(.fixed(size), spacing: Self.spacing)]
        LazyVGrid(columns: columns, alignment: .leading, spacing: Self.spacing) {
            ForEach(cells) { cell in
                Button(action: cell.action) {
                    RailGridIcon(cell: cell, size: size, isEnabled: isEnabled)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(cell.title)
                .accessibilityAddTraits(cell.isPending ? .isSelected : [])
                .hoverTip(cell.title, cell.detail)
            }
        }
        // Feste Breite: ein LazyVGrid nimmt sonst die ganze angebotene Breite ein (dunkles Band bis unters rechte
        // Panel, das Berührungen über dem Viewport abfängt)
        .frame(width: 2 * size + Self.spacing)
        .padding(Self.spacing)
        .fixedSize(horizontal: true, vertical: false)
        .floatingSurface(in: RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        .disabled(!isEnabled)
    }
}

/// Symbol im Raster: passend farbig, sonst grau und blass; wartend getönt mit Rahmen.
private struct RailGridIcon: View {
    let cell: RailGridCell
    let size: CGFloat
    let isEnabled: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.label, style: .continuous)
        let active = isEnabled && (cell.isApplicable || cell.isPending)
        glyph(active: active)
            .frame(width: size, height: size)
            .background(cell.isPending ? Color.accentColor.opacity(0.22) : Color.clear, in: shape)
            .overlay {
                if cell.isPending {
                    shape.strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .contentShape(shape)
    }

    @ViewBuilder private func glyph(active: Bool) -> some View {
        if ToolIcon.isCustom(cell.icon) {
            ToolIcon(cell.icon, size: size * 0.58)
                .saturation(active ? 1 : 0)
                .opacity(active ? 1 : (isEnabled ? 0.55 : 0.3))
        } else {
            Image(systemName: cell.icon)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.primary.opacity(isEnabled ? 0.6 : 0.3))
        }
    }
}

/// Untermenü einer Werkzeuggruppe.
private struct Flyout: View {
    let title: String
    var category: ToolCategory = .neutral
    let items: [ToolItem]
    let close: () -> Void
    /// Angeheftete Einträge (Stecknadel gefüllt); nil-Schalter = keine Stecknadeln (Skizzenmodus)
    var pins: Set<String> = []
    var togglePin: ((String) -> Void)? = nil

    var body: some View {
        // Lange Listen scrollen, wenn sie nicht auf den Bildschirm passen.
        ViewThatFits(in: .vertical) {
            list
            ScrollView { list }
        }
        .frame(width: 264)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        .overlay(alignment: .top) {
            // Farbstreifen der Kategorie oben
            UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.panel, topTrailingRadius: Theme.Radius.panel, style: .continuous)
                .fill(category.fill)
                .frame(height: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        .hairlineBorder(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        .elevationShadow(.floating)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption2.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(category == .neutral ? Color.secondary : category.color)
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 4)
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if let heading = item.heading, index == 0 || items[index - 1].heading != heading {
                    // Zwischenüberschrift (ÄNDERN: KANTEN, FLÄCHEN, KÖRPER, SPEZIAL)
                    Text(heading)
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.top, index == 0 ? 0 : 6)
                }
                row(item)
            }
        }
        .padding(10)
    }

    private func row(_ item: ToolItem) -> some View {
        let pinned = item.pinID.map { pins.contains($0) } ?? false
        return HStack(spacing: 4) {
            Button {
                item.action()
                close()
            } label: {
                HStack(spacing: 12) {
                    itemIcon(item)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.subheadline.weight(.medium))
                        if let subtitle = item.subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if let shortcut = item.shortcut {
                        Text(shortcut)
                            .font(.caption.monospaced().weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(Theme.hairline, lineWidth: 1)
                            }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!item.isEnabled)
            .opacity(item.isEnabled ? 1 : 0.4)
            .hoverTip(item.shortcut.map { "\(item.title) (\($0))" } ?? item.title,
                      ToolTips.detail(for: item.title) ?? item.subtitle)
            .contextMenu {
                if let togglePin, let id = item.pinID {
                    Button(pinned ? "Von der Leiste lösen" : "An die Leiste heften",
                           systemImage: pinned ? "pin.slash" : "pin") {
                        togglePin(id)
                    }
                }
            }
            if let togglePin, let id = item.pinID {
                // Stecknadel: Befehl als Kachel in die Leiste heften (auch lange drücken)
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    togglePin(id)
                } label: {
                    Image(systemName: pinned ? "pin.fill" : "pin")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pinned ? category.fill : Color.secondary.opacity(0.6))
                        .rotationEffect(.degrees(45))
                        .frame(width: 32, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(pinned ? "Von der Leiste lösen" : "An die Leiste heften")
            }
        }
    }

    /// Symbol eines Eintrags: SF Symbol aktiv weiß auf Vollfarbe; SolidCraft-Bild aktiv auf hellem Grund mit Rahmen.
    @ViewBuilder private func itemIcon(_ item: ToolItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.label, style: .continuous)
        let idle: Color = category.color.opacity(category == .neutral ? 0.06 : 0.1)
        if ToolIcon.isCustom(item.systemImage) {
            ToolIcon(item.systemImage, size: 26)
                .frame(width: 36, height: 36)
                .background(item.isActive ? category.fill.opacity(0.22) : idle, in: shape)
                .overlay {
                    if item.isActive {
                        shape.strokeBorder(category.fill, lineWidth: 2)
                    }
                }
        } else {
            Image(systemName: item.systemImage)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 36, height: 36)
                .foregroundStyle(item.isActive ? Color.white : category.color)
                .background(item.isActive ? category.fill : idle, in: shape)
        }
    }
}

// MARK: - Werkzeugleiste oben (Build 84–86, Kai: Variante A „wie Fusion 360“)
//
// Statt der linken Leiste eine Kontextleiste oben unter der Titelleiste. Je Rubrik die wichtigsten Werkzeuge als
// Kacheln, darunter der Rubrikname mit ▾. Build 86: Antippen des Namens öffnet darunter ein Feld mit ALLEN Werkzeugen
// der Rubrik als Kacheln, nach Zwischenüberschriften (Kanten, Flächen … bzw. Linien, Rechtecke, Kreise …) –
// in jeder Rubrik gleich aufgebaut, ohne Ordner und Untermenüs.

/// Einstellung: Werkzeugleiste oben (Std. an) statt links
enum TopToolbarSetting {
    static let key = "toolbar.top"
    /// Höhe der Leiste (Build 93: größere Kacheln; Build 152: Namen zweizeilig statt „Versetzte Eb…“)
    static let height: CGFloat = 128
}

/// Ein Werkzeug im Rubrik-Feld
struct TopMenuItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    var category: ToolCategory = .neutral
    var isActive = false
    var isEnabled = true
    var detail: String?
    let action: () -> Void
}

/// Zwischenüberschrift mit ihren Werkzeugen
struct TopMenuSection: Identifiable {
    let title: String
    var items: [TopMenuItem]
    /// Build 209 (Kai): Abschnitt zum Aufklappen – zeigt zugeklappt nur eine Zeile (die vielen Generatoren)
    var collapsible = false
    var id: String { title }
}

/// Feld unter dem Rubriknamen: Kacheln in vier Spalten, je Abschnitt eine Überschrift.
struct TopMenuPanel: View {
    let title: String
    let color: Color
    let sections: [TopMenuSection]
    let close: () -> Void

    // Build 147 (Kai): lockerer – breitere Spalten, mehr Abstand, Namen zweizeilig statt abgeschnitten
    private static let cell: CGFloat = 100
    private static let gap: CGFloat = 12
    private let columns = Array(repeating: GridItem(.fixed(TopMenuPanel.cell), spacing: TopMenuPanel.gap), count: 4)
    /// Build 138 (Kai): Werkzeug unter dem Stift – voller Name groß oben im Feld (Kachelnamen sind oft abgeschnitten;
    /// die normalen Schilder erreichen das Popover nicht)
    @State private var hovered: TopMenuItem?
    /// Build 144 (Kai): Spalte „So geht's“ mit Animation rechts offen (bleibt beim nächsten Öffnen offen)
    @AppStorage("toolGuide.open") private var showsGuide = false
    /// Build 209 (Kai: „Ja“ zum Aufklappmenü): Abschnitt GENERATOREN auf- oder zugeklappt (bleibt so)
    @AppStorage("topMenu.generators.open") private var showsCollapsed = false

    private var guide: ToolGuide? { hovered.map(ToolGuides.guide(for:)) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            toolColumn
            // Build 146: Spalte bleibt stehen (feste Breite und Höhe), solange sie offen ist – sonst ändert sich die
            // Größe des Menüs beim Wechsel des Werkzeugs, die Kacheln rutschen unter dem Stift weg und alles flackert
            if showsGuide {
                Group {
                    if let hovered, let guide {
                        ToolGuidePanel(title: hovered.title, guide: guide) {
                            withAnimation(.snappy) { showsGuide = false }
                        }
                    } else {
                        Text("Stift über ein Werkzeug halten – hier läuft dann die Anleitung.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(20)
                            .frame(width: 290, height: ToolGuidePanel.height)
                            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .padding([.top, .trailing, .bottom], 14)
                .transition(.opacity)
            }
        }
        .animation(.snappy, value: showsGuide)
    }

    private var toolColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(color)
                HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(hovered?.title ?? "Stift über ein Symbol halten")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(hovered == nil ? Color.secondary.opacity(0.6) : Color.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = hovered.flatMap({ $0.detail ?? ToolTips.detail(for: $0.title) }) {
                        Text(detail)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                    // Build 144: Knopf „Anleitung“ – öffnet rechts die Animation zum Werkzeug
                    if guide != nil {
                        Button {
                            withAnimation(.snappy) { showsGuide.toggle() }
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: showsGuide ? "play.rectangle.fill" : "play.rectangle")
                                    .font(.system(size: 20, weight: .semibold))
                                Text("Anleitung")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 64, height: 50)
                            .background(Color.accentColor.opacity(showsGuide ? 0.16 : 0.08),
                                        in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showsGuide ? "Anleitung ausblenden" : "Anleitung als Animation zeigen")
                    }
                }
                // Feste Höhe: wechselnde Texte dürfen die Kacheln darunter nicht verschieben (Flackern)
                .frame(maxWidth: .infinity, minHeight: 84, maxHeight: 84, alignment: .topLeading)
                .padding(8)
                .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 6) {
                        if section.collapsible {
                            sectionToggle(section)
                        } else if !section.title.isEmpty {
                            Text(section.title.uppercased())
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(0.5)
                                .foregroundStyle(.secondary)
                        }
                        if !section.collapsible || showsCollapsed {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                            ForEach(section.items) { item in
                                Button {
                                    close()
                                    item.action()
                                } label: {
                                    RailTile(title: item.title, systemImage: item.icon, category: item.category,
                                             isActive: item.isActive, size: 46, labelBelow: true, labelWidth: 96,
                                             labelLines: 2)
                                }
                                .buttonStyle(.plain)
                                .disabled(!item.isEnabled)
                                .opacity(item.isEnabled ? 1 : 0.4)
                                .accessibilityLabel(item.title)
                                .onHover { inside in
                                    // Build 144: zuletzt berührtes Werkzeug bleibt stehen, damit der Stift den
                                    // Knopf „Anleitung“ erreicht
                                    if inside { hovered = item }
                                }
                            }
                        }
                        }
                    }
                    if section.id != sections.last?.id {
                        Divider()
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 4 * TopMenuPanel.cell + 3 * TopMenuPanel.gap + 28)
        .frame(maxHeight: 620)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Build 209: Kopfzeile eines aufklappbaren Abschnitts – Antippen zeigt bzw. verbirgt seine Kacheln
    private func sectionToggle(_ section: TopMenuSection) -> some View {
        Button {
            withAnimation(.snappy) { showsCollapsed.toggle() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(section.title.capitalized)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.primary)
                    Text("\(section.items.count) fertige Bauteile aus Maßen")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: showsCollapsed ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showsCollapsed ? "\(section.title.capitalized) einklappen" : "\(section.title.capitalized) aufklappen")
    }
}

extension ToolRail {
    /// Passt alles in die Breite, liegt die Leiste kompakt in der Mitte; sonst seitlich wischen.
    /// Build 95 (Kai): jede Rubrik in einem eigenen farbigen Feld; die Felder teilen sich die ganze Breite.
    /// Passt es nicht, lässt sich die Leiste seitlich wischen.
    var topToolbar: some View {
        ViewThatFits(in: .horizontal) {
            topToolbarRow
                .frame(maxWidth: .infinity)
            ScrollView(.horizontal, showsIndicators: false) {
                topToolbarRow
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .frame(height: TopToolbarSetting.height)
        .floatingSurface(in: RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
    }

    private var topToolbarRow: some View {
        HStack(alignment: .top, spacing: 6) {
            if sketch.isActive {
                sketchTopGroups
            } else {
                modelTopGroups
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .frame(height: TopToolbarSetting.height)
    }

    // MARK: Skizze

    @ViewBuilder private var sketchTopGroups: some View {
        let entries = sketchEntries
        let finish = entries.first { $0.id == "sketch.finish" }
        let select = entries.first { $0.id == "sketch.select" }
        HStack(alignment: .top, spacing: 2) {
            if let finish {
                Button(action: finish.action) {
                    VStack(spacing: 2) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(ToolCategory.finish.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Text("Fertig")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ToolCategory.finish.color)
                    }
                    .frame(minWidth: 48)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skizze fertig")
                .hoverTip("Skizze fertig", "Skizze beenden und zurück in die 3D-Ansicht")
            }
            if let select { topTile(select) }
        }
        .topField(.secondary)
        topDivider
        topSketchGroup("ERSTELLEN", .create, entries, tiles: 5)
        topDivider
        topSketchGroup("ÄNDERN", .modify, entries, tiles: 2)
        topDivider
        topSketchGroup("MUSTER", .sketchPattern, entries, tiles: 1)
        topDivider
        topConstraintGroup
        topDivider
        topSketchGroup("REFERENZ", .reference, entries, tiles: 1)
        topDivider
        topSketchGroup("PRÜFEN", .inspect, entries, tiles: 1)
    }

    /// Build 152 (Kai: „Spline benutze ich auch sehr oft“): Reihenfolge der Kacheln direkt in der Leiste – Spline
    /// gleich nach der Linie. Das aufgeklappte Menü behält seine Reihenfolge.
    private static let topSketchOrder = ["sketch.\(SketchTool.polyline.rawValue)", "sketch.spline", "sketch.rectangle",
                                         "sketch.circle", "sketch.arc", "sketch.polygon"]

    private func topSketchGroup(_ title: String, _ category: ToolCategory, _ all: [RailEntry], tiles: Int) -> some View {
        let entries = all.filter { $0.category == category && $0.grid == nil }
        var shown = Array(entries.prefix(tiles))
        if category == .create {
            let preferred = Self.topSketchOrder.compactMap { id in entries.first { $0.id == id } }
            let rest = entries.filter { entry in !preferred.contains { $0.id == entry.id } }
            shown = Array((preferred + rest).prefix(tiles))
        }
        return topGroupFrame(title: title, color: category.color, sections: sketchSections(entries)) {
            ForEach(shown) { entry in
                topTile(entry)
            }
        }
    }

    /// Einfache Werkzeuge in einen Abschnitt; Werkzeuge mit Varianten bekommen je einen eigenen (Rechtecke, Kreise …).
    private func sketchSections(_ entries: [RailEntry]) -> [TopMenuSection] {
        var plain = TopMenuSection(title: "", items: [])
        var sections: [TopMenuSection] = []
        for entry in entries {
            if let flyout = entry.flyout {
                sections.append(TopMenuSection(title: entry.title, items: flyout.map { item in
                    TopMenuItem(id: item.id, title: item.title, icon: item.systemImage, category: entry.category,
                                isActive: item.isActive, isEnabled: item.isEnabled, detail: item.subtitle,
                                action: item.action)
                }))
            } else {
                plain.items.append(TopMenuItem(id: entry.id, title: entry.label ?? entry.title, icon: entry.systemImage,
                                               category: entry.category, isActive: entry.isActive,
                                               isEnabled: entry.isEnabled,
                                               detail: ToolTips.detail(for: entry.title) ?? entry.subtitle,
                                               action: entry.action))
            }
        }
        if !plain.items.isEmpty {
            if sections.isEmpty { return [plain] }
            plain = TopMenuSection(title: "Werkzeuge", items: plain.items)
            sections.insert(plain, at: 0)
        }
        return sections
    }

    /// Bemaßen und Bedingungen als Symbole direkt in der Leiste (wie Fusion), alle im Feld.
    private var topConstraintGroup: some View {
        let cells = constraintCells
        let color = ToolCategory.constrain.color
        let sections = [
            TopMenuSection(title: "Bemaßen", items: [
                TopMenuItem(id: "dim", title: "Bemaßen", icon: ConstraintKind.dimension.systemImage, category: .constrain,
                            detail: ConstraintKind.dimension.selectionHint) { startDimension() },
                TopMenuItem(id: "detach", title: "Trennen", icon: "link.badge.plus", category: .constrain,
                            isActive: sketch.pendingAction == .detach) { sketch.start(.detach) },
            ]),
            TopMenuSection(title: "Bedingungen", items: cells.map { cell in
                TopMenuItem(id: cell.id, title: cell.title, icon: cell.icon, category: .constrain,
                            isActive: cell.isPending, detail: cell.detail, action: cell.action)
            }),
            TopMenuSection(title: "Anzeige", items: [
                TopMenuItem(id: "showBadges", title: "Bedingungen zeigen", icon: "eye", category: .constrain,
                            isActive: sketch.showsConstraintBadges) { sketch.showsConstraintBadges.toggle() },
                TopMenuItem(id: "showDims", title: "Maße zeigen", icon: "ruler", category: .constrain,
                            isActive: sketch.showsDimensions) { sketch.showsDimensions.toggle() },
            ]),
        ]
        return topGroupFrame(title: "BEDINGUNGEN", color: color, sections: sections) {
            topDimensionTile
            ForEach(Array(cells.prefix(1))) { cell in
                Button(action: cell.action) {
                    VStack(spacing: 2) {
                        ToolIcon(cell.icon, size: 22)
                            .font(.system(size: 17))
                            .foregroundStyle(cell.isApplicable || cell.isPending ? color : Color.primary)
                            .frame(width: 46, height: 46)
                            .background {
                                if cell.isPending {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(color.opacity(0.15))
                                }
                            }
                        Text(cell.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.75))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: 76)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(cell.title)
                .hoverTip(cell.title, cell.detail)
            }
        }
    }

    private var topDimensionTile: some View {
        Button {
            startDimension()
        } label: {
            RailTile(title: "Bemaßen", systemImage: ConstraintKind.dimension.systemImage,
                     category: .constrain, size: 46, labelBelow: true, labelWidth: 80, labelLines: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Bemaßen")
        .hoverTip("Bemaßen", ConstraintKind.dimension.selectionHint)
    }

    private func startDimension() {
        if sketch.pendingAction != nil { sketch.cancelPending() }
        sketch.tool = .select
        sketch.notice = ConstraintKind.dimension.selectionHint
    }

    /// Kachel. Build 92 (Kai): Werkzeuge mit Varianten (Rechtecke, Kreise, Bögen …) sind Oberkategorien –
    /// Antippen öffnet die Varianten darunter.
    @ViewBuilder private func topTile(_ entry: RailEntry) -> some View {
        let label = RailTile(title: entry.label ?? entry.title, systemImage: entry.systemImage, category: entry.category,
                             isActive: entry.isActive, size: 46, hasVariants: entry.flyout != nil,
                             labelBelow: true, labelWidth: 80, labelLines: 2)
        if let flyout = entry.flyout, entry.id == "sketch.select" {
            // Auswählen: Antippen wählt sofort, lange drücken Rechteck/Lasso
            Menu {
                ForEach(flyout) { item in
                    Button(action: item.action) { ToolLabel(item.title, icon: item.systemImage) }
                }
            } label: {
                label
            } primaryAction: {
                if let primary = entry.primary { primary() } else { entry.action() }
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel(entry.title)
        } else if let flyout = entry.flyout {
            Menu {
                Section(entry.title) {
                    ForEach(flyout) { item in
                        Button(action: item.action) {
                            ToolLabel(item.subtitle.map { "\(item.title) · \($0)" } ?? item.title, icon: item.systemImage)
                        }
                        .disabled(!item.isEnabled)
                    }
                }
            } label: {
                label
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .disabled(!entry.isEnabled)
            .opacity(entry.isEnabled ? 1 : 0.45)
            .accessibilityLabel(entry.title)
            .hoverTip(entry.title, entry.subtitle)
        } else {
            Button(action: entry.action) { label }
                .buttonStyle(.plain)
                .disabled(!entry.isEnabled)
                .opacity(entry.isEnabled ? 1 : 0.45)
                .accessibilityLabel(entry.title)
                .hoverTip(entry.title, ToolTips.detail(for: entry.title) ?? entry.subtitle)
        }
    }

    // MARK: 3D

    private static let topModelGroups: [(ToolGroup?, String, Int)] = [
        // Build 155 (Kai): ÄNDERN zeigt nur noch Abrunden als Kachel (Fase im Menü) – mit den drei START-Kacheln
        // passte die letzte Rubrik sonst nicht mehr in die Zeile (13-Zoll-iPad quer)
        (.sketch, "START", 3), (.create, "ERSTELLEN", 2), (.modify, "ÄNDERN", 1), (.arrange, "ANORDNEN", 1),
        (.construct, "KONSTR.", 1), (.inspect, "PRÜFEN", 1), (nil, "NETZ", 1),
        (.sheetMetal, "BLECH", 1), (.insert, "EINFÜGEN", 1), (.visualize, "ANSICHT", 1),
    ]

    @ViewBuilder private var modelTopGroups: some View {
        if hasSelection, workspace.command == nil {
            let actions = ModelRibbon.contextCommands(workspace)
            let items = commandSections(actions, category: .neutral) + [TopMenuSection(title: "Auswahl", items: [
                TopMenuItem(id: "deselect", title: "Alle abwählen", icon: "xmark.circle") { model.resetSelection() },
            ])]
            topGroupFrame(title: "AUSWAHL", color: .accentColor, sections: items) {
                ForEach(Array(actions.prefix(3))) { command in
                    topCommandTile(command, category: .neutral)
                }
            }
            topDivider
        }
        ForEach(Array(Self.topModelGroups.enumerated()), id: \.offset) { index, item in
            if index > 0 { topDivider }
            let commands = item.0.map { ribbonCommands($0) } ?? meshCommands
            let category = item.0?.category ?? .inspect
            let tiles = ModelRibbon.tiles(commands, pins: pins, usage: usage, limit: item.2)
            topGroupFrame(title: item.1, color: category.color, sections: commandSections(commands, category: category)) {
                ForEach(tiles) { command in
                    topCommandTile(command, category: category)
                }
            }
        }
    }

    /// Befehle nach Zwischenüberschrift (KANTEN, FLÄCHEN …) als Abschnitte.
    private func commandSections(_ commands: [RibbonCommand], category: ToolCategory) -> [TopMenuSection] {
        var sections: [TopMenuSection] = []
        for command in commands {
            let title = command.heading ?? ""
            let item = TopMenuItem(id: command.id, title: command.title, icon: command.icon, category: category,
                                   isActive: command.isActive, isEnabled: command.isEnabled,
                                   detail: ToolTips.detail(for: command.title) ?? command.subtitle) {
                var next = usage
                next.record(command.id)
                usageText = next.text
                openGroup = nil
                command.run()
            }
            if let index = sections.firstIndex(where: { $0.title == title }) {
                sections[index].items.append(item)
            } else {
                // Build 209: die Generatoren liegen im Menü hinter einer Zeile zum Aufklappen
                sections.append(TopMenuSection(title: title, items: [item], collapsible: title == "GENERATOREN"))
            }
        }
        // Befehle ohne Überschrift als „Weitere“, wenn es sonst Abschnitte gibt
        if sections.count > 1, let index = sections.firstIndex(where: { $0.title.isEmpty }) {
            sections[index] = TopMenuSection(title: "Weitere", items: sections[index].items)
        }
        return sections
    }

    /// Rubrik „Netz“: alles für STL/3MF (Import, Netz bearbeiten, Rundung/Loch, Druckprüfung).
    private var meshCommands: [RibbonCommand] {
        let insert = ribbonCommands(.insert)
        let inspect = ribbonCommands(.inspect)
        var list: [RibbonCommand] = []
        if var sculpt = insert.first(where: { $0.title == "Netz bearbeiten" }) {
            sculpt.heading = "NETZ"
            sculpt.featured = true
            list.append(sculpt)
        }
        let ws = workspace
        list.append(RibbonCommand(id: "mesh.round", title: "Rundung/Loch", subtitle: "Streifen → echte Fläche",
                                  icon: "circle.dashed", heading: "NETZ") {
            ws.startCommand(.meshSculpt)
            ws.sculpt.mode = .recognize
        })
        if var stl = insert.first(where: { $0.id == "insert.mesh" }) {
            stl.heading = "DATEI"
            stl.featured = false
            list.append(stl)
        }
        if var check = inspect.first(where: { $0.title == "Druckprüfung" }) {
            check.heading = "3D-DRUCK"
            list.append(check)
        }
        return list
    }

    private func topCommandTile(_ command: RibbonCommand, category: ToolCategory) -> some View {
        Button {
            var next = usage
            next.record(command.id)
            usageText = next.text
            openGroup = nil
            command.run()
        } label: {
            RailTile(title: command.title, systemImage: command.icon, category: category,
                     isActive: command.isActive, size: 46, labelBelow: true, labelWidth: 80, labelLines: 2)
        }
        .buttonStyle(.plain)
        .disabled(!command.isEnabled)
        .opacity(command.isEnabled ? 1 : 0.45)
        .accessibilityLabel(command.title)
        .hoverTip(command.shortcut.map { "\(command.title) (\($0))" } ?? command.title,
                  ToolTips.detail(for: command.title) ?? command.subtitle)
    }

    // MARK: Rahmen einer Rubrik

    /// Früher Trennstrich, seit Build 95 trennen die farbigen Felder
    private var topDivider: some View {
        Color.clear.frame(width: 0, height: 0)
    }

    private func topGroupFrame<Tiles: View>(title: String, color: Color, sections: [TopMenuSection],
                                            @ViewBuilder tiles: () -> Tiles) -> some View {
        let isOpen = Binding(get: { openTopMenu == title },
                             set: { if !$0, openTopMenu == title { openTopMenu = nil } })
        return VStack(spacing: 1) {
            HStack(alignment: .top, spacing: 2) { tiles() }
                .frame(maxHeight: .infinity, alignment: .top)
            Button {
                openTopMenu = openTopMenu == title ? nil : title
            } label: {
                HStack(spacing: 3) {
                    Text(title)
                        .font(.system(size: 12, weight: .bold))
                        .tracking(0.5)
                        // Build 210: lange Namen (ANORDNEN, EINFÜGEN) nicht mehr umbrechen, sondern leicht verkleinern
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Image(systemName: openTopMenu == title ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .frame(minHeight: 16)
                .background {
                    if openTopMenu == title {
                        Capsule().fill(color.opacity(0.14))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title) – alle Werkzeuge")
            .popover(isPresented: isOpen, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                TopMenuPanel(title: title, color: color, sections: sections) { openTopMenu = nil }
                    .presentationCompactAdaptation(.popover)
            }
        }
        .topField(color)
    }
}

private extension View {
    /// Build 95: Feld einer Rubrik – leicht getönt in der Rubrikfarbe mit feinem Rand, wächst mit der Breite.
    func topField(_ color: Color) -> some View {
        padding(.horizontal, 6)
            .padding(.top, 5)
            .padding(.bottom, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.opacity(0.09))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(color.opacity(0.3), lineWidth: 1)
            }
    }
}
