import Foundation
import QuartzCore
import simd

enum SketchTool: String, CaseIterable, Identifiable {
    /// Pfeil: zeichnet nicht, wählt Elemente, verschiebt sie und zieht Eck- und Endpunkte
    case select = "Auswählen"
    case polyline = "Linie"
    case rectangle = "Rechteck"
    case circle = "Kreis"
    case ellipse = "Ellipse"
    case polygon = "Polygon"
    case arc = "Bogen"
    case spline = "Spline"
    case point = "Punkt"
    case text = "Text"
    case offset = "Kante versetzen"
    case project = "Projizieren"
    case trim = "Beschneiden"
    /// Ecke zweier Linien mit einem Bogen abrunden (Skizzenverrundung wie in Fusion 360)
    case fillet = "Abrunden"
    case scale = "Skalieren"
    /// Langloch (Fusion 360 „Slot“): Mittellinie ziehen, dann die Breite
    case slot = "Langloch"
    /// Ecke zweier Linien mit einer Fase abschneiden (Fusion 360 „Sketch Chamfer“)
    case chamfer = "Fase"
    /// Linienende bis zur nächsten Kurve verlängern (Fusion 360 „Extend“)
    case extend = "Verlängern"
    /// Kurve an den Schnittpunkten teilen, ohne etwas zu löschen (Fusion 360 „Break“)
    case breakCurve = "Unterbrechen"
    /// Kurve an der angetippten Stelle in zwei Teile trennen (Fusion 360 „Split“ an einem Punkt, SketchCut.swift)
    case splitAtPoint = "Teilen an Punkt"
    /// Gewählte Elemente an einer Linie spiegeln (Fusion 360 „Mirror“)
    case mirror = "Spiegeln"
    /// Gewählte Elemente in Zeilen und Spalten vervielfältigen (Fusion 360 „Rectangular Pattern“)
    case rectPattern = "Rechteckmuster"
    /// Gewählte Elemente um einen Punkt vervielfältigen (Fusion 360 „Circular Pattern“)
    case circPattern = "Kreismuster"
    /// Länge, Radius, Abstand und Winkel antippen (Fusion 360 „Messen“): zeigt z. B., ob zwei Linien parallel sind
    case measure = "Messen"

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .select: "sc.select"
        case .polyline: "sc.line"
        case .rectangle: "sc.rect"
        case .circle: "sc.circle"
        case .ellipse: "sc.ellipse"
        case .polygon: "sc.polygon"
        case .arc: "sc.arc3"
        case .spline: "sc.spline"
        case .point: "sc.point"
        case .text: "sc.sketch_text"
        case .offset: "sc.offset"
        case .project: "sc.project"
        case .trim: "sc.trim"
        case .fillet: "sc.sketch_fillet"
        case .scale: "sc.sketch_scale"
        case .slot: "sc.slot"
        case .chamfer: "sc.sketch_chamfer"
        case .extend: "sc.extend"
        case .breakCurve: "sc.sketch_break"
        case .splitAtPoint: "scissors.badge.ellipsis"
        case .mirror: "sc.sketch_mirror"
        case .rectPattern: "sc.sketch_rect_pattern"
        case .circPattern: "sc.sketch_circ_pattern"
        case .measure: "sc.measure"
        }
    }

    /// Untertitel in der Werkzeugleiste (Variante des Werkzeugs).
    var subtitle: String? {
        switch self {
        case .select: "Verschieben, Größe"
        case .polyline: "Automatisch"
        case .arc: "3 Punkte"
        case .text: "Schrift als Profil"
        case .offset: "Kurven versetzen"
        case .project: "Körperkanten"
        case .trim: "Bis Schnittpunkt, auch wischen"
        case .fillet: "Ecke antippen"
        case .scale: "Auswahl oder alles"
        case .chamfer: "Ecke antippen"
        case .extend: "Linienende antippen"
        case .breakCurve: "An Schnittpunkten teilen"
        case .splitAtPoint: "An der Stelle trennen"
        case .mirror: "Auswahl, zuletzt Achse"
        case .rectPattern, .circPattern: "Auswahl vervielfältigen"
        case .measure: "Länge, Abstand, Winkel"
        default: nil
        }
    }
}

/// Varianten des Rechteck-Werkzeugs (wie Shapr3D).
enum RectangleMode: String, CaseIterable, Identifiable {
    case center = "Mitte"
    case diagonal = "Diagonal"
    case threePoint = "3 Punkte"
    /// Diagonal mit abgerundeten Ecken (SolidCraft „Rounded rectangle“, Eckradius eintippbar)
    case rounded = "Abgerundet"

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .center: "sc.rect_center"
        case .diagonal: "sc.rect"
        case .threePoint: "sc.rect3"
        case .rounded: "sc.rect_rounded"
        }
    }
}

/// Standardebenen durch den Ursprung. Die Normale zeigt zur Seite, von der aus man auf die Ebene blickt.
enum BasePlane: String, CaseIterable, Identifiable, Codable {
    case top = "Oben"
    case bottom = "Unten"
    case front = "Vorne"
    case back = "Hinten"
    case right = "Rechts"
    case left = "Links"

    var id: Self { self }

    var normal: SIMD3<Double> {
        switch self {
        case .top: [0, 0, 1]
        case .bottom: [0, 0, -1]
        case .front: [0, -1, 0]
        case .back: [0, 1, 0]
        case .right: [1, 0, 0]
        case .left: [-1, 0, 0]
        }
    }
}

/// Ebene im Raum mit lokalem 2D-Koordinatensystem (u, v) für die Skizze.
struct SketchPlane: Codable {
    var origin: SIMD3<Double>
    var u: SIMD3<Double>
    var v: SIMD3<Double>
    var normal: SIMD3<Double>
    /// true, wenn die Ebene auf einer Körperfläche liegt (Normale zeigt aus dem Material).
    var isOnFace: Bool
    /// Körper, auf dessen Fläche skizziert wird (Ziel für „Vereinigen“).
    var sourceBody: Int?
    /// Mitte der angezeigten Ebenenscheibe (bei Flächen ein Punkt der Fläche).
    var anchor: SIMD3<Double>
    /// Standardebene, falls die Skizze auf einer liegt.
    var base: BasePlane?

    static let ground = SketchPlane.base(.top)

    /// Standardebene, entlang der Normale um offset verschoben.
    static func base(_ side: BasePlane, offset: Double = 0) -> SketchPlane {
        var plane = SketchPlane(point: side.normal * offset, normal: side.normal, isOnFace: false)
        plane.base = side
        return plane
    }

    /// Ebene durch point mit Normale normal. Der Ursprung liegt dem Weltursprung am nächsten,
    /// damit das Raster bei achsparallelen Flächen auf ganzen Millimetern bleibt.
    /// u zeigt waagerecht, v bei senkrechten Ebenen nach oben.
    init(point: SIMD3<Double>, normal n: SIMD3<Double>, isOnFace: Bool, sourceBody: Int? = nil) {
        let normal = simd_normalize(n)
        let u: SIMD3<Double> = abs(normal.z) > 0.99
            ? [1, 0, 0]
            : simd_normalize(simd_cross(SIMD3<Double>(0, 0, 1), normal))
        self.init(origin: normal * simd_dot(point, normal), u: u, v: simd_cross(normal, u),
                  normal: normal, isOnFace: isOnFace)
        self.sourceBody = sourceBody
        anchor = point
    }

    init(origin: SIMD3<Double>, u: SIMD3<Double>, v: SIMD3<Double>, normal: SIMD3<Double>, isOnFace: Bool) {
        self.origin = origin
        self.u = u
        self.v = v
        self.normal = normal
        self.isOnFace = isOnFace
        anchor = origin
    }

    var name: String { isOnFace ? "Fläche" : base?.rawValue ?? "Ebene" }

    func world(_ p: SIMD2<Double>) -> SIMD3<Double> {
        origin + p.x * u + p.y * v
    }

    func world(direction d: SIMD2<Double>) -> SIMD3<Double> {
        d.x * u + d.y * v
    }

    func local(_ p: SIMD3<Double>) -> SIMD2<Double> {
        let d = p - origin
        return SIMD2(simd_dot(d, u), simd_dot(d, v))
    }

    /// Richtung eines positiven Extrusionswerts: „Abziehen“ auf einer Fläche geht ins Material.
    func extrusionSign(mode: ExtrudeMode) -> Double {
        mode == .cut && isOnFace ? -1 : 1
    }
}

/// Kurve oder Kontur, die das Versatz-Werkzeug versetzt.
private struct OffsetTarget {
    enum Kind {
        case loop(SketchLoop)
        case segment(SketchSegment)
    }

    var kind: Kind
    /// Ansatzpunkt und Richtung des Ziehpfeils (positiver Versatz)
    var anchor: Point2
    var direction: Point2
}

/// Maß am Element, das beim Aufziehen angezeigt und danach direkt geändert werden kann.
struct SketchDimension: Identifiable {
    enum Kind: Hashable {
        case width, height, diameter, radius, length
        /// Abstand (zwei Punkte, Punkt–Linie) und Winkel zweier Linien in Grad
        case distance, angle
    }

    /// Was eine Eingabe in das Maßfeld ändert.
    enum Target {
        /// Nur Anzeige
        case display
        /// Maß eines Elements (Breite, Höhe, Durchmesser, Radius, Länge)
        case entity(Int)
        /// Vorhandenes treibendes Maß (Index in constraints)
        case constraint(Int)
        /// Neues treibendes Maß aus der Auswahl
        case create(SketchConstraint.Variant)
        /// Wertfeld der SolidCraft-Klickfolge (Schlüssel wie in SketchToolOptions.locked)
        case live(String)
    }

    var kind: Kind
    var value: Double
    /// Ansatz am Element (lokal) und Richtung, in die das Etikett abgesetzt wird.
    var position: Point2
    var direction: Point2
    var isEditable: Bool
    /// Gemessene Punkte (lokal) für die Maßlinie mit Pfeilen; leer = nur Etikett.
    var span: [Point2] = []
    /// Eindeutig je Maß (ein Eingabefeld im Viewport)
    var id = ""
    var target: Target = .display
    /// Winkel beim Zeichnen: Richtung des Bezugsschenkels (normiert) und überstrichener Winkel im Bogenmaß
    /// (Vorzeichen = Drehsinn) – für Winkelbogen bzw. Quadrat bei 90°
    var reference = Point2(1, 0)
    var sweep: Double = 0
    /// Treibendes Maß: true = fest (grünes Schloss), false = gelöst (rot, frei verschiebbar), nil = kein Schloss
    var lockState: Bool?

    var prefix: String {
        switch kind {
        case .diameter: "Ø "
        case .radius: "R "
        case .angle: "∠ "
        default: ""
        }
    }

    /// Dasselbe Maß mit Kennung und Ziel.
    func tagged(_ id: String, _ target: Target) -> SketchDimension {
        var copy = self
        copy.id = id
        copy.target = target
        if case .display = target { copy.isEditable = false }
        return copy
    }
}

/// Einschränkung bzw. Aktion der rechten Spalte, die auf die passende Auswahl wartet
/// (wie in Fusion 360: erst das Symbol, dann die Elemente antippen).
enum SketchPendingAction: Equatable {
    case constraint(ConstraintKind)
    case detach
    case construction

    var title: String {
        switch self {
        case .constraint(let kind): kind.rawValue
        case .detach: "Trennen"
        case .construction: "Konstruktion erstellen"
        }
    }

    /// Was jetzt anzutippen ist.
    var hint: String {
        switch self {
        case .constraint(let kind): kind.selectionHint
        case .detach: "Trennen: Element oder gemeinsamen Punkt antippen, dessen Verbindungen gelöst werden sollen."
        case .construction: "Konstruktion erstellen: Elemente antippen, die zu Hilfslinien werden sollen."
        }
    }
}

/// Zustand der aktuellen Skizze: Elemente, Werkzeugeingabe, Fang, geschlossene Bereiche.
/// Bekommt Punkte im lokalen System der Skizzenebene vom Viewport.
@MainActor
final class SketchController: ObservableObject {
    @Published var isActive = false {
        didSet {
            if !isActive {
                isChoosingPlane = false
                pendingTextAnchor = nil
                reset()
                plane = .ground
            }
        }
    }
    /// Beim Start einer Skizze ohne gewählte Fläche: Standardebene antippen.
    @Published var isChoosingPlane = false
    @Published private(set) var basePlane: BasePlane = .top
    /// Build 98 (Kai): nach „Fertig“ bzw. „Abbrechen“ verschwindet die Leiste, bis wieder gezeichnet wird
    @Published var inputFinished = false

    @Published var tool: SketchTool = .select {
        didSet {
            // Eine erneute Zuweisung desselben Werkzeugs darf eine laufende
            // Klickfolge (z. B. Bogen mit bereits gesetztem Startpunkt) nicht beenden.
            // Swift ruft didSet auch bei einer unveränderten Wertzuweisung auf.
            guard oldValue != tool else { return }
            inputFinished = false
            if tool == .polyline || tool == .arc { lineVariant = tool }
            // Werkzeugwechsel beendet Verformen bzw. Pfad wählen (Änderungen bleiben)
            if tool != .select, textDeformMode != nil { textDeformMode = nil }
            // Formgenerator gilt nur, solange er selbst das Polygon-Werkzeug gestartet hat (ShapeGenerator.swift)
            if oldValue != tool, generatedShape != nil { generatedShape = nil }
            finishInput()
        }
    }
    /// Zuletzt benutzte Variante der Kachel „Linie/Bogen“ (Antippen startet sie, langes Drücken zeigt alle)
    @Published private(set) var lineVariant: SketchTool = .polyline
    /// Für Geräte ohne Apple Pencil: ein Finger zeichnet statt zu verschieben.
    /// Im Simulator standardmäßig an, weil die Maus dort als Finger zählt.
    #if targetEnvironment(simulator)
    @Published var fingerDraws = true
    #else
    @Published var fingerDraws = false
    #endif
    @Published var plane: SketchPlane = .ground {
        didSet { reset() }
    }
    /// Fangraster für Skizze und 3D-Ziehpfeile; wird je Projekt in grid.json gespeichert.
    var gridStorageFolder: URL?
    @Published var gridStep: Double = 1 {
        didSet {
            if gridStep != oldValue { GridSettings.store(gridStep, automatic: options.gridAuto, in: gridStorageFolder) }
        }
    }

    /// Eine ausdrückliche Rasterwahl hat Vorrang vor dem zoomabhängigen 1-2-5-Raster.
    func chooseGridStep(_ step: Double) {
        guard step.isFinite, step > 0 else { return }
        gridStep = step
        options.gridAuto = false
    }

    /// Die U-Schrittweite gilt beim freien Linienziehen auch für die Länge ab dem Startpunkt.
    /// Ein XY-Raster allein kann bei diagonalen Linien keine gerasterte Länge garantieren.
    /// Build 41: nur mit eingeschaltetem Rasterfang (snapKinds .grid); mindestens ein Schritt – unter halber
    /// Schrittweite fiel der Endpunkt sonst auf den Startpunkt (Länge 0).
    /// Build 46 (Kai): Länge immer in Schritten – die gewählte Rasterweite, sonst (Auto bzw. Raster aus) 1 mm.
    /// roundAngle = freie Richtung (ohne Leitlinie): Winkel zur Waagerechten in ganzen Grad.
    func steppedLineEnd(_ directionPoint: Point2, from start: Point2, roundAngle: Bool = false) -> Point2 {
        guard snapEnabled, !snapSuspended else { return directionPoint }
        // Build 58 (Kai): die gewählte Weite („U“) ist immer die Zeichnungseinheit, auch ohne Rasterfang
        let step = gridStep.isFinite && gridStep > 0 ? gridStep : 1
        var delta = directionPoint - start
        let length = simd_length(delta)
        guard length.isFinite, length > 1e-9 else { return directionPoint }
        if roundAngle {
            let degrees = (atan2(delta.y, delta.x) * 180 / .pi).rounded()
            let radians = degrees * .pi / 180
            delta = Point2(cos(radians), sin(radians)) * length
        }
        let steps = max(1, (length / step).rounded())
        guard steps.isFinite else { return directionPoint }
        return start + delta * (steps * step / length)
    }
    /// Fang insgesamt (Magnet in der rechten Leiste)
    @Published var snapEnabled = true
    /// Shapr3D „Auto-Constraining“: beim Zeichnen gefundene Richtungen (waagerecht, senkrecht, parallel,
    /// rechtwinklig) werden als Einschränkung angelegt
    @Published var autoConstrain = UserDefaults.standard.object(forKey: "autoConstrain") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoConstrain, forKey: "autoConstrain") }
    }
    /// Richtungssperre für den nächsten Strich (Linie, gedrehtes Rechteck)
    @Published var directionLock: DirectionLock?
    /// Bezugslinie für die Sperre „parallel“ bzw. „senkrecht“: zuletzt erkannte bzw. zuletzt gezeichnete Linie
    private(set) var lockReference: SketchCurveRef?
    /// Beim aktuellen Fang erkannte Beziehung zu einer vorhandenen Linie
    private(set) var inferredRelation: InferredRelation?
    /// Einzelne Fangarten; werden für die nächste Sitzung gemerkt.
    @Published var snapKinds: Set<SnapKind> = SketchController.storedSnapKinds() {
        didSet { UserDefaults.standard.set(snapKinds.map(\.rawValue), forKey: Self.snapKindsKey) }
    }
    /// Eckenzahl für das Polygon-Werkzeug; ändert auch das zuletzt gezeichnete Polygon.
    @Published var polygonSides = 5 {
        didSet {
            if case .regularPolygon(let center, let radius, _, let angle) = entities.last, polygonSides >= 3 {
                entities[entities.count - 1] = .regularPolygon(center: center, radius: radius, sides: polygonSides,
                                                               angle: angle)
                entitiesChanged()
            }
        }
    }
    @Published var splineKind: SplineKind = .fit {
        didSet { changed() }
    }
    /// Spline: Punkte setzen, Freihand oder Punkt einfügen (Varianten der Kachel, siehe SketchSplineTools.swift)
    @Published var splineInput: SplineInput = .points {
        didSet { if oldValue != splineInput { finishSpline() } }
    }
    /// Spline-Tangentengriff, der gerade gezogen wird (SketchSplineHandles.swift)
    var splineHandleDrag: SplineHandleDrag?
    /// Radiusgriff an Bogen bzw. Kreis, der gerade gezogen wird (SketchArcHandle.swift)
    var radiusHandleDrag: RadiusHandleDrag?
    /// Verschiebe-, Skalier- bzw. Drehgriff eines Texts, der gerade gezogen wird (SketchTextTransform.swift)
    var textTransformDrag: TextTransformDrag?
    /// Verschieben, Skalieren bzw. Drehen der ganzen Auswahl (SketchSelectionTransform.swift, Build 68)
    var selectionTransformDrag: SelectionTransformDrag?
    /// Projizieren › Kontur nachfahren (SketchTrace.swift, Build 80)
    var trace = TraceState()
    /// Verformen eines gewählten Texts (SketchTextDeformHandles.swift): aktiver Griffmodus (nil = keine
    /// Verformungsgriffe) und der Griff, der gerade gezogen wird
    @Published var textDeformMode: SketchTextDeformMode? {
        didSet { textDeformModeChanged(from: oldValue) }
    }
    var textDeformDrag: TextDeformDrag?
    /// Stand der Skizze beim Einschalten eines Verformungs- bzw. Pfadmodus: „Abbrechen“ kehrt dorthin zurück
    /// (Ende der Datei, „Verformen bzw. Pfad: Fertig und Abbrechen“)
    private var textDeformSession: (snapshot: Snapshot, undoCount: Int, text: Int?)?
    @Published var rectangleMode: RectangleMode = .diagonal {
        didSet {
            rectangleBase = nil
            cancelClickShape()
            changed()
        }
    }
    /// Faktor für das Skalieren-Werkzeug.
    @Published var scaleFactor: Double = 2
    /// Radius für das Abrunden-Werkzeug (mm)
    @Published var filletRadius: Double = 2
    /// Abstand für das Fasen-Werkzeug (mm, auf beiden Linien gleich)
    @Published var chamferDistance: Double = 2
    @Published var circleMode: CircleMode = .center {
        didSet {
            stepBase = nil
            cancelClickShape()
            changed()
        }
    }
    @Published var arcMode: ArcMode = .threePoint {
        didSet {
            stepBase = nil
            cancelClickShape()
            arcChord = nil
            changed()
        }
    }
    @Published var polygonMode: PolygonMode = .inscribed {
        didSet { if oldValue != polygonMode { cancelClickShape() } }
    }
    /// Formgenerator (ShapeLibrary.swift, ShapeGenerator.swift): gewählte Form, gezeichnet mit dem Ablauf des
    /// Polygons (Mitte, dann Größe/Drehung). nil = gewöhnliches Polygon.
    @Published var generatedShape: GeneratedShape? {
        didSet {
            if oldValue?.choice != generatedShape?.choice { cancelClickShape() }
            changed()
        }
    }
    @Published var slotMode: SlotMode = .centerToCenter {
        didSet {
            stepBase = nil
            cancelClickShape()
            changed()
        }
    }
    // Muster der Auswahl (Rechteck: Spalten entlang x, Zeilen entlang y; Kreis: um einen gewählten Punkt)
    @Published var patternColumns = 3 { didSet { changed() } }
    @Published var patternRows = 1 { didSet { changed() } }
    @Published var patternSpacingX: Double = 10 { didSet { changed() } }
    @Published var patternSpacingY: Double = 10 { didSet { changed() } }
    @Published var circularCount = 6 { didSet { changed() } }
    @Published var circularAngle: Double = 360 { didSet { changed() } }
    /// Neue Elemente als Konstruktionsgeometrie (zählen nicht als Profil).
    @Published var constructionMode = false
    /// Werkzeug-Eigenschaften und Eingabestil (SolidCraft-Palette)
    lazy var options: SketchToolOptions = {
        let options = SketchToolOptions()
        options.onLockedChange = { [weak self] in self?.changed() }
        return options
    }()
    /// SolidCraft-Klickfolge der Zeichenwerkzeuge (SketchClickTool.swift)
    var click = SketchClickState()
    /// Eingabeart des aktuellen Fangs (Stift, Finger, Schweben) – setzt der Viewport
    var snapInput: SnapInput = .pencil
    /// Halbe Bildhöhe des Viewports in mm (für das feine Raster nach SolidCraft `grid_step`) – setzt der Viewport
    var viewHalfHeight = 0.0
    /// Werte der Projektvariablen für getippte Ausdrücke in den Wertfeldern – setzt der Viewport
    var variableValues: [String: Double] = [:]
    /// SolidCraft-Fang während eines Strichs bzw. beim Schweben
    var activeCandidate: SnapCandidate?
    var hoverCandidate: SnapCandidate?
    /// Fang-Bestand nach SolidCraft (Punkte, Kurven, Schnitte), neu bei jeder Geometrieänderung
    var inference = SketchInference()
    /// Geweckter Kreismittelpunkt (SolidCraft `woken_centre`)
    var wokenCenter: Point2?
    /// SolidCraft-Fang: gemerkte Fangpunkte (Ende, Mitte, Schnitt, Zentrum) nahe dem Stift, die die Anzeige markiert.
    var clickTrackedPoints: [(kind: SnapKind, point: Point2)] = []
    /// Zählt gesetzte Punkte der Klickfolge (der Viewport gibt dabei einen leichten Klick)
    var placedPointCount = 0
    /// Freiheitsgrade, zwischengespeichert je Geometrie- und Bedingungsstand
    var dofCache: (revision: Int, constraints: Int, value: (remaining: Int, total: Int, ok: Bool))?
    // Skizzenpalette (wie in Fusion 360): was beim Skizzieren angezeigt wird
    @Published var showsGrid = true
    @Published var showsProfiles = true
    @Published var showsPoints = true
    @Published var showsDimensions = true
    /// Kai: feste (grüne) Maße nur als kleines, dünnes Schloss zeigen; antippen öffnet das Maß
    @Published var collapsesLockedDimensions = UserDefaults.standard.object(forKey: "collapsesLockedDimensions") as? Bool ?? true {
        didSet { UserDefaults.standard.set(collapsesLockedDimensions, forKey: "collapsesLockedDimensions") }
    }
    @Published var showsConstraintBadges = true
    @Published var showsConstruction = true
    /// Hinweis für die Oberfläche (z. B. Einschränkung nicht möglich).
    @Published var notice: String?
    /// Gewählte Einschränkung, die auf passende Elemente wartet
    @Published private(set) var pendingAction: SketchPendingAction?
    @Published var offsetKind: OffsetKind = .loop {
        didSet {
            offsetTarget = nil
            updateOffsetPreview()
        }
    }
    @Published var offsetDistance: Double = 2 {
        didSet { updateOffsetPreview() }
    }
    // Text
    @Published var textHeight: Double = 10
    @Published var textFont = SketchText.fonts[0].name
    @Published var textAlignment: TextAlignmentOption = .left
    /// Gesetzt, wenn das Text-Werkzeug eine Position bekommen hat; die Oberfläche fragt dann den Inhalt ab.
    @Published var pendingTextAnchor: Point2?

    @Published private(set) var entities: [SketchEntity] = []
    @Published private(set) var constraints: [SketchConstraint] = []
    /// Indizes der Konstruktionselemente
    @Published private(set) var construction: Set<Int> = []
    /// Ausgewählte Punkte und Kurven (Finger antippen), in Auswahlreihenfolge
    @Published private(set) var selection: [SketchRef] = []
    /// Hilfspunkte (kleine Dreiecke): Mitte zweier gewählter Punkte. Fangbar und selbst wieder wählbar,
    /// so lassen sich Mitten von Mitten bilden. Sie gehören nicht zur gespeicherten Skizze.
    @Published private(set) var marks: [Point2] = []
    @Published private(set) var selectedMarks: [Int] = []
    /// Per Stiftdruck gemerkte Fangpunkte (höchstens einer wartet auf den zweiten)
    @Published private(set) var capturedPoints: [Point2] = []
    /// Linien mit demselben Winkel wie die gerade gezeichnete (leuchten grün)
    private(set) var parallelLines: [[Point2]] = []
    /// Geschlossene Bereiche (Außenkontur mit Löchern), größter zuerst.
    @Published private(set) var regions: [SketchRegion] = []
    @Published private(set) var offsetPreview: [SketchEntity] = []
    @Published private(set) var liveLabel: String?
    /// Zählt jede Änderung; veröffentlicht wird nur außerhalb laufender Striche.
    @Published private(set) var revision = 0
    /// Ändert sich nur, wenn sich die Elemente ändern (für Bereichsfüllungen).
    @Published private(set) var geometryRevision = 0

    /// Fang während eines Strichs bzw. beim Schweben des Stifts. Nicht veröffentlicht:
    /// Schweben aktualisiert nur den Viewport, nicht die Oberfläche.
    private(set) var activeSnap: SnapResult?
    private(set) var hoverSnap: SnapResult?
    /// Knoten in Stiftnähe (Enden, Mitten, Zentren, Schnittpunkte).
    private(set) var hoverNodes: [Point2] = []

    private var loops: [SketchLoop] = []
    private var snapIndex = SnapIndex()
    private var dragStart: Point2?
    private var dragCurrent: Point2?
    /// Ungefangene Stiftpunkte des laufenden Strichs (Gesten: Kreis/Bogen aus dem Linienwerkzeug, Kritzeln)
    private var strokeSamples: [Point2] = []
    /// Linienwerkzeug: erkannter Kreis bzw. Bogen des laufenden Strichs (Vorschau)
    private(set) var strokeShape: SketchEntity?
    /// Kreis aufziehen: erkannte Abhängigkeit (tangential, gleicher Radius, durch Punkt)
    private var circleInference: CircleInference?
    /// Finger liegt auf dem Bildschirm, während der Stift zeichnet (wie Shapr3D): das Linienwerkzeug
    /// zeichnet dann einen tangentialen Bogen am Ende des Linienzugs.
    var arcModifier = false {
        didSet {
            // Einmal während eines Strichs aufgelegt, bleibt der Strich ein Bogen (auch wenn der Finger
            // inzwischen verrutscht oder abgehoben wurde)
            if arcModifier, dragStart != nil { startArcMidStroke() }
            // Build 53 (Kai): Finger auf, während die Linie gelb (gleich lang wie eine andere) ist – die Länge bleibt,
            // der Stift dreht nur noch; ohne Gelb hält der Finger an Punkten fest (fingerPointLock)
            if arcModifier, !oldValue {
                fingerLengthLock = options.isSolidCraft ? currentEqualLengthLock() : nil
            } else if !arcModifier {
                fingerLengthLock = nil
            }
            if arcModifier != oldValue {
                // Hinweis nur, wenn der Stift gerade schwebt oder zeichnet – nicht beim Verschieben mit einem Finger
                if arcModifier, fingerFreesSnap, snapEnabled, hoverSnap != nil || dragStart != nil {
                    notice = Self.fingerSnapNotice
                } else if !arcModifier, notice == Self.fingerSnapNotice {
                    notice = nil
                }
                changed()
            }
        }
    }
    private static let fingerSnapNotice = "Fang aus, solange der Finger aufliegt"
    /// Build 176 (Kai: Spline-Punkt rastete auf die gestrichelte Ausrichtung ein, er wollte ihn knapp daneben
    /// setzen): Liegt ein Finger auf, während der Stift schwebt oder zeichnet, ruht der gesamte Fang – der Punkt
    /// landet genau unter der Stiftspitze. Ausnahmen: im Linienwerkzeug bedeutet der Finger weiter den Bogen bzw.
    /// (SolidCraft-Stil) das Festhalten an Punkten und Längen; im Auswahlwerkzeug ändert er nichts.
    var fingerFreesSnap: Bool { arcModifier && tool != .polyline && tool != .select }
    /// Mit dem Finger festgehaltene Linienlänge (Build 53); ref = gleich lange Linie für die Bedingung
    var fingerLengthLock: (length: Double, ref: SketchCurveRef?)?
    private var arcLatched = false
    /// Bogen ohne Finger (Werkzeugrad bzw. Knopf „Bogen“): der nächste Strich mit dem Linienwerkzeug wird ein
    /// tangentialer Bogen, danach geht es mit Linien weiter
    @Published var arcNext = false
    /// Build 129 (Kai, nach Shapr3D „Automatisch“): Stift beim Linienzeichnen geschüttelt – dieses Stück wird ein
    /// tangentialer Bogen (nochmal schütteln: wieder Linie)
    @Published var lineArcShake = false
    /// Letzte Stiftpunkte zum Erkennen des Schüttelns (Punkt, Zeit)
    var shakeTrail: [(point: Point2, time: TimeInterval)] = []
    /// Tangentialbogen: dieselbe Kreisbahn über die andere Seite zwischen den Endpunkten führen.
    @Published var tangentArcOpposite = false
    /// Ein Finger liegt auf (auch einer, den der Viewport nicht als Bogen-Taste gezählt hat): Strich wird Bogen
    func latchArc() {
        guard dragStart != nil, tool == .polyline, !arcLatched else { return }
        startArcMidStroke()
        changed()
    }

    /// Wie Shapr3D: Linie ziehen und mitten im Strich den Finger auflegen. Das bisher gezogene gerade Stück
    /// wird als Linie übernommen, der Strich geht ab der Stiftspitze als tangentialer Bogen weiter.
    /// (Vorher wurde der ganze Strich zum Bogen ab dem Strichanfang – am Ende kam Unsinn bzw. eine Gerade heraus.)
    private func startArcMidStroke() {
        guard !arcLatched else { return }
        arcLatched = true
        guard tool == .polyline, let start = dragStart, let current = dragCurrent else { return }
        // Nur wenn der Stift seit dem Aufsetzen wirklich ein Stück gerade gezogen hat – und zwar am Ende des
        // Linienzugs weiter. Vorher wurde vom Linienzug-Ende gemessen: Setzte der Stift am Anfang an (Bogen zum
        // Schließen), entstand sofort eine Gerade quer zum Anfang und der Bogen war unmöglich.
        guard simd_distance(start, current) > strokeTolerance else { return }
        if let end = chainEnd, simd_distance(end, start) > 1e-6 { return }
        endLineStroke(start: start, end: current)
        guard chainEnd != nil else { return }
        dragStart = current
        strokeSamples = [current]
        strokeShape = nil
    }
    /// Bogen-Modus für den laufenden Strich
    /// (nur im klassischen Eingabestil; im SolidCraft-Stil unterdrückt ein aufgelegter Finger den Fang)
    var arcActive: Bool { !options.isSolidCraft && (arcModifier || arcLatched) }
    /// Fangradius des laufenden Strichs
    private var strokeTolerance = 1.0
    /// Hilfslinien zu gemerkten Punktpaaren: Verbindung und Mittelsenkrechte („Mittellinie“), nur Anzeige
    @Published private(set) var guideLines: [(mark: Point2, lines: [[Point2]])] = []
    private var chainStart: Point2?
    private var chainEnd: Point2? {
        didSet { if chainEnd == nil { chainTapped = false } }
    }
    /// Linienzug per Antippen begonnen (Punkt für Punkt); nach einem Strich false: kein Gummiband zum Stift
    private var chainTapped = false
    private var arcChord: (start: Point2, end: Point2)?
    /// Zweistufige Werkzeuge (Kreis 3 Punkte, Bogen um Mittelpunkt, Langloch): erster Zug steht, der zweite folgt
    private var stepBase: (start: Point2, end: Point2)?
    /// Bogen um Mittelpunkt: überstrichener Winkel des zweiten Zugs (folgt dem Stift, auch über 180°)
    private var arcSweep = 0.0
    private var arcLastAngle = 0.0
    private(set) var splinePoints: [Point2] = []
    private var offsetTarget: OffsetTarget?
    /// Zuletzt gezeichnetes Element, dessen Maße noch änderbar sind.
    var editableIndex: Int? {
        // Jede neue Zuweisung (anderes Element, Auswahl, Löschen) beendet die Gruppe – Elementnummern können sich
        // inzwischen verschoben haben
        didSet { editableGroup = nil }
    }
    /// Build 152 (Kai): Formen aus mehreren Elementen (Langloch) – weitere Elemente, deren Maße zusammen mit
    /// editableIndex gezeigt werden. Wird nach editableIndex gesetzt und gilt, bis editableIndex neu gesetzt wird.
    var editableGroup: (owner: Int, extra: [Int])?

    /// Elemente, deren Maße nach dem Zeichnen änderbar sind: das zuletzt gezeichnete und seine Begleiter
    var editableIndices: [Int] {
        guard let index = editableIndex else { return [] }
        if let group = editableGroup, group.owner == index { return [index] + group.extra }
        return [index]
    }
    /// Rechteck mit 3 Punkten: erste Kante steht, Höhe folgt.
    private var rectangleBase: (start: Point2, end: Point2)?
    /// Pfeil-Werkzeug: Element unter dem Stift, das gezogen wird
    private var selectDrag: SelectDrag?
    /// Pfeil-Werkzeug: Aufsetzpunkt (Tippen ohne Ziehen wählt beim Abheben)
    private var selectStart: (point: Point2, tolerance: Double)?

    /// Stand vor jeder Änderung (für Rückgängig).
    private struct Snapshot {
        var entities: [SketchEntity]
        var constraints: [SketchConstraint]
        var construction: Set<Int>
        var chainStart: Point2?
        var chainEnd: Point2?
    }
    private var undoStack: [Snapshot] = [] {
        didSet { undoRevision &+= 1 }
    }
    /// Zählt jede Änderung des Rückgängig-Stapels (Formgenerator: Neuzeichnen nur, solange seit dem Setzen nichts geschah)
    private(set) var undoRevision = 0

    private static let snapKindsKey = "snapKinds"
    /// Fangarten, die es beim letzten Speichern gab; neu hinzugekommene sind zunächst an
    private static let knownSnapKindsKey = "snapKindsKnown"

    private static func storedSnapKinds() -> Set<SnapKind> {
        let defaults = UserDefaults.standard
        defer { defaults.set(SnapKind.allCases.map(\.rawValue), forKey: knownSnapKindsKey) }
        guard let raw = defaults.stringArray(forKey: snapKindsKey) else { return Set(SnapKind.allCases) }
        let known = Set(defaults.stringArray(forKey: knownSnapKindsKey) ?? SnapKind.allCases.prefix(8).map(\.rawValue))
        return Set(raw.compactMap(SnapKind.init(rawValue:))).union(SnapKind.allCases.filter { !known.contains($0.rawValue) })
    }

    /// Projizierte Körpergeometrie für 3D-Leitpunkte und entfernte Kanten (beim Öffnen der Skizze gesetzt).
    var modelGuides = SketchGuides() {
        didSet {
            snapIndex = SnapIndex(entities: entities, guides: modelGuides)
            inference = SketchInference(entities: entities, construction: construction, modelPoints: modelGuides.points)
        }
    }
    /// Build 64 (Kai): Zwei per Schweben gemerkte Punkte zusätzlich mit einer Konstruktionslinie verbinden
    @Published var pairConstructionLine = UserDefaults.standard.object(forKey: "pairConstructionLine") as? Bool ?? false {
        didSet { UserDefaults.standard.set(pairConstructionLine, forKey: "pairConstructionLine") }
    }
    /// Shapr3D „Zeigen › Leitpunkte“: Knoten in Stiftnähe anzeigen
    @Published var showsGuidePoints = UserDefaults.standard.object(forKey: "showsGuidePoints") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsGuidePoints, forKey: "showsGuidePoints") }
    }
    /// Shapr3D „Zeigen › Einrasthinweise“: Art des Fangs als Schild am Stift
    @Published var showsSnapHints = UserDefaults.standard.object(forKey: "showsSnapHints") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsSnapHints, forKey: "showsSnapHints") }
    }
    /// Kurzes Klicken im Stift bzw. iPad, wenn ein neuer Fangpunkt greift (Haptik wie bei SketchUp-Inferenzen)
    @Published var snapHaptics = UserDefaults.standard.object(forKey: "snapHaptics") as? Bool ?? true {
        didSet { UserDefaults.standard.set(snapHaptics, forKey: "snapHaptics") }
    }
    /// Build 43 (Kai): Die Linie endet nach jedem Strich; Länge und Winkel bleiben als Maße zum Ändern stehen.
    /// Weitergezeichnet wird, indem man das Linienende wieder antippt bzw. dort ansetzt. Aus = Linienzug wie bisher.
    @Published var lineSingleStroke = UserDefaults.standard.object(forKey: "lineSingleStroke") as? Bool ?? true {
        didSet { UserDefaults.standard.set(lineSingleStroke, forKey: "lineSingleStroke") }
    }
    /// Kurzer akustischer Klick, wenn der Fang „Gleiche Länge“ neu einrastet.
    @Published var equalLengthClick = UserDefaults.standard.object(forKey: "equalLengthClick") as? Bool ?? true {
        didSet { UserDefaults.standard.set(equalLengthClick, forKey: "equalLengthClick") }
    }
    /// Leiser Klick, sobald ein End-, Mittel-, Zentrum-, Schnitt- oder Körperpunkt durch ruhiges Schweben gemerkt wird.
    @Published var pointSnapClick = UserDefaults.standard.object(forKey: "pointSnapClick") as? Bool ?? true {
        didSet { UserDefaults.standard.set(pointSnapClick, forKey: "pointSnapClick") }
    }
    /// „Haptik beim Zeichnen“ (Kai): Maßband-Ticken, während der Stift entlang von Leitlinien, Winkeln und Kurven
    /// zieht. Aus = nur noch ein Klick beim Einrasten.
    @Published var drawHaptics = UserDefaults.standard.object(forKey: "drawHaptics") as? Bool ?? true {
        didSet { UserDefaults.standard.set(drawHaptics, forKey: "drawHaptics") }
    }
    /// Stift drücken während des Zeichnens: Fang nur für diesen Strich aus (Kai)
    @Published var snapSuspended = false

    /// Winkelfang mit Verweilen (Kai: „Snap-Loch“ 15° → 19° bei kurzen Linien): Ein Winkelschritt bzw. eine
    /// parallele/rechtwinklige Richtung wird nur angezeigt (Winkelschild rot) und rastet erst ein, wenn der Stift
    /// kurz ruhig darauf bleibt. Bis dahin bleibt jeder Zwischenwinkel erreichbar.
    private var angleDwell: (direction: Point2, since: CFTimeInterval)?
    private var angleAccepted: Point2?
    /// Letzter Stiftpunkt des laufenden Strichs (für das Einrasten nach dem Verweilen ohne Bewegung)
    private var lastStrokePoint: (point: Point2, tolerance: Double)?
    static let angleDwellTime: CFTimeInterval = 0.4
    /// Richtung, auf die der Stift gerade zielt (fürs rote Winkelschild), solange sie noch nicht eingerastet ist
    private(set) var angleCandidate = false

    // MARK: Zustand

    var hasProfile: Bool { !regions.isEmpty }
    var isEmpty: Bool { entities.isEmpty && !isInProgress }
    var canUndo: Bool { !undoStack.isEmpty || isInProgress || offsetTarget != nil }
    /// In dieser Skizzensitzung wurde etwas gezeichnet oder geändert bzw. eine Eingabe läuft (Kai: „Abbrechen“
    /// und „Fertig“ unten nur dann zeigen). Jede Änderung legt vorher einen Stand auf den Rückgängig-Stapel
    /// (`remember()`); der Stapel beginnt mit jeder Sitzung leer (`load`/`reset`). Alles zurückgenommen = nichts geändert.
    var hasSessionChanges: Bool {
        !undoStack.isEmpty || isInProgress || offsetTarget != nil || textDeformMode != nil
    }
    var isInProgress: Bool {
        dragStart != nil || hasOpenChain || arcChord != nil || !splinePoints.isEmpty || rectangleBase != nil
            || stepBase != nil || !click.isEmpty || click.press != nil
    }
    /// Zweiter Schritt eines zweistufigen Werkzeugs steht aus
    var isWaitingForSecondStep: Bool { stepBase != nil }
    var isWaitingForRectangleHeight: Bool { rectangleBase != nil }
    /// Offener Linienzug per Antippen. Das gemerkte Linienende nach einem Strich (Anschluss für Bögen) zählt
    /// nicht – die Linie ist fertig.
    var hasOpenChain: Bool { chainEnd != nil && chainTapped }
    var hasOpenSpline: Bool { !splinePoints.isEmpty }
    var isWaitingForArcBulge: Bool { arcChord != nil }
    var hasOffsetTarget: Bool { offsetTarget != nil }

    /// Ansatz und Richtung des Versatz-Pfeils (lokal).
    var offsetHandle: (anchor: Point2, direction: Point2)? {
        offsetTarget.map { ($0.anchor, $0.direction) }
    }

    // MARK: Ebene

    func choose(_ side: BasePlane) {
        basePlane = side
        isChoosingPlane = false
        plane = .base(side)
    }

    /// Zurück auf die zuletzt gewählte Standardebene (z. B. nach einer Fläche).
    func useBasePlane() {
        plane = .base(basePlane)
    }

    /// Abstand der Standardebene vom Ursprung entlang ihrer Normale.
    var planeOffset: Double {
        get { plane.isOnFace ? 0 : simd_dot(plane.origin, plane.normal) }
        set { plane = .base(plane.base ?? basePlane, offset: newValue) }
    }

    /// Gespeicherte Skizze zum Bearbeiten laden.
    func load(plane: SketchPlane, entities: [SketchEntity], constraints: [SketchConstraint] = [],
              construction: Set<Int> = []) {
        isChoosingPlane = false
        if let base = plane.base { basePlane = base }
        self.plane = plane
        self.entities = entities
        self.constraints = constraints
        self.construction = construction
        selection = []
        marks = []
        guideLines = []
        selectedMarks = []
        capturedPoints = []
        undoStack = []
        entitiesChanged()
    }

    // MARK: Eingabe

    func began(at point: Point2, tolerance: Double) {
        // Der Stift setzt auf: Schwebe-Fadenkreuz aus
        hoverSnap = nil
        hoverNodes = []
        if tool == .project, hasTraceLoops {
            // Build 80: Kontur nachfahren
            traceBegan(at: point, tolerance: tolerance)
            return
        }
        if tool == .select {
            // Wartet eine Bedingung, wählt der Stift nur (Griffe ziehen erst danach wieder)
            if pendingAction == nil {
                // Griffe des gewählten Elements zuerst: Textgriffe greifen auch nicht gewählte Texte und
                // überdeckten sonst Spline- und Radiusgriffe, die über einem Text liegen
                if beginSplineHandleDrag(at: point, tolerance: tolerance) { return }  // Spline-Tangentengriffe
                if beginRadiusHandleDrag(at: point, tolerance: tolerance) { return }  // Radiusgriff Bogen/Kreis
                if beginTextTransformDrag(at: point, tolerance: tolerance) { return }  // Textgriffe
                if beginTextDeformDrag(at: point, tolerance: tolerance) { return }  // Text verformen
                if beginSelectionTransformDrag(at: point, tolerance: tolerance) { return }  // Auswahlrahmen
            }
            beginSelectDrag(at: point, tolerance: tolerance)
            return
        }
        // SolidCraft: Klickfolge (SketchClickTool.swift)
        if clickKind != nil {
            clickBegan(at: point, tolerance: tolerance)
            return
        }
        let anchor: Point2? = switch tool {
        case .polyline: chainEnd
        case .spline: splinePoints.last
        default: nil
        }
        let p = snap(point, tolerance: tolerance, anchor: anchor)
        dragStart = p
        dragCurrent = p
        strokeSamples = [point]
        strokeShape = nil
        strokeTolerance = tolerance
        arcLatched = arcModifier || (arcNext && tool == .polyline)
        if tool == .arc, arcMode == .center, let base = stepBase {
            let a0 = atan2(base.end.y - base.start.y, base.end.x - base.start.x)
            arcLastAngle = atan2(p.y - base.start.y, p.x - base.start.x)
            arcSweep = remainder(arcLastAngle - a0, 2 * .pi)
        }
        hoverSnap = nil
        hoverNodes = []
        changed()
    }

    func moved(to point: Point2, tolerance: Double) {
        if tool == .project, hasTraceLoops {
            traceMoved(to: point, tolerance: tolerance)
            return
        }
        if tool == .select {
            if moveTextTransformDrag(to: point, tolerance: tolerance) { return }  // Textgriffe
            if moveTextDeformDrag(to: point, tolerance: tolerance) { return }  // Text verformen
            if moveSplineHandleDrag(to: point, tolerance: tolerance) { return }  // Spline-Tangentengriffe
            if moveRadiusHandleDrag(to: point, tolerance: tolerance) { return }  // Radiusgriff Bogen/Kreis
            if moveSelectionTransformDrag(to: point, tolerance: tolerance) { return }  // Auswahlrahmen
            moveSelectDrag(to: point, tolerance: tolerance)
            return
        }
        if clickKind != nil {
            clickMoved(to: point, tolerance: tolerance)
            return
        }
        guard let start = dragStart else { return }
        // Strich beginnt woanders als am Ende des offenen Linienzugs (z. B. an einer Rechteckecke): neue Linie
        // ab dem eingerasteten Startpunkt statt Fortsetzung des alten Zugs. Ausnahmen: Antippen (Punkt für
        // Punkt), Bogen-Taste und der schließende Strich ab dem Zuganfang.
        if tool == .polyline, !arcActive, let end = chainEnd, simd_distance(end, start) > strokeTolerance,
           simd_distance(start, point) > strokeTolerance,
           chainStart.map({ simd_distance($0, start) > strokeTolerance }) ?? true {
            chainStart = nil
            chainEnd = nil
        }
        lastStrokePoint = (point, tolerance)
        dragCurrent = snap(point, tolerance: tolerance, anchor: strokeAnchor)
        if strokeSamples.count < 4000 { strokeSamples.append(point) }
        if tool == .polyline, strokeSamples.count % 4 == 0 { strokeShape = recognizedShape() }
        if tool == .arc, arcMode == .center, let base = stepBase, let current = dragCurrent,
           simd_distance(current, base.start) > 1e-9 {
            let angle = atan2(current.y - base.start.y, current.x - base.start.x)
            arcSweep += remainder(angle - arcLastAngle, 2 * .pi)
            arcLastAngle = angle
        }
        if tool == .circle, let center = dragStart {
            circleInference = nil
            if !Self.isPointSnap(activeSnap?.kind), let found = inferCircle(center: center, raw: point, tolerance: tolerance) {
                circleInference = found
                dragCurrent = found.point
                activeSnap = SnapResult(point: found.point, kind: .onCurve)
            }
        }
        // Der Stift liefert bis zu 240 Punkte pro Sekunde: nicht jedes Mal die Oberfläche neu aufbauen,
        // der Viewport zeichnet selbst neu.
        changed(publish: false)
    }

    func ended(at point: Point2, tolerance: Double) {
        if tool == .project, hasTraceLoops {
            traceEnded(at: point, tolerance: tolerance)
            return
        }
        if tool == .select {
            if endTextTransformDrag(at: point, tolerance: tolerance) { return }  // Textgriffe
            if endTextDeformDrag(at: point, tolerance: tolerance) { return }  // Text verformen
            if endSplineHandleDrag(at: point, tolerance: tolerance) { return }  // Spline-Tangentengriffe
            if endRadiusHandleDrag(at: point, tolerance: tolerance) { return }  // Radiusgriff Bogen/Kreis
            if endSelectionTransformDrag(at: point, tolerance: tolerance) { return }  // Auswahlrahmen
            endSelectDrag(at: point, tolerance: tolerance)
            return
        }
        if clickKind != nil {
            clickEnded(at: point, tolerance: tolerance)
            // „Fang aus“ (Stift drücken) gilt nur für diesen Strich – blieb in der Klickfolge sonst dauerhaft aus
            resetStrokeSnapState()
            return
        }
        guard let start = dragStart else { return }
        let previewed = dragCurrent, previewedKind = activeSnap?.kind, previewedRelation = inferredRelation
        var end = snap(point, tolerance: tolerance, anchor: strokeAnchor)
        var endKind = activeSnap?.kind
        strokeRelation = inferredRelation
        // Beim Abheben zittert der Stift: es gilt der zuletzt angezeigte (eingerastete) Punkt, sonst springt
        // eine gerade noch parallele Linie im letzten Moment aus dem Fang
        if let previewed, strokeSamples.count > 1, let last = strokeSamples.last,
           simd_distance(last, point) <= tolerance * 0.5 {
            end = previewed
            endKind = previewedKind
            strokeRelation = previewedRelation
        }
        let samples = strokeSamples + [point]
        // Angezeigter Kreis/Bogen des runden Strichs: wird übernommen, auch wenn die Erkennung mit dem
        // letzten (zittrigen) Punkt knapp scheitert – vorher wurde trotz Halbkreis-Vorschau eine Gerade daraus
        let previewShape = strokeShape
        // Angezeigter tangentialer Bogen: genau dieser wird übernommen (nicht neu berechnet)
        let shownArc = tool == .polyline && arcActive ? previewed.flatMap { arcPreview(to: $0) } : nil
        circleInference = nil
        let arcStroke = arcActive
        arcLatched = false
        dragStart = nil
        dragCurrent = nil
        activeSnap = nil
        activeCandidate = nil
        parallelLines = []
        // Die Sperre gilt für einen Strich (wie die Werkzeugmodi in SketchUp für iPad)
        directionLock = nil
        strokeSamples = []
        strokeShape = nil
        resetStrokeSnapState()

        // Kritzeln über Elemente löscht sie (in allen Zeichenwerkzeugen)
        if Self.scribbleTools.contains(tool), !arcStroke, arcChord == nil, stepBase == nil,
           StrokeGesture.isScribble(samples, tolerance: tolerance) {
            eraseScribbled(samples, tolerance: tolerance)
            changed()
            return
        }

        switch tool {
        case .rectangle:
            endRectangleStroke(start: start, end: end)
        case .circle where circleMode == .twoPoint:
            if let circle = SketchShapes.circle(diameterFrom: start, to: end) { add(circle, editable: true) }
        case .circle where circleMode == .threePoint:
            if let base = stepBase {
                stepBase = nil
                if let circle = SketchShapes.circle(through: base.start, end, base.end) { add(circle, editable: true) }
            } else if simd_distance(start, end) > 1e-6 {
                stepBase = (start, end)
            }
        case .circle:
            var radius = simd_distance(start, end)
            let inference = Self.isPointSnap(endKind) ? nil : inferCircle(center: start, raw: point, tolerance: tolerance)
            if let inference { radius = inference.radius }
            if radius > 0 {
                add(.circle(center: start, radius: radius), editable: true)
                inferConstraints(forNew: entities.count - 1, center: start, inference: inference)
            }
        case .ellipse:
            let radii = simd_abs(end - start)
            if radii.x > 0, radii.y > 0 {
                add(.ellipse(center: start, radii: radii), editable: true)
                inferConstraints(forNew: entities.count - 1, center: start, inference: nil)
            }
        case .polygon where generatedShape != nil:
            placeGeneratedShape(center: start, through: end)
        case .polygon:
            if let polygon = SketchShapes.polygon(center: start, through: end, sides: polygonSides, mode: polygonMode) {
                add(polygon, editable: true)
                inferConstraints(forNew: entities.count - 1, center: start, inference: nil)
            }
        case .polyline:
            // Finger aufgelegt: tangentialer Bogen am Ende des Linienzugs
            if arcStroke {
                // Zuletzt mit dem ungefangenen Stiftpunkt: ein Fang darf den Bogen nie zur Geraden machen
                if let arc = shownArc ?? arcPreview(to: end, origin: start, samples: samples)
                    ?? arcPreview(to: point, origin: start, samples: samples) {
                    commitTangentArc(arc)
                    arcNext = false
                    break
                }
                // Bogen verlangt, aber weder tangential noch aus dem Strich möglich: Halbkreis von Anfang bis
                // Ende, zur Seite, zu der der Strich ausholt (sonst links). Nie eine Gerade.
                if let half = Self.semicircle(from: start, to: end, samples: samples) {
                    add(half)
                    chainStart = chainStart ?? start
                    chainEnd = end
                    arcNext = false
                    break
                }
                notice = "Kein Bogen möglich: Anfang und Ende liegen aufeinander – Gerade gezeichnet."
            }
            // Rund gezogen: Kreis bzw. Bogen statt Linie
            if !endShapeStroke(samples, start: start, end: end, tolerance: tolerance, preview: previewShape) {
                endLineStroke(start: start, end: end)
                if !arcStroke, simd_distance(start, end) > tolerance,
                   StrokeGesture.length(samples) > simd_distance(start, end) * 1.3 {
                    // Rund gezogen, aber keine Bogen-Taste und keine Erkennung: sagen, warum es gerade wurde
                    notice = "Gerade gezeichnet – für einen Bogen beim Zeichnen einen Finger auflegen."
                }
            }
        case .arc where arcMode == .center:
            // Fusion 360: Mittelpunkt zum Start ziehen, dann das Ende (der Bogen folgt dem Stift)
            if let base = stepBase {
                stepBase = nil
                if let arc = SketchShapes.arc(center: base.start, start: base.end, sweep: arcSweep) {
                    add(arc, editable: true)
                }
            } else if simd_distance(start, end) > 1e-6 {
                stepBase = (start, end)
            }
        case .arc:
            // Shapr3D: Enden aufziehen, dann die Wölbung ziehen
            if let chord = arcChord {
                if circleThrough(chord.start, end, chord.end) != nil {
                    arcChord = nil
                    add(.arc(start: chord.start, mid: end, end: chord.end), editable: true)
                }
            } else if simd_distance(start, end) > 1e-6 {
                arcChord = (start, end)
            }
        case .spline where splineInput == .freehand:
            endFreehandSpline(samples, start: start, end: end, raw: point, tolerance: tolerance)
        case .spline where splineInput == .insert:
            insertSplinePoint(at: point, tolerance: tolerance)
        case .spline:
            endSplineStroke(start: start, end: end)
        case .point:
            add(.point(end))
        case .text:
            pendingTextAnchor = end
        case .offset:
            pickOffset(at: end, tolerance: tolerance)
        case .trim:
            // Über mehrere Kurven gewischt: jedes überstrichene Stück (SketchCut.swift). Sonst wie Antippen,
            // mit dem ungefangenen Punkt: der Fang würde auf Schnittpunkte springen
            if !trimSwiped(samples, tolerance: tolerance) { trim(at: point, tolerance: tolerance) }
        case .fillet:
            filletCorner(at: point, tolerance: tolerance)
        case .chamfer:
            filletCorner(at: point, tolerance: tolerance, chamfer: true)
        case .slot:
            if let base = stepBase {
                stepBase = nil
                if let shapes = slotEntities(base: base, through: end) { addGroup(shapes) }
            } else if simd_distance(start, end) > 1e-6 {
                stepBase = (start, end)
            }
        case .extend:
            extendLine(at: point, tolerance: tolerance)
        case .breakCurve:
            breakCurve(at: point, tolerance: tolerance)
        case .splitAtPoint:
            splitCurve(at: point, snapped: end, tolerance: tolerance)
        case .mirror, .rectPattern, .circPattern:
            // Antippen wählt Elemente (bzw. beim Spiegeln zuletzt die Achse), angewendet wird über die Karte
            select(at: point, tolerance: tolerance)
        case .measure:
            measure(at: point, tolerance: tolerance)
        case .project, .scale, .select:
            // Projizieren übernimmt der Viewport (braucht die Körperkanten), Skalieren die Parameterkarte
            break
        }
        changed()
    }

    /// Rechteck je nach Variante: Diagonal (Ecke zu Ecke), Mitte (Mitte zu Ecke), 3 Punkte (Kante, dann Höhe).
    private func endRectangleStroke(start: Point2, end: Point2) {
        switch rectangleMode {
        case .diagonal, .rounded:
            let size = end - start
            if size.x != 0, size.y != 0 {
                add(.rectangle(corner: start, size: size), editable: true)
                autoDefineRectangle(entities.count - 1)
            }
        case .center:
            let half = end - start
            if half.x != 0, half.y != 0 {
                add(.rectangle(corner: start - half, size: half * 2), editable: true)
                autoDefineRectangle(entities.count - 1)
            }
        case .threePoint:
            if let base = rectangleBase {
                rectangleBase = nil
                let corners = Self.threePointCorners(base.start, base.end, end)
                if abs(signedArea(corners)) > 1e-9 {
                    add(.polyline(corners, closed: true))
                    autoDefineRectangle(entities.count - 1)
                }
            } else if simd_distance(start, end) > 1e-6 {
                rectangleBase = (start, end)
            }
        }
    }

    /// Ecken eines gedrehten Rechtecks: Kante a–b, Höhe bis zur Lotlinie durch p.
    static func threePointCorners(_ a: Point2, _ b: Point2, _ p: Point2) -> [Point2] {
        let n = rightNormal(b - a)
        let h = simd_dot(p - a, n)
        return [a, b, b + n * h, a + n * h]
    }

    /// Fang-Ausnahmen des Strichs zurücksetzen (Stift-Drücken, Winkel-Verweilen).
    private func resetStrokeSnapState() {
        snapSuspended = false
        angleDwell = nil
        angleAccepted = nil
        angleCandidate = false
        lastStrokePoint = nil
    }

    func cancelStroke() {
        resetStrokeSnapState()
        if let drag = selectDrag {
            if drag.hasMoved {
                entities = drag.original
                if let mark = drag.undoBefore { rollBackUndo(mark) } else if !undoStack.isEmpty { undoStack.removeLast() }
                entitiesChanged()
            }
            selectDrag = nil
        }
        selectStart = nil
        // Radiusgriff: bis dahin Gezogenes bleibt (ein Rückgängig-Schritt)
        radiusHandleDrag = nil
        cancelTextTransformDrag()  // Textgriffe: Gezogenes bleibt
        cancelSelectionTransformDrag()  // Auswahlrahmen: Gezogenes bleibt
        cancelTextDeformDrag()  // Verformungsgriffe: Gezogenes bleibt
        dragStart = nil
        dragCurrent = nil
        strokeSamples = []
        strokeShape = nil
        circleInference = nil
        arcLatched = false
        activeSnap = nil
        activeCandidate = nil
        // Klickfolge: abgebrochene Berührung setzt nichts (schon gesetzte Punkte bleiben)
        click.press = nil
        parallelLines = []
        changed()
    }

    // MARK: Abhängigkeiten erkennen (wie Fusion 360)

    /// Erkannte Abhängigkeit beim Aufziehen eines Kreises: Radius rastet ein, beim Loslassen wird die
    /// passende Einschränkung gesetzt (variant bekommt die Kurve des neuen Kreises).
    struct CircleInference {
        var point: Point2
        var radius: Double
        var label: String
        var variant: ((SketchCurveRef) -> SketchConstraint.Variant)?
    }

    static func isPointSnap(_ kind: SnapKind?) -> Bool {
        guard let kind else { return false }
        return [.endpoint, .midpoint, .center, .intersection, .modelPoint].contains(kind)
    }

    /// Radius, bei dem der Kreis eine Linie oder einen Kreis berührt, denselben Radius wie ein vorhandener
    /// Kreis hat oder durch einen Fangpunkt geht – der nächste innerhalb des Fangradius.
    /// Kai: „er snappt überall ein, er soll nur da einsnappen, wo auch der Stift ist“. Daher zählt ein Berühr-
    /// bzw. Durchgangspunkt nur, wenn er nah an der Stiftspitze liegt (nicht irgendwo sonst auf dem Kreis), und
    /// „Gleicher Radius“ (ohne festen Punkt) nur sehr knapp.
    func inferCircle(center: Point2, raw: Point2, tolerance rawTolerance: Double) -> CircleInference? {
        let current = simd_distance(center, raw)
        let tolerance = rawTolerance * Self.snapSensitivity
        guard snapEnabled, !fingerFreesSnap, current > tolerance else { return nil }
        let direction = (raw - center) / current
        var best: (score: Double, inference: CircleInference)?
        func consider(_ radius: Double, point: Point2?, label: String, weight: Double,
                      variant: ((SketchCurveRef) -> SketchConstraint.Variant)?) {
            guard radius > 1e-6 else { return }
            let score = abs(radius - current) * weight
            // Mit festem Punkt: der Punkt muss unter dem Stift liegen; ohne: nur ein Drittel des Fangradius
            if let point {
                guard simd_distance(point, raw) <= tolerance else { return }
            } else {
                guard score <= tolerance * 0.35 else { return }
            }
            guard score <= tolerance, score < (best?.score ?? .infinity) else { return }
            best = (score, CircleInference(point: point ?? center + direction * radius, radius: radius, label: label,
                                           variant: variant))
        }
        for (index, entity) in entities.enumerated() {
            if case .text = entity { continue }
            for k in 0..<entity.curveCount {
                let ref = SketchCurveRef(entity: index, index: k)
                switch entity.constraintCurve(k) {
                case .line(let a, let b):
                    let d = b - a
                    let lengthSquared = simd_length_squared(d)
                    guard lengthSquared > 1e-12 else { continue }
                    let t = simd_dot(center - a, d) / lengthSquared
                    guard t >= -0.02, t <= 1.02 else { continue }
                    let foot = a + d * t
                    consider(simd_distance(center, foot), point: foot, label: "Tangential an Linie", weight: 1) {
                        .tangent(ref, $0, outside: true)
                    }
                case .circle(let c, let r):
                    consider(r, point: nil, label: "Gleicher Radius", weight: 0.9) { .equalRadius(ref, $0) }
                    let distance = simd_distance(center, c)
                    guard distance > 1e-6 else { continue }
                    let toward = (c - center) / distance
                    if distance > r {
                        consider(distance - r, point: center + toward * (distance - r), label: "Tangential an Kreis",
                                 weight: 1) { .tangent(ref, $0, outside: true) }
                    } else {
                        consider(r - distance, point: center - toward * (r - distance), label: "Tangential innen",
                                 weight: 1) { .tangent(ref, $0, outside: false) }
                    }
                    consider(distance + r, point: center + toward * (distance + r), label: "Umschließt tangential",
                             weight: 1) { .tangent(ref, $0, outside: false) }
                case .other:
                    break
                }
            }
        }
        for p in snapIndex.endpoints + snapIndex.midpoints + snapIndex.centers where simd_distance(p, center) > 1e-6 {
            consider(simd_distance(center, p), point: p, label: "Durch Punkt", weight: 1.1, variant: nil)
        }
        return best?.inference
    }

    /// Nach dem Zeichnen von Kreis, Ellipse bzw. Polygon die erkannten Abhängigkeiten als Einschränkungen setzen:
    /// Mitte einer Linie, auf einer Linie, konzentrisch, sowie tangential bzw. gleicher Radius aus dem Aufziehen.
    /// Die Mitte eines Rechtecks ist ein Griffpunkt und wird schon beim Hinzufügen verbunden (connect).
    private func inferConstraints(forNew index: Int, center: Point2, inference: CircleInference?) {
        guard entities.indices.contains(index) else { return }
        let centerRef = SketchPointRef(entity: index, index: centerIndex(of: index))
        var added: [SketchConstraint.Variant] = []
        var labels: [String] = []
        for (other, entity) in entities.enumerated() where other != index {
            if case .rectangle(let corner, let size) = entity, simd_distance(corner + size / 2, center) < 1e-6 {
                if !labels.contains("Mitte des Rechtecks") { labels.append("Mitte des Rechtecks") }
                continue
            }
            for k in 0..<entity.curveCount {
                let ref = SketchCurveRef(entity: other, index: k)
                switch entity.constraintCurve(k) {
                case .line(let a, let b):
                    if simd_distance((a + b) / 2, center) < 1e-6 {
                        added.append(.midpoint(centerRef, ref))
                        labels.append("Mitte der Linie")
                    } else if simd_distance(a, center) > 1e-6, simd_distance(b, center) > 1e-6,
                              polylineDistance(from: center, to: [a, b], closed: false).distance < 1e-6 {
                        added.append(.pointOnCurve(centerRef, ref))
                        labels.append("Mitte auf Linie")
                    }
                case .circle(let c, _):
                    if simd_distance(c, center) < 1e-6, case .circle = entities[index], case .circle = entity {
                        added.append(.concentric(ref, SketchCurveRef(entity: index, index: 0)))
                        labels.append("Konzentrisch")
                    }
                case .other:
                    break
                }
            }
        }
        if let variant = inference?.variant, let label = inference?.label {
            added.append(variant(SketchCurveRef(entity: index, index: 0)))
            labels.append(label)
        }
        guard !labels.isEmpty else { return }
        let beforeEntities = entities, beforeConstraints = constraints
        constraints += added.map { SketchConstraint(variant: $0) }
        let fixed = Set(entities.indices).subtracting([index])
        if added.isEmpty {
            notice = "Abhängigkeit gesetzt: " + labels.joined(separator: ", ") + "."
        } else if let solved = ConstraintSolver.solve(entities, constraints: constraints, locked: fixed) {
            entities = solved
            notice = "Abhängigkeit gesetzt: " + labels.joined(separator: ", ") + " (mit „Trennen“ rechts lösbar)."
        } else {
            entities = beforeEntities
            constraints = beforeConstraints
        }
        entitiesChanged()
    }

    /// Vorschläge beim Zeichnen von Kreis, Ellipse, Polygon und Rechteck von der Mitte: alle Mitten von
    /// Rechtecken, Kreisen und Linien, an denen der Stift einrastet.
    var suggestionNodes: [(point: Point2, kind: SnapKind)] {
        let centered = tool == .circle || tool == .ellipse || tool == .polygon
            || (tool == .rectangle && rectangleMode == .center)
        guard snapEnabled, centered, dragStart == nil, !options.isSolidCraft else { return [] }
        return snapIndex.centers.map { ($0, SnapKind.center) } + snapIndex.midpoints.map { ($0, SnapKind.midpoint) }
    }

    // MARK: Tangentialer Bogen (Finger aufgelegt)

    /// Richtung, in der ein Linienzug an point weiterläuft: Linie bzw. Bogen, die dort enden (neueste zuerst).
    /// Zeigt vom Element weg, damit der Bogen glatt anschließt.
    func outwardTangent(at point: Point2, tolerance: Double) -> (direction: Point2, entity: Int)? {
        for index in entities.indices.reversed() {
            switch entities[index] {
            case .line(let a, let b) where simd_distance(a, b) > 1e-9:
                if simd_distance(b, point) <= tolerance { return (simd_normalize(b - a), index) }
                if simd_distance(a, point) <= tolerance { return (simd_normalize(a - b), index) }
            case .arc(let a, let m, let b):
                guard let circle = circleThrough(a, m, b) else { continue }
                let counterClockwise = cross2D(m - a, b - m) > 0
                // Laufrichtung des Bogens an einem Punkt (von a über m nach b)
                func travel(_ p: Point2) -> Point2 {
                    let radial = p - circle.center
                    return counterClockwise ? Point2(-radial.y, radial.x) : Point2(radial.y, -radial.x)
                }
                if simd_distance(b, point) <= tolerance, simd_length(travel(b)) > 1e-12 {
                    return (simd_normalize(travel(b)), index)
                }
                if simd_distance(a, point) <= tolerance, simd_length(travel(a)) > 1e-12 {
                    return (simd_normalize(-travel(a)), index)
                }
            default:
                continue
            }
        }
        return nil
    }

    /// Anfang des tangentialen Bogens: Ende des Linienzugs, oder – setzt der Stift an einem anderen
    /// Linien- bzw. Bogenende an – dieses Ende.
    private func arcAnchor(from origin: Point2?) -> (start: Point2, direction: Point2, entity: Int)? {
        let reach = max(strokeTolerance, 1e-6)
        // Stift genau auf einem Linien- bzw. Bogenende angesetzt (eingerastet): dort beginnt der Bogen,
        // auch wenn der Linienzug woanders endet
        if let origin, chainEnd.map({ simd_distance($0, origin) > 1e-6 }) ?? true,
           let tangent = outwardTangent(at: origin, tolerance: 1e-6) {
            return (origin, tangent.direction, tangent.entity)
        }
        if let end = chainEnd, origin.map({ simd_distance($0, end) <= reach * 2 }) ?? true,
           let tangent = outwardTangent(at: end, tolerance: 1e-6) {
            return (end, tangent.direction, tangent.entity)
        }
        if let origin, let tangent = outwardTangent(at: origin, tolerance: reach) {
            let start: Point2 = switch entities[tangent.entity] {
            case .line(let a, let b), .arc(let a, _, let b): simd_distance(a, origin) < simd_distance(b, origin) ? a : b
            default: origin
            }
            return (start, tangent.direction, tangent.entity)
        }
        // Stift irgendwo angesetzt: wie die Linie am Ende des Linienzugs weiter
        if let end = chainEnd, let tangent = outwardTangent(at: end, tolerance: 1e-6) {
            return (end, tangent.direction, tangent.entity)
        }
        return nil
    }

    private func cross2D(_ a: Point2, _ b: Point2) -> Double { a.x * b.y - a.y * b.x }

    /// Bogen vom Ende des Linienzugs nach end, tangential an das letzte Stück.
    private func tangentArc(to end: Point2, from origin: Point2? = nil) -> (entity: SketchEntity, previous: Int)? {
        guard let anchor = arcAnchor(from: origin ?? dragStart),
              let arc = Self.tangentArcShape(start: anchor.start, direction: anchor.direction, end: end) else { return nil }
        return (arc, anchor.entity)
    }

    /// Bogen von start nach end, der in start in Richtung direction losläuft. nil, wenn end (fast) auf der
    /// Verlängerung liegt.
    static func tangentArcShape(start: Point2, direction: Point2, end: Point2,
                                opposite: Bool = false) -> SketchEntity? {
        let d = end - start
        let normal = Point2(-direction.y, direction.x)
        let side = simd_dot(d, normal)
        // Fast gerade weiter: kein Bogen
        guard simd_length(d) > 1e-6, abs(side) > simd_length(d) * 0.02 else { return nil }
        let radius = simd_length_squared(d) / (2 * side)
        let center = start + normal * radius
        let a0 = atan2(start.y - center.y, start.x - center.x)
        let a1 = atan2(end.y - center.y, end.x - center.x)
        var sweep = a1 - a0
        if radius > 0 {
            while sweep <= 0 { sweep += 2 * .pi }
        } else {
            while sweep >= 0 { sweep -= 2 * .pi }
        }
        if opposite { sweep += sweep > 0 ? -2 * .pi : 2 * .pi }
        let middle = a0 + sweep / 2
        let mid = center + Point2(cos(middle), sin(middle)) * abs(radius)
        guard circleThrough(start, mid, end) != nil else { return nil }
        return .arc(start: start, mid: mid, end: end)
    }

    /// Bogen des Bogen-Strichs (Finger aufgelegt): tangential, wenn möglich. Liegt das Ende auf der
    /// Verlängerung der Tangente (dort gibt es keinen tangentialen Bogen, z. B. beim Schließen zum
    /// Linienanfang), folgt der Bogen dem gezogenen Strich: Anfang, weitester Punkt, Ende.
    /// So wird ein gezeichneter Halbkreis immer ein Halbkreis. previous = Element, an das er tangential ansetzt.
    private func arcPreview(to end: Point2, origin: Point2? = nil, samples: [Point2]? = nil)
        -> (entity: SketchEntity, previous: Int?)? {
        if let arc = tangentArc(to: end, from: origin) { return (arc.entity, arc.previous) }
        guard let from = origin ?? dragStart else { return nil }
        // Tangential am Ziel: Endet der Strich an einem Linien- bzw. Bogenende (z. B. am Anfang der ersten
        // Linie), schließt der Bogen dort tangential an – auch wenn der Stift gerade zum Ziel gezogen wurde
        if let target = outwardTangent(at: end, tolerance: 1e-6),
           case .arc(let a, let m, let b)? = Self.tangentArcShape(start: end, direction: target.direction, end: from) {
            return (.arc(start: b, mid: m, end: a), target.entity)
        }
        let points = samples ?? strokeSamples
        let chord = end - from
        let length = simd_length(chord)
        guard length > 1e-6 else { return nil }
        let normal = Point2(-chord.y, chord.x) / length
        guard let far = points.max(by: { abs(simd_dot($0 - from, normal)) < abs(simd_dot($1 - from, normal)) }),
              abs(simd_dot(far - from, normal)) > max(length * 0.05, strokeTolerance * 0.5),
              circleThrough(from, far, end) != nil else { return nil }
        // Durch den weitesten Punkt, aber als Mitte des Bogens (gleich weit von beiden Enden)
        guard let circle = circleThrough(from, far, end) else { return nil }
        let side = simd_dot(far - from, normal) > 0 ? 1.0 : -1.0
        let middle = (from + end) / 2
        let toMiddle = middle - circle.center
        var mid = circle.center + (simd_length(toMiddle) > 1e-9 ? simd_normalize(toMiddle) : normal * side) * circle.radius
        // Die Bogenmitte muss auf der Seite des gezogenen Strichs liegen
        if simd_dot(mid - from, normal) * side < 0 { mid = circle.center * 2 - mid }
        guard circleThrough(from, mid, end) != nil else { return nil }
        return (.arc(start: from, mid: mid, end: end), nil)
    }

    /// Halbkreis von a nach b, ausgebeult zur Seite der weitesten Strichabweichung (gerader Strich: links).
    private static func semicircle(from a: Point2, to b: Point2, samples: [Point2]) -> SketchEntity? {
        let chord = b - a
        let length = simd_length(chord)
        guard length > 1e-6 else { return nil }
        let normal = Point2(-chord.y, chord.x) / length
        let far = samples.max { abs(simd_dot($0 - a, normal)) < abs(simd_dot($1 - a, normal)) }
        let side: Double = far.map { simd_dot($0 - a, normal) < -1e-9 ? -1 : 1 } ?? 1
        let mid = (a + b) / 2 + normal * side * (length / 2)
        guard circleThrough(a, mid, b) != nil else { return nil }
        return .arc(start: a, mid: mid, end: b)
    }

    /// Tangential-Einschränkung zwischen dem gerade angefügten Bogen und dem Element, an das er ansetzt.
    private func addArcTangent(previous: Int?) {
        guard let previous else { return }
        let index = entities.count - 1
        let variant = SketchConstraint.Variant.tangent(SketchCurveRef(entity: previous, index: 0),
                                                       SketchCurveRef(entity: index, index: 0), outside: true)
        constraints.append(SketchConstraint(variant: variant))
        if ConstraintSolver.solve(entities, constraints: constraints, locked: Set(entities.indices)) == nil {
            constraints.removeLast()
        }
    }

    /// Tangentialen Bogen übernehmen; der Linienzug geht an seinem Ende weiter.
    private func commitTangentArc(_ arc: (entity: SketchEntity, previous: Int?)) {
        guard case .arc(let arcBegin, _, let end) = arc.entity else { return }
        // Rückwärts geschlossen: vom Anfang des Linienzugs zu seinem Ende gezogen
        if let first = chainStart, let last = chainEnd, simd_distance(first, arcBegin) < 1e-6,
           simd_distance(last, end) < 1e-6 {
            add(arc.entity, editable: true)
            addArcTangent(previous: arc.previous)
            chainStart = nil
            chainEnd = nil
            entitiesChanged()
            return
        }
        // Bogen an einem anderen Ende angesetzt: dort beginnt ein neuer Linienzug
        if case .arc(let arcStart, _, _) = arc.entity, chainEnd.map({ simd_distance($0, arcStart) > 1e-6 }) ?? true {
            chainStart = arcStart
        }
        add(arc.entity, editable: true)
        addArcTangent(previous: arc.previous)
        if let first = chainStart, simd_distance(first, end) < 1e-6 {
            chainStart = nil
            chainEnd = nil
        } else {
            chainEnd = end
        }
        entitiesChanged()
    }

    // MARK: Stiftgesten

    /// Kritzeln zum Löschen ist aus (Kai: „dafür reicht die Schere“ – Beschneiden bzw. Auswahl + Löschen)
    private static let scribbleTools: Set<SketchTool> = []
    /// Fang feinfühliger als der Trefferradius fürs Antippen: Der Punkt springt erst, wenn der Stift wirklich
    /// nah ist (Kai: „nicht so krasse Sprünge beim Einsnappen“)
    private static let snapSensitivity = 0.6

    /// Linienwerkzeug: Kreis bzw. Bogen, den der laufende Strich ergibt (nil = gerade Linie).
    private func recognizedShape() -> SketchEntity? {
        guard let start = dragStart, let current = dragCurrent,
              let shape = StrokeGesture.recognize(strokeSamples, tolerance: strokeTolerance) else { return nil }
        switch shape {
        case .circle(let center, let radius):
            return .circle(center: center, radius: radius)
        case .arc(let mid):
            let from = chainEnd ?? start
            guard circleThrough(from, mid, current) != nil else { return nil }
            return .arc(start: from, mid: mid, end: current)
        }
    }

    /// Kreis oder Bogen aus einem runden Strich des Linienwerkzeugs übernehmen. false = gerade Linie.
    private func endShapeStroke(_ samples: [Point2], start: Point2, end: Point2, tolerance: Double,
                                preview: SketchEntity? = nil) -> Bool {
        var previewed: StrokeGesture.Shape?
        switch preview {
        case .circle(let center, let radius)?: previewed = .circle(center: center, radius: radius)
        case .arc(_, let mid, _)?: previewed = .arc(mid: mid)
        default: previewed = nil
        }
        guard let shape = StrokeGesture.recognize(samples, tolerance: tolerance) ?? previewed else { return false }
        switch shape {
        case .circle(let center, let rawRadius):
            // Mitte rastet auf vorhandene Punkte ein, der Radius aufs Raster
            let kinds: Set<SnapKind> = [.endpoint, .center, .intersection, .midpoint]
            let snapped = snapEnabled
                ? snapIndex.snap(center, tolerance: tolerance, kinds: kinds, extra: inputPoints, gridStep: 0).point : center
            var radius = rawRadius
            if snapEnabled, gridStep > 0 { radius = max(gridStep, (rawRadius / gridStep).rounded() * gridStep) }
            add(.circle(center: snapped, radius: radius), editable: true)
            // Ein Kreis beendet den Linienzug
            chainStart = nil
            chainEnd = nil
            notice = "Kreis erkannt – Durchmesser lässt sich eintippen, Rückgängig nimmt ihn zurück."
        case .arc(let mid):
            let from = chainEnd ?? start
            // Kai: Bogen zwischen zwei Linien- bzw. Bogenenden schließt tangential an (bei parallelen Linien ein
            // Halbkreis) – egal, wie weit der Stift ausholt. Den Radius ändert man danach am Maß.
            if simd_distance(from, end) > 1e-6, let tangent = outwardTangent(at: from, tolerance: 1e-6),
               outwardTangent(at: end, tolerance: 1e-6) != nil,
               let arc = Self.tangentArcShape(start: from, direction: tangent.direction, end: end) {
                commitTangentArc((arc, tangent.entity))
                notice = "Bogen tangential angeschlossen – der Radius lässt sich eintippen."
                return true
            }
            // Der Bogen muss am Anfang des Strichs ansetzen
            guard let first = samples.first, simd_distance(first, from) <= tolerance * 1.5 || previewed != nil,
                  simd_distance(from, end) > 1e-6, circleThrough(from, mid, end) != nil else { return false }
            if chainEnd == nil { chainStart = from }
            add(.arc(start: from, mid: mid, end: end), editable: true)
            if let first = chainStart, simd_distance(first, end) < 1e-6 {
                chainStart = nil
                chainEnd = nil
            } else {
                chainEnd = end
            }
            notice = "Bogen erkannt – der Linienzug geht am Ende weiter."
        }
        return true
    }

    /// Kritzeln: alle Elemente löschen, über die gekritzelt wurde.
    private func eraseScribbled(_ samples: [Point2], tolerance: Double) {
        let hit = StrokeGesture.scribbledEntities(samples, entities: entities, reach: tolerance * 0.5)
        guard !hit.isEmpty else {
            notice = "Kritzeln löscht Elemente – direkt über eine Linie oder einen Kreis kritzeln."
            return
        }
        remember()
        removeEntities(hit)
        notice = hit.count == 1 ? "1 Element weggekritzelt (Rückgängig holt es zurück)."
            : "\(hit.count) Elemente weggekritzelt (Rückgängig holt sie zurück)."
        entitiesChanged()
    }

    /// Stift drücken bzw. doppeltippen beim Schweben: liegt ein Fangpunkt (Ende, Mitte, Zentrum, Schnittpunkt,
    /// Hilfspunkt) unter dem Stift, wird er gemerkt. false = nichts in der Nähe.
    /// pairs = false: nur Spurpunkt merken. Seit Build 64 schwebt der Stift wieder mit pairs = true:
    /// zwei Punkte ergeben die fangbare Mitte, die Verbindung optional als Konstruktionslinie.
    func captureHovered(at p: Point2, tolerance: Double, pairs: Bool = true, onRemembered: (() -> Void)? = nil) -> Bool {
        // SolidCraft-Klickwerkzeug: derselbe Punkt speist sowohl Objektfangspuren als auch die bisherige
        // Paarfunktion für Abstand, Mittelpunkt und gestrichelte Mittellinie.
        if options.isSolidCraft, clickKind != nil {
            guard let memory = togglePinnedPoint(at: p, tolerance: tolerance) else { return false }
            if memory.added {
                if !pairs {
                    onRemembered?()
                } else if captureSnappedPoint(memory.point) {
                    onRemembered?()
                }
            } else {
                capturedPoints.removeAll { simd_distance($0, memory.point) < 1e-6 }
            }
            // Während des Schwebens den Fang nach der neuen Spur bzw. dem neuen Hilfspunkt neu bestimmen.
            if click.press == nil { clickHover(at: p, tolerance: tolerance) }
            changed()
            return true
        }
        guard pairs else { return false }
        // Auch Körperecken und Kantenmitten (3D-Leitpunkte): auf einer Körperfläche gibt es anfangs nur diese
        let kinds: Set<SnapKind> = [.endpoint, .midpoint, .center, .intersection, .modelPoint]
        guard withHelperSnap(snapIndex.snap(p, tolerance: tolerance * 1.5, kinds: kinds,
                                           extra: marks, gridStep: 0),
                             raw: p, tolerance: tolerance * 1.5, kinds: kinds).kind != nil else {
            return false
        }
        if capturePoint(at: p, tolerance: tolerance) { onRemembered?() }
        return true
    }

    /// Stift über einem Punkt drücken: Fangpunkt (Ende, Mitte, Zentrum, Schnittpunkt, Hilfspunkt) merken.
    /// Zwei gemerkte Punkte ergeben ihre Mitte als neuen Hilfspunkt (Dreieck), der selbst wieder fangbar ist.
    @discardableResult
    func capturePoint(at p: Point2, tolerance: Double) -> Bool {
        let kinds: Set<SnapKind> = [.endpoint, .midpoint, .center, .intersection, .onCurve, .modelPoint]
        let point = withHelperSnap(snapIndex.snap(p, tolerance: tolerance * 1.5, kinds: kinds,
                                                 extra: marks, gridStep: 0),
                                   raw: p, tolerance: tolerance * 1.5, kinds: kinds).point
        let added = captureSnappedPoint(point)
        changed()
        return added
    }

    @discardableResult
    private func captureSnappedPoint(_ point: Point2) -> Bool {
        if let index = capturedPoints.firstIndex(where: { simd_distance($0, point) < 1e-6 }) {
            capturedPoints.remove(at: index)
            notice = nil
            return false
        }
        capturedPoints.append(point)
        if capturedPoints.count >= 2 {
            let a = capturedPoints[0], b = capturedPoints[1]
            let middle = (a + b) / 2
            var lineAdded = false
            if simd_distance(a, b) > 1e-6, !marks.contains(where: { simd_distance($0, middle) < 1e-6 }) {
                // Build 64 (Kai): Mitte als fangbarer Hilfspunkt (Dreieck); die Verbindung der beiden Punkte
                // wahlweise zusätzlich als echte Konstruktionslinie (fangbar, löschbar).
                marks.append(middle)
                // Mittellinie (Verbindung und Mittelsenkrechte) bleibt: Kreismitten fangen an ihren Schnitten
                let half = simd_distance(a, b) * 0.6
                let across = rightNormal(b - a)
                guideLines.append((middle, [[a, b], [middle - across * half, middle + across * half]]))
                if pairConstructionLine { lineAdded = addPairConstructionLine(a, b) }
            }
            capturedPoints = []
            // Wie Messen: Abstand und Lage der beiden Punkte gleich mit anzeigen
            let d = b - a
            let mm = { (value: Double) in value.formatted(.number.precision(.fractionLength(0...3))) }
            notice = "Abstand \(mm(simd_length(d))) mm (ΔX \(mm(abs(d.x))), ΔY \(mm(abs(d.y)))) – Mitte gesetzt (Dreieck, fangbar)" + (lineAdded ? ", Verbindung als Konstruktionslinie." : ", gestrichelt die Mittellinie.")
        } else {
            notice = "Punkt 1 gemerkt – zweiten Punkt merken (Stift darüber drücken bzw. doppeltippen)."
        }
        return true
    }

    /// Build 64: Verbindung zweier gemerkter Punkte als Konstruktionslinie (nicht doppelt anlegen)
    private func addPairConstructionLine(_ a: Point2, _ b: Point2) -> Bool {
        let exists = entities.indices.contains { index in
            guard construction.contains(index), case .line(let p, let q) = entities[index] else { return false }
            return (simd_distance(p, a) < 1e-6 && simd_distance(q, b) < 1e-6)
                || (simd_distance(p, b) < 1e-6 && simd_distance(q, a) < 1e-6)
        }
        guard !exists else { return false }
        remember()
        entities.append(.line(a, b))
        construction.insert(entities.count - 1)
        entitiesChanged()
        return true
    }

    // MARK: Abrunden (Ecke zweier Linien)

    /// Ecke antippen: die beiden Linien werden gekürzt und durch einen tangentialen Bogen mit filletRadius
    /// verbunden. Rechtecke und Linienzüge werden dafür in einzelne Linien zerlegt.
    func filletCorner(at p: Point2, tolerance: Double, chamfer: Bool = false) {
        guard let corner = nearestCorner(to: p, tolerance: tolerance * 1.5) else {
            notice = "Ecke antippen, an der zwei Linien zusammenstoßen."
            changed()
            return
        }
        let radius = chamfer ? chamferDistance : filletRadius
        guard radius > 0 else { return }
        let before = (entities: entities, constraints: constraints, construction: construction)
        let undoBefore = undoMark()
        remember()
        func fail(_ message: String) {
            rollBackUndo(undoBefore)
            entities = before.entities
            constraints = before.constraints
            construction = before.construction
            notice = message
            entitiesChanged()
        }
        for index in entities.indices.reversed() {
            switch entities[index] {
            case .rectangle, .polyline:
                if entities[index].handlePoints.contains(where: { simd_distance($0, corner) < 1e-6 }) { explode(index) }
            default:
                break
            }
        }
        let lines = entities.indices.filter { index in
            guard case .line(let a, let b) = entities[index] else { return false }
            return simd_distance(a, corner) < 1e-6 || simd_distance(b, corner) < 1e-6
        }
        guard lines.count == 2, case .line(let a1, let b1) = entities[lines[0]],
              case .line(let a2, let b2) = entities[lines[1]] else {
            fail("Hier stoßen nicht genau zwei Linien zusammen.")
            return
        }
        let firstAtStart = simd_distance(a1, corner) < 1e-6, secondAtStart = simd_distance(a2, corner) < 1e-6
        let far1 = firstAtStart ? b1 : a1, far2 = secondAtStart ? b2 : a2
        let u1 = simd_normalize(far1 - corner), u2 = simd_normalize(far2 - corner)
        let theta = acos(min(max(simd_dot(u1, u2), -1), 1))
        guard theta > 1e-3, theta < .pi - 1e-3 else {
            fail("Die Linien liegen in einer Flucht – keine Ecke zum Abrunden.")
            return
        }
        // Fase: gleicher Abstand auf beiden Linien; Rundung: Tangentenlänge aus dem Radius
        let t = chamfer ? radius : radius / tan(theta / 2)
        guard t < simd_distance(far1, corner) - 1e-6, t < simd_distance(far2, corner) - 1e-6 else {
            fail(chamfer ? "Fase zu groß für diese Ecke." : "Radius zu groß für diese Ecke.")
            return
        }
        let t1 = corner + u1 * t, t2 = corner + u2 * t
        let bisector = simd_normalize(u1 + u2)
        let center = corner + bisector * (radius / sin(theta / 2))
        let mid = center - bisector * radius
        entities[lines[0]] = firstAtStart ? .line(t1, b1) : .line(a1, t1)
        entities[lines[1]] = secondAtStart ? .line(t2, b2) : .line(a2, t2)
        // Die alte Ecke gibt es nicht mehr
        let pair = Set(lines)
        constraints.removeAll { constraint in
            if case .coincident = constraint.variant { return Set(constraint.entities) == pair }
            return false
        }
        // C7 (Build 41): übernommene Bedingungen der gekürzten Linien behalten, solange sie noch gelten (waagerecht,
        // parallel, Maße der anderen Seiten …); Maße bzw. Punkte an der weggerundeten Ecke gelten nicht mehr
        constraints.removeAll { constraint in
            !constraint.isSuspended && !pair.isDisjoint(with: constraint.entities)
                && !ConstraintSolver.satisfies([constraint], in: entities)
        }
        entities.append(chamfer ? .line(t1, t2) : .arc(start: t1, mid: mid, end: t2))
        let arc = entities.count - 1
        if construction.contains(lines[0]) { construction.insert(arc) }
        connect(arc)
        selection = []
        editableIndex = arc
        notice = nil
        entitiesChanged()
    }

    /// Nächste Ecke (Linienende, Rechteck- oder Linienzugecke) beim Punkt.
    private func nearestCorner(to p: Point2, tolerance: Double) -> Point2? {
        var best: (distance: Double, point: Point2)?
        for entity in entities {
            let corners: [Point2]
            switch entity {
            case .line(let a, let b): corners = [a, b]
            case .rectangle: corners = Array(entity.handlePoints.prefix(4))
            case .polyline(let points, _): corners = points
            default: continue
            }
            for q in corners {
                let d = simd_distance(p, q)
                if d <= tolerance, d < (best?.distance ?? .infinity) { best = (d, q) }
            }
        }
        return best?.point
    }

    /// Rechteck bzw. Linienzug in einzelne, verbundene Linien zerlegen.
    private func explode(_ index: Int) {
        let entity = entities[index]
        let points: [Point2]
        let closed: Bool
        switch entity {
        case .rectangle:
            points = Array(entity.handlePoints.prefix(4))
            closed = true
        case .polyline(let corners, let isClosed):
            points = corners
            closed = isClosed
        default:
            return
        }
        let wasConstruction = construction.contains(index)
        // C7 (Build 41): Bedingungen und Maße am Element merken, removeEntities verwirft sie
        let attached = constraints.filter { $0.entities.contains(index) }
        removeEntities([index])
        let count = closed ? points.count : points.count - 1
        guard count > 0 else { return }
        /// Kante k → Index der neuen Linie
        var lineOf: [Int: Int] = [:]
        for k in 0..<count {
            let a = points[k], b = points[(k + 1) % points.count]
            guard simd_distance(a, b) > 1e-9 else { continue }
            entities.append(.line(a, b))
            lineOf[k] = entities.count - 1
            if wasConstruction { construction.insert(entities.count - 1) }
            connect(entities.count - 1)
        }
        // Kante k → Linie k; Ecke k → Anfang von Linie k bzw. Ende von Linie k − 1. Die Rechteckmitte (Punkt 4) gibt
        // es als Linienpunkt nicht: Bedingungen daran entfallen wie bisher. Andere Elemente rücken wie in
        // removeEntities um eins nach vorn.
        let shifted: (Int) -> Int? = { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
        let point: (SketchPointRef) -> SketchPointRef? = { ref in
            guard ref.entity == index else { return shifted(ref.entity).map { SketchPointRef(entity: $0, index: ref.index) } }
            guard ref.index >= 0, ref.index < points.count else { return nil }
            if let line = lineOf[ref.index] { return SketchPointRef(entity: line, index: 0) }
            let previous = ref.index == 0 ? (closed ? count - 1 : -1) : ref.index - 1
            return lineOf[previous].map { SketchPointRef(entity: $0, index: 1) }
        }
        let curve: (SketchCurveRef) -> SketchCurveRef? = { ref in
            guard ref.entity == index else { return shifted(ref.entity).map { SketchCurveRef(entity: $0, index: ref.index) } }
            return lineOf[ref.index].map { SketchCurveRef(entity: $0, index: 0) }
        }
        constraints += attached.compactMap { $0.remappedRefs(point: point, curve: curve) }
    }

    // MARK: Pfeil-Werkzeug (Auswählen, Verschieben, Größe ändern)

    private struct SelectDrag {
        enum Kind {
            /// Griffpunkt (Ecke, Ende, Zentrum) ziehen
            case handle(Int)
            /// Kante eines Rechtecks bzw. Linienzugs parallel verschieben
            case edge(Int)
            /// Kreis- bzw. Ellipsenrand: Größe ändern
            case radius
            /// Bogen: Wölbung ändern
            case bulge
            /// Ganzes Element verschieben
            case move
        }
        var entity: Int
        var kind: Kind
        var start: Point2
        /// Gegriffener Punkt am Element (Griffpunkt bzw. Aufsetzpunkt)
        var grab: Point2
        var original: [SketchEntity]
        /// Fang ohne das gezogene Element (sonst rastet es an seiner alten Lage ein)
        var snapIndex: SnapIndex
        var hasMoved = false
        /// Rückgängig-Stapel vor dem ersten Bewegen (Abbrechen rollt dorthin zurück)
        var undoBefore: (stack: [Snapshot], textUndoCount: Int?)? = nil
        /// Vollständig bemaßte Gruppe: wird als Ganzes verschoben, nie verzerrt (Kai: Langloch)
        var rigid: Set<Int>? = nil
    }

    private func beginSelectDrag(at p: Point2, tolerance: Double) {
        selectStart = (point: p, tolerance: tolerance)
        selectDrag = nil
        // Wartende Bedingung (Mittelpunkt, parallel …): Antippen wählt nur. Kai: mit dem Stift ging „Punkt + Linie“
        // nicht – schon ein paar Punkte Zittern beim Andrücken machten aus dem Tippen ein Ziehen, der Punkt
        // verrutschte und wurde nicht gewählt (der Finger tippt über die Tipp-Geste und kannte das nicht)
        guard pendingAction == nil else { return }
        guard let ref = pick(at: p, tolerance: tolerance, includeText: true), entities.indices.contains(ref.entity) else {
            return
        }
        let index = ref.entity
        let kind: SelectDrag.Kind
        var grab = p
        switch ref {
        case .point(let point):
            kind = .handle(point.index)
            let handles = entities[index].handlePoints
            if handles.indices.contains(point.index) { grab = handles[point.index] }
        case .curve(let curve):
            switch entities[index] {
            case .circle, .ellipse: kind = .radius
            case .arc: kind = .bulge
            case .rectangle, .polyline: kind = .edge(curve.index)
            default: kind = .move
            }
        }
        let rigid = ConstraintSolver.rigidGroup(containing: index, entities, constraints: constraints)
        let moving = rigid ?? [index]
        let others = entities.indices.filter { !moving.contains($0) }.map { entities[$0] }
        var drag = SelectDrag(entity: index, kind: kind, start: p, grab: grab, original: entities,
                              snapIndex: SnapIndex(entities: others, guides: modelGuides))
        drag.rigid = rigid
        selectDrag = drag
    }

    private func moveSelectDrag(to p: Point2, tolerance: Double) {
        guard var drag = selectDrag else { return }
        if !drag.hasMoved {
            // Kleines Zittern beim Tippen ist noch kein Ziehen
            guard simd_distance(p, drag.start) > tolerance * 0.15 else { return }
            drag.hasMoved = true
            drag.undoBefore = undoMark()
            remember()
        }
        let raw = drag.grab + (p - drag.start)
        var target = raw
        if snapEnabled {
            let result = drag.snapIndex.snap(raw, tolerance: tolerance * Self.snapSensitivity, kinds: snapKinds,
                                             extra: marks, gridStep: gridStep)
            activeSnap = result.kind == nil ? nil : result
            target = result.point
        }
        var result = drag.original
        if let rigid = drag.rigid {
            // Alles bemaßt: nur verschieben – die ganze Gruppe um denselben Versatz, Maße bleiben exakt
            let delta = target - drag.grab
            for member in rigid where result.indices.contains(member) {
                result[member] = drag.original[member].translated(by: delta)
            }
            notice = nil
            selectDrag = drag
            entities = result
            followTextPaths()
            changed(publish: false)
            return
        }
        result[drag.entity] = Self.dragged(drag.original[drag.entity], kind: drag.kind, grab: drag.grab, to: target)
        // Verbundene Elemente folgen über die Einschränkungen (gemeinsame Ecken, Mittelpunkte …)
        if !constraints.isEmpty {
            // Kai: Bogen bzw. Kreis ziehen ändert nur diese Form, Nachbarlinien gleiten (SketchArcResize.swift)
            var local: [SketchEntity]?
            switch drag.kind {
            case .bulge: local = arcBulgeSolution(result, arc: drag.entity)
            case .handle(let k) where k < 2: local = arcEndSolution(result, arc: drag.entity)
            case .radius: local = circleRadiusSolution(result, circle: drag.entity)
            default: local = nil
            }
            guard let solved = local ?? solveKeepingLines(result, moving: drag.entity)?.entities else {
                selectDrag = drag
                notice = "Die Einschränkungen lassen diese Änderung nicht zu (z. B. „Verankern“)."
                changed(publish: false)
                return
            }
            result = solved
        }
        notice = nil
        selectDrag = drag
        entities = result
        followTextPaths()
        changed(publish: false)
    }

    private func endSelectDrag(at p: Point2, tolerance: Double) {
        defer {
            selectDrag = nil
            selectStart = nil
            activeSnap = nil
        }
        if let drag = selectDrag, drag.hasMoved {
            moveSelectDrag(to: p, tolerance: tolerance)
            // Maße des gezogenen Elements bleiben zum Eintippen offen
            editableIndex = drag.entity
            entitiesChanged()
            return
        }
        // Tippen ohne Ziehen: Element wählen bzw. abwählen (wie mit dem Finger)
        let start = selectStart ?? (point: p, tolerance: tolerance)
        select(at: start.point, tolerance: start.tolerance)
        editableIndex = selection.count == 1 ? selection[0].entity : nil
        changed()
    }

    /// Element nach dem Ziehen: aus dem Zustand beim Aufsetzen berechnet, damit sich nichts aufschaukelt.
    private static func dragged(_ entity: SketchEntity, kind: SelectDrag.Kind, grab: Point2, to p: Point2) -> SketchEntity {
        let delta = p - grab
        switch kind {
        case .move:
            return entity.translated(by: delta)
        case .handle(let k):
            return entity.movingHandle(k, to: p) ?? entity.translated(by: delta)
        case .radius:
            switch entity {
            case .circle(let center, _):
                return .circle(center: center, radius: max(simd_distance(center, p), 1e-4))
            case .ellipse(let center, let radii):
                // Gleichmäßig größer bzw. kleiner, Seitenverhältnis bleibt
                let before = simd_distance(center, grab)
                guard before > 1e-9 else { return entity }
                let factor = max(simd_distance(center, p) / before, 1e-4)
                return .ellipse(center: center, radii: radii * factor)
            default:
                return entity.translated(by: delta)
            }
        case .bulge:
            if case .arc(let a, _, let b) = entity, circleThrough(a, p, b) != nil {
                return .arc(start: a, mid: p, end: b)
            }
            return entity
        case .edge(let i):
            switch entity {
            case .rectangle(let corner, let size):
                let lo = simd_min(corner, corner + size), hi = simd_max(corner, corner + size)
                let corners = [corner, corner + Point2(size.x, 0), corner + size, corner + Point2(0, size.y)]
                let a = corners[i % 4], b = corners[(i + 1) % 4]
                var newLo = lo, newHi = hi
                if abs(a.y - b.y) < abs(a.x - b.x) {
                    // Waagrechte Kante: nur in y
                    if abs(a.y - lo.y) < abs(a.y - hi.y) { newLo.y += delta.y } else { newHi.y += delta.y }
                } else {
                    if abs(a.x - lo.x) < abs(a.x - hi.x) { newLo.x += delta.x } else { newHi.x += delta.x }
                }
                let low = simd_min(newLo, newHi), high = simd_max(newLo, newHi)
                guard high.x - low.x > 1e-6, high.y - low.y > 1e-6 else { return entity }
                return .rectangle(corner: low, size: high - low)
            case .polyline(var points, let closed):
                guard points.count >= 2 else { return entity }
                let j = i % points.count, k = (i + 1) % points.count
                points[j] += delta
                points[k] += delta
                return .polyline(points, closed: closed)
            default:
                return entity.translated(by: delta)
            }
        }
    }

    /// Bezugspunkt für Winkelschritte während eines Strichs.
    private var strokeAnchor: Point2? {
        switch tool {
        case .polyline: chainEnd ?? dragStart
        case .arc: arcChord == nil && stepBase == nil ? dragStart : nil
        case .slot: stepBase == nil ? dragStart : nil
        case .rectangle: rectangleMode == .threePoint && rectangleBase == nil ? dragStart : nil
        case .spline: splinePoints.last ?? dragStart
        case .circle where circleMode == .threePoint && stepBase != nil: nil
        case .circle, .polygon: dragStart
        default: nil
        }
    }

    /// Linie: Jeder Strich setzt den nächsten Punkt, zurück zum Startpunkt schließt den Linienzug.
    private func endLineStroke(start: Point2, end: Point2) {
        defer {
            strokeRelation = nil
            directionLock = nil
        }
        // Antippen: Startpunkt setzen, das zweite Antippen beendet die Linie. Nach einem Strich beginnt ein Tipp
        // neu (Kai: kein automatischer Linienzug).
        if simd_distance(start, end) <= 1e-6 {
            if let from = chainEnd, chainTapped {
                guard simd_distance(from, end) > 1e-6 else { return }
                let closed = chainStart.map { simd_distance($0, end) < 1e-6 } ?? false
                add(.line(from, end), editable: true)
                autoConstrainLine(entities.count - 1)
                chainStart = nil
                chainEnd = nil
                chainTapped = false
                if closed {
                    autoDefineClosedChain(endingAt: entities.count - 1)
                    tool = .select
                }
            } else {
                chainStart = start
                chainEnd = end
                chainTapped = true
            }
            return
        }
        // Kai: eine Linie = ein Strich. Nach dem Abheben ist die Linie fertig; ihr Ende bleibt aber als Anschluss
        // gemerkt – für den Bogen per Finger, den Knopf „Bogen“ und den Schlussbogen zum Anfang (Build 65 hatte
        // den Anschluss mit gelöscht, dann zeichnete der Finger lose Striche). Keine Gummiband-Vorschau.
        let from = chainTapped ? (chainEnd ?? start) : start
        guard simd_distance(from, end) > 1e-6 else { return }
        add(.line(from, end), editable: true)
        autoConstrainLine(entities.count - 1)
        if let last = chainEnd, simd_distance(last, from) <= max(strokeTolerance, 1e-6) {
            chainStart = chainStart ?? from
        } else {
            chainStart = from
        }
        chainTapped = false
        if let first = chainStart, simd_distance(first, end) < 1e-6 {
            chainStart = nil
            chainEnd = nil
            autoDefineClosedChain(endingAt: entities.count - 1)
            tool = .select
        } else {
            chainEnd = end
        }
    }

    /// Beziehung, die beim Abheben des Stifts galt (für die automatische Einschränkung)
    private var strokeRelation: InferredRelation?

    /// Neue Linie: erkannte Richtung als Einschränkung festhalten (Shapr3D „Auto-Constraining“).
    private func autoConstrainLine(_ index: Int) {
        guard entities.indices.contains(index), case .line(let a, let b) = entities[index] else { return }
        let ref = SketchCurveRef(entity: index, index: 0)
        lockReference = ref
        guard autoConstrain else { return }
        let d = b - a
        let length = simd_length(d)
        guard length > 1e-9 else { return }
        switch strokeRelation {
        case .parallel(let other)? where entities.indices.contains(other.entity) && other.entity != index:
            constraints.append(SketchConstraint(variant: .parallel(other, ref)))
            lockReference = other
        case .perpendicular(let other)? where entities.indices.contains(other.entity) && other.entity != index:
            constraints.append(SketchConstraint(variant: .perpendicular(other, ref)))
            lockReference = other
        case .mirrored(let other)? where entities.indices.contains(other.entity) && other.entity != index:
            // Gespiegelter Winkel (70° ↔ 110°): hält die Symmetrie zur Senkrechten (SketchAngleSnap.swift)
            constraints.append(SketchConstraint(variant: .equalAngle(other, ref, mirrored: true)))
        default:
            if abs(d.y) <= length * 1e-9 {
                constraints.append(SketchConstraint(variant: .horizontal(ref)))
            } else if abs(d.x) <= length * 1e-9 {
                constraints.append(SketchConstraint(variant: .vertical(ref)))
            }
        }
    }

    /// Linienzug beenden, ohne ihn zu schließen.
    func endChain() {
        chainStart = nil
        chainEnd = nil
        changed()
    }

    /// Spline: Jeder Strich setzt einen Punkt. Ende auf dem ersten Punkt schließt,
    /// Ende auf dem letzten Punkt (nochmal tippen) beendet den Spline.
    private func endSplineStroke(start: Point2, end: Point2) {
        if splinePoints.isEmpty {
            splinePoints = [start]
            if simd_distance(start, end) > 1e-6 { splinePoints.append(end) }
            return
        }
        // Build 126 (Kai): nah am ersten Punkt (Fangweite) schließt auch ohne exakten Fang – vorher blieb der Spline
        // offen, sah geschlossen aus, ergab aber keine Fläche zum Extrudieren
        if splinePoints.count >= 3, let first = splinePoints.first,
           simd_distance(first, end) < max(strokeTolerance * 0.5, 1e-6) {
            add(.spline(points: splinePoints, kind: splineKind, closed: true))
            splinePoints = []
        } else if let last = splinePoints.last, simd_distance(last, end) < 1e-6 {
            finishSpline()
        } else {
            splinePoints.append(end)
            // Kai: Spline von einer Linie zu einer anderen (Anfang und letzter Punkt auf vorhandener Geometrie)
            // ist fertig – die geschlossene Fläche erscheint sofort, nicht erst mit „Fertig“
            if splinePoints.count >= 3, let first = splinePoints.first, liesOnGeometry(first), liesOnGeometry(end) {
                finishSpline()
                notice = "Spline an die Linien angeschlossen und fertig."
            }
        }
    }

    /// Punkt liegt auf einem vorhandenen Element (Ende, Mitte, Schnittpunkt oder auf der Kurve).
    private func liesOnGeometry(_ p: Point2) -> Bool {
        let reach = max(strokeTolerance * 0.05, 1e-6)
        let kinds: Set<SnapKind> = [.endpoint, .midpoint, .intersection, .onCurve, .center]
        return snapIndex.snap(p, tolerance: reach, kinds: kinds, extra: [], gridStep: 0).kind != nil
    }

    func finishSpline() {
        // Build 126: Ende fast auf dem Anfang (sichtbar geschlossen) – exakt schließen, damit eine Fläche entsteht
        if splinePoints.count >= 4, let first = splinePoints.first, let last = splinePoints.last,
           simd_distance(first, last) < max(strokeTolerance * 0.5, 1e-6) {
            splinePoints[splinePoints.count - 1] = first
        }
        if splinePoints.count >= 2 {
            add(.spline(points: splinePoints, kind: splineKind, closed: false))
        }
        splinePoints = []
        changed()
    }

    func addText(_ string: String) {
        guard let anchor = pendingTextAnchor else { return }
        pendingTextAnchor = nil
        let text = SketchText(string: string, anchor: anchor, height: textHeight, fontName: textFont,
                              alignment: textAlignment)
        guard !text.loops.isEmpty else { return }
        add(.text(text))
    }

    /// Text an Stelle index durch die geänderte Fassung ersetzen (Inhalt, Schrift, Höhe, Drehung; ein Schritt
    /// Rückgängig). Die Karte dazu steht in SketchTextPanel.swift, die Logik in SketchTextEdit.swift.
    func replaceText(at index: Int, with text: SketchText) {
        guard entities.indices.contains(index), case .text = entities[index], !text.loops.isEmpty else { return }
        remember()
        entities[index] = .text(text)
        entitiesChanged()
    }

    /// Text als Ganzes wählen (z. B. aus dem Browser „Ebenen“); wechselt zum Auswahlwerkzeug.
    func selectText(at index: Int) {
        guard entities.indices.contains(index), case .text = entities[index] else { return }
        if tool != .select { tool = .select }
        selection = [.curve(SketchCurveRef(entity: index, index: 0))]
        selectedMarks = []
        notice = nil
        changed()
    }

    // MARK: Schweben des Stifts

    /// Stift schwebt über der Ebene: Fangpunkt und Knoten in der Nähe zeigen.
    func hover(at point: Point2, tolerance: Double) {
        guard dragStart == nil else { return }
        if clickKind != nil || options.isSolidCraft && (tool == .spline || tool == .text) {
            hoverSnap = nil
            hoverNodes = []
            if clickKind != nil {
                guard click.press == nil else { return }
                clickHover(at: point, tolerance: tolerance)
            } else {
                let anchor = tool == .spline ? splinePoints.last : nil
                let candidate = solidCraftSnap(point, tolerance: tolerance, prev: anchor, lineTool: false)
                hoverCandidate = candidate.target == nil ? nil : candidate
                hoverSnap = SnapResult(point: candidate.point, kind: nil)
            }
            return
        }
        let anchor: Point2? = switch tool {
        case .polyline: chainEnd
        case .spline: splinePoints.last
        default: nil
        }
        hoverSnap = snapEnabled && !snapSuspended && !fingerFreesSnap
            ? withHelperSnap(withParallel(snapIndex.snap(point, tolerance: tolerance, kinds: snapKinds,
                                                        extra: inputPoints, anchor: anchor, gridStep: gridStep),
                                          raw: point, anchor: anchor, tolerance: tolerance),
                             raw: point, tolerance: tolerance)
            : SnapResult(point: point, kind: nil)
        let radius = tolerance * 5
        guard snapEnabled, showsGuidePoints else {
            hoverNodes = []
            return
        }
        // In Teilschritten, damit der Typprüfer nicht zu lange rechnet
        var nodes: [Point2] = snapIndex.nodes.filter { snapKinds.contains($0.kind) }.map { $0.point }
        nodes += inputPoints
        if let helper = helperSnap(at: point, tolerance: radius, kinds: snapKinds) { nodes.append(helper.point) }
        if snapKinds.contains(.modelPoint) { nodes += snapIndex.guides.points }
        hoverNodes = nodes.filter { simd_distance($0, point) <= radius }
    }

    func endHover() {
        hoverSnap = nil
        hoverNodes = []
        hoverCandidate = nil
        if click.press == nil {
            click.hover = nil
            // Fangpunkte in Stiftnähe aus, die gemerkten bleiben sichtbar (SketchClickTool.swift)
            clickTrackedPoints = click.tracked
        }
        if dragStart == nil { parallelLines = [] }
    }

    // MARK: Versatz

    private func pickOffset(at p: Point2, tolerance: Double) {
        var best: (distance: Double, target: OffsetTarget)?
        func consider(_ kind: OffsetTarget.Kind, points: [Point2], closed: Bool, outwardSign: Double) {
            let hit = polylineDistance(from: p, to: points, closed: closed)
            guard hit.distance <= tolerance, hit.distance < (best?.distance ?? .infinity) else { return }
            best = (hit.distance, OffsetTarget(kind: kind, anchor: hit.point,
                                               direction: rightNormal(hit.tangent) * outwardSign))
        }
        for loop in loops {
            var isChain = false
            if case .chain = loop { isChain = true }
            // Kreise, Ellipsen und geschlossene Splines werden immer als Ganzes versetzt
            guard offsetKind == .loop || !isChain else { continue }
            let polygon = loop.polygon
            consider(.loop(loop), points: polygon, closed: true, outwardSign: signedArea(polygon) > 0 ? 1 : -1)
        }
        if offsetKind == .single || best == nil {
            let chainSegments = loops.flatMap { loop -> [SketchSegment] in
                if case .chain(let segments) = loop { return segments }
                return []
            }
            for segment in entities.flatMap(\.openSegments) + chainSegments {
                consider(.segment(segment), points: segment.samples, closed: false, outwardSign: 1)
            }
        }
        offsetTarget = best?.target
        updateOffsetPreview()
    }

    private func updateOffsetPreview() {
        guard let target = offsetTarget else {
            offsetPreview = []
            changed()
            return
        }
        switch target.kind {
        case .loop(let loop):
            offsetPreview = SketchOffset.loop(loop, distance: offsetDistance)
        case .segment(let segment):
            offsetPreview = SketchOffset.segment(segment, distance: offsetDistance, sign: 1)
                .map { [SketchOffset.entity($0)] } ?? []
        }
        changed()
    }

    func applyOffset() {
        guard offsetTarget != nil, offsetDistance != 0 else { return }
        let added = offsetPreview
        offsetTarget = nil
        offsetPreview = []
        editableIndex = nil
        remember()
        let first = entities.count
        entities += added
        if constructionMode { construction.formUnion(first..<entities.count) }
        entitiesChanged()
    }

    /// Versatz am Ziehpfeil einrasten: dort, wo die versetzte Kurve durch einen Fangpunkt (Ende, Mitte, Zentrum,
    /// Schnittpunkt) geht oder der Pfeil eine andere Linie kreuzt. nil = nichts in der Nähe (dann Rasterschritt).
    func snapOffset(_ raw: Double, tolerance: Double) -> Double? {
        guard snapEnabled, let target = offsetTarget, simd_length(target.direction) > 1e-12 else {
            activeSnap = nil
            return nil
        }
        let a = target.anchor, d = simd_normalize(target.direction)
        var best: (gap: Double, t: Double, source: Point2, kind: SnapKind)?
        func consider(_ t: Double, source: Point2, kind: SnapKind) {
            let gap = abs(t - raw)
            guard abs(t) > 1e-6, gap <= tolerance, gap < (best?.gap ?? .infinity) else { return }
            best = (gap, t, source, kind)
        }
        for node in snapIndex.nodes where snapKinds.contains(node.kind) {
            consider(simd_dot(node.point - a, d), source: node.point, kind: node.kind)
        }
        // Wo der Pfeil (Senkrechte durch den Ansatzpunkt) andere Linien und Kurven kreuzt
        for curve in snapIndex.curves where curve.count >= 2 {
            for (p, q) in zip(curve, curve.dropFirst()) {
                let s = q - p
                let denominator = d.x * s.y - d.y * s.x
                guard abs(denominator) > 1e-12 else { continue }
                let w = p - a
                let t = (w.x * s.y - w.y * s.x) / denominator
                let u = (w.x * d.y - w.y * d.x) / denominator
                guard u >= -1e-9, u <= 1 + 1e-9 else { continue }
                consider(t, source: a + d * t, kind: .intersection)
            }
        }
        guard let best else {
            activeSnap = nil
            return nil
        }
        let point = a + d * best.t
        activeSnap = SnapResult(point: point, kind: best.kind, guides: [(best.source, point), (a, point)])
        return best.t
    }

    /// Ziehpfeil losgelassen: Fangsymbol des Versatzes ausblenden.
    func endOffsetSnap() {
        guard activeSnap != nil, dragStart == nil else { return }
        activeSnap = nil
        changed()
    }

    func cancelOffset() {
        offsetTarget = nil
        updateOffsetPreview()
    }

    /// „Fertig“ unten im Skizzenmodus: laufende Eingabe abschließen (Versatz übernehmen, Linienzug/Spline
    /// beenden), Auswahl und Hilfslinien weg – die Skizze bleibt offen. Beendet wird sie nur über den grünen Haken.
    func finishCurrentInput() {
        if offsetTarget != nil, offsetDistance != 0 {
            applyOffset()
        }
        // Build 97 (Kai): Spiegeln und Muster – „Fertig“ verwarf bisher die Vorschau (applyTransform wurde
        // nirgends aufgerufen); jetzt werden die Kopien übernommen
        if [.mirror, .rectPattern, .circPattern].contains(tool), canApplyTransform {
            applyTransform()
        }
        finishInput()
        pendingAction = nil
        clearHelpers()
        inputFinished = true
    }

    /// „Abbrechen“ unten im Skizzenmodus: laufende Eingabe verwerfen, die Skizze bleibt offen.
    func cancelCurrentInput() {
        if dragStart != nil { cancelStroke() }
        cancelClickShape()
        splinePoints = []
        finishInput()
        pendingAction = nil
        clearHelpers()
        inputFinished = true
    }

    /// Auswahl, gemerkte Punkte, Hilfspunkte und Mittellinien entfernen.
    private func clearHelpers() {
        selection = []
        selectedMarks = []
        capturedPoints = []
        marks = []
        guideLines = []
        notice = nil
        changed()
    }

    // MARK: Zurücksetzen und Rückgängig

    func reset() {
        cancelClickShape()
        wokenCenter = nil
        dragStart = nil
        dragCurrent = nil
        chainStart = nil
        chainEnd = nil
        arcChord = nil
        stepBase = nil
        splinePoints = []
        offsetTarget = nil
        offsetPreview = []
        editableIndex = nil
        rectangleBase = nil
        activeSnap = nil
        hoverSnap = nil
        hoverNodes = []
        entities = []
        constraints = []
        construction = []
        selection = []
        marks = []
        guideLines = []
        selectedMarks = []
        capturedPoints = []
        parallelLines = []
        undoStack = []
        notice = nil
        entitiesChanged()
    }

    /// Laufende Eingabe beim Werkzeugwechsel abschließen.
    private func finishInput() {
        if tool != .select { pendingAction = nil }
        cancelClickShape()
        arcNext = false
        if splinePoints.count >= 2 {
            add(.spline(points: splinePoints, kind: splineKind, closed: false))
        }
        splinePoints = []
        chainStart = nil
        chainEnd = nil
        arcChord = nil
        stepBase = nil
        offsetTarget = nil
        offsetPreview = []
        pendingTextAnchor = nil
        editableIndex = nil
        rectangleBase = nil
        measureRefs = []
        changed()
    }

    /// Nimmt den letzten Schritt zurück: laufende Eingabe, sonst den letzten Stand der Skizze.
    func undo() {
        if dragStart != nil {
            cancelStroke()
            return
        }
        // SolidCraft: zuerst die halbe Form verwerfen
        if cancelClickShape() {
            changed()
            return
        }
        if !splinePoints.isEmpty {
            splinePoints.removeLast()
            if splinePoints.count == 1 { splinePoints = [] }
            changed()
            return
        }
        if arcChord != nil || rectangleBase != nil || stepBase != nil {
            arcChord = nil
            rectangleBase = nil
            stepBase = nil
            changed()
            return
        }
        if offsetTarget != nil {
            cancelOffset()
            return
        }
        guard let snapshot = undoStack.popLast() else {
            if chainEnd != nil { endChain() }
            return
        }
        restore(snapshot)
    }

    /// Stand vor einer Änderung merken.
    private func remember() {
        undoStack.append(Snapshot(entities: entities, constraints: constraints, construction: construction,
                                  chainStart: chainStart, chainEnd: chainEnd))
        if undoStack.count > 200 {
            undoStack.removeFirst()
            // Volle Liste: der für „Abbrechen“ gemerkte Stapelstand rückt mit nach vorn
            if let count = textDeformSession?.undoCount { textDeformSession?.undoCount = max(0, count - 1) }
        }
    }

    /// Stand des Rückgängig-Stapels vor remember() (Build 41, schwacher Bugfix 5): Zurückrollen mit rollBackUndo
    /// stellt ihn ganz wieder her. remember() + removeLast() verlor bei vollem 200er-Stapel jedes Mal den ältesten
    /// Schritt (remember hatte ihn schon vorn entfernt).
    private func undoMark() -> (stack: [Snapshot], textUndoCount: Int?) {
        (undoStack, textDeformSession?.undoCount)
    }

    private func rollBackUndo(_ mark: (stack: [Snapshot], textUndoCount: Int?)) {
        undoStack = mark.stack
        if let count = mark.textUndoCount { textDeformSession?.undoCount = count }
    }

    // MARK: Maße am Element

    /// Maße der laufenden Eingabe (nur Anzeige) bzw. des zuletzt gezeichneten Elements (änderbar).
    /// Alle Maße mit eindeutiger Kennung: Maße beim Aufziehen haben sonst keine, und Breite und Höhe
    /// eines Rechtecks teilten sich ein einziges Feld im Viewport (nur ein Maß sichtbar).
    var dimensions: [SketchDimension] {
        rawDimensions.enumerated().map { pair -> SketchDimension in
            var copy = placedOutside(pair.element)
            if copy.id.isEmpty { copy.id = "live-\(pair.offset)" }
            // Kai: jedes änderbare Maß hat ein Schloss – rot (frei), antippen legt den aktuellen Wert fest
            // Build 43: Winkel zur Waagerechten hat kein Schloss (es gibt dafür keine Bedingung)
            if copy.lockState == nil, copy.isEditable, !copy.id.hasSuffix("-absangle") {
                switch copy.target {
                case .entity, .create: copy.lockState = false
                case .display, .constraint, .live: break
                }
            }
            return copy
        }
    }

    /// Längenmaße immer außerhalb des Objekts (Kai): Maßlinie auf die Seite ohne Fläche, bei offenen
    /// Linienzügen weg von der Mitte der zusammenhängenden Kurven.
    private func placedOutside(_ dimension: SketchDimension) -> SketchDimension {
        let linear: Set<SketchDimension.Kind> = [.length, .distance, .width, .height]
        guard linear.contains(dimension.kind), dimension.span.count == 2 else { return dimension }
        let a = dimension.span[0], b = dimension.span[1]
        let length = simd_distance(a, b)
        guard length > 1e-9 else { return dimension }
        let mid = (a + b) / 2
        let n = dimension.direction
        let probe = max(length * 0.02, 1e-4)
        func filled(_ p: Point2) -> Bool {
            regions.contains { region in
                polygonContains(region.polygon, p) && !region.holes.contains { polygonContains($0.polygon, p) }
            }
        }
        var copy = dimension
        let ahead = filled(mid + n * probe), behind = filled(mid - n * probe)
        if ahead != behind {
            if ahead { copy.direction = -n }
            return copy
        }
        if let center = connectedCenter(touching: [a, b]), simd_dot(center - mid, n) > length * 0.01 {
            copy.direction = -n
        }
        return copy
    }

    /// Mitte der Kurven, die über gemeinsame Endpunkte mit den Punkten zusammenhängen (nil = keine).
    private func connectedCenter(touching points: [Point2]) -> Point2? {
        guard entities.count <= 400 else { return nil }
        let reach = 1e-5 + strokeTolerance * 0.01
        var frontier = points
        var used = Set<Int>()
        var changedSet = true
        while changedSet {
            changedSet = false
            for index in entities.indices where !used.contains(index) && !construction.contains(index) {
                let ends = entities[index].drawing.flatMap { line in [line.first, line.last].compactMap { $0 } }
                guard ends.contains(where: { end in frontier.contains { simd_distance($0, end) <= reach } }) else { continue }
                used.insert(index)
                frontier += ends
                changedSet = true
            }
        }
        let samples = used.flatMap { entities[$0].drawing.joined() }
        guard !samples.isEmpty else { return nil }
        return samples.reduce(Point2.zero, +) / Double(samples.count)
    }

    private var rawDimensions: [SketchDimension] {
        // SolidCraft: Wertfelder der Klickfolge (SketchDimBoxes.swift)
        if clickKind != nil, !click.points.isEmpty { return liveDimensions }
        if let start = dragStart, let current = dragCurrent {
            if tool == .polyline, arcActive, let arc = arcPreview(to: current) {
                return Self.dimensions(of: arc.entity, editable: false)
            }
            if tool == .polyline, let shape = strokeShape {
                return Self.dimensions(of: shape, editable: false)
            }
            if tool == .polyline {
                let from = chainEnd ?? start
                // Wie in Fusion 360: beim Ziehen Länge und Winkel – zur vorigen Linie des Zugs, sonst zur Waagrechten
                return Self.lineDimensions(from, current, editable: false)
                    + Self.lineAngle(from, current, reference: previousSegmentDirection(at: from))
            }
            if let base = stepBase, let shapes = stepPreview(base: base, current: current) {
                if tool == .slot, let first = shapes.first, case .line(let a, let b) = first {
                    // Länge zwischen den Mitten und Breite
                    let half = SketchShapes.slotHalfWidth(base.start, base.end, through: current)
                    let n = rightNormal(b - a)
                    return Self.lineDimensions(a, b, editable: false)
                        + Self.lineDimensions(a, a + n * 2 * half, editable: false)
                }
                return shapes.first.map { Self.dimensions(of: $0, editable: false) } ?? []
            }
            if tool == .arc, arcMode == .center, let base = stepBase,
               let arc = SketchShapes.arc(center: base.start, start: base.end, sweep: arcSweep) {
                return Self.dimensions(of: arc, editable: false)
            }
            if tool == .arc, arcChord == nil {
                return Self.lineDimensions(start, current, editable: false)
            }
            if tool == .slot || (tool == .circle && circleMode == .threePoint) {
                return Self.lineDimensions(start, current, editable: false)
            }
            if tool == .rectangle, rectangleMode == .threePoint {
                if let base = rectangleBase {
                    let corners = Self.threePointCorners(base.start, base.end, current)
                    return Self.lineDimensions(corners[1], corners[2], editable: false)
                }
                return Self.lineDimensions(start, current, editable: false)
            }
            if tool == .arc, let chord = arcChord {
                return Self.dimensions(of: .arc(start: chord.start, mid: current, end: chord.end), editable: false)
            }
            if let preview = shapePreview(from: start, to: current) {
                return Self.dimensions(of: preview, editable: false)
            }
            return []
        }
        if tool == .polyline, chainTapped, let from = chainEnd, let hover = hoverSnap?.point, simd_distance(from, hover) > 1e-6 {
            return Self.lineDimensions(from, hover, editable: false)
                + Self.lineAngle(from, hover, reference: previousSegmentDirection(at: from))
        }
        var result: [SketchDimension] = []
        if let index = editableIndex, entities.indices.contains(index), !isInProgress || chainEnd != nil {
            // Schon festgelegte Maße zeigt drivingDimensions (mit Schloss), nicht doppelt
            let fixed = fixedKinds(of: index)
            result = Self.dimensions(of: entities[index], editable: true)
                .filter { !fixed.contains($0.kind) }
                .map { $0.tagged("e\(index)-\($0.kind)", .entity(index)) }
            // Build 152: Begleiter (Langloch: der Endbogen mit seinem Radius)
            for extra in editableIndices.dropFirst() where entities.indices.contains(extra) {
                let taken = fixedKinds(of: extra)
                result += Self.dimensions(of: entities[extra], editable: true)
                    .filter { !taken.contains($0.kind) }
                    .map { $0.tagged("e\(extra)-\($0.kind)", .entity(extra)) }
            }
            if !isInProgress {
                let corners = neighborAngles(of: index)
                result += corners
                // Build 43 (Kai): einzelne Linie nach dem Strich – Winkel zur Waagerechten zum Ändern
                if corners.isEmpty, let angle = absoluteLineAngle(of: index, selected: tool == .select) { result.append(angle) }
            }
        } else if !isInProgress {
            result = selectionDimensions
        }
        if !isInProgress || chainEnd != nil {
            result += drivingDimensions
        }
        return result
    }

    /// Winkel zweier Linien so, wie man ihn an der gemeinsamen Ecke sieht (Kai: 27° statt 153°). Die Einschränkung
    /// rechnet mit den Linienrichtungen; flip = gezeigter Winkel ist 180° minus dem gespeicherten.
    private func cornerAngle(_ a: SketchCurveRef, _ b: SketchCurveRef)
        -> (shown: Double, flip: Bool, label: Point2)? {
        guard case .line(let p1, let p2) = ConstraintSolver.curve(a, entities),
              case .line(let q1, let q2) = ConstraintSolver.curve(b, entities),
              simd_distance(p1, p2) > 1e-9, simd_distance(q1, q2) > 1e-9 else { return nil }
        let d1 = simd_normalize(p2 - p1), d2 = simd_normalize(q2 - q1)
        let measured = atan2(abs(d1.x * d2.y - d1.y * d2.x), simd_dot(d1, d2)) * 180 / .pi
        for (vertex, s1) in [(p1, 1.0), (p2, -1.0)] {
            for (other, s2) in [(q1, 1.0), (q2, -1.0)] where simd_distance(vertex, other) < 1e-6 {
                let u1 = d1 * s1, u2 = d2 * s2
                let sum = u1 + u2
                let bisector = simd_length(sum) > 1e-9 ? simd_normalize(sum) : Point2(-u1.y, u1.x)
                let reach = min(simd_distance(p1, p2), simd_distance(q1, q2)) * 0.35
                let flip = s1 * s2 < 0
                return (flip ? 180 - measured : measured, flip, vertex + bisector * reach)
            }
        }
        return (measured, false, ((p1 + p2) / 2 + (q1 + q2) / 2) / 2)
    }

    /// Eingegebener (gezeigter) Wert → gespeicherter Wert der Einschränkung.
    private func storedValue(_ shown: Double, for variant: SketchConstraint.Variant) -> Double {
        guard case .angle(let a, let b, _) = variant, let corner = cornerAngle(a, b), corner.flip else { return shown }
        return 180 - shown
    }

    /// Kai: Winkel an den Ecken der gerade bearbeiteten Linie – mit Schloss festlegbar.
    private func neighborAngles(of index: Int) -> [SketchDimension] {
        guard entities.indices.contains(index), case .line(let a, let b) = entities[index] else { return [] }
        var result: [SketchDimension] = []
        for (k, corner) in [a, b].enumerated() {
            guard let other = entities.indices.first(where: { candidate in
                guard candidate != index, !construction.contains(candidate),
                      case .line(let c, let d) = entities[candidate] else { return false }
                return simd_distance(c, corner) < 1e-6 || simd_distance(d, corner) < 1e-6
            }) else { continue }
            // Schon als Maß vorhanden: das treibende zeigt es (mit Schloss)
            let exists = constraints.contains { constraint in
                if case .angle(let x, let y, _) = constraint.variant { return Set([x.entity, y.entity]) == Set([index, other]) }
                return false
            }
            let mine = SketchCurveRef(entity: index, index: 0), theirs = SketchCurveRef(entity: other, index: 0)
            guard !exists, let angle = cornerAngle(theirs, mine) else { continue }
            let stored = angle.flip ? 180 - angle.shown : angle.shown
            result.append(SketchDimension(kind: .angle, value: angle.shown, position: angle.label, direction: Point2(0, 1),
                                          isEditable: true)
                .tagged("e\(index)-angle\(k)", .create(.angle(theirs, mine, degrees: stored))))
        }
        return result
    }

    /// Build 43: Winkel einer frei stehenden Linie zur Waagerechten (−180…180°, wie das Wertfeld beim Zeichnen),
    /// am Linienanfang. Nur wenn keine andere Linie an einem Ende anschließt (dann zeigt neighborAngles den
    /// Eckwinkel) und kein Winkelmaß die Linie schon führt.
    /// Build 55 (Kai): selected = mit dem Auswahlwerkzeug gewählte Linie – dort auch mit angeschlossenen Linien.
    private func absoluteLineAngle(of index: Int, selected: Bool = false) -> SketchDimension? {
        guard selected || (lineSingleStroke && clickKind == .line), entities.indices.contains(index),
              case .line(let a, let b) = entities[index], simd_distance(a, b) > 1e-9 else { return nil }
        let touches = !selected && entities.indices.contains { other in
            guard other != index, !construction.contains(other), case .line(let c, let d) = entities[other] else {
                return false
            }
            return [c, d].contains { simd_distance($0, a) < 1e-6 || simd_distance($0, b) < 1e-6 }
        }
        guard !touches else { return nil }
        let angled = constraints.contains { constraint in
            switch constraint.variant {
            case .angle(let x, let y, _), .parallel(let x, let y), .perpendicular(let x, let y),
                 .equalAngle(let x, let y, _):
                return x.entity == index || y.entity == index
            default:
                return false
            }
        }
        guard !angled else { return nil }
        let v = b - a
        let sweep = atan2(v.y, v.x)
        let bisector = Point2(cos(sweep / 2), sin(sweep / 2))
        var dimension = SketchDimension(kind: .angle, value: sweep * 180 / .pi,
                                        position: a + bisector * simd_distance(a, b) * 0.45,
                                        direction: bisector, isEditable: true, span: [a, b])
        dimension.reference = Point2(1, 0)
        dimension.sweep = sweep
        return dimension.tagged("e\(index)-absangle", .entity(index))
    }

    /// Build 43: Winkel der frei stehenden Linie zur Waagerechten eingeben – sie dreht sich um ihren Anfang
    /// (bzw. um ihr Ende, wenn der Anfang festliegt); Länge und Anschlüsse bleiben. Waagerecht/senkrecht
    /// bekommt mit „Auto-Bedingungen“ die Bedingung H/V, eine alte H/V-Bedingung der Linie fällt weg.
    private func setLineAngle(of index: Int, degrees: Double) {
        guard degrees.isFinite, entities.indices.contains(index), case .line(let a, let b) = entities[index] else { return }
        let length = simd_distance(a, b)
        guard length > 1e-9 else { return }
        let radians = degrees * .pi / 180
        let direction = Point2(cos(radians), sin(radians))
        let line = SketchCurveRef(entity: index, index: 0)
        let beforeConstraints = constraints
        constraints.removeAll { constraint in
            switch constraint.variant {
            case .horizontal(let c), .vertical(let c): return c == line
            default: return false
            }
        }
        var aroundStart = entities, aroundEnd = entities
        aroundStart[index] = .line(a, a + direction * length)
        aroundEnd[index] = .line(b - direction * length, b)
        let focus: Set<Int> = [index]
        let tiers = [[DimensionTrial(entities: aroundStart, focus: focus, pinned: focus)],
                     [DimensionTrial(entities: aroundEnd, focus: focus, pinned: focus)]]
        let before = entities
        guard let found = solveDimensionTrials(tiers, before: before) else {
            constraints = beforeConstraints
            notice = dimensionConflictNotice
            return
        }
        let reduced = constraints
        constraints = beforeConstraints
        remember()
        constraints = reduced
        entities = found.entities
        if autoConstrain, case .line(let p, let q) = entities[index] {
            if abs(q.y - p.y) < 1e-9 {
                constraints.append(SketchConstraint(variant: .horizontal(line)))
            } else if abs(q.x - p.x) < 1e-9 {
                constraints.append(SketchConstraint(variant: .vertical(line)))
            }
        }
        notice = found.isGlobal ? widerDimensionNotice : nil
        entitiesChanged()
    }

    /// Wie bei Shapr3D: Maße zur Auswahl. Ein Element zeigt seine Maße, zwei Punkte ihren Abstand,
    /// Punkt und Linie den senkrechten Abstand, zwei Linien ihren Winkel (bzw. Abstand, wenn parallel).
    private var selectionDimensions: [SketchDimension] {
        let points = selection.compactMap { ref -> SketchPointRef? in
            if case .point(let p) = ref { return p }
            return nil
        }
        let curves = selection.compactMap { ref -> SketchCurveRef? in
            if case .curve(let c) = ref { return c }
            return nil
        }
        func position(_ ref: SketchPointRef) -> Point2? { ConstraintSolver.point(ref, entities) }
        func distance(_ a: SketchPointRef, _ b: SketchPointRef) -> [SketchDimension] {
            guard let p = position(a), let q = position(b) else { return [] }
            return Self.lineDimensions(p, q, editable: true).map { dimension -> SketchDimension in
                var copy = dimension
                copy.kind = .distance
                return copy.tagged("s-distance", .create(.distance(a, b, value: dimension.value)))
            }
        }
        // Gleiches Maß schon vorhanden: nur das treibende zeigen
        func exists(_ entitiesInvolved: Set<Int>) -> Bool {
            constraints.contains { $0.kind == .dimension && Set($0.entities) == entitiesInvolved }
        }

        // Build 114 (Kai): ganze Figur gewählt (z. B. Rechteck mit Konstruktionskreuz) – Breite/Höhe bzw.
        // Durchmesser der einen Hauptform zeigen und änderbar machen
        if points.isEmpty, curves.count > 1 {
            let main = Set(curves.map(\.entity)).filter { !construction.contains($0) }
            if main.count == 1, let entity = main.first, entities.indices.contains(entity) {
                switch entities[entity] {
                case .rectangle, .circle, .ellipse, .regularPolygon:
                    let fixed = fixedKinds(of: entity)
                    return Self.dimensions(of: entities[entity], editable: true)
                        .filter { !fixed.contains($0.kind) }
                        .map { $0.tagged("s\(entity)-\($0.kind)", .entity(entity)) }
                default:
                    break
                }
            }
        }
        switch (points.count, curves.count) {
        case (0, 1):
            let ref = curves[0]
            guard entities.indices.contains(ref.entity) else { return [] }
            if case .polyline = entities[ref.entity], let ends = lineEndIndices(ref) {
                return distance(SketchPointRef(entity: ref.entity, index: ends.0),
                                SketchPointRef(entity: ref.entity, index: ends.1))
            }
            let fixed = fixedKinds(of: ref.entity)
            var shown = Self.dimensions(of: entities[ref.entity], editable: true)
                .filter { !fixed.contains($0.kind) }
                .map { $0.tagged("s\(ref.entity)-\($0.kind)", .entity(ref.entity)) }
            // Build 55 (Kai): gewählte Linie zeigt auch den Winkel zur Waagerechten zum Ändern
            if let angle = absoluteLineAngle(of: ref.entity, selected: true) { shown.append(angle) }
            return shown
        case (2, 0):
            guard points[0] != points[1] else { return [] }
            return distance(points[0], points[1])
        case (1, 1):
            guard let p = position(points[0]), case .line(let q1, let q2) = ConstraintSolver.curve(curves[0], entities) else {
                return []
            }
            let d = simd_normalize(q2 - q1)
            let foot = q1 + d * simd_dot(p - q1, d)
            let value = simd_distance(p, foot)
            guard value > 1e-6 else { return [] }
            return Self.lineDimensions(foot, p, editable: true).map { dimension -> SketchDimension in
                var copy = dimension
                copy.kind = .distance
                return copy.tagged("s-pointline", .create(.pointLineDistance(points[0], curves[0], value: value)))
            }
        case (0, 2):
            guard case .line(let p1, let p2) = ConstraintSolver.curve(curves[0], entities),
                  case .line(let q1, let q2) = ConstraintSolver.curve(curves[1], entities) else {
                // Zwei Kreise/Bögen: Abstand der Mittelpunkte
                guard case .circle = ConstraintSolver.curve(curves[0], entities),
                      case .circle = ConstraintSolver.curve(curves[1], entities) else { return [] }
                let a = SketchPointRef(entity: curves[0].entity, index: centerIndex(of: curves[0].entity))
                let b = SketchPointRef(entity: curves[1].entity, index: centerIndex(of: curves[1].entity))
                guard a.entity != b.entity, !exists([a.entity, b.entity]) else { return [] }
                return distance(a, b)
            }
            let d1 = simd_normalize(p2 - p1), d2 = simd_normalize(q2 - q1)
            let crossing = abs(d1.x * d2.y - d1.y * d2.x)
            if crossing < 1e-6 {
                // Parallel: Abstand von einem Ende der zweiten Linie zur ersten
                guard let ends = lineEndIndices(curves[1]) else { return [] }
                let p = SketchPointRef(entity: curves[1].entity, index: ends.0)
                let foot = p1 + d1 * simd_dot(q1 - p1, d1)
                let value = simd_distance(q1, foot)
                guard value > 1e-6 else { return [] }
                return Self.lineDimensions(foot, q1, editable: true).map { dimension -> SketchDimension in
                    var copy = dimension
                    copy.kind = .distance
                    return copy.tagged("s-parallel", .create(.pointLineDistance(p, curves[0], value: value)))
                }
            }
            let degrees = atan2(crossing, simd_dot(d1, d2)) * 180 / .pi
            let corner = cornerAngle(curves[0], curves[1])
            return [SketchDimension(kind: .angle, value: corner?.shown ?? degrees,
                                    position: corner?.label ?? ((p1 + p2) / 2 + (q1 + q2) / 2) / 2,
                                    direction: Point2(0, 1), isEditable: true)
                .tagged("s-angle", .create(.angle(curves[0], curves[1], degrees: degrees)))]
        default:
            return []
        }
    }

    /// Treibende Maße (Abstände, Winkel) bleiben in der Skizze sichtbar und änderbar.
    private var drivingDimensions: [SketchDimension] {
        constraints.enumerated().flatMap { entry -> [SketchDimension] in
            let index = entry.offset
            let constraint = entry.element
            // Fest: eingegebener Wert, grünes Schloss; gelöst: gemessener Wert, rotes Schloss
            func finish(_ dimension: SketchDimension, measured: Double) -> SketchDimension {
                var copy = dimension
                copy.value = constraint.isSuspended ? measured : constraint.dimensionValue ?? measured
                copy.lockState = !constraint.isSuspended
                return copy.tagged("c\(index)", .constraint(index))
            }
            // Maß am Element (Länge, Breite, Höhe, Durchmesser, Radius): Lage wie das Elementmaß, außen
            if let owner = fixedEntityKind(of: constraint), entities.indices.contains(owner.entity),
               let dimension = Self.dimensions(of: entities[owner.entity], editable: true)
                .first(where: { $0.kind == owner.kind }) {
                return [finish(dimension, measured: dimension.value)]
            }
            switch constraint.variant {
            case .distance(let a, let b, _):
                guard let p = ConstraintSolver.point(a, entities), let q = ConstraintSolver.point(b, entities) else {
                    return []
                }
                return Self.lineDimensions(p, q, editable: true).map { dimension -> SketchDimension in
                    var copy = dimension
                    copy.kind = .distance
                    return finish(copy, measured: dimension.value)
                }
            case .pointLineDistance(let a, let c, _):
                guard let p = ConstraintSolver.point(a, entities) else { return [] }
                var foot = p
                switch ConstraintSolver.curve(c, entities) {
                case .line(let q1, let q2):
                    let d = simd_normalize(q2 - q1)
                    foot = q1 + d * simd_dot(p - q1, d)
                case .circle(let center, let r):
                    foot = center + simd_normalize(p - center) * r
                case .other:
                    return []
                }
                return Self.lineDimensions(foot, p, editable: true).map { dimension -> SketchDimension in
                    var copy = dimension
                    copy.kind = .distance
                    return finish(copy, measured: dimension.value)
                }
            case .angle(let a, let b, _):
                guard let corner = cornerAngle(a, b) else { return [] }
                var dimension = finish(SketchDimension(kind: .angle, value: corner.shown, position: corner.label,
                                                       direction: Point2(0, 1), isEditable: true),
                                       measured: corner.shown)
                // Gespeichert wird der Winkel der Linienrichtungen; gezeigt der Winkel an der Ecke
                if !constraint.isSuspended, corner.flip, let stored = constraint.dimensionValue {
                    dimension.value = 180 - stored
                }
                return [dimension]
            default:
                return []
            }
        }
    }

    /// Ein treibendes Maß, das ein Maß am Element darstellt (Linienlänge, Rechteckbreite/-höhe, Durchmesser,
    /// Radius) – so entstehen sie, wenn ein Wert am Element eingegeben wird.
    private func fixedEntityKind(of constraint: SketchConstraint) -> (entity: Int, kind: SketchDimension.Kind)? {
        switch constraint.variant {
        case .distance(let a, let b, _) where a.entity == b.entity && entities.indices.contains(a.entity):
            let pair = Set([a.index, b.index])
            switch entities[a.entity] {
            case .line: return pair == [0, 1] ? (a.entity, .length) : nil
            case .rectangle: return pair == [0, 1] ? (a.entity, .width) : pair == [1, 2] ? (a.entity, .height) : nil
            default: return nil
            }
        case .radius(let c, _, let diameter):
            return (c.entity, diameter ? .diameter : .radius)
        default:
            return nil
        }
    }

    /// Build 149 (Kai): Gehört das Maß zum zuletzt gezeichneten Element? Nur diese Maße lassen sich bei aktivem
    /// Zeichenwerkzeug antippen (Viewport) – alle anderen bleiben beim Zeichnen durchlässig (Build 100).
    func isRecentDimension(id: String) -> Bool {
        guard !isInProgress, let index = editableIndex, entities.indices.contains(index) else { return false }
        let members = editableIndices
        if members.contains(where: { id.hasPrefix("e\($0)-") }) { return true }
        guard id.hasPrefix("c"), let number = Int(id.dropFirst()), constraints.indices.contains(number) else { return false }
        if let owner = fixedEntityKind(of: constraints[number]) { return members.contains(owner.entity) }
        // Langloch mit getippter Länge: das Maß liegt zwischen den Bogenmitten zweier Begleiter
        if members.count > 1, case .distance(let a, let b, _) = constraints[number].variant {
            return members.contains(a.entity) || members.contains(b.entity)
        }
        return false
    }

    /// Maßarten des Elements, die schon als festes (treibendes) Maß vorliegen.
    private func fixedKinds(of index: Int) -> Set<SketchDimension.Kind> {
        Set(constraints.compactMap { fixedEntityKind(of: $0) }.filter { $0.entity == index }.map(\.kind))
    }

    /// Treibendes Maß für ein am Element eingegebenes Maß; nil, wo es keins gibt (Ellipse, Polygon).
    private func fixedVariant(_ kind: SketchDimension.Kind, of index: Int, value: Double) -> SketchConstraint.Variant? {
        guard entities.indices.contains(index) else { return nil }
        func point(_ k: Int) -> SketchPointRef { SketchPointRef(entity: index, index: k) }
        let curve = SketchCurveRef(entity: index, index: 0)
        switch (entities[index], kind) {
        case (.line, .length): return .distance(point(0), point(1), value: value)
        case (.rectangle, .width): return .distance(point(0), point(1), value: value)
        case (.rectangle, .height): return .distance(point(1), point(2), value: value)
        case (.circle, .diameter): return .radius(curve, value: value, diameter: true)
        case (.arc, .radius): return .radius(curve, value: value, diameter: false)
        default: return nil
        }
    }

    /// Schloss am Maß antippen (Kai): grün = fest, rot = gelöst und frei verschiebbar; wieder antippen hält den
    /// aktuellen Wert fest.
    func toggleDimensionLock(id: String) {
        guard let dimension = dimensions.first(where: { $0.id == id }) else { return }
        switch dimension.target {
        case .create:
            // Rotes Schloss an einem freien Maß (z. B. Winkel an der Ecke): aktuellen Wert festlegen
            let before = constraints.count
            setDimension(id: id, to: dimension.value)
            if constraints.count > before {
                notice = "Maß festgelegt: \(dimension.value.formatted(.number.precision(.fractionLength(0...2))))"
            }
            return
        case .entity where id.hasSuffix("-absangle"):
            // Kein Winkelmaß zur Waagerechten als Bedingung: waagerecht/senkrecht festlegen geht über H/V
            notice = "Den Winkel zur Waagerechten kann man nur eintippen – festlegen geht als Winkel zu einer anderen Linie oder mit Waagerecht/Senkrecht."
            return
        case .entity:
            setDimension(id: id, to: dimension.value)
            return
        case .live(let key):
            toggleLiveLock(key, current: dimension.value)
            return
        case .display, .constraint:
            break
        }
        guard case .constraint(let index) = dimension.target, constraints.indices.contains(index) else { return }
        remember()
        if constraints[index].isSuspended {
            constraints[index] = constraints[index].withDimensionValue(storedValue(dimension.value,
                                                                                   for: constraints[index].variant))
            notice = "Maß festgelegt: \(dimension.value.formatted(.number.precision(.fractionLength(0...2))))"
        } else {
            constraints[index].isSuspended = true
            notice = "Maß gelöst – das Element lässt sich frei verschieben. Schloss antippen legt es wieder fest."
        }
        entitiesChanged()
    }

    /// Wert eines Maßfelds übernehmen: Element ändern, treibendes Maß ändern oder neu anlegen.
    /// expression: Formel mit Projektvariablen; das Maß bleibt mit ihr verknüpft (nil = feste Zahl).
    func setDimension(id: String, to value: Double, expression: String? = nil) {
        // Wertfeld der Klickfolge: auch negative Werte (Bogenwinkel im Uhrzeigersinn)
        if let dimension = dimensions.first(where: { $0.id == id }), case .live(let key) = dimension.target {
            lockLiveValue(key, text: expression ?? Self.liveText(value, key: key), variables: variableValues)
            return
        }
        // Build 43: Winkel der frei stehenden Linie zur Waagerechten, auch 0° und negativ
        if id.hasSuffix("-absangle"), value.isFinite, let dimension = dimensions.first(where: { $0.id == id }),
           case .entity(let index) = dimension.target {
            setLineAngle(of: index, degrees: value)
            return
        }
        guard value.isFinite, value > 0, let dimension = dimensions.first(where: { $0.id == id }) else { return }
        switch dimension.target {
        case .display, .live:
            return
        case .entity(let index):
            guard setEntityDimension(dimension.kind, of: index, to: value) else { return }
            if let fixed = constraints.firstIndex(where: { constraint in
                fixedEntityKind(of: constraint).map { $0.entity == index && $0.kind == dimension.kind } ?? false
            }) {
                constraints[fixed].expression = expression
            }
        case .constraint(let index):
            guard constraints.indices.contains(index) else { return }
            var updated = constraints
            updated[index] = updated[index].withDimensionValue(storedValue(value, for: updated[index].variant))
            updated[index].expression = expression
            applyDimension(updated, anchor: constraints[index].entities.first)
        case .create(let variant):
            var constraint = SketchConstraint(variant: variant).withDimensionValue(storedValue(value, for: variant))
            constraint.expression = expression
            applyDimension(constraints + [constraint], anchor: selection.first?.entity ?? editableIndex)
        }
    }

    /// Formel, mit der ein Maß verknüpft ist (nil = feste Zahl bzw. kein treibendes Maß).
    func expression(of dimension: SketchDimension) -> String? {
        switch dimension.target {
        case .constraint(let index):
            return constraints.indices.contains(index) ? constraints[index].expression : nil
        case .entity(let index):
            return constraints.first { constraint in
                fixedEntityKind(of: constraint).map { $0.entity == index && $0.kind == dimension.kind } ?? false
            }?.expression
        case .live(let key):
            // Nur eine Formel mit Variablen zeigt „ƒ“
            guard let text = options.locked[key], Formula.names(in: text).contains(where: { variableValues[$0] != nil })
            else { return nil }
            return text
        case .display, .create:
            return nil
        }
    }

    /// Variablen geändert: verknüpfte Maße neu berechnen und einhalten.
    func reevaluateExpressions(_ values: [String: Double]) {
        var updated = constraints
        var touched = false
        for index in updated.indices {
            guard let expression = updated[index].expression, let old = updated[index].dimensionValue else { continue }
            // Längen in der Projekteinheit (bzw. wie geschrieben, z. B. „2 in“), Winkel in Grad
            let isAngle: Bool
            if case .angle = updated[index].variant { isAngle = true } else { isAngle = false }
            let evaluated: Double?
            if isAngle {
                evaluated = try? Formula.evaluate(expression, variables: values)
            } else {
                evaluated = try? Formula.evaluateLength(expression, variables: values)
            }
            guard let shown = evaluated, shown.isFinite, shown > 0 else { continue }
            let value = storedValue(shown, for: updated[index].variant)
            guard value.isFinite, old.isFinite, abs(value - old) > 1e-9 else { continue }
            updated[index] = updated[index].withDimensionValue(value)
            touched = true
        }
        guard touched else { return }
        applyDimension(updated, anchor: nil)
    }

    /// Treibendes Maß einhalten. Kai: Nur die Form, deren Maß sich ändert, und wo nötig ihre direkten Nachbarn
    /// bewegen sich (siehe ConstraintSolver.solveLocally); das zuerst gewählte Element bleibt nach Möglichkeit stehen.
    private func applyDimension(_ updated: [SketchConstraint], anchor: Int?) {
        let before = entities, beforeConstraints = constraints
        constraints = updated
        let tiers = dimensionChangeTrials(from: beforeConstraints, anchor: anchor)
        if let found = solveDimensionTrials(tiers, before: before) {
            constraints = beforeConstraints
            remember()
            constraints = updated
            entities = found.entities
            selection = []
            selectedMarks = []
            notice = found.isGlobal ? widerDimensionNotice : nil
        } else {
            entities = before
            constraints = beforeConstraints
            notice = dimensionConflictNotice
        }
        editableIndex = nil
        entitiesChanged()
    }

    /// Lösungsversuche nach dem Ändern treibender Maße: Ein Maß am Element (Länge, Radius, …) wie bei der
    /// Eingabe am Element, sonst die beteiligten Elemente; das Ankerelement bleibt nach Möglichkeit stehen.
    private func dimensionChangeTrials(from old: [SketchConstraint], anchor: Int?) -> [[DimensionTrial]] {
        var changed: [Int] = []
        for index in constraints.indices where index >= old.count || old[index] != constraints[index] {
            changed.append(index)
        }
        if changed.count == 1, !constraints[changed[0]].isSuspended,
           let owner = fixedEntityKind(of: constraints[changed[0]]),
           let value = constraints[changed[0]].dimensionValue {
            let tiers = dimensionTrials(owner.kind, of: owner.entity, to: value)
            if !tiers.isEmpty { return tiers }
        }
        var focus = Set<Int>()
        for index in changed { focus.formUnion(constraints[index].entities) }
        focus = focus.filter { entities.indices.contains($0) }
        var pinned = Set<Int>()
        if let anchor, entities.indices.contains(anchor), focus.count > 1 || !focus.contains(anchor) {
            pinned.insert(anchor)
        }
        var tiers: [[DimensionTrial]] = [[DimensionTrial(entities: entities, focus: focus, pinned: pinned)]]
        if !pinned.isEmpty { tiers.append([DimensionTrial(entities: entities, focus: focus, pinned: [])]) }
        return tiers
    }

    /// Maß eines Elements setzen. Startecke, Mitte bzw. Startpunkt bleiben fest. Kai: Ein eingegebenes Maß ist
    /// danach fest (treibend, grünes Schloss) – Verschieben anderer Elemente, etwa eines Bogens zwischen zwei
    /// Geraden, ändert es nicht mehr.
    private func setEntityDimension(_ kind: SketchDimension.Kind, of index: Int, to value: Double) -> Bool {
        guard entities.indices.contains(index) else { return false }
        guard let variant = fixedVariant(kind, of: index, value: value) else {
            return changeEntityDimension(kind, of: index, to: value)
        }
        let beforeConstraints = constraints
        let beforeEntities = entities
        let beforeChainEnd = chainEnd
        let savedUndo = undoStack
        let existing = constraints.firstIndex { constraint in
            fixedEntityKind(of: constraint).map { $0.entity == index && $0.kind == kind } ?? false
        }
        // Das Maß gilt schon beim Ändern (sonst hielte ein altes festes Maß das Element zurück)
        if let existing {
            constraints[existing] = SketchConstraint(variant: variant)
        } else {
            constraints.append(SketchConstraint(variant: variant))
        }
        let changed = changeEntityDimension(kind, of: index, to: value)
        let fixed = constraints.firstIndex { constraint in
            fixedEntityKind(of: constraint).map { $0.entity == index && $0.kind == kind } ?? false
        }
        let reached = changed && fixed.map { ConstraintSolver.satisfies([constraints[$0]], in: entities) } == true
        if !reached {
            // Nicht erreichbar: Maß nicht festlegen, Zustand wie vorher
            constraints = beforeConstraints
            entities = beforeEntities
            chainEnd = beforeChainEnd
            undoStack = savedUndo
        } else if !undoStack.isEmpty {
            // Rückgängig stellt auch die Maße von vorher wieder her
            undoStack[undoStack.count - 1].constraints = beforeConstraints
        }
        entitiesChanged()
        return reached
    }

    /// Geometrie für ein Maß am Element ändern. Kai: „Nur diese Form ändern, nicht die ganzen anderen Striche und
    /// Bögen.“ Es bewegen sich die Form und wo nötig ihre direkten Nachbarn: Linien verkürzen bzw. verlängern sich,
    /// Bogenenden gleiten auf ihnen (wie Fusion beim Radius einer Abrundung); eine Linie wächst an ihrem freien
    /// Ende. Verankerte Punkte schließen Lösungen aus, die sie verschieben würden.
    @discardableResult
    private func changeEntityDimension(_ kind: SketchDimension.Kind, of index: Int, to value: Double) -> Bool {
        let tiers = dimensionTrials(kind, of: index, to: value)
        guard !tiers.isEmpty else { return false }
        let before = entities
        guard let found = solveDimensionTrials(tiers, before: before) else {
            notice = lastSolveFolded ? dimensionConflictNotice
                : "Maß widerspricht den Einschränkungen (z. B. verankerten Punkten)."
            return false
        }
        remember()
        entities = found.entities
        notice = found.isGlobal ? widerDimensionNotice : nil
        // Laufender Linienzug geht am neuen Ende weiter
        if let end = chainEnd, case .line(let oldA, let oldB) = before[index], case .line(let newA, let newB) = entities[index] {
            if simd_distance(end, oldB) < 1e-6 { chainEnd = newB } else if simd_distance(end, oldA) < 1e-6 { chainEnd = newA }
        }
        entitiesChanged()
        return true
    }

    /// Ein Lösungsversuch für ein Maß: Skizze mit (vorläufig) geänderter Form, die betroffenen Elemente (focus)
    /// und die davon, die dabei fest stehen (pinned). extra: Einschränkungen nur für diesen Versuch (z. B. der
    /// neue Radius, solange er nicht als festes Maß vorliegt).
    private struct DimensionTrial {
        var entities: [SketchEntity]
        var focus: Set<Int>
        var pinned: Set<Int>
        var extra: [SketchConstraint] = []
    }

    /// Lösungsversuche für ein Maß am Element, in Stufen (die erste Stufe mit einer Lösung gilt):
    /// Bogen und Kreis geben zuerst selbst nach (Fusion: Abrundung wird kleiner, die Enden gleiten auf den
    /// Nachbarlinien, der Mittelpunkt wandert auf der Winkelhalbierenden); eine Linie wächst an einem Ende
    /// (erst Anfang oder Ende fest, dann die Mitte); Rechteck, Ellipse und Polygon behalten Ecke bzw. Mitte.
    private func dimensionTrials(_ kind: SketchDimension.Kind, of index: Int, to value: Double) -> [[DimensionTrial]] {
        guard entities.indices.contains(index), value.isFinite, value > 0 else { return [] }
        let focus: Set<Int> = [index]
        // Hält ein treibendes Maß den Wert fest, darf die Form selbst nachgeben
        // (ein gelöstes, rotes Maß hält nichts: der Löser lässt es weg – sonst fehlte die vorläufige Bedingung)
        let held = constraints.contains { constraint in
            guard !constraint.isSuspended, let owner = fixedEntityKind(of: constraint) else { return false }
            return owner.entity == index && owner.kind == kind
        }
        let current = entities
        func trial(_ shape: SketchEntity, pinned: Bool) -> DimensionTrial {
            var changed = current
            changed[index] = shape
            return DimensionTrial(entities: changed, focus: focus, pinned: pinned ? focus : [])
        }
        let entity = current[index]
        switch (entity, kind) {
        case (.line(let a, let b), .length):
            guard simd_distance(a, b) > 1e-9 else { return [] }
            let direction = simd_normalize(b - a)
            let middle: Point2 = (a + b) / 2
            let half: Point2 = direction * (value / 2)
            let atStart = SketchEntity.line(a, a + direction * value)
            let atEnd = SketchEntity.line(b - direction * value, b)
            let centered = SketchEntity.line(middle - half, middle + half)
            var tiers: [[DimensionTrial]] = [[trial(atStart, pinned: true), trial(atEnd, pinned: true)],
                                             [trial(centered, pinned: true)]]
            if held { tiers.append([trial(entity, pinned: false)]) }
            return tiers
        case (.arc(let a, let m, let b), .radius):
            var pinnedShapes: [SketchEntity] = []
            var guess = entity
            var hasGuess = false
            if let mid = Self.arc(a, m, b, radius: value) {
                guess = .arc(start: a, mid: mid, end: b)
                hasGuess = true
                pinnedShapes.append(guess)
            }
            if let circle = circleThrough(a, m, b), circle.radius > 1e-9 {
                let k = value / circle.radius
                // Ähnlich vergrößern: um ein Ende (dort bleibt die Tangente) bzw. um die Mitte
                for pivot in [a, b, circle.center] {
                    let start: Point2 = pivot + (a - pivot) * k
                    let through: Point2 = pivot + (m - pivot) * k
                    let end: Point2 = pivot + (b - pivot) * k
                    pinnedShapes.append(.arc(start: start, mid: through, end: end))
                }
                // Radius kleiner als die halbe Sehne: Startform um die Mitte verkleinert
                if !hasGuess, let scaled = pinnedShapes.last { guess = scaled }
            }
            let pinnedTier = pinnedShapes.map { trial($0, pinned: true) }
            // Kai (Parallelogramm mit Bogen): Zuerst ist der Bogen frei und hält den neuen Radius, seine Enden
            // gleiten auf den Nachbarlinien – sonst kippten die Linien und die ganze Form verzog sich. Ohne
            // festes Maß hält eine vorläufige Radius-Bedingung den Wert nur für diesen Versuch.
            var free = trial(guess, pinned: false)
            if !held { free.extra = [Self.resizeConstraint(of: index, value: value, diameter: false)] }
            return [[free], pinnedTier]
        case (.circle(let center, _), .diameter):
            let resized = SketchEntity.circle(center: center, radius: value / 2)
            // Wie beim Bogen: erst darf der Kreis selbst nachgeben (z. B. Mitte weg von einer Tangente)
            var free = trial(resized, pinned: false)
            if !held { free.extra = [Self.resizeConstraint(of: index, value: value, diameter: true)] }
            return [[free], [trial(resized, pinned: true)]]
        default:
            break
        }
        var updated: SketchEntity?
        switch (entity, kind) {
        case (.rectangle(let corner, let size), .width):
            updated = .rectangle(corner: corner, size: Point2(size.x < 0 ? -value : value, size.y))
        case (.rectangle(let corner, let size), .height):
            updated = .rectangle(corner: corner, size: Point2(size.x, size.y < 0 ? -value : value))
        case (.ellipse(let center, let radii), .width):
            updated = .ellipse(center: center, radii: Point2(value / 2, radii.y))
        case (.ellipse(let center, let radii), .height):
            updated = .ellipse(center: center, radii: Point2(radii.x, value / 2))
        case (.regularPolygon(let center, _, let sides, let angle), .radius):
            updated = .regularPolygon(center: center, radius: value, sides: sides, angle: angle)
        default:
            break
        }
        guard let updated else { return [] }
        var tiers: [[DimensionTrial]] = [[trial(updated, pinned: true)]]
        if held { tiers.append([trial(updated, pinned: false)]) }
        return tiers
    }

    /// Versuche stufenweise lösen: In jeder Stufe gilt die Lösung, bei der sich der Rest der Skizze am wenigsten
    /// bewegt (Lösungen über die ganze Skizze nur, wenn es örtlich nicht geht); die erste Stufe mit einer
    /// Lösung gewinnt.
    private func solveDimensionTrials(_ tiers: [[DimensionTrial]], before: [SketchEntity])
        -> ConstraintSolver.LocalSolution? {
        var folded = false
        let accept: ([SketchEntity]) -> Bool = { candidate in
            // Kai (Parallelogramm): Zusammenklappen auf eine Gerade ist keine Lösung
            if ConstraintSolver.folds(from: before, to: candidate) {
                folded = true
                return false
            }
            return true
        }
        let current = constraints
        var result: ConstraintSolver.LocalSolution?
        // Lösung über die ganze Skizze erst, wenn auch keine spätere Stufe örtlich lösbar ist
        var globalFallback: ConstraintSolver.LocalSolution?
        for tier in tiers {
            var best: (solution: ConstraintSolver.LocalSolution, cost: Double)?
            for trial in tier {
                let trialConstraints: [SketchConstraint] = current + trial.extra
                guard let found = ConstraintSolver.solveLocally(trial.entities, constraints: trialConstraints,
                                                                focus: trial.focus, locked: trial.pinned,
                                                                accept: accept) else { continue }
                let cost = Self.movement(from: before, to: found.entities, ignoring: trial.focus)
                if let previous = best {
                    if found.isGlobal, !previous.solution.isGlobal { continue }
                    let sameKind = found.isGlobal == previous.solution.isGlobal
                    if sameKind, cost >= previous.cost - 1e-9 { continue }
                }
                best = (found, cost)
            }
            if let best {
                if best.solution.isGlobal {
                    if globalFallback == nil { globalFallback = best.solution }
                    continue
                }
                result = best.solution
                break
            }
        }
        if result == nil { result = globalFallback }
        lastSolveFolded = result == nil && folded
        return result
    }

    /// Wie weit sich die übrigen Elemente bewegen: Weg der Griffpunkte, dazu die Radiusänderung fremder Bögen
    /// und Kreise doppelt (eine andere Form zu verändern ist schlimmer, als sie zu verschieben).
    private static func movement(from before: [SketchEntity], to after: [SketchEntity], ignoring: Set<Int>) -> Double {
        var cost = 0.0
        for index in before.indices where after.indices.contains(index) && !ignoring.contains(index) {
            let old = before[index].handlePoints, new = after[index].handlePoints
            if old.count == new.count {
                for k in old.indices { cost += simd_distance(old[k], new[k]) }
            }
            if case .circle(_, let r0) = before[index].constraintCurve(0),
               case .circle(_, let r1) = after[index].constraintCurve(0) {
                cost += 2 * abs(r1 - r0)
            }
        }
        return cost
    }

    /// Beim Ziehen: Einschränkungen lösen; gerade Elemente (Linien, Rechtecke, Polygone, Linienzüge) bleiben
    /// dabei stehen, solange es geht – Bögen und Kreise passen sich an (Kai: einen Bogen ändern darf keine Linie
    /// verschieben). Erst wenn das nicht lösbar ist, dürfen auch Linien mitgehen (linesMoved).
    private func solveKeepingLines(_ trial: [SketchEntity], moving index: Int)
        -> (entities: [SketchEntity], linesMoved: Bool)? {
        guard !constraints.isEmpty else { return (trial, false) }
        let straight = Set(trial.indices.filter { other in
            guard other != index else { return false }
            switch trial[other] {
            case .line, .rectangle, .regularPolygon, .polyline: return true
            default: return false
            }
        })
        lastSolveFolded = false
        if !straight.isEmpty,
           let solved = ConstraintSolver.solve(trial, constraints: constraints, locked: straight.union([index])) {
            if !ConstraintSolver.folds(from: trial, to: solved) { return (solved, false) }
            lastSolveFolded = true
        }
        guard let solved = ConstraintSolver.solve(trial, constraints: constraints, locked: [index]) else { return nil }
        // Kai (Parallelogramm): Zusammenklappen auf eine Gerade ist keine Lösung
        if ConstraintSolver.folds(from: trial, to: solved) {
            lastSolveFolded = true
            return nil
        }
        return (solved, !straight.isEmpty)
    }

    /// Der letzte Lösungsversuch hätte die Form zusammengeklappt (für eine verständliche Meldung)
    private var lastSolveFolded = false

    /// Meldung, wenn ein Maß nicht geht.
    private var dimensionConflictNotice: String {
        lastSolveFolded
            ? "Maß nicht möglich: Die Form würde zusammenklappen – eine Einschränkung (z. B. Parallel oder Verankern) lässt es nicht zu."
            : "Maß widerspricht den Einschränkungen."
    }

    /// Meldung, wenn für ein Maß mehr als die Form und ihre Nachbarn mitgehen musste.
    private var widerDimensionNotice: String {
        "Dafür musste ein größerer Teil der Skizze mitgehen – Punkte verankern (Auswählen › Verankern) hält Teile fest."
    }

    /// Richtung von p zurück entlang der letzten Linie des laufenden Zugs (endet in p), sonst nil.
    private func previousSegmentDirection(at p: Point2) -> Point2? {
        for entity in entities.reversed() {
            guard case .line(let a, let b) = entity else { continue }
            if simd_distance(b, p) < 1e-6, simd_distance(a, b) > 1e-9 { return simd_normalize(a - b) }
            if simd_distance(a, p) < 1e-6, simd_distance(a, b) > 1e-9 { return simd_normalize(b - a) }
        }
        return nil
    }

    /// Winkel der Linie a→b, nur Anzeige: mit Bezug (vorige Linie) der Winkel zwischen beiden Linien (0…180°),
    /// sonst zur Waagrechten (0…360°). Etikett auf der Winkelhalbierenden neben dem Scheitel; der Viewport
    /// zeichnet den Winkelbogen bzw. bei genau 90° das Quadrat (Kai).
    private static func lineAngle(_ a: Point2, _ b: Point2, reference: Point2? = nil) -> [SketchDimension] {
        let length = simd_distance(a, b)
        guard length > 1e-6 else { return [] }
        let start = reference ?? Point2(1, 0)
        let startAngle = atan2(start.y, start.x)
        var sweep = atan2(b.y - a.y, b.x - a.x) - startAngle
        if reference != nil {
            sweep = remainder(sweep, 2 * .pi)
        } else {
            sweep = sweep.truncatingRemainder(dividingBy: 2 * .pi)
            if sweep < 0 { sweep += 2 * .pi }
        }
        let half = startAngle + sweep / 2
        let bisector = Point2(cos(half), sin(half))
        // span: Linienanfang (Scheitel) und -ende, damit das Etikett Abstand zur Linie halten kann
        var dimension = SketchDimension(kind: .angle, value: abs(sweep) * 180 / .pi, position: a + bisector * length * 0.45,
                                        direction: bisector, isEditable: false, span: [a, b])
        dimension.reference = start
        dimension.sweep = sweep
        return [dimension.tagged("live-angle", .display)]
    }

    private static func lineDimensions(_ a: Point2, _ b: Point2, editable: Bool) -> [SketchDimension] {
        guard simd_distance(a, b) > 1e-6 else { return [] }
        var normal = rightNormal(b - a)
        if normal.y < 0 || (normal.y == 0 && normal.x < 0) { normal = -normal }
        return [SketchDimension(kind: .length, value: simd_distance(a, b), position: (a + b) / 2, direction: normal,
                                isEditable: editable, span: [a, b])]
    }

    private static func dimensions(of entity: SketchEntity, editable: Bool) -> [SketchDimension] {
        switch entity {
        case .rectangle(let corner, let size):
            let lo = simd_min(corner, corner + size), hi = simd_max(corner, corner + size)
            return [
                SketchDimension(kind: .width, value: abs(size.x), position: Point2((lo.x + hi.x) / 2, lo.y),
                                direction: Point2(0, -1), isEditable: editable, span: [lo, Point2(hi.x, lo.y)]),
                SketchDimension(kind: .height, value: abs(size.y), position: Point2(hi.x, (lo.y + hi.y) / 2),
                                direction: Point2(1, 0), isEditable: editable, span: [Point2(hi.x, lo.y), hi]),
            ]
        case .circle(let center, let radius):
            let d = Point2(1, 1) / sqrt(2.0)
            return [SketchDimension(kind: .diameter, value: 2 * radius, position: center + d * radius, direction: d,
                                    isEditable: editable, span: [center - d * radius, center + d * radius])]
        case .ellipse(let center, let radii):
            return [
                SketchDimension(kind: .width, value: 2 * radii.x, position: center - Point2(0, radii.y),
                                direction: Point2(0, -1), isEditable: editable,
                                span: [center - Point2(radii.x, radii.y), center + Point2(radii.x, -radii.y)]),
                SketchDimension(kind: .height, value: 2 * radii.y, position: center + Point2(radii.x, 0),
                                direction: Point2(1, 0), isEditable: editable,
                                span: [center + Point2(radii.x, -radii.y), center + radii]),
            ]
        case .regularPolygon(let center, let radius, _, let angle):
            let d = Point2(cos(angle), sin(angle))
            // Etikett außen hinter der Ecke
            return [SketchDimension(kind: .radius, value: radius, position: center + d * radius,
                                    direction: d, isEditable: editable, span: [center, center + d * radius])]
        case .line(let a, let b):
            return lineDimensions(a, b, editable: editable)
        case .arc(let a, let m, let b):
            guard let circle = circleThrough(a, m, b) else { return [] }
            let samples = SketchSegment.arc(a, m, b).samples
            let mid = samples[samples.count / 2]
            return [SketchDimension(kind: .radius, value: circle.radius, position: mid,
                                    direction: simd_normalize(mid - circle.center), isEditable: editable,
                                    span: [circle.center, mid])]
        default:
            return []
        }
    }

    /// Neuer Punkt auf dem Bogen für einen anderen Radius bei festen Enden (auf derselben Seite der Sehne).
    private static func arc(_ a: Point2, _ m: Point2, _ b: Point2, radius: Double) -> Point2? {
        let chord = simd_distance(a, b)
        guard radius >= chord / 2, let circle = circleThrough(a, m, b) else { return nil }
        let middle = (a + b) / 2
        var side = rightNormal(b - a)
        if simd_dot(m - middle, side) < 0 { side = -side }
        // Großer Bogen, wenn der Mittelpunkt auf der Seite des Bogens liegt
        let isMajor = simd_dot(circle.center - middle, side) > 0
        let h = (radius * radius - chord * chord / 4).squareRoot()
        return middle + side * (isMajor ? radius + h : radius - h)
    }

    // MARK: Beschneiden

    /// Element, dessen Kurve dem Punkt am nächsten liegt (höchstens tolerance entfernt).
    private func nearestEntity(to p: Point2, tolerance: Double, among candidates: [Int]? = nil) -> Int? {
        var best: (distance: Double, index: Int)?
        for index in candidates ?? Array(entities.indices) {
            let distance = entities[index].drawing
                .map { polylineDistance(from: p, to: $0, closed: false).distance }
                .min() ?? .infinity
            if distance <= tolerance, distance < (best?.distance ?? .infinity) { best = (distance, index) }
        }
        return best?.index
    }

    /// Angetipptes Stück bis zu den nächsten Schnittpunkten entfernen (Rechtecke und Polygone werden dazu
    /// in Linien zerlegt). Ohne Schnittpunkte wird das ganze Element gelöscht.
    func trim(at p: Point2, tolerance: Double) {
        guard let index = nearestEntity(to: p, tolerance: tolerance) else { return }
        if case .text = entities[index] {
            notice = "Text lässt sich nur als Ganzes löschen."
            return
        }
        remember()
        var target = index
        if let lines = entities[index].exploded {
            let first = replaceEntity(index, with: lines)
            target = nearestEntity(to: p, tolerance: .infinity, among: Array(first..<entities.count)) ?? first
        }
        let cutters = entities.indices.filter { $0 != target }.flatMap { entities[$0].trimPrimitives }
        guard let pieces = SketchTrim.trim(entities[target], at: p, cutters: cutters) else {
            if let snapshot = undoStack.popLast() { restore(snapshot) }
            notice = "Dieses Kurvenstück lässt sich nicht beschneiden."
            return
        }
        replaceEntity(target, with: pieces)
        notice = nil
        entitiesChanged()
    }

    /// Element durch neue ersetzen (hinten angehängt, Konstruktionsart bleibt). Liefert den ersten neuen Index.
    @discardableResult
    private func replaceEntity(_ index: Int, with replacement: [SketchEntity]) -> Int {
        let wasConstruction = construction.contains(index)
        // Text am Pfad bleibt an einer Kurve, die durch genau ein neues Element ersetzt wird (z. B. Verlängern)
        removeEntities([index], relink: replacement.count == 1 ? [index: entities.count - 1] : [:])
        let first = entities.count
        for entity in replacement {
            entities.append(entity)
            if wasConstruction { construction.insert(entities.count - 1) }
            connect(entities.count - 1)
        }
        return first
    }

    /// Elemente entfernen; Einschränkungen, Konstruktionsart und Auswahl werden angepasst.
    /// relink: entfernte Kurve → Index ihres Nachfolgers für Text am Pfad (nach dem Entfernen gezählt).
    private func removeEntities(_ removed: Set<Int>, relink: [Int: Int] = [:]) {
        var map: [Int: Int] = [:]
        var kept: [SketchEntity] = []
        for (index, entity) in entities.enumerated() where !removed.contains(index) {
            map[index] = kept.count
            kept.append(entity)
        }
        // Text am Pfad behält seine Kurve, auch wenn sich ihr Index verschiebt (SketchTextPathLink.swift)
        entities = SketchTextPathLink.remapped(kept) { map[$0] ?? relink[$0] }
        constraints = constraints.compactMap { $0.remapped { map[$0] } }
        construction = Set(construction.compactMap { map[$0] })
        selection = []
        editableIndex = nil
    }

    private func restore(_ snapshot: Snapshot) {
        entities = snapshot.entities
        constraints = snapshot.constraints
        construction = snapshot.construction
        chainStart = snapshot.chainStart
        chainEnd = snapshot.chainEnd
        editableIndex = nil
        selection = []
        entitiesChanged()
    }

    // MARK: Projizieren und Skalieren

    /// Projizierte Körperkanten (lokale Linienzüge) als Skizzenelemente übernehmen.
    func addProjected(_ polylines: [[Point2]]) {
        let shapes = polylines.compactMap(SketchTrim.entity(fromProjected:))
        guard !shapes.isEmpty else {
            notice = "Keine Kante zum Projizieren gefunden."
            return
        }
        remember()
        for shape in shapes {
            entities.append(shape)
            if constructionMode { construction.insert(entities.count - 1) }
            connect(entities.count - 1)
        }
        notice = nil
        editableIndex = nil
        entitiesChanged()
    }

    /// Auswahl (sonst alle Elemente) um die Mitte ihres Hüllrechtecks skalieren.
    func applyScale() {
        guard scaleFactor > 0, scaleFactor != 1, !entities.isEmpty else { return }
        let chosen = selectedEntities.isEmpty ? Set(entities.indices) : selectedEntities
        let points = chosen.flatMap { entities[$0].handlePoints + entities[$0].drawing.flatMap { $0 } }
        guard let first = points.first else { return }
        let lo = points.reduce(first) { simd_min($0, $1) }, hi = points.reduce(first) { simd_max($0, $1) }
        let center = (lo + hi) / 2
        remember()
        for index in chosen { entities[index] = entities[index].scaled(about: center, by: scaleFactor) }
        constraints = constraints.map { constraint in
            guard case .lock(let ref, let at) = constraint.variant, chosen.contains(ref.entity) else { return constraint }
            return SketchConstraint(variant: .lock(ref, at: center + (at - center) * scaleFactor))
        }
        if let solved = ConstraintSolver.solve(entities, constraints: constraints, locked: chosen) { entities = solved }
        editableIndex = nil
        entitiesChanged()
    }

    // MARK: Auswahl

    var selectedEntities: Set<Int> { Set(selection.map(\.entity)) }

    /// Punkt (Ende, Ecke, Mitte) oder Kurve unter dem Finger; Punkte haben Vorrang.
    /// includeText: Text als Ganzes treffen (nur Auswahl und Verschieben, nicht Messen oder Einschränkungen).
    func pick(at p: Point2, tolerance: Double, includeText: Bool = false) -> SketchRef? {
        var bestPoint: (distance: Double, ref: SketchPointRef)?
        for (index, entity) in entities.enumerated() {
            if case .text = entity { continue }
            for (k, q) in entity.handlePoints.enumerated() {
                let d = simd_distance(p, q)
                if d <= tolerance * 0.8, d < (bestPoint?.distance ?? .infinity) {
                    bestPoint = (d, SketchPointRef(entity: index, index: k))
                }
            }
        }
        if let bestPoint { return .point(bestPoint.ref) }
        // Direkt auf einem Buchstaben von Text am Pfad: der Text geht der Kurve vor, auf der er sitzt
        if includeText, let index = pathTextIndex(onGlyphAt: p) { return .curve(SketchCurveRef(entity: index, index: 0)) }
        var bestCurve: (distance: Double, ref: SketchCurveRef)?
        for (index, entity) in entities.enumerated() {
            for k in 0..<entity.curveCount {
                let ref = SketchCurveRef(entity: index, index: k)
                guard let line = curvePolyline(ref) else { continue }
                let d = polylineDistance(from: p, to: line, closed: false).distance
                // Linien großzügig treffen (Kai: „Linie zu erwischen ist nicht leicht“)
                if d <= tolerance * 1.6, d < (bestCurve?.distance ?? .infinity) { bestCurve = (d, ref) }
            }
        }
        if let bestCurve { return .curve(bestCurve.ref) }
        guard includeText else { return nil }
        // Text als Ganzes: irgendwo auf der Schrift antippen (SketchTextEdit.swift)
        return textIndex(at: p, tolerance: tolerance).map { .curve(SketchCurveRef(entity: $0, index: 0)) }
    }

    /// Gemerkter Punkt (bzw. seine Mittellinie) unter dem Finger; Elementpunkte gehen vor, Kurven nicht.
    func markIndex(at p: Point2, tolerance: Double, curveHit: Bool) -> Int? {
        let mark: Int? = marks.indices
            .filter { simd_distance(marks[$0], p) <= tolerance * 0.6 }
            .min { simd_distance(marks[$0], p) < simd_distance(marks[$1], p) }
        if let mark { return mark }
        // Mittellinie antippen (nicht nur ihren Mittelpunkt): wählt sie aus, „Löschen“ entfernt sie
        guard !curveHit, let guide = guideLines.first(where: { guide in
            guide.lines.contains { polylineDistance(from: p, to: $0, closed: false).distance <= tolerance * 0.6 }
        }) else { return nil }
        return marks.firstIndex { simd_distance($0, guide.mark) < 1e-9 }
    }

    /// Finger antippen: Element zur Auswahl hinzufügen bzw. entfernen; ins Leere tippen leert die Auswahl.
    func select(at p: Point2, tolerance: Double) {
        // Wartet eine Einschränkung, zählt Text nicht (er hat keine Kurven dafür)
        let ref = pick(at: p, tolerance: tolerance, includeText: pendingAction == nil)
        var pointRef = false
        if case .point? = ref { pointRef = true }
        // Hilfspunkte vor Kurven, Elementpunkte vor Hilfspunkten. Wartet eine Bedingung, zählen nur Elemente:
        // ein (z. B. per Schweben gemerkter) Hilfspunkt in der Linienmitte fing sonst das Antippen der Linie ab
        let mark: Int? = pointRef || pendingAction != nil ? nil : markIndex(at: p, tolerance: tolerance, curveHit: ref != nil)
        if let mark {
            if let index = selectedMarks.firstIndex(of: mark) {
                selectedMarks.remove(at: index)
            } else {
                selectedMarks.append(mark)
            }
        } else if let ref {
            // Build 101 (Kai): Antippen einer Linie wählt die ganze Form (Viereck aus Linien, Linienzug …);
            // ist die Form schon ganz gewählt, wählt erneutes Antippen nur diese eine Linie.
            let figure = pendingAction == nil && tool == .select ? figureEntities(of: ref.entity) : [ref.entity]
            let figureRefs: [SketchRef] = figure.flatMap { entity -> [SketchRef] in
                (0..<max(entities[entity].curveCount, 1)).map { .curve(SketchCurveRef(entity: entity, index: $0)) }
            }
            if figure.count > 1, !figureRefs.allSatisfy({ selection.contains($0) }) {
                for figureRef in figureRefs where !selection.contains(figureRef) { selection.append(figureRef) }
            } else if figure.count > 1 {
                selection = [ref]
            } else if let index = selection.firstIndex(of: ref) {
                selection.remove(at: index)
            } else {
                selection.append(ref)
            }
        } else {
            selection = []
            selectedMarks = []
        }
        addMidpointMark()
        notice = nil
        // Wartende Einschränkung: setzen, sobald die Auswahl passt; danach geht es mit den nächsten Elementen weiter
        if let action = pendingAction {
            if canPerform(action) {
                perform(action)
                selection = []
                selectedMarks = []
                if notice == nil {
                    notice = "„\(action.title)“ gesetzt. Nächste Elemente antippen – oder das Symbol nochmal tippen zum Beenden."
                }
            } else {
                notice = action.hint
            }
        }
        changed()
    }

    /// Einschränkung bzw. Trennen/Konstruktion aus der rechten Spalte. Passt die Auswahl schon, wird sie
    /// sofort angewendet; sonst wartet sie, bis die passenden Elemente angetippt sind (Pfeil-Werkzeug).
    /// Nochmal tippen beendet das Warten.
    func start(_ action: SketchPendingAction) {
        if pendingAction == action {
            cancelPending()
            return
        }
        if canPerform(action) {
            pendingAction = nil
            perform(action)
            return
        }
        if tool != .select { tool = .select }
        selection = []
        selectedMarks = []
        pendingAction = action
        notice = action.hint
        changed()
    }

    func cancelPending() {
        pendingAction = nil
        notice = nil
        changed()
    }

    private func canPerform(_ action: SketchPendingAction) -> Bool {
        switch action {
        case .constraint(let kind): canApply(kind)
        case .detach, .construction: !selection.isEmpty
        }
    }

    private func perform(_ action: SketchPendingAction) {
        switch action {
        case .constraint(let kind): applyConstraint(kind)
        case .detach: detachSelection()
        case .construction: toggleConstruction()
        }
    }

    /// Zwei Punkte gewählt (Elementpunkte oder Hilfspunkte): ihre Mitte als Hilfspunkt zeigen.
    private func addMidpointMark() {
        let chosen = selectionPoints + selectedMarks.filter { marks.indices.contains($0) }.map { marks[$0] }
        guard chosen.count == 2, simd_distance(chosen[0], chosen[1]) > 1e-6 else { return }
        let middle = (chosen[0] + chosen[1]) / 2
        guard !marks.contains(where: { simd_distance($0, middle) < 1e-6 }) else { return }
        marks.append(middle)
    }

    func clearSelection() {
        selection = []
        selectedMarks = []
        changed()
    }

    func deleteSelection() {
        guard !selection.isEmpty || !selectedMarks.isEmpty else {
            notice = "Elemente mit dem Finger antippen, dann „Löschen“."
            return
        }
        if !selectedMarks.isEmpty {
            let removed = Set(selectedMarks)
            marks = marks.indices.filter { !removed.contains($0) }.map { marks[$0] }
            selectedMarks = []
            guideLines = guideLines.filter { guide in marks.contains { simd_distance($0, guide.mark) < 1e-9 } }
        }
        guard !selection.isEmpty else {
            notice = nil
            changed()
            return
        }
        remember()
        removeEntities(selectedEntities)
        notice = nil
        entitiesChanged()
    }

    /// „Skizze leeren“ im Menü „…“: alle Elemente der offenen Skizze entfernen (Rückgängig holt sie zurück).
    func clearAll() {
        if dragStart != nil { cancelStroke() }
        cancelClickShape()
        splinePoints = []
        chainStart = nil
        chainEnd = nil
        arcChord = nil
        rectangleBase = nil
        stepBase = nil
        offsetTarget = nil
        offsetPreview = []
        editableIndex = nil
        selection = []
        marks = []
        guideLines = []
        selectedMarks = []
        capturedPoints = []
        parallelLines = []
        guard !entities.isEmpty else {
            changed()
            return
        }
        remember()
        entities = []
        constraints = []
        construction = []
        notice = "Skizze geleert – Rückgängig holt alles zurück."
        entitiesChanged()
    }

    var selectedMarkPoints: [Point2] {
        selectedMarks.filter { marks.indices.contains($0) }.map { marks[$0] }
    }

    /// „Konstruktion erstellen“: Auswahl zu Konstruktionsgeometrie (oder zurück).
    func toggleConstruction() {
        let chosen = selectedEntities
        guard !chosen.isEmpty else {
            notice = "Elemente antippen, die zu Konstruktionsgeometrie werden sollen."
            return
        }
        remember()
        if chosen.isSubset(of: construction) {
            construction.subtract(chosen)
        } else {
            construction.formUnion(chosen)
        }
        selection = []
        entitiesChanged()
    }

    /// Hängen an der Auswahl Einschränkungen (für „Trennen“, sonst ausgegraut)?
    var selectionHasConstraints: Bool {
        let chosen = selectedEntities
        return constraints.contains { !chosen.isDisjoint(with: $0.entities) }
    }

    /// „Trennen“: Einschränkungen der Auswahl lösen.
    func detachSelection() {
        let chosen = selectedEntities
        guard !chosen.isEmpty else {
            notice = "Elemente antippen, deren Verbindungen gelöst werden sollen."
            return
        }
        let points = Set(selection.compactMap { ref -> SketchPointRef? in
            if case .point(let p) = ref { return p }
            return nil
        })
        let undoBefore = undoMark()
        remember()
        let before = constraints.count
        constraints.removeAll { constraint in
            if !points.isEmpty, case .coincident(let a, let b) = constraint.variant {
                return points.contains(a) || points.contains(b)
            }
            return points.isEmpty && !chosen.isDisjoint(with: constraint.entities)
        }
        if constraints.count == before {
            rollBackUndo(undoBefore)
            notice = "An der Auswahl hängen keine Einschränkungen."
        } else {
            notice = nil
            selection = []
        }
        changed()
    }

    // MARK: Einschränkungen

    /// Ob die Einschränkung zur aktuellen Auswahl passt.
    func canApply(_ kind: ConstraintKind) -> Bool {
        !variants(for: kind).isEmpty
    }

    /// Einschränkung auf die Auswahl anwenden. Das zuerst gewählte Element bleibt stehen.
    func applyConstraint(_ kind: ConstraintKind) {
        let new = variants(for: kind)
        guard !new.isEmpty else {
            notice = kind.selectionHint
            return
        }
        let undoBefore = undoMark()
        remember()
        let before = entities, beforeConstraints = constraints
        constraints += new.map { SketchConstraint(variant: $0) }
        let involved = Set(new.flatMap { SketchConstraint(variant: $0).entities })
        let anchor: Set<Int> = involved.count > 1 ? Set(selection.prefix(1).map(\.entity)) : []
        if let solved = ConstraintSolver.solve(entities, constraints: constraints, locked: anchor)
            ?? ConstraintSolver.solve(entities, constraints: constraints) {
            entities = solved
            selection = []
            notice = nil
        } else {
            entities = before
            constraints = beforeConstraints
            rollBackUndo(undoBefore)
            notice = "„\(kind.rawValue)“ widerspricht den vorhandenen Einschränkungen."
        }
        editableIndex = nil
        entitiesChanged()
    }

    // MARK: Verankern

    /// Griffpunkte der Auswahl (gewählte Punkte und alle Punkte gewählter Kurven)
    private var selectedPointRefs: [SketchPointRef] {
        var refs: [SketchPointRef] = []
        for ref in selection {
            switch ref {
            case .point(let point):
                refs.append(point)
            case .curve(let curve):
                guard entities.indices.contains(curve.entity) else { continue }
                refs += entities[curve.entity].handlePoints.indices.map { SketchPointRef(entity: curve.entity, index: $0) }
            }
        }
        return refs
    }

    private var anchoredPoints: Set<SketchPointRef> {
        Set(constraints.compactMap { constraint -> SketchPointRef? in
            guard case .lock(let ref, _) = constraint.variant else { return nil }
            return ref
        })
    }

    /// Alle gewählten Punkte sind schon verankert (dann löst der Knopf sie wieder)
    var isSelectionAnchored: Bool {
        let refs = selectedPointRefs
        return !refs.isEmpty && Set(refs).isSubset(of: anchoredPoints)
    }

    /// Auswahl verankern bzw. – ist schon alles verankert – wieder lösen.
    func toggleAnchor() {
        let refs = selectedPointRefs
        guard !refs.isEmpty else {
            notice = ConstraintKind.lock.selectionHint
            return
        }
        remember()
        if isSelectionAnchored {
            let chosen = Set(refs)
            constraints.removeAll { constraint in
                guard case .lock(let ref, _) = constraint.variant else { return false }
                return chosen.contains(ref)
            }
            notice = refs.count == 1 ? "Punkt gelöst." : "\(refs.count) Punkte gelöst."
        } else {
            let anchored = anchoredPoints
            for ref in refs where !anchored.contains(ref) {
                guard let p = ConstraintSolver.point(ref, entities) else { continue }
                constraints.append(SketchConstraint(variant: .lock(ref, at: p)))
            }
            notice = refs.count == 1 ? "Punkt verankert – er bleibt beim Ändern von Maßen stehen."
                : "\(refs.count) Punkte verankert – sie bleiben beim Ändern von Maßen stehen."
        }
        selection = []
        selectedMarks = []
        entitiesChanged()
    }

    private func variants(for kind: ConstraintKind) -> [SketchConstraint.Variant] {
        let points = selection.compactMap { ref -> SketchPointRef? in
            if case .point(let p) = ref { return p }
            return nil
        }
        let curves = selection.compactMap { ref -> SketchCurveRef? in
            if case .curve(let c) = ref { return c }
            return nil
        }
        func curve(_ ref: SketchCurveRef) -> ConstraintCurve { ConstraintSolver.curve(ref, entities) }
        func isLine(_ ref: SketchCurveRef) -> Bool {
            if case .line = curve(ref) { return true }
            return false
        }
        func isCircle(_ ref: SketchCurveRef) -> Bool {
            if case .circle = curve(ref) { return true }
            return false
        }
        let lines = curves.filter(isLine), circles = curves.filter(isCircle)
        switch kind {
        case .parallel:
            guard points.isEmpty, lines.count >= 2, lines.count == curves.count else { return [] }
            return lines.dropFirst().map { .parallel(lines[0], $0) }
        case .collinear:
            // Parallel zur ersten Linie und mit einem Ende auf ihrer Geraden
            guard points.isEmpty, lines.count >= 2, lines.count == curves.count else { return [] }
            return lines.dropFirst().flatMap { other -> [SketchConstraint.Variant] in
                guard let ends = lineEndIndices(other) else { return [] }
                return [.parallel(lines[0], other), .pointOnCurve(SketchPointRef(entity: other.entity, index: ends.0), lines[0])]
            }
        case .perpendicular:
            guard points.isEmpty, lines.count == 2, curves.count == 2 else { return [] }
            return [.perpendicular(lines[0], lines[1])]
        case .tangent:
            guard points.isEmpty, curves.count == 2, !circles.isEmpty else { return [] }
            var outside = true
            if case .circle(let c1, let r1) = curve(curves[0]), case .circle(let c2, let r2) = curve(curves[1]) {
                outside = simd_distance(c1, c2) > max(r1, r2)
            }
            return [.tangent(curves[0], curves[1], outside: outside)]
        case .coincident:
            if curves.isEmpty, points.count >= 2 {
                return points.dropFirst().map { .coincident(points[0], $0) }
            }
            if points.count == 1, curves.count == 1, isLine(curves[0]) || isCircle(curves[0]) {
                return [.pointOnCurve(points[0], curves[0])]
            }
            return []
        case .midpoint:
            guard points.count == 1, lines.count == 1, curves.count == 1 else { return [] }
            return [.midpoint(points[0], lines[0])]
        case .concentric:
            guard points.isEmpty, circles.count >= 2, circles.count == curves.count else { return [] }
            return circles.dropFirst().map { .concentric(circles[0], $0) }
        case .horizontalVertical:
            if points.isEmpty, !lines.isEmpty, lines.count == curves.count {
                return lines.map { ref -> SketchConstraint.Variant in
                    guard case .line(let a, let b) = curve(ref) else { return .horizontal(ref) }
                    return abs(b.x - a.x) >= abs(b.y - a.y) ? .horizontal(ref) : .vertical(ref)
                }
            }
            if curves.isEmpty, points.count == 2,
               let p = ConstraintSolver.point(points[0], entities), let q = ConstraintSolver.point(points[1], entities) {
                return abs(q.x - p.x) >= abs(q.y - p.y)
                    ? [.horizontalPoints(points[0], points[1])] : [.verticalPoints(points[0], points[1])]
            }
            return []
        case .equal:
            guard points.isEmpty, curves.count >= 2 else { return [] }
            if lines.count == curves.count { return lines.dropFirst().map { .equalLength(lines[0], $0) } }
            if circles.count == curves.count { return circles.dropFirst().map { .equalRadius(circles[0], $0) } }
            return []
        case .equalAngle:
            // Gleich oder gespiegelt – je nachdem, was näher an der jetzigen Lage ist (SketchAngleSnap.swift)
            guard points.isEmpty, lines.count >= 2, lines.count == curves.count else { return [] }
            return lines.dropFirst().map { equalAngleVariant(lines[0], $0) }
        case .symmetric:
            // Zwei Punkte und eine Linie als Achse, oder zwei Kreise/Linien und zuletzt die Achse
            if points.count == 2, lines.count == 1, curves.count == 1 {
                return [.symmetric(points[0], points[1], axis: lines[0])]
            }
            guard points.isEmpty, curves.count == 3, isLine(curves[2]) else { return [] }
            let axis = curves[2], a = curves[0], b = curves[1]
            if isCircle(a), isCircle(b) {
                let ca = SketchPointRef(entity: a.entity, index: centerIndex(of: a.entity)),
                    cb = SketchPointRef(entity: b.entity, index: centerIndex(of: b.entity))
                return [.symmetric(ca, cb, axis: axis)]
            }
            if isLine(a), isLine(b), case .line(let a0, let a1) = curve(a), case .line(let b0, let b1) = curve(b),
               case .line(let s0, let s1) = curve(axis) {
                // Enden so zuordnen, dass sie nach dem Spiegeln am nächsten liegen
                let mirror = { (p: Point2) -> Point2 in
                    let d = simd_normalize(s1 - s0)
                    let foot = s0 + d * simd_dot(p - s0, d)
                    return foot * 2 - p
                }
                let straight = simd_distance(mirror(a0), b0) + simd_distance(mirror(a1), b1)
                let crossed = simd_distance(mirror(a0), b1) + simd_distance(mirror(a1), b0)
                guard let ia = lineEndIndices(a), let ib = lineEndIndices(b) else { return [] }
                let pa0 = SketchPointRef(entity: a.entity, index: ia.0), pa1 = SketchPointRef(entity: a.entity, index: ia.1)
                let pb0 = SketchPointRef(entity: b.entity, index: ib.0), pb1 = SketchPointRef(entity: b.entity, index: ib.1)
                return straight <= crossed
                    ? [.symmetric(pa0, pb0, axis: axis), .symmetric(pa1, pb1, axis: axis)]
                    : [.symmetric(pa0, pb1, axis: axis), .symmetric(pa1, pb0, axis: axis)]
            }
            return []
        case .dimension:
            return []
        case .lock:
            var result: [SketchConstraint.Variant] = points.compactMap { ref -> SketchConstraint.Variant? in
                guard let p = ConstraintSolver.point(ref, entities) else { return nil }
                return .lock(ref, at: p)
            }
            for ref in curves where entities.indices.contains(ref.entity) {
                for (k, p) in entities[ref.entity].handlePoints.enumerated() {
                    result.append(.lock(SketchPointRef(entity: ref.entity, index: k), at: p))
                }
            }
            return result
        }
    }

    /// Index des Mittelpunkts unter den Griffpunkten (Kreis 0, Bogen 2).
    private func centerIndex(of entity: Int) -> Int {
        if case .arc = entities[entity] { return 2 }
        return 0
    }

    /// Griffpunkt-Indizes der beiden Enden einer Linie bzw. Kante.
    private func lineEndIndices(_ ref: SketchCurveRef) -> (Int, Int)? {
        switch entities[ref.entity] {
        case .line: return (0, 1)
        case .rectangle: return (ref.index % 4, (ref.index + 1) % 4)
        case .regularPolygon(_, _, let n, _): return (1 + ref.index % n, 1 + (ref.index + 1) % n)
        case .polyline(let points, _): return (ref.index % points.count, (ref.index + 1) % points.count)
        default: return nil
        }
    }

    // MARK: Darstellung

    /// Linienzüge der fertigen Elemente (lokal), ohne Konstruktionsgeometrie.
    /// Enden und Ecken der Elemente (Anzeige „Punkte“ der Skizzenpalette), ohne Text.
    var entityPoints: [Point2] {
        entities.indices.flatMap { index -> [Point2] in
            switch entities[index] {
            case .text: return []
            case .rectangle: return Array(entities[index].handlePoints.prefix(4))
            default: return entities[index].handlePoints
            }
        }
    }

    /// Maße laut Skizzenpalette; beim Zeichnen bleiben Länge und Winkel immer sichtbar.
    var visibleDimensions: [SketchDimension] {
        (showsDimensions || isInProgress ? dimensions : []) + markDimensions
    }

    /// Abstand zweier gemerkter Punkte (Stift schweben bzw. Finger doppeltippen) als Maß, immer sichtbar,
    /// in feiner Schrift (nur Anzeige)
    private var markDimensions: [SketchDimension] {
        guideLines.enumerated().compactMap { index, guide -> SketchDimension? in
            guard let pair = guide.lines.first, pair.count == 2, simd_distance(pair[0], pair[1]) > 1e-6 else { return nil }
            var normal = rightNormal(pair[1] - pair[0])
            if normal.y < 0 || (normal.y == 0 && normal.x < 0) { normal = -normal }
            return SketchDimension(kind: .distance, value: simd_distance(pair[0], pair[1]), position: guide.mark,
                                   direction: normal, isEditable: false, span: pair)
                .tagged("mark-\(index)", .display)
        }
    }

    var entityPolylines: [[Point2]] {
        entities.indices.filter { !construction.contains($0) }.flatMap { entities[$0].drawing }
    }

    /// Shapr3D „Sketch states“: Kurven der vollständig bestimmten Elemente (grün) bzw. der noch freien.
    var entityPolylinesByState: (determined: [[Point2]], free: [[Point2]]) {
        let fixed = showsDefinition ? determinedEntities : []
        var determined: [[Point2]] = [], free: [[Point2]] = []
        for index in entities.indices where !construction.contains(index) {
            if fixed.contains(index) { determined += entities[index].drawing } else { free += entities[index].drawing }
        }
        return (determined, free)
    }

    /// Vollständig bestimmte Elemente; gemerkt je Geometrie- und Einschränkungsstand, während eines Strichs
    /// bzw. Ziehens nicht neu berechnet.
    var determinedEntities: Set<Int> {
        let key = DefinitionKey(geometry: geometryRevision, constraints: constraints)
        if let cached = definitionCache, cached.key == key || dragStart != nil || selectDrag != nil {
            return cached.value
        }
        let value = ConstraintSolver.determined(entities, constraints: constraints)
        definitionCache = (key, value)
        return value
    }

    private struct DefinitionKey: Equatable {
        var geometry: Int
        var constraints: [SketchConstraint]
    }
    private var definitionCache: (key: DefinitionKey, value: Set<Int>)?

    /// Bestimmtheit farbig zeigen (grün = vollständig bestimmt)
    @Published var showsDefinition = UserDefaults.standard.object(forKey: "showsDefinition") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsDefinition, forKey: "showsDefinition") }
    }

    /// Konstruktionsgeometrie (gestrichelt dargestellt).
    var constructionPolylines: [[Point2]] {
        construction.sorted().filter { entities.indices.contains($0) }.flatMap { entities[$0].drawing }
    }

    /// Ausgewählte Kurven und Punkte zum Hervorheben.
    var selectionPolylines: [[Point2]] {
        selection.flatMap { ref -> [[Point2]] in
            guard case .curve(let c) = ref else { return [] }
            // Gewählter Text: alle Buchstabenumrisse hervorheben
            if entities.indices.contains(c.entity), case .text = entities[c.entity] { return entities[c.entity].drawing }
            return curvePolyline(c).map { [$0] } ?? []
        }
    }

    var selectionPoints: [Point2] {
        selection.compactMap { ref -> Point2? in
            guard case .point(let p) = ref else { return nil }
            return ConstraintSolver.point(p, entities)
        }
    }

    /// Kurzzeichen der Einschränkungen mit Position (lokal).
    var constraintBadges: [(position: Point2, text: String)] {
        var used: [Point2] = []
        return constraints.compactMap { constraint -> (Point2, String)? in
            guard var position = badgePosition(constraint) else { return nil }
            // Übereinanderliegende Zeichen leicht versetzen
            while used.contains(where: { simd_distance($0, position) < 1e-6 }) { position.x += 1e-3 }
            used.append(position)
            // Kai: „H/V“ war missverständlich – waagerecht nur „H“, senkrecht nur „V“
            switch constraint.variant {
            case .horizontal, .horizontalPoints: return (position, "H")
            case .vertical, .verticalPoints: return (position, "V")
            // Kai: Schilder an den Ecken („•“ zusammenfallend, Schloss verankert) irritieren nur – weg
            case .coincident, .pointOnCurve, .lock: return nil
            default: return (position, constraint.kind.badge)
            }
        }
    }

    private func badgePosition(_ constraint: SketchConstraint) -> Point2? {
        switch constraint.variant {
        case .parallel(let c, _), .perpendicular(let c, _), .tangent(let c, _, _), .concentric(let c, _),
             .horizontal(let c), .vertical(let c), .equalLength(let c, _), .equalRadius(let c, _),
             .equalAngle(let c, _, _):
            guard let line = curvePolyline(c), !line.isEmpty else { return nil }
            return line[line.count / 2]
        case .coincident(let p, _), .pointOnCurve(let p, _), .midpoint(let p, _), .horizontalPoints(let p, _),
             .verticalPoints(let p, _), .symmetric(let p, _, _), .lock(let p, _):
            return ConstraintSolver.point(p, entities)
        case .distance, .pointLineDistance, .angle, .radius:
            // Maße zeigt das Maßfeld
            return nil
        }
    }

    /// Kurve als Linienzug (für Auswahl, Hervorhebung, Abstand).
    func curvePolyline(_ ref: SketchCurveRef) -> [Point2]? {
        guard entities.indices.contains(ref.entity) else { return nil }
        let entity = entities[ref.entity]
        switch entity.constraintCurve(ref.index) {
        case .line(let a, let b):
            return [a, b]
        default:
            return entity.drawing.first
        }
    }

    /// Linienzüge der laufenden Eingabe und der Versatz-Vorschau (lokal).
    var previewPolylines: [[Point2]] {
        var polylines = offsetPreview.flatMap(\.drawing)
        // SolidCraft-Klickfolge: Vorschau ist genau die spätere Geometrie, dazu das Gummiband
        if clickKind != nil {
            let preview = clickPreview
            return polylines + preview.shapes.flatMap(\.drawing) + preview.lines
        }
        // Beim Schweben zeigt der Linienzug, Bogen bzw. Spline schon das nächste Stück
        let current = dragCurrent ?? hoverSnap?.point
        switch tool {
        case .rectangle where rectangleMode == .threePoint:
            if let base = rectangleBase {
                if let current {
                    let corners = Self.threePointCorners(base.start, base.end, current)
                    polylines.append(corners + [corners[0]])
                } else {
                    polylines.append([base.start, base.end])
                }
            } else if let start = dragStart, let current = dragCurrent {
                polylines.append([start, current])
            }
        case .circle where circleMode == .threePoint, .slot:
            if let base = stepBase {
                if let current, let shapes = stepPreview(base: base, current: current) {
                    polylines += shapes.flatMap(\.drawing)
                } else {
                    polylines.append([base.start, base.end])
                }
            } else if let start = dragStart, let current = dragCurrent {
                polylines.append([start, current])
            }
        case .arc where arcMode == .center:
            if let base = stepBase {
                polylines.append([base.start, base.end])
                if dragStart != nil, let arc = SketchShapes.arc(center: base.start, start: base.end, sweep: arcSweep) {
                    polylines += arc.drawing
                } else if let current {
                    polylines.append([base.start, current])
                }
            } else if let start = dragStart, let current = dragCurrent {
                polylines.append([start, current])
                polylines += SketchEntity.circle(center: start, radius: simd_distance(start, current)).drawing
            }
        case .mirror, .rectPattern, .circPattern:
            polylines += transformPreview.flatMap(\.drawing)
        case .polygon where generatedShape != nil:
            if let start = dragStart, let current = dragCurrent {
                polylines += generatedShapePreview(center: start, through: current).flatMap(\.drawing)
                polylines.append([start, current])
            }
        case .rectangle, .circle, .ellipse, .polygon:
            if let start = dragStart, let current = dragCurrent, let preview = shapePreview(from: start, to: current) {
                polylines += preview.drawing
                if tool == .circle || tool == .polygon { polylines.append([start, current]) }
            }
        case .polyline:
            if arcActive, let current, let arc = arcPreview(to: current) {
                polylines += arc.entity.drawing
            } else if let shape = strokeShape, dragStart != nil {
                polylines += shape.drawing
            } else if let from = dragStart != nil ? (chainTapped ? chainEnd ?? dragStart : dragStart)
                        : (chainTapped ? chainEnd : nil), let current {
                polylines.append([from, current])
            }
        case .arc:
            if let chord = arcChord {
                if let current, circleThrough(chord.start, current, chord.end) != nil {
                    polylines.append(SketchSegment.arc(chord.start, current, chord.end).samples)
                } else {
                    polylines.append([chord.start, chord.end])
                }
            } else if let start = dragStart, let current = dragCurrent {
                polylines.append([start, current])
            }
        case .spline where splineInput != .points:
            // Freihand: der Strich selbst als Vorschau
            if splineInput == .freehand, dragStart != nil, strokeSamples.count >= 2 { polylines.append(strokeSamples) }
        case .spline:
            var points = splinePoints
            if dragCurrent != nil, points.isEmpty, let start = dragStart { points = [start] }
            if let current, !points.isEmpty { points.append(current) }
            if points.count >= 2 {
                let preview = SketchEntity.spline(points: points, kind: splineKind, closed: false)
                polylines += preview.drawing
                if splineKind == .control { polylines.append(points) }
            }
        case .point, .text, .offset, .project, .trim, .scale, .select, .fillet, .chamfer, .extend, .breakCurve, .splitAtPoint,
             .measure:
            break
        }
        return polylines
    }

    /// Aktueller Fang (Strich hat Vorrang vor Schweben).
    var currentSnap: SnapResult? {
        activeSnap ?? textTransformSnap ?? selectionTransformSnap ?? hoverSnap
    }

    private func shapePreview(from start: Point2, to current: Point2) -> SketchEntity? {
        switch tool {
        case .rectangle:
            if rectangleMode == .center {
                let half = current - start
                return .rectangle(corner: start - half, size: half * 2)
            }
            return .rectangle(corner: start, size: current - start)
        case .circle where circleMode == .twoPoint:
            return SketchShapes.circle(diameterFrom: start, to: current)
        case .circle:
            return .circle(center: start, radius: simd_distance(start, current))
        case .ellipse:
            return .ellipse(center: start, radii: simd_abs(current - start))
        case .polygon where generatedShape != nil:
            // Formgenerator: Maß am Stift = Durchmesser des Umkreises
            return .circle(center: start, radius: simd_distance(start, current))
        case .polygon:
            return SketchShapes.polygon(center: start, through: current, sides: polygonSides, mode: polygonMode)
        default:
            return nil
        }
    }

    // MARK: Fang

    /// Punkte der laufenden Eingabe, an denen ebenfalls gefangen wird.
    private var inputPoints: [Point2] {
        var points = splinePoints + marks
        if let chainStart { points.append(chainStart) }
        if let arcChord { points += [arcChord.start, arcChord.end] }
        return points
    }

    /// Dreiecksmarken und Schnitte der angezeigten Mittellinien sind eigene Fangpunkte.
    /// Die Mittellinien erscheinen im Viewport unbegrenzt; deshalb gilt das auch für ihren Fang.
    func helperSnap(at raw: Point2, tolerance: Double, kinds: Set<SnapKind>) -> (point: Point2, kind: SnapKind)? {
        guard tolerance > 0, tolerance.isFinite else { return nil }
        var best: (distance: Double, point: Point2, kind: SnapKind)?
        func consider(_ point: Point2, _ kind: SnapKind) {
            let distance = simd_distance(raw, point)
            if distance <= tolerance, distance < (best?.distance ?? .infinity) {
                best = (distance, point, kind)
            }
        }
        if kinds.contains(.midpoint) || kinds.contains(.endpoint) {
            for mark in marks { consider(mark, .midpoint) }
        }
        guard kinds.contains(.intersection), !guideLines.isEmpty else {
            return best.map { ($0.point, $0.kind) }
        }
        let bisectors: [(Point2, Point2)] = guideLines.compactMap { guide in
            guard guide.lines.count > 1, guide.lines[1].count == 2 else { return nil }
            let a = guide.lines[1][0], b = guide.lines[1][1]
            let direction = b - a
            let length = simd_length(direction)
            guard length > 1e-9,
                  abs(direction.x * (raw.y - a.y) - direction.y * (raw.x - a.x)) / length <= tolerance
            else { return nil }
            return (a, b)
        }
        func crossing(_ first: (Point2, Point2), _ second: (Point2, Point2), finiteSecond: Bool) -> Point2? {
            let r = first.1 - first.0, s = second.1 - second.0
            let denominator = r.x * s.y - r.y * s.x
            guard abs(denominator) > 1e-12 else { return nil }
            let delta = second.0 - first.0
            let t = (delta.x * s.y - delta.y * s.x) / denominator
            let u = (delta.x * r.y - delta.y * r.x) / denominator
            guard !finiteSecond || u >= -1e-9 && u <= 1 + 1e-9 else { return nil }
            let point = first.0 + r * t
            return point.x.isFinite && point.y.isFinite ? point : nil
        }
        for i in bisectors.indices {
            for j in bisectors.indices where j > i {
                if let point = crossing(bisectors[i], bisectors[j], finiteSecond: false) {
                    consider(point, .intersection)
                }
            }
            for curve in inference.curves where curve.construction {
                guard case .line(let a, let b) = curve.shape else { continue }
                guard curve.shape.distance(to: raw) <= tolerance else { continue }
                if let point = crossing(bisectors[i], (a, b), finiteSecond: true) {
                    consider(point, .intersection)
                }
            }
        }
        return best.map { ($0.point, $0.kind) }
    }

    func withHelperSnap(_ candidate: SnapCandidate, raw: Point2, tolerance: Double,
                        kinds: Set<SnapKind>) -> SnapCandidate {
        guard let helper = helperSnap(at: raw, tolerance: tolerance, kinds: kinds) else { return candidate }
        let currentDistance = simd_distance(raw, candidate.point)
        if candidate.target?.isPointSnap == true, currentDistance + 1e-9 < simd_distance(raw, helper.point) {
            return candidate
        }
        return SnapCandidate(point: helper.point, target: .point(nil), guide: nil,
                             label: helper.kind == .midpoint ? "Mid" : "X")
    }

    private func withHelperSnap(_ result: SnapResult, raw: Point2, tolerance: Double,
                                kinds: Set<SnapKind>? = nil) -> SnapResult {
        guard let helper = helperSnap(at: raw, tolerance: tolerance, kinds: kinds ?? snapKinds) else { return result }
        if Self.isPointSnap(result.kind), simd_distance(raw, result.point) + 1e-9 < simd_distance(raw, helper.point) {
            return result
        }
        return SnapResult(point: helper.point, kind: helper.kind)
    }

    private func snap(_ p: Point2, tolerance pickTolerance: Double, anchor: Point2?) -> Point2 {
        // SolidCraft-Stil: Spline und Text fangen wie die Klickfolge (SketchInference.swift)
        if options.isSolidCraft, tool == .spline || tool == .text {
            let candidate = solidCraftSnap(p, tolerance: pickTolerance, prev: anchor, lineTool: false)
            activeSnap = nil
            parallelLines = []
            inferredRelation = nil
            activeCandidate = candidate.target == nil ? nil : candidate
            return candidate.point
        }
        let tolerance = pickTolerance * Self.snapSensitivity
        guard snapEnabled, !snapSuspended, !fingerFreesSnap else {
            activeSnap = nil
            parallelLines = []
            inferredRelation = nil
            return p
        }
        if let anchor, directionLock != nil, tool == .polyline || tool == .rectangle && rectangleMode == .threePoint,
           var result = locked(p, anchor: anchor, tolerance: tolerance) {
            if tool == .polyline, result.kind == .angle {
                result.point = steppedLineEnd(result.point, from: anchor)
            }
            parallelLines = []
            activeSnap = result
            return result.point
        }
        var result = withHelperSnap(withParallel(snapIndex.snap(p, tolerance: tolerance, kinds: snapKinds,
                                                                extra: inputPoints, anchor: anchor, gridStep: gridStep),
                                                  raw: p, anchor: anchor, tolerance: tolerance),
                                    raw: p, tolerance: tolerance)
        if result.kind == nil || result.kind == .grid, let extended = onExtension(p, tolerance: tolerance) {
            result = extended
        }
        if dragStart != nil, !arcActive, let anchor, tool == .polyline || tool == .rectangle && rectangleMode == .threePoint {
            result = dwelled(result, raw: p, anchor: anchor)
        }
        // Bogen (Finger aufgelegt): Winkelschritte wie 90° zum Linienende bleiben samt Hilfslinie, nur ein Strahl
        // genau entlang der Tangente fällt weg – auf ihm gäbe es keinen Bogen, nur eine gerade Linie
        // Gilt auch für den Fang auf Kurven (seit Build 57 vor Ausrichtung/Winkel): lag das Bogenende dadurch
        // auf der Linie bzw. ihrer Verlängerung, entstand „Kein Bogen möglich“
        if tool == .polyline, arcActive, result.kind != nil, !Self.isPointSnap(result.kind),
           tangentArc(to: result.point) == nil {
            parallelLines = []
            result = snapIndex.snap(p, tolerance: tolerance, kinds: snapKinds.subtracting([.angle, .onCurve]),
                                    extra: inputPoints, anchor: nil, gridStep: gridStep)
            if !Self.isPointSnap(result.kind), tangentArc(to: result.point) == nil {
                result = SnapResult(point: p, kind: nil)
            }
        }
        // Bogen (Finger aufgelegt oder rund gezogen): 90° zur Linie am Bogenanfang einrasten (Halbkreis), mit
        // gestrichelter Hilfslinie – unabhängig davon, ob die Linie selbst auf einem 15°-Schritt liegt
        var drawsArc = arcActive
        if case .arc? = strokeShape { drawsArc = true }
        if tool == .polyline, drawsArc, snapKinds.contains(.angle), !Self.isPointSnap(result.kind),
           let arcStart = arcAnchor(from: dragStart) {
            let normal = Point2(-arcStart.direction.y, arcStart.direction.x)
            let along = simd_dot(p - arcStart.start, normal)
            let foot = arcStart.start + normal * along
            if abs(along) > tolerance, simd_distance(foot, p) <= tolerance {
                parallelLines = []
                result = SnapResult(point: foot, kind: .angle, guides: [(arcStart.start, foot)])
            }
        }
        if tool == .polyline, !arcActive, let anchor {
            switch result.kind {
            case nil, .some(.grid):
                // Build 41: gerasterten Punkt (XY-Raster) als Richtung nehmen, nicht den rohen Stiftpunkt –
                // außer er fällt auf den Startpunkt (sonst Länge 0 statt mindestens eines Schritts)
                let direction = simd_distance(result.point, anchor) > 1e-9 ? result.point : p
                result.point = steppedLineEnd(direction, from: anchor, roundAngle: true)
            case .some(.angle), .some(.parallel):
                result.point = steppedLineEnd(result.point, from: anchor)
            default:
                break
            }
        }
        activeSnap = result.kind == nil ? nil : result
        return result.point
    }

    /// Winkelrichtung erst nach kurzem Verweilen einrasten (siehe angleDwell). Schnittpunkte auf dem Strahl
    /// (zweite Leitlinie) sind echte Punkte und rasten sofort ein.
    private func dwelled(_ result: SnapResult, raw p: Point2, anchor: Point2) -> SnapResult {
        guard result.kind == .angle, result.guides.count < 2,
              simd_distance(result.point, anchor) > 1e-9 else {
            angleDwell = nil
            angleAccepted = nil
            angleCandidate = false
            return result
        }
        let direction = simd_normalize(result.point - anchor)
        func same(_ other: Point2) -> Bool { simd_dot(other, direction) > cos(0.05 * .pi / 180) }
        if let accepted = angleAccepted, same(accepted) {
            angleCandidate = false
            return result
        }
        angleAccepted = nil
        let now = CACurrentMediaTime()
        if let dwell = angleDwell, same(dwell.direction) {
            if now - dwell.since >= Self.angleDwellTime {
                angleAccepted = direction
                angleDwell = nil
                angleCandidate = false
                return result
            }
        } else {
            angleDwell = (direction, now)
            // Bleibt der Stift ganz ruhig, kommen keine neuen Punkte: nach der Wartezeit selbst prüfen
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.angleDwellTime + 0.03) { [weak self] in
                guard let self, self.dragStart != nil, self.angleDwell != nil, let last = self.lastStrokePoint else { return }
                self.moved(to: last.point, tolerance: last.tolerance)
                self.changed()
            }
        }
        // Noch nicht eingerastet: freier Punkt (im Raster), Winkelschild rot, keine automatische Einschränkung
        angleCandidate = true
        inferredRelation = nil
        if snapKinds.contains(.grid), gridStep > 0 {
            return SnapResult(point: (p / gridStep).rounded(.toNearestOrAwayFromZero) * gridStep, kind: .grid)
        }
        return SnapResult(point: p, kind: nil)
    }

    /// Gleicher Winkel wie eine vorhandene Linie: Richtung einrasten und die Linie grün hervorheben.
    private func withParallel(_ snapped: SnapResult, raw p: Point2, anchor: Point2?, tolerance: Double) -> SnapResult {
        parallelLines = []
        inferredRelation = nil
        // Eigener Schalter „Parallel/Rechtwinklig“ (bisher hing es an „Winkel 15°“)
        guard let anchor, tool == .polyline || tool == .rectangle && rectangleMode == .threePoint,
              snapKinds.contains(.parallel) else { return snapped }
        // Punktfang hat Vorrang
        if let kind = snapped.kind,
           ([.endpoint, .midpoint, .center, .intersection, .onCurve, .modelPoint, .distantEdge] as [SnapKind]).contains(kind) {
            return snapped
        }
        let lines = sketchLines
        guard !lines.isEmpty, simd_distance(p, anchor) > tolerance else { return snapped }
        var result = snapped
        // Wie SketchUp: parallel oder senkrecht zu einer vorhandenen Linie (magenta Inferenz)
        var best: (distance: Double, point: Point2, relation: InferredRelation)?
        let reach = simd_distance(p, anchor)
        for line in lines {
            // Parallel, gespiegelt (70° ↔ 110°) und senkrecht, siehe SketchAngleSnap.swift
            for candidate in Self.inferenceDirections(line.b - line.a, ref: line.ref) {
                let direction = candidate.direction
                let along = simd_dot(p - anchor, direction)
                let distance = simd_distance(anchor + direction * along, p)
                // Länge entlang der Richtung im Rastermaß
                let stepped = snapKinds.contains(.grid) && gridStep > 0 ? (along / gridStep).rounded() * gridStep : along
                let projected = anchor + direction * stepped
                let limit = Self.inferenceLimit(candidate.relation, reach: reach, tolerance: tolerance)
                if distance <= limit, distance < (best?.distance ?? .infinity) {
                    best = (distance, projected, candidate.relation)
                }
            }
        }
        guard let best else { return snapped.kind == .angle ? alignedOnRay(snapped, anchor: anchor, tolerance: tolerance) : snapped }
        // Waagerecht/senkrecht (15°-Schritt) hat Vorrang vor gleichem bzw. gespiegeltem Winkel
        let keepsAxis = snapped.kind == .angle && !best.relation.isPerpendicular
            && Self.isAxisAligned(snapped.point - anchor)
        // Parallel bzw. senkrecht schlägt den 15°-Schritt, wenn es näher am Stift liegt
        if !keepsAxis, snapped.kind != .angle || best.distance < simd_distance(snapped.point, p) - 1e-9 {
            result.point = best.point
            result.kind = .angle
            result.guides = [(anchor, best.point)]
            inferredRelation = best.relation
        }
        result = alignedOnRay(result, anchor: anchor, tolerance: tolerance)
        // Alle Linien mit diesem Winkel (bzw. senkrecht dazu) leuchten grün
        let current = result.point - anchor
        guard simd_length(current) > 1e-9 else { return result }
        let direction = simd_normalize(current)
        let perpendicularMatch = inferredRelation?.isPerpendicular == true
        let mirroredMatch = inferredRelation?.isMirrored == true
        parallelLines = lines.filter { line in
            let d = simd_normalize(line.b - line.a)
            let cross = abs(d.x * direction.y - d.y * direction.x)
            // Gespiegelt: Kreuzprodukt mit der an der Waagerechten gespiegelten Richtung
            let mirroredCross = abs(d.x * direction.y + d.y * direction.x)
            if cross < 1e-4 { return true }
            if perpendicularMatch, abs(cross - 1) < 1e-4 { return true }
            return mirroredMatch && mirroredCross < 1e-4
        }.map { [$0.a, $0.b] }
        return result
    }

    /// Alle geraden Kurven der Skizze mit ihrer Kurvenreferenz (für Inferenz und Sperre).
    private var sketchLines: [(a: Point2, b: Point2, ref: SketchCurveRef)] {
        entities.indices.flatMap { index -> [(a: Point2, b: Point2, ref: SketchCurveRef)] in
            (0..<entities[index].curveCount).compactMap { k -> (a: Point2, b: Point2, ref: SketchCurveRef)? in
                guard case .line(let a, let b) = entities[index].constraintCurve(k), simd_distance(a, b) > 1e-6 else {
                    return nil
                }
                return (a, b, SketchCurveRef(entity: index, index: k))
            }
        }
    }

    /// Wie SketchUp „Auf Linie“: Punkt auf der gedachten Verlängerung einer Linie (gestrichelt von ihrem Ende).
    private func onExtension(_ p: Point2, tolerance: Double) -> SnapResult? {
        guard snapKinds.contains(.alignment) else { return nil }
        var best: (distance: Double, result: SnapResult)?
        for line in sketchLines {
            let v = line.b - line.a
            let length = simd_length(v)
            let d = v / length
            let t = simd_dot(p - line.a, d)
            // Nur außerhalb der Linie (sonst greift „Auf Kurve“)
            guard t < -tolerance || t > length + tolerance else { continue }
            let foot = line.a + d * t
            let distance = simd_distance(foot, p)
            guard distance <= tolerance, distance < (best?.distance ?? .infinity) else { continue }
            let from = t < 0 ? line.a : line.b
            best = (distance, SnapResult(point: foot, kind: .alignment, guides: [(from, foot)]))
        }
        return best?.result
    }

    /// Richtungssperre (wie SketchUp mit Shift bzw. den Pfeiltasten): Linie bleibt waagerecht, senkrecht,
    /// parallel oder senkrecht zur zuletzt gefundenen Linie, bis der Strich endet.
    private func locked(_ p: Point2, anchor: Point2, tolerance: Double) -> SnapResult? {
        guard let lock = directionLock else { return nil }
        var direction: Point2
        switch lock {
        case .horizontal: direction = Point2(1, 0)
        case .vertical: direction = Point2(0, 1)
        case .parallel, .perpendicular:
            guard let reference = lockReference, entities.indices.contains(reference.entity),
                  case .line(let a, let b) = entities[reference.entity].constraintCurve(reference.index),
                  simd_distance(a, b) > 1e-9 else { return nil }
            direction = simd_normalize(b - a)
            if lock == .perpendicular { direction = Point2(-direction.y, direction.x) }
        }
        let foot = anchor + direction * simd_dot(p - anchor, direction)
        var result = SnapResult(point: foot, kind: .angle, guides: [(anchor, foot)])
        switch lock {
        case .parallel: inferredRelation = lockReference.map { .parallel($0) }
        case .perpendicular: inferredRelation = lockReference.map { .perpendicular($0) }
        default: inferredRelation = nil
        }
        // Länge rastet weiter an Fluchtpunkten ein
        result = alignedOnRay(result, anchor: anchor, tolerance: tolerance)
        return result
    }

    // MARK: Messen

    /// Angetippt (höchstens zwei; ein drittes Antippen beginnt neu, erneutes Antippen nimmt es heraus)
    @Published private(set) var measureRefs: [SketchRef] = []

    func measure(at p: Point2, tolerance: Double) {
        guard let ref = pick(at: p, tolerance: tolerance) else {
            measureRefs = []
            changed()
            return
        }
        if let index = measureRefs.firstIndex(of: ref) {
            measureRefs.remove(at: index)
        } else {
            if measureRefs.count >= 2 { measureRefs = [] }
            measureRefs.append(ref)
        }
        changed()
    }

    func clearMeasure() {
        measureRefs = []
        changed()
    }

    var measurement: SketchMeasurement {
        SketchMeasurement(measureRefs.compactMap(measureItem))
    }

    /// Gemessene Kurven zum Hervorheben (lokal)
    var measuredPolylines: [[Point2]] {
        measureRefs.compactMap { ref -> [Point2]? in
            guard case .curve(let curve) = ref else { return nil }
            return curvePolyline(curve)
        }
    }

    /// Gemessene Punkte zum Hervorheben (lokal)
    var measuredPoints: [Point2] {
        measureRefs.compactMap { ref -> Point2? in
            guard case .point(let point) = ref else { return nil }
            return ConstraintSolver.point(point, entities)
        }
    }

    private func measureItem(_ ref: SketchRef) -> SketchMeasurement.Item? {
        switch ref {
        case .point(let point):
            return ConstraintSolver.point(point, entities).map { SketchMeasurement.Item.point($0) }
        case .curve(let curve):
            guard entities.indices.contains(curve.entity), let polyline = curvePolyline(curve) else { return nil }
            switch entities[curve.entity].constraintCurve(curve.index) {
            case .line(let a, let b):
                return .line(a, b)
            case .circle(let center, let radius):
                var isArc = false
                if case .arc = entities[curve.entity] { isArc = true }
                return .circle(center: center, radius: radius, polyline: polyline, isArc: isArc)
            case .other:
                return .curve(polyline)
            }
        }
    }

    /// Fluchtlinie auf dem eingerasteten Strahl: Die Länge rastet dort ein, wo ein vorhandener Punkt
    /// (z. B. der Anfang der ersten Linie) rechtwinklig, senkrecht oder waagerecht daneben liegt.
    private func alignedOnRay(_ result: SnapResult, anchor: Point2, tolerance: Double) -> SnapResult {
        guard snapKinds.contains(.alignment) else { return result }
        let ray = result.point - anchor
        let length = simd_length(ray)
        guard length > tolerance else { return result }
        let d = ray / length
        var nearest: (distance: Double, point: Point2, source: Point2)?
        for k in snapIndex.endpoints + snapIndex.centers + inputPoints where simd_distance(k, anchor) > 1e-6 {
            var lengths = [simd_dot(k - anchor, d)]
            if abs(d.x) > 1e-6 { lengths.append((k.x - anchor.x) / d.x) }
            if abs(d.y) > 1e-6 { lengths.append((k.y - anchor.y) / d.y) }
            for t in lengths where t > tolerance {
                let distance = abs(t - length)
                if distance <= tolerance, distance < (nearest?.distance ?? .infinity) {
                    nearest = (distance, anchor + d * t, k)
                }
            }
        }
        // Kai: auch der Schnitt mit der gedachten Verlängerung vorhandener Linien (z. B. rechtwinklig zu einer
        // Linie bis auf die Verlängerung einer anderen, deren Ende gemerkt ist)
        func cross(_ u: Point2, _ v: Point2) -> Double { u.x * v.y - u.y * v.x }
        for line in sketchLines {
            let e = line.b - line.a
            let denominator = cross(d, e)
            guard abs(denominator) > 1e-6 * simd_length(e) else { continue }
            let t = cross(line.a - anchor, e) / denominator
            guard t > tolerance else { continue }
            let distance = abs(t - length)
            if distance <= tolerance, distance < (nearest?.distance ?? .infinity) {
                let hit = anchor + d * t
                let source = simd_distance(line.a, hit) < simd_distance(line.b, hit) ? line.a : line.b
                nearest = (distance, hit, source)
            }
        }
        guard let nearest else { return result }
        var aligned = result
        aligned.point = nearest.point
        aligned.guides = [(anchor, nearest.point), (nearest.source, nearest.point)]
        return aligned
    }

    private func add(_ entity: SketchEntity, editable: Bool = false) {
        remember()
        entities.append(entity)
        let index = entities.count - 1
        if constructionMode { construction.insert(index) }
        connect(index)
        editableIndex = editable ? index : nil
        entitiesChanged()
    }

    /// Wie bei Shapr3D bleiben gefangene Enden verbunden: Zusammenfallend mit gleichen Punkten anderer Elemente.
    private func connect(_ index: Int) {
        let points = entities[index].handlePoints
        for (k, p) in points.enumerated() {
            for other in entities.indices where other != index {
                if case .text = entities[other] { continue }
                if let j = entities[other].handlePoints.firstIndex(where: { simd_distance($0, p) < 1e-6 }) {
                    constraints.append(SketchConstraint(variant: .coincident(SketchPointRef(entity: other, index: j),
                                                                             SketchPointRef(entity: index, index: k))))
                    break
                }
            }
        }
    }

    /// Text am Pfad folgt der geänderten Kurve (SketchTextDeformHandles.swift), auch während des Ziehens.
    private func followTextPaths() {
        for update in textPathUpdates() { entities[update.index] = update.entity }
    }

    private func entitiesChanged() {
        inputFinished = false
        followTextPaths()
        let profile = entities.indices.filter { !construction.contains($0) }.map { entities[$0] }
        let found = findRegions(in: profile)
        regions = found.regions
        loops = found.loops
        snapIndex = SnapIndex(entities: entities, guides: modelGuides)
        inference = SketchInference(entities: entities, construction: construction, modelPoints: modelGuides.points)
        measureRefs = measureRefs.filter { entities.indices.contains($0.entity) }
        geometryRevision += 1
        changed()
    }

    func changed(publish: Bool = true) {
        // Verformungsmodus gilt nur für einen gewählten Text: sonst blieben die Textgriffe (Verschieben, Skalieren)
        // aller Texte ausgeblendet bzw. „Pfad wählen“ finge jedes Antippen ab
        if textDeformMode != nil, selectedTextIndex == nil { textDeformMode = nil }
        updateLabel()
        // Panel-Wertfelder folgen dem Stift auch ohne veröffentlichte Änderung
        options.noteLive(clickKind != nil ? clickLiveValues : [])
        if publish { revision += 1 }
    }

    private func updateLabel() {
        let label = currentLabel
        // @Published meldet jede Zuweisung, auch ohne Änderung
        if label != liveLabel { liveLabel = label }
    }

    private var currentLabel: String? {
        if clickKind != nil { return nil }
        if dragStart != nil {
            switch tool {
            case .polygon where generatedShape != nil:
                return generatedShape?.title
            case .polygon:
                return "\(polygonSides) Seiten"
            case .spline:
                return splineInput == .points ? "\(splinePoints.count + 1) Punkte" : nil
            default:
                if let circleInference { return circleInference.label }
                return activeSnap?.kind.map { "Fang: \($0.rawValue)" }
            }
        }
        if tool == .offset, offsetTarget != nil {
            return "Versatz \(LengthUnit.current.format(offsetDistance))"
        } else if !splinePoints.isEmpty {
            return "Spline, \(splinePoints.count) Punkte"
        } else if !regions.isEmpty {
            return regions.count == 1 ? "1 geschlossener Bereich" : "\(regions.count) geschlossene Bereiche"
        } else {
            return nil
        }
    }
}

// MARK: Zugang für Erweiterungen in anderen Dateien (Spline-Werkzeuge, Rahmen- und Lassoauswahl)

extension SketchController {
    /// Neues Element wie beim Zeichnen anlegen (Rückgängig, Konstruktionsmodus, Verbinden mit Nachbarn).
    func appendEntity(_ entity: SketchEntity, editable: Bool = false) {
        add(entity, editable: editable)
    }

    /// Element ersetzen und die Einschränkungen übernehmen, als ein Schritt zum Rückgängigmachen.
    func replaceElement(at index: Int, with entity: SketchEntity, constraints updated: [SketchConstraint]) {
        guard entities.indices.contains(index) else { return }
        remember()
        entities[index] = entity
        constraints = updated
        editableIndex = nil
        selection = []
        entitiesChanged()
    }

    /// Spline-Tangentengriffe (SketchSplineHandles.swift): Element beim Ziehen ersetzen, Auswahl bleibt.
    /// begin merkt den Stand für Rückgängig, final baut Bereiche und Fang neu auf.
    func setDraggedElement(_ entity: SketchEntity, at index: Int, begin: Bool, final: Bool) {
        guard entities.indices.contains(index) else { return }
        if begin { remember() }
        entities[index] = entity
        if final {
            entitiesChanged()
        } else {
            followTextPaths()
            changed(publish: false)
        }
    }

    /// Radiusgriff an Bogen und Kreis (SketchArcHandle.swift): Maß am Element beim Ziehen ändern wie beim Eintippen
    /// (changeEntityDimension), aber ohne Rückgängig-Schritt je Bild: begin legt einmal den Stand vor dem Ziehen ab,
    /// spätere Aufrufe keinen. Ein festes Maß gleicher Art zieht mit. false = Wert nicht erreichbar, Maße wie vorher.
    func dragEntityDimension(_ kind: SketchDimension.Kind, of index: Int, to value: Double, begin: Bool) -> Bool {
        guard entities.indices.contains(index), value.isFinite, value > 0 else { return false }
        let undoBeforeBegin = undoMark()
        if begin { remember() }
        let savedUndo = undoStack
        let beforeConstraints = constraints, beforeEntities = entities
        let fixed = constraints.firstIndex { constraint in
            guard !constraint.isSuspended, let owner = fixedEntityKind(of: constraint) else { return false }
            return owner.entity == index && owner.kind == kind
        }
        if let fixed { constraints[fixed] = constraints[fixed].withDimensionValue(value) }
        changeEntityDimension(kind, of: index, to: value)
        undoStack = savedUndo
        let target: Double = kind == .diameter ? value / 2 : value
        var reached = false
        if entities.indices.contains(index), case .circle(_, let radius) = entities[index].constraintCurve(0) {
            reached = abs(radius - target) <= 1e-5 * max(1, target)
        }
        if !reached {
            entities = beforeEntities
            constraints = beforeConstraints
            if begin { rollBackUndo(undoBeforeBegin) }
            entitiesChanged()
        }
        return reached
    }

    /// Rahmen- bzw. Lassoauswahl: Elemente zur Auswahl hinzufügen (wie mehrmals Antippen).
    func addToSelection(_ refs: [SketchRef]) {
        for ref in refs where !selection.contains(ref) { selection.append(ref) }
        editableIndex = selection.count == 1 ? selection[0].entity : nil
        notice = nil
        changed()
    }
}

// MARK: Zugang für das Schneiden (SketchCut.swift)

extension SketchController {
    /// Fangpunkt (Ende, Mitte, Schnittpunkt …) für „Teilen an Punkt“ mit dem Finger, ohne Fanghinweise zu ändern.
    func cutSnapPoint(_ p: Point2, tolerance: Double) -> Point2 {
        let kinds: Set<SnapKind> = snapKinds.subtracting([.angle, .grid])
        return snapIndex.snap(p, tolerance: tolerance * Self.snapSensitivity, kinds: kinds, extra: marks,
                              gridStep: gridStep).point
    }

    /// Stand vor dem Schneiden merken (ein Rückgängig-Schritt, auch für einen ganzen Wisch).
    func rememberForCut() { remember() }

    /// Gemerkten Stand wiederherstellen und verwerfen (Schneiden ging nicht).
    func revertCut() {
        if let snapshot = undoStack.popLast() { restore(snapshot) }
    }

    /// Element, dessen Kurve dem Punkt am nächsten liegt (höchstens tolerance entfernt).
    func cutTarget(near p: Point2, tolerance: Double, among candidates: [Int]? = nil) -> Int? {
        nearestEntity(to: p, tolerance: tolerance, among: candidates)
    }

    /// Element durch Teile ersetzen (mit Nachbarn verbunden, Konstruktionsart bleibt). Liefert den ersten neuen Index.
    @discardableResult
    func replaceForCut(_ index: Int, with pieces: [SketchEntity]) -> Int {
        replaceEntity(index, with: pieces)
    }

    /// Nach dem Schneiden: Bereiche und Fang neu aufbauen.
    func finishCut() { entitiesChanged() }

    /// Spur des laufenden Wischens beim Beschneiden (der Viewport zeichnet sie dünn rot).
    var cutTrace: [Point2] {
        tool == .trim && dragStart != nil && strokeSamples.count >= 2 ? strokeSamples : []
    }
}

// MARK: Werkzeuge nach Fusion 360 (Langloch, Verlängern, Unterbrechen, Spiegeln, Muster)

extension SketchController {
    /// Vorschau des zweiten Schritts (Kreis durch 3 Punkte, Langloch).
    private func stepPreview(base: (start: Point2, end: Point2), current: Point2) -> [SketchEntity]? {
        switch tool {
        case .circle where circleMode == .threePoint:
            return SketchShapes.circle(through: base.start, current, base.end).map { [$0] }
        case .slot:
            return slotEntities(base: base, through: current)
        default:
            return nil
        }
    }

    func slotEntities(base: (start: Point2, end: Point2), through p: Point2) -> [SketchEntity]? {
        let half = SketchShapes.slotHalfWidth(base.start, base.end, through: p)
        guard let centers = SketchShapes.slotCenters(base.start, base.end, half: half, mode: slotMode) else { return nil }
        return SketchShapes.slot(centers.0, centers.1, half: half)
    }

    /// Mehrere Elemente als ein Schritt (ein Rückgängig).
    private func addGroup(_ shapes: [SketchEntity], keepConstruction source: [Int]? = nil) {
        guard !shapes.isEmpty else { return }
        remember()
        // Kopierter Text am Pfad folgt der mitkopierten Kurve, nicht dem Original (SketchTextPathLink.swift)
        let linked: [SketchEntity] = source.map {
            SketchTextPathLink.relinkedCopies(shapes, sources: $0, first: entities.count)
        } ?? shapes
        for (k, shape) in linked.enumerated() {
            entities.append(shape)
            let index = entities.count - 1
            let fromConstruction = source.map { construction.contains($0[k]) } ?? constructionMode
            if fromConstruction { construction.insert(index) }
            connect(index)
        }
        editableIndex = nil
        entitiesChanged()
    }

    /// Linienende antippen: bis zur nächsten Kurve in Verlängerung.
    func extendLine(at p: Point2, tolerance: Double) {
        guard let index = nearestEntity(to: p, tolerance: tolerance) else {
            notice = "Linie nahe dem Ende antippen, das verlängert werden soll."
            return
        }
        guard case .line = entities[index] else {
            notice = "Verlängern geht mit einzelnen Linien (Rechtecke vorher mit „Unterbrechen“ teilen)."
            return
        }
        let cutters = entities.indices.filter { $0 != index }.flatMap { entities[$0].trimPrimitives }
        guard let longer = SketchTrim.extend(entities[index], at: p, cutters: cutters) else {
            notice = "In dieser Richtung liegt keine Kurve, bis zu der verlängert werden kann."
            return
        }
        remember()
        replaceEntity(index, with: [longer])
        notice = nil
        entitiesChanged()
    }

    /// Kurve an den Schnittpunkten um die angetippte Stelle teilen (nichts wird gelöscht).
    func breakCurve(at p: Point2, tolerance: Double) {
        guard let index = nearestEntity(to: p, tolerance: tolerance) else { return }
        remember()
        var target = index
        if let lines = entities[index].exploded {
            let first = replaceEntity(index, with: lines)
            target = nearestEntity(to: p, tolerance: .infinity, among: Array(first..<entities.count)) ?? first
        }
        let cutters = entities.indices.filter { $0 != target }.flatMap { entities[$0].trimPrimitives }
        guard let pieces = SketchTrim.split(entities[target], at: p, cutters: cutters), pieces.count >= 2 else {
            if let snapshot = undoStack.popLast() { restore(snapshot) }
            notice = "Ellipsen, Splines und Text lassen sich nicht unterbrechen."
            return
        }
        replaceEntity(target, with: pieces)
        notice = "In \(pieces.count) Stücke geteilt – einzeln wählbar, verlängerbar und bemaßbar."
        entitiesChanged()
    }

    // MARK: Spiegeln und Muster

    /// Spiegelachse: die zuletzt gewählte Linie.
    private var mirrorAxis: (ref: SketchCurveRef, a: Point2, b: Point2)? {
        guard case .curve(let ref)? = selection.last, entities.indices.contains(ref.entity),
              case .line(let a, let b) = entities[ref.entity].constraintCurve(ref.index),
              simd_distance(a, b) > 1e-9 else { return nil }
        return (ref, a, b)
    }

    /// Elemente, die gespiegelt bzw. vervielfältigt werden (ohne Achse bzw. Mittelpunkt).
    /// Auch für die Abstandspfeile des Rechteckmusters (PatternSpacingHandles.swift)
    var transformSources: [Int] {
        var refs = selection
        switch tool {
        case .mirror:
            if mirrorAxis != nil { refs.removeLast() }
        case .circPattern:
            if case .point? = refs.last { refs.removeLast() }
        default:
            break
        }
        var seen = Set<Int>()
        return refs.map(\.entity).filter { entities.indices.contains($0) && seen.insert($0).inserted }
    }

    /// Mitte des Kreismusters: zuletzt gewählter Punkt, sonst der Ursprung der Skizze.
    private var patternCenter: Point2 {
        if case .point(let ref)? = selection.last, let p = ConstraintSolver.point(ref, entities) { return p }
        return .zero
    }

    /// Neue Elemente des Spiegelns bzw. Musters mit ihrem Ursprungselement.
    private var transformCopies: [(source: Int, entity: SketchEntity)] {
        let sources = transformSources
        guard !sources.isEmpty else { return [] }
        switch tool {
        case .mirror:
            guard let axis = mirrorAxis else { return [] }
            return sources.compactMap { index in
                entities[index].mirrored(through: axis.a, direction: axis.b - axis.a).map { (source: index, entity: $0) }
            }
        case .rectPattern:
            var result: [(source: Int, entity: SketchEntity)] = []
            for row in 0..<max(patternRows, 1) {
                for column in 0..<max(patternColumns, 1) where row != 0 || column != 0 {
                    let offset = Point2(Double(column) * patternSpacingX, Double(row) * patternSpacingY)
                    result += sources.map { (source: $0, entity: entities[$0].translated(by: offset)) }
                }
            }
            return result
        case .circPattern:
            let count = max(circularCount, 2)
            let full = abs(abs(circularAngle) - 360) < 1e-9
            let step = (circularAngle * .pi / 180) / Double(full ? count : count - 1)
            let center = patternCenter
            var result: [(source: Int, entity: SketchEntity)] = []
            for k in 1..<count {
                result += sources.compactMap { index in
                    entities[index].rotated(about: center, by: step * Double(k)).map { (source: index, entity: $0) }
                }
            }
            return result
        default:
            return []
        }
    }

    /// Vorschau der Kopien (gestrichelt wie die übrige Eingabe).
    var transformPreview: [SketchEntity] { transformCopies.map(\.entity) }

    /// Was beim Spiegeln bzw. Muster gerade gewählt ist (für die Karte).
    var transformStatus: String {
        let count = transformSources.count
        switch tool {
        case .mirror:
            if count == 0 { return "Elemente antippen, zuletzt die Spiegellinie" }
            return mirrorAxis == nil ? "\(count) gewählt – jetzt die Spiegellinie antippen"
                : "\(count) Element\(count == 1 ? "" : "e") an der Linie gespiegelt (Vorschau)"
        case .circPattern:
            if count == 0 { return "Elemente antippen, zuletzt den Mittelpunkt (sonst Ursprung)" }
            if case .point? = selection.last { return "\(count) gewählt, um den gewählten Punkt" }
            return "\(count) gewählt, um den Ursprung – Punkt antippen für eine andere Mitte"
        default:
            return count == 0 ? "Elemente antippen" : "\(count) gewählt"
        }
    }

    var canApplyTransform: Bool { !transformCopies.isEmpty }

    /// Spiegeln bzw. Muster übernehmen.
    func applyTransform() {
        let copies = transformCopies
        guard !copies.isEmpty else {
            notice = transformStatus
            return
        }
        addGroup(copies.map(\.entity), keepConstruction: copies.map(\.source))
        selection = []
        selectedMarks = []
        notice = "\(copies.count) Element\(copies.count == 1 ? "" : "e") erstellt."
        changed()
    }
}

// MARK: Zugang für die SolidCraft-Klickfolge (SketchCommit.swift)

extension SketchController {
    /// Stand vor einer neuen Form merken (ein Rückgängig-Schritt für die Form samt Bedingungen).
    func beginCommit() {
        remember()
    }

    /// Neues Element der Form anhängen: Konstruktion je nach Modus bzw. Linientyp, gleiche Punkte verbinden.
    @discardableResult
    func appendCommitted(_ entity: SketchEntity) -> Int {
        entities.append(entity)
        let index = entities.count - 1
        if constructionMode || options.lineType != .normal { construction.insert(index) }
        connect(index)
        return index
    }

    /// Bedingung aus dem Fang bzw. einem getippten Wert setzen. Doppelte fallen weg; eine schon erfüllte gilt sofort,
    /// sonst nur, wenn der Löser sie hält, ohne ältere Elemente (Index < lockBelow) zu bewegen.
    @discardableResult
    func addCommitConstraint(_ variant: SketchConstraint.Variant, expression: String? = nil, lockBelow: Int) -> Bool {
        guard !constraints.contains(where: { $0.variant == variant }) else { return false }
        var constraint = SketchConstraint(variant: variant)
        constraint.expression = expression
        constraints.append(constraint)
        // Eine nicht auflösbare Punktreferenz liefert einen leeren Residuenvektor.
        // Das darf nicht als bereits erfüllte Verbindung gelten: sonst erscheinen
        // Linien/Bögen verbunden, obwohl der Solver keine Bindung gespeichert hat.
        let values = ConstraintSolver.residual(constraint, entities)
        if values.isEmpty || !values.allSatisfy(\.isFinite) {
            constraints.removeLast()
            return false
        }
        let residual = values.reduce(0) { max($0, abs($1)) }
        if residual < 1e-6 { return true }
        let old = Set(entities.indices.filter { $0 < lockBelow })
        if let solved = ConstraintSolver.solve(entities, constraints: constraints, locked: old) {
            entities = solved
            return true
        }
        constraints.removeLast()
        return false
    }

    /// Form fertig: Bereiche und Fang neu aufbauen; editable = Element, dessen Maße danach änderbar sind.
    func finishCommit(editable: Int?) {
        editableIndex = editable
        selection = []
        entitiesChanged()
    }

    /// Gelöste Geometrie der Form übernehmen (Tangentenkreis aus dem Löser).
    func replaceCommitted(_ solved: [SketchEntity]) {
        guard solved.count == entities.count else { return }
        entities = solved
    }

    /// Form verwerfen (z. B. kein Tangentenkreis möglich): Stand vor beginCommit wiederherstellen.
    func revertCommit() {
        if let snapshot = undoStack.popLast() { restore(snapshot) }
    }

    /// Text für ein Wertfeld aus einem Zahlenwert (Länge in der Projekteinheit, Winkel in Grad).
    static func liveText(_ value: Double, key: String) -> String {
        switch key {
        case "Winkel", "Bogenwinkel", "Seiten":
            return value.formatted(.number.precision(.fractionLength(0...4)).grouping(.never))
        default:
            return LengthUnit.current.number(value)
        }
    }
}

// MARK: - Verformen bzw. Pfad: Fertig und Abbrechen

// Kai: „Beim Ausrichten am Pfad reagieren Abbrechen/Fertig nicht.“ Die Knöpfe unten schlossen nur die laufende
// Zeicheneingabe ab und wussten nichts vom Verformungsmodus. Jetzt gilt bei aktivem Modus (Pfad wählen, Am Pfad,
// Frei transformieren …): „Fertig“ übernimmt und beendet den Modus, „Abbrechen“ stellt den Stand beim Einschalten
// wieder her (auch einen per Bogen-Vorlage angelegten Hilfsbogen) und beendet den Modus. Der Text bleibt gewählt.
extension SketchController {
    /// Haken in textDeformMode.didSet: Ausgangsstand merken bzw. verwerfen.
    fileprivate func textDeformModeChanged(from old: SketchTextDeformMode?) {
        if textDeformMode == nil {
            textDeformSession = nil
        } else if old == nil, textDeformSession == nil {
            beginTextDeformSession()
        }
    }

    /// Ausgangsstand für „Abbrechen“ merken (vor der Bogen-Vorlage schon vor dem Anlegen des Hilfsbogens).
    func beginTextDeformSession() {
        let snapshot = Snapshot(entities: entities, constraints: constraints, construction: construction,
                                chainStart: chainStart, chainEnd: chainEnd)
        textDeformSession = (snapshot, undoStack.count, selectedTextIndex)
    }

    /// Ausgangsstand verwerfen, wenn danach doch kein Modus aktiv wurde (Bogen-Vorlage nicht möglich).
    func dropTextDeformSessionIfIdle() {
        if textDeformMode == nil { textDeformSession = nil }
    }

    /// „Fertig“: Verformung bzw. Pfad-Ausrichtung übernehmen, Modus beenden, Text bleibt gewählt.
    func finishTextDeform() {
        let index = selectedTextIndex ?? textDeformSession?.text
        cancelTextDeformDrag()
        textDeformMode = nil
        if let index, sketchText(at: index) != nil, selectedTextIndex != index { selectText(at: index) }
        notice = nil
        changed()
    }

    /// „Abbrechen“: alles seit dem Einschalten des Modus verwerfen (ohne Zwischenschritte im Rückgängig-Stapel),
    /// Modus beenden, Text bleibt gewählt.
    func cancelTextDeform() {
        textDeformDrag = nil
        guard let session = textDeformSession else {
            textDeformMode = nil
            changed()
            return
        }
        let index = session.text ?? selectedTextIndex
        textDeformSession = nil
        textDeformMode = nil
        if undoStack.count > session.undoCount { undoStack.removeLast(undoStack.count - session.undoCount) }
        restore(session.snapshot)
        if let index, sketchText(at: index) != nil { selectText(at: index) }
        notice = nil
        changed()
    }
}

// MARK: - Verweise einzeln umschreiben (C7, Build 41)

extension SketchConstraint {
    /// Wie remapped, aber je Punkt- bzw. Kurvenverweis (z. B. Rechteckkante k → eigene Linie). nil, wenn ein
    /// Verweis wegfällt.
    fileprivate func remappedRefs(point p: (SketchPointRef) -> SketchPointRef?,
                                  curve c: (SketchCurveRef) -> SketchCurveRef?) -> SketchConstraint? {
        let v: Variant?
        switch variant {
        case .parallel(let a, let b): v = c(a).flatMap { a in c(b).map { .parallel(a, $0) } }
        case .perpendicular(let a, let b): v = c(a).flatMap { a in c(b).map { .perpendicular(a, $0) } }
        case .tangent(let a, let b, let o): v = c(a).flatMap { a in c(b).map { .tangent(a, $0, outside: o) } }
        case .coincident(let a, let b): v = p(a).flatMap { a in p(b).map { .coincident(a, $0) } }
        case .pointOnCurve(let a, let b): v = p(a).flatMap { a in c(b).map { .pointOnCurve(a, $0) } }
        case .midpoint(let a, let b): v = p(a).flatMap { a in c(b).map { .midpoint(a, $0) } }
        case .concentric(let a, let b): v = c(a).flatMap { a in c(b).map { .concentric(a, $0) } }
        case .horizontal(let a): v = c(a).map { .horizontal($0) }
        case .vertical(let a): v = c(a).map { .vertical($0) }
        case .horizontalPoints(let a, let b): v = p(a).flatMap { a in p(b).map { .horizontalPoints(a, $0) } }
        case .verticalPoints(let a, let b): v = p(a).flatMap { a in p(b).map { .verticalPoints(a, $0) } }
        case .equalLength(let a, let b): v = c(a).flatMap { a in c(b).map { .equalLength(a, $0) } }
        case .equalRadius(let a, let b): v = c(a).flatMap { a in c(b).map { .equalRadius(a, $0) } }
        case .equalAngle(let a, let b, let m): v = c(a).flatMap { a in c(b).map { .equalAngle(a, $0, mirrored: m) } }
        case .symmetric(let a, let b, let axis):
            v = p(a).flatMap { a in p(b).flatMap { b in c(axis).map { .symmetric(a, b, axis: $0) } } }
        case .lock(let a, let at): v = p(a).map { .lock($0, at: at) }
        case .distance(let a, let b, let value): v = p(a).flatMap { a in p(b).map { .distance(a, $0, value: value) } }
        case .pointLineDistance(let a, let b, let value):
            v = p(a).flatMap { a in c(b).map { .pointLineDistance(a, $0, value: value) } }
        case .angle(let a, let b, let degrees): v = c(a).flatMap { a in c(b).map { .angle(a, $0, degrees: degrees) } }
        case .radius(let a, let value, let diameter): v = c(a).map { .radius($0, value: value, diameter: diameter) }
        }
        let suspended = isSuspended, expression = expression
        return v.map { variant -> SketchConstraint in
            var constraint = SketchConstraint(variant: variant)
            constraint.isSuspended = suspended
            constraint.expression = expression
            return constraint
        }
    }
}

// MARK: - Auswahl als Ganzes verschieben, drehen, skalieren (SketchSelectionTransform.swift, Build 68)

extension SketchController {
    /// Elemente und Bedingungen beim Ziehen am Auswahlrahmen ersetzen. begin merkt den Stand für Rückgängig,
    /// final baut Bereiche und Fang neu auf (Auswahl bleibt, ungültige Punktverweise fallen weg).
    func setTransformedSelection(_ newEntities: [SketchEntity], constraints newConstraints: [SketchConstraint],
                                 begin: Bool, final: Bool) {
        if begin { remember() }
        entities = newEntities
        constraints = newConstraints
        if final {
            selection = selection.filter { ref in
                guard entities.indices.contains(ref.entity) else { return false }
                if case .point(let point) = ref { return point.index < entities[ref.entity].handlePoints.count }
                return true
            }
            entitiesChanged()
        } else {
            followTextPaths()
            changed(publish: false)
        }
    }

    /// Maße innerhalb der Gruppe mitskalieren (Abstände, Radien; Winkel bleiben). Eine Formel passt danach
    /// nicht mehr und wird zum festen Wert.
    func scaledSelectionConstraints(_ all: [SketchConstraint], moving: Set<Int>, by factor: Double) -> [SketchConstraint] {
        all.map { constraint -> SketchConstraint in
            guard constraint.entities.allSatisfy({ moving.contains($0) }) else { return constraint }
            switch constraint.variant {
            case .distance, .pointLineDistance, .radius:
                guard let value = constraint.dimensionValue else { return constraint }
                var scaled = constraint.withDimensionValue(value * factor)
                scaled.expression = nil
                scaled.isSuspended = constraint.isSuspended
                return scaled
            default:
                return constraint
            }
        }
    }

    /// Gruppe um center drehen. Waagerecht/Senkrecht bleiben nur bei Vierteldrehungen (und tauschen bei 90°).
    /// Ein Rechteck, das schräg wird, ist danach ein geschlossener Linienzug mit drei Senkrecht-Bedingungen;
    /// bleibt es achsparallel, wandern Ecken- und Kantenverweise zur neuen Lage.
    func rotatedSelection(_ base: [SketchEntity], constraints all: [SketchConstraint], moving: [Int],
                          about center: Point2, by angle: Double)
        -> (entities: [SketchEntity], constraints: [SketchConstraint]) {
        let movingSet = Set(moving)
        var result = base
        var converted: Set<Int> = []
        /// Rechteck bleibt Rechteck: alte Ecke k → neue Ecke
        var cornerMap: [Int: [Int]] = [:]
        let c = cos(angle), s = sin(angle)
        func turn(_ q: Point2) -> Point2 {
            let v = q - center
            return center + Point2(c * v.x - s * v.y, s * v.x + c * v.y)
        }
        for index in moving where base.indices.contains(index) {
            let turned = Self.rotatedEntity(base[index], about: center, by: angle)
            if case .rectangle = base[index] {
                if case .polyline = turned {
                    converted.insert(index)
                } else if case .rectangle = turned {
                    let oldCorners = Array(base[index].handlePoints.prefix(4)).map(turn)
                    let newCorners = Array(turned.handlePoints.prefix(4))
                    if oldCorners.count == 4, newCorners.count == 4 {
                        cornerMap[index] = oldCorners.map { p in
                            newCorners.indices.min { simd_distance(newCorners[$0], p) < simd_distance(newCorners[$1], p) } ?? 0
                        }
                    }
                }
            }
            result[index] = turned
        }
        let quarter = (angle / (.pi / 2)).rounded()
        let isQuarter = abs(angle - quarter * .pi / 2) < 1e-9
        let swaps = isQuarter && Int(quarter) % 2 != 0
        func point(_ ref: SketchPointRef) -> SketchPointRef? {
            if converted.contains(ref.entity) { return ref.index < 4 ? ref : nil }
            if let map = cornerMap[ref.entity], ref.index < 4, map.indices.contains(ref.index) {
                return SketchPointRef(entity: ref.entity, index: map[ref.index])
            }
            return ref
        }
        func curve(_ ref: SketchCurveRef) -> SketchCurveRef? {
            guard let map = cornerMap[ref.entity], map.count == 4 else { return ref }
            let k = ((ref.index % 4) + 4) % 4
            let a = map[k], b = map[(k + 1) % 4]
            return SketchCurveRef(entity: ref.entity, index: b == (a + 1) % 4 ? a : b)
        }
        var updated: [SketchConstraint] = []
        for constraint in all {
            guard constraint.entities.allSatisfy({ movingSet.contains($0) }) else {
                updated.append(constraint)
                continue
            }
            var changedConstraint = constraint
            switch constraint.variant {
            case .horizontal(let a):
                guard isQuarter else { continue }
                if swaps { changedConstraint.variant = .vertical(a) }
            case .vertical(let a):
                guard isQuarter else { continue }
                if swaps { changedConstraint.variant = .horizontal(a) }
            case .horizontalPoints(let a, let b):
                guard isQuarter else { continue }
                if swaps { changedConstraint.variant = .verticalPoints(a, b) }
            case .verticalPoints(let a, let b):
                guard isQuarter else { continue }
                if swaps { changedConstraint.variant = .horizontalPoints(a, b) }
            default:
                break
            }
            if converted.isEmpty, cornerMap.isEmpty {
                updated.append(changedConstraint)
            } else if let remapped = changedConstraint.remappedRefs(point: point, curve: curve) {
                updated.append(remapped)
            }
        }
        for index in converted.sorted() {
            for k in 0..<3 {
                updated.append(SketchConstraint(variant: .perpendicular(SketchCurveRef(entity: index, index: k),
                                                                        SketchCurveRef(entity: index, index: k + 1))))
            }
        }
        return (result, updated)
    }
}

// MARK: - Build 96 (Kai): geschlossene Formen automatisch bemaßen und festlegen

extension SketchController {
    /// Rechteck: X aus Konstruktionslinien (Mittelpunkt sichtbar), Breite und Höhe bemaßt, Lage fixiert.
    /// Build 101 (Kai): Rechteck nicht mehr automatisch verankern/bemaßen – nur das X aus Konstruktionslinien
    /// (Mittelpunkt sichtbar und fangbar). Danach ist es gewählt: Rahmen mit Griffen zum Verschieben, Drehen,
    /// Skalieren und Neigen; das Schloss am Rahmen verankert es.
    fileprivate func autoDefineRectangle(_ index: Int) {
        guard entities.indices.contains(index) else { return }
        let corners = Array(entities[index].handlePoints.prefix(4))
        guard corners.count == 4 else { return }
        let before = constructionMode
        constructionMode = true
        add(.line(corners[0], corners[2]))
        add(.line(corners[1], corners[3]))
        constructionMode = before
        editableIndex = index
        entitiesChanged()
        selectFigureAfterDrawing(index)
    }

    /// Neu gezeichnete Form wählen und ins Pfeil-Werkzeug wechseln, damit der Griffrahmen sofort da ist.
    fileprivate func selectFigureAfterDrawing(_ index: Int) {
        guard entities.indices.contains(index) else { return }
        let figure = figureEntities(of: index)
        tool = .select
        selection = figure.flatMap { entity -> [SketchRef] in
            let count = max(entities[entity].curveCount, 1)
            return (0..<count).map { .curve(SketchCurveRef(entity: entity, index: $0)) }
        }
        notice = "Gewählt – Kreuz verschiebt, Ecke oben rechts skaliert, Ecke oben links neigt, Griff oben dreht, Schloss verankert."
    }

    /// Linienzug mit dem Stift geschlossen: alle Seiten bemaßen, Winkel zwischen schrägen Seiten festhalten und
    /// den Startpunkt fixieren – so lässt sich die Form nicht mehr verziehen. Maße stehen außen (placedOutside).
    /// Build 101: geschlossener Linienzug – nicht mehr automatisch festgelegt, sondern gewählt (Griffrahmen).
    fileprivate func autoDefineClosedChain(endingAt last: Int) {
        guard entities.indices.contains(last) else { return }
        selectFigureAfterDrawing(last)
    }

    /// Zusammenhängende Form: Elemente, die über gemeinsame Endpunkte bzw. „Zusammenfallend“ verbunden sind
    /// (z. B. die vier Linien eines gezeichneten Vierecks samt Diagonalen).
    func figureEntities(of start: Int) -> [Int] {
        guard entities.indices.contains(start) else { return [] }
        func ends(_ i: Int) -> [Point2] {
            switch entities[i] {
            case .line(let a, let b): return [a, b]
            case .arc(let a, _, let b): return [a, b]
            case .polyline(let points, _): return points
            case .rectangle: return Array(entities[i].handlePoints.prefix(4))
            case .spline(let points, _, _, _): return [points.first, points.last].compactMap { $0 }
            default: return []
            }
        }
        var group: Set<Int> = [start]
        var frontier = [start]
        while let current = frontier.popLast() {
            let mine = ends(current)
            for other in entities.indices where !group.contains(other) {
                if case .text = entities[other] { continue }
                let theirs = ends(other)
                let touches = mine.contains { p in theirs.contains { simd_distance($0, p) < 1e-6 } }
                let tied = constraints.contains { constraint in
                    if case .coincident(let a, let b) = constraint.variant {
                        return (a.entity == current && b.entity == other) || (b.entity == current && a.entity == other)
                    }
                    return false
                }
                if touches || tied {
                    group.insert(other)
                    frontier.append(other)
                }
            }
            if group.count > 400 { break }
        }
        return group.sorted()
    }

    /// Build 101: Schloss am Rahmen – Form verankern (alle Eckpunkte fest) bzw. lösen.
    func toggleSelectionLock() {
        guard let indices = transformSelectionIndices else { return }
        let group = Set(constraintGroup(of: indices))
        let locks = constraints.filter { constraint in
            if case .lock = constraint.variant { return constraint.entities.contains { group.contains($0) } }
            return false
        }
        remember()
        if !locks.isEmpty {
            let removed = Set(locks)
            constraints.removeAll { removed.contains($0) }
            notice = "Gelöst – die Form lässt sich wieder verschieben, drehen und skalieren."
        } else {
            var candidates: [SketchConstraint.Variant] = []
            for entity in group.sorted() where entities.indices.contains(entity) && !construction.contains(entity) {
                for (k, point) in entities[entity].handlePoints.enumerated() {
                    if case .rectangle = entities[entity], k > 3 { continue }
                    candidates.append(.lock(SketchPointRef(entity: entity, index: k), at: point))
                }
            }
            addIndependentConstraints(candidates)
            notice = "Verankert – Schloss am Rahmen nochmal antippen zum Lösen."
        }
        entitiesChanged()
        changed()
    }

    /// Ist die gewählte Form verankert? (Schloss-Symbol geschlossen)
    var selectionIsAnchored: Bool {
        guard let indices = transformSelectionIndices else { return false }
        let group = Set(constraintGroup(of: indices))
        return constraints.contains { constraint in
            if case .lock = constraint.variant { return constraint.entities.contains { group.contains($0) } }
            return false
        }
    }

    /// Build 101: Neigen (Scheren) waagrecht um factor: x' = x + factor · (y − Bezugshöhe).
    func shearedSelection(_ base: [SketchEntity], constraints all: [SketchConstraint], moving: [Int],
                          baseline: Double, by factor: Double) -> (entities: [SketchEntity], constraints: [SketchConstraint]) {
        let movingSet = Set(moving)
        var result = base
        var converted: Set<Int> = []
        let f: (Point2) -> Point2 = { p in Point2(p.x + factor * (p.y - baseline), p.y) }
        for index in moving where base.indices.contains(index) {
            if case .text = base[index] { continue }
            // rotation ≠ 0 erzwingt beim Rechteck den Linienzug (geschert ist es kein Rechteck mehr)
            if let mapped = base[index].mapped(f, rotation: 0.123) {
                if case .rectangle = base[index] { converted.insert(index) }
                result[index] = mapped
            }
        }
        func point(_ ref: SketchPointRef) -> SketchPointRef? {
            if converted.contains(ref.entity) { return ref.index < 4 ? ref : nil }
            return ref
        }
        var updated: [SketchConstraint] = []
        for constraint in all {
            guard constraint.entities.contains(where: { movingSet.contains($0) }) else {
                updated.append(constraint)
                continue
            }
            // Scheren erhält nur Lage-Beziehungen; Maße, Winkel, Senkrechte usw. der Form gelten danach nicht mehr
            switch constraint.variant {
            case .coincident, .horizontal, .horizontalPoints:
                if let remapped = constraint.remappedRefs(point: point, curve: { $0 }) { updated.append(remapped) }
            default:
                continue
            }
        }
        return (result, updated)
    }

    /// Bedingungen nur übernehmen, wenn sie die Form weiter bestimmen (Rang steigt) – keine doppelten oder
    /// widersprüchlichen Maße (z. B. bei waagerechten/senkrechten Seiten reichen zwei Maße fürs Rechteck).
    fileprivate func addIndependentConstraints(_ candidates: [SketchConstraint.Variant]) {
        var rank = ConstraintSolver.constraintRank(entities, constraints: constraints)?.rank ?? 0
        for variant in candidates where !constraints.contains(where: { $0.variant == variant }) {
            constraints.append(SketchConstraint(variant: variant))
            guard let next = ConstraintSolver.constraintRank(entities, constraints: constraints),
                  next.rank > rank, next.satisfied else {
                constraints.removeLast()
                continue
            }
            rank = next.rank
        }
    }
}

// MARK: - Build 97 (Kai): Hilfslinie aus zwei Fangpunkten in eine echte Linie umwandeln

extension SketchController {
    /// Gewählte Hilfslinien (Verbindung der beiden Fangpunkte bzw. Mittelsenkrechte), sonst nil
    var selectedGuideLines: [[Point2]] {
        selectedMarks.compactMap { index -> [Point2]? in
            guard marks.indices.contains(index),
                  let guide = guideLines.first(where: { simd_distance($0.mark, marks[index]) < 1e-9 }) else { return nil }
            return guide.lines.first
        }
    }

    /// Mittelsenkrechte der gewählten Hilfslinie (zweite Linie des Hilfspaars)
    var selectedGuideBisectors: [[Point2]] {
        selectedMarks.compactMap { index -> [Point2]? in
            guard marks.indices.contains(index),
                  let guide = guideLines.first(where: { simd_distance($0.mark, marks[index]) < 1e-9 }),
                  guide.lines.count > 1 else { return nil }
            return guide.lines[1]
        }
    }

    /// Gewählte Hilfslinie(n) als Skizzenlinie übernehmen; bisector = die Mittelsenkrechte statt der Verbindung.
    func convertSelectedGuides(construction asConstruction: Bool, bisector: Bool = false) {
        let lines = (bisector ? selectedGuideBisectors : selectedGuideLines).filter { $0.count >= 2 }
        guard !lines.isEmpty else { return }
        let before = constructionMode
        constructionMode = asConstruction
        for line in lines where simd_distance(line[0], line[1]) > 1e-9 {
            add(.line(line[0], line[1]))
        }
        constructionMode = before
        selectedMarks = []
        notice = lines.count == 1 ? "Linie erstellt." : "\(lines.count) Linien erstellt."
        changed()
    }
}

// MARK: - Kurvenbrücke

// Build 129 (Kai, nach Shapr3D „Kurvenbrücke“): zwei gewählte Kurven an den nächstliegenden Enden mit einem weichen
// Spline verbinden, der an beiden Enden tangential anschließt (Richtung der Kurve setzt sich fort).
extension SketchController {
    /// Enden eines offenen Elements mit der Richtung, in die die Kurve dort hinausläuft.
    private func openEnds(_ index: Int) -> [(point: Point2, outward: Point2)] {
        guard entities.indices.contains(index) else { return [] }
        let segments = entities[index].openSegments
        guard let first = segments.first, let last = segments.last else { return [] }
        var ends: [(Point2, Point2)] = []
        let a = first.samples, b = last.samples
        if a.count >= 2, simd_distance(a[0], a[1]) > 1e-12 { ends.append((a[0], simd_normalize(a[0] - a[1]))) }
        if b.count >= 2, simd_distance(b[b.count - 1], b[b.count - 2]) > 1e-12 {
            ends.append((b[b.count - 1], simd_normalize(b[b.count - 1] - b[b.count - 2])))
        }
        return ends.map { (point: $0.0, outward: $0.1) }
    }

    var canBridgeCurves: Bool {
        let chosen = Array(Set(selection.compactMap { ref -> Int? in
            if case .curve(let c) = ref { return c.entity }
            return nil
        }))
        return chosen.count == 2 && chosen.allSatisfy { !openEnds($0).isEmpty }
    }

    func bridgeSelectedCurves() {
        let chosen = Array(Set(selection.compactMap { ref -> Int? in
            if case .curve(let c) = ref { return c.entity }
            return nil
        })).sorted()
        guard chosen.count == 2 else {
            notice = "Kurvenbrücke: genau zwei offene Kurven (Linie, Bogen, Spline) wählen."
            return
        }
        let endsA = openEnds(chosen[0]), endsB = openEnds(chosen[1])
        guard !endsA.isEmpty, !endsB.isEmpty else {
            notice = "Kurvenbrücke geht nur mit offenen Kurven (keine Kreise oder geschlossenen Formen)."
            return
        }
        var best: (a: (point: Point2, outward: Point2), b: (point: Point2, outward: Point2), d: Double)?
        for a in endsA {
            for b in endsB {
                let d = simd_distance(a.point, b.point)
                if d > 1e-9, d < (best?.d ?? .infinity) { best = (a, b, d) }
            }
        }
        guard let best else {
            notice = "Die Kurven berühren sich schon – nichts zu überbrücken."
            return
        }
        // Kubischer Kontroll-Spline: Pole in Austrittsrichtung, Länge ein Drittel des Abstands (weicher Übergang)
        let reach = best.d / 3
        let poles = [best.a.point, best.a.point + best.a.outward * reach,
                     best.b.point + best.b.outward * reach, best.b.point]
        add(.spline(points: poles, kind: .control, closed: false))
        clearSelection()
        notice = "Kurvenbrücke erstellt – Pole lassen sich wie bei jedem Spline verschieben."
    }
}

// MARK: - Text in Kurven umwandeln (Build 179)

extension SketchController {
    /// Kai: Buchstaben einer Schreibschrift laufen ineinander – „ich kann die nicht beschneiden … oder lösen“.
    /// Wie Illustrator „In Pfade umwandeln“: Aus dem Text werden gewöhnliche Linien und Kurven, die sich
    /// beschneiden, verschieben und löschen lassen. Inhalt und Schrift sind danach nicht mehr änderbar.
    func convertTextToCurves(at index: Int) {
        guard let text = sketchText(at: index) else { return }
        var pieces: [SketchEntity] = []
        for loop in text.loops {
            switch loop {
            case .chain(let segments):
                for segment in segments {
                    switch segment {
                    case .line(let a, let b):
                        if simd_distance(a, b) > 1e-9 { pieces.append(.line(a, b)) }
                    case .arc(let a, let m, let b):
                        pieces.append(.arc(start: a, mid: m, end: b))
                    case .bezier(let poles):
                        var k = 0
                        while k + 3 < poles.count {
                            let four: [Point2] = [poles[k], poles[k + 1], poles[k + 2], poles[k + 3]]
                            pieces.append(.spline(points: four, kind: .control, closed: false))
                            k += 3
                        }
                    case .bspline(let poles):
                        if poles.count >= 2 { pieces.append(.spline(points: poles, kind: .control, closed: false)) }
                    }
                }
            case .circle(let center, let radius):
                pieces.append(.circle(center: center, radius: radius))
            case .ellipse(let center, let radii):
                pieces.append(.ellipse(center: center, radii: radii))
            case .periodic(let points):
                pieces.append(.spline(points: points, kind: .control, closed: true))
            }
        }
        guard !pieces.isEmpty else {
            notice = "Dieser Text hat keine Umrisse."
            return
        }
        if textDeformMode != nil { textDeformMode = nil }
        remember()
        let wasConstruction = construction.contains(index)
        removeEntities([index])
        let first = entities.count
        entities.append(contentsOf: pieces)
        if wasConstruction {
            for k in first..<entities.count { construction.insert(k) }
        }
        entitiesChanged()
        notice = "Text in \(pieces.count) Kurven umgewandelt – jetzt lassen sich die Buchstaben beschneiden, verschieben "
            + "und löschen. Inhalt und Schrift sind nicht mehr änderbar (Rückgängig holt den Text zurück)."
    }
}
