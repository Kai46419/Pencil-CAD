import SwiftUI
import UniformTypeIdentifiers
import simd

enum PatternKind: String, CaseIterable, Identifiable {
    case linear = "Muster linear"
    case circular = "Muster kreisförmig"

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .linear: "sc.pattern_rect"
        case .circular: "sc.pattern_circ"
        }
    }
}

/// Schnittansicht: Ebene, Versatz entlang der Normale, Seite.
struct SectionSettings: Equatable {
    var plane: ReferencePlane = .world(1) {
        // Andere Bezugsebene: Neigung vom Drehring verwerfen
        didSet { if plane != oldValue { tiltNormal = nil; tiltBase = nil; tiltStart = nil } }
    }
    var offset: Double = 0
    var flipped = false
    /// Build 125 (Kai): am Drehring geneigte Schnittebene – Normale und Drehpunkt (Versatz 0); nil = wie Bezugsebene
    var tiltNormal: SIMD3<Double>?
    var tiltBase: SIMD3<Double>?
    /// Normale beim Ansetzen des Rings (Drehung wird darauf bezogen)
    var tiltStart: SIMD3<Double>?
}

/// „Fläche versetzen“ wie Shapr3D: Wert als Versatz, als Gesamtmaß des Körpers oder als Durchmesser (Zylinder).
enum OffsetFaceMode: String, CaseIterable, Identifiable {
    case distance = "Abstand"
    case total = "Gesamt"
    case diameter = "Durchmesser"

    var id: Self { self }
}

/// Körper teilen: womit geteilt wird.
enum SplitMode: String, CaseIterable, Identifiable {
    case plane = "Ebene"
    case body = "Körper"
    case sketch = "Skizze"

    var id: Self { self }
}

/// Konstruktionsebene: wie sie bestimmt wird (wie Fusion 360).
enum PlaneMethod: String, CaseIterable, Identifiable {
    case offset = "Versetzt"
    case midplane = "Mittelebene"
    case threePoints = "Drei Punkte"
    case normalToEdge = "Senkrecht zur Kante"
    case edgeAngle = "Kante und Winkel"
    /// Build 129 (nach Shapr3D): Ebene parallel zu einer Fläche/Ebene durch einen angetippten Punkt
    case parallelThroughPoint = "Parallel durch Punkt"
    /// Build 129: Ebene senkrecht zu einer (auch gebogenen) Kante am angetippten Punkt
    case onCurve = "Auf Kurve am Punkt"

    var id: Self { self }
}

/// Konstruktionsachse: wie sie bestimmt wird.
enum AxisMethod: String, CaseIterable, Identifiable {
    case pick = "Wählen"
    case twoPoints = "Zwei Punkte"
    case twoPlanes = "Zwei Ebenen"
    case cylinder = "Zylinderachse"
    /// Build 129 (nach Shapr3D): Achse senkrecht zu einer ebenen Fläche durch den angetippten Punkt
    case normalAtPoint = "Senkrecht zur Fläche am Punkt"

    var id: Self { self }
}

/// Datei, die die Oberfläche sichern bzw. teilen soll (z. B. Skizze als SVG/DXF).
struct PendingExport: Equatable {
    let id = UUID()
    let data: Data
    let type: UTType
    let name: String
}

/// Eine gesetzte Bohrung: Fläche und Punkt auf der Fläche.
struct HolePoint {
    var face: FaceRef
    var point: SIMD3<Double>
}

/// Achse aus einer Kante oder Flächennormale (für „Achse“ im Konstruieren-Werkzeug).
struct AxisSpec: Equatable {
    var origin: SIMD3<Double>
    var direction: SIMD3<Double>
    var name: String
}

/// Aktives Werkzeug im Modellierbereich (der Skizzenmodus läuft über SketchController.isActive).
enum ModelTool: Equatable {
    /// Antippen wählt Flächen und Kanten; Ziehpfeile erscheinen automatisch.
    case select
    case insert(Primitive)
    /// Normteile, Vorlagen, Helix, dünne Linien, Verjüngung (PartTools.swift)
    case part(PartTool)
    case boolean(BooleanKind)
    case move
    case mirror
    case shell
    case color
    case pattern(PatternKind)
    case scale
    case align
    case revolve
    case sweep
    case loft
    case split
    case section
    case measure
    case construct(ConstructionKind)
    case canvas(UUID)
    case scaleSketch
    /// 3D „Kante versetzen“: ebene Fläche antippen, ihre Kanten werden in einer Skizze versetzt
    case offsetEdges
    /// Flächen versetzen (Shapr3D „Offset Face“), auch Zylinderflächen
    case offsetFace
    /// Flächen bis an eine Zielfläche verlängern bzw. kürzen (Shapr3D „Replace Face“)
    case replaceFace
    /// Skizzenbereiche auf eine Zylinderfläche legen und prägen bzw. gravieren (Shapr3D „Wrap and Emboss“)
    case wrap
    /// Skizzenbereiche als Kanten auf einen Körper übertragen (Imprint)
    case imprint
    /// Körper von einem Punkt zu einem anderen verschieben bzw. kopieren (Shapr3D „Translate“)
    case translate
    /// Bohrungen für Schrauben und Gewindeeinsätze (Fusion 360 „Bohrung“)
    case hole
    /// Druckbarkeit prüfen: Überhänge, dünne Wände, Ausrichtung
    case printCheck
    /// Netz mit dem Stift formen (Anheben, Absenken, Glätten, Abflachen), MeshSculpt.swift
    case meshSculpt
    /// Negativform: Block um einen Körper, Körper mit Spiel herausgeschnitten, wahlweise zweiteilig (MoldTools.swift)
    case mold

    var title: String {
        switch self {
        case .select: "Auswahl"
        case .insert(let primitive): "\(primitive.rawValue) einfügen"
        case .part(let kind): kind.title
        case .boolean(let kind): kind.rawValue
        case .move: "Verschieben/Rotieren"
        case .mirror: "Spiegeln"
        case .shell: "Schale"
        case .color: "Farbe"
        case .pattern(let kind): kind.rawValue
        case .scale: "Skalieren"
        case .align: "Ausrichten"
        case .revolve: "Achsendrehung"
        case .sweep: "Sweep"
        case .loft: "Loft"
        case .split: "Körper teilen"
        case .section: "Schnittansicht"
        case .measure: "Messen"
        case .construct(let kind): "\(kind.rawValue) erstellen"
        case .canvas: "Bild"
        case .scaleSketch: "Skizze skalieren"
        case .offsetEdges: "Kante versetzen"
        case .offsetFace: "Fläche versetzen"
        case .replaceFace: "Fläche ersetzen"
        case .wrap: "Umhüllen und Prägen"
        case .imprint: "Kante abdrücken"
        case .translate: "Übersetzen"
        case .hole: "Bohrung"
        case .printCheck: "Druckprüfung"
        case .meshSculpt: "Netz bearbeiten"
        case .mold: "Negativform"
        }
    }

    /// Werkzeuge, die Körper antippen und mehrere sammeln.
    var collectsBodies: Bool {
        switch self {
        case .boolean, .move, .mirror, .color, .pattern, .scale, .align, .split, .translate: true
        default: false
        }
    }

    /// Werkzeuge, die Skizzenbereiche verwenden.
    var usesRegions: Bool {
        switch self {
        case .revolve, .sweep, .loft, .scaleSketch: true
        default: false
        }
    }
}

/// Welcher Ziehpfeil gerade gezogen wird.
enum HandleKind: Equatable {
    case region
    case face
    case edge
    case move(axis: Int)
    case offset
    /// Fläche versetzen: Pfeil entlang der Flächennormale
    case offsetFace
    /// Skalieren (Kai): Pfeil von der Mitte zur Ecke der Auswahl, Wert = Faktor × Abstand Mitte–Ecke
    case scale
    /// Rundung ändern: Pfeil an der Zylinderfläche, Wert = Versatz aus dem Material heraus (RadiusHandle.swift)
    case radius
    /// Schnittansicht (Kai): Pfeil senkrecht zur Schnittebene, Wert = Versatz der Ebene (SectionHandle.swift)
    case section
    /// Pfeil eines offenen Modellbefehls (ModelCommand); Schlüssel des Werts, z. B. "distance", "taper"
    case command(String)
    /// Build 140: Explosionsansicht – Wert = Faktor × Bezugslänge der Baugruppe (ExplodedView.swift)
    case explode
}

/// Ziehpfeil: Achse (Ursprung + Richtung), aktueller Wert in mm entlang der Achse.
struct DragHandle {
    var kind: HandleKind
    var axisOrigin: SIMD3<Float>
    var direction: SIMD3<Float>
    var value: Double
    var color: SIMD3<Float>
    /// Größe relativ zum normalen Pfeil (Kantenpfeil kleiner, wie in Fusion 360)
    var scale: Float = 1

    /// Fuß des Pfeils: wandert mit dem Wert entlang der Achse.
    var base: SIMD3<Float> { axisOrigin + direction * Float(value) }
    /// Zeigt bei negativen Werten in Gegenrichtung.
    var pointing: SIMD3<Float> { value < 0 ? -direction : direction }
}

/// Gespeicherte Ansicht (Kamerawinkel, Abstand, Ziel, Projektion), je Projekt.
struct SavedView: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var yaw: Float
    var pitch: Float
    var distance: Float
    var target: [Float]
    var orthographic: Bool
}

/// Einmalige Kamerabefehle aus der Oberfläche. Eine neue id löst den Befehl aus.
struct ViewCommand: Equatable {
    enum Kind: Equatable {
        case alignToSketchPlane
        /// Build 149: Skizzenansicht animiert schräg stellen (3D-Ansicht) bzw. wieder senkrecht auf die Ebene
        case sketchView(tilted: Bool)
        case fitAll
        /// Blick entgegen der Normale (Kamera auf der Seite von normal)
        case look(SIMD3<Float>)
        /// Gespeicherte Ansicht wiederherstellen
        case restore(SavedView)
    }

    var id = 0
    var kind: Kind = .fitAll
}

/// Blickrichtung der Kamera (Winkel wie OrbitCamera).
@MainActor
final class CameraState: ObservableObject {
    @Published var yaw: Float = -.pi / 4
    @Published var pitch: Float = 0.5
}

/// Zustand des Arbeitsbereichs eines geöffneten Projekts.
@MainActor
final class Workspace: ObservableObject {
    let project: Project
    let model: ModelStore
    let sketch = SketchController()
    /// Kamerawinkel für den ViewCube (eigenes Objekt, damit Drehen nicht die ganze Oberfläche neu aufbaut).
    let camera = CameraState()
    /// Weiches Drehen am Ansichtswürfel mit Nachlaufen, animiertes Einschwenken (CameraMotion.swift)
    let cameraMotion = CameraMotion()
    /// Einstellungen von Normteilen, Vorlagen, Helix, dünnen Linien, Verjüngung, Sweep entlang Kanten
    let parts = PartSettings()
    /// Spiel beim Abziehen und Einstellungen der Negativform (BooleanPanel.swift)
    let mold = MoldSettings()
    /// Ändern › Netz bearbeiten (Pinsel, MeshSculpt.swift)
    let sculpt = MeshSculpt()
    /// Build 180: Freiform mit Käfig (FormEditor.swift)
    let form = FormEditor()

    @Published var tool: ModelTool = .select
    /// Schraube an eine ebene Zielfläche setzen; der nächste Flächentipp gehört der Platzierung.
    @Published var placesSelectedScrew = false
    /// Build 83: gewählte Schraube bzw. Hülse – nächster Tipp auf eine Bohrung setzt sie mittig hinein
    @Published var centersSelectedPart = false
    /// Build 83: Mutter bzw. Scheibe auf Schraube setzen – erst Schraube, dann Auflagefläche antippen
    enum MountStage: Equatable {
        case off
        case pickScrew
        case pickFace(screw: Int)
    }
    @Published var mountStage: MountStage = .off
    @Published var showsPartSurface = false
    /// Build 81: Oberflächen-Schnellwahl rechts nur nach Antippen von „Oberfläche“ in der rechten Leiste
    @Published var showsSurfacePalette = false
    @Published var screwFaceAnchor: ScrewFaceAnchor = .headSeat
    @Published var screwFaceOffset = 0.0
    /// Offener Modellbefehl nach SolidCraft (Eigenschaften-Panel rechts, FeaturePanel.swift); nil = kein Panel
    @Published private(set) var command: ModelCommand?
    @Published var displayMode: DisplayMode = .shaded {
        didSet {
            guard oldValue != displayMode else { return }
            // Build 180: Nähte einer Freiform nur dort ausblenden, wo die Flächen deckend gezeichnet werden
            model.hidesFormSeams = displayMode.isSolid
            // Build 167: „Drahtmodell leicht“ vernetzt keine Flächen
            model.edgesOnlyDisplay = displayMode == .lightWire
            if displayMode == .lightWire {
                model.message = "Drahtmodell leicht: nur Kanten, ohne Dreiecke – schnell auch bei schweren Modellen. "
                    + "Flächen lassen sich so nicht antippen; zum Bearbeiten wieder „Schattiert“ wählen."
            }
        }
    }
    @Published var isOrthographic = false
    @Published private(set) var viewCommand = ViewCommand()
    @Published private(set) var sketchNumber = 0
    /// Gespeicherte Skizze, die gerade bearbeitet wird (nil = neue Skizze).
    @Published private(set) var editingSketchIndex: Int?
    /// C2 (Build 41): dieselbe Skizze über ihre ID – „Fertig“ ersetzt nur sie, nie eine andere unter demselben Index
    @Published private(set) var editingSketchID: UUID?
    /// Werkzeugrad (Stift drücken bzw. doppeltippen) an dieser Stelle des Viewports.
    @Published var quickToolsLocation: CGPoint?
    /// Werkzeug unter dem schwebenden Stift; nil bedeutet kein Treffer.
    @Published var quickToolsHoverIndex: Int?

    func updateQuickToolsHover(_ index: Int?) {
        guard quickToolsLocation != nil, quickToolsHoverIndex != index else { return }
        quickToolsHoverIndex = index
    }

    // Werkzeugparameter
    @Published var insertSize: SIMD3<Double> = Primitive.box.defaultSize
    @Published var mirrorPlane: MirrorPlane = .yz
    @Published var mirrorKeepsOriginal = true
    /// Spiegeln an einer Fläche bzw. Konstruktionsebene statt an der Ebene durch die Körpermitte
    @Published var mirrorFace: FaceRef?
    @Published var mirrorConstruction: UUID?
    /// Nächstes Antippen wählt die Spiegelfläche (statt Körper)
    @Published var mirrorPicksFace = false
    /// Boolesche Operationen: Werkzeugkörper bleiben erhalten (Fusion 360 „Werkzeuge beibehalten“)
    @Published var booleanKeepsTools = false
    @Published var shellThickness: Double = 2
    /// Schale ohne offene Fläche: geschlossener Hohlkörper
    @Published var shellClosed = false
    @Published var patternCount = 4
    @Published var patternSpacing: Double = 20
    @Published var patternAngle: Double = 360
    @Published var patternAxis: ReferenceAxis = .world(0)
    /// Muster linear, zweite Richtung (Kai: X und Y zugleich); Anzahl 1 = aus
    @Published var patternCount2 = 1
    @Published var patternSpacing2: Double = 20
    @Published var patternAxis2: ReferenceAxis = .world(1)
    @Published var scaleFactors: SIMD3<Double> = [1, 1, 1]
    /// Immer gleichmäßig (Kai: „alles symmetrisch skalieren“)
    @Published var scaleUniform = true
    /// Mitte, Richtung und Abstand Mitte–Ecke der Auswahl vor dem Skalieren (Bezug für den Ziehpfeil)
    private var scaleReference: (bodies: [Int], center: SIMD3<Double>, direction: SIMD3<Double>, radius: Double)?
    /// Gewählte Zylinderfläche samt Ausgangsradius und jetzigem Versatz (RadiusHandle.swift)
    var radiusCache: RadiusTarget?
    var radiusOffset = 0.0
    @Published var alignModes: [AlignMode] = [.center, .center, .none]
    @Published var revolveAxis: ReferenceAxis = .world(2)
    @Published var revolveAngle: Double = 360
    /// Ergebnis von Drehen, Sweep und Loft
    @Published var solidMode: ExtrudeMode = .newBody
    @Published var sweepPath: Int?
    /// Loft: Führungskurven und Tangentenbedingung (LoftGuides.swift)
    @Published var loft = LoftSettings()
    @Published var splitPlane: ReferencePlane = .world(2)
    @Published var splitOffset: Double = 0
    @Published var splitMode: SplitMode = .plane
    /// Teilen mit einem Körper bzw. mit Skizzenbereichen (ein Prisma durch alles)
    @Published private(set) var splitToolBody: Int?
    @Published private(set) var splitRegions: [RegionRef] = []
    /// Schnittansicht im 3D-Modus (nil = aus)
    @Published var section: SectionSettings?
    /// Schnittansicht im Skizzenmodus: alles vor der Skizzenebene ausblenden
    @Published var sketchSection = false
    @Published private(set) var measureLines: [String] = []
    @Published private(set) var measurePoints: [SIMD3<Double>] = []
    /// Messen: ganze Kante bzw. Fläche antippen oder Punkt zu Punkt (ModelMeasure.swift)
    @Published var measureMode: MeasureMode = .element {
        didSet {
            if measureMode != oldValue { clearMeasurement() }
        }
    }
    /// Gemessene Kante bzw. Umriss der gemessenen Fläche (hervorgehoben)
    @Published private(set) var measureHighlight: [[SIMD3<Double>]] = []
    /// Eingerastete Leitlinie zwischen den beiden Messpunkten (parallel zu X, Y, Z bzw. senkrecht zur Fläche)
    @Published private(set) var measureGuide: MeasureGuide?
    /// Normale der ebenen Fläche unter dem ersten Messpunkt (nil = gekrümmt bzw. Kante)
    private(set) var measureFirstNormal: SIMD3<Double>?
    /// Zuletzt gemessene Körper (für den kürzesten Abstand zwischen zwei Körpern)
    private var measureBodies: [Int] = []
    /// Zuletzt gemessene Flächen (Winkel bzw. Abstand zweier ebener Flächen)
    private var measureFaces: [FaceRef] = []
    @Published var constructReference: ReferencePlane = .world(2)
    /// Abstand der Versatzebene; Kai: Standard 0, die Ebene liegt direkt auf der gewählten Fläche
    @Published var constructOffset: Double = 0
    /// Neue Skizze mit gewähltem Körper: Körperflächen gehen bei der Ebenenwahl vor den Standardebenen
    var sketchOnBody = false
    @Published var constructAxis: ReferenceAxis = .world(2)
    @Published var constructCustomAxis: AxisSpec?
    @Published var constructPoint: SIMD3<Double> = .zero
    @Published var planeMethod: PlaneMethod = .offset
    @Published var axisMethod: AxisMethod = .pick
    /// Build 129: „Auf Kurve am Punkt“ – Punkt auf der Kante und Laufrichtung dort
    @Published var constructCurvePoint: (point: SIMD3<Double>, tangent: SIMD3<Double>)?
    /// Angetippte ebene Flächen (Mittelebene, Achse aus zwei Ebenen)
    @Published private(set) var constructPlanes: [(origin: SIMD3<Double>, normal: SIMD3<Double>)] = []
    /// Angetippte Punkte (Ebene durch drei Punkte, Achse durch zwei Punkte)
    @Published private(set) var constructPoints: [SIMD3<Double>] = []
    /// Angetippte gerade Kante (Ebene senkrecht zur Kante, Ebene durch Kante mit Winkel)
    @Published private(set) var constructEdge: (a: SIMD3<Double>, b: SIMD3<Double>)?
    /// Lage auf der Kante in Prozent (Ebene senkrecht zur Kante)
    @Published var constructEdgePosition: Double = 50
    @Published var constructAngle: Double = 45
    // Bohrung
    @Published var holeSpec = HoleSpec()
    @Published private(set) var holePoints: [HolePoint] = []
    // Druckprüfung
    @Published private(set) var printReport: PrintReport?
    @Published private(set) var printBody: Int?
    /// Richtung, die beim Drucken nach oben zeigt (Welt)
    @Published private(set) var printUp: SIMD3<Float> = [0, 0, 1]
    /// Build 72: zuletzt angetippte ebene Fläche in der Druckprüfung („Fläche aufs Bett“)
    @Published private(set) var printFace: FaceRef?
    @Published private(set) var printBusy = false
    @Published var printOverhangAngle: Double = 45
    @Published var printMinWall: Double = 0.8
    @Published var sketchScaleFactor: Double = 2
    // Fläche versetzen / ersetzen
    @Published var offsetFaceMode: OffsetFaceMode = .distance
    /// Kurze Erklärung des gerade geöffneten Werkzeugs (Kapsel unten, ToolExplainer.swift)
    @Published var toolExplanation: ToolExplanation?
    @Published var offsetFaceValue: Double = 0
    /// Pfeil zum Versetzen: an der zuerst gewählten Fläche, entlang ihrer Normale (vor der Vorschau berechnet,
    /// weil sich die Flächennummern in der Vorschau ändern)
    @Published private(set) var offsetFaceHandle: (origin: SIMD3<Double>, direction: SIMD3<Double>)?
    @Published var replaceTarget: FaceRef?
    /// Fläche ersetzen: nächstes Antippen wählt die Zielfläche
    @Published var pickingReplaceTarget = false
    // Umhüllen und Prägen
    @Published var wrapFace: FaceRef?
    /// > 0 prägen (erhaben), < 0 gravieren
    @Published var wrapDepth: Double = 1
    @Published var wrapRotation: Double = 0
    // Übersetzen: Start- und Zielpunkt
    @Published private(set) var translateStart: SIMD3<Double>?
    @Published private(set) var translateEnd: SIMD3<Double>?
    /// Fangradius in mm für angetippte Punkte (vom Viewport passend zum Zoom gesetzt)
    var pickTolerance: Double = 1
    /// Einfügen › Variable
    @Published var showsVariables = false
    /// Einfügen › Projekt
    @Published var showsProjectPicker = false
    /// Befehlssuche (⌘K)
    @Published var showsCommandSearch = false
    /// Build 152: KI-Assistent offen (Knopf „KI“ oben und Kachel „Mit KI bauen“)
    @Published var showsAI = false
    /// Build 154: Zeitleiste trotz offenem KI-Fenster zeigen (sonst weicht sie dem Fenster)
    @Published var aiShowsTimeline = false
    /// Build 159: Raster im 3D-Bild ausblenden, solange das KI-Fenster offen ist (bleibt gespeichert)
    @Published var aiHidesGrid: Bool = UserDefaults.standard.object(forKey: "ai.hidesGrid") as? Bool ?? true {
        didSet { UserDefaults.standard.set(aiHidesGrid, forKey: "ai.hidesGrid") }
    }
    /// Build 158: Gespräch mit der KI – lebt mit dem Projekt, nicht mit dem Fenster (AISession.swift)
    private(set) lazy var ai = AISession(folder: model.folder)
    /// Wird von der Oberfläche als Datei gesichert und dann geleert
    @Published var pendingExport: PendingExport?
    /// „Zeichnung erstellen“ (technische Zeichnung als PDF/DXF)
    @Published var showsDrawing = false
    /// Build 142: Baugruppenzeichnung (AssemblyDrawingSheet.swift)
    @Published var showsAssemblyDrawing = false
    /// Hilfe-Menü: gewählte Hilfeseite
    @Published var helpTopic: HelpTopic?
    /// Fotoauswahl für „Bild einfügen“
    @Published var isPickingImage = false
    /// „Bild aus Dateien“ (PNG, JPEG, HEIC, PDF) bzw. „Foto aufnehmen“ (Kamera), CameraCapture.swift
    @Published var isImportingImageFile = false
    @Published var isTakingPhoto = false
    /// Build 140: Explosionsansicht an (Pfeil sichtbar), ExplodedView.swift
    @Published var explodeActive = false
    /// Build 123: Teilekatalog (McMaster-Carr, TraceParts, PARTcommunity) – PartCatalog.swift
    @Published var showsPartCatalog = false
    /// Build 178: Schriften von Schriftseiten bzw. aus „Dateien“ hinzufügen (FontLibrary.swift)
    @Published var showsFontSites = false
    /// Build 128: Kamera schaut schräg auf die offene Skizze (zeigt „Normal zu Skizze“)
    @Published var sketchViewTilted = false
    /// Build 149 (Kai): 3D-Ansicht im Skizzenmodus wie in Fusion/Shapr3D – ein Finger dreht die Ansicht, der
    /// Ansichtswürfel ist frei; gezeichnet wird weiter auf der Skizzenebene. Aus = Blick senkrecht, Finger verschiebt.
    @Published var sketch3D = false
    /// Kontextleiste: alle Werkzeuggruppen zeigen („Mehr“)
    @Published var showsAllTools = false
    /// Ursprung (Achsen) zeigen – im Browser „Ebenen“ ein- und ausblendbar
    @Published var showsOrigin = true
    /// Browser „Ebenen“ links (wie in Fusion 360)
    @Published var showsLayers = false
    /// Rahmenauswahl: auch der Finger zieht einen Rahmen auf (Drehen mit einem Finger ist dann aus).
    /// Mit dem Stift geht der Rahmen immer: ins Leere ziehen.
    @Published var boxSelects = false
    /// Körper wählen: Antippen wählt ganze Körper (mehrere) statt Flächen und Kanten.
    @Published var selectsBodies = false
    /// Bild kalibrieren: angetippte Punkte (siehe CanvasTracing.swift)
    @Published var canvasCalibration: CanvasCalibration?

    /// Liefert ein Bild der Ansicht (vom Viewport gesetzt).
    var snapshot: ((CGSize) -> UIImage?)?
    /// Aktuelle Kamera (vom Viewport gesetzt), für „Ansicht speichern“
    var currentCamera: (() -> OrbitCamera?)?
    /// Gespeicherte Ansichten dieses Projekts
    @Published private(set) var savedViews: [SavedView] = []
    /// N1 (Build 41): Netz des Ausgangskörpers für Kantentreffer während einer Vorschau (wie ModelStore.originalMesh)
    private var originalEdgeMesh: (shape: PCKShape, body: Int, mesh: Mesh)?

    private var memoryObserver: NSObjectProtocol?

    deinit {
        if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
    }

    /// safeOpen: übrig gebliebene Hänger-Marke → sicherer Modus (HangGuard.swift)
    init(project: Project, safeOpen: HangGuard.Marker? = nil) {
        self.project = project
        model = ModelStore(folder: project.folder, safeOpen: safeOpen)
        // Build 165: Warnt iOS vor knappem Arbeitsspeicher, ältere Rückgängig-Schritte verwerfen
        let store = model
        memoryObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                                                object: nil, queue: .main) { [weak store] _ in
            Task { @MainActor in store?.relieveMemory(force: true) }
        }
        if let data = UserDefaults.standard.data(forKey: savedViewsKey),
           let views = try? JSONDecoder().decode([SavedView].self, from: data) {
            savedViews = views
        }
        loadLengthUnit()
    }

    // MARK: SVG und DXF

    /// SVG- bzw. DXF-Datei als neue Skizze auf der XY-Ebene (Oben) einfügen.
    func importVectorFile(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            model.message = "Datei konnte nicht gelesen werden."
            return
        }
        let isSVG = url.pathExtension.lowercased() == "svg"
        do {
            let result = try (isSVG ? VectorFiles.importSVG(data) : VectorFiles.importDXF(data))
            guard !result.entities.isEmpty else {
                model.message = "Keine Linien, Bögen oder Kurven in der Datei gefunden."
                return
            }
            var entities = result.entities
            // SVG liegt sonst unterhalb der X-Achse: linke untere Ecke auf den Ursprung
            let points = entities.flatMap { $0.drawing.flatMap { $0 } }
            if isSVG, let first = points.first {
                let low = points.reduce(first) { simd_min($0, $1) }
                entities = entities.map { $0.translated(by: -low) }
            }
            if sketch.isActive { finishSketch() }
            activate(.select)
            model.storeSketch(plane: .base(.top), entities: entities, replacing: nil)
            var text = "\(url.lastPathComponent): \(entities.count) Elemente als Skizze auf „Oben“ eingefügt"
            if result.skipped > 0 { text += " (\(result.skipped) nicht übernommen, z. B. Text oder Blöcke)" }
            model.message = text + "."
            send(.fitAll)
        } catch {
            model.message = error.localizedDescription
        }
    }

    /// Gespeicherte Skizze als SVG (Laser, Plotter, Grafik) bzw. DXF (CAD, CNC) sichern.
    func exportSketch(_ index: Int, svg: Bool) {
        guard model.sketches.indices.contains(index) else { return }
        let stored = model.sketches[index]
        let data = svg ? VectorFiles.exportSVG(stored.entities, construction: stored.construction)
            : VectorFiles.exportDXF(stored.entities, construction: stored.construction)
        pendingExport = PendingExport(data: data, type: svg ? .svg : .dxfFile, name: stored.name)
    }

    // MARK: Gespeicherte Ansichten

    private var savedViewsKey: String { "savedViews.\(project.id.uuidString)" }

    func saveCurrentView() {
        guard let camera = currentCamera?() else { return }
        savedViews.append(SavedView(name: "Ansicht \(savedViews.count + 1)", yaw: camera.yaw, pitch: camera.pitch,
                                    distance: camera.distance, target: [camera.target.x, camera.target.y, camera.target.z],
                                    orthographic: isOrthographic))
        persistViews()
        model.message = "\(savedViews.last?.name ?? "Ansicht") gespeichert – rechts unter „Ansichten“."
    }

    func restoreView(_ view: SavedView) {
        isOrthographic = view.orthographic
        send(.restore(view))
    }

    func deleteView(_ id: UUID) {
        savedViews.removeAll { $0.id == id }
        persistViews()
    }

    private func persistViews() {
        if let data = try? JSONEncoder().encode(savedViews) {
            UserDefaults.standard.set(data, forKey: savedViewsKey)
        }
    }

    // MARK: Kamera

    func send(_ kind: ViewCommand.Kind) {
        // Jedes Geradestellen (neue Skizze, andere Ebene, „Ausrichten“) beendet die 3D-Ansicht der Skizze
        if kind == .alignToSketchPlane, sketch3D { sketch3D = false }
        viewCommand = ViewCommand(id: viewCommand.id + 1, kind: kind)
    }

    /// Build 149: 3D-Ansicht der Skizze ein (Ansicht schwenkt schräg) bzw. aus (schwenkt zurück auf die Ebene).
    func setSketch3D(_ on: Bool) {
        guard sketch.isActive, !sketch.isChoosingPlane else { return }
        sketch3D = on
        send(.sketchView(tilted: on))
    }

    func cameraChanged(yaw: Float, pitch: Float) {
        if abs(yaw - camera.yaw) > 1e-4 || abs(pitch - camera.pitch) > 1e-4 {
            camera.yaw = yaw
            camera.pitch = pitch
        }
    }

    // MARK: Skizze

    /// Neue Skizze direkt auf einer Ebene (Konstruktionsebene, Fläche).
    func startSketch(on plane: SketchPlane) {
        if command != nil { cancelCommand(keepSelection: true) }
        tool = .select
        // Jede Skizze beginnt mit dem Pfeil (Auswählen), nicht mit dem zuletzt benutzten Werkzeug
        sketch.tool = .select
        editingSketchIndex = nil
        editingSketchID = nil
        model.commitPreview()
        model.resetSelection()
        sketch.plane = plane
        sketch.isActive = true
        sketch.isChoosingPlane = false
        refreshSketchGuides()
        send(.alignToSketchPlane)
        sketchNumber += 1
    }

    /// Build 79 (Kai): neue Skizze auf einer Standardebene, gleich mit dem Umriss der Körper (bodies = nur diese,
    /// nil = alle sichtbaren) – z. B. aus einer STL (SketchSilhouette.swift).
    /// Build 180 (START › Neue Freiform): Freiform mit Käfig öffnen (FormEditor.swift)
    func startFreeform() {
        startCommand(.form)
    }

    /// Build 182: vorhandene Freiform wieder im Werkzeug öffnen (Knopf „Freiform weiterformen“)
    func editForm(_ index: Int) {
        form.pendingBody = index
        startCommand(.form)
    }

    func startOutlineSketch(_ side: BasePlane, bodies: Set<Int>? = nil) {
        startSketch(on: .base(side))
        let mesh = model.mesh, plane = sketch.plane
        model.message = "Umriss wird berechnet …"
        Task {
            let loops = await Task.detached(priority: .userInitiated) {
                SketchSilhouette.loops(mesh: mesh, plane: plane, bodies: bodies)
            }.value
            guard self.sketch.isActive else { return }
            guard !loops.isEmpty else {
                self.model.message = "Kein Umriss gefunden."
                return
            }
            self.sketch.addProjected(loops)
            self.model.message = "Skizze mit Umriss (\(loops.count) Konturen) – Linien prüfen, dann z. B. extrudieren"
        }
    }

    /// Build 129 (nach Shapr3D): Schnittkurve – wo die Skizzenebene durch die sichtbaren Körper läuft, als Linien
    /// in die offene Skizze (SectionCurve.swift)
    func addSectionCurve() {
        guard sketch.isActive, !sketch.isChoosingPlane else { return }
        let mesh = model.mesh, plane = sketch.plane
        let visible = Set(model.bodies.indices.filter { !model.bodies[$0].isHidden })
        guard !visible.isEmpty else {
            model.message = "Keine sichtbaren Körper zum Schneiden."
            return
        }
        model.message = "Schnittkurve wird berechnet …"
        Task {
            let lines = await Task.detached(priority: .userInitiated) {
                SectionCurve.polylines(mesh: mesh, plane: plane, bodies: visible)
            }.value
            guard self.sketch.isActive else { return }
            guard !lines.isEmpty else {
                self.model.message = "Die Skizzenebene schneidet keinen Körper – Ebene in den Körper legen."
                return
            }
            self.sketch.addProjected(lines)
            self.model.message = "Schnittkurve übernommen (\(lines.count) \(lines.count == 1 ? "Linienzug" : "Linienzüge"))"
        }
    }

    /// 3D-Leitpunkte und entfernte Kanten für die aktuelle Skizzenebene neu berechnen.
    func refreshSketchGuides() {
        sketch.modelGuides = model.sketchGuides(on: sketch.plane)
    }

    /// 3D „Kante versetzen“: Kanten der ebenen Fläche in eine neue Skizze übernehmen, dann versetzen.
    func offsetFaceEdges(_ face: FaceRef) {
        guard let plane = model.plane(of: face) else {
            model.message = "Kante versetzen geht nur auf ebenen Flächen."
            return
        }
        let polylines = model.edgePolylines(ofFace: face)
        startSketch(on: plane)
        sketch.addProjected(polylines.map { $0.map(plane.local) })
        sketch.tool = .offset
    }

    /// Neue Skizze: auf der gewählten ebenen Fläche, sonst zuerst eine Standardebene antippen lassen.
    func startSketch() {
        if command != nil { cancelCommand(keepSelection: true) }
        tool = .select
        sketch.tool = .select
        editingSketchIndex = nil
        editingSketchID = nil
        model.commitPreview()
        sketchOnBody = false
        if let face = model.selection, let plane = model.plane(of: face) {
            sketch.plane = plane
            sketch.isActive = true
            refreshSketchGuides()
            send(.alignToSketchPlane)
        } else if model.selection != nil || !model.selectedBodies.isEmpty {
            // Kai: Körper gewählt → einfach eine seiner Flächen antippen; Ansicht bleibt, Körperflächen gehen vor
            sketchOnBody = true
            sketch.isActive = true
            sketch.isChoosingPlane = true
            if model.selection != nil { model.message = "Diese Fläche ist gewölbt – eine ebene Fläche antippen." }
        } else {
            sketch.isActive = true
            sketch.isChoosingPlane = true
            // Schräge Ansicht, damit alle drei Ebenen antippbar sind
            send(.look(SIMD3<Float>(1, -1, 0.85)))
        }
        model.resetSelection()
        sketchNumber += 1
    }

    /// Standardebene wählen; die Ansicht dreht sich senkrecht darauf (Oben = Draufsicht).
    func chooseSketchPlane(_ side: BasePlane) {
        sketch.choose(side)
        refreshSketchGuides()
        send(.alignToSketchPlane)
    }

    /// Ebene Fläche eines Körpers als Skizzenebene.
    func chooseSketchPlane(_ plane: SketchPlane) {
        sketch.isChoosingPlane = false
        sketch.plane = plane
        refreshSketchGuides()
        send(.alignToSketchPlane)
    }

    // MARK: Automatisches Sichern der offenen Skizze (Build 61, Kai)

    /// Stand der offenen, noch nicht mit „Fertig“ übernommenen Skizze. Ein Update der App beendete sie bisher
    /// sofort, und alles seit dem Öffnen der Skizze war verloren.
    struct SketchDraft: Codable {
        var plane: SketchPlane
        var entities: [SketchEntity]
        var constraints: [SketchConstraint]
        var construction: Set<Int>
        var editingID: UUID?
    }

    private var sketchDraftURL: URL { project.folder.appending(path: "sketch-draft.json") }

    /// Offene Skizze sichern (nach jeder Änderung, kurz verzögert, und beim Wechsel in den Hintergrund).
    func saveSketchDraft() {
        guard sketch.isActive, !sketch.isChoosingPlane, !model.loadFailed else { return }
        guard !sketch.entities.isEmpty else {
            discardSketchDraft()
            return
        }
        let draft = SketchDraft(plane: sketch.plane, entities: sketch.entities, constraints: sketch.constraints,
                                construction: sketch.construction, editingID: editingSketchID)
        guard let data = try? JSONEncoder().encode(draft) else { return }
        try? data.write(to: sketchDraftURL, options: .atomic)
    }

    func discardSketchDraft() {
        try? FileManager.default.removeItem(at: sketchDraftURL)
    }

    /// Beim Öffnen des Projekts: eine nicht beendete Skizze als Skizze übernehmen (bearbeitete ersetzt ihr Original).
    func restoreSketchDraft() {
        guard !sketch.isActive, !model.loadFailed, let data = try? Data(contentsOf: sketchDraftURL) else { return }
        guard let draft = try? JSONDecoder().decode(SketchDraft.self, from: data), !draft.entities.isEmpty else {
            discardSketchDraft()
            return
        }
        model.storeSketch(plane: draft.plane, entities: draft.entities, constraints: draft.constraints,
                          construction: draft.construction, replacingID: draft.editingID)
        discardSketchDraft()
        model.message = "Nicht beendete Skizze wiederhergestellt."
    }

    /// Skizze verlassen, ohne zu speichern; danach wieder 3D-Ansicht.
    func endSketch() {
        discardSketchDraft()
        sketch3D = false
        sketch.isActive = false
        sketch.modelGuides = SketchGuides()
        editingSketchIndex = nil
        editingSketchID = nil
        send(.look(SIMD3<Float>(1, -1, 0.85)))
    }

    /// „Fertig“ im Skizzenmodus: Skizze bleibt im Modell, Bereiche lassen sich danach antippen und extrudieren.
    func finishSketch() {
        let entities = sketch.entities
        let hasRegions = sketch.hasProfile
        if !entities.isEmpty {
            // C2 (Build 41): Index erst jetzt über die ID auflösen (ModelStore.storeSketch(replacingID:))
            model.storeSketch(plane: sketch.plane, entities: entities, constraints: sketch.constraints,
                              construction: sketch.construction, replacingID: editingSketchID)
        }
        endSketch()
        if hasRegions {
            model.message = "Bereich antippen und am Pfeil ziehen zum Extrudieren."
        }
    }

    /// Gespeicherte Skizze wieder öffnen.
    func editSketch(_ index: Int) {
        guard model.sketches.indices.contains(index) else { return }
        if command != nil { cancelCommand() }
        tool = .select
        model.commitPreview()
        model.resetSelection()
        let stored = model.sketches[index]
        sketch.tool = .select
        sketch.isActive = true
        sketch.load(plane: stored.plane, entities: stored.entities, constraints: stored.constraints,
                    construction: stored.construction)
        refreshSketchGuides()
        editingSketchIndex = index
        editingSketchID = stored.id
        send(.alignToSketchPlane)
    }

    // MARK: Werkzeuge

    /// Build 108 (Kai): Extrudieren einer Körperfläche mit „Flanken mitziehen“ – wechselt zu „Fläche versetzen“
    /// mit denselben Flächen und demselben Abstand (Nachbarflächen werden verlängert).
    func pullFaceWithFlanks() {
        let faces = model.selectedFaces
        guard !faces.isEmpty else { return }
        let value = model.faceValue != 0 ? model.faceValue : (model.lastExtrudeValue ?? 1)
        model.dropPreview()
        startCommand(.offsetFace)
        // Bleibt die Auswahl beim Wechsel erhalten, nicht wieder abwählen
        for face in faces where !model.selectedFaces.contains(face) {
            tapped(face: face, edge: nil, region: nil, point: nil)
        }
        offsetFaceValue = value
        updateOffsetFacePreview()
        model.message = "Fläche versetzen: angrenzende Flächen werden mitgezogen. Wert am Pfeil oder im Feld ändern."
    }

    func activate(_ newTool: ModelTool) {
        // Ein anderes Werkzeug schließt einen offenen Befehl; seine Auswahl geht an das neue Werkzeug
        if command != nil { cancelCommand(keepSelection: true) }
        // Ein 3D-Werkzeug verlässt die Skizze – gespeichert wie mit dem grünen Haken, nie verworfen
        if sketch.isActive {
            finishSketch()
        }
        let previousBody = model.selectedBody
        let previousBodies = model.selectedBodies
        let previousFace = model.selection
        let previousRegions = model.selectedRegions
        let previousFaces = model.selectedFaces
        model.cancelPreview()
        tool = newTool
        if newTool != .move { placesSelectedScrew = false; showsPartSurface = false; centersSelectedPart = false; mountStage = .off }
        explain(ToolExplainer.explanation(for: newTool))
        if newTool != .move && newTool != .translate { model.moveCopies = false }
        measureLines = []
        measurePoints = []
        measureBodies = []
        measureFaces = []
        measureHighlight = []
        measureGuide = nil
        measureFirstNormal = nil
        switch newTool {
        case .move where previousBody == nil && !previousRegions.isEmpty:
            // Skizze verschieben/drehen
            model.resetSelection()
            model.movingSketch = previousRegions[0].sketch
            return
        case .pattern, .scale, .align, .split:
            model.resetSelection()
            splitToolBody = nil
            if newTool == .scale {
                // Wie Fusion 360 jedes Mal bei 1× beginnen; der gemerkte Pfeil-Bezug gehört zum vorigen
                // Skalieren (Körper inzwischen übernommen) und würde Pfeil und Faktor verfälschen
                scaleFactors = [1, 1, 1]
                scaleReference = nil
            }
            splitRegions = []
            if previousBodies.count > 1, newTool != .split {
                model.selectBodies(previousBodies)
            } else if let previousBody {
                model.toggleBody(previousBody, exclusive: true)
            }
            updatePreview()
            return
        case .part(let kind):
            model.resetSelection()
            startPart(kind, faces: previousFaces)
            return
        case .revolve, .sweep, .loft, .scaleSketch:
            model.resetSelection()
            if !previousRegions.isEmpty { model.selectRegions(previousRegions) }
            if newTool == .sweep {
                parts.sweepEdges = []
                parts.sweepEdgeLines = []
            }
            // Führungen gelten nur für einen Loft (Skizzennummern können sich inzwischen verschoben haben)
            if newTool == .loft { loft.guides = [] }
            if newTool == .sweep, sweepPath == nil {
                sweepPath = model.pathSketches.first { $0 != previousRegions.first?.sketch }
            }
            if newTool == .revolve, let first = previousRegions.first,
               let line = model.sketchLines(first.sketch).first {
                // Wie Shapr3D: eine Linie der Skizze als Achse vorschlagen
                revolveAxis = .sketchLine(line.index)
            }
            updatePreview()
            return
        case .measure, .canvas:
            model.resetSelection()
            return
        case .section:
            if section == nil { section = SectionSettings() }
            if let previousFace { section?.plane = .face(previousFace) }
            model.resetSelection()
            return
        case .construct(let kind):
            model.resetSelection()
            constructCustomAxis = nil
            resetConstructPicks()
            if let previousFace {
                switch kind {
                case .plane:
                    constructReference = .face(previousFace)
                    constructOffset = 0
                case .axis: setCustomAxis(normalOf: previousFace)
                case .point: break
                }
            }
            return
        case .offsetEdges:
            model.resetSelection()
            if let previousFace { offsetFaceEdges(previousFace) }
            return
        case .offsetFace, .replaceFace:
            model.resetSelection()
            offsetFaceValue = 0
            replaceTarget = nil
            pickingReplaceTarget = false
            if let first = previousFaces.first {
                model.selectForTool(first)
                for face in previousFaces.dropFirst() { model.toggleFace(face, commitsPreview: false) }
                if newTool == .replaceFace { pickingReplaceTarget = true }
            }
            refreshOffsetFaceHandle()
            if newTool == .offsetFace, model.selection != nil {
                // Gleich mit einem sinnvollen Wert und Vorschau starten (Kai: nicht mit leerem Feld)
                offsetFaceValue = defaultOffsetFaceValue()
                updateOffsetFacePreview()
            }
            return
        case .wrap, .imprint:
            model.resetSelection()
            wrapFace = nil
            if !previousRegions.isEmpty { model.selectRegions(previousRegions) }
            if newTool == .wrap, let previousFace, model.cylinder(of: previousFace) != nil { wrapFace = previousFace }
            updateWrapPreview()
            return
        case .hole:
            model.resetSelection()
            holePoints = []
            return
        case .printCheck:
            model.resetSelection()
            printReport = nil
            printUp = [0, 0, 1]
            printBody = previousBody ?? previousFace?.body
            runPrintCheck()
            return
        case .meshSculpt:
            model.resetSelection()
            sculpt.activate(model: model, body: previousBody ?? previousFace?.body)
            return
        case .translate:
            model.resetSelection()
            translateStart = nil
            translateEnd = nil
            if previousBodies.count > 1 {
                model.selectBodies(previousBodies)
            } else if let previousBody {
                model.toggleBody(previousBody, exclusive: true)
            }
            return
        default:
            break
        }
        switch newTool {
        case .select:
            model.resetSelection()
        case .insert(let primitive):
            model.resetSelection()
            insertSize = primitive.defaultSize
            updateInsertPreview()
        case .boolean, .move, .mirror, .color:
            model.resetSelection()
            if previousBodies.count > 1 {
                model.selectBodies(previousBodies)
            } else if let previousBody {
                model.toggleBody(previousBody, exclusive: true)
            }
            if newTool == .mirror {
                mirrorFace = nil
                mirrorConstruction = nil
                mirrorPicksFace = false
                updateMirrorPreview()
            }
            if case .boolean = newTool { updatePreview() }
        case .mold:
            model.resetSelection()
            if let previousBody { model.toggleBody(previousBody, exclusive: true) }
            updatePreview()
        case .shell:
            if let previousFace {
                model.select(face: previousFace)
                model.previewShell(thickness: shellThickness, closed: shellClosed)
            } else {
                model.resetSelection()
            }
        default:
            break
        }
    }

    /// Abrunden/Fase aus dem Tools-Menü: Auswahlwerkzeug, Kanten antippen.
    func startEdgeOperation(_ operation: EdgeOperation) {
        if tool != .select || sketch.isActive {
            activate(.select)
        }
        model.edgeOperation = operation
        if model.selectedEdges.isEmpty {
            model.message = "Kanten antippen (mehrere möglich), dann am Pfeil ziehen."
        }
    }

    func updateInsertPreview() {
        guard case .insert(let primitive) = tool else { return }
        model.previewInsert(primitive, size: insertSize, at: .zero)
    }

    func updateMirrorPreview() {
        guard tool == .mirror, !model.selectedBodies.isEmpty else { return }
        model.previewMirror(mirrorPlane, keepOriginal: mirrorKeepsOriginal, at: mirrorReferencePlane)
    }

    /// Feste Spiegelebene (Fläche bzw. Konstruktionsebene); nil = Ebene durch die Körpermitte.
    var mirrorReferencePlane: (origin: SIMD3<Double>, normal: SIMD3<Double>)? {
        if let mirrorFace, let plane = model.plane(of: mirrorFace) { return (plane.anchor, plane.normal) }
        if let id = mirrorConstruction, let item = model.constructions.first(where: { $0.id == id }), item.kind == .plane {
            return (item.origin, item.direction)
        }
        return nil
    }

    /// Name der festen Spiegelebene für die Karte.
    var mirrorReferenceName: String? {
        if mirrorFace != nil { return "Fläche" }
        if let id = mirrorConstruction { return model.constructions.first(where: { $0.id == id })?.name }
        return nil
    }

    func updateShellPreview() {
        guard tool == .shell, model.selection != nil else { return }
        model.previewShell(thickness: shellThickness, closed: shellClosed)
    }

    // MARK: Rückgängig per Geste

    /// Zwei Finger tippen: in der Skizze zuerst Skizzenschritte, sonst Modellschritte (wie Shapr3D).
    func undo() {
        if sketch.isActive {
            if sketch.canUndo { sketch.undo() }
            return
        }
        let name = model.lastStepName
        guard model.canUndo else { return }
        model.undo()
        afterHistoryJump()
        model.message = name.map { "Rückgängig: \($0)" } ?? "Rückgängig"
    }

    /// Drei Finger tippen: Wiederholen (nur im Modell).
    func redo() {
        guard !sketch.isActive, let name = model.nextStepName else { return }
        model.redo()
        afterHistoryJump()
        model.message = "Wiederholt: \(name)"
    }

    private func afterHistoryJump() {
        if tool != .select { tool = .select }
        measureLines = []
        measurePoints = []
        measureBodies = []
        measureFaces = []
        measureHighlight = []
        measureGuide = nil
        measureFirstNormal = nil
    }

    /// Fläche versetzen: Wert je nach Art in einen Versatz umrechnen und als Vorschau zeigen.
    /// Vorgabe beim Wählen der ersten Fläche bzw. beim Wechsel der Art: 1 mm, das jetzige Gesamtmaß bzw. der jetzige Ø.
    func defaultOffsetFaceValue() -> Double {
        guard let face = model.selection else { return 0 }
        switch offsetFaceMode {
        case .distance:
            return 1
        case .total:
            guard let plane = model.plane(of: face) else { return 0 }
            return model.extent(ofBody: face.body, along: plane.normal) ?? 0
        case .diameter:
            return model.cylinder(of: face).map { $0.radius * 2 } ?? 0
        }
    }

    /// explainsFailure: bei Fehler Grund und größten möglichen Wert nennen (bei Eingabe im Feld).
    func updateOffsetFacePreview(explainsFailure: Bool = false) {
        guard tool == .offsetFace, let face = model.selection else { return }
        var distance = offsetFaceValue
        switch offsetFaceMode {
        case .distance:
            break
        case .total:
            // Gesamtmaß des Körpers entlang der Flächennormale
            guard let plane = model.plane(of: face), let current = model.extent(ofBody: face.body, along: plane.normal) else {
                model.message = "„Gesamt“ geht mit ebenen Flächen."
                return
            }
            guard offsetFaceValue > 0 else { return }
            distance = offsetFaceValue - current
        case .diameter:
            guard let cylinder = model.cylinder(of: face) else {
                model.message = "„Durchmesser“ geht mit Zylinderflächen (Zapfen oder Bohrung)."
                return
            }
            guard offsetFaceValue > 0 else { return }
            let change = offsetFaceValue / 2 - cylinder.radius
            // Bohrung: Versatz ins Material macht sie weiter
            distance = cylinder.convex ? change : -change
        }
        model.previewOffsetFaces(distance: distance, explainsFailure: explainsFailure)
    }

    /// Pfeil für „Fläche versetzen“ an der zuerst gewählten Fläche: Normale bzw. bei Zylindern radial nach außen.
    private func refreshOffsetFaceHandle() {
        offsetFaceHandle = nil
        guard let face = model.selection,
              let center = model.mesh.centroid(of: face).map({ SIMD3<Double>($0) }) else { return }
        var direction: SIMD3<Double>
        if let plane = model.plane(of: face) {
            direction = plane.normal
        } else if let cylinder = model.cylinder(of: face) {
            direction = center - cylinder.origin
            direction -= simd_dot(direction, cylinder.axis) * cylinder.axis
            if !cylinder.convex { direction = -direction }
        } else {
            return
        }
        guard simd_length(direction) > 1e-9 else { return }
        offsetFaceHandle = (center, simd_normalize(direction))
    }

    func updateReplacePreview() {
        guard tool == .replaceFace, let target = replaceTarget else { return }
        model.previewReplaceFaces(target: target)
    }

    func updateWrapPreview() {
        guard tool == .wrap, let wrapFace, !model.selectedRegions.isEmpty else { return }
        model.previewWrap(onto: wrapFace, depth: wrapDepth, rotation: wrapRotation)
    }

    /// Bereich für Umhüllen bzw. Abdrücken dazunehmen oder herausnehmen (nur aus einer Skizze).
    private func toggleToolRegion(_ region: RegionRef) {
        if let first = model.selectedRegions.first, first.sketch != region.sketch {
            model.selectRegions([region])
        } else {
            model.toggleRegionAcrossSketches(region)
        }
    }

    /// Übersetzen von vorn: Punkte vergessen, Vorschau verwerfen.
    func resetTranslate() {
        translateStart = nil
        translateEnd = nil
        model.cancelPreview()
    }

    // MARK: Teilen, Bohrung, Druckprüfung

    /// Körper teilen: erst den Körper, dann je nach Art Werkzeugkörper bzw. Skizzenbereiche antippen.
    private func splitTapped(face: FaceRef?, edge: EdgeRef?, region: RegionRef?) {
        if splitMode == .sketch, let region {
            if splitRegions.first?.sketch != region.sketch {
                splitRegions = [region]
            } else if let index = splitRegions.firstIndex(of: region) {
                splitRegions.remove(at: index)
            } else {
                splitRegions.append(region)
            }
            updatePreview()
            return
        }
        guard let body = face?.body ?? edge?.body, model.bodies.indices.contains(body) else { return }
        if splitMode == .body, let target = model.selectedBodies.first, target != body {
            splitToolBody = body
        } else {
            model.toggleBody(body, exclusive: true)
            if splitToolBody == body { splitToolBody = nil }
        }
        updatePreview()
    }

    /// Teilen mit allen Bereichen einer gespeicherten Skizze.
    func splitWithSketch(_ index: Int) {
        guard model.sketches.indices.contains(index) else { return }
        splitRegions = model.sketches[index].regions.indices.map { RegionRef(sketch: index, region: $0) }
        if splitRegions.isEmpty { model.message = "Diese Skizze hat keine geschlossenen Bereiche." }
        updatePreview()
    }

    /// Art des Teilens wechseln: Vorschau und Werkzeug neu.
    func setSplitMode(_ mode: SplitMode) {
        splitMode = mode
        splitToolBody = nil
        splitRegions = []
        let chosen = model.selectedBodies
        model.cancelPreview()
        if !chosen.isEmpty { model.selectBodies(chosen) }
        updatePreview()
    }

    /// Bohrung setzen bzw. entfernen: Punkt rastet an Ecken, Kantenmitten und Kreismitten und liegt in der Fläche
    /// (eben oder gewölbt, SurfaceHoles.swift).
    func holeTapped(face: FaceRef?, point: SIMD3<Float>?) {
        guard let face, let point,
              let found = model.holeSpot(on: face, near: SIMD3<Double>(point), tolerance: pickTolerance) else {
            if face != nil { model.message = "An dieser Stelle ist keine Bohrung möglich." }
            return
        }
        let spot = found.point
        let reach = max(pickTolerance, (holeSpec.diameter + holeSpec.clearance) / 2)
        if let index = holePoints.firstIndex(where: { simd_distance($0.point, spot) < reach }) {
            holePoints.remove(at: index)
        } else {
            holePoints.append(HolePoint(face: face, point: spot))
        }
        updateHolePreview()
    }

    func updateHolePreview() {
        // Bohrung im Eigenschaften-Panel (HoleCommand.swift): Bezüge und Werte rechnet der Befehl
        if command != nil {
            refreshCommandPreview()
            return
        }
        guard tool == .hole else { return }
        model.previewHoles(holePoints.map { (face: $0.face, point: $0.point) }, spec: holeSpec)
    }

    func removeLastHole() {
        guard !holePoints.isEmpty else { return }
        holePoints.removeLast()
        updateHolePreview()
    }

    /// Bohrstellen setzen (Bohrung im Eigenschaften-Panel, HoleCommand.swift).
    func setHolePoints(_ points: [HolePoint]) {
        holePoints = points
    }

    /// Druckprüfung im Hintergrund (Wandstärke per Strahlen kann bei großen Netzen dauern).
    /// best = beste Ausrichtung suchen.
    func runPrintCheck(best: Bool = false) {
        guard let body = printBody, model.bodies.indices.contains(body) else {
            printReport = nil
            return
        }
        let mesh = model.mesh
        let angle = Float(printOverhangAngle), wall = Float(printMinWall), current = printUp
        printBusy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (up: SIMD3<Float>, report: PrintReport) in
                let up = best ? PrintCheck.bestOrientation(mesh: mesh, body: body, overhangAngle: angle).up : current
                return (up, PrintCheck.analyze(mesh: mesh, body: body, up: up, overhangAngle: angle, minWall: wall))
            }.value
            printBusy = false
            guard printBody == body, tool == .printCheck else { return }
            printUp = result.up
            printReport = result.report
        }
    }

    /// Werkzeuge, in denen Antippen einen Punkt auf dem Modell setzt (Fangpunkt unter dem Stift zeigen).
    var picksModelPoints: Bool {
        switch tool {
        case .translate: return !model.selectedBodies.isEmpty
        case .hole: return true
        case .construct(.plane): return planeMethod == .threePoints || planeMethod == .parallelThroughPoint
        case .construct(.axis): return axisMethod == .twoPoints || axisMethod == .normalAtPoint
        case .measure: return measureMode == .points
        default: return false
        }
    }

    /// Doppeltippen: Bereich bzw. ebene Fläche um die zuletzt verwendete Höhe extrudieren.
    func repeatLastExtrude(region: RegionRef?, face: FaceRef?) {
        guard let value = model.lastExtrudeValue else {
            model.message = "Noch keine Extrusion – erst einmal am Pfeil ziehen, dann wiederholt Doppeltippen die Höhe."
            return
        }
        // Mit Eigenschaften-Panel: Extrudieren mit der letzten Höhe öffnen (die Einzeltipps davor haben den
        // Befehl schon gestartet bzw. den Bereich umgeschaltet)
        if command == nil || command?.id == .extrude {
            var tap = CommandTap(region: region)
            if region == nil, let face, model.plane(of: face) != nil { tap.face = face }
            guard !tap.isEmpty, ModelCommands.driver(.extrude) != nil else { return }
            if command != nil { cancelCommand() }
            start(.extrude, with: tap, distance: value)
            model.message = "Letzte Höhe wiederholt: \(LengthUnit.current.format(value))"
            return
        }
        if let region {
            model.cancelPreview()
            model.resetSelection()
            model.toggleRegion(region)
            model.setRegionValue(value)
        } else if let face, model.plane(of: face) != nil {
            model.cancelPreview()
            model.resetSelection()
            model.select(face: face)
            guard model.faceHandle != nil else { return }
            model.setFaceValue(value)
        } else {
            return
        }
        model.message = "Letzte Höhe wiederholt: \(LengthUnit.current.format(value))"
    }

    /// Build 72: angetippte ebene Fläche nach unten aufs Druckbett legen (z. B. die flache Seite einer STL).
    func placePrintFaceOnBed() {
        guard let face = printFace, let plane = model.plane(of: face), face.body == printBody else {
            model.message = "Erst eine ebene Fläche des Körpers antippen."
            return
        }
        model.orientForPrint(face.body, up: -plane.normal)
        printUp = [0, 0, 1]
        printFace = nil
        runPrintCheck()
    }

    /// Gefundene Ausrichtung übernehmen: Körper drehen und aufs Druckbett (Z = 0) stellen.
    func applyPrintOrientation() {
        guard let body = printBody else { return }
        model.orientForPrint(body, up: SIMD3<Double>(printUp))
        printUp = [0, 0, 1]
        runPrintCheck()
    }

    /// „Fertig“: aktuelles Werkzeug bzw. Vorschau übernehmen.
    func done() {
        if command != nil, !sketch.isActive {
            confirmCommand()
            return
        }
        if sketch.isActive {
            // Wie Fusion 360: „Fertig“ schließt nur die laufende Eingabe ab. Die Skizze bleibt offen,
            // bis der grüne Haken „Skizzieren beenden“ getippt wird.
            if sketch.isChoosingPlane {
                chooseSketchPlane(.top)
            } else if sketch.textDeformMode != nil {
                // Text verformen bzw. am Pfad ausrichten: übernehmen und Modus beenden
                sketch.finishTextDeform()
            } else {
                sketch.finishCurrentInput()
            }
            if !sketch.isChoosingPlane { sketch.inputFinished = true }
            return
        }
        if tool == .part(.standard) {
            let firstNew = model.bodies.count
            model.commitPreview()
            tool = .select
            if model.bodies.indices.contains(firstNew), model.bodies[firstNew].effectiveStandardPart != nil {
                model.selectBodies(Array(firstNew..<model.bodies.count))
                activate(.move)
            } else {
                model.resetSelection()
            }
            return
        }
        switch tool {
        case .boolean(let kind):
            applyBooleanTool(kind)
        case .move where model.movingSketch != nil:
            if let index = model.movingSketch { model.translateSketch(index, by: model.moveOffset) }
        case .construct(let kind):
            createConstruction(kind)
        case .scaleSketch:
            if let index = model.selectedRegions.first?.sketch { model.scaleSketch(index, by: sketchScaleFactor) }
        default:
            model.commitPreview()
        }
        tool = .select
        model.resetSelection()
    }

    /// „Abbrechen“: Vorschau verwerfen, zurück zur Auswahl.
    func cancel() {
        if command != nil, !sketch.isActive {
            cancelCommand()
            return
        }
        if sketch.isActive {
            // Verwirft nur die laufende Eingabe; die Skizze bleibt offen (Ende nur über den grünen Haken).
            // Vor der Ebenenwahl gibt es noch nichts zu verlieren: dann zurück ins Modell.
            if sketch.isChoosingPlane {
                endSketch()
            } else if sketch.textDeformMode != nil {
                // Text verformen bzw. am Pfad ausrichten: Stand vor dem Modus wiederherstellen
                sketch.cancelTextDeform()
            } else {
                sketch.cancelCurrentInput()
            }
            return
        }
        if tool == .section { section = nil }
        model.cancelPreview()
        model.resetSelection()
        tool = .select
    }

    /// Ob „Abbrechen/Fertig“ angezeigt werden.
    var showsDoneBar: Bool {
        // Skizze: erst zeigen, wenn in dieser Sitzung gezeichnet/geändert wurde (vorher nur Ablenkung).
        // Bei der Ebenenwahl bleibt „Abbrechen“ der Weg zurück ins Modell.
        if sketch.isActive { return sketch.isChoosingPlane || (sketch.hasSessionChanges && !sketch.inputFinished) }
        // Offener Befehl: OK/Abbrechen im Panel bzw. in der Ecke (CornerConfirm.swift)
        if command != nil { return false }
        return tool != .select || model.hasPreview
    }

    var canFinish: Bool {
        if sketch.isActive { return true }
        switch tool {
        // Build 90 (Kai): „Fertig“ beim Verschieben ging nicht, solange keine Vorschau offen war (Drehen ±90°,
        // Größe usw. werden sofort übernommen) – jetzt schließt es das Werkzeug immer
        case .move where model.movingSketch == nil: return true
        case .boolean: return model.selectedBodies.count > 1
        case .color, .construct, .measure, .section, .canvas, .offsetEdges, .printCheck, .meshSculpt: return true
        case .translate: return model.hasPreview
        case .move where model.movingSketch != nil: return model.moveOffset != .zero
        case .scaleSketch: return !model.selectedRegions.isEmpty
        default: return model.hasPreview
        }
    }

    // MARK: Antippen im Viewport

    /// Tippen im Modellierbereich (nicht im Skizzenmodus).
    func tapped(face tappedFace: FaceRef?, edge: EdgeRef?, region: RegionRef? = nil, point: SIMD3<Float>? = nil) {
        model.message = nil
        // Build 83: Normteil in eine Bohrung zentrieren bzw. Mutter/Scheibe auf eine Schraube setzen
        if centersSelectedPart, model.selectedBodies.count == 1, let source = model.selectedBodies.first {
            if model.centerPartInHole(source, face: tappedFace, edge: edge, point: point.map { SIMD3<Double>($0) }) {
                centersSelectedPart = false
            }
            return
        }
        if mountStage != .off, model.selectedBodies.count == 1, let source = model.selectedBodies.first {
            switch mountStage {
            case .pickScrew:
                if let body = edge?.body ?? tappedFace?.body, model.bodies.indices.contains(body),
                   model.bodies[body].effectiveStandardPart?.kind.isScrew == true, body != source {
                    mountStage = .pickFace(screw: body)
                    model.message = "Jetzt die Fläche antippen, auf der das Teil aufliegen soll."
                } else {
                    model.message = "Bitte die Schraube antippen."
                }
            case .pickFace(let screw):
                if let face = tappedFace, model.mountPart(source, onScrew: screw, face: face) {
                    mountStage = .off
                } else if tappedFace == nil {
                    model.message = "Bitte eine ebene Fläche antippen."
                }
            case .off:
                break
            }
            return
        }
        // Ein Normteil wird durch einen Tipp als Einheit gewählt. Ein noch offener Befehl darf
        // seine Kanten nicht zuerst als Rundungs- oder Fasenkanten übernehmen.
        let partBody = [edge?.body, tappedFace?.body].compactMap { $0 }.first {
            model.bodies.indices.contains($0) && model.bodies[$0].effectiveStandardPart != nil
        }
        if let partBody, command != nil || tool == .select {
            if command != nil { cancelCommand() }
            showsPartSurface = false
            placesSelectedScrew = false
            model.selectBodies([partBody])
            activate(.move)
            return
        }
        // Offener Befehl (SolidCraft): der Pick geht ins aktive Auswahlfeld. Befehle mit eigenen Antipp-Regeln
        // (ModelCommands.legacyTapIDs: Messen, Konstruieren …) laufen über den bisherigen Weg, danach zeigt das Panel
        // den neuen Stand.
        let legacyCommand = command.map { ModelCommands.usesLegacyTaps($0) } ?? false
        if command != nil, !legacyCommand {
            commandTapped(face: tappedFace, edge: edge, region: region, point: point)
            return
        }
        defer { if legacyCommand { refreshCommandPreview() } }
        // Während einer Vorschau zeigt das Netz die Vorschaukörper mit anderen Flächennummern: für Werkzeuge,
        // die Flächen der echten Körper sammeln, die passende echte Fläche unter dem Punkt suchen
        var face = tappedFace
        switch tool {
        case .shell, .offsetFace, .replaceFace, .wrap, .imprint, .mirror, .hole, .split:
            face = tappedFace.flatMap { model.originalFace($0, near: point) }
        default:
            break
        }
        if tool == .move, placesSelectedScrew, let source = model.selectedBodies.first,
           model.selectedBodies.count == 1, let face, let point {
            if model.placeScrew(source, on: face, at: SIMD3<Double>(point),
                                anchor: screwFaceAnchor, offset: screwFaceOffset) {
                placesSelectedScrew = false
            }
            return
        }
        switch tool {
        case .pattern, .scale, .align:
            guard let body = face?.body ?? edge?.body else { return }
            model.toggleBody(body)
            updatePreview()
        case .split:
            splitTapped(face: face, edge: edge, region: region)
        case .revolve, .sweep, .scaleSketch:
            // Sweep: Körperkanten antippen bilden den Pfad (wie SketchUp „Folge mir“)
            if tool == .sweep, region == nil, let edge {
                sweepEdgeTapped(edge)
                return
            }
            guard let region else { return }
            if tool == .scaleSketch || model.selectedRegions.first?.sketch != region.sketch {
                model.selectRegions([region])
            } else {
                model.toggleRegionAcrossSketches(region)
            }
            updatePreview()
        case .loft:
            guard let region else { return }
            model.toggleRegionAcrossSketches(region)
            updatePreview()
        case .measure:
            measure(face: face, edge: edge, point: point)
        case .construct(let kind):
            constructTapped(kind, face: face, edge: edge, point: point)
        case .hole:
            holeTapped(face: face, point: point)
        case .meshSculpt where form.isActive:
            // Build 180: Freiform – Element des Käfigs wählen bzw. andere Freiform übernehmen
            form.tapped(body: face?.body ?? edge?.body, point: point.map { SIMD3<Double>($0) }, model: model)
        case .meshSculpt:
            if sculpt.mode == .recognize {
                // Build 73: Rundung bzw. Bohrung antippen (MeshRounds.swift)
                if let body = face?.body ?? edge?.body, let point {
                    sculpt.recognize(body: body, at: SIMD3<Double>(point), model: model)
                }
            } else if let body = face?.body ?? edge?.body {
                sculpt.choose(body, model: model)
            }
        case .printCheck:
            guard let body = face?.body ?? edge?.body else { return }
            if body != printBody { printUp = [0, 0, 1] }
            printBody = body
            printFace = face.flatMap { model.plane(of: $0) != nil ? $0 : nil }
            runPrintCheck()
        case .section:
            if let face, model.plane(of: face) != nil { section?.plane = .face(face) }
        case .offsetEdges:
            if let face { offsetFaceEdges(face) }
        case .offsetFace:
            guard let face else { return }
            let first = model.selection == nil
            model.toggleFace(face, commitsPreview: false)
            refreshOffsetFaceHandle()
            if first || offsetFaceValue == 0 { offsetFaceValue = defaultOffsetFaceValue() }
            updateOffsetFacePreview()
        case .replaceFace:
            guard let face else { return }
            if pickingReplaceTarget {
                guard model.plane(of: face) != nil else {
                    model.message = "Die Zielfläche muss eben sein."
                    return
                }
                model.cancelPreview()
                replaceTarget = face
                pickingReplaceTarget = false
            } else {
                model.toggleFace(face, commitsPreview: false)
                // Erste Fläche gewählt: als Nächstes die Zielfläche (wie Shapr3D); weitere Flächen über „Flächen“
                if replaceTarget == nil, model.selectedFaces.count == 1 { pickingReplaceTarget = true }
            }
            updateReplacePreview()
        case .wrap:
            if let region {
                toggleToolRegion(region)
            } else if let face, model.cylinder(of: face) != nil {
                wrapFace = face
            } else if face != nil {
                model.message = "Für das Umhüllen eine Zylinderfläche antippen."
            }
            updateWrapPreview()
        case .imprint:
            if let region, model.selectedRegions.isEmpty || model.selectedRegions.first?.sketch == region.sketch
                || face == nil {
                toggleToolRegion(region)
            } else if let face {
                model.previewImprint(onto: face.body)
            }
        case .translate:
            let body = face?.body ?? edge?.body
            if model.selectedBodies.isEmpty || (translateStart == nil && body.map { !model.selectedBodies.contains($0) } ?? false) {
                if let body { model.toggleBody(body) }
                return
            }
            guard let point else { return }
            let snapped = model.snappedModelPoint(SIMD3<Double>(point), tolerance: pickTolerance)
            if translateStart == nil || translateEnd != nil {
                model.cancelPreview()
                translateStart = snapped
                translateEnd = nil
            } else if let start = translateStart {
                translateEnd = snapped
                model.setMoveOffset(snapped - start)
            }
        case .canvas:
            break
        case .select:
            // Vorhandene Rundung bzw. Fase antippen übernimmt ihren Wert für die gewählten Kanten
            if edge == nil, let face, model.adoptBlend(from: face) { return }
            if extrudeToTapped(point, face: face, region: region) { return }
            if selectsBodies || !model.selectedBodies.isEmpty, let body = face?.body ?? edge?.body {
                // Körperauswahl (z. B. per Rahmen): Antippen nimmt Körper hinzu bzw. heraus
                model.toggleBody(body)
            } else if let edge {
                model.toggleEdge(edge)
            } else if let region, ModelCommands.driver(.extrude) != nil {
                // ★ Shapr3D: Bereich antippen zeigt sofort den Pfeil – und öffnet rechts das Extrudieren-Panel
                start(.extrude, with: CommandTap(region: region, point: point.map { SIMD3<Double>($0) }), distance: 0)
            } else if let region {
                model.toggleRegion(region)
            } else if let face, model.selection == nil, model.plane(of: face) != nil,
                      ModelCommands.driver(.extrude) != nil {
                // Ebene Fläche antippen: Extrudieren (Press Pull) mit Panel, Pfeil wie gewohnt
                start(.extrude, with: CommandTap(face: face, point: point.map { SIMD3<Double>($0) }), distance: 0)
            } else if let face {
                // Weitere ebene Fläche antippen nimmt sie dazu (gemeinsam extrudieren), erneut antippen nimmt sie heraus
                if model.selection != nil, model.faceHandle != nil, model.plane(of: face) != nil {
                    model.toggleFace(face)
                } else {
                    model.select(face: face)
                }
            } else {
                model.clearSelection()
            }
        case .mirror where mirrorPicksFace:
            guard let face, model.plane(of: face) != nil else {
                model.message = "Für die Spiegelebene eine ebene Fläche antippen."
                return
            }
            mirrorFace = face
            mirrorConstruction = nil
            mirrorPicksFace = false
            updateMirrorPreview()
        case .boolean, .move, .mirror, .color:
            let selectedPartEdge = (edge?.body).flatMap { candidate in
                model.bodies.indices.contains(candidate) && model.bodies[candidate].effectiveStandardPart != nil
                    ? candidate : nil
            }
            guard let body = tool == .move ? (selectedPartEdge ?? face?.body ?? edge?.body)
                : (face?.body ?? edge?.body) else { return }
            if tool == .move, model.selectedBodies == [body],
               model.bodies.indices.contains(body), model.bodies[body].effectiveStandardPart != nil { return }
            showsPartSurface = false
            placesSelectedScrew = false
            model.toggleBody(body, exclusive: tool == .move)
            updateMirrorPreview()
            if case .boolean = tool { updatePreview() }
        case .mold:
            moldTapped(face?.body ?? edge?.body)
        case .shell:
            guard let face else { return }
            if shellClosed {
                model.cancelPreview()
                model.select(face: face)
            } else if model.selection?.body == face.body {
                // Weitere Flächen desselben Körpers bleiben ebenfalls offen (wie Shapr3D, mehrere Flächen)
                model.toggleFace(face, commitsPreview: false)
            } else {
                model.cancelPreview()
                model.selectForTool(face)
            }
            updateShellPreview()
        case .insert:
            break
        case .part(let kind):
            partTapped(kind, face: tappedFace, point: point)
        }
    }

    // MARK: Vorschau der neuen Werkzeuge

    /// Vorschau des aktiven Werkzeugs mit den aktuellen Einstellungen neu berechnen.
    func updatePreview() {
        // Alte Karten-Bausteine (z. B. Loft-Führungen) während eines offenen Befehls: der Befehl rechnet. Befehle,
        // die ganz über das bisherige Werkzeug laufen (ModelCommands.legacyTapIDs), rechnen wie bisher.
        if let command, !ModelCommands.usesLegacyTaps(command) {
            refreshCommandPreview()
            return
        }
        updateToolPreview()
    }

    /// Vorschau des bisherigen Werkzeugs (tool) rechnen – auch aus einem Befehlstreiber heraus (z. B. Skalieren),
    /// ohne über refreshCommandPreview wieder im Treiber zu landen.
    func updateToolPreview() {
        switch tool {
        case .pattern(.linear):
            guard let axis = model.resolve(patternAxis) else { return }
            let second = patternCount2 > 1 ? model.resolve(patternAxis2) : nil
            model.previewLinearPattern(count: patternCount, spacing: patternSpacing, direction: axis.direction,
                                       count2: second == nil ? 1 : patternCount2, spacing2: patternSpacing2,
                                       direction2: second?.direction ?? [0, 1, 0])
        case .pattern(.circular):
            guard let axis = model.resolve(patternAxis) else { return }
            model.previewCircularPattern(count: patternCount, angle: patternAngle, axisOrigin: axis.origin,
                                         axis: axis.direction)
        case .scale:
            // Sinnvoll begrenzen (0,01–100): riesige Faktoren lassen den Körper die Kamera verschlucken
            let wanted: SIMD3<Double> = scaleUniform ? SIMD3(repeating: scaleFactors.x) : scaleFactors
            let factors: SIMD3<Double> = wanted.clamped(lowerBound: SIMD3(repeating: Self.scaleRange.lowerBound),
                                                        upperBound: SIMD3(repeating: Self.scaleRange.upperBound))
            if factors != wanted { scaleFactors = factors }
            model.previewScale(factors: factors)
        case .align:
            model.previewAlign(alignModes)
        case .boolean(let kind):
            updateBooleanPreview(kind)
        case .mold:
            updateMoldPreview()
        case .revolve:
            guard let axis = model.resolve(revolveAxis, sketch: model.selectedRegions.first?.sketch) else {
                if !model.selectedRegions.isEmpty { model.message = "Drehachse wählen." }
                return
            }
            model.previewRevolve(axisOrigin: axis.origin, axis: axis.direction, degrees: revolveAngle, mode: solidMode)
        case .sweep:
            if !parts.sweepEdges.isEmpty {
                model.previewSweep(alongEdges: parts.sweepEdges, mode: solidMode)
            } else {
                model.previewSweep(pathSketch: sweepPath, mode: solidMode)
            }
        case .loft:
            model.previewLoft(mode: solidMode, settings: loft)
        case .split:
            guard let body = model.selectedBodies.first else { return }
            switch splitMode {
            case .plane:
                guard let plane = model.resolve(splitPlane) else { return }
                var origin = plane.origin
                if case .world = splitPlane, let center = model.center(ofBody: body) { origin = center }
                model.previewSplit(origin: origin + plane.normal * splitOffset, normal: plane.normal)
            case .body:
                guard let toolBody = splitToolBody, toolBody != body, model.bodies.indices.contains(toolBody) else { return }
                model.previewSplit(tool: model.bodies[toolBody].shape)
            case .sketch:
                guard !splitRegions.isEmpty else { return }
                guard let prism = model.throughPrism(regions: splitRegions) else {
                    model.message = "Aus diesen Skizzenbereichen lässt sich kein Werkzeug bilden."
                    return
                }
                model.previewSplit(tool: prism)
            }
        default:
            break
        }
    }

    /// Clip-Ebene der Schnittansicht: Normale und Abstand (alles mit dot(n, p) > d wird ausgeblendet).
    var clipPlane: (normal: SIMD3<Double>, distance: Double)? {
        if sketch.isActive, !sketch.isChoosingPlane {
            guard sketchSection else { return nil }
            let plane = sketch.plane
            return (plane.normal, simd_dot(plane.normal, plane.origin) + 1e-3)
        }
        guard let section, let plane = sectionPlane else { return nil }
        let normal = section.flipped ? -plane.normal : plane.normal
        let origin = plane.origin + plane.normal * section.offset
        return (normal, simd_dot(normal, origin))
    }

    /// Build 125: wirksame Schnitt-Bezugsebene (Versatz 0) – Bezugsebene oder am Drehring geneigt
    var sectionPlane: (origin: SIMD3<Double>, normal: SIMD3<Double>)? {
        guard let section else { return nil }
        if let normal = section.tiltNormal, let base = section.tiltBase { return (base, simd_normalize(normal)) }
        guard let plane = model.resolve(section.plane) else { return nil }
        return (plane.origin, simd_normalize(plane.normal))
    }

    /// Neigung der Schnittebene gegenüber der Bezugsebene in Grad (nil = nicht geneigt)
    var sectionTiltDegrees: Double? {
        guard let section, let normal = section.tiltNormal, let plane = model.resolve(section.plane) else { return nil }
        let cosine = min(1, abs(simd_dot(simd_normalize(normal), simd_normalize(plane.normal))))
        let degrees = acos(cosine) * 180 / .pi
        return degrees < 0.05 ? nil : degrees
    }

    /// Neigung zurücksetzen (Schnitt wieder parallel zur Bezugsebene)
    func resetSectionTilt() {
        guard var current = section else { return }
        if let plane = model.resolve(current.plane), let base = current.tiltBase, let normal = current.tiltNormal {
            // Lage des Schnitts ungefähr halten: Drehpunkt auf die Bezugsnormale projizieren
            let point = base + simd_normalize(normal) * current.offset
            current.offset = simd_dot(point - plane.origin, simd_normalize(plane.normal))
        }
        current.tiltNormal = nil
        current.tiltBase = nil
        current.tiltStart = nil
        section = current
    }

    // MARK: Rahmenauswahl und Vereinigen

    /// Werkzeuge, in denen ein Rahmen Körper wählt.
    var acceptsBoxSelection: Bool {
        // Build 211 (Kai: „ziehe mit dem Stift neben dem Generator ein Feld auf, verschwinden die Bauteile“): solange
        // ein Generator offen ist, wählt ein Rahmen nichts – er verwarf sonst die Vorschau (leerer Rahmen) oder
        // übernahm sie ungefragt (Rahmen über einem Körper). Ziehen dreht dann die Ansicht.
        if let running = command, running.id.isGenerator || running.id == .closure { return false }
        return !sketch.isActive && (tool == .select || tool.collectsBodies)
    }

    /// Ergebnis eines Auswahlrahmens.
    func boxSelected(_ bodies: [Int], crossing: Bool) {
        guard acceptsBoxSelection else { return }
        guard !bodies.isEmpty else {
            model.resetSelection()
            model.message = crossing ? "Kein Körper berührt den Rahmen."
                : "Kein Körper ganz im Rahmen. Von rechts nach links ziehen wählt auch angeschnittene Körper."
            return
        }
        // Boolesche Vorschau verwerfen statt übernehmen (selectBodies übernimmt eine offene Vorschau)
        if case .boolean = tool { model.dropPreview() }
        model.selectBodies(bodies)
        showsPartSurface = false
        placesSelectedScrew = false
        if tool == .select, bodies.count == 1, model.bodies.indices.contains(bodies[0]),
           model.bodies[bodies[0]].effectiveStandardPart != nil {
            activate(.move)
            return
        }
        model.message = nil
        updatePreview()
        updateMirrorPreview()
    }

    /// Alle gewählten Körper zu einem verschmelzen (boolesche Vereinigung).
    func mergeSelectedBodies() {
        combineSelectedBodies(.union)
    }

    /// Boolesche Verknüpfung der gewählten Körper: der zuerst gewählte ist das Ziel, die übrigen die Werkzeuge
    /// (Vereinigen verschmilzt alle, Abziehen schneidet die übrigen heraus, Schneiden behält die Überlappung).
    func combineSelectedBodies(_ kind: BooleanKind) {
        let chosen = model.selectedBodies
        guard let target = chosen.first, chosen.count > 1 else {
            model.message = "Mindestens zwei Körper wählen: Rahmen aufziehen, „Körper wählen“ einschalten oder im Ebenen-Browser antippen."
            return
        }
        let before = model.bodies.count
        let revision = model.revision
        model.applyBoolean(kind, target: target, tools: Array(chosen.dropFirst()), keepTools: booleanKeepsTools)
        guard model.bodies.count < before || (booleanKeepsTools && model.revision != revision) else { return }
        let result = booleanKeepsTools ? target : target - chosen.dropFirst().filter { $0 < target }.count
        model.resetSelection()
        model.selectBodies([result])
        switch kind {
        case .union: model.message = "\(chosen.count) Körper zu einem vereinigt."
        case .subtract: model.message = "\(chosen.count - 1) Körper vom ersten abgezogen."
        case .intersect: model.message = "Nur die Überlappung der \(chosen.count) Körper bleibt."
        }
    }

    /// Wie „Bis Objekt“ in Fusion 360: Sind Skizzenbereiche gewählt, setzt Antippen einer parallelen ebenen
    /// Fläche (z. B. der Deckfläche eines extrudierten Körpers) die Höhe genau bis dorthin – auch ohne vorher
    /// am Pfeil zu ziehen. Läuft schon eine Extrusion, zählt jede angetippte Fläche oder Kante.
    private func extrudeToTapped(_ point: SIMD3<Float>?, face: FaceRef?, region: RegionRef?) -> Bool {
        guard let point else { return false }
        // Ein Bereich in derselben Ebene wird wie gewohnt dazugewählt; liegt er (bzw. eine Skizze auf der
        // angetippten Fläche) höher oder tiefer, gibt er die Höhe vor. Früher schluckte jeder getroffene
        // Skizzenbereich das Antippen, sobald auf Körperflächen skizziert worden war.
        if let region, model.selectedRegions.contains(region) { return false }
        let target = SIMD3<Double>(point)
        func extent(from handle: (origin: SIMD3<Double>, direction: SIMD3<Double>)) -> Double? {
            guard simd_length(handle.direction) > 1e-12 else { return nil }
            let raw = simd_dot(target - handle.origin, simd_normalize(handle.direction))
            let rounded = (raw * 10_000).rounded() / 10_000
            return abs(rounded) > 1e-4 ? rounded : nil
        }
        func report(_ value: Double) {
            model.message = "Bis zur angetippten Stelle: \(LengthUnit.current.format(value))"
        }
        if !model.selectedRegions.isEmpty, let handle = model.regionHandle, model.regionExtent == .toObject {
            // Fusion 360 „Bis Objekt“: jede angetippte Fläche, Kante oder Skizze gibt die Höhe vor (plus Versatz)
            if let region, model.selectedRegions.first?.sketch == region.sketch { return false }
            guard let value = extent(from: handle) else { return false }
            let target = value + (value >= 0 ? 1 : -1) * model.regionExtentOffset
            model.setRegionValue(target)
            report(target)
            return true
        }
        if !model.selectedRegions.isEmpty, let handle = model.regionHandle {
            if let region {
                // Bereich einer parallelen Skizze in anderer Höhe
                guard model.sketches.indices.contains(region.sketch),
                      abs(simd_dot(simd_normalize(model.sketches[region.sketch].plane.normal),
                                   simd_normalize(handle.direction))) > 0.999 else { return false }
            } else if model.regionValue == 0 {
                // Noch nicht gezogen: nur parallele ebene Flächen, sonst wählt Antippen wie gewohnt
                guard let face, let plane = model.plane(of: face),
                      abs(simd_dot(simd_normalize(plane.normal), simd_normalize(handle.direction))) > 0.999 else {
                    return false
                }
            }
            guard let value = extent(from: handle) else { return false }
            model.setRegionValue(value)
            report(value)
            return true
        }
        if region == nil, model.faceValue != 0, let handle = model.faceHandle, face != model.selection,
           let value = extent(from: handle) {
            model.setFaceValue(value)
            report(value)
            return true
        }
        return false
    }

    /// „Achse senkrecht“ aus der Kontextleiste: Achse sofort durch die Flächenmitte entlang der Normale.
    func createNormalAxis() {
        guard let face = model.selection, let plane = model.plane(of: face) else {
            model.message = "Für „Achse senkrecht“ eine ebene Fläche antippen."
            return
        }
        let center = model.mesh.centroid(of: face).map { SIMD3<Double>($0) } ?? plane.anchor
        model.addConstruction(.axis, origin: center, direction: plane.normal)
        let name = model.constructions.last?.name ?? "Achse"
        model.message = "\(name) erstellt (senkrecht durch die Flächenmitte) – zu finden unter Ebenen › Konstruktion."
    }

    /// Achse, die „Fertig“ im Konstruieren-Werkzeug erstellen würde (Vorschau im Viewport).
    var pendingAxis: (origin: SIMD3<Double>, direction: SIMD3<Double>)? {
        guard tool == .construct(.axis) else { return nil }
        switch axisMethod {
        case .pick, .cylinder:
            if let custom = constructCustomAxis { return (custom.origin, custom.direction) }
            return axisMethod == .pick ? model.resolve(constructAxis) : nil
        case .twoPoints:
            guard constructPoints.count == 2, simd_distance(constructPoints[0], constructPoints[1]) > 1e-6 else { return nil }
            return (constructPoints[0], simd_normalize(constructPoints[1] - constructPoints[0]))
        case .twoPlanes:
            guard constructPlanes.count == 2 else { return nil }
            return Self.intersection(constructPlanes[0], constructPlanes[1])
        case .normalAtPoint:
            if let custom = constructCustomAxis { return (custom.origin, custom.direction) }
            return nil
        }
    }

    /// Ebene, die „Fertig“ im Konstruieren-Werkzeug erstellen würde (Vorschau im Viewport).
    var pendingPlane: (origin: SIMD3<Double>, normal: SIMD3<Double>)? {
        guard tool == .construct(.plane) else { return nil }
        switch planeMethod {
        case .offset:
            guard let reference = model.resolve(constructReference) else { return nil }
            return (reference.origin + reference.normal * constructOffset, reference.normal)
        case .midplane:
            guard constructPlanes.count == 2 else { return nil }
            return Self.midplane(constructPlanes[0], constructPlanes[1])
        case .threePoints:
            guard constructPoints.count == 3 else { return nil }
            let p = constructPoints
            let normal = simd_cross(p[1] - p[0], p[2] - p[0])
            guard simd_length(normal) > 1e-9 else { return nil }
            return ((p[0] + p[1] + p[2]) / 3, simd_normalize(normal))
        case .normalToEdge:
            guard let edge = constructEdge else { return nil }
            let t = min(max(constructEdgePosition, 0), 100) / 100
            return (edge.a + (edge.b - edge.a) * t, simd_normalize(edge.b - edge.a))
        case .edgeAngle:
            guard let edge = constructEdge, let reference = model.resolve(constructReference) else { return nil }
            let d = simd_normalize(edge.b - edge.a)
            // 0° = Ebene durch die Kante, parallel zur Bezugsebene (soweit möglich); gedreht um die Kante
            let flat = reference.normal - simd_dot(reference.normal, d) * d
            guard simd_length(flat) > 1e-9 else { return nil }
            let rotation = simd_quatd(angle: constructAngle * .pi / 180, axis: d)
            return ((edge.a + edge.b) / 2, rotation.act(simd_normalize(flat)))
        case .parallelThroughPoint:
            guard let reference = model.resolve(constructReference), let point = constructPoints.last else { return nil }
            return (point, simd_normalize(reference.normal))
        case .onCurve:
            guard let curve = constructCurvePoint else { return nil }
            return (curve.point, curve.tangent)
        }
    }

    /// Mittelebene zweier Ebenen: parallel genau in der Mitte, sonst die winkelhalbierende Ebene.
    static func midplane(_ a: (origin: SIMD3<Double>, normal: SIMD3<Double>),
                         _ b: (origin: SIMD3<Double>, normal: SIMD3<Double>)) -> (origin: SIMD3<Double>, normal: SIMD3<Double>)? {
        let n1 = simd_normalize(a.normal)
        var n2 = simd_normalize(b.normal)
        if simd_dot(n1, n2) < 0 { n2 = -n2 }
        if simd_dot(n1, n2) > 0.9999 {
            let distance = simd_dot(b.origin - a.origin, n1)
            return (a.origin + n1 * distance / 2, n1)
        }
        // Punkte gleichen Abstands: (n1 − n2) · x = n1 · o1 − n2 · o2
        let difference = n1 - n2
        let length = simd_length(difference)
        guard length > 1e-9 else { return nil }
        let normal = difference / length
        let c = (simd_dot(n1, a.origin) - simd_dot(n2, b.origin)) / length
        let middle = (a.origin + b.origin) / 2
        return (middle - normal * (simd_dot(normal, middle) - c), normal)
    }

    /// Schnittgerade zweier Ebenen (nil bei parallelen Ebenen); Punkt nahe der Mitte der beiden Ursprünge.
    static func intersection(_ a: (origin: SIMD3<Double>, normal: SIMD3<Double>),
                             _ b: (origin: SIMD3<Double>, normal: SIMD3<Double>)) -> (origin: SIMD3<Double>, direction: SIMD3<Double>)? {
        let n1 = simd_normalize(a.normal), n2 = simd_normalize(b.normal)
        let d = simd_cross(n1, n2)
        let lengthSquared = simd_length_squared(d)
        guard lengthSquared > 1e-10 else { return nil }
        let c1 = simd_dot(n1, a.origin), c2 = simd_dot(n2, b.origin)
        let point = (c1 * simd_cross(n2, d) + c2 * simd_cross(d, n1)) / lengthSquared
        let direction = simd_normalize(d)
        let middle = (a.origin + b.origin) / 2
        return (point + direction * simd_dot(middle - point, direction), direction)
    }

    /// Angetippte Punkte, Flächen und Kanten des Konstruieren-Werkzeugs vergessen.
    func resetConstructPicks() {
        constructPlanes = []
        constructPoints = []
        constructEdge = nil
        constructCurvePoint = nil
        if axisMethod != .pick { constructCustomAxis = nil }
    }

    private func constructTapped(_ kind: ConstructionKind, face: FaceRef?, edge: EdgeRef?, point: SIMD3<Float>?) {
        func addPlane(of face: FaceRef?) {
            guard let face, let plane = model.plane(of: face) else {
                model.message = "Ebene Flächen antippen."
                return
            }
            let entry = (origin: model.mesh.centroid(of: face).map { SIMD3<Double>($0) } ?? plane.anchor, normal: plane.normal)
            constructPlanes = constructPlanes.count >= 2 ? [entry] : constructPlanes + [entry]
        }
        func addPoint(limit: Int) {
            guard let point else { return }
            let snapped = model.snappedModelPoint(SIMD3<Double>(point), tolerance: pickTolerance)
            constructPoints = constructPoints.count >= limit ? [snapped] : constructPoints + [snapped]
        }
        switch kind {
        case .plane:
            switch planeMethod {
            case .offset:
                if let face, model.plane(of: face) != nil {
                    // Neue Bezugsfläche: direkt darauf (Abstand 0), Versatz nur auf Wunsch
                    if constructReference != .face(face) { constructOffset = 0 }
                    constructReference = .face(face)
                } else if face != nil {
                    model.message = "Für eine Ebene eine ebene Fläche antippen."
                }
            case .midplane:
                addPlane(of: face)
            case .threePoints:
                addPoint(limit: 3)
            case .parallelThroughPoint:
                // Erst eine ebene Fläche als Bezug (oder Standardebene im Fenster), dann den Punkt
                if let face, model.plane(of: face) != nil, constructPoints.isEmpty, case .world = constructReference {
                    constructReference = .face(face)
                    model.message = "Bezug gewählt – jetzt den Punkt antippen, durch den die Ebene laufen soll."
                } else {
                    addPoint(limit: 1)
                }
            case .onCurve:
                guard let edge, let point else {
                    model.message = "Eine Kante (auch gebogen) an der gewünschten Stelle antippen."
                    return
                }
                let raw = SIMD3<Double>(point)
                var best: (distance: Double, point: SIMD3<Double>, tangent: SIMD3<Double>)?
                for line in model.edgePolylines(edge) where line.count > 1 {
                    for k in 1..<line.count {
                        let a = line[k - 1], b = line[k]
                        let d = b - a
                        let lengthSquared = simd_length_squared(d)
                        guard lengthSquared > 1e-12 else { continue }
                        let t = min(max(simd_dot(raw - a, d) / lengthSquared, 0), 1)
                        let foot = a + d * t
                        let distance = simd_distance(foot, raw)
                        if distance < (best?.distance ?? .infinity) { best = (distance, foot, simd_normalize(d)) }
                    }
                }
                if let best { constructCurvePoint = (best.point, best.tangent) }
            case .normalToEdge, .edgeAngle:
                if let edge, let line = straightEdge(edge) {
                    constructEdge = line
                } else if planeMethod == .edgeAngle, let face, model.plane(of: face) != nil {
                    constructReference = .face(face)
                } else {
                    model.message = "Eine gerade Kante antippen."
                }
            }
        case .axis:
            switch axisMethod {
            case .pick:
                if let edge, let line = straightEdge(edge) {
                    constructCustomAxis = AxisSpec(origin: line.a, direction: simd_normalize(line.b - line.a), name: "Kante")
                } else if let face {
                    setCustomAxis(normalOf: face)
                }
            case .twoPoints:
                addPoint(limit: 2)
            case .twoPlanes:
                addPlane(of: face)
            case .cylinder:
                guard let face, let cylinder = model.cylinder(of: face) else {
                    model.message = "Eine Zylinderfläche antippen (Zapfen oder Bohrung)."
                    return
                }
                constructCustomAxis = AxisSpec(origin: cylinder.origin, direction: cylinder.axis, name: "Zylinderachse")
            case .normalAtPoint:
                guard let face, let plane = model.plane(of: face), let point else {
                    model.message = "Eine ebene Fläche an der gewünschten Stelle antippen."
                    return
                }
                let snapped = model.snappedModelPoint(SIMD3<Double>(point), tolerance: pickTolerance)
                constructCustomAxis = AxisSpec(origin: snapped, direction: simd_normalize(plane.normal),
                                               name: "Flächennormale")
            }
        case .point:
            // Build 105 (Kai): fängt an Ecken, Kantenmitten, Kreismitten und am Ursprung; sonst Raster (1 mm)
            guard let point else { return }
            let raw = SIMD3<Double>(point)
            var keys = model.modelKeyPoints()
            keys.append(.zero)
            let reach = max(pickTolerance * 2, 0.5)
            if let nearest = keys.min(by: { simd_distance($0, raw) < simd_distance($1, raw) }),
               simd_distance(nearest, raw) <= reach {
                constructPoint = nearest
                model.message = "Gefangen: \(Self.pointText(nearest))"
            } else if face == nil, edge == nil {
                let step = 1.0
                constructPoint = SIMD3((raw.x / step).rounded() * step, (raw.y / step).rounded() * step, 0)
            } else {
                constructPoint = raw
            }
        }
    }

    static func pointText(_ p: SIMD3<Double>) -> String {
        let f = { (v: Double) in v.formatted(.number.precision(.fractionLength(0...2))) }
        return "X \(f(p.x)) · Y \(f(p.y)) · Z \(f(p.z))"
    }

    /// Anfang und Ende einer Kante (nil bei geschlossenen Kanten wie Kreisen).
    private func straightEdge(_ edge: EdgeRef) -> (a: SIMD3<Double>, b: SIMD3<Double>)? {
        let points = model.edgePolylines(edge).flatMap { $0 }
        guard let a = points.first, let b = points.last, simd_distance(a, b) > 1e-6 else { return nil }
        return (a, b)
    }

    private func setCustomAxis(normalOf face: FaceRef) {
        guard let plane = model.plane(of: face) else { return }
        let center = model.mesh.centroid(of: face).map { SIMD3<Double>($0) } ?? plane.anchor
        constructCustomAxis = AxisSpec(origin: center, direction: plane.normal, name: "Flächennormale")
    }

    private func createConstruction(_ kind: ConstructionKind) {
        switch kind {
        case .plane:
            guard let plane = pendingPlane else { return }
            model.addConstruction(.plane, origin: plane.origin, direction: plane.normal)
        case .axis:
            guard let axis = pendingAxis else { return }
            model.addConstruction(.axis, origin: axis.origin, direction: axis.direction)
        case .point:
            model.addConstruction(.point, origin: constructPoint, direction: [0, 0, 1])
        }
    }

    /// Messung verwerfen (Moduswechsel, „Neu“).
    func clearMeasurement() {
        measureLines = []
        measurePoints = []
        measureBodies = []
        measureFaces = []
        measureHighlight = []
        measureGuide = nil
        measureFirstNormal = nil
        if tool == .measure { model.resetSelection() }
    }

    /// Messen (Kai): Kante antippen = ganze Kantenlänge, Fläche antippen = Flächeninhalt mit Länge × Breite;
    /// im Modus „Punkt zu Punkt“ rastet der zweite Punkt parallel zu X, Y, Z bzw. senkrecht zur Fläche ein.
    private func measure(face: FaceRef?, edge: EdgeRef?, point: SIMD3<Float>?) {
        if measureMode == .points {
            measurePoint(face: face, point: point)
            return
        }
        measurePoints = []
        measureGuide = nil
        if let edge {
            model.resetSelection()
            model.toggleEdge(edge)
            measureHighlight = model.edgePolylines(edge)
            measureLines = ModelMeasure.edgeLines(model: model, edge: edge)
            return
        }
        guard let face else {
            model.resetSelection()
            measureHighlight = []
            measureLines = []
            return
        }
        model.select(face: face)
        measureHighlight = model.edgePolylines(ofFace: face)
        var lines = ModelMeasure.faceLines(model: model, face: face)
        func mm(_ value: Double, _ unit: String) -> String {
            "\(value.formatted(.number.precision(.fractionLength(0...3)))) \(unit)"
        }
        if measureFaces.last != face { measureFaces = Array((measureFaces + [face]).suffix(2)) }
        if measureFaces.count == 2, let a = model.plane(of: measureFaces[0]), let b = model.plane(of: measureFaces[1]) {
            let cosine = abs(simd_dot(simd_normalize(a.normal), simd_normalize(b.normal)))
            let degrees = acos(min(1, cosine)) * 180 / .pi
            if degrees < 0.01 {
                let gap = abs(simd_dot(b.anchor - a.anchor, simd_normalize(a.normal)))
                lines.append("Parallel zur vorigen Fläche · Abstand: \(ModelMeasure.length(gap))")
            } else {
                lines.append("Winkel zur vorigen Fläche: \(mm(degrees, "°")) (Ergänzung \(mm(180 - degrees, "°")))")
            }
        }
        let volume = model.volume(ofBody: face.body)
        if volume > 0, model.bodies.indices.contains(face.body) {
            lines.append("Volumen \(model.bodies[face.body].name): \(mm(volume / 1000, "cm³"))")
            // Gewicht im Material des Körpers (ohne Material PLA 1,24 g/cm³, voll gefüllt; Materials.swift)
            let material = model.weighingMaterial(ofBody: face.body)
            let fill = material.isPrintable ? " (100 % Füllung)" : ""
            lines.append("Gewicht in \(material.name): \(mm(volume / 1000 * material.density, "g"))" + fill)
        }
        if let c = model.centerOfMass(ofBody: face.body) {
            lines.append("Schwerpunkt: X \(ModelMeasure.length(c.x))  Y \(ModelMeasure.length(c.y))  Z \(ModelMeasure.length(c.z))")
        }
        if measureBodies.last != face.body { measureBodies = Array((measureBodies + [face.body]).suffix(2)) }
        if measureBodies.count == 2, let gap = model.minimumDistance(between: measureBodies[0], and: measureBodies[1]) {
            let names = measureBodies.map { model.bodies.indices.contains($0) ? model.bodies[$0].name : "?" }
            lines.append("Kleinster Abstand \(names[0]) – \(names[1]): \(ModelMeasure.length(gap.distance))")
            measurePoints = [gap.a, gap.b]
        }
        measureLines = lines
    }

    /// Punkt zu Punkt: erster Punkt fängt Ecken, Kantenmitten und Kreismitten; der zweite rastet auf der
    /// Leitlinie ein (gleiche Regel wie die Vorschau beim Schweben, Viewport.swift).
    private func measurePoint(face: FaceRef?, point: SIMD3<Float>?) {
        guard let point else { return }
        let raw = SIMD3<Double>(point)
        let snapped = model.snappedModelPoint(raw, tolerance: pickTolerance)
        if measurePoints.count != 1 {
            model.resetSelection()
            measureHighlight = []
            measureGuide = nil
            measurePoints = [snapped]
            measureFirstNormal = face.flatMap { model.plane(of: $0)?.normal }
            measureLines = ["Erster Punkt gesetzt – zweiten Punkt antippen",
                            "Rastet parallel zu X, Y, Z bzw. senkrecht zur Fläche ein"]
            return
        }
        let first = measurePoints[0]
        let surface = face.flatMap { model.plane(of: $0) }
        let lock = ModelMeasure.locked(raw, from: first, normal: measureFirstNormal, tolerance: pickTolerance,
                                       surface: surface)
        let second = lock.guide == nil ? snapped : lock.point
        measurePoints = [first, second]
        measureGuide = lock.guide
        measureLines = ModelMeasure.distanceLines(first, second, guide: lock.guide)
    }

    /// Isolieren: nur den gewählten Körper zeigen bzw. alles wieder einblenden.
    func toggleIsolate() {
        if model.isIsolated {
            model.isolate(nil)
        } else if let body = model.selectedBody {
            model.isolate(body)
        } else {
            model.message = "Erst einen Körper antippen, dann „Isolieren“."
        }
    }

    // MARK: Ziehpfeile

    var handles: [DragHandle] {
        // Offener Befehl: Pfeile des Treibers (zweiter Pfeil, Verjüngung …), sonst die des Werkzeugs
        if !sketch.isActive, let command, let driver = commandDriver {
            let own = driver.handles(command, self)
            if !own.isEmpty { return own }
        }
        // Build 140: Explosionsansicht – ein Pfeil, Ziehen zieht die Körper auseinander
        if !sketch.isActive, command == nil, let handle = explodeHandle { return [handle] }
        // Wie in Fusion 360: blauer Pfeil aus Schaft und Kegelspitze
        let blue = Self.handleBlue
        if sketch.isActive {
            let plane = sketch.plane
            if sketch.tool == .offset, let handle = sketch.offsetHandle {
                return [DragHandle(kind: .offset, axisOrigin: SIMD3<Float>(plane.world(handle.anchor)),
                                   direction: SIMD3<Float>(simd_normalize(plane.world(direction: handle.direction))),
                                   value: sketch.offsetDistance, color: blue)]
            }
            // Rechteckmuster: Abstandspfeile Richtung 1 und 2 (PatternSpacingHandles.swift)
            if sketch.tool == .rectPattern { return sketchPatternHandles }
            return []
        }
        switch tool {
        case .select:
            if let handle = model.regionHandle {
                return [DragHandle(kind: .region, axisOrigin: SIMD3<Float>(handle.origin),
                                   direction: simd_normalize(SIMD3<Float>(handle.direction)),
                                   value: model.regionValue, color: blue)]
            }
            if let handle = model.edgeHandle {
                // Wie in Fusion 360: kleiner Pfeil an der Kantenmitte, quer zur Kante nach außen (aus dem Material
                // heraus, sonst steckte er im Körper); Ziehen nach außen vergrößert Radius bzw. Fase
                return [DragHandle(kind: .edge, axisOrigin: SIMD3<Float>(handle.origin),
                                   direction: -simd_normalize(SIMD3<Float>(handle.direction)),
                                   value: model.edgeValue, color: blue, scale: 0.7)]
            }
            if let handle = model.faceHandle {
                return [DragHandle(kind: .face, axisOrigin: SIMD3<Float>(handle.origin),
                                   direction: simd_normalize(SIMD3<Float>(handle.direction)),
                                   value: model.faceValue, color: blue)]
            }
            if let handle = radiusHandle { return [handle] }
            return []
        case .offsetFace:
            guard offsetFaceMode == .distance, let handle = offsetFaceHandle else { return [] }
            return [DragHandle(kind: .offsetFace, axisOrigin: SIMD3<Float>(handle.origin),
                               direction: SIMD3<Float>(handle.direction), value: offsetFaceValue, color: blue)]
        case .move:
            let offset = model.moveOffset
            let sketchCenter = model.movingSketch.flatMap { model.center(ofSketch: $0) }
            guard let center = sketchCenter.map({ $0 + offset })
                    ?? model.selectedBodies.first.flatMap({ model.center(ofBody: $0) }) else { return [] }
            let axes: [(SIMD3<Double>, SIMD3<Float>)] = [
                ([1, 0, 0], SIMD3(0.9, 0.25, 0.25)), ([0, 1, 0], SIMD3(0.25, 0.7, 0.3)), ([0, 0, 1], SIMD3(0.2, 0.4, 0.95)),
            ]
            return axes.enumerated().map { index, axis in
                let value = offset[index]
                let origin = center - axis.0 * value
                return DragHandle(kind: .move(axis: index), axisOrigin: SIMD3<Float>(origin),
                                  direction: SIMD3<Float>(axis.0), value: value, color: axis.1)
            }
        case .section:
            return sectionHandle.map { [$0] } ?? []
        case .scale:
            guard let reference = currentScaleReference() else { return [] }
            let origin = SIMD3<Float>(reference.center)
            return [DragHandle(kind: .scale, axisOrigin: origin, direction: SIMD3<Float>(reference.direction),
                               value: scaleFactors.x * reference.radius, color: blue)]
        default:
            return []
        }
    }

    /// Bezug für den Skalieren-Pfeil: ohne Vorschau aus dem jetzigen Netz, während der Vorschau unverändert
    /// (das Netz zeigt dann schon die skalierten Körper).
    private func currentScaleReference() -> (center: SIMD3<Double>, direction: SIMD3<Double>, radius: Double)? {
        let selected = model.selectedBodies
        guard !selected.isEmpty else {
            scaleReference = nil
            return nil
        }
        // Während der Vorschau zeigt das Netz schon die skalierten Körper: dann den gemerkten Bezug nehmen
        if let reference = scaleReference, reference.bodies == selected, model.hasPreview {
            return (reference.center, reference.direction, reference.radius)
        }
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for body in selected {
            guard let box = model.mesh.bounds(ofBody: body) else { continue }
            low = simd_min(low, box.min)
            high = simd_max(high, box.max)
        }
        guard low.x <= high.x else { return nil }
        let center = SIMD3<Double>((low + high) / 2)
        let corner = SIMD3<Double>(high) - center
        // Schon skaliert (Faktor eingetippt, bevor der Pfeil gezeigt wurde): auf die Ausgangsgröße zurückrechnen
        let shownFactor: Double = model.hasPreview && scaleFactors.x > 0 ? scaleFactors.x : 1
        let radius = simd_length(corner) / shownFactor
        guard radius > 1e-6 else { return nil }
        let reference = (bodies: selected, center: center, direction: corner / radius, radius: radius)
        scaleReference = reference
        return (reference.center, reference.direction, reference.radius)
    }

    func apply(_ kind: HandleKind, value: Double) {
        if !sketch.isActive, let command, let driver = commandDriver, !driver.handles(command, self).isEmpty {
            driver.apply(handle: kind, value: value, command, self)
            return
        }
        switch kind {
        case .command(let key):
            _ = applySketchPatternHandle(key, value: value)
        case .region:
            if value != model.regionValue { model.setRegionValue(value) }
        case .offset:
            if value != sketch.offsetDistance { sketch.offsetDistance = value }
        case .face:
            if value != model.faceValue { model.setFaceValue(value) }
        case .offsetFace:
            if value != offsetFaceValue {
                offsetFaceValue = value
                updateOffsetFacePreview()
            }
        case .edge:
            let clamped = max(0, value)
            if clamped != model.edgeValue { model.setEdgeValue(clamped) }
        case .move(let axis):
            var offset = model.moveOffset
            guard offset[axis] != value else { return }
            offset[axis] = value
            model.setMoveOffset(offset)
        case .scale:
            // Faktor aus dem Abstand zur Mitte, auf 0,01 gerundet, gleichmäßig in alle Richtungen
            guard let radius = scaleReference?.radius, radius > 1e-6, value.isFinite else { return }
            let rounded: Double = (value / radius * 100).rounded() / 100
            let factor: Double = min(max(rounded, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
            guard factor != scaleFactors.x else { return }
            scaleFactors = SIMD3(repeating: factor)
            scaleUniform = true
            updatePreview()
        case .radius:
            setRadiusOffset(value)
        case .section:
            if value != section?.offset { section?.offset = value }
        case .explode:
            setExplodeHandleValue(value)
        }
    }

    /// Erlaubte Skalierfaktoren (Ziehpfeil und Eingabe)
    static let scaleRange: ClosedRange<Double> = 0.01...100

    /// Blau der Ziehpfeile (linear, ergibt etwa sRGB 51/140/242 wie in Fusion 360)
    static let handleBlue = SIMD3<Float>(0.03, 0.27, 0.88)

    // MARK: Drehscheibe

    /// Ring unter den gewählten Körpern im Verschieben-Werkzeug (wie Bambu Studio / PrusaSlicer):
    /// Mitte am Boden der Auswahl, Radius etwas größer als die Auswahl.
    var rotationRing: (center: SIMD3<Double>, radius: Double)? {
        guard !sketch.isActive, tool == .move, model.movingSketch == nil, !model.selectedBodies.isEmpty else { return nil }
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for body in model.selectedBodies {
            guard let box = model.mesh.bounds(ofBody: body) else { continue }
            low = simd_min(low, box.min)
            high = simd_max(high, box.max)
        }
        guard low.x <= high.x else { return nil }
        let center = SIMD3<Double>(Double(low.x + high.x) / 2, Double(low.y + high.y) / 2, Double(low.z))
        let halfDiagonal = Double(simd_length(SIMD2<Float>(high.x - low.x, high.y - low.y))) / 2
        return (center, max(halfDiagonal * 1.2, 8))
    }

    /// Drehen am Ring beginnt: eine offene Verschiebung wird vorher übernommen.
    func beginRingRotation() {
        if tool == .section, var current = section, let plane = sectionPlane, let handle = sectionHandle {
            // Drehpunkt = Fuß des Pfeils (liegt in der Schnittebene); Versatz ab dort neu zählen
            current.tiltBase = SIMD3<Double>(handle.base)
            current.tiltNormal = plane.normal
            current.tiltStart = plane.normal
            current.offset = 0
            section = current
            return
        }
        let chosen = model.selectedBodies
        if model.hasPreview {
            model.commitPreview()
            model.selectBodies(chosen)
        }
    }

    /// Mitte der Auswahl im Verschieben-Werkzeug (Ansatz der Ebenengriffe).
    var moveCenter: SIMD3<Double>? {
        guard !sketch.isActive, tool == .move, model.movingSketch == nil, let first = model.selectedBodies.first else {
            return nil
        }
        return model.center(ofBody: first)
    }

    /// Größe der Auswahl in mm (für die Größe der Griffe).
    var handleSize: Double { rotationArcs.first?.radius ?? 20 }

    /// Drehbögen um X und Y (Shapr3D): senkrecht stehende Ringe durch die Mitte der Auswahl.
    var rotationArcs: [(axis: Int, center: SIMD3<Double>, radius: Double)] {
        // Build 125 (Kai): Schnittansicht – Ringe am Fuß des Schnittpfeils kippen die Schnittebene
        if tool == .section, !sketch.isActive, let handle = sectionHandle {
            let center = SIMD3<Double>(handle.base)
            return ringAxes.map { ($0, center, 20) }
        }
        guard !sketch.isActive, tool == .move, model.movingSketch == nil, !model.selectedBodies.isEmpty else { return [] }
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for body in model.selectedBodies {
            guard let box = model.mesh.bounds(ofBody: body) else { continue }
            low = simd_min(low, box.min)
            high = simd_max(high, box.max)
        }
        guard low.x <= high.x else { return [] }
        let center = SIMD3<Double>((low + high) / 2)
        let radius = max(Double(simd_length(high - low)) / 2 * 1.15, 8)
        return [(0, center, radius), (1, center, radius)]
    }

    /// Achsen der Drehringe: im Verschieben-Werkzeug X, Y, Z; in der Schnittansicht ohne die Achse, die fast
    /// entlang der Schnittnormale läuft (Drehen darum ändert den Schnitt nicht)
    var ringAxes: [Int] {
        guard tool == .section, let plane = sectionPlane else { return [0, 1, 2] }
        let n = plane.normal
        let along = [0, 1, 2].max { abs(n[$0]) < abs(n[$1]) } ?? 2
        return [0, 1, 2].filter { $0 != along || abs(n[$0]) < 0.9 }
    }

    /// Drehwinkel am Ring (Vorschau); axis 0 = X, 1 = Y, 2 = Z.
    func ringRotation(degrees: Double, center: SIMD3<Double>, axis: Int = 2) {
        if tool == .section, var current = section, let start = current.tiltStart {
            var vector = SIMD3<Double>(0, 0, 0)
            vector[axis] = 1
            let turn = simd_quatd(angle: degrees * .pi / 180, axis: vector)
            current.tiltNormal = simd_normalize(turn.act(start))
            section = current
            return
        }
        var vector = SIMD3<Double>(0, 0, 0)
        vector[axis] = 1
        model.previewRotation(degrees: degrees, center: center, axis: vector)
    }

    /// Ring losgelassen: Drehung übernehmen, Auswahl bleibt für weiteres Drehen oder Verschieben
    /// (beim Kopieren die neuen Kopien).
    func endRingRotation() {
        if tool == .section {
            section?.tiltStart = nil
            return
        }
        let chosen = model.selectedBodies
        let count = model.bodies.count
        let copies = model.moveCopies && model.hasPreview
        model.commitPreview()
        model.selectBodies(copies ? Array(count..<model.bodies.count) : chosen)
    }

    // MARK: Hinweise

    /// „Körper 1: 30 × 30 × 27 mm“ – Außenmaße (Länge X × Breite Y × Höhe Z) des Körpers.
    func bodySizeText(_ index: Int) -> String? {
        guard model.bodies.indices.contains(index), let box = model.mesh.bounds(ofBody: index) else { return nil }
        let size: SIMD3<Float> = box.max - box.min
        let unit = LengthUnit.current
        let x = unit.number(Double(size.x)), y = unit.number(Double(size.y))
        return "\(model.bodies[index].name): \(x) × \(y) × \(unit.format(Double(size.z))) (L × B × H)"
    }

    var hint: String? {
        if sketch.isActive {
            return sketchHint
        }
        // Offener Befehl: Hinweis des aktiven Felds steht im Panel
        if command != nil { return nil }
        switch tool {
        case .select:
            if model.regionValue != 0 || model.faceValue != 0 {
                return "Pfeil ziehen · andere Fläche antippen extrudiert bis dorthin"
            }
            if model.selectedBodies.count > 1 { return "„Vereinigen“ verschmilzt die Körper · Antippen nimmt hinzu/heraus" }
            if let body = model.selectedBodies.first, let size = bodySizeText(body) {
                return size + " · weitere Körper antippen oder Rahmen aufziehen"
            }
            if !model.selectedBodies.isEmpty { return "Weitere Körper antippen oder Rahmen aufziehen" }
            if !model.selectedEdges.isEmpty { return "Pfeil ziehen · weitere Kanten antippen" }
            if !model.selectedRegions.isEmpty { return "Pfeil ziehen · weitere Bereiche antippen · Körperfläche antippen = Höhe bis dorthin" }
            if model.selection != nil {
                if model.selectedFaces.count > 1 { return "\(model.selectedFaces.count) Flächen · Pfeil ziehen zieht alle zugleich" }
                // Kai: beim Antippen eines Körpers gleich seine Maße sehen
                let size = model.selection.flatMap { bodySizeText($0.body) }.map { $0 + " · " } ?? ""
                if model.faceHandle == nil, radiusTarget() != nil {
                    return size + "Pfeil ziehen ändert die Rundung · Radius oder Ø unten eingeben"
                }
                return size + (model.faceHandle != nil ? "Pfeil ziehen · weitere Flächen antippen zieht sie mit" : "Fläche gewählt")
            }
            if boxSelects { return "Rahmen aufziehen: nach rechts ganz umschlossene, nach links auch angeschnittene Körper" }
            if selectsBodies { return "Körper antippen – mehrere möglich, dann Vereinigen, Abziehen oder Schneiden" }
            return nil
        case .insert: return "Maße eingeben, dann „Fertig“"
        case .part(let kind): return partHint(kind)
        case .boolean(let kind):
            switch model.selectedBodies.count {
            case 0: return "Zielkörper antippen"
            case 1: return kind == .union ? "Körper zum Vereinigen antippen" : "Werkzeugkörper antippen"
            default: return "Vorschau: Ziel orange umrandet, Werkzeuge rot · „Fertig“ übernimmt"
            }
        case .mold:
            return moldBody == nil ? "Körper antippen, für den die Form entsteht"
                : "Rand, Spiel und Teilung einstellen, dann „Fertig“ – der Körper bleibt erhalten"
        case .move:
            if model.movingSketch != nil { return "Skizze: Achsenpfeil ziehen oder Werte eingeben, dann „Fertig“" }
            return model.selectedBodies.isEmpty ? "Körper antippen" : "Achsenpfeil ziehen · am Bogen drehen (rastet alle 15°)"
        case .mirror:
            if mirrorPicksFace { return "Ebene Fläche antippen, an der gespiegelt wird" }
            return model.selectedBodies.isEmpty ? "Körper antippen" : "Ebene wählen, dann „Fertig“"
        case .shell:
            if shellClosed { return model.selection == nil ? "Körper antippen, der hohl werden soll" : "Wandstärke eingeben" }
            return model.selection == nil ? "Flächen antippen, die offen sein sollen"
                : "Weitere Flächen antippen oder Wandstärke eingeben"
        case .color: return model.selectedBodies.isEmpty ? "Körper antippen" : "Farbe wählen"
        case .pattern: return model.selectedBodies.isEmpty ? "Körper antippen" : "Anzahl und Abstand einstellen"
        case .scale: return model.selectedBodies.isEmpty ? "Körper antippen" : "Am Pfeil ziehen oder Faktor eingeben – immer gleichmäßig"
        case .align:
            return model.selectedBodies.count < 2 ? "Bezugskörper, dann weitere Körper antippen" : "Achsen wählen"
        case .revolve:
            return model.selectedRegions.isEmpty ? "Skizzenbereich antippen" : "Achse und Winkel wählen"
        case .sweep:
            return model.selectedRegions.isEmpty ? "Profil (Skizzenbereich) antippen"
                : "Pfad-Skizze wählen oder Körperkanten antippen"
        case .loft:
            return model.selectedRegions.count < 2 ? "Querschnitte nacheinander antippen (je Skizze einen)"
                : "Weitere Querschnitte antippen oder „Fertig“"
        case .split:
            if model.selectedBodies.isEmpty { return "Körper antippen, der geteilt wird" }
            switch splitMode {
            case .plane: return "Teilungsebene wählen"
            case .body: return splitToolBody == nil ? "Werkzeugkörper antippen" : "„Fertig“ – alle Teile werden eigene Körper"
            case .sketch: return splitRegions.isEmpty ? "Skizzenbereiche antippen oder unten eine Skizze wählen" : "„Fertig“ tippen"
            }
        case .hole:
            return holePoints.isEmpty ? "Fläche antippen (eben oder gewölbt) – rastet an Ecken, Kantenmitten und Kreismitten"
                : "Weitere Stellen antippen · Bohrung erneut antippen entfernt sie"
        case .printCheck:
            return printBody == nil ? "Körper antippen, der gedruckt werden soll" : "Rot = Überhang, Orange = zu dünne Wand"
        case .meshSculpt where form.isActive:
            return form.body == nil ? "Grundform wählen oder eine Freiform antippen"
                : "Mit dem Stift einen Punkt, eine Kante oder ein Viereck des Käfigs greifen und ziehen · ein Finger dreht die Ansicht"
        case .meshSculpt:
            return sculpt.body == nil ? "Körper antippen oder mit dem Stift darauf malen"
                : "Stift ziehen formt das Netz, fester drücken verstärkt · ein Finger dreht die Ansicht"
        case .section: return "Ebene wählen oder ebene Fläche antippen · Pfeil ziehen führt den Schnitt durch den Körper"
        case .measure:
            if measureMode == .element { return "Kante antippen = ganze Länge · Fläche antippen = Inhalt und Länge × Breite" }
            return measurePoints.count == 1 ? "Zweiten Punkt antippen – rastet parallel zu X, Y, Z bzw. senkrecht zur Fläche ein"
                : "Ersten Punkt antippen (Ecken, Kantenmitten und Kreismitten fangen)"
        case .construct(.plane):
            switch planeMethod {
            case .offset: return "Bezug wählen oder ebene Fläche antippen, Abstand eingeben"
            case .midplane: return "Zwei ebene Flächen antippen (\(constructPlanes.count) von 2)"
            case .threePoints: return "Drei Punkte antippen (\(constructPoints.count) von 3)"
            case .normalToEdge: return constructEdge == nil ? "Gerade Kante antippen" : "Lage auf der Kante einstellen"
            case .edgeAngle: return constructEdge == nil ? "Gerade Kante antippen" : "Winkel eingeben · ebene Fläche antippen ändert den Bezug"
            case .parallelThroughPoint:
                return constructPoints.isEmpty ? "Bezugsfläche antippen (oder Standardebene wählen), dann den Punkt"
                    : "Punkt gesetzt – „Fertig“ erstellt die Ebene"
            case .onCurve: return constructCurvePoint == nil ? "Kante an der gewünschten Stelle antippen" : "Andere Stelle antippen oder „Fertig“"
            }
        case .construct(.axis):
            switch axisMethod {
            case .pick: return "Achse wählen, Kante oder Fläche antippen"
            case .twoPoints: return "Zwei Punkte antippen (\(constructPoints.count) von 2)"
            case .twoPlanes: return "Zwei ebene Flächen antippen (\(constructPlanes.count) von 2)"
            case .cylinder: return "Zylinderfläche antippen"
            case .normalAtPoint: return "Ebene Fläche an der gewünschten Stelle antippen"
            }
        case .construct(.point): return "Punkt auf einem Körper antippen oder Koordinaten eingeben"
        case .canvas: return "Größe und Lage des Bilds einstellen"
        case .scaleSketch: return model.selectedRegions.isEmpty ? "Skizzenbereich antippen" : "Faktor eingeben"
        case .offsetEdges: return "Ebene Fläche antippen"
        case .offsetFace:
            if model.selection == nil { return "Flächen antippen (mehrere möglich), auch runde" }
            return offsetFaceMode == .distance ? "Pfeil ziehen oder Abstand eingeben · weitere Flächen antippen"
                : "\(offsetFaceMode.rawValue) eingeben"
        case .replaceFace:
            if model.selection == nil { return "Flächen antippen, die ersetzt werden sollen" }
            if pickingReplaceTarget { return "Zielfläche antippen (eben)" }
            return replaceTarget == nil ? "Weitere Flächen antippen oder unten „Ziel“ wählen" : "„Fertig“ tippen"
        case .wrap:
            if model.selectedRegions.isEmpty { return "Skizzenbereiche antippen (Text, Logo …)" }
            return wrapFace == nil ? "Zylinderfläche antippen" : "Tiefe und Drehung einstellen, dann „Fertig“"
        case .imprint:
            return model.selectedRegions.isEmpty ? "Skizzenbereiche auf einer Körperfläche antippen" : "Körper antippen"
        case .translate:
            if model.selectedBodies.isEmpty { return "Körper antippen" }
            if translateStart == nil { return "Startpunkt antippen (rastet an Ecken und Kantenmitten)" }
            return translateEnd == nil ? "Zielpunkt antippen" : "„Fertig“ – oder neuen Startpunkt antippen"
        }
    }

    private var sketchHint: String {
        if sketch.isChoosingPlane {
            return sketchOnBody ? "Ebene Fläche des Körpers antippen – darauf wird skizziert"
                : "Skizzenebene antippen – oder eine ebene Fläche eines Körpers"
        }
        // SolidCraft-Klickfolge: Hinweis je Werkzeug und Stufe (SketchClickTool.swift)
        if sketch.clickKind != nil { return sketch.currentHint }
        switch sketch.tool {
        case .select:
            if !sketch.selection.isEmpty {
                return "\(sketch.selection.count) gewählt · unten „Verankern“ hält sie fest · rechts Einschränkung wählen"
            }
            return "Antippen wählt · ins Leere ziehen: \(LassoSelection.isOn ? "Lasso" : "Rahmen") · Ecke/Ende ziehen ändert die Größe · Stift 1 s über einem Punkt halten oder mit dem Finger doppeltippen merkt ihn (zwei → Mitte; antippen wählt sie, ziehen lässt sie sich nicht)"
        case .polyline where sketch.arcNext:
            return "Bogen: vom Linienende zum Ziel ziehen – tangential, sonst als Halbkreis"
        case .polyline where sketch.hasOpenChain:
            if sketch.arcActive { return "Bogen-Taste erkannt: Stift zum Endpunkt, dann Finger heben (oder Stift heben)" }
            return "Nächsten Punkt setzen · Finger auflegen: tangentialer Bogen · zurück zum Start schließt"
        case .polyline:
            return "Ziehen: Linie · rund ziehen: Kreis oder Bogen"
        case .arc where sketch.arcMode == .center:
            return sketch.isWaitingForSecondStep ? "Zum Ende ziehen – der Bogen folgt dem Stift (auch über 180°)"
                : "Vom Mittelpunkt zum Startpunkt ziehen"
        case .arc:
            return sketch.isWaitingForArcBulge ? "Wölbung ziehen" : "Von einem Ende zum anderen ziehen"
        case .circle where sketch.circleMode == .twoPoint:
            return "Durchmesser ziehen: von einem Randpunkt zum gegenüberliegenden"
        case .circle where sketch.circleMode == .threePoint:
            return sketch.isWaitingForSecondStep ? "Dritten Punkt ziehen bzw. antippen" : "Ersten und zweiten Punkt ziehen"
        case .slot:
            if sketch.isWaitingForSecondStep { return "Breite ziehen" }
            switch sketch.slotMode {
            case .centerToCenter: return "Von einem Bogenmittelpunkt zum anderen ziehen"
            case .overall: return "Gesamtlänge von Ende zu Ende ziehen"
            case .centerPoint: return "Von der Mitte zu einem Bogenmittelpunkt ziehen"
            }
        case .chamfer:
            return "Ecke antippen, an der zwei Linien zusammenstoßen – Abstand unten eingeben"
        case .extend:
            return "Linie nahe dem Ende antippen – sie wächst bis zur nächsten Kurve"
        case .breakCurve:
            return "Kurve antippen – sie wird an den nächsten Schnittpunkten geteilt"
        case .splitAtPoint:
            return "Linie, Bogen, Kreis oder Spline antippen – sie wird genau dort geteilt (rastet auf Mitten ein)"
        case .measure:
            return sketch.measureRefs.isEmpty ? "Element oder Punkt antippen"
                : "Zweites Element antippen für Abstand und Winkel · erneut antippen nimmt es heraus"
        case .mirror, .rectPattern, .circPattern:
            return sketch.transformStatus
        case .spline where sketch.splineInput == .freehand:
            return "Kurve frei zeichnen – sie wird zur glatten Spline · zurück zum Anfang schließt sie"
        case .spline where sketch.splineInput == .insert:
            return "Spline antippen – an der Stelle entsteht ein neuer Punkt"
        case .spline where sketch.hasOpenSpline:
            return "Punkte setzen · auf dem Start schließen · letzten Punkt erneut antippen beendet"
        case .spline:
            return "Ersten Punkt setzen"
        case .point:
            return "Punkt antippen"
        case .text:
            return "Position des Textes antippen"
        case .offset:
            return sketch.hasOffsetTarget ? "Pfeil ziehen, dann „Fertig“" : "Kontur oder Kurve antippen"
        case .trim:
            return "Stück einer Kurve antippen – es wird bis zu den Schnittpunkten entfernt · über mehrere wischen entfernt alle überstrichenen"
        case .fillet:
            return "Ecke antippen, an der zwei Linien zusammenstoßen – Radius unten eingeben"
        case .project:
            return "Körperkante oder Fläche antippen, um sie in die Skizze zu übernehmen"
        case .scale:
            return sketch.selection.isEmpty ? "Faktor eingeben – skaliert alles (oder vorher Elemente antippen)"
                : "Faktor eingeben – skaliert die Auswahl"
        case .rectangle where sketch.rectangleMode == .threePoint:
            return sketch.isWaitingForRectangleHeight ? "Höhe ziehen" : "Erste Kante ziehen"
        default:
            break
        }
        if !sketch.selection.isEmpty {
            return "\(sketch.selection.count) gewählt · rechts eine Einschränkung antippen"
        }
        if sketch.hasProfile { return "Grüner Haken beendet die Skizze · Schere entfernt Kurvenstücke" }
        return "Zeichnen auf \(sketch.plane.isOnFace ? "der Fläche" : "der Ebene „\(sketch.plane.name)“")"
    }

    // MARK: Speichern

    /// Vorschaubild für die Projektübersicht.
    func saveThumbnail() {
        guard let image = snapshot?(CGSize(width: 480, height: 360)), let data = image.pngData() else { return }
        try? data.write(to: project.thumbnailURL)
    }
}

// MARK: - Modellbefehle nach SolidCraft (ModelCommand.swift, FeaturePanel.swift)

extension Workspace {
    /// Treiber des offenen Befehls
    var commandDriver: ModelCommandDriver.Type? {
        command.flatMap { ModelCommands.driver($0.id) }
    }

    /// OK ist möglich (Pflichtfelder gefüllt, Vorschau fehlerfrei)
    var canConfirmCommand: Bool {
        guard let command, let driver = commandDriver else { return false }
        return driver.canCommit(command, self)
    }

    /// Befehl starten (Leiste, Suche, Kontextmenü): beendet eine offene Skizze, bricht einen offenen Befehl ab,
    /// übernimmt die Vorauswahl und rechnet die erste Vorschau.
    func start(_ id: ModelCommandID) {
        start(id, with: nil, distance: nil)
    }

    /// tap: Pick, mit dem der Befehl beginnt (★ Antippen eines Bereichs bzw. einer ebenen Fläche ohne Befehl);
    /// distance: Anfangswert des Hauptwerts (0 = erst am Pfeil ziehen, wie Shapr3D).
    func start(_ id: ModelCommandID, with tap: CommandTap?, distance: Double? = nil) {
        guard let driver = ModelCommands.driver(id) else {
            model.message = "Dieses Werkzeug hat noch kein Eigenschaften-Panel."
            return
        }
        CrashLog.note("Werkzeug \(id.rawValue)")
        if sketch.isActive { finishSketch() }
        if command != nil { cancelCommand(keepSelection: tap == nil) }
        model.cancelPreview()
        // Mit Pick beginnen: alte Auswahl gilt nicht; ohne Pick ist sie die Vorauswahl für make()
        if tap != nil { model.resetSelection() }
        toolExplanation = nil
        let cmd = driver.make(self)
        model.commitsOnSelect = false
        if let tap {
            // Mit Pick beginnen: Vorgaben aus make (z. B. Profil-Automatik der letzten Skizze) gelten nicht – sonst
            // nähme das Antippen desselben Bereichs ihn gleich wieder heraus bzw. würde zur Höhe „bis dort“
            for index in cmd.inputs.indices { cmd.inputs[index].items = [] }
            if !driver.tapped(tap, cmd, self) { route(tap, into: cmd) }
        }
        if let distance, let key = driver.primaryValueKey(cmd) { cmd.setNumber(key, distance) }
        cmd.advance()
        command = cmd
        refreshCommandPreview()
    }

    /// Bearbeiten aus dem Verlauf (Zeitleiste): öffnet dasselbe Panel mit den gespeicherten Werten.
    /// false = kein Treiber kennt dieses Feature (dann bleibt der Zahlen-Editor der Zeitleiste).
    @discardableResult
    func edit(_ feature: Feature) -> Bool {
        if sketch.isActive { finishSketch() }
        if command != nil { cancelCommand() }
        model.cancelPreview()
        model.resetSelection()
        for driver in ModelCommands.all {
            guard let cmd = driver.load(feature, into: self) else { continue }
            cmd.editing = feature.id
            model.commitsOnSelect = false
            command = cmd
            refreshCommandPreview()
            return true
        }
        return false
    }

    /// OK (Panel, Haken in der Ecke, Enter, „Fertig“). keepOpen = „Übernehmen“: gleich der nächste Befehl.
    func confirmCommand(keepOpen: Bool = false) {
        guard let cmd = command, let driver = commandDriver else { return }
        if !cmd.previewEnabled {
            cmd.previewEnabled = true
            refreshCommandPreview()
        }
        guard driver.canCommit(cmd, self) else {
            // Rundung, Fase bzw. Extrusion rechnet noch im Hintergrund (BlendJobs.swift, FaceExtrudeJobs.swift)
            if model.isBlendComputing || model.isFaceComputing {
                model.message = "Wird noch berechnet – gleich noch einmal bestätigen."
                return
            }
            if cmd.error == nil {
                if let missing = cmd.inputs.first(where: { !$0.isOptional && $0.items.isEmpty }) {
                    cmd.error = "Erst „\(missing.title)“ wählen: \(missing.hint)"
                } else {
                    cmd.error = "Noch keine Vorschau – Wert eingeben oder am Pfeil ziehen."
                }
            }
            return
        }
        driver.commit(cmd, self)
        if keepOpen, cmd.editing == nil {
            model.resetSelection()
            let next = driver.make(self)
            next.advance()
            command = next
            refreshCommandPreview()
            return
        }
        closeCommand()
    }

    /// Abbrechen (Panel, ✗ in der Ecke, Esc): nichts ändert das Modell. keepSelection: Auswahl bleibt für das
    /// nächste Werkzeug (activate, Neue Skizze).
    func cancelCommand(keepSelection: Bool = false) {
        guard let cmd = command else { return }
        // Build 180: Ein anderes Werkzeug schließt die Freiform – ihre Änderungen übernehmen statt verwerfen
        if keepSelection, cmd.id == .form, form.isActive { form.finish(model: model) }
        commandDriver?.cancel(cmd, self)
        model.cancelPreview()
        if !keepSelection { model.resetSelection() }
        closeCommand()
    }

    private func closeCommand() {
        command = nil
        model.commitsOnSelect = true
        // Treiber, die vorhandene Werkzeuge nutzen (Bohrung, Gewinde, Helix …), setzen tool; danach Auswahl
        if tool != .select { tool = .select }
    }

    /// Vorschau des offenen Befehls neu rechnen (nach jedem Pick und jedem Wert).
    func refreshCommandPreview() {
        guard let cmd = command, let driver = commandDriver else { return }
        guard cmd.previewEnabled else {
            cmd.error = nil
            return
        }
        let started = Date()
        cmd.error = driver.preview(cmd, self)
        cmd.previewSeconds = Date().timeIntervalSince(started)
    }

    /// Auswahlfeld antippen: wird aktiv, das nächste Antippen im Viewport füllt es.
    func activateCommandInput(_ index: Int) {
        guard let cmd = command, cmd.inputs.indices.contains(index) else { return }
        cmd.activeInput = index
    }

    /// „×“ im Auswahlfeld: leeren und aktiv machen.
    func clearCommandInput(_ index: Int) {
        guard let cmd = command, cmd.inputs.indices.contains(index) else { return }
        cmd.inputs[index].items = []
        cmd.activeInput = index
        refreshCommandPreview()
    }

    /// Build 139: Körper direkt wählen (rotes Negativteil im Viewport, Zeile im Ebenen-Fenster): bei offenem Befehl
    /// in dessen Körperfeld, sonst als Auswahl (Infofenster). false = Befehl nimmt keine Körper an.
    @discardableResult
    func pickBodyDirectly(_ index: Int) -> Bool {
        guard model.bodies.indices.contains(index) else { return false }
        if let cmd = command {
            let order = [cmd.activeInput] + cmd.inputs.indices.filter { $0 != cmd.activeInput }
            guard let input = order.first(where: { cmd.inputs.indices.contains($0) && cmd.inputs[$0].accepts.contains(.bodies) })
            else { return false }
            cmd.activeInput = input
            guard cmd.pick(.body(index), kind: .bodies) else { return false }
            cmd.error = nil
            refreshCommandPreview()
            return true
        }
        guard tool == .select else { return false }
        model.toggleBody(index, exclusive: true)
        return true
    }

    /// Antippen im Viewport bei offenem Befehl.
    fileprivate func commandTapped(face tappedFace: FaceRef?, edge: EdgeRef?, region: RegionRef?, point: SIMD3<Float>?) {
        guard let cmd = command, let driver = commandDriver else { return }
        // Während der Vorschau zeigt das Netz andere Flächennummern: echte Fläche unter dem Punkt suchen
        let face: FaceRef? = model.hasPreview ? tappedFace.flatMap { model.originalFace($0, near: point) } : tappedFace
        // N1 (Build 41): Kantennummern der Vorschau ebenso auf den Ausgangskörper abbilden. Blechbefehle bilden
        // Kanten selbst über die Vorschau ab (SheetEdgePicks.midpoint an shownBodies) – dort unverändert lassen.
        let mapsEdges = model.hasPreview && !cmd.id.rawValue.hasPrefix("sheet")
        let edgeRef: EdgeRef? = edge.flatMap { found -> EdgeRef? in
            guard model.bodies.indices.contains(found.body) else { return nil }
            return mapsEdges ? originalEdge(found) : found
        }
        // Kante nur in der Vorschau (keine passende Kante am Ausgangskörper): nicht als Tippen ins Leere werten
        if edge != nil, edgeRef == nil, face == nil, region == nil { return }
        let tap = CommandTap(face: face, edge: edgeRef, region: region, point: point.map { SIMD3<Double>($0) })
        if driver.tapped(tap, cmd, self) { return }
        if tap.isEmpty {
            // Ins Leere: ein Extrudieren ohne Ergebnis schließt wie „Auswahl aufheben“ (Shapr3D)
            if cmd.id == .extrude, cmd.editing == nil, !model.hasPreview { cancelCommand() }
            // Shapr3D: Tippen ins Leere beendet auch Abrunden bzw. Fasen mit gültiger Vorschau (wie „Done“)
            if cmd.id == .fillet || cmd.id == .chamfer, cmd.editing == nil, tappedFace == nil, edge == nil,
               canConfirmCommand { confirmCommand() }
            return
        }
        if route(tap, into: cmd) {
            cmd.error = nil
            refreshCommandPreview()
        } else if cmd.inputs.indices.contains(cmd.activeInput) {
            model.message = cmd.inputs[cmd.activeInput].hint
        }
    }

    /// N1 (Build 41): Kante der Vorschau → Kante des echten Körpers. Bezug ist der Mittelpunkt der getroffenen
    /// Vorschaukante; gewählt wird die Kante des Ausgangsnetzes mit dem kleinsten Abstand zu diesem Punkt.
    /// nil = keine passende Kante (z. B. Körper nur in der Vorschau).
    private func originalEdge(_ edge: EdgeRef) -> EdgeRef? {
        let shown = model.shownBodies
        let shape = model.bodies[edge.body].shape
        if shown.indices.contains(edge.body), shown[edge.body].shape === shape { return edge }
        let segments = model.mesh.edgeSegments(of: [edge])
        guard segments.count >= 2 else { return nil }
        // Mittelpunkt der Polylinie (halbe Länge)
        var total: Float = 0
        for i in stride(from: 0, to: segments.count - 1, by: 2) { total += simd_length(segments[i + 1] - segments[i]) }
        var center = (segments[0] + segments[1]) / 2
        var walked: Float = 0
        for i in stride(from: 0, to: segments.count - 1, by: 2) {
            let length = simd_length(segments[i + 1] - segments[i])
            if walked + length >= total / 2, length > 0 {
                center = segments[i] + (segments[i + 1] - segments[i]) * ((total / 2 - walked) / length)
                break
            }
            walked += length
        }
        let original: Mesh
        if let cached = originalEdgeMesh, cached.shape === shape, cached.body == edge.body {
            original = cached.mesh
        } else {
            original = Mesh(shape.triangulate(deflection: 0.05), body: edge.body)
            originalEdgeMesh = (shape, edge.body, original)
        }
        var best: (distance: Float, edge: EdgeRef)?
        for (i, ref) in original.edgeRefs.enumerated() where ref.edge > 0 && i * 2 + 1 < original.edges.count {
            let a = original.edges[i * 2], b = original.edges[i * 2 + 1]
            let ab = b - a
            let lengthSquared = simd_length_squared(ab)
            let t = lengthSquared > 0 ? min(max(simd_dot(center - a, ab) / lengthSquared, 0), 1) : 0
            let distance = simd_length(a + t * ab - center)
            if best.map({ distance < $0.distance }) ?? true { best = (distance, ref) }
        }
        return best?.edge
    }

    /// Pick ins aktive Feld bzw. ins nächste Feld, das ihn annimmt (Fokus springt dorthin).
    @discardableResult
    func route(_ tap: CommandTap, into cmd: ModelCommand) -> Bool {
        let count = cmd.inputs.count
        guard count > 0 else { return false }
        let first = cmd.inputs.indices.contains(cmd.activeInput) ? cmd.activeInput : 0
        for step in 0..<count {
            let index = (first + step) % count
            guard let candidate = pickCandidate(tap, accepts: cmd.inputs[index].accepts) else { continue }
            cmd.activeInput = index
            return cmd.pick(candidate.pick, kind: candidate.kind)
        }
        return false
    }

    /// Was das Antippen für ein Feld mit diesen Arten bedeutet (Bereich vor Fläche, Kante vor Körper).
    func pickCandidate(_ tap: CommandTap, accepts: PickKinds) -> (pick: Pick, kind: PickKinds)? {
        if accepts.contains(.regions), let region = tap.region { return (.region(region), .regions) }
        if accepts.contains(.sketches), let region = tap.region { return (.sketch(region.sketch), .sketches) }
        if accepts.contains(.edges), let edge = tap.edge { return (.edge(edge), .edges) }
        if accepts.contains(.axes), let edge = tap.edge { return (.edge(edge), .axes) }
        if let face = tap.face {
            let planar = model.plane(of: face) != nil
            if accepts.contains(.planarFaces), planar { return (.face(face), .planarFaces) }
            if accepts.contains(.faces) { return (.face(face), .faces) }
            if accepts.contains(.planes), planar { return (.plane(.face(face)), .planes) }
            if accepts.contains(.axes), model.cylinder(of: face) != nil { return (.face(face), .axes) }
        }
        if accepts.contains(.bodies), let body = tap.face?.body ?? tap.edge?.body { return (.body(body), .bodies) }
        if accepts.contains(.points), let point = tap.point {
            return (.point(model.snappedModelPoint(point, tolerance: pickTolerance)), .points)
        }
        return nil
    }
}
