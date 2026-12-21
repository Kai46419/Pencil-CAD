import Combine
import PhotosUI
import QuickLook
import SwiftUI
import Security
import simd
import UIKit
import UniformTypeIdentifiers

/// Arbeitsbereich eines Projekts: Viewport mit schwebenden Leisten (Aufbau wie bei Shapr3D).
struct WorkspaceView: View {
    @ObservedObject var workspace: Workspace
    let close: () -> Void

    var body: some View {
        WorkspaceContent(workspace: workspace, model: workspace.model, sketch: workspace.sketch, close: close)
            // Anthrazit nach SolidCraft im ganzen Arbeitsbereich (Skizze und 3D), „Helles Design“ schaltet zurück
            .appTheme()
    }
}

private struct WorkspaceContent: View {
    @EnvironmentObject private var projects: ProjectStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore
    @ObservedObject var sketch: SketchController
    let close: () -> Void

    @State private var openGroup: ToolGroup?
    @State private var panel: SidePanel?
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var exportFile: ExportFile?
    @State private var exportType: UTType = .stl
    @State private var exportName: String?
    @State private var isExporting = false
    @State private var isImporting = false
    /// STL/3MF gelesen, Import-Fenster offen (MeshImportSheet.swift, Build 69)
    @State private var meshImportFile: MeshImportFile?
    /// Dateiimporter für „Bild aus Dateien“ (Bilder, PDF) statt STEP/STL/3MF/SVG/DXF – ein gemeinsamer Importer,
    /// weil SwiftUI mehrere fileImporter an derselben Ansicht nicht zuverlässig zeigt
    @State private var importsImages = false
    @State private var isClearConfirmationShown = false
    /// Erklärung zur Auswahl eingeklappt (bleibt gespeichert)
    @State private var screenshot: Screenshot?
    @State private var photoItem: PhotosPickerItem?
    /// AR Quick Look: USDZ-Datei, die gerade gezeigt wird
    @State private var arPreview: URL?
    /// Zeitleiste des Verlaufs: automatisch, ein- oder ausgeblendet (TimelineBar.swift)
    /// Build 137: Skizzenfenster rechts eingeklappt
    @AppStorage("sketch.paletteCollapsed") private var sketchPaletteCollapsed = false
    @AppStorage(TimelineVisibility.storageKey) private var timelineVisibility = TimelineVisibility.automatic.rawValue
    @AppStorage(FilletWindowLayout.storageKey) private var filletFloatingWindow = true
    /// Build 84 (Kai, Variante A): Werkzeuge oben wie Fusion 360; aus = alte linke Leiste
    @AppStorage(TopToolbarSetting.key) private var toolbarOnTop = true
    /// S5 (Build 41): Fenstermodus nur bei regulärer Breite – Size Class und gemessene Größe des Arbeitsbereichs
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var workspaceSize: CGSize = .zero
    /// Wie weit die Bildschirmtastatur die Leisten von unten verdeckt (über dem unteren sicheren Rand). Eigener Wert
    /// statt SwiftUI-Tastaturausweichen: Nach einem App-Wechsel mit offener Tastatur blieb der Tastaturbereich
    /// sonst stehen – Verlaufsleiste mitten im Bild, rechtes Fenster abgeschnitten (Kai).
    @State private var keyboardLift: CGFloat = 0

    /// Fenstermodus für Rundung/Fase erlaubt (sonst automatisch Panel)
    private var floatingWindowAllowed: Bool {
        FilletWindowLayout.allowed(sizeClass: horizontalSizeClass, width: workspaceSize.width)
    }

    /// Querformat: erst dann gilt die 380-pt-Grenze des Fensters
    private var isLandscape: Bool {
        workspaceSize.width > workspaceSize.height
    }

    /// S6: Höhe, die dem Mittelteil des rechten Fensters bleibt, solange die Tastatur Platz nimmt (oben 76 pt,
    /// unten 84 pt Abstand, etwa 230 pt für Kopf, Fuß und Haken/Kreuz). nil = keine Tastatur.
    private var panelHeightLimit: CGFloat? {
        guard keyboardLift > 0, workspaceSize.height > 0 else { return nil }
        return workspaceSize.height - keyboardLift - 76 - 84 - 230
    }

    /// Build 128: Höhe der Bedingungsspalte – bis über „Fertig“ unten, darüber scrollt sie
    private var constraintRailHeight: CGFloat {
        let top: CGFloat = toolbarOnTop ? TopToolbarSetting.height + 28 + Theme.barHeight : 80
        let available = workspaceSize.height - top - 84 - 16 - keyboardLift
        return max(220, available)
    }

    private var projectName: String {
        projects.project(workspace.project.id)?.name ?? workspace.project.name
    }

    var body: some View {
        ZStack {
            Viewport(workspace: workspace, model: model, sketch: sketch)
                .overlay {
                    // Heller Schimmer nur im hellen Design; Anthrazit ohne Verlauf (SolidCraft: oben = unten)
                    if colorScheme != .dark {
                        LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0), Color.black.opacity(0.025)],
                                       startPoint: .top, endPoint: .bottom)
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    if let location = workspace.quickToolsLocation {
                        QuickToolsPalette(workspace: workspace, sketch: sketch, location: location)
                    }
                }
                .animation(.spring(duration: 0.2), value: workspace.quickToolsLocation)
                // Blech › Flachmuster: 2D-Ansicht über dem Ansichtsfenster (App/Sheet/FlatPatternView.swift)
                .overlay { SheetFlatOverlay(workspace: workspace) }
                .ignoresSafeArea()
            // Leisten innerhalb des sicheren Bereichs; die leere Fläche lässt Berührungen zum Viewport durch.
            Color.clear
                .allowsHitTesting(false)
                .overlay(alignment: .top) { topArea }
                .overlay(alignment: .topLeading) {
                    if !toolbarOnTop {
                        ToolRail(workspace: workspace, model: model, sketch: sketch, openGroup: $openGroup) {
                            importsImages = false
                            isImporting = true
                        }
                        .padding(.leading, 16)
                        .padding(.top, 76)
                    }
                }
                // Browser „Ebenen“ wie in Fusion 360: Reiter oben links, das Fenster liegt über der Werkzeugleiste
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 10) {
                        layersTab
                        if workspace.showsLayers {
                            LayersPanel(workspace: workspace, model: model, projectName: projectName,
                                        export: exportBodies) {
                                workspace.showsLayers = false
                            }
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                        }
                        // Build 189: Info-Fenster des Verschlussgenerators (wofür Verschluss und Gewinde gut sind,
                        // Wand, Inhalt, Material); bei seitlicher Werkzeugleiste rechts neben ihr
                        if let command = workspace.command, command.id == .closure {
                            ClosureInfoCard(cmd: command)
                                .padding(.leading, toolbarOnTop ? 0 : 84)
                                .transition(.opacity)
                        }
                        // Build 191: dasselbe für die weiteren Generatoren (GeneratorSupport.swift)
                        if let command = workspace.command, command.id.isGenerator {
                            GeneratorInfoCard(cmd: command)
                                .padding(.leading, toolbarOnTop ? 0 : 84)
                                .transition(.opacity)
                        }
                    }
                    .padding(.leading, 16)
                    // Build 93: unter der Werkzeugleiste, auf Höhe der Titelleiste
                    .padding(.top, toolbarOnTop ? TopToolbarSetting.height + 14 : 12)
                    .animation(Theme.spring, value: workspace.showsLayers)
                }
                .overlay(alignment: .top) {
                    // Build 128 (nach Shapr3D): schräg auf die Skizze geschaut – großer Knopf zum Geradestellen
                    if sketch.isActive, !sketch.isChoosingPlane, workspace.sketchViewTilted {
                        Button {
                            // Build 149: schwenkt animiert zurück und beendet die 3D-Ansicht der Skizze
                            workspace.setSketch3D(false)
                        } label: {
                            Label("Normal zu Skizze", systemImage: "arrow.down.to.line")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(Color.black.opacity(0.85), in: Capsule())
                        }
                        .buttonStyle(.pressable)
                        .padding(.top, (toolbarOnTop ? TopToolbarSetting.height + 14 : 12) + Theme.barHeight + 62)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .overlay(alignment: .bottom) {
                    // Build 128: Anzahl und Gesamtmaß der Auswahl (nach Shapr3D)
                    // Build 182: darüber der Knopf „Freiform weiterformen“, wenn eine Freiform gewählt ist
                    VStack(spacing: 8) {
                        FormEditPill(workspace: workspace, model: model)
                        SelectionInfoBar(model: model, sketch: sketch)
                            .allowsHitTesting(false)
                    }
                    .padding(.bottom, 98)
                }
                .overlay(alignment: .topTrailing) {
                    HStack(alignment: .top, spacing: 12) {
                        switch panel {
                        case .history:
                            HistoryPanel(model: model) { panel = nil }
                        case .properties:
                            PropertiesPanel(workspace: workspace, model: model) { panel = nil }
                        case nil:
                            EmptyView()
                        }
                        // Ein schlankes Fenster rechts (Kai): oben Ansichtswürfel, Fang „U“ und Ansichtsknöpfe, darunter
                        // die Eigenschaften von Werkzeug bzw. Auswahl (SketchPalette) oder des offenen Modellbefehls
                        // (FeaturePanel); unten bleibt Platz für Hinweise und Rückgängig. Ohne beides die Säule RightRail.
                        if sketch.isActive {
                            // Build 128 (Kai, nach Shapr3D): Bedingungen als immer sichtbare Spalte rechts daneben
                            HStack(alignment: .top, spacing: 8) {
                                // Build 137 (Kai): Skizzenfenster einklappbar, dann bleibt nur ein runder Knopf
                                if sketchPaletteCollapsed {
                                    Button {
                                        withAnimation(.snappy) { sketchPaletteCollapsed = false }
                                    } label: {
                                        Image(systemName: "sidebar.trailing")
                                            .font(.title3)
                                            .frame(width: 48, height: 48)
                                    }
                                    .buttonStyle(.plain)
                                    .background(.regularMaterial, in: Circle())
                                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                                    .accessibilityLabel("Skizzenfenster öffnen")
                                    .hoverTip("Skizzenfenster öffnen", "Werkzeug-Optionen, Fang und Ansicht wieder einblenden")
                                } else {
                                    SketchPalette(workspace: workspace, model: model, sketch: sketch, panel: $panel,
                                                  screenshot: takeScreenshot)
                                        .overlay(alignment: .topLeading) {
                                            Button {
                                                withAnimation(.snappy) { sketchPaletteCollapsed = true }
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.footnote.weight(.semibold))
                                                    .foregroundStyle(.secondary)
                                                    .frame(width: 30, height: 30)
                                                    .background(Color.secondary.opacity(0.12), in: Circle())
                                                    .frame(width: 44, height: 44)
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .padding(4)
                                            .accessibilityLabel("Skizzenfenster schließen")
                                            .hoverTip("Fenster schließen", "Mehr Platz zum Zeichnen; oben rechts wieder öffnen")
                                        }
                                }
                                SketchConstraintRail(sketch: sketch, maxHeight: constraintRailHeight)
                            }
                                .padding(.bottom, 84)
                                .transition(.opacity.combined(with: .move(edge: .trailing)))
                        } else if let command = workspace.command {
                            FeaturePanel(workspace: workspace, model: model, command: command, panel: $panel,
                                         screenshot: takeScreenshot, allowsFloatingWindow: floatingWindowAllowed,
                                         isLandscape: isLandscape, heightLimit: panelHeightLimit)
                                .id(ObjectIdentifier(command))
                                .padding(.bottom, 84)
                                .transition(.opacity.combined(with: .move(edge: .trailing)))
                            if FilletWindowLayout.applies(to: command.id) && filletFloatingWindow && floatingWindowAllowed {
                                RightRail(workspace: workspace, sketch: sketch, panel: $panel, screenshot: takeScreenshot)
                            }
                        } else {
                            // Körper gewählt: Schnellwahl „Oberfläche“ links neben der Leiste (SurfaceQuickPalette.swift);
                            // bei offenem Eigenschaften-Fenster steht sie dort
                            if model.selectedBodies.count == 1,
                               let index = model.selectedBodies.first,
                               model.bodies.indices.contains(index), model.bodies[index].effectiveStandardPart != nil,
                               workspace.tool == .select || workspace.tool == .move {
                                if workspace.showsPartSurface {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Button("‹ Normteil") { workspace.showsPartSurface = false }
                                            .buttonStyle(.bordered)
                                        BodySurfacePalette(model: model)
                                    }
                                } else {
                                    StandardPartPalette(workspace: workspace, model: model, index: index)
                                }
                            } else if panel == nil, workspace.tool == .select, !model.selectedEdges.isEmpty {
                                // Build 81: gewählte Kante → Abrunden/Fase rechts (EdgeSelectionPanel.swift)
                                EdgeSelectionPanel(model: model)
                                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                            } else if panel == nil, workspace.tool == .select, workspace.showsSurfacePalette {
                                // Build 81 (Kai): Oberfläche nur noch über den Knopf in der rechten Leiste
                                BodySurfacePalette(model: model)
                                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                            } else if panel == nil, workspace.tool == .select, model.selectedBodies.count == 1,
                                      let index = model.selectedBodies.first, model.bodies.indices.contains(index) {
                                // Build 109 (Kai): Körper gewählt → Infofenster kommt immer wieder (BodyInfoPanel.swift)
                                BodyInfoPanel(workspace: workspace, model: model, index: index) { panel = .properties }
                                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                            }
                            RightRail(workspace: workspace, sketch: sketch, panel: $panel, screenshot: takeScreenshot)
                        }
                    }
                    .padding(.trailing, 16)
                    .padding(.top, toolbarOnTop ? TopToolbarSetting.height + 14 + Theme.barHeight + 14 : 76)
                    .animation(Theme.spring, value: sketch.isActive)
                    .animation(Theme.spring, value: workspace.command == nil)
                }
                .overlay(alignment: .bottom) { bottomArea }
                .overlay(alignment: .bottomLeading) { undoRedo }
                // Tastatur selbst verfolgen (keyboardLift); das SwiftUI-Ausweichen ist aus
                .padding(.bottom, keyboardLift)
                .ignoresSafeArea(.keyboard)
        }
        // Auch der Rahmen selbst schrumpft nicht mit der Tastatur (sonst wirkt das Ausweichen von außen weiter)
        .ignoresSafeArea(.keyboard)
        // S5: Größe des Arbeitsbereichs (Split View, Slide Over, Drehen) für den Fenstermodus messen
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { workspaceSize = proxy.size }
                    .onChange(of: proxy.size) { _, size in workspaceSize = size }
            }
        }
        .hoverTipLayer()
        // Build 83 (Kai): Oberfläche nur auf Knopfdruck – bei neuer Auswahl wieder zu
        .onChange(of: model.selectedBody) { _, _ in workspace.showsSurfacePalette = false }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            updateKeyboardLift(note)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { note in
            setKeyboardLift(0, note: note)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            dismissKeyboard()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            setKeyboardLift(0, note: nil)
        }
        .onChange(of: workspace.tool) { openGroup = nil }
        .onChange(of: model.selectionRevision) {
            openGroup = nil
            let hasSelection = model.selection != nil || !model.selectedEdges.isEmpty || !model.selectedBodies.isEmpty
                || !model.selectedRegions.isEmpty
            if !hasSelection { workspace.showsAllTools = false }
        }
        .onChange(of: model.variables) {
            // Offene Skizze: Maße mit Variablen gleich nachziehen
            if sketch.isActive { sketch.reevaluateExpressions(model.variableValues) }
        }
        .photosPicker(isPresented: $workspace.isPickingImage, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await insertImage(item) }
        }
        .onChange(of: workspace.isImportingImageFile) { _, requested in
            guard requested else { return }
            workspace.isImportingImageFile = false
            importsImages = true
            isImporting = true
        }
        .fullScreenCover(isPresented: $workspace.showsFontSites) {
            FontSitesView(close: { workspace.showsFontSites = false })
                .appTheme()
        }
        .fullScreenCover(isPresented: $workspace.showsPartCatalog) {
            PartCatalogView(model: model) { workspace.showsPartCatalog = false }
        }
        .fullScreenCover(isPresented: $workspace.isTakingPhoto) {
            CameraCaptureView { image in
                workspace.isTakingPhoto = false
                if let image { insertImage(image) }
            }
        }
        // Build 61 (Kai): offene Skizze nach jeder Änderung sichern – ein App-Update beendet die App sofort
        .onReceive(sketch.$entities.combineLatest(sketch.$constraints)
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)) { _ in
            workspace.saveSketchDraft()
        }
        .onAppear { workspace.restoreSketchDraft() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                workspace.saveSketchDraft()
                // Tastatur vor dem Wechsel schließen: kommt die App zurück, steht kein Versatz mehr
                dismissKeyboard()
                workspace.saveThumbnail()
            } else {
                setKeyboardLift(0, note: nil)
                // Mehrere Fenster (iPad) teilen sich LengthUnit.current: das aktive Projekt bestimmt die Einheit
                workspace.activateLengthUnit()
            }
        }
        .alert("Projekt umbenennen", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Abbrechen", role: .cancel) {}
            Button("Umbenennen") { projects.rename(workspace.project.id, to: newName) }
        }
        .confirmationDialog(sketch.isActive ? "Skizze leeren?" : "Alle Körper und Skizzen löschen?",
                            isPresented: $isClearConfirmationShown, titleVisibility: .visible) {
            if sketch.isActive {
                Button("Skizze leeren", role: .destructive, action: sketch.clearAll)
            } else {
                Button("Alles löschen", role: .destructive, action: model.clear)
            }
        } message: {
            Text(sketch.isActive ? "Alle Elemente der offenen Skizze werden entfernt. Rückgängig holt sie zurück."
                                 : "Körper, Skizzen, Konstruktion und Bilder werden entfernt. Rückgängig holt sie zurück.")
        }
        .fileExporter(isPresented: $isExporting, document: exportFile, contentType: exportType,
                      defaultFilename: exportName ?? projectName) { _ in }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: importTypes) { result in
            guard case .success(let url) = result else { return }
            if ImageFileLoader.isImageFile(url) {
                // Bild aus Dateien: wie aus Fotos einfügen, danach kalibrieren
                guard let image = ImageFileLoader.image(from: url) else {
                    model.message = "Bild konnte nicht geladen werden."
                    return
                }
                insertImage(image)
            } else if ["svg", "dxf"].contains(url.pathExtension.lowercased()) {
                workspace.importVectorFile(url)
            } else if MeshFileReader.extensions.contains(url.pathExtension.lowercased()) {
                // STL/3MF: erst das Import-Fenster (Einheit, Ausrichtung, Detail), Umwandeln läuft im Hintergrund
                if let file = MeshImportFile(url: url) {
                    meshImportFile = file
                } else {
                    model.message = "Datei konnte nicht gelesen werden."
                }
            } else {
                model.importSTEP(from: url)
                workspace.send(.fitAll)
            }
        }
        .onChange(of: workspace.pendingExport?.id) {
            guard let pending = workspace.pendingExport else { return }
            workspace.pendingExport = nil
            export(pending.data, as: pending.type, name: pending.name)
        }
        .quickLookPreview($arPreview)
        .sheet(isPresented: $workspace.showsCommandSearch) { CommandSearchSheet(workspace: workspace) }
        .sheet(item: $meshImportFile) { file in
            MeshImportSheet(file: file) { options in
                model.importMesh(file, options: options) { workspace.send(.fitAll) }
            }
        }
        .sheet(item: $screenshot) { ScreenshotSheet(screenshot: $0) }
        .sheet(isPresented: $workspace.showsVariables) { VariablesSheet(model: model) }
        .sheet(isPresented: $workspace.showsDrawing) {
            // Build 87: Zeichnung im großen Fenster (iPadOS 18: Seitengröße), damit Blatt und Optionen Platz haben
            DrawingSheet(model: model, projectName: projectName)
                .largeSheetSizing()
        }
        .sheet(isPresented: $workspace.showsAssemblyDrawing) {
            AssemblyDrawingSheet(model: model, projectName: projectName)
                .largeSheetSizing()
        }
        .sheet(isPresented: $workspace.showsProjectPicker) {
            ProjectPickerSheet(current: workspace.project.id) { project in
                model.insertProject(from: project.folder, name: project.name)
                workspace.send(.fitAll)
            }
        }
        .sheet(item: $workspace.helpTopic) { HelpSheet(topic: $0) }
        .environment(\.variableValues, model.variableValues)
        .sheet(isPresented: Binding(get: { sketch.pendingTextAnchor != nil },
                                    set: { if !$0 { sketch.pendingTextAnchor = nil } })) {
            TextEntrySheet(sketch: sketch)
        }
    }

    // MARK: Oben

    /// Reiter „Ebenen“ (Browser) oben links.
    private var layersTab: some View {
        Button {
            workspace.showsLayers.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.3.layers.3d")
                Text("Ebenen")
                    .font(Theme.barFont)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(workspace.showsLayers ? 180 : 0))
            }
            .foregroundStyle(workspace.showsLayers ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .frame(height: Theme.barHeight)
            .floatingSurface(workspace.showsLayers ? Color.accentColor : Theme.surface, in: Capsule(), elevation: .floating)
            .animation(Theme.snappy, value: workspace.showsLayers)
        }
        .buttonStyle(.pressable)
        .hoverTip("Ebenen")
    }

    private var topArea: some View {
        VStack(spacing: 10) {
            if toolbarOnTop {
                // Build 93 (Kai): Werkzeugleiste ganz oben, fest und über die ganze Breite; Titelleiste darunter
                ToolRail(workspace: workspace, model: model, sketch: sketch, openGroup: $openGroup, onTop: true) {
                    importsImages = false
                    isImporting = true
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
            }
            titleBar
            if let hint = workspace.hint {
                Text(hint)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .floatingSurface(.regularMaterial, in: Capsule())
                    .transition(.opacity)
            }
        }
        .padding(.top, toolbarOnTop ? 4 : 12)
        .animation(Theme.snappy, value: workspace.hint)
    }

    /// Schwebende Titelleiste: Startseite, Projektname, Menü.
    private var titleBar: some View {
        HStack(spacing: 4) {
            Button(action: close) {
                Image(systemName: "house")
                    .frame(width: 44, height: Theme.barHeight)
            }
            .accessibilityLabel("Startseite")
            Divider()
                .frame(height: 20)
            Button {
                newName = projectName
                isRenaming = true
            } label: {
                HStack(spacing: 6) {
                    Text(projectName)
                        .font(Theme.barFont)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(height: Theme.barHeight)
            }
            Menu {
                ForEach(HelpTopic.allCases) { topic in
                    Button(topic.rawValue, systemImage: topic.systemImage) { workspace.helpTopic = topic }
                }
                Divider()
                Toggle(isOn: $toolbarOnTop) {
                    Label("Werkzeugleiste oben", systemImage: "menubar.rectangle")
                }
            } label: {
                HStack(spacing: 4) {
                    Text("Hilfe")
                        .font(.callout)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .frame(height: Theme.barHeight)
            }
            .accessibilityLabel("Hilfe")
            .hoverTip("Hilfe")
            Divider()
                .frame(height: 20)
            Button {
                workspace.showsCommandSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .frame(width: 44, height: Theme.barHeight)
            }
            .keyboardShortcut("k", modifiers: .command)
            .accessibilityLabel("Befehl suchen")
            .hoverTip("Befehl suchen", "Jedes Werkzeug per Name finden. Mit Tastatur: ⌘K, Eingabe startet den ersten Treffer.")
            Divider()
                .frame(height: 20)
            Button {
                workspace.showsAI = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                    Text("KI")
                        .font(.callout.weight(.semibold))
                }
                .foregroundStyle(Color.purple)
                .padding(.horizontal, 8)
                .frame(height: Theme.barHeight)
            }
            .accessibilityLabel("KI-Assistent")
            .hoverTip("KI-Assistent", "Per Text oder Foto einer Skizze konstruieren; Claude misst nach jedem Schritt nach.")
            Divider()
                .frame(height: 20)
            Menu {
                Button("Importieren (STEP, STL, 3MF, SVG, DXF) …", systemImage: "square.and.arrow.down") {
                    importsImages = false
                    isImporting = true
                }
                // Build 82 (Kai): Export nimmt die GEWÄHLTEN Körper; ohne Auswahl alle SICHTBAREN. Vorher gingen immer
                // alle Körper raus, auch ausgeblendete (z. B. die Original-STL) – die Datei sah dann ganz anders aus.
                let chosen: [Int] = exportSelection
                if !chosen.isEmpty {
                    Menu {
                        ForEach(ExportFormat.allCases) { format in
                            Button {
                                exportBodies(format, chosen, chosen.count == 1 ? model.bodies[chosen[0]].name : projectName)
                            } label: {
                                Label("\(format.rawValue) – \(format.subtitle)", systemImage: format.systemImage)
                            }
                        }
                    } label: {
                        Label(chosen.count == 1 ? "Gewählten Körper exportieren" : "\(chosen.count) gewählte Körper exportieren",
                              systemImage: "square.and.arrow.up")
                    }
                }
                Menu {
                    ForEach(ExportFormat.allCases) { format in
                        Button {
                            exportBodies(format, visibleBodies, projectName)
                        } label: {
                            Label("\(format.rawValue) – \(format.subtitle)", systemImage: format.systemImage)
                        }
                    }
                } label: {
                    Label("Alle sichtbaren Körper exportieren", systemImage: "square.and.arrow.up.on.square")
                }
                Button("Zeichnung erstellen (PDF, DXF) …", systemImage: "doc.richtext") {
                    workspace.showsDrawing = true
                }
                Button("In AR ansehen", systemImage: "arkit") {
                    arPreview = model.usdzFile()
                }
                Button(timelineSetting ? "Zeitleiste ausblenden" : "Zeitleiste einblenden",
                       systemImage: "clock.arrow.circlepath") {
                    let next: TimelineVisibility = timelineSetting ? .hidden : .shown
                    timelineVisibility = next.rawValue
                }
                Divider()
                Button("Projekt umbenennen …", systemImage: "pencil") {
                    newName = projectName
                    isRenaming = true
                }
                Button(role: .destructive) {
                    isClearConfirmationShown = true
                } label: {
                    Label(sketch.isActive ? "Skizze leeren …" : "Alles löschen …", systemImage: "trash")
                }
                Divider()
                Text(PCKShape.kernelAvailable ? "Kernel: OpenCASCADE" : "Ohne OpenCASCADE (siehe README)")
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 44, height: Theme.barHeight)
            }
            .accessibilityLabel("Menü")
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 6)
        .floatingSurface(in: Capsule(), elevation: .floating)
        .buttonStyle(.plain)
    }

    // MARK: Unten

    private var bottomArea: some View {
        VStack(spacing: 10) {
            if !sketch.isActive, let explanation = workspace.toolExplanation {
                ToolExplainerCapsule(explanation: explanation) { workspace.toolExplanation = nil }
            }
            if sketch.isActive, let notice = sketch.notice {
                Button {
                    sketch.notice = nil
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Text(notice)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .floatingSurface(in: Capsule(), elevation: .floating)
                }
                .buttonStyle(.plain)
            }
            // Build 142 (Kai): Explosion zusätzlich als Regler unten (der Pfeil liegt oft hinter der Leiste)
            if workspace.explodeActive, !sketch.isActive {
                ExplodeBar(workspace: workspace, model: model)
            }
            if let message = model.message {
                Button {
                    model.message = nil
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                        Text(message)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .floatingSurface(in: Capsule(), elevation: .floating)
                }
                .buttonStyle(.plain)
            }
            // Foto in der Skizze kalibrieren: Maß-Eingabe auch hier (sonst in der Bild-Karte)
            if sketch.isActive, let calibration = workspace.canvasCalibration {
                CanvasTraceCard(workspace: workspace, model: model, canvasID: calibration.canvas)
            }
            // Im Skizzenmodus stehen die Werkzeug-Eigenschaften rechts in der Skizzenpalette, bei offenem
            // Modellbefehl im Eigenschaften-Panel rechts
            if !sketch.isActive, workspace.command == nil {
                ParameterCard(workspace: workspace, model: model, sketch: sketch)
            }
            if workspace.showsDoneBar, workspace.command == nil {
                doneBar
            }
            // Build 154 (Kai): KI-Fenster unten angedockt statt mittig – das Modell bleibt sichtbar. Die Zeitleiste
            // weicht solange; der Knopf im Fenster blendet sie wieder ein.
            if workspace.showsAI {
                AIPanel(workspace: workspace, model: model, session: workspace.ai)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if timelineSetting, !sketch.isActive, !workspace.showsAI || workspace.aiShowsTimeline {
                TimelineBar(model: model, workspace: workspace, editingFeature: workspace.editingFeatureID)
            }
        }
        .animation(Theme.spring, value: workspace.showsAI)
        .padding(.horizontal, 120)
        .padding(.bottom, 18)
    }

    /// „Abbrechen“ und „Fertig“ wie bei Shapr3D.
    private var doneBar: some View {
        HStack(spacing: 12) {
            Button(action: workspace.cancel) {
                Text("Abbrechen")
                    .font(.callout.weight(.semibold))
                    .frame(minWidth: 110, minHeight: 44)
                    .foregroundStyle(.primary)
                    .floatingSurface(in: Capsule(), elevation: .floating)
            }
            Button(action: workspace.done) {
                Text("Fertig")
                    .font(.callout.weight(.semibold))
                    .frame(minWidth: 110, minHeight: 44)
                    .foregroundStyle(.white)
                    .floatingSurface(workspace.canFinish ? Color.accentColor : Color.gray, in: Capsule(), elevation: .floating)
            }
            .disabled(!workspace.canFinish)
        }
        .buttonStyle(.pressable)
    }

    private var undoRedo: some View {
        HStack(spacing: 10) {
            RailButton(systemImage: "arrow.uturn.backward", label: "Rückgängig", action: undo)
                .disabled(!canUndo)
                .opacity(canUndo ? 1 : 0.4)
            RailButton(systemImage: "arrow.uturn.forward", label: "Wiederholen", action: model.redo)
                .disabled(!model.canRedo)
                .opacity(model.canRedo ? 1 : 0.4)
        }
        .padding(.leading, 16)
        .padding(.bottom, 18)
    }

    // MARK: Aktionen

    /// Zeitleiste gewünscht (automatisch: ab zwei Features)
    private var timelineSetting: Bool {
        let setting = TimelineVisibility(rawValue: timelineVisibility) ?? .automatic
        return setting.isVisible(featureCount: model.features.count)
    }

    /// In der Skizze nimmt Rückgängig zuerst Skizzenschritte zurück.
    /// C2 (Build 41): In der Skizze nimmt Rückgängig nur Skizzenschritte zurück – kein Rückfall auf das Modell-Undo,
    /// das sonst Körper bzw. die Skizzenliste unter der offenen Skizze zurücknimmt.
    private var canUndo: Bool {
        sketch.isActive ? sketch.canUndo : model.canUndo
    }

    private func undo() {
        if sketch.isActive {
            if sketch.canUndo { sketch.undo() }
        } else {
            model.undo()
        }
    }

    // MARK: Tastatur

    /// Tastaturrahmen (Bildschirmkoordinaten) ins eigene Fenster umrechnen. S6 (Build 41): auch eine schwebende bzw.
    /// geteilte Tastatur (schmaler als das halbe Fenster) zählt, sobald sie in den rechten Streifen des Fensters
    /// (rechtes Panel samt OK-Fuß) reicht; dann wird angehoben und das Panel kürzer (panelHeightLimit).
    private func updateKeyboardLift(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let window = Self.activeWindow, let screenSpace = window.windowScene?.screen.coordinateSpace else {
            setKeyboardLift(0, note: note)
            return
        }
        let local = window.convert(frame, from: screenSpace)
        guard local.height > 0, local.intersects(window.bounds) else {
            setKeyboardLift(0, note: note)
            return
        }
        if local.width < window.bounds.width * 0.5 {
            // Schwebende Tastatur: nur, wenn sie das rechte Fenster (320–380 pt + Rand) berühren kann
            let panelStrip = CGRect(x: window.bounds.maxX - 400, y: window.bounds.minY,
                                    width: 400, height: window.bounds.height)
            guard local.intersects(panelStrip) else {
                setKeyboardLift(0, note: note)
                return
            }
        }
        // Höchstens 60 % der Fensterhöhe (eine ganz oben abgelegte schwebende Tastatur hebt nicht alles weg)
        let overlap = min(window.bounds.maxY - local.minY - window.safeAreaInsets.bottom, window.bounds.height * 0.6)
        setKeyboardLift(max(0, overlap), note: note)
    }

    private func setKeyboardLift(_ lift: CGFloat, note: Notification?) {
        guard abs(lift - keyboardLift) > 0.5 else { return }
        let duration = note?.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        withAnimation(.easeOut(duration: duration)) { keyboardLift = lift }
    }

    /// Eingabefeld abgeben (Tastatur zu) und den Versatz sofort auf null.
    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        keyboardLift = 0
    }

    /// Schlüsselfenster der Szene im Vordergrund (mehrere Fenster auf dem iPad möglich).
    @MainActor private static var activeWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.filter { $0.activationState == .foregroundActive }
        let windows = (active.isEmpty ? scenes : active).flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }

    private func takeScreenshot() {
        guard let image = workspace.snapshot?(CGSize(width: 1024, height: 768)) else {
            model.message = "Screenshot nicht möglich."
            return
        }
        screenshot = Screenshot(image: image)
    }

    /// Erlaubte Dateitypen des gemeinsamen Dateiimporters
    private var importTypes: [UTType] {
        if importsImages { return ImageFileLoader.contentTypes }
        return [.stepFile, .stpFile, .stl, .threeMF, .svg, .dxfFile]
    }

    /// Foto aus dem Fotoalbum laden und einfügen.
    private func insertImage(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            model.message = "Bild konnte nicht geladen werden."
            return
        }
        insertImage(image)
    }

    /// Bild (Fotos, Dateien, Kamera) als Canvas einfügen: höchstens 2048 Pixel, Ausrichtung normalisiert
    /// (Zeichnen über UIGraphicsImageRenderer wendet imageOrientation an, z. B. hochkant aufgenommene Kamerafotos).
    private func insertImage(_ image: UIImage) {
        guard image.size.width > 0, image.size.height > 0 else {
            model.message = "Bild konnte nicht geladen werden."
            return
        }
        let scale = min(1, 2048 / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let normalized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = normalized.jpegData(compressionQuality: 0.85) else { return }
        // Build 136: in der Skizze auf deren Ebene legen (nächste Standardebene, auf Skizzenhöhe verschoben)
        var plane = BasePlane.top
        var depth: Double?
        var tilted = false
        if sketch.isActive {
            let sketchPlane = sketch.plane
            plane = sketchPlane.base ?? BasePlane.allCases.max {
                simd_dot($0.normal, sketchPlane.normal) < simd_dot($1.normal, sketchPlane.normal)
            } ?? .top
            tilted = simd_dot(plane.normal, sketchPlane.normal) < 0.999
            let d = simd_dot(sketchPlane.origin, plane.normal)
            depth = abs(d) > 1e-9 ? d : nil
        }
        model.addCanvas(jpeg, aspect: Double(size.height / size.width), plane: plane, depth: depth)
        if tilted {
            model.message = "Die Skizzenebene ist schräg – das Bild liegt auf der nächsten Standardebene (\(plane.rawValue))."
        }
        if let canvas = model.canvases.last {
            if !sketch.isActive { workspace.activate(.canvas(canvas.id)) }
            // Gleich kalibrieren (Kai): bekannte Strecke antippen, echtes Maß eingeben
            workspace.startCalibration(canvas.id)
        }
    }

    private func export(_ data: Data, as type: UTType, name: String? = nil) {
        exportFile = ExportFile(data: data)
        exportType = type
        exportName = name
        isExporting = true
    }

    /// Build 82: gewählte Körper (auch über eine gewählte Fläche bzw. Kante), sichtbar oder nicht
    private var exportSelection: [Int] {
        var chosen: [Int] = model.selectedBodies.filter { model.bodies.indices.contains($0) }
        if chosen.isEmpty, let body = model.selectedBody, model.bodies.indices.contains(body) { chosen = [body] }
        return chosen.sorted()
    }

    /// Build 82: alle nicht ausgeblendeten Körper
    private var visibleBodies: [Int] {
        model.bodies.indices.filter { !model.bodies[$0].isHidden }
    }

    /// Körper (nil = alle) als 3MF, STL, OBJ oder STEP sichern bzw. teilen.
    private func exportBodies(_ format: ExportFormat, _ bodies: [Int]?, _ name: String) {
        guard let data = model.exportData(format, bodies: bodies) else { return }
        export(data, as: format.type, name: name)
    }
}
