import AVFoundation
import MetalKit
import SwiftUI

/// 3D-Ansicht. Finger navigieren (1 Finger drehen, 2 Finger verschieben, Pinch zoomen, tippen wählt).
/// Der Apple Pencil skizziert im Skizzenmodus; Ziehpfeile lassen sich mit Pencil und Finger ziehen.
struct Viewport: UIViewRepresentable {
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore
    @ObservedObject var sketch: SketchController

    final class Coordinator {
        var renderer: Renderer?
        var meshRevision = -1
        var selectionRevision = -1
        var commandID = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ViewportView {
        let view = ViewportView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.enableSetNeedsDisplay = true
        view.isPaused = true
        if let renderer = Renderer(view: view) {
            view.delegate = renderer
            view.renderer = renderer
            context.coordinator.renderer = renderer
            renderer.willDraw = { [weak view] in view?.syncIfNeeded() }
        }
        view.workspace = workspace
        // Das Werkzeugrad liegt als SwiftUI-Overlay über dem Viewport und erzeugt seine Haptik selbst.
        workspace.snapshot = { [weak view] size in view?.snapshot(size: size) }
        workspace.currentCamera = { [weak view] in view?.renderer?.camera }
        workspace.cameraMotion.view = view
        return view
    }

    func updateUIView(_ view: ViewportView, context: Context) {
        let coordinator = context.coordinator
        let renderer = coordinator.renderer
        if coordinator.meshRevision != model.revision {
            coordinator.meshRevision = model.revision
            renderer?.update(mesh: model.mesh)
            coordinator.selectionRevision = -1
        }
        if coordinator.selectionRevision != model.selectionRevision {
            coordinator.selectionRevision = model.selectionRevision
            renderer?.updateSelection(indices: model.selectionIndices, edges: model.edgeHighlight,
                                      tinted: model.selectionTintsBodies)
        }
        renderer?.displayMode = workspace.displayMode
        // Im Skizzenmodus flach: Parallelprojektion, kein Drehen
        let orthographic = workspace.isOrthographic || (sketch.isActive && !sketch.isChoosingPlane)
        if renderer?.camera.isOrthographic != orthographic {
            renderer?.camera.isOrthographic = orthographic
        }
        if coordinator.commandID != workspace.viewCommand.id {
            coordinator.commandID = workspace.viewCommand.id
            view.run(workspace.viewCommand.kind)
        }
        view.refresh()
    }
}

/// Ein Längenfang bleibt während des Ziehens derselbe Zustand, auch wenn sich der Fangpunkt bewegt.
enum SnapFeedbackIdentity {
    static func key(target: SnapTarget, label: String, point: Point2, ticks: Bool) -> String {
        if case .equalLength(let ref) = target { return "sc|equal|\(ref.entity)|\(ref.index)" }
        return ticks
            ? "sc|\(label)|\((point.x * 100).rounded())|\((point.y * 100).rounded())"
            : "sc|\(label)"
    }
}

enum SnapFeedbackSound {
    static func playsWhileMoving(for target: SnapTarget, equalLengthClick: Bool) -> Bool {
        if case .equalLength = target { return equalLengthClick }
        return false
    }
}

/// Verlängert eine aktive Objektfangspur exakt bis zu den sichtbaren Viewport-Rändern.
enum SketchGuideGeometry {
    static func clipped(_ guide: (Point2, Point2), projected: (CGPoint, CGPoint),
                        to rect: CGRect) -> [Point2]? {
        let local = guide.1 - guide.0
        let sx = Double(projected.1.x - projected.0.x)
        let sy = Double(projected.1.y - projected.0.y)
        let ax = Double(projected.0.x), ay = Double(projected.0.y)
        guard simd_length(local) > 1e-9, sx.isFinite, sy.isFinite,
              ax.isFinite, ay.isFinite, sx * sx + sy * sy > 1e-9 else { return nil }
        var parameters: [Double] = []
        if abs(sx) > 1e-9 {
            for x in [Double(rect.minX), Double(rect.maxX)] {
                let t = (x - ax) / sx
                let y = ay + t * sy
                if y >= Double(rect.minY) - 1e-6, y <= Double(rect.maxY) + 1e-6 { parameters.append(t) }
            }
        }
        if abs(sy) > 1e-9 {
            for y in [Double(rect.minY), Double(rect.maxY)] {
                let t = (y - ay) / sy
                let x = ax + t * sx
                if x >= Double(rect.minX) - 1e-6, x <= Double(rect.maxX) + 1e-6 { parameters.append(t) }
            }
        }
        parameters.sort()
        guard let first = parameters.first, let last = parameters.last, last - first > 1e-9 else { return nil }
        return [guide.0 + local * first, guide.0 + local * last]
    }

    /// Die Verbindung zweier gemerkter Punkte bleibt endlich; ihre Mittelsenkrechte läuft durch die ganze Ansicht.
    static func visiblePairLines(_ lines: [[Point2]], project: (Point2) -> CGPoint?,
                                 to rect: CGRect) -> [[Point2]] {
        guard lines.count > 1, lines[1].count == 2,
              let a = project(lines[1][0]), let b = project(lines[1][1]),
              let extended = clipped((lines[1][0], lines[1][1]), projected: (a, b), to: rect)
        else { return lines }
        var result = lines
        result[1] = extended
        return result
    }
}

final class ViewportView: MTKView {
    weak var renderer: Renderer?
    weak var workspace: Workspace?

    private var orbitGesture: UIPanGestureRecognizer?
    private var panGesture: UIPanGestureRecognizer?
    private var pinchGesture: UIPinchGestureRecognizer?
    private var tapGesture: UITapGestureRecognizer?
    /// Finger doppeltippen = Punkt merken (im Zeichenwerkzeug mit zeichnendem Finger aus)
    private var doubleTapGesture: UITapGestureRecognizer?
    private var undoGesture: UITapGestureRecognizer?
    private var redoGesture: UITapGestureRecognizer?
    private var sketchTouch: UITouch?
    private var handleDrag: HandleDragState?
    /// Netzstand, für den zuletzt geprüft wurde, ob die skalierte Auswahl noch ins Bild passt
    private var scaleViewRevision = -1
    /// Drehscheibe im Verschieben-Werkzeug
    private var ringDrag: RingDragState?
    /// Griff des Verschieben-Werkzeugs unter dem schwebenden Stift (TransformGizmo.swift)
    private var gizmoHover: GizmoPart?
    private let ringLabel = PaddedLabel()
    private let valueLabel = PaddedLabel()
    /// Build 105: Art der letzten Berührung (Punkt setzen nur mit dem Stift)
    private var lastTouchType: UITouch.TouchType = .direct
    /// Build 104: Griff, dessen Wert das Etikett gerade zeigt (für die Eingabe per Antippen)
    private var valueLabelHandle: (kind: HandleKind, value: Double)?
    /// Einrasthinweis am Stift (Endpunkt, Mittelpunkt …)
    private let snapHintLabel = PaddedLabel()
    /// SolidCraft: „H“/„V“ an der Mitte des Gummibands, wenn es genau waagerecht bzw. senkrecht liegt
    private let axisHintLabel = PaddedLabel()
    /// Zuletzt gesehene Zahl gesetzter Klickpunkte (leichter Klick je neuem Punkt)
    private var lastPlacedPointCount = 0
    private var lastSnapKey: String?
    private lazy var selectionFeedback = UISelectionFeedbackGenerator()
    private lazy var snapClickPlayer: AVAudioPlayer? = {
        guard let url = Bundle.main.url(forResource: "EqualLengthClick", withExtension: "wav") else { return nil }
        // Ein UI-Ton soll laufende Musik nicht unterbrechen und die Stummschaltung respektieren.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        guard let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.volume = 0.55
        player.prepareToPlay()
        return player
    }()
    private var canvasFeedbackStorage: UIFeedbackGenerator?
    /// Ab iPadOS 17.5: Haptik auch im Apple Pencil Pro
    @available(iOS 17.5, *)
    private var canvasFeedback: UICanvasFeedbackGenerator {
        if let existing = canvasFeedbackStorage as? UICanvasFeedbackGenerator { return existing }
        let generator = UICanvasFeedbackGenerator(view: self)
        canvasFeedbackStorage = generator
        return generator
    }
    private var planeLabels: [PaddedLabel] = []
    private var dimensionFields: [String: DimensionField] = [:]
    /// Wertfelder beim Zeichnen mit ungültig getipptem Wert (Kennung → getippter Text), rot bis neu getippt wird
    private var liveConflicts: [String: String] = [:]
    /// Bild kalibrieren mit dem Stift: Zug mit Lupe, der Punkt sitzt beim Absetzen
    private var calibrationTouch: UITouch?
    private var lastCalibrationPlacement = Date.distantPast
    private lazy var calibrationLoupe: CalibrationLoupe = {
        let loupe = CalibrationLoupe(frame: CGRect(x: 0, y: 0, width: 128, height: 128))
        loupe.isHidden = true
        self.addSubview(loupe)
        return loupe
    }()
    private var loupeImage: (file: String, image: UIImage)?
    /// Feste Maße, die als Schloss gezeigt werden und gerade aufgeklappt sind (bis die Eingabe endet)
    private var expandedDimensions: Set<String> = []
    /// Kleines Ziffernfeld am gerade bearbeiteten Maß (statt der Bildschirmtastatur, die die Maße verdeckt)
    private lazy var keypad: DimensionKeypad = {
        let keypad = DimensionKeypad()
        keypad.isHidden = true
        keypad.onKey = { [weak self] key in self?.keypadPressed(key) }
        self.addSubview(keypad)
        return keypad
    }()
    /// Kurzzeichen der Einschränkungen am Element
    private var badgeLabels: [PaddedLabel] = []
    /// Geladene Bilder (Canvas) je Datei
    private var canvasTextures: [String: MTLTexture] = [:]
    /// Bereichsfüllungen der aktuellen Skizze, neu berechnet nur bei geänderter Geometrie.
    private var sketchFillRevision = -1
    private var sketchFills: [[SIMD3<Float>]] = []
    private var needsSync = true
    /// Letzte Position des schwebenden Stifts (für Drücken/Doppeltippen ohne eigene Position)
    private var lastHoverLocation: CGPoint?
    private var squeezePaletteActive = false
    /// Punkt merken durch ruhiges Schweben (1 s)
    private var hoverDwell: DispatchWorkItem?
    private var hoverDwellOrigin: CGPoint?
    /// Skizzenebene per Tippen auf eine Fläche wechseln – verzögert, damit ein Doppeltippen (Punkt merken) sie
    /// nicht mit seinem ersten Tippen wechselt und dabei die Skizze leert
    private var pendingPlaneSwitch: DispatchWorkItem?
    /// Was der schwebende Stift im Modell treffen würde (Hervorhebung vor dem Antippen, wie Shapr3D)
    private enum HoverPick: Equatable {
        case face(FaceRef)
        case edge(EdgeRef)
        case region(RegionRef)
        case point(SIMD3<Double>)
    }
    private var hoverPick: HoverPick?
    /// Ebenenwahl: Standardebene unter dem schwebenden Stift (hervorgehoben)
    private var hoveredBasePlane: Int?
    /// Messen „Punkt zu Punkt“: Leitlinie zum schwebenden Stift, wenn der zweite Punkt einrastet
    private var measureHoverGuide: MeasureGuide?
    /// Ebene der zuletzt überfahrenen Fläche (der Kernel wird nicht bei jeder Stiftbewegung gefragt)
    private var measurePlaneCache: (face: FaceRef, revision: Int, plane: SketchPlane?)?
    /// Aufgelegte Finger beim Skizzieren mit dem Stift (Finger auflegen = tangentialer Bogen)
    private var heldFingers = Set<UITouch>()
    /// Der aufgelegte Finger hat als Bogen-Taste gedient: sein Loslassen ist kein Antippen
    private var suppressFingerTap = false
    /// Ende des letzten Stiftstrichs: Drücken/Doppeltippen direkt danach war meist ein festerer Griff, kein Merken
    private var strokeEndedAt: TimeInterval = 0
    /// Beginn des laufenden Skizzenstrichs (festes Zugreifen beim Ansetzen zählt nicht als Drücken)
    private var strokeBeganAt: TimeInterval = 0
    /// Letzte Bewegung durch Zoomen bzw. Verschieben mit zwei Fingern (Zeit seit Systemstart). Ein Zwei-Finger-Tippen
    /// kurz danach ist das Ende bzw. ein Nachgreifen der Geste, kein Rückgängig: Beim Hin- und Herzoomen machte das
    /// Tippen sonst „STEP importieren“ rückgängig, der importierte Körper verschwand (Kai)
    private var navigationMovedAt: TimeInterval = 0

    /// Build 66: Fingertipps beim Zeichnen einer Linie (Beginn, Ort, was gesperrt würde)
    private var fingerTapStarts: [ObjectIdentifier: (time: TimeInterval, location: CGPoint,
                                                     snapshot: SketchController.FingerLockSnapshot?)] = [:]
    /// Letzter Fingertipp, der gesperrt bzw. entsperrt hat oder hätte (Tippen/Doppeltippen ändern dann nichts sonst)
    private var fingerLockTapAt: TimeInterval = 0
    private var lastFingerTapAt: TimeInterval = 0

    /// Build 66 (Kai): Tipp mit dem Finger sperrt gelb (Länge) bzw. grün (Winkel), Doppeltipp hebt die Sperre auf.
    private func noteFingerTaps(began: Set<UITouch> = [], ended: Set<UITouch> = []) {
        guard let sketch, sketch.isActive, !sketch.isChoosingPlane, sketch.clickKind == .line else {
            fingerTapStarts = [:]
            return
        }
        let now = CACurrentMediaTime()
        for touch in began where touch.type == .direct {
            fingerTapStarts[ObjectIdentifier(touch)] = (now, touch.location(in: self), sketch.fingerLockSnapshot())
            if sketch.hasFingerLocks || fingerTapStarts[ObjectIdentifier(touch)]?.snapshot != nil {
                fingerLockTapAt = now
            }
        }
        for touch in ended where touch.type == .direct {
            guard let start = fingerTapStarts.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            let location = touch.location(in: self)
            guard now - start.time < 0.3,
                  hypot(location.x - start.location.x, location.y - start.location.y) < 12 else { continue }
            let second = now - lastFingerTapAt < 0.45
            lastFingerTapAt = now
            if second, sketch.clearFingerLocks() {
                fingerLockTapAt = now
                suppressFingerTap = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } else if !second, sketch.latchFingerLocks(start.snapshot) {
                fingerLockTapAt = now
                suppressFingerTap = true
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            refresh()
        }
    }

    private func updateHeldFingers(began: Set<UITouch> = [], ended: Set<UITouch> = []) {
        guard let sketch else { return }
        // Im Skizzenmodus nehmen Verschieben/Zoomen dem Viewport den Finger nicht weg: lag der Finger vor dem
        // Stift auf und verrutschte leicht, begann das Verschieben, der Finger galt als abgehoben und der
        // Bogen wurde zur Geraden (der Schlussbogen zum Linienanfang).
        let sketching = sketch.isActive && !sketch.isChoosingPlane
        for gesture in [orbitGesture, panGesture, pinchGesture] as [UIGestureRecognizer?] {
            gesture?.cancelsTouchesInView = !sketching
        }
        // Beim Beschneiden wischt ein Finger (SketchCut.swift) – er ist dann keine Bogen-Taste
        if sketch.isActive, !sketch.isChoosingPlane, !sketch.fingerDraws, sketch.tool != .trim {
            heldFingers.formUnion(began.filter { $0.type == .direct })
        }
        let wasHeld = !heldFingers.isEmpty
        heldFingers.subtract(ended)
        // Finger los, während der Stift noch aufliegt: der Bogen endet sofort an der Stiftspitze
        // (wie Shapr3D: Stift zum Endpunkt, Finger heben)
        if wasHeld, heldFingers.isEmpty, let touch = sketchTouch, sketch.tool == .polyline, sketch.arcActive {
            suppressFingerTap = true
            sketchTouch = nil
            strokeEndedAt = CACurrentMediaTime()
            if let point = sketchPoint(for: touch) {
                sketch.ended(at: point, tolerance: snapTolerance)
            } else {
                sketch.cancelStroke()
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        if heldFingers.isEmpty, suppressFingerTap, !ended.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.suppressFingerTap = false }
        }
        let held = !heldFingers.isEmpty && sketch.isActive
        if sketch.arcModifier != held {
            sketch.arcModifier = held
            refresh()
        }
    }
    /// Build 149 (Kai): Stift setzt bei aktivem Zeichenwerkzeug auf dem Maß des zuletzt gezeichneten Elements auf.
    /// Abheben ohne Bewegung öffnet die Eingabe, Wegziehen beginnt den Strich wie bisher am Aufsetzpunkt.
    private struct DimensionTap {
        let touch: UITouch
        let field: DimensionField
        let start: CGPoint
    }
    private var dimensionTap: DimensionTap?
    /// Maß, dessen Eingabe gerade per Stift geöffnet wird: bleibt dabei berührbar, sonst nähme das Feld den Fokus nicht an
    private var openingDimensionID: String?
    /// Rahmenauswahl: Berührung, Startpunkt und gezeichneter Rahmen
    private var boxTouch: UITouch?
    private var boxStart: CGPoint = .zero
    private let boxView = SelectionBoxView()
    /// Lasso: gezogene Kurve (Bildschirmpunkte); boxInSketch: Rahmen bzw. Lasso wählt Skizzenelemente
    private var lassoPath: [CGPoint] = []
    private var boxInSketch = false
    private let lassoView = SelectionLassoView()

    private struct HandleDragState {
        let touch: UITouch
        let handle: DragHandle
        let startParameter: Float
        let step: Double
        var lastAppliedValue: Double?
        /// N3 (Build 41): offener Befehl beim Ansetzen (abgebrochenes Ziehen setzt nur ihn zurück)
        var command: ObjectIdentifier?
    }

    /// Drehen am Ring: Ring wie beim Ansetzen (dreht nicht mit), Winkel des Ansatzpunkts, aufsummierter
    /// Drehwinkel (Bogenmaß) und der gezeigte, gerastete Wert in ganzen Grad.
    private struct RingDragState {
        let touch: UITouch
        let center: SIMD3<Double>
        let radius: Double
        let startAngle: Double
        var lastAngle: Double
        var sweep: Double = 0
        var degrees: Double = 0
        var axis: Int = 2
    }

    /// Ziehen am Ebenengriff: Ebene (Normale), Ansatzpunkt und Verschiebung beim Ansetzen.
    private struct PlaneDragState {
        let touch: UITouch
        let normal: Int
        let origin: SIMD3<Double>
        let start: SIMD3<Double>
        let startOffset: SIMD3<Double>
        let step: Double
    }
    private var planeDrag: PlaneDragState?

    private let fingersOnly = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
    private let fingersAndPencil = [NSNumber(value: UITouch.TouchType.direct.rawValue),
                                    NSNumber(value: UITouch.TouchType.pencil.rawValue)]

    private var model: ModelStore? { workspace?.model }
    private var sketch: SketchController? { workspace?.sketch }

    override init(frame: CGRect, device: MTLDevice?) {
        super.init(frame: frame, device: device)
        setUp()
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        // Ohne das erhält die Ansicht nur die erste Berührung: ein zum Stift aufgelegter Finger (Bogen-Taste)
        // kam in touchesBegan nie an, der Strich blieb gerade.
        isMultipleTouchEnabled = true
        let orbit = UIPanGestureRecognizer(target: self, action: #selector(handleOrbit))
        orbit.maximumNumberOfTouches = 1
        orbit.allowedTouchTypes = fingersOnly

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
        pan.minimumNumberOfTouches = 2
        pan.allowedTouchTypes = fingersOnly

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch))
        pinch.allowedTouchTypes = fingersOnly

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.allowedTouchTypes = fingersAndPencil

        // Schwebender Stift (iPad Pro mit Apple Pencil Pro / 2. Gen.)
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover))

        // Punkt merken: Finger doppeltippen (Stift: 1 s schweben). Ein 1-s-Halten mit aufgesetztem Stift hatte
        // beim langsamen Zeichnen ungewollt Punkte gemerkt – darum nur schwebend.
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.allowedTouchTypes = fingersOnly

        // Wie Shapr3D: mit zwei Fingern tippen = Rückgängig, mit drei Fingern = Wiederholen
        let undoTap = UITapGestureRecognizer(target: self, action: #selector(handleUndoTap))
        undoTap.numberOfTouchesRequired = 2
        undoTap.allowedTouchTypes = fingersOnly
        let redoTap = UITapGestureRecognizer(target: self, action: #selector(handleRedoTap))
        redoTap.numberOfTouchesRequired = 3
        redoTap.allowedTouchTypes = fingersOnly
        undoGesture = undoTap
        redoGesture = redoTap
        // Rückgängig/Wiederholen nur, wenn weder gezoomt noch verschoben wurde: Bewegen sich die Finger, scheitert das
        // Tippen. Früher liefen Tippen und Pinch gleichzeitig, ein kurzes Hin- und Herzoomen galt als Zwei-Finger-Tippen.
        for navigation in [pan, pinch] as [UIGestureRecognizer] {
            undoTap.require(toFail: navigation)
            redoTap.require(toFail: navigation)
        }

        for recognizer in [orbit, pan, pinch, tap, hover, doubleTap, undoTap, redoTap] as [UIGestureRecognizer] {
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }

        // Drücken (Apple Pencil Pro) bzw. Doppeltippen öffnet das Werkzeugrad
        let pencil = UIPencilInteraction()
        pencil.delegate = self
        addInteraction(pencil)
        // Lange drücken auf einen Körper: Kontextmenü „Löschen“ (BodyContextMenu.swift)
        addInteraction(BodyContextMenuInteraction())
        orbitGesture = orbit
        panGesture = pan
        pinchGesture = pinch
        tapGesture = tap
        doubleTapGesture = doubleTap

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        valueLabel.textColor = SketchTheme.UI.valueText
        valueLabel.backgroundColor = SketchTheme.UI.valueBackground
        valueLabel.layer.cornerRadius = 9
        valueLabel.layer.borderWidth = 1.5
        valueLabel.layer.borderColor = UIColor(red: 0.2, green: 0.55, blue: 0.95, alpha: 1).cgColor
        valueLabel.layer.masksToBounds = true
        valueLabel.isHidden = true
        // Build 104 (Kai): Wert am Pfeil antippen → Zahl eingeben
        valueLabel.isUserInteractionEnabled = true
        valueLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(valueLabelTapped)))
        addSubview(valueLabel)
        ringLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        ringLabel.textColor = .white
        ringLabel.backgroundColor = UIColor(red: 0.1, green: 0.36, blue: 0.88, alpha: 1)
        ringLabel.layer.cornerRadius = 9
        ringLabel.layer.masksToBounds = true
        ringLabel.isHidden = true
        addSubview(ringLabel)
        boxView.isHidden = true
        addSubview(boxView)
        lassoView.isHidden = true
        addSubview(lassoView)
    }

    // MARK: Kamera

    func run(_ command: ViewCommand.Kind) {
        guard let renderer else { return }
        // Nachlaufen bzw. Einschwenken vom Ansichtswürfel endet bei jedem Ansichtsbefehl
        workspace?.cameraMotion.stop()
        switch command {
        case .alignToSketchPlane:
            guard let plane = sketch?.plane else { return }
            let normal = SIMD3<Float>(plane.normal)
            let origin = SIMD3<Float>(plane.origin)
            // Ziel auf die Ebene projizieren, damit der sichtbare Ausschnitt erhalten bleibt
            let target = renderer.camera.target - simd_dot(renderer.camera.target - origin, normal) * normal
            // Skizzenebene gerade: u waagerecht nach rechts, keine schräge Draufsicht
            renderer.camera.look(along: normal, at: target, right: SIMD3<Float>(plane.u))
        case .sketchView(let tilted):
            // Build 149: 3D-Ansicht der Skizze – von der Draufsicht aus schräg stellen bzw. zurück
            guard let plane = sketch?.plane else { return }
            let normal = SIMD3<Float>(plane.normal)
            let origin = SIMD3<Float>(plane.origin)
            let target = renderer.camera.target - simd_dot(renderer.camera.target - origin, normal) * normal
            var goal = renderer.camera
            goal.look(along: normal, at: target, right: SIMD3<Float>(plane.u))
            if tilted {
                // Etwa 55° zur Ebene, leicht seitlich: liegende Ebenen kippen nach vorn, stehende von oben gesehen
                goal.yaw -= 0.6
                if goal.pitch > 1 {
                    goal.pitch -= 0.95
                } else if goal.pitch < -1 {
                    goal.pitch += 0.95
                } else {
                    goal.pitch += 0.5
                }
            }
            renderer.camera.target = target
            if let motion = workspace?.cameraMotion {
                motion.fly(toYaw: goal.yaw, pitch: goal.pitch)
                return
            }
            renderer.camera.yaw = goal.yaw
            renderer.camera.pitch = goal.pitch
        case .fitAll:
            if let bounds = model?.mesh.bounds {
                renderer.camera.frame(min: bounds.min, max: bounds.max)
            }
        case .look(let normal):
            // Drauf- und Untersicht gerade ausrichten (X waagerecht)
            let flat = abs(simd_normalize(normal).z) > 0.999
            var goal = renderer.camera
            goal.look(along: normal, at: renderer.camera.target, right: flat ? SIMD3(1, 0, 0) : nil)
            // Animiert einschwenken (CameraMotion.swift)
            if let motion = workspace?.cameraMotion {
                motion.fly(toYaw: goal.yaw, pitch: goal.pitch)
                return
            }
            renderer.camera = goal
        case .restore(let saved):
            guard saved.target.count == 3 else { return }
            renderer.camera.yaw = saved.yaw
            renderer.camera.pitch = saved.pitch
            renderer.camera.distance = saved.distance
            renderer.camera.target = SIMD3<Float>(saved.target[0], saved.target[1], saved.target[2])
        }
        cameraMoved()
    }

    /// Meldet die Kamerawinkel an den ViewCube. Asynchron, weil run() aus updateUIView aufgerufen wird
    /// und SwiftUI während eines Updates keine Änderungen veröffentlichen darf.
    func cameraMoved() {
        if let camera = renderer?.camera {
            // Build 128: schräg auf die Skizze geschaut? (Knopf „Normal zu Skizze“ wie in Shapr3D)
            var tilted = false
            if let sketch, sketch.isActive, !sketch.isChoosingPlane {
                let normal = simd_normalize(SIMD3<Float>(sketch.plane.normal))
                tilted = abs(simd_dot(normal, -camera.forward)) < cos(8 * Float.pi / 180)
            }
            DispatchQueue.main.async { [weak self] in
                self?.workspace?.cameraChanged(yaw: camera.yaw, pitch: camera.pitch)
                if self?.workspace?.sketchViewTilted != tilted { self?.workspace?.sketchViewTilted = tilted }
            }
        }
        refresh()
    }

    func snapshot(size: CGSize) -> UIImage? {
        renderer?.snapshot(width: Int(size.width * 2), height: Int(size.height * 2), viewHeight: size.height)
    }

    // MARK: Abgleich mit dem Zustand

    /// Zustand hat sich geändert: beim nächsten Bild abgleichen. So wird auch bei bis zu 240 Stiftpunkten
    /// pro Sekunde höchstens einmal je Bildschirmbild gerechnet und gezeichnet.
    func refresh() {
        needsSync = true
        setNeedsDisplay()
    }

    func syncIfNeeded() {
        guard needsSync else { return }
        needsSync = false
        sync()
    }

    /// Gleicht Renderer, Gesten, Linien, Ziehpfeile und Maße mit dem Zustand ab.
    private func sync() {
        guard let renderer, let sketch, let workspace else { return }
        keepScaledSelectionInView()
        let choosing = sketch.isActive && sketch.isChoosingPlane
        let sketching = sketch.isActive && !choosing
        let fingerSketching = sketching && sketch.fingerDraws
        // Rahmenauswahl: ein Finger zieht den Rahmen statt zu drehen. Beim Skizzieren mit dem Stift verschiebt
        // ein Finger nicht: er ist die Bogen-Taste (verschieben und zoomen mit zwei Fingern).
        orbitGesture?.isEnabled = !sketching && !(workspace.boxSelects && workspace.acceptsBoxSelection)
        tapGesture?.isEnabled = !fingerSketching
        tapGesture?.allowedTouchTypes = sketching ? fingersOnly : fingersAndPencil
        // Zeichnet der Finger mit einem Klickwerkzeug, gehört sein Doppeltipp dem Zeichnen (Start setzen bzw. Linienzug
        // beenden, SketchClickTool.swift) – sonst merkte die Geste einen Punkt und brach das zweite Tippen ab
        doubleTapGesture?.isEnabled = !(fingerSketching && sketch.clickKind != nil)

        let plane = sketch.plane
        if sketching {
            if sketch.equalLengthClick || sketch.pointSnapClick { _ = snapClickPlayer }
            // SolidCraft-Fang: feines Raster nach Bildhöhe, getippte Formeln mit Projektvariablen
            let perPoint = Double(renderer.camera.worldUnitsPerPoint(viewHeight: Float(bounds.height)))
            sketch.viewHalfHeight = perPoint * Double(bounds.height) / 2
            if !sketch.options.locked.isEmpty { sketch.variableValues = model?.variableValues ?? [:] }
            if sketch.placedPointCount != lastPlacedPointCount {
                if sketch.placedPointCount > lastPlacedPointCount, sketch.snapHaptics {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
                }
                lastPlacedPointCount = sketch.placedPointCount
            }
        }
        renderer.gridAuto = sketching && sketch.options.gridAuto
        // Build 159 (Kai): beim Bauen mit der KI ist das Raster aus (Knopf im KI-Fenster blendet es wieder ein)
        let gridHidden = sketching ? !sketch.showsGrid : (workspace.showsAI && workspace.aiHidesGrid)
        renderer.gridTransform = gridHidden ? nil : sketching
            ? float4x4(origin: SIMD3<Float>(plane.origin), u: SIMD3<Float>(plane.u),
                       v: SIMD3<Float>(plane.v), n: SIMD3<Float>(plane.normal))
            : matrix_identity_float4x4
        // Angezeigtes Raster = Fangraster (bzw. gröberes Vielfaches, wenn es im Bild zu eng wird)
        renderer.gridOverFaces = sketching
        renderer.gridBase = sketching && sketch.snapEnabled && sketch.snapKinds.contains(.grid) ? Float(sketch.gridStep) : 0
        renderer.clipPlane = workspace.clipPlane.map {
            SIMD4<Float>(Float($0.normal.x), Float($0.normal.y), Float($0.normal.z), Float($0.distance))
        } ?? .zero
        updateLines()
        refreshPlanes()
        updateCanvases()
        updateBadges()

        let handles = workspace.handles
        // Ein Pfeil, der knapp über dem Objekt schwebt; Ziehen in Gegenrichtung ergibt negative Werte
        renderer.handles = shownHandleGraphics(handles)
        updateValueLabel(handles)
        updateDimensionFields()
        updateSnapHint()
        workspace.pickTolerance = snapTolerance
    }

    // MARK: Einrasthinweis

    /// Shapr3D „Einrasthinweise“: Art des Fangs als kleines Schild neben dem Stift.
    private func updateSnapHint() {
        snapFeedback()
        if let sketch, sketch.options.isSolidCraft, sketch.isActive, !sketch.isChoosingPlane {
            updateSolidCraftHint(sketch)
            return
        }
        axisHintLabel.isHidden = true
        guard let renderer, let sketch, sketch.isActive, !sketch.isChoosingPlane, sketch.showsSnapHints,
              let snap = sketch.currentSnap, let kind = snap.kind, kind != .grid,
              let point = renderer.camera.project(SIMD3<Float>(sketch.plane.world(snap.point)), viewSize: bounds.size) else {
            snapHintLabel.isHidden = true
            return
        }
        if snapHintLabel.superview == nil {
            snapHintLabel.font = .systemFont(ofSize: 12, weight: .semibold)
            snapHintLabel.textColor = SketchTheme.UI.snapHintText
            snapHintLabel.backgroundColor = SketchTheme.UI.snapHintBackground
            snapHintLabel.layer.cornerRadius = 8
            snapHintLabel.layer.masksToBounds = true
            snapHintLabel.isUserInteractionEnabled = false
            addSubview(snapHintLabel)
        }
        if snapHintLabel.font.pointSize != 12 {
            snapHintLabel.font = .systemFont(ofSize: 12, weight: .semibold)
            snapHintLabel.insets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)
            snapHintLabel.layer.cornerRadius = 8
            snapHintLabel.text = nil
        }
        if snapHintLabel.text != kind.hint {
            snapHintLabel.text = kind.hint
            snapHintLabel.sizeToFit()
        }
        snapHintLabel.center = CGPoint(x: point.x + snapHintLabel.bounds.width / 2 + 14,
                                       y: point.y - snapHintLabel.bounds.height / 2 - 12)
        snapHintLabel.isHidden = false
    }

    /// SolidCraft: Kürzel des Fangs (Pt, X, Mid, T, Ctr, On, H, V, //, ⊥, Ext) klein neben dem Fangring, dazu „H“/„V“
    /// an der Mitte eines genau waagerechten bzw. senkrechten Gummibands.
    private func updateSolidCraftHint(_ sketch: SketchController) {
        guard let renderer else { return }
        let plane = sketch.plane
        if sketch.showsSnapHints, let candidate = sketch.currentCandidate, !candidate.label.isEmpty,
           let point = renderer.camera.project(SIMD3<Float>(plane.world(candidate.point)), viewSize: bounds.size) {
            styleSolidCraftLabel(snapHintLabel)
            if snapHintLabel.text != candidate.label {
                snapHintLabel.text = candidate.label
                fitSolidCraftLabel(snapHintLabel)
            }
            snapHintLabel.center = CGPoint(x: point.x + 12 + snapHintLabel.bounds.width / 2,
                                           y: point.y - 24 + snapHintLabel.bounds.height / 2)
            snapHintLabel.isHidden = false
        } else {
            snapHintLabel.isHidden = true
        }
        // Gummiband genau waagerecht/senkrecht und das Linienende hat keinen anderen Fang: „H“ bzw. „V“ an der Mitte
        let ownLabel = sketch.currentCandidate?.label ?? ""
        if sketch.showsSnapHints, let axis = sketch.rubberBandAxis, ownLabel != "H", ownLabel != "V",
           let mid = renderer.camera.project(SIMD3<Float>(plane.world(axis.mid)), viewSize: bounds.size) {
            styleSolidCraftLabel(axisHintLabel)
            let text = axis.horizontal ? "H" : "V"
            if axisHintLabel.text != text {
                axisHintLabel.text = text
                fitSolidCraftLabel(axisHintLabel)
            }
            axisHintLabel.center = axis.horizontal
                ? CGPoint(x: mid.x, y: mid.y - 6 - axisHintLabel.bounds.height / 2)
                : CGPoint(x: mid.x + 6 + axisHintLabel.bounds.width / 2, y: mid.y)
            axisHintLabel.isHidden = false
        } else {
            axisHintLabel.isHidden = true
        }
    }

    /// Kleines Schild in der Fangfarbe (10 pt), einmal eingerichtet.
    private func styleSolidCraftLabel(_ label: PaddedLabel) {
        if label.superview == nil {
            label.textColor = .white
            label.backgroundColor = UIColor(red: 0.98, green: 0.45, blue: 0.05, alpha: 0.92)
            label.layer.cornerRadius = 5
            label.layer.masksToBounds = true
            label.isUserInteractionEnabled = false
            label.textAlignment = .center
            addSubview(label)
        }
        if label.font.pointSize != 10 {
            label.font = .systemFont(ofSize: 10, weight: .semibold)
            label.insets = UIEdgeInsets(top: 1, left: 5, bottom: 1, right: 5)
            label.layer.cornerRadius = 5
            label.text = nil
        }
    }

    private func fitSolidCraftLabel(_ label: PaddedLabel) {
        label.sizeToFit()
        label.bounds.size = CGSize(width: max(label.bounds.width, 24), height: max(label.bounds.height, 14))
    }

    /// Während der Stift vorbeifährt: nur Leitlinien-Feedback; Punktfang meldet sich erst nach ruhigem Schweben.
    private func snapFeedback() {
        // SolidCraft-Fang: gleiche Haptik, Schlüssel aus Fangart und Stelle
        if let sketch, sketch.isActive, !sketch.isChoosingPlane, sketch.options.isSolidCraft,
           let candidate = sketch.currentCandidate, let target = candidate.target, target != .grid {
            let ticks = target.isPointSnap || sketch.drawHaptics || sketchTouch == nil
            let name = candidate.label.isEmpty ? "Pt" : candidate.label
            let key = SnapFeedbackIdentity.key(target: target, label: name, point: candidate.point, ticks: ticks)
            guard key != lastSnapKey else { return }
            lastSnapKey = key
            if SnapFeedbackSound.playsWhileMoving(for: target, equalLengthClick: sketch.equalLengthClick) {
                snapClickPlayer?.currentTime = 0
                snapClickPlayer?.play()
            }
            guard sketch.snapHaptics, !target.isPointSnap else { return }
            if #available(iOS 17.5, *) {
                canvasFeedback.alignmentOccurred(at: snapHintAnchor(candidate.point))
                canvasFeedback.prepare()
            } else {
                selectionFeedback.selectionChanged()
                selectionFeedback.prepare()
            }
            return
        }
        guard let sketch, sketch.isActive, !sketch.isChoosingPlane,
              let snap = sketch.currentSnap, let kind = snap.kind, kind != .grid else {
            lastSnapKey = nil
            return
        }
        // Punktfänge (Ende, Mitte, Zentrum, Schnitt, 3D-Punkt) klicken immer. Entlang von Leitlinien, Winkeln und
        // Kurven tickt es wie ein Maßband – nur mit „Haptik beim Zeichnen“; sonst ein Klick beim Einrasten.
        let pointSnap: Set<SnapKind> = [.endpoint, .midpoint, .center, .intersection, .modelPoint]
        let ticks = pointSnap.contains(kind) || sketch.drawHaptics || sketchTouch == nil
        let key = ticks ? "\(kind)|\((snap.point.x * 100).rounded())|\((snap.point.y * 100).rounded())" : "\(kind)"
        guard key != lastSnapKey else { return }
        lastSnapKey = key
        guard sketch.snapHaptics, !pointSnap.contains(kind) else { return }
        if #available(iOS 17.5, *) {
            canvasFeedback.alignmentOccurred(at: snapHintAnchor(snap.point))
            canvasFeedback.prepare()
        } else {
            selectionFeedback.selectionChanged()
            selectionFeedback.prepare()
        }
    }

    private func snapHintAnchor(_ point: Point2) -> CGPoint {
        guard let renderer, let sketch,
              let p = renderer.camera.project(SIMD3<Float>(sketch.plane.world(point)), viewSize: bounds.size) else {
            return CGPoint(x: bounds.midX, y: bounds.midY)
        }
        return p
    }

    // MARK: Linien und Bereiche

    // Farben hell (bisher, Shapr3D) bzw. dunkel (Anthrazit nach SolidCraft, SketchTheme.swift) je nach „Helles Design“.
    private static func themed(_ light: SIMD3<Float>, _ dark: SIMD3<Float>) -> SIMD3<Float> {
        AppTheme.isDark ? dark : light
    }

    /// Fadenkreuz des schwebenden Stifts (dunkel: Text #DEE2E8)
    private static var sketchInk: SIMD3<Float> { themed(SIMD3<Float>(0.05, 0.06, 0.09), SketchTheme.Metal.text) }
    /// Freie (unterbestimmte) Skizzenlinien: hell Graphit #2F3440 (Kai, Variante 1), dunkel SolidCraft-Blau #5C96FF
    /// (Graphit wäre auf Anthrazit unsichtbar). Linear (Ausgabe ist sRGB). Gilt beim Zeichnen und für freie
    /// fertige Linien, mit 1,6 pt Strich und Endpunkten r 2,6 pt.
    private static var sketchGraphite: SIMD3<Float> {
        themed(SIMD3<Float>(0.0284, 0.0343, 0.0513), SketchTheme.Metal.sketch)
    }
    /// Gleicher bzw. gespiegelter Winkel beim Zeichnen (Vorschau und Bezugslinie)
    private static var angleMatchGreen: SIMD3<Float> {
        themed(SIMD3<Float>(0.08, 0.62, 0.2), SketchTheme.Metal.sketchLocked)
    }
    private static var equalLengthYellow: SIMD3<Float> {
        themed(SIMD3<Float>(0.78, 0.55, 0.02), SIMD3<Float>(1, 0.78, 0.12))
    }
    private static let sketchLineWidth: Float = 1.6
    private static let sketchPointRadius: Float = 2.6
    /// Profilfläche: hell Graphit mit 14 % Deckkraft, dunkel SolidCraft profile_fill (120,150,200, α 40)
    private static var profileTint: SIMD4<Float> {
        AppTheme.isDark ? SketchTheme.Metal.profileFill : SIMD4<Float>(0.0284, 0.0343, 0.0513, 0.14)
    }
    /// Vollständig bestimmt: hell grün, dunkel weiß #E8EAEE (SolidCraft sketch_fixed)
    private static var definedGreen: SIMD3<Float> {
        themed(SIMD3<Float>(0.08, 0.55, 0.22), SketchTheme.Metal.sketchFixed)
    }
    /// Griffe, Hilfspunkte, Knoten: dunkel rubber_band #5CA0FF
    private static var previewBlue: SIMD3<Float> {
        themed(SIMD3<Float>(0.05, 0.4, 0.98), SketchTheme.Metal.rubberBand)
    }
    /// Fang: dunkel grün #46BE78 (SolidCraft sketch_ink), damit es sich von der orangen Konstruktion abhebt
    private static var snapOrange: SIMD3<Float> {
        themed(SIMD3<Float>(0.98, 0.45, 0.05), SketchTheme.Metal.snap)
    }
    /// Konstruktion: dunkel orange gestrichelt #E68228
    private static var constructionGray: SIMD3<Float> {
        themed(SIMD3<Float>(0.4, 0.42, 0.48), SketchTheme.Metal.construction)
    }
    /// Gewählt: dunkel #007FFF (SolidCraft sel_edge)
    private static var selectionOrange: SIMD3<Float> {
        themed(SIMD3<Float>(0.98, 0.5, 0.06), SketchTheme.Metal.selection)
    }
    /// Hilfslinien (Tangentengriffe, Mittellinien gemerkter Punkte): dunkel Bernstein #ECAA46
    private static var helperOrange: SIMD3<Float> {
        themed(SIMD3<Float>(0.93, 0.55, 0.16), SketchTheme.Metal.warning)
    }
    /// Maßlinien: dunkel #E0E4EA
    private static var dimensionInk: SIMD3<Float> {
        themed(SIMD3<Float>(0.18, 0.2, 0.26), SketchTheme.Metal.dimension)
    }
    /// Spur beim Beschneiden per Wischen
    private static var cutRed: SIMD3<Float> { themed(SIMD3<Float>(0.9, 0.15, 0.12), SketchTheme.Metal.error) }
    /// Fertige Skizzen im 3D-Modus: dunkel weiß #E8EAEE (sketch_fixed)
    private static var storedSketchInk: SIMD3<Float> {
        themed(SIMD3<Float>(0.12, 0.14, 0.2), SketchTheme.Metal.sketchFixed)
    }
    /// Andere fertige Skizzen, während eine Skizze bearbeitet wird (gedämpft)
    private static var otherSketchInk: SIMD3<Float> {
        themed(SIMD3<Float>(0.36, 0.38, 0.44), SketchTheme.Metal.otherSketch)
    }
    private static let axes: [(SIMD3<Float>, SIMD3<Float>)] = [
        ([1, 0, 0], [0.78, 0.16, 0.11]),
        ([0, 1, 0], [0.17, 0.52, 0.2]),
        ([0, 0, 1], [0.1, 0.36, 0.88]),
    ]
    /// Achsen in der Skizze: gleiche Helligkeit (Leuchtdichte ≈ 0,42 linear) für Rot, Grün und Blau, damit keine
    /// Achse kräftiger wirkt als die andere (Kai)
    private static let sketchAxes: [(SIMD3<Float>, SIMD3<Float>)] = [
        ([1, 0, 0], [0.9, 0.3, 0.22]),
        ([0, 1, 0], [0.17, 0.52, 0.2]),
        ([0, 0, 1], [0.14, 0.45, 1.0]),
    ]

    /// Skizzenlinien (dick, immer sichtbar), gespeicherte Skizzen, Konstruktionsgeometrie, Auswahl,
    /// Maßlinien, Fangsymbole, Knoten und Bereichsfüllungen.
    private func updateLines() {
        guard let renderer, let sketch, let model, let workspace else { return }
        let sketching = sketch.isActive && !sketch.isChoosingPlane
        var groups: [LineGroup] = []
        var fills: [FillGroup] = []
        let perPoint = Double(renderer.camera.worldUnitsPerPoint(viewHeight: Float(bounds.height)))

        // Achsen wie bei Shapr3D: X rot, Y grün, Z blau, vom Ursprung in positiver Richtung bis zum Horizont
        if !sketching, workspace.showsOrigin {
            let reach = max(renderer.camera.distance * 10, planeHalfSize * 20)
            for (axis, color) in Self.axes {
                groups.append(LineGroup(polylines: [[.zero, axis * reach]], color: color, width: 1, onTop: false))
            }
        }
        // Skizze (Kai): Achsen, die in der Skizzenebene liegen, dezent durchgehend – X rot, Y grün, Z blau.
        // Kai sah die Achse „gestrichelt“ (abwechselnd dick/hell und dünn): Das Raster ist in der Skizze genauso weit
        // zur Kamera gezogen (gridOverFaces) wie die Achse, seine Linie durch den Ursprung lag also gleich tief unter
        // ihr, und der Tiefentest entschied stückweise mal für die Achse, mal für die Rasterlinie. Jetzt lässt das
        // Raster die Linien durch den Ursprung weg, und die Achsen sind durchgehend dünn in gleicher Helligkeit.
        var gridSkipsOrigin = false
        if sketching, workspace.showsOrigin {
            let reach = max(renderer.camera.distance * 10, planeHalfSize * 20)
            let normal = SIMD3<Float>(sketch.plane.normal)
            let origin = SIMD3<Float>(sketch.plane.origin)
            for (axis, color) in Self.sketchAxes where abs(simd_dot(axis, normal)) < 1e-4 && abs(simd_dot(origin, normal)) < 1e-3 {
                // Aufgehellt zum Hintergrund hin, damit die Linien nicht mit Skizzenlinien verwechselt werden
                let soft = AppTheme.towardBackground(color, 0.45)
                groups.append(LineGroup(polylines: [[-axis * reach, axis * reach]], color: soft, width: 0.75, onTop: false))
                gridSkipsOrigin = true
            }
        }
        renderer.gridSkipsOriginLines = gridSkipsOrigin
        // Ebenenwahl: drei kleine graue Felder neben dem Ursprung
        if sketch.isActive, sketch.isChoosingPlane {
            for square in basePlaneSquares {
                let h = square.half
                let corners = [square.center - square.u * h - square.v * h, square.center + square.u * h - square.v * h,
                               square.center + square.u * h + square.v * h, square.center - square.u * h + square.v * h]
                // Unter dem Stift blau hervorgehoben
                let color: SIMD4<Float> = hoveredBasePlane == square.index
                    ? SIMD4(0.2, 0.5, 0.98, 0.55) : SIMD4(0.28, 0.28, 0.29, 0.38)
                fills.append(FillGroup(triangles: [0, 1, 2, 0, 2, 3].map { corners[$0] }, color: color))
            }
        }

        // Build 223: Muster des Mustergenerators als Linien – die schnelle Vorschau, bevor ein Körper gerechnet wird
        if workspace.command?.id == .genGrille, !model.patternLines.isEmpty {
            groups.append(LineGroup(polylines: model.patternLines, color: Self.previewBlue, width: 1.3, onTop: true))
        }
        for (index, stored) in model.sketches.enumerated() where !stored.isHidden && stored.id != model.previewHiddenSketch {
            if sketch.isActive, index == workspace.editingSketchIndex { continue }
            // Skizze, die gerade verschoben wird, an der neuen Stelle zeigen
            let shift = !sketch.isActive && workspace.tool == .move && model.movingSketch == index
                ? SIMD3<Float>(model.moveOffset) : SIMD3<Float>(0, 0, 0)
            let move = { (line: [SIMD3<Float>]) in line.map { $0 + shift } }
            groups.append(LineGroup(polylines: stored.lines.map(move),
                                    color: sketching ? Self.otherSketchInk : Self.storedSketchInk,
                                    width: 1.8, onTop: false))
            // Konstruktionslinien (gestrichelte Hilfslinien) nur im Skizzenmodus; im Modell stören sie (Kai)
            if sketch.isActive, !stored.constructionLines.isEmpty {
                groups.append(LineGroup(polylines: stored.constructionLines.flatMap { dashed(move($0), dash: Float(4 * perPoint)) },
                                        color: Self.constructionGray, width: 1.2, onTop: false))
            }
            guard !sketch.isActive else { continue }
            for (region, triangles) in stored.fills.enumerated() {
                let selected = model.selectedRegions.contains(RegionRef(sketch: index, region: region))
                fills.append(FillGroup(triangles: triangles.map { $0 + shift },
                                       color: selected ? SIMD4(0.98, 0.55, 0.15, 0.55) : Self.profileTint))
            }
        }

        addConstructionItems(to: &groups, perPoint: perPoint, sketching: sketching)
        addCosmeticThreads(to: &groups)
        if !sketching {
            addRotationRing(to: &groups, fills: &fills)
            addPlaneHandles(to: &fills, groups: &groups)
        }
        if !sketch.isActive || sketch.isChoosingPlane { addHoverHighlight(to: &groups, fills: &fills) }
        if !sketch.isActive, workspace.tool == .measure {
            addMeasureOverlay(to: &groups, perPoint: perPoint)
        }
        if !sketch.isActive { addToolOverlays(to: &groups, fills: &fills) }
        // Blech: gewählte Kanten, Biege- und offene Kanten (App/Sheet/SheetUIOverlay.swift)
        if !sketch.isActive {
            SheetUIOverlay.add(to: &groups, fills: &fills, workspace: workspace, model: model, perPoint: perPoint)
        }
        // Bild kalibrieren: angetippte Punkte und ihre Verbindung (auch in der Skizze)
        if let calibration = workspace.calibrationWorldPoints {
            let points = calibration.map { SIMD3<Float>($0) }
            groups.append(LineGroup(polylines: points.count == 2 ? [points] : [], color: Self.snapOrange, width: 2.4,
                                    dots: points, dotRadius: 6, onTop: true))
        }
        // Übersetzen: Start- und Zielpunkt mit Verbindung
        if !sketch.isActive, workspace.tool == .translate, let start = workspace.translateStart {
            let points = ([start] + (workspace.translateEnd.map { [$0] } ?? [])).map { SIMD3<Float>($0) }
            groups.append(LineGroup(polylines: points.count == 2 ? [points] : [], color: Self.snapOrange, width: 2.4,
                                    dots: points, dotRadius: 6, onTop: true))
        }

        if sketching {
            let plane = sketch.plane
            let world = { (p: Point2) in SIMD3<Float>(plane.world(p)) }
            if sketchFillRevision != sketch.geometryRevision {
                sketchFillRevision = sketch.geometryRevision
                sketchFills = sketch.regions.map { regionTriangles($0, plane: plane) }
            }
            if sketch.showsProfiles {
                fills += sketchFills.map { FillGroup(triangles: $0, color: Self.profileTint) }
            }
            // Wie Shapr3D: vollständig bestimmte Elemente grün, freie in Graphit
            let states = sketch.entityPolylinesByState
            groups.append(LineGroup(polylines: states.free.map { $0.map(world) }, color: Self.sketchGraphite,
                                    width: Self.sketchLineWidth))
            if !states.determined.isEmpty {
                groups.append(LineGroup(polylines: states.determined.map { $0.map(world) }, color: Self.definedGreen,
                                        width: Self.sketchLineWidth))
            }
            // Punkte wie in Fusion 360: Enden und Ecken als kleine Punkte
            if sketch.showsPoints {
                let points = sketch.entityPoints
                if !points.isEmpty {
                    groups.append(LineGroup(polylines: [], color: Self.sketchGraphite, width: 0,
                                            dots: points.map(world), dotRadius: Self.sketchPointRadius))
                }
            }
            let construction = sketch.showsConstruction
                ? sketch.constructionPolylines.flatMap { dashed($0, dash: 5 * perPoint) } : []
            if !construction.isEmpty {
                groups.append(LineGroup(polylines: construction.map { $0.map(world) }, color: Self.constructionGray,
                                        width: 1.8))
            }
            let selected = sketch.selectionPolylines
            let selectedPoints = sketch.selectionPoints
            if !selected.isEmpty || !selectedPoints.isEmpty {
                groups.append(LineGroup(polylines: selected.map { $0.map(world) }, color: Self.selectionOrange,
                                        width: 4.2, dots: selectedPoints.map(world), dotRadius: 6))
            }
            // Spline-Tangentengriffe (SketchSplineHandles.swift): automatische blau, eigene orange
            let tangentHandles = sketch.splineTangentHandleGeometry(unit: perPoint)
            if !tangentHandles.automatic.isEmpty {
                groups.append(LineGroup(polylines: tangentHandles.automatic.map { $0.map(world) }, color: Self.previewBlue,
                                        width: 1.4, dots: tangentHandles.automaticKnobs.map(world), dotRadius: 4))
            }
            if !tangentHandles.custom.isEmpty {
                groups.append(LineGroup(polylines: tangentHandles.custom.map { $0.map(world) }, color: Self.helperOrange,
                                        width: 1.8, dots: tangentHandles.customKnobs.map(world), dotRadius: 4.5))
            }
            // Radiusgriff an gewählten Bögen und Kreisen (SketchArcHandle.swift): Ring mit Doppelpfeil
            let radiusHandles = sketch.radiusHandleGeometry(unit: perPoint)
            if !radiusHandles.knobs.isEmpty {
                groups.append(LineGroup(polylines: radiusHandles.lines.map { $0.map(world) }, color: Self.previewBlue,
                                        width: 2, dots: radiusHandles.knobs.map(world), dotRadius: 3.5))
            }
            // Verschieben, Skalieren, Drehen des gewählten Texts (SketchTextTransform.swift)
            addTextTransformHandles(to: &groups, sketch: sketch, perPoint: perPoint, world: world)
            // Verschieben, Skalieren, Drehen der ganzen Auswahl (SketchSelectionTransform.swift, Build 68)
            addSelectionTransformHandles(to: &groups, sketch: sketch, perPoint: perPoint, world: world)
            // Build 80: Projizieren – Umriss grau, nachgefahren blau, geschlossen grün (SketchTrace.swift)
            addTraceOverlay(to: &groups, sketch: sketch, world: world)
            // Verformungsgriffe am gewählten Text (SketchTextDeformHandles.swift)
            addTextDeformHandles(to: &groups, sketch: sketch, perPoint: perPoint, world: world)
            // Linie beim Zeichnen: Graphit wie die fertigen Linien, offene Enden als kleine Punkte
            let preview = sketch.previewPolylines
            // Build 43: gleiche Richtung (grün) bzw. gleiche Länge (gelb) wie vorhandene Linien, beides = gestreift
            let lineHints = sketch.lineMatchHints
            if !preview.isEmpty {
                var previewEnds: [Point2] = []
                if sketch.showsPoints {
                    for line in preview {
                        guard let first = line.first, let last = line.last, line.count >= 2 else { continue }
                        // Geschlossene Züge (Kreis, Rechteck) haben keine Enden
                        if simd_distance(first, last) <= perPoint { continue }
                        previewEnds.append(first)
                        previewEnds.append(last)
                    }
                }
                // Eingerastet auf gleichen bzw. gespiegelten Winkel einer vorhandenen Linie: grün
                let sameLength = sketch.equalLengthPreview != nil || !lineHints.equal.isEmpty
                let sameAngle = sketch.showsAngleMatch || sketch.parallelPreview != nil || !lineHints.parallel.isEmpty
                let previewColor: SIMD3<Float> = sameAngle ? Self.angleMatchGreen
                    : (sameLength ? Self.equalLengthYellow : Self.sketchGraphite)
                // Farbig etwas kräftiger, damit Grün und Gelb auf dem Stift-Strich auffallen
                let previewWidth: Float = sameAngle || sameLength ? 2.6 : Self.sketchLineWidth
                groups.append(LineGroup(polylines: preview.map { $0.map(world) }, color: previewColor,
                                        width: previewWidth, dots: previewEnds.map(world),
                                        dotRadius: Self.sketchPointRadius))
                if sameAngle, sameLength {
                    let stripes = preview.flatMap { dashed($0, dash: 6 * perPoint) }
                    groups.append(LineGroup(polylines: stripes.map { $0.map(world) }, color: Self.equalLengthYellow,
                                            width: previewWidth))
                }
            }
            // Beschneiden per Wischen: Spur des Stifts bzw. Fingers dünn rot (SketchCut.swift)
            let cutTrace = sketch.cutTrace
            if cutTrace.count >= 2 {
                groups.append(LineGroup(polylines: [cutTrace.map(world)], color: Self.cutRed, width: 1.4))
            }
            // Bleibende Maße wie gehabt; Wertfelder beim Zeichnen dünn und neutral, gesperrte grün (LiveDimensionStyle)
            let shownDimensions = sketch.visibleDimensions
            let dimensionLines = shownDimensions.filter { !$0.id.hasPrefix("box-") }
                .flatMap { dimensionGeometry($0, perPoint: perPoint).lines }
            if !dimensionLines.isEmpty {
                groups.append(LineGroup(polylines: dimensionLines.map { $0.map(world) }, color: Self.dimensionInk,
                                        width: 1.2))
            }
            let liveBoxes = shownDimensions.filter { $0.id.hasPrefix("box-") }
            let liveFreeLines = liveBoxes.filter { $0.lockState != true }
                .flatMap { dimensionGeometry($0, perPoint: perPoint).lines }
            if !liveFreeLines.isEmpty {
                groups.append(LineGroup(polylines: liveFreeLines.map { $0.map(world) }, color: LiveDimensionStyle.lineInk,
                                        width: LiveDimensionStyle.lineWidth))
            }
            let liveLockedLines = liveBoxes.filter { $0.lockState == true }
                .flatMap { dimensionGeometry($0, perPoint: perPoint).lines }
            if !liveLockedLines.isEmpty {
                groups.append(LineGroup(polylines: liveLockedLines.map { $0.map(world) },
                                        color: LiveDimensionStyle.lineInkLocked, width: LiveDimensionStyle.lineWidth))
            }
            // Hilfspunkte (Mitten gewählter Punkte) als kleine Dreiecke, gewählte orange
            if !sketch.marks.isEmpty {
                let size = 5 * perPoint
                let triangle = { (p: Point2) -> [Point2] in
                    [p + Point2(0, size), p + Point2(-0.87 * size, -0.5 * size), p + Point2(0.87 * size, -0.5 * size),
                     p + Point2(0, size)]
                }
                let selectedMarks = Set(sketch.selectedMarks)
                let plain = sketch.marks.indices.filter { !selectedMarks.contains($0) }.map { triangle(sketch.marks[$0]) }
                let chosen = sketch.selectedMarkPoints.map(triangle)
                groups.append(LineGroup(polylines: plain.map { $0.map(world) }, color: Self.previewBlue, width: 1.6))
                if !chosen.isEmpty {
                    groups.append(LineGroup(polylines: chosen.map { $0.map(world) }, color: Self.selectionOrange, width: 2.4))
                }
            }
            // Build 66: Verlängerung der schrägen Linie bis zur ersten getroffenen Kurve, gestrichelt mit Trefferpunkt
            if let hit = sketch.click.forwardHit, sketch.click.hover != nil, !sketch.click.points.isEmpty {
                let dashes = dashed([hit.from, hit.to], dash: 4 * perPoint)
                groups.append(LineGroup(polylines: dashes.map { $0.map(world) }, color: Self.previewBlue, width: 1.3,
                                        dots: [world(hit.to)], dotRadius: 3))
            }
            // Mittellinien gemerkter Punktpaare (Verbindung und Mittelsenkrechte), gestrichelt
            if !sketch.guideLines.isEmpty {
                let guides = sketch.guideLines.flatMap { guide in
                    SketchGuideGeometry.visiblePairLines(guide.lines, project: {
                        renderer.camera.project(world($0), viewSize: bounds.size)
                    }, to: bounds)
                }.flatMap { dashed($0, dash: 4 * perPoint) }
                groups.append(LineGroup(polylines: guides.map { $0.map(world) }, color: Self.helperOrange, width: 1.3))
            }
            // Messen: gemessene Elemente orange, kürzeste Verbindung gestrichelt mit Endpunkten
            if sketch.tool == .measure, !sketch.measureRefs.isEmpty {
                let measured = sketch.measuredPolylines
                if !measured.isEmpty {
                    groups.append(LineGroup(polylines: measured.map { $0.map(world) }, color: Self.selectionOrange, width: 3.2))
                }
                let span = sketch.measurement.span
                let spanLines = span.count == 2 ? dashed(span, dash: 4 * perPoint) : []
                groups.append(LineGroup(polylines: spanLines.map { $0.map(world) }, color: Self.snapOrange, width: 1.5,
                                        dots: (sketch.measuredPoints + span).map(world), dotRadius: 3))
            }
            // Gleicher Winkel wie eine vorhandene Linie: diese leuchtet grün
            let matchingParallelLines = sketch.parallelLines + (sketch.parallelPreview.map { [$0] } ?? [])
                + lineHints.parallel
            if !matchingParallelLines.isEmpty {
                groups.append(LineGroup(polylines: matchingParallelLines.map { $0.map(world) },
                                        color: Self.angleMatchGreen, width: 4))
            }
            // Build 43: Linien mit gleicher Länge gelb; ist eine zugleich parallel, gelb gestreift über dem Grün
            if !lineHints.equal.isEmpty {
                let parallelSet = lineHints.parallel
                let both = lineHints.equal.filter { line in parallelSet.contains { $0 == line } }
                let onlyEqual = lineHints.equal.filter { line in !parallelSet.contains { $0 == line } }
                if !onlyEqual.isEmpty {
                    groups.append(LineGroup(polylines: onlyEqual.map { $0.map(world) },
                                            color: Self.equalLengthYellow, width: 3.5))
                }
                let stripes = both.flatMap { dashed($0, dash: 6 * perPoint) }
                if !stripes.isEmpty {
                    groups.append(LineGroup(polylines: stripes.map { $0.map(world) },
                                            color: Self.equalLengthYellow, width: 4))
                }
            }
            if let match = sketch.equalLengthPreview {
                // Build 43: zugleich parallele Bezugslinien bleiben grün-gelb gestreift (unten)
                let plainReferences = sketch.equalLengthReferenceLines.filter { line in
                    !lineHints.parallel.contains { $0 == line }
                }
                groups.append(LineGroup(polylines: plainReferences.map { $0.map(world) },
                                        color: Self.equalLengthYellow, width: 3.5))
                let dashes = dashed(match.connector, dash: 4 * perPoint)
                groups.append(LineGroup(polylines: dashes.map { $0.map(world) },
                                        color: Self.equalLengthYellow, width: 1.3))
            }
            // Gemerkte Punkte (Stift gedrückt) als orange Kreuze
            if !sketch.capturedPoints.isEmpty {
                let s = 5 * perPoint
                let crosses = sketch.capturedPoints.flatMap { p -> [[Point2]] in
                    [[p - Point2(s, s), p + Point2(s, s)], [p - Point2(s, -s), p + Point2(s, -s)]]
                }
                groups.append(LineGroup(polylines: crosses.map { $0.map(world) }, color: Self.selectionOrange, width: 2.4))
            }
            // Schwebender Stift: Fadenkreuz am (gefangenen) Punkt, damit man sieht, wo der Strich ansetzt
            // SolidCraft-Pfad: hoverSnap bleibt dort beim Klickwerkzeug leer und currentCandidate ist beim Schweben immer
            // gesetzt – das Fadenkreuz fehlte deshalb. Dort gilt der Schwebefang (hoverCandidate), solange kein Strich läuft.
            let crosshair: (point: Point2, snapped: Bool)?
            if sketch.options.isSolidCraft {
                if sketch.activeCandidate == nil, let hover = sketch.hoverCandidate {
                    crosshair = (hover.point, hover.target != nil && hover.target != .grid)
                } else if sketch.activeCandidate == nil, let hoverSnap = sketch.hoverSnap {
                    crosshair = (hoverSnap.point, hoverSnap.kind != nil && hoverSnap.kind != .grid)
                } else {
                    crosshair = nil
                }
            } else if let hoverSnap = sketch.hoverSnap, sketch.currentCandidate == nil {
                crosshair = (hoverSnap.point, hoverSnap.kind != nil && hoverSnap.kind != .grid)
            } else {
                crosshair = nil
            }
            // Build 54 (Kai): im SolidCraft-Stil nur mit Fang – nach dem Strich ist es weg und erscheint wieder, sobald
            // der schwebende Stift auf einen Punkt bzw. eine Abhängigkeit rastet
            if let crosshair, crosshair.snapped || !sketch.options.isSolidCraft {
                let hover = crosshair.point
                // Kai: Größe wie gehabt, Strich so fein wie die rote/grüne Skizzenachse; orange, sobald ein Fangpunkt greift
                let arm = 15 * perPoint, gap = 3.5 * perPoint
                let cross: [[Point2]] = [
                    [hover + Point2(gap, 0), hover + Point2(arm, 0)], [hover - Point2(gap, 0), hover - Point2(arm, 0)],
                    [hover + Point2(0, gap), hover + Point2(0, arm)], [hover - Point2(0, gap), hover - Point2(0, arm)],
                ]
                let snapped = crosshair.snapped
                groups.append(LineGroup(polylines: cross.map { $0.map(world) }, color: snapped ? Self.snapOrange : Self.sketchInk,
                                        width: 1, dots: [world(hover)], dotRadius: 1.2))
            }
            // Vorschläge für die Mitte (Rechteck-, Kreis- und Linienmitten), dezent
            let suggestions = sketch.suggestionNodes
            if !suggestions.isEmpty {
                let markers = suggestions.flatMap { snapMarker($0.kind, at: $0.point, size: 4 * perPoint) }
                groups.append(LineGroup(polylines: markers.map { $0.map(world) }, color: Self.constructionGray, width: 1.2))
            }
            if !sketch.hoverNodes.isEmpty {
                groups.append(LineGroup(polylines: [], color: Self.previewBlue, width: 0,
                                        dots: sketch.hoverNodes.map(world), dotRadius: 3.5))
            }
            if let snap = sketch.currentSnap, let kind = snap.kind {
                let guides = snap.guides.flatMap { dashed([$0.0, $0.1], dash: 5 * perPoint) }
                if !guides.isEmpty {
                    groups.append(LineGroup(polylines: guides.map { $0.map(world) }, color: Self.snapOrange, width: 1.3))
                }
                groups.append(LineGroup(polylines: snapMarker(kind, at: snap.point, size: 6 * perPoint).map { $0.map(world) },
                                        color: Self.snapOrange, width: 2.2))
            }
            addSolidCraftSnap(to: &groups, sketch: sketch, perPoint: perPoint, world: world)
        } else {
            sketchFillRevision = -1
            sketchFills = []
        }
        renderer.lineGroups = groups
        renderer.fills = fills
    }

    /// SolidCraft-Fang: alle Hilfslinien der Inferenz gestrichelt (Leitlinie orange, weitere Ausrichtungen und
    /// Winkelstrahl etwas dezenter), die gemerkten Fangpunkte nahe dem Stift klein in Blau, am Fangpunkt das Zeichen
    /// seiner Art (Ende Quadrat, Mitte Dreieck, Schnitt X, Zentrum Kreis …) in Orange, dazu die geweckte Kreismitte
    /// und die angetippten Kurven der Tangentenkreise. Das Kürzel daneben setzt updateSolidCraftHint.
    private func addSolidCraftSnap(to groups: inout [LineGroup], sketch: SketchController, perPoint: Double,
                                   world: (Point2) -> SIMD3<Float>) {
        guard sketch.options.isSolidCraft else { return }
        let picked = sketch.clickPickedPolylines
        if !picked.isEmpty {
            groups.append(LineGroup(polylines: picked.map { $0.map(world) }, color: Self.selectionOrange, width: 3.2))
        }
        if let woken = sketch.wokenCenter {
            groups.append(LineGroup(polylines: [], color: Self.snapOrange, width: 0, dots: [world(woken)], dotRadius: 2.5))
        }
        let candidate = sketch.currentCandidate
        // Gemerkte Fangpunkte (Enden, Mitten, Schnitte, Zentren) dezent, damit man sieht, wo es einrasten kann;
        // der gerade gefangene Punkt kommt unten groß in Orange (höchstens 64 Zeichen je Bild)
        let snappedPoint = candidate?.target != nil && candidate?.target != .grid ? candidate?.point : nil
        let tracked = sketch.clickTrackedPoints.prefix(64).filter { item in
            guard let snappedPoint else { return true }
            return simd_distance(item.point, snappedPoint) > 2 * perPoint
        }
        if !tracked.isEmpty {
            let markers = tracked.flatMap { snapMarker($0.kind, at: $0.point, size: 3.5 * perPoint) }
            groups.append(LineGroup(polylines: markers.map { $0.map(world) }, color: Self.previewBlue, width: 1.2))
        }
        // Spurpunkte (gemerkt bzw. Start des Linienzugs): kleines „+“, von dort laufen die Objektfangspuren
        // Nur wenn Spuren wirken (Fang an, „Skizzenleitlinien“ bzw. „Waagerecht/Senkrecht“ an)
        let tracesOn = sketch.snapEnabled && sketch.snapKinds.contains(.alignment)
        var spurPoints = tracesOn ? sketch.click.pinned : []
        if tracesOn, let first = sketch.click.chainFirst,
           !spurPoints.contains(where: { simd_distance($0, first) < 1e-9 }) {
            spurPoints.append(first)
        }
        if !spurPoints.isEmpty {
            let s = 4.5 * perPoint
            let pluses = spurPoints.prefix(16).flatMap { p -> [[Point2]] in
                [[p - Point2(s, 0), p + Point2(s, 0)], [p - Point2(0, s), p + Point2(0, s)]]
            }
            groups.append(LineGroup(polylines: pluses.map { $0.map(world) }, color: Self.previewBlue, width: 1.6))
        }
        guard let candidate else { return }
        // Hilfslinien: Leitlinie (guide) wie früher orange 1,3 pt, weitere (guides) etwas dünner
        if let guide = candidate.guide, simd_distance(guide.0, guide.1) > 1e-9 {
            var visible = [guide.0, guide.1]
            if case .aligned? = candidate.target, let renderer,
               let a = renderer.camera.project(world(guide.0), viewSize: bounds.size),
               let b = renderer.camera.project(world(guide.1), viewSize: bounds.size),
               let extended = SketchGuideGeometry.clipped(guide, projected: (a, b), to: bounds) {
                visible = extended
            }
            let dashes = dashed(visible, dash: 5 * perPoint)
            groups.append(LineGroup(polylines: dashes.map { $0.map(world) }, color: Self.snapOrange, width: 1.3))
        }
        let extra = candidate.guides.filter { simd_distance($0.0, $0.1) > 1e-9 }
            .flatMap { dashed([$0.0, $0.1], dash: 4 * perPoint) }
        if !extra.isEmpty {
            groups.append(LineGroup(polylines: extra.map { $0.map(world) }, color: Self.snapOrange, width: 1))
        }
        // Zeichen am Fangpunkt: Punktfänge mit dem Zeichen ihrer Art, Leitlinienfänge (H, V, Ext, //, ⊥) als kleiner Ring
        if let target = candidate.target {
            guard target != .grid else { return }
            let marker = Self.solidCraftMarker(target, at: candidate.point, size: 6 * perPoint)
            groups.append(LineGroup(polylines: marker.map { $0.map(world) }, color: Self.snapOrange, width: 2,
                                    dots: [world(candidate.point)], dotRadius: 1.6))
        } else if !candidate.label.isEmpty {
            // Ohne Ziel, aber mit Bedeutung (z. B. gleicher Radius „=“, tangential „T“): kleiner Ring
            groups.append(LineGroup(polylines: [Self.snapRing(at: candidate.point, radius: 3 * perPoint).map(world)],
                                    color: Self.snapOrange, width: 1.5))
        }
    }

    /// Zeichen des SolidCraft-Fangs je Art (wie die früheren Fangzeichen aus snapMarker).
    private static func solidCraftMarker(_ target: SnapTarget, at p: Point2, size s: Double) -> [[Point2]] {
        switch target {
        case .point:
            return snapMarker(.endpoint, at: p, size: s)
        case .modelVertex:
            return snapMarker(.modelPoint, at: p, size: s)
        case .crossing:
            return snapMarker(.intersection, at: p, size: s)
        case .midpoint:
            return snapMarker(.midpoint, at: p, size: s)
        case .onCurve:
            return snapMarker(.onCurve, at: p, size: s)
        case .throughCenter(_, rim: _, atCenter: let atCenter):
            return snapMarker(atCenter ? .center : .onCurve, at: p, size: s)
        case .tangent:
            // Kreis mit Tangente obendrauf
            let r = s * 0.6
            return [snapRing(at: p, radius: r), [p + Point2(-s, r), p + Point2(s, r)]]
        case .horizontal, .vertical, .parallel, .perpendicular, .mirroredAngle, .equalLength, .lineExtension, .angle,
             .aligned, .grid:
            return [snapRing(at: p, radius: s * 0.5)]
        }
    }

    /// Griffe des gewählten Texts (SketchTextTransform.swift): gestrichelter Rahmen, Verschiebe-Kreuz, Skalier-Pfeil
    /// rechts oben und Drehgriff oberhalb in der Griff-Farbe, dazu der Ring des Verweilfangs in der Fangfarbe.
    /// Einzige Aufrufstelle: Skizzenzeichnung nach den Radiusgriffen.
    private func addTextTransformHandles(to groups: inout [LineGroup], sketch: SketchController, perPoint: Double,
                                         world: (Point2) -> SIMD3<Float>) {
        guard let geometry = sketch.textTransformHandleGeometry(unit: perPoint) else { return }
        let frame = dashed(geometry.frame, dash: 4 * perPoint)
        groups.append(LineGroup(polylines: frame.map { $0.map(world) }, color: Self.previewBlue, width: 1))
        groups.append(LineGroup(polylines: geometry.lines.map { $0.map(world) }, color: Self.previewBlue, width: 1.6,
                                dots: geometry.knobs.map(world), dotRadius: 3.5))
        if !geometry.dwell.isEmpty {
            groups.append(LineGroup(polylines: [geometry.dwell.map(world)], color: Self.snapOrange, width: 1.2))
        }
    }

    /// Projizieren: Umriss der Körper für diese Ebene (einmal je Ebene und Modellstand) und die nachgefahrenen Teile.
    private func addTraceOverlay(to groups: inout [LineGroup], sketch: SketchController, world: (Point2) -> SIMD3<Float>) {
        guard sketch.tool == .project, let model else { return }
        let plane = sketch.plane
        let key = "\(plane.origin)|\(plane.normal)|\(model.mesh.triangleCount)|\(model.mesh.vertices.count)|\(model.bodies.count)"
        if sketch.trace.key != key {
            sketch.setTraceLoops(SketchSilhouette.loops(mesh: model.mesh, plane: plane), key: key)
        }
        let traced = sketch.traceGeometry()
        if !traced.outline.isEmpty {
            groups.append(LineGroup(polylines: traced.outline.map { $0.map(world) }, color: SIMD3<Float>(0.55, 0.55, 0.58),
                                    width: 1.2))
        }
        if !traced.blue.isEmpty {
            groups.append(LineGroup(polylines: traced.blue.map { $0.map(world) }, color: SIMD3<Float>(0.10, 0.45, 0.95),
                                    width: 4))
        }
        if !traced.green.isEmpty {
            groups.append(LineGroup(polylines: traced.green.map { $0.map(world) }, color: SIMD3<Float>(0.12, 0.70, 0.30),
                                    width: 4))
        }
    }

    /// Rahmen um die Auswahl im Pfeil-Werkzeug (SketchSelectionTransform.swift): gestrichelt, Verschiebe-Kreuz,
    /// Skalier-Pfeil rechts oben, Drehgriff oberhalb – wie bei Texten.
    private func addSelectionTransformHandles(to groups: inout [LineGroup], sketch: SketchController, perPoint: Double,
                                              world: (Point2) -> SIMD3<Float>) {
        guard let geometry = sketch.selectionTransformHandleGeometry(unit: perPoint) else { return }
        let frame = dashed(geometry.frame, dash: 4 * perPoint)
        groups.append(LineGroup(polylines: frame.map { $0.map(world) }, color: Self.previewBlue, width: 1))
        groups.append(LineGroup(polylines: geometry.lines.map { $0.map(world) }, color: Self.previewBlue, width: 1.6,
                                dots: geometry.knobs.map(world), dotRadius: 3.5))
    }

    /// Kreis aus 24 Teilstücken (lokal).
    private static func snapRing(at p: Point2, radius: Double) -> [Point2] {
        (0...24).map { k in
            let angle = Double(k) / 24 * 2 * .pi
            return p + Point2(cos(angle), sin(angle)) * radius
        }
    }

    // MARK: Messen

    /// Messen: gemessene Kante bzw. Flächenumriss orange, Messpunkte mit Verbindung; eingerastete Verbindung
    /// gestrichelt in Achsfarbe (wie die Leitlinien der Skizze), beim Schweben auch die Vorschau dorthin.
    private func addMeasureOverlay(to groups: inout [LineGroup], perPoint: Double) {
        guard let workspace else { return }
        if !workspace.measureHighlight.isEmpty {
            let lines: [[SIMD3<Float>]] = workspace.measureHighlight.map { line in line.map { SIMD3<Float>($0) } }
            groups.append(LineGroup(polylines: lines, color: Self.selectionOrange, width: 4, onTop: true))
        }
        let points: [SIMD3<Float>] = workspace.measurePoints.map { SIMD3<Float>($0) }
        let dash = Float(5 * perPoint)
        if let guide = workspace.measureGuide, points.count == 2 {
            let line: [SIMD3<Float>] = [SIMD3<Float>(guide.from), SIMD3<Float>(guide.to)]
            groups.append(LineGroup(polylines: dashed(line, dash: dash), color: guide.color, width: 2.4,
                                    dots: points, dotRadius: 5, onTop: true))
        } else if !points.isEmpty {
            groups.append(LineGroup(polylines: points.count == 2 ? [points] : [], color: Self.previewBlue, width: 2,
                                    dots: points, dotRadius: 5, onTop: true))
        }
        if points.count == 1, let guide = measureHoverGuide {
            let line: [SIMD3<Float>] = [SIMD3<Float>(guide.from), SIMD3<Float>(guide.to)]
            groups.append(LineGroup(polylines: dashed(line, dash: dash), color: guide.color, width: 1.6, onTop: true))
        }
    }

    // MARK: Schweben im Modell

    private static let hoverBlue = SIMD3<Float>(0.2, 0.55, 1)

    /// Fläche, Kante oder Skizzenbereich unter dem schwebenden Stift: hellblau, bevor getippt wird. So sieht man
    /// vorher, ob das Antippen eine Fläche zum Extrudieren oder eine Kante zum Abrunden trifft.
    private func addHoverHighlight(to groups: inout [LineGroup], fills: inout [FillGroup]) {
        guard let hoverPick, let model else { return }
        switch hoverPick {
        case .edge(let edge):
            let lines = model.edgePolylines(edge).map { $0.map { SIMD3<Float>($0) } }
            groups.append(LineGroup(polylines: lines, color: Self.hoverBlue, width: 4.5))
        case .face(let face):
            fills.append(FillGroup(triangles: model.mesh.trianglePoints(of: face), color: SIMD4(0.2, 0.55, 1, 0.3)))
            let outline = model.edgePolylines(ofFace: face).map { $0.map { SIMD3<Float>($0) } }
            groups.append(LineGroup(polylines: outline, color: Self.hoverBlue, width: 2.2, onTop: false))
        case .region(let region):
            guard model.sketches.indices.contains(region.sketch),
                  model.sketches[region.sketch].fills.indices.contains(region.region) else { return }
            fills.append(FillGroup(triangles: model.sketches[region.sketch].fills[region.region],
                                   color: SIMD4(0.2, 0.55, 1, 0.35)))
        case .point(let point):
            groups.append(LineGroup(polylines: [], color: Self.snapOrange, width: 0, dots: [SIMD3<Float>(point)],
                                    dotRadius: 6, onTop: true))
        }
    }

    /// Bohrungen, angetippte Konstruktionspunkte und -kanten, Druckprüfung (Überhang rot, dünne Wände orange).
    /// Build 128/130 (Kai, nach Shapr3D): Winkelring um die Pfeilspitze beim Extrudieren. Der orange Griff sitzt als
    /// runder Doppelpfeil auf dem Ring (beim eingestellten Winkel) – rund ziehen neigt die Wände (Formschräge).
    private struct TaperRing {
        let center: SIMD3<Float>
        let up: SIMD3<Float>
        let side: SIMD3<Float>
        let radius: Float
        let height: Double
        let angle: Float
        let handle: DragHandle
    }

    private func taperRing() -> TaperRing? {
        guard let renderer, let workspace, workspace.command != nil, !workspace.sketch.isActive,
              let taper = workspace.handles.first(where: { $0.kind == .command("taper") }),
              let arrow = workspace.handles.first(where: { $0.kind == .command("distance") }) else { return nil }
        let center = arrow.base
        let up = simd_normalize(arrow.pointing)
        var side = taper.direction - simd_dot(taper.direction, up) * up
        guard simd_length(side) > 1e-6 else { return nil }
        side = simd_normalize(side)
        let perPoint = renderer.camera.worldUnitsPerPoint(at: center, viewHeight: Float(bounds.height))
        let height = max(abs(arrow.value), 1e-6)
        return TaperRing(center: center, up: up, side: side, radius: perPoint * 80, height: height,
                         angle: Float(atan2(taper.value, height)), handle: taper)
    }

    private func ringPoint(_ ring: TaperRing, _ angle: Float) -> SIMD3<Float> {
        ring.center + (ring.up * cos(angle) + ring.side * sin(angle)) * ring.radius
    }

    /// Runder Doppelpfeil auf dem Ring um den eingestellten Winkel
    private func taperArrow(_ ring: TaperRing) -> [SIMD3<Float>] {
        let span: Float = 0.42
        return (0...20).map { ringPoint(ring, ring.angle - span + 2 * span * Float($0) / 20) }
    }

    private func addTaperRing(_ workspace: Workspace, to groups: inout [LineGroup]) {
        guard let renderer, let ring = taperRing() else { return }
        let perPoint = renderer.camera.worldUnitsPerPoint(at: ring.center, viewHeight: Float(bounds.height))
        let circle = (0...72).map { ringPoint(ring, Float($0) / 72 * 2 * .pi) }
        groups.append(LineGroup(polylines: dashed(circle, dash: perPoint * 5),
                                color: SIMD3<Float>(0.35, 0.35, 0.38), width: 1.2))
        let lit = handleDrag?.handle.kind == .command("taper") || gizmoHover == .arrow(.command("taper"))
        let orange = lit ? SIMD3<Float>(1, 0.68, 0.3) : SIMD3<Float>(0.95, 0.55, 0.12)
        // Eingestellter Winkel: dünner Bogen ab der Pfeilrichtung
        if abs(ring.angle) > 0.002 {
            let arc = (0...24).map { ringPoint(ring, ring.angle * Float($0) / 24) }
            groups.append(LineGroup(polylines: [arc], color: orange, width: 1.5))
        }
        // Runder Doppelpfeil mit Spitzen an beiden Enden
        let body = taperArrow(ring)
        var lines: [[SIMD3<Float>]] = [body]
        let head = perPoint * 9
        for (tip, before) in [(body[0], body[1]), (body[body.count - 1], body[body.count - 2])] {
            let along = simd_normalize(tip - before)
            let outward = simd_normalize(tip - ring.center)
            lines.append([tip - along * head + outward * head * 0.6, tip, tip - along * head - outward * head * 0.6])
        }
        groups.append(LineGroup(polylines: lines, color: orange, width: lit ? 5 : 4))
    }

    private func addToolOverlays(to groups: inout [LineGroup], fills: inout [FillGroup]) {
        guard let workspace, let model else { return }
        // Build 109: Negativteile rot durchscheinend (selbst ausgeblendet)
        // Build 139: aus der Vorschau, damit das rote Teil beim Verschieben mitläuft
        let shown = model.shownBodies
        let negatives = shown.indices.filter { shown[$0].isNegative && !shown[$0].negativeGhostHidden }.map { shown[$0].shape }
        if !negatives.isEmpty, !workspace.sketch.isActive {
            let overlay = BooleanToolOverlay.shared.tools(negatives)
            if !overlay.triangles.isEmpty {
                fills.append(FillGroup(triangles: overlay.triangles, color: SIMD4<Float>(0.92, 0.22, 0.24, 0.18)))
            }
            groups.append(LineGroup(polylines: overlay.lines, color: SIMD3<Float>(0.86, 0.16, 0.2), width: 1.2, onTop: false))
        }
        addTaperRing(workspace, to: &groups)
        // Build 151: Belastung prüfen – festgehaltene Flächen, Kraftpfeil, Spannungsfarben
        if let command = workspace.command, command.id == .stress {
            StressCommand.overlay(command, model, groups: &groups, fills: &fills)
        }
        // Build 152: Gelenkachsen der Baugruppe
        if let command = workspace.command, command.id == .assembly {
            AssemblyCommand.overlay(command, model, groups: &groups)
        }
        if let command = workspace.command, command.id == .joint {
            JointCommand.overlay(command, model, groups: &groups)
        }
        switch workspace.tool {
        case .meshSculpt:
            addSculptOverlay(to: &groups)
        case .boolean:
            // Rollen in der Vorschau: Werkzeuge rot halbtransparent, Ziel orange umrandet (BooleanPanel.swift)
            addBooleanOverlay(to: &groups, fills: &fills)
        case .hole where !workspace.holePoints.isEmpty:
            groups.append(LineGroup(polylines: [], color: Self.snapOrange, width: 0,
                                    dots: workspace.holePoints.map { SIMD3<Float>($0.point) }, dotRadius: 5, onTop: true))
        case .part(.thread) where !workspace.parts.threadHole.points.isEmpty:
            // Gewindebohrungen am Tippunkt (Gewinde-Werkzeug)
            let dots: [SIMD3<Float>] = workspace.parts.threadHole.points.map { SIMD3<Float>($0.point) }
            groups.append(LineGroup(polylines: [], color: Self.snapOrange, width: 0, dots: dots, dotRadius: 5, onTop: true))
        case .construct:
            let points = workspace.constructPoints.map { SIMD3<Float>($0) }
            if !points.isEmpty {
                groups.append(LineGroup(polylines: points.count > 1 ? [points] : [], color: Self.snapOrange, width: 1.6,
                                        dots: points, dotRadius: 5, onTop: true))
            }
            if let edge = workspace.constructEdge {
                groups.append(LineGroup(polylines: [[SIMD3<Float>(edge.a), SIMD3<Float>(edge.b)]], color: Self.snapOrange,
                                        width: 4, onTop: true))
            }
            for plane in workspace.constructPlanes {
                groups.append(LineGroup(polylines: [], color: Self.snapOrange, width: 0, dots: [SIMD3<Float>(plane.origin)],
                                        dotRadius: 6, onTop: true))
            }
        case .printCheck:
            guard let report = workspace.printReport else { return }
            if !report.overhang.isEmpty {
                fills.append(FillGroup(triangles: report.overhang, color: SIMD4(0.92, 0.12, 0.1, 0.6)))
            }
            if !report.thin.isEmpty {
                fills.append(FillGroup(triangles: report.thin, color: SIMD4(1, 0.6, 0.05, 0.65)))
            }
            // Pfeil „oben beim Drucken“ von der Körpermitte aus (grün)
            if let body = workspace.printBody, let box = model.mesh.bounds(ofBody: body) {
                let center = (box.min + box.max) / 2
                let reach = max(simd_length(box.max - box.min) * 0.75, 10)
                let tip = center + simd_normalize(workspace.printUp) * reach
                groups.append(LineGroup(polylines: [[center, tip]], color: Self.definedGreen, width: 3, dots: [tip],
                                        dotRadius: 6, onTop: true))
            }
        case .sweep where !workspace.parts.sweepEdgeLines.isEmpty:
            // Pfad aus Körperkanten (Sweep entlang Kanten)
            groups.append(LineGroup(polylines: workspace.parts.sweepEdgeLines.map { $0.map { SIMD3<Float>($0) } },
                                    color: Self.snapOrange, width: 4, onTop: true))
        default:
            break
        }
    }

    /// Was ein Antippen an dieser Stelle treffen würde (gleiche Regeln wie handleTap): Kante vor Fläche,
    /// Skizzenbereich vor der Fläche, auf der er liegt. Nur ebene Flächen (extrudierbar) werden gezeigt.
    private func updateHoverPick(at location: CGPoint?) {
        var pick: HoverPick?
        var guide: MeasureGuide?
        // Ebenenwahl der neuen Skizze: Standardfeld bzw. ebene Körperfläche unter dem Stift hervorheben
        if let sketch, sketch.isActive, sketch.isChoosingPlane {
            var plane: Int?
            if let location, let renderer, let model,
               let ray = renderer.camera.ray(through: location, viewSize: bounds.size) {
                let planeHit = basePlaneHit(ray: ray)
                let hit = model.pick(origin: ray.origin, direction: ray.direction)
                let faceT: Float = hit.map { simd_dot($0.point - ray.origin, ray.direction) } ?? .infinity
                let facePreferred = workspace?.sketchOnBody ?? false
                // Ebene zwischengespeichert: der Kernel wird nicht bei jeder Stiftbewegung gefragt
                if let face = hit?.face, faceT < (planeHit?.t ?? .infinity) || facePreferred, measurePlane(of: face) != nil {
                    pick = .face(face)
                } else {
                    plane = planeHit?.index
                }
            }
            if pick != hoverPick || plane != hoveredBasePlane {
                hoverPick = pick
                hoveredBasePlane = plane
                refresh()
            }
            return
        }
        if hoveredBasePlane != nil { hoveredBasePlane = nil }
        // Messen „Kante/Fläche“: Kanten und Flächen wie beim Auswählen vorab zeigen
        let measuresElements = workspace.map { $0.tool == .measure && $0.measureMode == .element } ?? false
        if let location, let renderer, let model, let workspace, let sketch, !sketch.isActive, handleDrag == nil,
           ringDrag == nil, Self.hoverTools(workspace.tool) || measuresElements,
           let ray = renderer.camera.ray(through: location, viewSize: bounds.size) {
            let hit = model.pick(origin: ray.origin, direction: ray.direction)
            if let edge = pickEdge(at: location, ray: ray, faceHit: hit)?.edge,
               workspace.tool == .select || measuresElements {
                if !model.selectedEdges.contains(edge) { pick = .edge(edge) }
            } else if !measuresElements, let regionHit = model.pickRegion(origin: ray.origin, direction: ray.direction),
                      regionHit.t <= (hit.map { simd_dot($0.point - ray.origin, ray.direction) } ?? .infinity) + 0.05 {
                if !model.selectedRegions.contains(regionHit.ref) { pick = .region(regionHit.ref) }
            } else if let face = hit?.face, !model.selectedFaces.contains(face),
                      workspace.tool != .select || model.hasPreview || model.plane(of: face) != nil {
                pick = .face(face)
            }
        } else if let location, let renderer, let model, let workspace, let sketch, !sketch.isActive,
                  workspace.picksModelPoints, let ray = renderer.camera.ray(through: location, viewSize: bounds.size),
                  let hit = model.pick(origin: ray.origin, direction: ray.direction) {
            // Übersetzen, Bohrung, Konstruktion aus Punkten: Fangpunkt unter dem Stift zeigen
            var point = model.snappedModelPoint(SIMD3<Double>(hit.point), tolerance: snapTolerance)
            if workspace.tool == .measure, workspace.measurePoints.count == 1 {
                // Messen: zweiter Punkt rastet wie beim Antippen auf der Leitlinie ein
                let lock = ModelMeasure.locked(SIMD3<Double>(hit.point), from: workspace.measurePoints[0],
                                               normal: workspace.measureFirstNormal, tolerance: snapTolerance,
                                               surface: measurePlane(of: hit.face))
                if let found = lock.guide {
                    point = lock.point
                    guide = found
                }
            }
            pick = .point(point)
        }
        if pick != hoverPick || guide != measureHoverGuide {
            hoverPick = pick
            measureHoverGuide = guide
            refresh()
        }
    }

    /// Ebene einer Fläche für die Messvorschau (zwischengespeichert, solange dieselbe Fläche überfahren wird).
    private func measurePlane(of face: FaceRef) -> SketchPlane? {
        guard let model else { return nil }
        if let cached = measurePlaneCache, cached.face == face, cached.revision == model.revision { return cached.plane }
        let plane = model.plane(of: face)
        measurePlaneCache = (face, model.revision, plane)
        return plane
    }

    /// Werkzeuge, in denen Antippen Flächen bzw. Kanten wählt.
    private static func hoverTools(_ tool: ModelTool) -> Bool {
        switch tool {
        case .select, .shell, .offsetFace, .replaceFace, .wrap, .imprint: true
        default: false
        }
    }

    // MARK: Drehscheibe und Drehbögen

    /// Ring zum Drehen: Mitte, Radius und Achse (0 = X, 1 = Y, 2 = Z).
    private typealias Ring = (center: SIMD3<Double>, radius: Double, axis: Int)

    /// Ringe des Verschieben-Werkzeugs (alle um die Mitte der Auswahl, Radius fest in Bildschirmpunkten): beim
    /// Drehen nur der gegriffene (Mitte wie beim Ansetzen gemerkt), sonst X, Y und Z. Die Drehung um Z durch die
    /// Mitte ist dieselbe wie früher durch die Mitte am Boden (gleiche senkrechte Achse).
    private var currentRings: [Ring] {
        guard let workspace else { return [] }
        if let ringDrag {
            return [(ringDrag.center, gizmoRadius(at: ringDrag.center), ringDrag.axis)]
        }
        guard let center = workspace.rotationArcs.first?.center else { return [] }
        let radius = gizmoRadius(at: center)
        return workspace.ringAxes.map { axis -> Ring in (center, radius, axis) }
    }

    /// Radius der Drehbögen in Weltmaß: fest in Bildschirmpunkten (wie Blender, Fusion 360, Shapr3D), unabhängig
    /// von Zoom und Größe der Auswahl.
    private func gizmoRadius(at center: SIMD3<Double>) -> Double {
        guard let renderer else { return 20 }
        let unit = renderer.camera.worldUnitsPerPoint(at: SIMD3<Float>(center), viewHeight: Float(bounds.height))
        return TransformGizmo.ringRadius * Double(unit)
    }

    /// Richtung von der Mitte zur Kamera (für das sichtbare Viertel und die Vorderseite des Rings).
    private var towardCamera: SIMD3<Double> {
        guard let renderer else { return SIMD3<Double>(0, 0, 1) }
        return SIMD3<Double>(-renderer.camera.forward)
    }

    private static let ringBlue = SIMD3<Float>(0.1, 0.36, 0.88)
    private static let ringColors: [SIMD3<Float>] = [SIMD3(0.88, 0.2, 0.2), SIMD3(0.2, 0.66, 0.28), ringBlue]

    /// Zwei Richtungen in der Ringebene (Winkel 0 entlang der ersten).
    private static func ringBasis(_ axis: Int) -> (SIMD3<Double>, SIMD3<Double>) {
        switch axis {
        case 0: ([0, 1, 0], [0, 0, 1])
        case 1: ([0, 0, 1], [1, 0, 0])
        default: ([1, 0, 0], [0, 1, 0])
        }
    }

    private static func axisVector(_ axis: Int) -> SIMD3<Double> {
        var vector = SIMD3<Double>(0, 0, 0)
        vector[min(max(axis, 0), 2)] = 1
        return vector
    }

    /// Punkt auf dem Ring zum Winkel (Bogenmaß).
    private static func ringPoint(_ ring: Ring, angle: Double, scale: Double = 1) -> SIMD3<Float> {
        let (e1, e2) = ringBasis(ring.axis)
        return SIMD3<Float>(ring.center + (e1 * cos(angle) + e2 * sin(angle)) * ring.radius * scale)
    }

    /// Mittelwinkel des ruhenden Bogens: im Viertel der Ringebene, das zur Kamera zeigt (Fusion 360, Shapr3D).
    private func arcMidAngle(_ ring: Ring) -> Double {
        let (e1, e2) = Self.ringBasis(ring.axis)
        return TransformGizmo.facingAngle(e1: e1, e2: e2, toward: towardCamera)
    }

    /// Punkte des ruhenden Bogens (60° im Viertel zur Kamera).
    private func arcPoints(_ ring: Ring) -> [SIMD3<Float>] {
        let mid = arcMidAngle(ring)
        let span = TransformGizmo.arcHalfSpan
        let steps = 24
        var points: [SIMD3<Float>] = []
        for k in 0...steps {
            let t = Double(k) / Double(steps)
            let angle: Double = mid - span + 2 * span * t
            points.append(Self.ringPoint(ring, angle: angle))
        }
        return points
    }

    /// Drehgriffe: ruhend schlanke Bögen im Viertel zur Kamera mit Griffpunkt, unter dem Stift breiter und heller;
    /// beim Drehen nur der gegriffene Ring (siehe addActiveRing). Während ein Pfeil oder Ebenengriff gezogen wird,
    /// sind die Bögen ausgeblendet.
    private func addRotationRing(to groups: inout [LineGroup], fills: inout [FillGroup]) {
        guard handleDrag == nil, planeDrag == nil else { return }
        if let drag = ringDrag {
            addActiveRing(drag, to: &groups, fills: &fills)
            return
        }
        for ring in currentRings {
            let lit = gizmoHover == .ring(ring.axis)
            let base = Self.ringColors[ring.axis]
            let color = lit ? TransformGizmo.highlighted(base) : base
            let width = lit ? TransformGizmo.activeWidth : TransformGizmo.lineWidth
            let knob = Self.ringPoint(ring, angle: arcMidAngle(ring))
            groups.append(LineGroup(polylines: [arcPoints(ring)], color: color, width: width,
                                    dots: [knob], dotRadius: lit ? 5.5 : 4))
        }
    }

    /// Gegriffener Ring beim Drehen (Blender dial3d): voller Kreis, hintere Hälfte abgeblendet, Rasterstriche alle
    /// 15° ab dem Ansatzpunkt, überstrichener Winkel als halbtransparentes Kreissegment mit Speichen.
    private func addActiveRing(_ drag: RingDragState, to groups: inout [LineGroup], fills: inout [FillGroup]) {
        guard let ring = currentRings.first else { return }
        let toward = towardCamera
        let (e1, e2) = Self.ringBasis(ring.axis)
        let base = Self.ringColors[ring.axis]
        let back = TransformGizmo.faded(base)
        let isFront = { (angle: Double) -> Bool in
            let direction: SIMD3<Double> = e1 * cos(angle) + e2 * sin(angle)
            return simd_dot(direction, toward) >= 0
        }
        // Kreis in Läufe gleicher Seite zerlegen
        let segments = 96
        let step: Double = 2 * .pi / Double(segments)
        var runs: [(front: Bool, points: [SIMD3<Float>])] = []
        for k in 0...segments {
            let angle = Double(k) * step
            let point = Self.ringPoint(ring, angle: angle)
            let nextFront = isFront(angle + step / 2)
            if runs.isEmpty {
                runs.append((nextFront, [point]))
                continue
            }
            runs[runs.count - 1].points.append(point)
            if k < segments, runs[runs.count - 1].front != nextFront {
                runs.append((nextFront, [point]))
            }
        }
        let frontLines: [[SIMD3<Float>]] = runs.filter { $0.front }.map { $0.points }
        let backLines: [[SIMD3<Float>]] = runs.filter { !$0.front }.map { $0.points }
        groups.append(LineGroup(polylines: backLines, color: back, width: TransformGizmo.lineWidth))
        groups.append(LineGroup(polylines: frontLines, color: base, width: TransformGizmo.lineWidth))

        // Rasterstriche ab dem Ansatzpunkt (dort rastet der Winkel ein), jeder 90°-Strich länger
        let tickCount = Int(360 / TransformGizmo.tickStep)
        var frontTicks: [[SIMD3<Float>]] = []
        var backTicks: [[SIMD3<Float>]] = []
        for k in 0..<tickCount {
            let angle: Double = drag.startAngle + Double(k) * TransformGizmo.tickStep * .pi / 180
            let inner: Double = k % 6 == 0 ? 0.84 : 0.92
            let tick = [Self.ringPoint(ring, angle: angle, scale: inner), Self.ringPoint(ring, angle: angle)]
            if isFront(angle) { frontTicks.append(tick) } else { backTicks.append(tick) }
        }
        groups.append(LineGroup(polylines: backTicks, color: back, width: 1.2))
        groups.append(LineGroup(polylines: frontTicks, color: base, width: 1.2))

        let turned: Double = drag.degrees * .pi / 180
        let center = SIMD3<Float>(ring.center)
        let startPoint = Self.ringPoint(ring, angle: drag.startAngle)
        let knob = Self.ringPoint(ring, angle: drag.startAngle + turned)
        if abs(turned) > 1e-9 {
            // Überstrichener Winkel (höchstens eine volle Umdrehung gezeichnet)
            let sweep: Double = max(min(turned, 2 * .pi), -2 * .pi)
            let steps = max(2, Int(abs(sweep) / (.pi / 90)))
            var arc: [SIMD3<Float>] = []
            for k in 0...steps {
                let angle: Double = drag.startAngle + sweep * Double(k) / Double(steps)
                arc.append(Self.ringPoint(ring, angle: angle))
            }
            var sector: [SIMD3<Float>] = []
            for k in 1..<arc.count {
                sector += [center, arc[k - 1], arc[k]]
            }
            fills.append(FillGroup(triangles: sector, color: SIMD4(base.x, base.y, base.z, 0.2), onTop: true))
            let lit = TransformGizmo.highlighted(base)
            groups.append(LineGroup(polylines: [arc], color: lit, width: TransformGizmo.activeWidth))
        }
        // Speichen zum Ansatzpunkt und zum Griff, Griffpunkt
        groups.append(LineGroup(polylines: [[center, startPoint], [center, knob]], color: base, width: 1.2,
                                dots: [startPoint], dotRadius: 3))
        groups.append(LineGroup(polylines: [], color: base, width: 0, dots: [knob], dotRadius: 5.5))
    }

    /// Winkel (Bogenmaß) des Bildschirmpunkts in der Ringebene um die Ringmitte.
    private func ringAngle(at location: CGPoint, ring: Ring) -> Double? {
        guard let renderer,
              let hit = renderer.camera.intersect(screenPoint: location, viewSize: bounds.size,
                                                  planeOrigin: SIMD3<Float>(ring.center),
                                                  planeNormal: SIMD3<Float>(Self.axisVector(ring.axis))) else {
            return nil
        }
        let d = SIMD3<Double>(hit) - ring.center
        let (e1, e2) = Self.ringBasis(ring.axis)
        let x = simd_dot(d, e1), y = simd_dot(d, e2)
        guard x * x + y * y > 1e-18 else { return nil }
        return atan2(y, x)
    }

    /// Bogen nah an der Berührung (unsichtbare Trefferzone von 22 pt), der nächste zuerst.
    private func ringHit(at location: CGPoint) -> Ring? {
        guard let renderer, handleDrag == nil, planeDrag == nil, ringDrag == nil else { return nil }
        var best: (ring: Ring, distance: CGFloat)?
        for ring in currentRings {
            let points = arcPoints(ring).compactMap { renderer.camera.project($0, viewSize: bounds.size) }
            guard points.count > 1 else { continue }
            var distance = CGFloat.infinity
            for k in 1..<points.count {
                distance = min(distance, location.distance(toSegment: points[k - 1], points[k]))
            }
            if distance <= TransformGizmo.hitDistance, distance < (best?.distance ?? .infinity) {
                best = (ring, distance)
            }
        }
        return best?.ring
    }

    /// Ganze Grad, nahe einem Vielfachen von 15° rastet es dort ein.
    private static func ringDegrees(_ sweep: Double) -> Double {
        let degrees = sweep * 180 / .pi
        let detent = (degrees / 15).rounded() * 15
        return abs(degrees - detent) < 3 ? detent : degrees.rounded()
    }

    /// Winkel-Etikett (wie das Wertfeld an den Pfeilen) außerhalb des Rings am Griff: Achse und Grad mit Vorzeichen.
    private func updateRingLabel() {
        guard let ringDrag, let renderer,
              let point = renderer.camera.project(Self.ringPoint((ringDrag.center, gizmoRadius(at: ringDrag.center),
                                                                  ringDrag.axis),
                                                                 angle: ringDrag.startAngle + ringDrag.degrees * .pi / 180,
                                                                 scale: 1.3),
                                                  viewSize: bounds.size) else {
            ringLabel.isHidden = true
            return
        }
        let value = Int(ringDrag.degrees)
        let sign = value > 0 ? "+" : value < 0 ? "−" : ""
        ringLabel.text = "\(["X", "Y", "Z"][ringDrag.axis]) \(sign)\(abs(value))°"
        let color = Self.ringColors[ringDrag.axis]
        ringLabel.backgroundColor = UIColor(red: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z),
                                            alpha: 1)
        ringLabel.sizeToFit()
        ringLabel.center = point
        ringLabel.isHidden = false
    }

    // MARK: Ebenengriffe

    /// Quadrate in den Ebenen XY, YZ und XZ an der Mitte der Auswahl (Shapr3D): Ziehen verschiebt in der Ebene.
    /// normal = Achse senkrecht zur Ebene. Größe fest in Bildschirmpunkten wie Pfeile und Bögen.
    private var planeHandles: [(normal: Int, corners: [SIMD3<Double>])] {
        guard let renderer, let workspace, workspace.tool == .move, !(sketch?.isActive ?? false),
              let center = workspace.moveCenter else { return [] }
        let unit = Double(renderer.camera.worldUnitsPerPoint(at: SIMD3<Float>(center), viewHeight: Float(bounds.height)))
        let size: Double = TransformGizmo.planeSize * unit
        let offset: Double = TransformGizmo.planeOffset * unit
        return (0..<3).map { normal in
            let (e1, e2) = Self.ringBasis(normal)
            let base = center + (e1 + e2) * offset
            return (normal, [base, base + e1 * size, base + (e1 + e2) * size, base + e2 * size])
        }
    }

    /// Ebenengriffe vor den Körpern; unter dem Stift bzw. gegriffen kräftiger, beim Drehen oder Pfeilziehen aus,
    /// beim Ziehen eines Ebenengriffs nur dieser.
    private func addPlaneHandles(to fills: inout [FillGroup], groups: inout [LineGroup]) {
        guard ringDrag == nil, handleDrag == nil else { return }
        for handle in planeHandles {
            if let planeDrag, planeDrag.normal != handle.normal { continue }
            let corners = handle.corners.map { SIMD3<Float>($0) }
            let base = Self.ringColors[handle.normal]
            let active = planeDrag?.normal == handle.normal || gizmoHover == .plane(handle.normal)
            let color = active ? TransformGizmo.highlighted(base) : base
            let triangles = [corners[0], corners[1], corners[2], corners[0], corners[2], corners[3]]
            fills.append(FillGroup(triangles: triangles, color: SIMD4(color.x, color.y, color.z, active ? 0.7 : 0.35),
                                   onTop: true))
            groups.append(LineGroup(polylines: [corners + [corners[0]]], color: color,
                                    width: active ? 2.4 : 1.4))
        }
    }

    /// Ebenengriff unter der Berührung.
    private func planeHandleHit(at location: CGPoint) -> Int? {
        guard let renderer else { return nil }
        for handle in planeHandles {
            let projected = handle.corners.compactMap { renderer.camera.project(SIMD3<Float>($0), viewSize: bounds.size) }
            guard projected.count == 4 else { continue }
            let polygon = projected.map { Point2(Double($0.x), Double($0.y)) }
            let center = polygon.reduce(.zero, +) / 4
            // Deutlich größer als gezeichnet, damit Finger und Stift treffen
            let grown = polygon.map { center + ($0 - center) * 1.6 }
            if polygonContains(grown, Point2(Double(location.x), Double(location.y))) { return handle.normal }
        }
        return nil
    }

    /// Griff unter dem schwebenden Stift hervorheben (gleiche Reihenfolge wie beim Ansetzen: Pfeil, Ebene, Bogen).
    private func updateGizmoHover(at location: CGPoint?) {
        var part: GizmoPart?
        if let location, handleDrag == nil, ringDrag == nil, planeDrag == nil {
            if let handle = handleHit(at: location) {
                part = .arrow(handle.kind)
            } else if let normal = planeHandleHit(at: location) {
                part = .plane(normal)
            } else if let ring = ringHit(at: location) {
                part = .ring(ring.axis)
            }
        }
        guard part != gizmoHover else { return }
        gizmoHover = part
        refresh()
    }

    /// Gezeigte Ziehpfeile: beim Ziehen nur der gegriffene, beim Drehen bzw. Ebenengriff-Ziehen keiner;
    /// gegriffener bzw. überfahrener Pfeil heller und etwas größer.
    private func shownHandleGraphics(_ handles: [DragHandle]) -> [HandleGraphic] {
        if ringDrag != nil || planeDrag != nil { return [] }
        var result: [HandleGraphic] = []
        for handle in handles {
            if let drag = handleDrag, drag.handle.kind != handle.kind { continue }
            // Build 130: Formschräge als runder Pfeil auf dem Winkelring (addTaperRing)
            if handle.kind == .command("taper") { continue }
            let lit = handleDrag != nil || gizmoHover == .arrow(handle.kind)
            let color = lit ? TransformGizmo.highlighted(handle.color) : handle.color
            let scale: Float = lit ? handle.scale * 1.08 : handle.scale
            result.append(HandleGraphic(base: arrowBase(handle), direction: handle.pointing, color: color, scale: scale))
        }
        return result
    }

    /// Punkt der Ebene (durch die Mitte der Auswahl, senkrecht zu normal) unter dem Bildschirmpunkt.
    private func planePoint(at location: CGPoint, normal: Int, origin: SIMD3<Double>) -> SIMD3<Double>? {
        guard let renderer,
              let hit = renderer.camera.intersect(screenPoint: location, viewSize: bounds.size,
                                                  planeOrigin: SIMD3<Float>(origin),
                                                  planeNormal: SIMD3<Float>(Self.axisVector(normal))) else { return nil }
        return SIMD3<Double>(hit)
    }

    /// Konstruktionsachsen (gestrichelt) und -punkte; Ebenen zeichnet refreshPlanes.
    private func addConstructionItems(to groups: inout [LineGroup], perPoint: Double, sketching: Bool) {
        guard let model else { return }
        let reach = Double(planeHalfSize) * 1.6
        var axes: [[SIMD3<Float>]] = []
        var points: [SIMD3<Float>] = []
        for item in model.constructions where !item.isHidden {
            switch item.kind {
            case .axis:
                let a = SIMD3<Float>(item.origin - item.direction * reach)
                let b = SIMD3<Float>(item.origin + item.direction * reach)
                axes += dashed([a, b], dash: Float(6 * perPoint))
            case .point:
                points.append(SIMD3<Float>(item.origin))
            case .plane:
                break
            }
        }
        if !axes.isEmpty || !points.isEmpty {
            groups.append(LineGroup(polylines: axes, color: Self.helperOrange, width: 1.6, dots: points,
                                    dotRadius: 4.5, onTop: !sketching))
        }
        // Vorschau im Konstruieren-Werkzeug: was „Fertig“ erstellt (blau)
        guard let workspace, !sketching else { return }
        if let axis = workspace.pendingAxis, simd_length(axis.direction) > 1e-9 {
            let direction = simd_normalize(axis.direction)
            let a = SIMD3<Float>(axis.origin - direction * reach)
            let b = SIMD3<Float>(axis.origin + direction * reach)
            groups.append(LineGroup(polylines: dashed([a, b], dash: Float(6 * perPoint)), color: Self.previewBlue,
                                    width: 2.2, dots: [SIMD3<Float>(axis.origin)], dotRadius: 4.5, onTop: true))
        }
        if workspace.tool == .construct(.point) {
            groups.append(LineGroup(polylines: [], color: Self.previewBlue, width: 1,
                                    dots: [SIMD3<Float>(workspace.constructPoint)], dotRadius: 6, onTop: true))
        }
    }

    /// Gestrichelter Linienzug (lokal) als einzelne Striche entlang der Länge.
    private func dashed(_ points: [Point2], dash: Double) -> [[Point2]] {
        guard points.count >= 2, dash > 0 else { return [] }
        var result: [[Point2]] = []
        var current: [Point2] = [points[0]]
        var drawing = true
        var left = dash
        for i in 0..<(points.count - 1) {
            var a = points[i]
            let b = points[i + 1]
            var length = simd_distance(a, b)
            while length > 1e-12 {
                let step = min(left, length)
                let p = a + (b - a) / length * step
                if drawing { current.append(p) }
                left -= step
                length -= step
                a = p
                if left <= 1e-12 {
                    if drawing, current.count >= 2 { result.append(current) }
                    drawing.toggle()
                    current = drawing ? [a] : []
                    left = dash
                    if result.count > 2000 { return result }
                }
            }
        }
        if drawing, current.count >= 2 { result.append(current) }
        return result
    }

    private func dashed(_ points: [SIMD3<Float>], dash: Float) -> [[SIMD3<Float>]] {
        guard points.count >= 2, dash > 0 else { return [] }
        var result: [[SIMD3<Float>]] = []
        var drawing = true
        var left = dash
        var current: [SIMD3<Float>] = [points[0]]
        for i in 0..<(points.count - 1) {
            var a = points[i]
            let b = points[i + 1]
            var length = simd_distance(a, b)
            while length > 1e-9 {
                let step = min(left, length)
                let p = a + (b - a) / length * step
                if drawing { current.append(p) }
                left -= step
                length -= step
                a = p
                if left <= 1e-9 {
                    if drawing, current.count >= 2 { result.append(current) }
                    drawing.toggle()
                    current = drawing ? [a] : []
                    left = dash
                    if result.count > 2000 { return result }
                }
            }
        }
        if drawing, current.count >= 2 { result.append(current) }
        return result
    }

    /// Maßlinie mit Hilfslinien und Pfeilen (lokal) und Lage des Maßfelds.
    private func dimensionGeometry(_ dimension: SketchDimension, perPoint: Double)
        -> (lines: [[Point2]], label: Point2, onLine: Bool) {
        let isLiveBox = dimension.id.hasPrefix("box-")
        let arrow = (isLiveBox ? LiveDimensionStyle.arrowLength : 8) * perPoint
        let wing = (isLiveBox ? LiveDimensionStyle.arrowWing : 3) * perPoint
        func arrowHead(at tip: Point2, from tail: Point2) -> [Point2] {
            let t = simd_normalize(tip - tail), n = Point2(-t.y, t.x)
            return [tip - t * arrow + n * wing, tip, tip - t * arrow - n * wing]
        }
        guard dimension.span.count == 2, simd_distance(dimension.span[0], dimension.span[1]) > 1e-9 else {
            return ([], dimension.position + dimension.direction * 10 * perPoint, false)
        }
        let a = dimension.span[0], b = dimension.span[1]
        switch dimension.kind {
        case .width, .height, .length, .distance:
            let n = dimension.direction
            let offset = 28 * perPoint
            let a2 = a + n * offset, b2 = b + n * offset
            let lines = [[a + n * 3 * perPoint, a2 + n * 5 * perPoint], [b + n * 3 * perPoint, b2 + n * 5 * perPoint],
                         [a2, b2], arrowHead(at: a2, from: b2), arrowHead(at: b2, from: a2)]
            return (lines, (a2 + b2) / 2, true)
        case .diameter:
            // Außen: Führungslinie von außen mit Pfeil auf den Rand, gegenüber ein zweiter Pfeil von außen
            let n = simd_normalize(b - a), leader = 24 * perPoint
            let outB = b + n * leader, outA = a - n * arrow * 1.6
            return ([[b, outB], arrowHead(at: b, from: outB), [a, outA], arrowHead(at: a, from: outA)],
                    outB, false)
        case .radius:
            return ([[a, b], arrowHead(at: b, from: a)], b + dimension.direction * 6 * perPoint, false)
        case .angle where dimension.id.hasPrefix("box-"):
            return liveAngleGeometry(dimension, perPoint: perPoint)
        case .angle:
            // Winkel beim Zeichnen: auf der Winkelhalbierenden, mindestens 70 pt vom Linienanfang entfernt
            // (bei kurzen Linien lag das Etikett sonst auf der Linie)
            let bisector = dimension.position - a
            guard simd_length(bisector) > 1e-9 else { return ([], dimension.position, true) }
            let radius = max(simd_length(bisector), 70 * perPoint)
            var lines: [[Point2]] = []
            if abs(dimension.sweep) > 1e-6 {
                let start = atan2(dimension.reference.y, dimension.reference.x)
                let u = Point2(cos(start), sin(start))
                let v = Point2(cos(start + dimension.sweep), sin(start + dimension.sweep))
                if dimension.id.hasSuffix("-absangle") {
                    // Build 43: Winkel zur Waagerechten – kurzer gestrichelter waagerechter Bezugsschenkel
                    lines += dashed([a, a + u * 44 * perPoint], dash: 3 * perPoint)
                }
                if abs(abs(dimension.sweep) - .pi / 2) < 0.05 * .pi / 180 {
                    // Rechter Winkel: kleines Quadrat im Scheitel (Kai)
                    let size = 12 * perPoint
                    lines.append([a + u * size, a + (u + v) * size, a + v * size])
                } else {
                    // Winkelbogen zwischen den Schenkeln
                    let arcRadius = 30 * perPoint
                    let steps = max(6, Int(abs(dimension.sweep) / (.pi / 36)))
                    lines.append((0...steps).map { k in
                        let angle = start + dimension.sweep * Double(k) / Double(steps)
                        return a + Point2(cos(angle), sin(angle)) * arcRadius
                    })
                }
            }
            return (lines, a + simd_normalize(bisector) * radius, true)
        }
    }

    /// Bogenradius der Winkelfelder beim Zeichnen in Bildschirmpunkten: fest, damit der Bogen bei langen Linien nicht
    /// riesig und bei kurzen nicht winzig wird (Kai: „Wirrwarr“).
    private static let liveAngleRadius: Double = 44

    /// SolidCraft-Wertfelder „Winkel“ und „Bogenwinkel“: Bogen mit festem Bildschirmradius vom Bezugsschenkel zur
    /// neuen Linie (Drehsinn wie sweep), bei genau 90° das Quadrat im Scheitel; beim Linienwinkel dazu ein kurzer
    /// gestrichelter waagerechter Bezugsschenkel. Das Feld sitzt außen am Bogen (Feinlage: placeLiveAngleField).
    private func liveAngleGeometry(_ dimension: SketchDimension, perPoint: Double)
        -> (lines: [[Point2]], label: Point2, onLine: Bool) {
        let vertex = dimension.span[0]
        let radius = Self.liveAngleRadius * perPoint
        let start = atan2(dimension.reference.y, dimension.reference.x)
        let sweep = max(min(dimension.sweep, 2 * .pi), -2 * .pi)
        let u = Point2(cos(start), sin(start))
        var lines: [[Point2]] = []
        if dimension.id == "box-Winkel" {
            lines += dashed([vertex, vertex + u * (radius + 14 * perPoint)], dash: 3 * perPoint)
        }
        if abs(abs(sweep) - .pi / 2) < 0.05 * .pi / 180 {
            let v = Point2(cos(start + sweep), sin(start + sweep))
            let size = 12 * perPoint
            lines.append([vertex + u * size, vertex + (u + v) * size, vertex + v * size])
        } else if abs(sweep) > 1e-6 {
            let steps = min(max(8, Int(abs(sweep) / (.pi / 36))), 72)
            lines.append((0...steps).map { k in
                let angle = start + sweep * Double(k) / Double(steps)
                return vertex + Point2(cos(angle), sin(angle)) * radius
            })
        }
        let half = start + sweep / 2
        return (lines, vertex + Point2(cos(half), sin(half)) * radius, false)
    }

    /// Anzeige der SolidCraft-Winkelfelder: ganze Grad, eine Nachkommastelle nur bei getipptem Wert wie 22,5.
    private static func liveAngleText(_ value: Double, locked: Bool) -> String {
        guard value.isFinite, abs(value) < 1e6 else { return "" }
        let tenth = (value * 10).rounded() / 10
        if locked, abs(tenth - tenth.rounded()) > 1e-9 {
            return tenth.formatted(.number.precision(.fractionLength(1)).grouping(.never))
        }
        return "\(Int(value.rounded()))"
    }

    /// Winkelfeld beim Zeichnen außen an den Bogen legen, ohne die neue Linie, den Bezugsschenkel oder ein anderes
    /// Wertfeld (Länge) zu überdecken: zuerst auf der Winkelhalbierenden, sonst jenseits der Linie bzw. unter dem
    /// Bezugsschenkel (feste Liste von vier Lagen, keine offene Schleife).
    private func placeLiveAngleField(_ field: DimensionField, _ dimension: SketchDimension, perPoint: Double,
                                     avoiding others: [CGRect]) {
        guard let renderer, let sketch, dimension.span.count == 2 else { return }
        let plane = sketch.plane
        let viewSize = bounds.size
        let project = { (p: Point2) -> CGPoint? in
            renderer.camera.project(SIMD3<Float>(plane.world(p)), viewSize: viewSize)
        }
        let vertex = dimension.span[0]
        let radius = Self.liveAngleRadius * perPoint
        let start = atan2(dimension.reference.y, dimension.reference.x)
        let sweep = max(min(dimension.sweep, 2 * .pi), -2 * .pi)
        let side: Double = sweep < 0 ? -1 : 1
        guard let vertexS = project(vertex), let endS = project(dimension.span[1]),
              let refS = project(vertex + Point2(cos(start), sin(start)) * (radius + 14 * perPoint)) else { return }
        let segments: [(CGPoint, CGPoint)] = [(vertexS, endS), (vertexS, refS)]
        let size = field.bounds.size
        func blocked(_ center: CGPoint) -> Bool {
            let rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                              width: size.width, height: size.height).insetBy(dx: -3, dy: -3)
            if others.contains(where: { $0.intersects(rect) }) { return true }
            for (a, b) in segments {
                for k in 0...24 {
                    let t = CGFloat(k) / 24
                    if rect.contains(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) { return true }
                }
            }
            return false
        }
        let degree = Double.pi / 180
        let angles: [Double] = [start + sweep / 2, start + sweep + side * 30 * degree,
                                start + sweep + side * 60 * degree, start - side * 30 * degree]
        var fallback: CGPoint?
        for angle in angles {
            let direction = Point2(cos(angle), sin(angle))
            guard let anchor = project(vertex + direction * radius),
                  let tip = project(vertex + direction * (radius + 10 * perPoint)) else { continue }
            var dx = tip.x - anchor.x, dy = tip.y - anchor.y
            let length = max((dx * dx + dy * dy).squareRoot(), 1e-6)
            dx /= length
            dy /= length
            let distance = abs(dx) * size.width / 2 + abs(dy) * size.height / 2 + 6
            let center = CGPoint(x: anchor.x + dx * distance, y: anchor.y + dy * distance)
            if fallback == nil { fallback = center }
            if !blocked(center) {
                field.center = center
                return
            }
        }
        if let fallback { field.center = fallback }
    }

    // MARK: Lupe beim Kalibrieren

    /// Lupe über dem Stift: zeigt den Bildausschnitt unter der Spitze dreifach vergrößert mit Fadenkreuz, damit
    /// Anfang und Ende der bekannten Strecke genau getroffen werden (Kai).
    private func updateCalibrationLoupe(at location: CGPoint) {
        guard let renderer, let workspace, let model, let canvas = workspace.calibrationCanvas,
              let ray = renderer.camera.ray(through: location, viewSize: bounds.size),
              let local = workspace.calibrationPoint(origin: SIMD3<Double>(ray.origin),
                                                     direction: SIMD3<Double>(ray.direction)) else {
            calibrationLoupe.isHidden = true
            return
        }
        // Foto einmal laden und behalten
        if loupeImage?.file != canvas.fileName {
            if let url = model.canvasURL(canvas), let image = UIImage(contentsOfFile: url.path(percentEncoded: false)) {
                loupeImage = (canvas.fileName, image)
            } else {
                loupeImage = nil
            }
        }
        guard let image = loupeImage?.image, image.size.width > 0, canvas.width > 0 else {
            calibrationLoupe.isHidden = true
            return
        }
        // Lage im Bild (0…1, y nach unten wie in der Bilddatei)
        let height: Double = canvas.width * canvas.aspect
        let u: Double = (local.x - (canvas.offset.x - canvas.width / 2)) / canvas.width
        let v: Double = 1 - (local.y - (canvas.offset.y - height / 2)) / height
        let pixel = CGPoint(x: u * Double(image.size.width), y: v * Double(image.size.height))
        // Bildpixel je Bildschirmpunkt, damit die Lupe dreifach vergrößert, egal wie weit gezoomt ist
        let mmPerPoint = Double(renderer.camera.worldUnitsPerPoint(viewHeight: Float(bounds.height)))
        let pixelsPerPoint: Double = mmPerPoint * Double(image.size.width) / canvas.width
        let side = Double(calibrationLoupe.bounds.width)
        let span = CGFloat(max(side / 3 * pixelsPerPoint, 4))
        calibrationLoupe.show(image, around: pixel, span: span)
        // Über dem Stift, im Bild halten
        let half = calibrationLoupe.bounds.width / 2
        var center = CGPoint(x: location.x, y: location.y - half - 40)
        if center.y - half < safeAreaInsets.top + 8 { center.y = location.y + half + 40 }
        center.x = min(max(center.x, half + 8), bounds.width - half - 8)
        calibrationLoupe.center = center
        calibrationLoupe.isHidden = false
        bringSubviewToFront(calibrationLoupe)
    }

    // MARK: Maße am Element

    /// Maße des Elements beim Aufziehen (nur Anzeige) und danach als Eingabefelder direkt am Element.
    private func updateDimensionFields() {
        guard let renderer, let sketch else { return }
        let dimensions = sketch.isActive && !sketch.isChoosingPlane ? sketch.visibleDimensions : []
        let plane = sketch.plane
        let perPoint = Double(renderer.camera.worldUnitsPerPoint(viewHeight: Float(bounds.height)))
        var shown = Set<String>()
        var liveAngles: [(DimensionField, SketchDimension)] = []
        for dimension in dimensions {
            let field = dimensionFields[dimension.id] ?? makeDimensionField(dimension.id)
            let geometry = dimensionGeometry(dimension, perPoint: perPoint)
            let anchorWorld = SIMD3<Float>(plane.world(geometry.label))
            let tipWorld = SIMD3<Float>(plane.world(geometry.label + dimension.direction * perPoint * 10))
            guard let anchor = renderer.camera.project(anchorWorld, viewSize: bounds.size),
                  let tip = renderer.camera.project(tipWorld, viewSize: bounds.size) else { continue }
            shown.insert(dimension.id)
            field.allowsEditing = dimension.isEditable
            field.isFine = dimension.id.hasPrefix("mark-")
            field.isLive = dimension.id.hasPrefix("box-")
            let conflictText = liveConflicts[dimension.id]
            field.hasConflict = conflictText != nil
            field.expression = sketch.expression(of: dimension)
            // Mit einer Variable verknüpft: ƒ vor dem Wert (wie Fusion 360 „fx“)
            field.prefix = field.expression == nil ? dimension.prefix : "ƒ " + dimension.prefix
            if !field.isFirstResponder {
                if let conflictText {
                    // Ungültig getippter Wert bleibt rot stehen, bis neu getippt wird
                    field.text = conflictText
                } else if dimension.kind == .angle, dimension.id.hasPrefix("box-") {
                    field.text = Self.liveAngleText(dimension.value, locked: dimension.lockState == true)
                } else if dimension.kind == .angle {
                    // Winkel nur in ganzen Grad (Kai)
                    let degrees = Int(dimension.value.rounded())
                    field.text = dimension.isEditable ? "\(degrees)" : "\(degrees)°"
                } else {
                    // Länge in der Projekteinheit (mm, cm oder Zoll)
                    field.text = LengthUnit.current.number(dimension.value)
                }
                // Kai: 15°-Schritte (15, 30, 45 …) rot zeigen; einrasten erst nach kurzem Verweilen
                let isStepAngle = dimension.id == "live-angle" && dimension.value.isFinite
                    && abs(dimension.value) < 1e6 && Int(dimension.value.rounded()) % 15 == 0
                if !field.isLive {
                    field.textColor = isStepAngle || (dimension.id == "live-angle" && sketch.angleCandidate)
                        ? UIColor.systemRed : SketchTheme.UI.fieldText
                }
            }
            field.lockState = dimension.lockState
            // Build 100 (Kai): Beim Zeichnen sind fertige Maße kein Ziel für den Stift – sonst fing das Maßfeld den
            // Strich ab statt Linie/Punkt. Mit „Auswählen“ lassen sie sich weiter antippen und ändern.
            let drawing = sketch.tool != .select
            field.isUserInteractionEnabled = !drawing || field.isLive || field.isFirstResponder
                || dimension.id.hasPrefix("live-") || dimension.id == openingDimensionID
            let id = dimension.id
            // Kai: feste Maße schlank als kleines Schloss; antippen klappt das Maß auf und öffnet die Eingabe
            let collapses = sketch.collapsesLockedDimensions && dimension.lockState == true
                && !field.isFirstResponder && !expandedDimensions.contains(id) && !id.hasPrefix("box-")
            field.isCollapsed = collapses
            if collapses {
                field.onLockTap = { [weak self, weak field] in
                    guard let self else { return }
                    self.expandedDimensions.insert(id)
                    self.refresh()
                    guard let field else { return }
                    field.isCollapsed = false
                    field.sizeToFit()
                    if field.allowsEditing { field.becomeFirstResponder() }
                }
            } else {
                field.onLockTap = { [weak self] in
                    self?.sketch?.toggleDimensionLock(id: id)
                    self?.refresh()
                }
            }
            field.sizeToFit()
            var dx = tip.x - anchor.x, dy = tip.y - anchor.y
            let length = max((dx * dx + dy * dy).squareRoot(), 1e-6)
            dx /= length
            dy /= length
            // Auf der Maßlinie mittig, sonst neben das Element, Abstand passend zur Größe des Felds
            let extent = abs(dx) * field.bounds.width / 2 + abs(dy) * field.bounds.height / 2
            var distance = geometry.onLine ? 0 : extent
            // Nie auf der gemessenen Linie: beim Zeichnen lag das Feld sonst teils über der Linie (Kai sah die
            // Länge nicht). Abstand Feldmitte–Linie mindestens halbe Feldgröße plus Luft.
            if geometry.onLine, dimension.span.count == 2,
               let a = renderer.camera.project(SIMD3<Float>(plane.world(dimension.span[0])), viewSize: bounds.size),
               let b = renderer.camera.project(SIMD3<Float>(plane.world(dimension.span[1])), viewSize: bounds.size) {
                let gap = anchor.distance(toSegment: a, b)
                distance = max(0, extent + 6 - gap)
            }
            field.center = CGPoint(x: anchor.x + dx * distance, y: anchor.y + dy * distance)
            field.isHidden = false
            if dimension.kind == .angle, dimension.id.hasPrefix("box-") { liveAngles.append((field, dimension)) }
        }
        // SolidCraft-Winkelfelder zuletzt legen, damit sie dem Längenfeld ausweichen können
        for (field, dimension) in liveAngles {
            let others = dimensionFields.filter { $0.key != dimension.id && $0.key.hasPrefix("box-") && shown.contains($0.key) }
                .map { $0.value.frame }
            placeLiveAngleField(field, dimension, perPoint: perPoint, avoiding: others)
        }
        // Konflikt endet mit seinem Feld (nächste Stufe, Form fertig oder verworfen)
        liveConflicts = liveConflicts.filter { shown.contains($0.key) }
        for (id, field) in dimensionFields where !shown.contains(id) {
            if field.isFirstResponder {
                field.appliesOnEnd = false
                field.resignFirstResponder()
            }
            field.isHidden = true
        }
        placeKeypad()
    }

    /// Ziffernfeld neben das bearbeitete Maß: darunter, sonst darüber, immer ganz im Bild.
    private func placeKeypad() {
        guard let field = dimensionFields.values.first(where: { $0.isFirstResponder && !$0.isHidden }) else {
            keypad.isHidden = true
            return
        }
        let size = keypad.sizeThatFits(.zero)
        let gap: CGFloat = 12
        var y = field.frame.maxY + gap
        if y + size.height > bounds.height - safeAreaInsets.bottom - 90 {
            y = field.frame.minY - gap - size.height
        }
        let margin: CGFloat = 8
        let x = min(max(field.center.x - size.width / 2, margin), max(bounds.width - size.width - margin, margin))
        y = min(max(y, safeAreaInsets.top + margin), max(bounds.height - size.height - margin, margin))
        keypad.frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
        bringSubviewToFront(keypad)
        keypad.isHidden = false
    }

    private func keypadPressed(_ key: DimensionKeypad.Key) {
        guard let field = dimensionFields.values.first(where: { $0.isFirstResponder }) else { return }
        switch key {
        case .text(let text):
            field.insertText(text)
        case .delete:
            field.deleteBackward()
        case .clear:
            field.text = ""
        case .negate:
            let text = (field.text ?? "").trimmingCharacters(in: .whitespaces)
            field.text = text.hasPrefix("-") || text.hasPrefix("−") ? String(text.dropFirst()) : "-" + text
        case .lock:
            field.onLockTap?()
        case .keyboard:
            // Umschalten zwischen Rechner-Tastatur und Bildschirmtastatur (für Variablennamen und Formeln)
            if field.inputView == nil {
                field.inputView = UIView(frame: .zero)
                field.keyboardType = .decimalPad
            } else {
                field.inputView = nil
                field.keyboardType = .asciiCapable
            }
            field.reloadInputViews()
        case .createVariable:
            field.appliesOnEnd = false
            field.resignFirstResponder()
            workspace?.showsVariables = true
        case .cancel:
            field.appliesOnEnd = false
            field.resignFirstResponder()
        case .done:
            field.resignFirstResponder()
            // SolidCraft: Enter setzt den Punkt mit den gesperrten Werten (nicht bei ungültigem Wert)
            if field.dimensionID.hasPrefix("box-"), liveConflicts[field.dimensionID] == nil { sketch?.placeLocked() }
            refresh()
            return
        }
        field.sizeToFit()
        keypad.lockState = field.lockState
    }

    private func makeDimensionField(_ id: String) -> DimensionField {
        let field = DimensionField(dimensionID: id)
        field.delegate = self
        field.isHidden = true
        addSubview(field)
        dimensionFields[id] = field
        return field
    }

    /// Eingabe übernehmen: Zahl oder Formel (z. B. „2 × wand + 5“, „1,5 cm“); verwendet sie Projektvariablen,
    /// bleibt das Maß mit ihnen verknüpft.
    private func apply(_ field: DimensionField) {
        let text = (field.text ?? "").trimmingCharacters(in: .whitespaces)
        // SolidCraft-Wertfeld: Text sperren (leer = wieder frei), auch negative Bogenwinkel
        if field.dimensionID.hasPrefix("box-"), let sketch {
            let key = String(field.dimensionID.dropFirst(4))
            sketch.lockLiveValue(key, text: text, variables: model?.variableValues ?? [:])
            // Nicht übernommen (Formel- oder Bereichsfehler): Feld rot mit dem getippten Text
            let accepted = text.isEmpty || sketch.options.locked[key] == text
            liveConflicts[field.dimensionID] = accepted ? nil : text
            field.hasConflict = !accepted
            refresh()
            return
        }
        guard !text.isEmpty, let sketch else { return }
        let values = model?.variableValues ?? [:]
        do {
            // Winkel in Grad, Längen in der Projekteinheit
            let isAngle = sketch.visibleDimensions.first { $0.id == field.dimensionID }?.kind == .angle
            let value = try isAngle ? Formula.evaluate(text, variables: values)
                : Formula.evaluateLength(text, variables: values)
            // Build 43: Winkel zur Waagerechten darf 0 bzw. negativ sein (−30° = schräg nach unten)
            guard value > 0 || field.dimensionID.hasSuffix("-absangle") else {
                sketch.notice = "Das Maß muss größer als 0 sein."
                return
            }
            let linked = Formula.names(in: text).contains { values[$0] != nil } ? text : nil
            sketch.setDimension(id: field.dimensionID, to: value, expression: linked)
        } catch {
            sketch.notice = "Formel „\(text)“: \(error.localizedDescription)"
        }
        refresh()
    }

    // MARK: Ebenenscheiben

    /// Die drei Standardebenen durch den Ursprung (Normale, u, v).
    private static let basePlanes: [(normal: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>)] = [
        ([0, 0, 1], [1, 0, 0], [0, 1, 0]),
        ([0, 1, 0], [1, 0, 0], [0, 0, 1]),
        ([1, 0, 0], [0, 1, 0], [0, 0, 1]),
    ]

    /// Halbe Kantenlänge der Scheiben, passend zur Modellgröße.
    private var planeHalfSize: Float {
        guard let bounds = model?.mesh.bounds else { return 30 }
        let extent = max(simd_reduce_max(simd_abs(bounds.min)), simd_reduce_max(simd_abs(bounds.max)))
        return max(30, extent * 1.1)
    }

    /// Welche Seite der Standardebene index die Kamera sieht.
    private func facingSide(ofBasePlane index: Int) -> BasePlane {
        let eye = renderer?.camera.position ?? SIMD3<Float>(1, -1, 1)
        switch index {
        case 0: return eye.z >= 0 ? .top : .bottom
        case 1: return eye.y <= 0 ? .front : .back
        default: return eye.x >= 0 ? .right : .left
        }
    }

    /// Antippbare Felder der Standardebenen bei der Ebenenwahl, wie bei Shapr3D klein und neben dem Ursprung:
    /// XY vorn rechts, XZ rechts oben, YZ vorn oben (Mittelpunkt, Richtungen, halbe Kantenlänge).
    /// Die Größe richtet sich nach dem Bildschirm (etwa 80 Punkte), damit die Felder bei jedem Zoom gut zu treffen sind.
    /// Kai: immer klein und mittig am Ursprung, ohne Beschriftung – auch wenn schon Körper da sind.
    private var basePlaneSquares: [(index: Int, center: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, half: Float)] {
        let perPoint = renderer?.camera.worldUnitsPerPoint(at: .zero, viewHeight: Float(max(bounds.height, 1))) ?? 0.3
        let half = 40 * perPoint
        let offset = half * 1.8
        let sides: [SIMD2<Float>] = [[1, -1], [1, 1], [-1, 1]]
        // Build 103 (Kai): Liegt ein Körper auf dem Ursprung, verdeckte er die Felder – sie rücken dann neben die
        // Szene (außerhalb ihres Umrisses in Richtung u bzw. v), damit sie sichtbar und antippbar bleiben.
        let box = model?.mesh.bounds
        return Self.basePlanes.indices.map { index -> (index: Int, center: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, half: Float) in
            let plane = Self.basePlanes[index]
            var du = sides[index].x * offset, dv = sides[index].y * offset
            if let box {
                let corners: [SIMD3<Float>] = (0..<8).map { k in
                    SIMD3(k & 1 == 0 ? box.min.x : box.max.x, k & 2 == 0 ? box.min.y : box.max.y,
                          k & 4 == 0 ? box.min.z : box.max.z)
                }
                let us = corners.map { simd_dot($0, plane.u) }, vs = corners.map { simd_dot($0, plane.v) }
                let gap = half * 1.25
                if let lo = us.min(), let hi = us.max() {
                    du = sides[index].x > 0 ? max(du, hi + gap) : min(du, lo - gap)
                }
                if let lo = vs.min(), let hi = vs.max() {
                    dv = sides[index].y > 0 ? max(dv, hi + gap) : min(dv, lo - gap)
                }
            }
            let center = plane.u * du + plane.v * dv
            return (index, center, plane.u, plane.v, half)
        }
    }

    /// Konstruktionsebenen zum Antippen; die Standardebenen zeichnet updateLines als Felder.
    private func refreshPlanes() {
        guard let renderer, let sketch else { return }
        let half = planeHalfSize
        var graphics: [PlaneGraphic] = []
        var labels: [(text: String, position: SIMD3<Float>)] = []
        // Konstruktionsebenen (beim Skizzieren ausgeblendet, bei der Ebenenwahl antippbar)
        if !sketch.isActive || sketch.isChoosingPlane, let model {
            for item in model.constructions where item.kind == .plane && !item.isHidden {
                let frame = item.sketchPlane
                graphics.append(PlaneGraphic(center: SIMD3<Float>(item.origin), u: SIMD3<Float>(frame.u),
                                             v: SIMD3<Float>(frame.v), halfSize: half * 0.6,
                                             color: SIMD3(0.95, 0.6, 0.2)))
                labels.append((item.name, SIMD3<Float>(item.origin + (frame.u + frame.v) * Double(half) * 0.5)))
            }
        }
        // Vorschau der Konstruktionsebene, die „Fertig“ erstellt
        if !sketch.isActive, let pending = workspace?.pendingPlane {
            let frame = SketchPlane(point: pending.origin, normal: pending.normal, isOnFace: false)
            graphics.append(PlaneGraphic(center: SIMD3<Float>(pending.origin), u: SIMD3<Float>(frame.u),
                                         v: SIMD3<Float>(frame.v), halfSize: half * 0.6,
                                         color: SIMD3(0.2, 0.5, 0.98)))
            labels.append(("Neue Ebene", SIMD3<Float>(pending.origin + (frame.u + frame.v) * Double(half) * 0.5)))
        }
        // Beim Skizzieren keine Scheibe: die ganze Ebene ist Zeichenfläche
        renderer.planes = graphics

        while planeLabels.count < labels.count {
            let label = PaddedLabel()
            label.font = .systemFont(ofSize: 13, weight: .semibold)
            label.textColor = .white
            label.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.85)
            label.layer.cornerRadius = 8
            label.layer.masksToBounds = true
            label.isUserInteractionEnabled = false
            addSubview(label)
            planeLabels.append(label)
        }
        for (index, label) in planeLabels.enumerated() {
            guard index < labels.count,
                  let point = renderer.camera.project(labels[index].position, viewSize: bounds.size) else {
                label.isHidden = true
                continue
            }
            label.text = labels[index].text
            label.sizeToFit()
            label.center = point
            label.isHidden = false
        }
    }

    /// Getroffene Standardebene (vorderstes Feld unter dem Finger) und Abstand entlang des Sehstrahls.
    /// Die Trefferfläche ist etwas größer als das Feld, damit es sich mit dem Finger leicht treffen lässt.
    private func basePlaneHit(ray: (origin: SIMD3<Float>, direction: SIMD3<Float>)) -> (side: BasePlane, t: Float, index: Int)? {
        var best: (side: BasePlane, t: Float, index: Int)?
        for square in basePlaneSquares {
            let normal = Self.basePlanes[square.index].normal
            let denominator = simd_dot(ray.direction, normal)
            guard abs(denominator) > 1e-6 else { continue }
            let t = -simd_dot(ray.origin, normal) / denominator
            guard t > 0, t < (best?.t ?? .infinity) else { continue }
            let d = ray.origin + t * ray.direction - square.center
            let reach = square.half * 1.25
            guard abs(simd_dot(d, square.u)) <= reach, abs(simd_dot(d, square.v)) <= reach else { continue }
            best = (facingSide(ofBasePlane: square.index), t, square.index)
        }
        return best
    }

    /// Konstruktionsebene unter dem Sehstrahl (für die Skizzenebenen-Wahl).
    private func constructionPlaneHit(ray: (origin: SIMD3<Float>, direction: SIMD3<Float>)) -> (plane: SketchPlane, t: Float)? {
        guard let model else { return nil }
        let half = planeHalfSize * 0.6
        var best: (plane: SketchPlane, t: Float)?
        for item in model.constructions where item.kind == .plane && !item.isHidden {
            let frame = item.sketchPlane
            let normal = SIMD3<Float>(frame.normal)
            let denominator = simd_dot(ray.direction, normal)
            guard abs(denominator) > 1e-6 else { continue }
            let t = simd_dot(SIMD3<Float>(item.origin) - ray.origin, normal) / denominator
            guard t > 0, t < (best?.t ?? .infinity) else { continue }
            let d = ray.origin + t * ray.direction - SIMD3<Float>(item.origin)
            guard abs(simd_dot(d, SIMD3<Float>(frame.u))) <= half, abs(simd_dot(d, SIMD3<Float>(frame.v))) <= half else {
                continue
            }
            best = (frame, t)
        }
        return best
    }

    // MARK: Bilder und Kurzzeichen

    /// Bilder (Canvas) als Texturen an den Renderer geben.
    private func updateCanvases() {
        guard let renderer, let model, let device else { return }
        var graphics: [CanvasGraphic] = []
        for canvas in model.canvases where !canvas.isHidden {
            var texture = canvasTextures[canvas.fileName]
            if texture == nil, let url = model.canvasURL(canvas) {
                texture = try? MTKTextureLoader(device: device).newTexture(URL: url, options: [
                    .SRGB: true, .origin: MTKTextureLoader.Origin.topLeft.rawValue,
                ])
                canvasTextures[canvas.fileName] = texture
            }
            guard let texture else { continue }
            graphics.append(CanvasGraphic(texture: texture, corners: canvas.corners.map { SIMD3<Float>($0) },
                                          opacity: Float(canvas.opacity)))
        }
        renderer.canvases = graphics
    }

    /// Kurzzeichen der Einschränkungen neben den Elementen.
    private func updateBadges() {
        guard let renderer, let sketch else { return }
        let badges = sketch.isActive && !sketch.isChoosingPlane && sketch.showsConstraintBadges ? sketch.constraintBadges : []
        while badgeLabels.count < badges.count {
            // Schlank (Kai): kleine Schrift, feiner Rand
            let label = PaddedLabel()
            label.insets = UIEdgeInsets(top: 1, left: 4, bottom: 1, right: 4)
            label.font = .systemFont(ofSize: 9, weight: .medium)
            label.textColor = SketchTheme.UI.glyphText
            label.backgroundColor = SketchTheme.UI.glyphBackground
            label.layer.cornerRadius = 4
            label.layer.borderWidth = 0.5
            label.layer.borderColor = SketchTheme.UI.glyphEdge.resolvedColor(with: traitCollection).cgColor
            label.layer.masksToBounds = true
            label.isUserInteractionEnabled = false
            addSubview(label)
            badgeLabels.append(label)
        }
        let plane = sketch.plane
        for (index, label) in badgeLabels.enumerated() {
            guard index < badges.count,
                  let point = renderer.camera.project(SIMD3<Float>(plane.world(badges[index].position)),
                                                      viewSize: bounds.size) else {
                label.isHidden = true
                continue
            }
            label.text = badges[index].text
            label.sizeToFit()
            label.center = CGPoint(x: point.x + 10, y: point.y - 10)
            label.isHidden = false
        }
    }

    /// Maß-Etikett an der Pfeilspitze des ersten Ziehpfeils.
    private func updateValueLabel(_ handles: [DragHandle]) {
        guard let renderer, ringDrag == nil, planeDrag == nil,
              let handle = handles.first(where: { $0.value != 0 }) ?? handles.first,
              !handle.isMove || handles.count == 3 else {
            valueLabel.isHidden = true
            return
        }
        let shown = handleDrag?.handle.kind ?? handle.kind
        let active = handles.first { $0.kind == shown } ?? handle
        let base = arrowBase(active)
        let length = Renderer.handleLength * active.scale * renderer.camera.worldUnitsPerPoint(at: base, viewHeight: Float(bounds.height))
        guard let foot = renderer.camera.project(base, viewSize: bounds.size),
              let tip = renderer.camera.project(base + active.pointing * length, viewSize: bounds.size) else {
            valueLabel.isHidden = true
            return
        }
        if active.kind == .scale, let workspace {
            // Skalieren: Faktor statt Länge
            valueLabel.text = "× " + workspace.scaleFactors.x.formatted(.number.precision(.fractionLength(2)))
        } else if active.kind == .radius, let radius = workspace?.currentRadius {
            // Rundung: neuer Radius statt Versatz
            valueLabel.text = "R " + LengthUnit.current.format(radius)
        } else {
            valueLabel.text = LengthUnit.current.format(active.value)
        }
        if let text = commandValueText(active) { valueLabel.text = text }
        valueLabelHandle = active.kind == .scale || active.kind == .radius || active.isMove ? nil : (active.kind, active.value)
        valueLabel.sizeToFit()
        // Wie in Fusion 360: Wertfeld neben dem Pfeil (seitlich auf Höhe der Spitze), nicht auf der Spitze
        var dx = tip.x - foot.x, dy = tip.y - foot.y
        let screenLength = max((dx * dx + dy * dy).squareRoot(), 1e-6)
        dx /= screenLength
        dy /= screenLength
        // Seite rechts vom Pfeil auf dem Bildschirm (nach oben zeigend: rechts daneben)
        let side = CGPoint(x: -dy, y: dx)
        let sideways = abs(side.x) * valueLabel.bounds.width / 2 + abs(side.y) * valueLabel.bounds.height / 2 + 14
        let along = CGPoint(x: foot.x + (tip.x - foot.x) * 0.75, y: foot.y + (tip.y - foot.y) * 0.75)
        valueLabel.center = CGPoint(x: along.x + (side.x >= 0 ? side.x : -side.x) * sideways,
                                    y: along.y + (side.x >= 0 ? side.y : -side.y) * sideways)
        valueLabel.isHidden = false
    }

    // MARK: Ziehpfeile

    private func handleHit(at point: CGPoint) -> DragHandle? {
        guard let renderer, let workspace else { return nil }
        var best: (distance: CGFloat, handle: DragHandle)?
        // Build 130: runder Formschräge-Pfeil auf dem Ring
        if let ring = taperRing() {
            let screen = taperArrow(ring).compactMap { renderer.camera.project($0, viewSize: bounds.size) }
            if screen.count > 1 {
                let distance = (1..<screen.count).map { point.distance(toSegment: screen[$0 - 1], screen[$0]) }.min() ?? .infinity
                if distance <= 30 { best = (distance, ring.handle) }
            }
        }
        for handle in workspace.handles where handle.kind != .command("taper") {
            let base = arrowBase(handle)
            let length = Renderer.handleLength * handle.scale * renderer.camera.worldUnitsPerPoint(at: base, viewHeight: Float(bounds.height))
            guard let a = renderer.camera.project(base, viewSize: bounds.size),
                  let b = renderer.camera.project(base + handle.pointing * length, viewSize: bounds.size) else {
                continue
            }
            let distance = point.distance(toSegment: a, b)
            // N2 (Build 41): der Kantenpfeil sitzt an der Kantenmitte. Antippen an der Kante selbst bzw. neben dem
            // Fuß (erstes Viertel des Pfeils) geht an die Kantenauswahl weiter (abwählen, Nachbarkante wählen);
            // nur der Pfeil selbst fängt die Berührung.
            if handle.kind == .edge {
                let ab = CGPoint(x: b.x - a.x, y: b.y - a.y)
                let lengthSquared = ab.x * ab.x + ab.y * ab.y
                if lengthSquared > 100 {
                    let t = ((point.x - a.x) * ab.x + (point.y - a.y) * ab.y) / lengthSquared
                    if t < 0.25 { continue }
                }
            }
            if distance <= 30, distance < (best?.distance ?? .infinity) {
                best = (distance, handle)
            }
        }
        return best?.handle
    }

    /// Fuß des gezeichneten Pfeils: wie in Fusion 360 direkt auf dem Profil bzw. der Fläche (Mitte); der
    /// Kantenpfeil setzt knapp neben der Kante an, Verschiebe-Pfeile am Mittelpunkt.
    private func arrowBase(_ handle: DragHandle) -> SIMD3<Float> {
        guard handle.kind == .edge || handle.kind == .offset, let renderer else { return handle.base }
        let gap = 6 * renderer.camera.worldUnitsPerPoint(at: handle.base, viewHeight: Float(bounds.height))
        return handle.base + handle.pointing * gap
    }

    /// Parameter entlang der Pfeilachse: nächster Punkt zwischen Sehstrahl und Achse.
    private func axisParameter(at point: CGPoint, handle: DragHandle) -> Float? {
        guard let renderer, let ray = renderer.camera.ray(through: point, viewSize: bounds.size) else { return nil }
        let d = handle.direction, r = ray.direction
        let w = handle.axisOrigin - ray.origin
        let b = simd_dot(d, r)
        let denominator = 1 - b * b
        // Zeigt der Pfeil fast genau zur Kamera, ist die Lage entlang der Achse nicht bestimmbar.
        guard denominator > 1e-4 else { return nil }
        return (b * simd_dot(r, w) - simd_dot(d, w)) / denominator
    }

    /// Skalieren: Die vergrößerte Auswahl (Kugel um die Mitte, Radius = Wert des Pfeils) darf die Kamera nicht
    /// einschließen, sonst sieht man nur noch Innenseiten und der Körper scheint zu verschwinden (Kai bei etwa
    /// 4×). Nie unter den Wert beim Ansetzen, damit der Pfeil nah herangezoomt nicht zurückspringt; nach dem
    /// Loslassen passt keepScaledSelectionInView das Bild an, dann lässt sich weiterziehen.
    private func limitedScaleValue(_ value: Double, handle: DragHandle) -> Double {
        guard let renderer, !renderer.camera.isOrthographic else { return value }
        let eyeDistance = Double(simd_distance(renderer.camera.position, handle.axisOrigin))
        let limit: Double = max(eyeDistance * 0.9, handle.value)
        return min(value, limit)
    }

    /// Skalieren: Steckt die Kamera in der vergrößerten Auswahl (bzw. überragt sie in der Parallelprojektion das
    /// Bild weit), sieht man nur noch Innenseiten – der Körper scheint zu verschwinden. Dann nach dem Ziehen bzw.
    /// nach dem Eintippen des Faktors auf die skalierte Auswahl einpassen. Nicht während des Ziehens, sonst
    /// wanderte der Pfeil unter dem Stift weg und der Faktor liefe davon.
    private func keepScaledSelectionInView() {
        guard let renderer, let model, let workspace, workspace.tool == .scale, model.hasPreview,
              handleDrag == nil, scaleViewRevision != model.revision else { return }
        scaleViewRevision = model.revision
        guard workspace.scaleFactors.max() > 1 else { return }
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for body in model.selectedBodies {
            guard let box = model.mesh.bounds(ofBody: body) else { continue }
            low = simd_min(low, box.min)
            high = simd_max(high, box.max)
        }
        guard low.x <= high.x else { return }
        let camera = renderer.camera
        let radius: Float = simd_length(high - low) / 2
        let center: SIMD3<Float> = (low + high) / 2
        let tooBig: Bool
        if camera.isOrthographic {
            let halfHeight: Float = camera.distance * tan(camera.fieldOfView / 2)
            tooBig = radius > halfHeight * 1.5
        } else {
            tooBig = radius > simd_distance(camera.position, center) * 0.8
        }
        guard tooBig else { return }
        renderer.camera.frame(min: low, max: high)
        cameraMoved()
    }

    /// Ziehpfeile folgen dem im U-Menü gewählten Raster, wenn Raster-Fang aktiv ist.
    /// Ohne Raster-Fang bleibt die vom Zoom abhängige Rastweite erhalten.
    private func dragStep(at point: SIMD3<Float>, for kind: HandleKind? = nil) -> Double {
        let fineRadius = kind == .edge || kind == .radius || kind == .command("radius")
        if kind != .command("taper"), let sketch, sketch.snapEnabled, sketch.snapKinds.contains(.grid),
           sketch.gridStep.isFinite, sketch.gridStep > 0 {
            return fineRadius ? min(sketch.gridStep, 0.1) : sketch.gridStep
        }
        guard let renderer else { return 0.5 }
        let perPoint = Double(renderer.camera.worldUnitsPerPoint(at: point, viewHeight: Float(bounds.height)))
        let step = [0.001, 0.01, 0.1, 0.5, 1, 5, 10].first { $0 >= perPoint * 3 } ?? 10
        return fineRadius ? min(step, 0.1) : step
    }

    // MARK: Skizze

    // MARK: Rahmenauswahl

    /// Ab dieser Größe (Punkte) ist ein Zug ein Rahmen, darunter ein Tippen.
    private static let boxMinimum: CGFloat = 8

    /// Stift immer, Finger nur mit eingeschalteter „Rahmenauswahl“ (Modellmodus, Auswahl bzw. Körperwerkzeuge).
    private func acceptsForBox(_ touch: UITouch) -> Bool {
        guard let workspace, workspace.acceptsBoxSelection else { return false }
        return touch.type == .pencil || (workspace.boxSelects && touch.type == .direct)
    }

    /// Skizze, Werkzeug „Auswählen“: Stift (bzw. zeichnender Finger) setzt ins Leere – Rahmen bzw. Lasso
    /// wählt Skizzenelemente (auf einem Element bleibt es beim Ziehen). Ein gemerkter Punkt bzw. seine
    /// Mittellinie geht dem Lasso vor: Antippen wählt ihn (ziehen lässt er sich nicht, er ist eine Mitte).
    private func acceptsForSketchBox(_ touch: UITouch) -> Bool {
        guard acceptsForSketch(touch), let sketch, sketch.tool == .select, sketch.pendingAction == nil,
              let point = sketchPoint(for: touch) else { return false }
        // Auch Text: auf der Schrift aufsetzen verschiebt ihn (wie beginSelectDrag), statt ein Lasso zu beginnen
        guard sketch.pick(at: point, tolerance: snapTolerance, includeText: true) == nil else { return false }
        // Spline-Tangentengriffe
        guard !sketch.hitsSplineHandle(at: point, tolerance: snapTolerance) else { return false }
        guard !sketch.hitsRadiusHandle(at: point, tolerance: snapTolerance) else { return false }
        guard !sketch.hitsTextTransformHandle(at: point, tolerance: snapTolerance) else { return false }
        guard !sketch.hitsTextDeformHandle(at: point, tolerance: snapTolerance) else { return false }
        guard !sketch.hitsSelectionTransformHandle(at: point, tolerance: snapTolerance) else { return false }
        return sketch.markIndex(at: point, tolerance: snapTolerance, curveHit: false) == nil
    }

    /// Rahmen bzw. Lasso fertig: Skizzenelemente oder Körper wählen.
    private func finishBox(at end: CGPoint) {
        let lasso = LassoSelection.isOn && lassoPath.count >= 3
        let rect = lasso ? RegionSelection.bounds(lassoPath + [end]) : boxRect(to: end)
        // Kurzer Zug bleibt ein Tippen (im Modell übernimmt das die Tipp-Geste)
        guard max(rect.width, rect.height) >= Self.boxMinimum else {
            if boxInSketch, let sketch, let point = sketchPoint(at: boxStart) {
                sketch.began(at: point, tolerance: snapTolerance)
                sketch.ended(at: point, tolerance: snapTolerance)
            }
            return
        }
        let crossing = !lasso && end.x < boxStart.x
        if boxInSketch {
            guard let renderer, let sketch else { return }
            let area: RegionSelection.Area = lasso ? .lasso(lassoPath + [end]) : crossing ? .crossing(rect) : .window(rect)
            let refs = RegionSelection.sketchRefs(in: area, sketch: sketch, camera: renderer.camera, viewSize: bounds.size)
            sketch.addToSelection(refs)
            if refs.isEmpty {
                sketch.notice = lasso ? "Kein Element ganz im Lasso."
                    : crossing ? "Kein Element berührt den Rahmen."
                    : "Kein Element ganz im Rahmen. Von rechts nach links ziehen wählt auch angeschnittene."
            }
        } else if lasso {
            guard let renderer, let model else { return }
            let found = RegionSelection.bodies(inLasso: lassoPath + [end], mesh: model.mesh, camera: renderer.camera,
                                               viewSize: bounds.size)
            workspace?.boxSelected(found, crossing: false)
            if found.isEmpty { model.message = "Kein Körper ganz im Lasso." }
        } else {
            workspace?.boxSelected(bodies(in: rect, crossing: crossing), crossing: crossing)
        }
    }

    private func boxRect(to point: CGPoint) -> CGRect {
        CGRect(x: min(boxStart.x, point.x), y: min(boxStart.y, point.y),
               width: abs(point.x - boxStart.x), height: abs(point.y - boxStart.y))
    }

    /// Körper im Rahmen wie in Fusion 360: von links nach rechts nur ganz umschlossene,
    /// von rechts nach links (crossing) auch angeschnittene.
    private func bodies(in rect: CGRect, crossing: Bool) -> [Int] {
        guard let renderer, let model else { return [] }
        let mesh = model.mesh
        var vertexBody = [Int](repeating: -1, count: mesh.vertices.count)
        for t in 0..<min(mesh.triangleCount, mesh.triangleFaces.count) {
            let body = mesh.triangleFaces[t].body
            for k in 0..<3 {
                let index = Int(mesh.indices[t * 3 + k])
                if index < vertexBody.count { vertexBody[index] = body }
            }
        }
        var allInside: [Int: Bool] = [:]
        var touched = Set<Int>()
        for (index, vertex) in mesh.vertices.enumerated() {
            let body = vertexBody[index]
            guard body >= 0 else { continue }
            let isInside = renderer.camera.project(vertex.position, viewSize: bounds.size).map { rect.contains($0) } ?? false
            if isInside { touched.insert(body) }
            allInside[body] = (allInside[body] ?? true) && isInside
        }
        guard crossing else {
            return allInside.filter { $0.value }.map { $0.key }.sorted()
        }
        // Rahmen mitten auf einem großen Körper (keine Ecke darin): der Körper unter der Rahmenmitte zählt mit
        if let ray = renderer.camera.ray(through: CGPoint(x: rect.midX, y: rect.midY), viewSize: bounds.size),
           let hit = model.pick(origin: ray.origin, direction: ray.direction) {
            touched.insert(hit.face.body)
        }
        return touched.sorted()
    }

    private func acceptsForSketch(_ touch: UITouch) -> Bool {
        guard let sketch, sketch.isActive, !sketch.isChoosingPlane else { return false }
        return touch.type == .pencil || (sketch.fingerDraws && touch.type == .direct)
    }

    private func sketchPoint(for touch: UITouch) -> SIMD2<Double>? {
        sketchPoint(at: touch.location(in: self))
    }

    /// Build 149: Maßfeld des zuletzt gezeichneten Elements an dieser Stelle – nur bei aktivem Zeichenwerkzeug
    /// (mit „Auswählen“ sind die Felder ohnehin antippbar) und solange keine Form läuft.
    private func recentDimensionField(at location: CGPoint) -> DimensionField? {
        guard let sketch, sketch.isActive, !sketch.isChoosingPlane, sketch.tool != .select else { return nil }
        return dimensionFields.values.first { field in
            !field.isHidden && !field.isLive && !field.isFirstResponder
                && (field.allowsEditing || field.lockState != nil)
                && field.frame.insetBy(dx: -8, dy: -8).contains(location)
                && sketch.isRecentDimension(id: field.dimensionID)
        }
    }

    /// Angetipptes Maß öffnen: eingeklapptes Schloss klappt auf, sonst beginnt die Eingabe.
    private func openDimensionField(_ field: DimensionField) {
        openingDimensionID = field.dimensionID
        defer { openingDimensionID = nil }
        field.isUserInteractionEnabled = true
        if field.isCollapsed {
            field.onLockTap?()
            return
        }
        guard field.allowsEditing else { return }
        field.becomeFirstResponder()
        refresh()
    }

    /// Finger auf dem Radiusgriff eines gewählten Bogens bzw. Kreises (Werkzeug „Auswählen“): zieht wie der Stift.
    private func acceptsForRadiusHandle(_ touch: UITouch) -> Bool {
        guard touch.type == .direct, let sketch, sketch.isActive, !sketch.isChoosingPlane, sketch.tool == .select,
              let point = sketchPoint(for: touch) else { return false }
        // Auch Rahmen und Griffe eines gewählten Texts (SketchTextTransform.swift) und Verformungsgriffe
        // (SketchTextDeformHandles.swift)
        return sketch.hitsRadiusHandle(at: point, tolerance: snapTolerance)
            || sketch.hitsTextTransformHandle(at: point, tolerance: snapTolerance)
            || sketch.hitsTextDeformHandle(at: point, tolerance: snapTolerance)
            || sketch.hitsSelectionTransformKnob(at: point, tolerance: snapTolerance)
    }

    /// Finger im Werkzeug „Beschneiden“: wischt wie der Stift über die Kurven (Power Trim), Antippen beschneidet ein Stück.
    private func acceptsForCutSwipe(_ touch: UITouch) -> Bool {
        // Aufgelegter Handballen (große Berührfläche) schneidet nicht
        guard touch.type == .direct, touch.majorRadius < 40, let sketch, sketch.isActive, !sketch.isChoosingPlane
        else { return false }
        return sketch.tool == .trim
    }

    /// Punkt der (unbegrenzten) Skizzenebene unter einem Bildschirmpunkt.
    private func sketchPoint(at location: CGPoint) -> SIMD2<Double>? {
        guard let renderer, let sketch else { return nil }
        let plane = sketch.plane
        let hit = renderer.camera.intersect(screenPoint: location, viewSize: bounds.size,
                                            planeOrigin: SIMD3<Float>(plane.origin),
                                            planeNormal: SIMD3<Float>(plane.normal))
        return hit.map { plane.local(SIMD3<Double>($0)) }
    }

    /// Fangradius: etwa 20 Bildschirmpunkte in Weltmaß.
    private var snapTolerance: Double {
        Double((renderer?.camera.worldUnitsPerPoint(viewHeight: Float(bounds.height)) ?? 0.1) * 20)
    }

    // MARK: Berührungen

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let first = touches.first { lastTouchType = first.type }
        noteFingerTaps(began: touches)
        updateHeldFingers(began: touches)
        // Beschneiden mit dem Finger: kommt ein zweiter Finger dazu (Verschieben, Zoomen, Rückgängig), ist es kein Wisch
        if let touch = sketchTouch, touch.type == .direct, sketch?.tool == .trim, !touches.contains(touch) {
            sketchTouch = nil
            sketch?.cancelStroke()
            refresh()
        }
        // Bild kalibrieren: Stift aufsetzen zeigt die Lupe, gesetzt wird beim Absetzen
        if calibrationTouch == nil, workspace?.canvasCalibration != nil,
           let touch = touches.first(where: { $0.type == .pencil }) {
            calibrationTouch = touch
            updateCalibrationLoupe(at: touch.location(in: self))
            return
        }
        // Ziehpfeil und Rahmen nur mit der ersten Berührung (nicht der zweite Finger beim Zoomen)
        let alone = (event?.allTouches?.count ?? touches.count) == touches.count && touches.count == 1
        if handleDrag == nil, alone,
           let touch = touches.first(where: { $0.type == .pencil || $0.type == .direct }),
           let handle = handleHit(at: touch.location(in: self)),
           let parameter = axisParameter(at: touch.location(in: self), handle: handle) {
            handleDrag = HandleDragState(touch: touch, handle: handle, startParameter: parameter,
                                         step: dragStep(at: handle.base, for: handle.kind),
                                         command: workspace?.command.map { ObjectIdentifier($0) })
            gizmoHover = nil
            refresh()
            return
        }
        if planeDrag == nil, ringDrag == nil, handleDrag == nil, alone,
           let touch = touches.first(where: { $0.type == .pencil || $0.type == .direct }),
           let normal = planeHandleHit(at: touch.location(in: self)), let workspace, let model,
           let center = workspace.moveCenter,
           let start = planePoint(at: touch.location(in: self), normal: normal, origin: center) {
            planeDrag = PlaneDragState(touch: touch, normal: normal, origin: center, start: start,
                                       startOffset: model.moveOffset, step: dragStep(at: SIMD3<Float>(center)))
            gizmoHover = nil
            refresh()
            return
        }
        if ringDrag == nil, handleDrag == nil, alone,
           let touch = touches.first(where: { $0.type == .pencil || $0.type == .direct }),
           let ring = ringHit(at: touch.location(in: self)),
           let angle = ringAngle(at: touch.location(in: self), ring: ring) {
            workspace?.beginRingRotation()
            ringDrag = RingDragState(touch: touch, center: ring.center, radius: ring.radius, startAngle: angle,
                                     lastAngle: angle, axis: ring.axis)
            gizmoHover = nil
            updateRingLabel()
            refresh()
            return
        }
        // Netz bearbeiten: Stift auf einem Körper malt (MeshSculpt.swift)
        if alone, let touch = touches.first(where: { $0.type == .pencil }), sculptBegan(touch) {
            return
        }
        if boxTouch == nil, alone, let touch = touches.first(where: acceptsForBox) {
            boxTouch = touch
            boxStart = touch.location(in: self)
            boxInSketch = false
            lassoPath = [boxStart]
            return
        }
        if boxTouch == nil, sketchTouch == nil, alone, let touch = touches.first(where: acceptsForSketchBox) {
            boxTouch = touch
            boxStart = touch.location(in: self)
            boxInSketch = true
            lassoPath = [boxStart]
            sketch?.endHover()
            return
        }
        // Radiusgriff an Bogen bzw. Kreis lässt sich auch mit dem Finger ziehen (SketchArcHandle.swift)
        let handleTouch: UITouch? = alone ? touches.first(where: acceptsForRadiusHandle) : nil
        // Beschneiden: ein einzelner Finger wischt über Kurven bzw. tippt ein Stück an (SketchCut.swift)
        let cutTouch: UITouch? = alone ? touches.first(where: acceptsForCutSwipe) : nil
        // Build 149: Maß des zuletzt gezeichneten Elements unter dem Stift – erst beim Abheben bzw. Wegziehen entscheiden
        if dimensionTap == nil, sketchTouch == nil, alone, let touch = touches.first(where: acceptsForSketch),
           let field = recentDimensionField(at: touch.location(in: self)) {
            dimensionTap = DimensionTap(touch: touch, field: field, start: touch.location(in: self))
            return
        }
        guard sketchTouch == nil, let touch = touches.first(where: acceptsForSketch) ?? handleTouch ?? cutTouch,
              let point = sketchPoint(for: touch) else {
            super.touchesBegan(touches, with: event)
            return
        }
        beginSketchStroke(touch, at: point, event: event)
    }

    /// Strich bzw. Klick des Stifts in der Skizze beginnen.
    private func beginSketchStroke(_ touch: UITouch, at point: SIMD2<Double>, event: UIEvent?) {
        sketchTouch = touch
        strokeBeganAt = CACurrentMediaTime()
        // Ein schon laufendes Verschieben/Zoomen durch den aufgelegten Finger abbrechen: der Finger ist
        // jetzt nur die Bogen-Taste
        for gesture in [orbitGesture, panGesture, pinchGesture] as [UIGestureRecognizer?] {
            guard let gesture, gesture.state == .began || gesture.state == .changed else { continue }
            gesture.isEnabled = false
            gesture.isEnabled = true
        }
        // Ein offenes Maßfeld gehört zum vorigen Element: verwerfen statt auf das neue anwenden
        // SolidCraft-Wertfeld: der getippte Wert gilt für den Punkt, der jetzt gesetzt wird
        // Build 149: am zuletzt gezeichneten Element getippter (geänderter) Wert wird übernommen, bevor der neue
        // Strich beginnt – sonst ginge die Eingabe ohne ✓ still verloren
        for field in dimensionFields.values where field.isFirstResponder {
            let typed = field.text != field.textAtBegin && sketch?.tool != .select
                && sketch?.isRecentDimension(id: field.dimensionID) == true
            field.appliesOnEnd = field.dimensionID.hasPrefix("box-") || typed
            field.resignFirstResponder()
        }
        sketch?.snapInput = touch.type == .direct ? .finger : .pencil
        sketch?.began(at: point, tolerance: snapTolerance)
        latchArcIfFingerDown(event)
        refresh()
    }

    /// Liegt beim Stiftstrich irgendwo ein Finger auf, wird der Strich ein Bogen – auch wenn der Viewport den
    /// Finger nicht selbst bekommen hat (z. B. von einer Geste übernommen). Handballen (große Fläche) zählen nicht.
    private func latchArcIfFingerDown(_ event: UIEvent?) {
        guard let sketch, !sketch.fingerDraws, sketch.tool == .polyline, !sketch.arcActive,
              let touches = event?.allTouches,
              touches.contains(where: { $0.type == .direct && $0.phase != .ended && $0.phase != .cancelled
                  && $0.majorRadius < 40 }) else { return }
        sketch.latchArc()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if sculptMoved(touches, event: event) { return }
        if let touch = calibrationTouch, touches.contains(touch) {
            updateCalibrationLoupe(at: touch.location(in: self))
            return
        }
        if let drag = planeDrag, touches.contains(drag.touch) {
            if let point = planePoint(at: drag.touch.location(in: self), normal: drag.normal, origin: drag.origin) {
                var offset = drag.startOffset + (point - drag.start)
                for k in 0..<3 where k != drag.normal {
                    offset[k] = (offset[k] / drag.step).rounded() * drag.step
                }
                offset[drag.normal] = drag.startOffset[drag.normal]
                if offset != model?.moveOffset { workspace?.setGizmoMoveOffset(offset) }
                refresh()
            }
            return
        }
        if var drag = ringDrag, touches.contains(drag.touch) {
            if let angle = ringAngle(at: drag.touch.location(in: self), ring: (drag.center, drag.radius, drag.axis)) {
                drag.sweep += remainder(angle - drag.lastAngle, 2 * .pi)
                drag.lastAngle = angle
                let degrees = Self.ringDegrees(drag.sweep)
                if degrees != drag.degrees {
                    if Int(degrees) % 15 == 0 { UISelectionFeedbackGenerator().selectionChanged() }
                    drag.degrees = degrees
                    ringDrag = drag
                    workspace?.ringRotation(degrees: degrees, center: drag.center, axis: drag.axis)
                } else {
                    ringDrag = drag
                }
                updateRingLabel()
                refresh()
            }
            return
        }
        if var drag = handleDrag, touches.contains(drag.touch), drag.handle.kind == .command("taper"),
           let ring = taperRing(), let renderer {
            // Build 130: rund ziehen – Winkel = Lage des Fingers auf dem Ring (max. ±45°)
            if let hit = renderer.camera.intersect(screenPoint: drag.touch.location(in: self), viewSize: bounds.size,
                                                   planeOrigin: ring.center,
                                                   planeNormal: simd_normalize(simd_cross(ring.up, ring.side))) {
                let local = hit - ring.center
                let angle = min(max(atan2(simd_dot(local, ring.side), simd_dot(local, ring.up)), -.pi / 4), .pi / 4)
                let value = ring.height * tan(Double(angle))
                guard drag.lastAppliedValue != value else { return }
                drag.lastAppliedValue = value
                handleDrag = drag
                workspace?.apply(drag.handle.kind, value: value)
                refresh()
            }
            return
        }
        if var drag = handleDrag, touches.contains(drag.touch) {
            if let parameter = axisParameter(at: drag.touch.location(in: self), handle: drag.handle) {
                let raw = drag.handle.value + Double(parameter - drag.startParameter)
                var snapped = (raw / drag.step).rounded() * drag.step
                // Skizze versetzen: rastet an Punkten und gekreuzten Linien ein
                if drag.handle.kind == .offset, let sketch, let hit = sketch.snapOffset(raw, tolerance: snapTolerance) {
                    snapped = hit
                }
                if drag.handle.kind == .scale { snapped = limitedScaleValue(snapped, handle: drag.handle) }
                guard drag.lastAppliedValue != snapped else { return }
                drag.lastAppliedValue = snapped
                handleDrag = drag
                workspace?.apply(drag.handle.kind, value: snapped)
                commandDragTick(drag.handle, value: snapped, at: drag.touch.location(in: self))
                refresh()
            }
            return
        }
        if let touch = boxTouch, touches.contains(touch) {
            let location = touch.location(in: self)
            if LassoSelection.isOn {
                if lassoPath.count < 3000 { lassoPath.append(location) }
                let extent = RegionSelection.bounds(lassoPath)
                if max(extent.width, extent.height) >= Self.boxMinimum { lassoView.show(lassoPath, in: bounds) }
                return
            }
            let rect = boxRect(to: location)
            if max(rect.width, rect.height) >= Self.boxMinimum {
                boxView.show(rect, crossing: location.x < boxStart.x)
            }
            return
        }
        // Build 149: vom Maßfeld weggezogen – es ist ein Strich, der am Aufsetzpunkt beginnt
        if let tap = dimensionTap, touches.contains(tap.touch) {
            let now = tap.touch.location(in: self)
            guard hypot(now.x - tap.start.x, now.y - tap.start.y) > 10 else { return }
            dimensionTap = nil
            guard sketchTouch == nil, let point = sketchPoint(at: tap.start) else { return }
            beginSketchStroke(tap.touch, at: point, event: event)
        }
        guard let touch = sketchTouch, touches.contains(touch) else {
            super.touchesMoved(touches, with: event)
            return
        }
        latchArcIfFingerDown(event)
        if let point = sketchPoint(for: touch) {
            sketch?.moved(to: point, tolerance: snapTolerance)
            refresh()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        noteFingerTaps(ended: touches)
        updateHeldFingers(ended: touches)
        if sculptEnded(touches) { return }
        if let touch = calibrationTouch, touches.contains(touch) {
            calibrationTouch = nil
            calibrationLoupe.isHidden = true
            if let renderer, let workspace,
               let ray = renderer.camera.ray(through: touch.location(in: self), viewSize: bounds.size) {
                workspace.calibrationTapped(origin: SIMD3<Double>(ray.origin), direction: SIMD3<Double>(ray.direction))
                lastCalibrationPlacement = Date()
            }
            refresh()
            return
        }
        if let drag = planeDrag, touches.contains(drag.touch) {
            planeDrag = nil
            refresh()
            return
        }
        if let drag = ringDrag, touches.contains(drag.touch) {
            finishRingDrag()
            return
        }
        if let drag = handleDrag, touches.contains(drag.touch) {
            handleDrag = nil
            if drag.handle.kind == .offset { sketch?.endOffsetSnap() }
            refresh()
            return
        }
        if let touch = boxTouch, touches.contains(touch) {
            boxTouch = nil
            boxView.isHidden = true
            lassoView.isHidden = true
            finishBox(at: touch.location(in: self))
            lassoPath = []
            boxInSketch = false
            refresh()
            return
        }
        if let tap = dimensionTap, touches.contains(tap.touch) {
            dimensionTap = nil
            openDimensionField(tap.field)
            return
        }
        guard let touch = sketchTouch, touches.contains(touch) else {
            super.touchesEnded(touches, with: event)
            return
        }
        sketchTouch = nil
        strokeEndedAt = CACurrentMediaTime()
        if sketch?.arcActive == true || !heldFingers.isEmpty { suppressFingerTap = true }
        if let point = sketchPoint(for: touch) {
            sketch?.ended(at: point, tolerance: snapTolerance)
            // Build 80: nach dem Nachfahren einer Kontur keine einzelne Kante projizieren
            if sketch?.tool == .project, sketch?.traceWasDrag != true { project(at: touch.location(in: self)) }
        } else {
            sketch?.cancelStroke()
        }
        refresh()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { fingerTapStarts.removeValue(forKey: ObjectIdentifier(touch)) }
        updateHeldFingers(ended: touches)
        // Pinsel: ein abgebrochener Strich wird wie ein beendeter übernommen (ohne Bewegung ändert er nichts)
        if sculptEnded(touches) { return }
        // Kurzes Tippen erkennt die Tipp-Geste (sie bricht die Berührung ab) und setzt den Punkt dort
        if let touch = calibrationTouch, touches.contains(touch) {
            calibrationTouch = nil
            calibrationLoupe.isHidden = true
            return
        }
        if let tap = dimensionTap, touches.contains(tap.touch) {
            dimensionTap = nil
            return
        }
        if let drag = planeDrag, touches.contains(drag.touch) {
            planeDrag = nil
            refresh()
            return
        }
        if let drag = ringDrag, touches.contains(drag.touch) {
            finishRingDrag()
            return
        }
        if let drag = handleDrag, touches.contains(drag.touch) {
            handleDrag = nil
            if drag.handle.kind == .offset { sketch?.endOffsetSnap() }
            // N3 (Build 41): Systemgeste bricht das Ziehen ab → Wert vom Ansetzen wiederherstellen (kein halb
            // gezogener Radius). Nur, solange derselbe Befehl offen ist (Rundung ↔ Fase kann gewechselt haben).
            if let applied = drag.lastAppliedValue, applied != drag.handle.value, let workspace,
               drag.command == workspace.command.map({ ObjectIdentifier($0) }) {
                workspace.apply(drag.handle.kind, value: drag.handle.value)
            }
            refresh()
            return
        }
        if let touch = boxTouch, touches.contains(touch) {
            boxTouch = nil
            boxView.isHidden = true
            lassoView.isHidden = true
            lassoPath = []
            boxInSketch = false
            return
        }
        guard let touch = sketchTouch, touches.contains(touch) else {
            super.touchesCancelled(touches, with: event)
            return
        }
        sketchTouch = nil
        strokeEndedAt = CACurrentMediaTime()
        sketch?.cancelStroke()
        refresh()
    }

    /// Ring losgelassen: gedrehte Lage übernehmen (0° = nichts geändert).
    private func finishRingDrag() {
        guard let drag = ringDrag else { return }
        ringDrag = nil
        ringLabel.isHidden = true
        if drag.degrees != 0 { workspace?.endRingRotation() }
        refresh()
    }

    // MARK: Gesten

    /// Tippen wählt Kanten (nah an einer Kante), Flächen oder Körper. Im Skizzenmodus wird eine ebene
    /// Fläche einer leeren Skizze zur Skizzenebene; Tippen ins Leere ändert die Ebene nicht.
    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let location = gesture.location(in: self)
        // Wert am Pfeil eines offenen Modellbefehls: Wertfeld im Panel fokussieren (CommandManipulators.swift)
        if commandValueLabelTapped(at: location, label: valueLabel) { return }
        guard let renderer, let model, let sketch, let workspace,
              let ray = renderer.camera.ray(through: location, viewSize: bounds.size) else { return }
        // Build 160: während die KI baut, wählt Antippen nichts (Drehen, Verschieben, Zoomen gehen weiter)
        if model.aiBusy { return }
        // Bild kalibrieren: Punkte auf der Bildebene antippen (auch in der Skizze). Ein Stiftzug mit Lupe setzt den
        // Punkt schon in touchesEnded – dann hier nicht noch einmal.
        if workspace.canvasCalibration != nil {
            if Date().timeIntervalSince(lastCalibrationPlacement) > 0.3 {
                workspace.calibrationTapped(origin: SIMD3<Double>(ray.origin), direction: SIMD3<Double>(ray.direction))
            }
            refresh()
            return
        }
        let hit = model.pick(origin: ray.origin, direction: ray.direction)
        // Build 139 (Kai): rotes Negativteil antippen (ist selbst ausgeblendet, also nicht im Netz) – wählt es bzw.
        // nimmt es in einen offenen Befehl (Verschieben, Drehen …), wenn es vor dem getroffenen Körper liegt
        if !sketch.isActive, workspace.tool == .select || workspace.command != nil,
           let negative = model.pickNegative(origin: ray.origin, direction: ray.direction),
           negative.t < hit.map({ simd_dot($0.point - ray.origin, ray.direction) }) ?? .infinity,
           workspace.pickBodyDirectly(negative.body) {
            refresh()
            return
        }
        let tappedPart = hit.map { found in
            model.bodies.indices.contains(found.face.body) &&
                model.bodies[found.face.body].effectiveStandardPart != nil
        } ?? false
        // Ein über der Schraube gezeichneter Rundungspfeil darf deren Tap nicht verschlucken.
        if handleHit(at: location) != nil && !tappedPart { return }

        if sketch.isActive {
            if sketch.isChoosingPlane {
                chooseSketchPlane(ray: ray, faceHit: hit)
                return
            }
            if suppressFingerTap { return }
            // Build 66: Fingertipp sperrt bzw. entsperrt gerade die Linie (touchesEnded) – nichts auswählen
            if CACurrentMediaTime() - fingerLockTapAt < 0.6 { return }
            switch sketch.tool {
            case .project:
                project(at: location)
                refresh()
                return
            case .trim:
                if let point = sketchPoint(at: location) { sketch.trim(at: point, tolerance: snapTolerance) }
                refresh()
                return
            case .fillet, .chamfer:
                if let point = sketchPoint(at: location) {
                    sketch.filletCorner(at: point, tolerance: snapTolerance, chamfer: sketch.tool == .chamfer)
                }
                refresh()
                return
            case .extend:
                if let point = sketchPoint(at: location) { sketch.extendLine(at: point, tolerance: snapTolerance) }
                refresh()
                return
            case .breakCurve:
                if let point = sketchPoint(at: location) { sketch.breakCurve(at: point, tolerance: snapTolerance) }
                refresh()
                return
            case .splitAtPoint:
                if let point = sketchPoint(at: location) {
                    let snapped = sketch.cutSnapPoint(point, tolerance: snapTolerance)
                    sketch.splitCurve(at: point, snapped: snapped, tolerance: snapTolerance)
                }
                refresh()
                return
            case .measure:
                if let point = sketchPoint(at: location) { sketch.measure(at: point, tolerance: snapTolerance) }
                refresh()
                return
            default:
                break
            }
            // Finger tippt Elemente an (Auswahl für Einschränkungen, Löschen, Konstruktion)
            if !sketch.entities.isEmpty, let point = sketchPoint(at: location) {
                sketch.select(at: point, tolerance: snapTolerance)
                refresh()
                return
            }
            // Ebene nur wechseln, solange noch nichts gezeichnet oder gemerkt ist (der Wechsel leert die Skizze).
            // Kai (Skizze auf einer Körperfläche: kein Fadenkreuz, kein Fang): Tippen ins Leere wechselte hier still
            // auf die Standardebene, ohne die Ansicht mitzudrehen – die neue Ebene lag dann oft genau in
            // Blickrichtung, der Stift traf sie nicht mehr. Darum ändert Tippen ins Leere nichts mehr, und dieselbe
            // Fläche noch einmal antippen (auch das erste Tippen eines Doppeltippens) leert die Skizze nicht.
            guard sketch.isEmpty, sketch.capturedPoints.isEmpty, sketch.marks.isEmpty, let hit else { return }
            guard let plane = model.plane(of: hit.face) else {
                model.message = "Auf gekrümmten Flächen kann nicht skizziert werden."
                refresh()
                return
            }
            guard !plane.coincides(with: sketch.plane) else { return }
            schedulePlaneSwitch(to: plane)
            return
        }
        var edgeHit = pickEdge(at: location, ray: ray, faceHit: hit)
        // Sweep: Bereich (Profil) und Kanten (Pfad) sind beide wählbar – der Bereich auch dicht neben einer
        // Kante; die Kante gilt dort nur, wenn sie wirklich getroffen ist
        let regionsBesideEdges = workspace.tool == .sweep
        // Skizzenbereich vor der Fläche, auf der er liegt
        var region: RegionRef?
        var regionPoint: SIMD3<Float>?
        if edgeHit == nil || regionsBesideEdges,
           let regionHit = model.pickRegion(origin: ray.origin, direction: ray.direction) {
            let faceT = hit.map { simd_dot($0.point - ray.origin, ray.direction) } ?? .infinity
            if regionHit.t <= faceT + max(faceT * 0.002, 0.05) {
                region = regionHit.ref
                regionPoint = ray.origin + ray.direction * regionHit.t
            }
        }
        if regionsBesideEdges, region != nil, let found = edgeHit {
            let onScreen = renderer.camera.project(found.point, viewSize: bounds.size)
            let distance: CGFloat = onScreen.map { hypot($0.x - location.x, $0.y - location.y) } ?? .infinity
            if distance > Self.sweepEdgeDirectHit {
                edgeHit = nil
            } else {
                region = nil
                regionPoint = nil
            }
        }
        // Build 105 (Kai): Punkt setzen nur mit dem Stift (der Finger dreht/verschiebt die Ansicht); ohne Körper
        // unter dem Stift liegt der Punkt auf der Bodenebene (Z = 0), gerastet im Fangraster
        if workspace.tool == .construct(.point) {
            guard lastTouchType != .direct else {
                model.message = "Punkt mit dem Stift setzen – der Finger bewegt die Ansicht."
                refresh()
                return
            }
            var point = edgeHit?.point ?? hit?.point
            if point == nil, abs(ray.direction.z) > 1e-5 {
                let t = -ray.origin.z / ray.direction.z
                if t > 0 { point = ray.origin + ray.direction * t }
            }
            workspace.tapped(face: hit?.face, edge: edgeHit?.edge, region: region, point: point)
            return
        }
        workspace.tapped(face: hit?.face, edge: edgeHit?.edge, region: region,
                         point: edgeHit?.point ?? hit?.point ?? regionPoint)
    }

    /// Projizieren: Körperkante (bzw. alle Kanten der Fläche) unter dem Punkt in die Skizze übernehmen.
    private func project(at location: CGPoint) {
        guard let renderer, let model, let sketch,
              let ray = renderer.camera.ray(through: location, viewSize: bounds.size) else { return }
        let hit = model.pick(origin: ray.origin, direction: ray.direction)
        var polylines: [[SIMD3<Double>]] = []
        if let edge = pickEdge(at: location, ray: ray, faceHit: hit)?.edge {
            polylines = model.edgePolylines(edge)
        } else if let hit {
            polylines = model.edgePolylines(ofFace: hit.face)
        }
        guard !polylines.isEmpty else {
            sketch.notice = "Eine Körperkante oder Fläche antippen."
            return
        }
        let plane = sketch.plane
        sketch.addProjected(polylines.map { $0.map(plane.local) })
    }

    /// Ebenenwahl: vorderste Standardebene oder ebene Körperfläche unter dem Finger.
    private func chooseSketchPlane(ray: (origin: SIMD3<Float>, direction: SIMD3<Float>),
                                   faceHit: (face: FaceRef, point: SIMD3<Float>)?) {
        guard let model, let workspace else { return }
        let planeHit = basePlaneHit(ray: ray)
        if let construction = constructionPlaneHit(ray: ray),
           construction.t < (planeHit?.t ?? .infinity),
           construction.t < faceHit.map({ simd_dot($0.point - ray.origin, ray.direction) }) ?? .infinity {
            workspace.chooseSketchPlane(construction.plane)
            return
        }
        if let faceHit {
            let faceT = simd_dot(faceHit.point - ray.origin, ray.direction)
            // Neue Skizze mit gewähltem Körper: seine Flächen gehen vor (die Standardfelder am Ursprung stören nicht)
            if planeHit == nil || faceT < planeHit!.t || workspace.sketchOnBody {
                if let plane = model.plane(of: faceHit.face) {
                    model.message = nil
                    workspace.chooseSketchPlane(plane)
                } else {
                    model.message = "Auf gekrümmten Flächen kann nicht skizziert werden."
                }
                return
            }
        }
        if let planeHit {
            workspace.chooseSketchPlane(planeHit.side)
        }
    }

    /// Kante in Fingernähe, die nicht von einer Fläche verdeckt ist.
    /// Sweep: So nah (Punkte) muss der Finger an einer Kante sein, damit sie statt des Bereichs darunter gilt.
    private static let sweepEdgeDirectHit: CGFloat = 10

    private func pickEdge(at location: CGPoint, ray: (origin: SIMD3<Float>, direction: SIMD3<Float>),
                          faceHit: (face: FaceRef, point: SIMD3<Float>)?) -> (edge: EdgeRef, point: SIMD3<Float>)? {
        guard let renderer, let model else { return nil }
        let size = bounds.size
        let camera = renderer.camera
        // 28 pt: mit 16 pt traf der Finger oft die Fläche statt der Kante (Kai: Abrunden zeigte den
        // Extrudieren-Pfeil der Fläche, Ziehen rundete nichts)
        guard let found = model.mesh.nearestEdge(to: location, tolerance: 28,
                                                 project: { camera.project($0, viewSize: size) }) else { return nil }
        if let faceHit {
            let edgeDepth = simd_dot(found.point - ray.origin, ray.direction)
            let faceDepth = simd_dot(faceHit.point - ray.origin, ray.direction)
            if edgeDepth > faceDepth + max(faceDepth * 0.01, 0.5) {
                // Build 81 (Kai): innenliegende Kante (Kehle) liegt tiefer als die getroffene Fläche davor – sie gilt,
                // wenn sie eine Kante genau dieser Fläche ist
                guard found.edge.body == faceHit.face.body, model.bodies.indices.contains(faceHit.face.body),
                      model.bodies[faceHit.face.body].shape.edgeNumbers(ofFace: faceHit.face.face)
                          .contains(where: { $0.intValue == found.edge.edge }) else { return nil }
            }
        }
        return found
    }

    @objc private func handleHover(_ gesture: UIHoverGestureRecognizer) {
        guard let sketch else { return }
        let hovering = gesture.state == .began || gesture.state == .changed
        if hovering, let workspace, workspace.quickToolsLocation != nil {
            let point = gesture.location(in: self)
            lastHoverLocation = point
            updateQuickToolHover(at: point)
            return
        }
        sculptHover(at: hovering ? gesture.location(in: self) : nil)
        switch gesture.state {
        case .began, .changed:
            lastHoverLocation = gesture.location(in: self)
            updateGizmoHover(at: gesture.location(in: self))
            updateHoverPick(at: sketch.isActive && !sketch.isChoosingPlane ? nil : gesture.location(in: self))
            guard sketch.isActive, !sketch.isChoosingPlane, sketchTouch == nil,
                  let point = sketchPoint(at: gesture.location(in: self)) else {
                updateHoverDwell(at: nil)
                return
            }
            updateHoverDwell(at: gesture.location(in: self))
            if gesture.state == .began, #available(iOS 17.5, *) {
                // Haptik auch beim Schweben (Kai): Generator vorab bereitmachen, damit der erste Fang klickt
                canvasFeedback.prepare()
            }
            sketch.snapInput = .hover
            sketch.hover(at: point, tolerance: snapTolerance)
        default:
            lastHoverLocation = nil
            updateHoverDwell(at: nil)
            updateGizmoHover(at: nil)
            updateHoverPick(at: nil)
            sketch.endHover()
        }
        refresh()
    }

    /// Stift drücken bzw. doppeltippen öffnet das Werkzeugrad – in der Skizze mit „Bogen“ (tangential ohne
    /// Finger). Punkte merken: Stift 1 s über dem Punkt schweben lassen oder mit dem Finger doppeltippen.
    /// Während und kurz nach einem Strich wird nichts ausgelöst (fester Griff beim Zeichnen zählt als Drücken).
    fileprivate func pencilAction(at location: CGPoint?) {
        if let sketch, sketch.isActive {
            // Kai: Drücken während des Zeichnens schaltet den Fang für diesen Strich aus bzw. wieder an
            if sketchTouch != nil, sketch.tool != .select {
                guard CACurrentMediaTime() - strokeBeganAt > 0.25 else { return }
                sketch.snapSuspended.toggle()
                sketch.notice = sketch.snapSuspended ? "Fang aus – nur für diesen Strich" : "Fang wieder an"
                if #available(iOS 17.5, *), let location = location ?? lastHoverLocation {
                    canvasFeedback.alignmentOccurred(at: location)
                }
                refresh()
                return
            }
            guard sketchTouch == nil, heldFingers.isEmpty, CACurrentMediaTime() - strokeEndedAt > 0.8 else { return }
        }
        showQuickTools(at: location ?? lastHoverLocation)
    }

    /// Stift schwebt 1 s (SolidCraft-Klickwerkzeug 0,5 s) ruhig über einem Fangpunkt: Punkt merken bzw. entmerken.
    private func updateHoverDwell(at location: CGPoint?) {
        guard let location else {
            hoverDwell?.cancel()
            hoverDwell = nil
            return
        }
        if let origin = hoverDwellOrigin, hypot(location.x - origin.x, location.y - origin.y) <= 6, hoverDwell != nil {
            return
        }
        hoverDwell?.cancel()
        hoverDwellOrigin = location
        let work = DispatchWorkItem { [weak self] in
            guard let self, let sketch = self.sketch, sketch.isActive, !sketch.isChoosingPlane,
                  self.sketchTouch == nil, let hover = self.lastHoverLocation,
                  hypot(hover.x - location.x, hover.y - location.y) <= 6,
                  let point = self.sketchPoint(at: hover) else { return }
            if sketch.captureHovered(at: point, tolerance: self.snapTolerance, onRemembered: {
                if sketch.pointSnapClick {
                    self.snapClickPlayer?.currentTime = 0
                    self.snapClickPlayer?.play()
                }
                if sketch.snapHaptics {
                    if #available(iOS 17.5, *) {
                        self.canvasFeedback.pathCompleted(at: hover)
                        self.canvasFeedback.prepare()
                    } else {
                        self.selectionFeedback.selectionChanged()
                        self.selectionFeedback.prepare()
                    }
                }
            }) {
                self.refresh()
            }
        }
        hoverDwell = work
        // SolidCraft-Klickwerkzeug: Spurpunkt schon nach 0,5 s merken bzw. entmerken (Objektfangspur)
        let solidClick = sketch?.options.isSolidCraft == true && sketch?.clickKind != nil
        DispatchQueue.main.asyncAfter(deadline: .now() + (solidClick ? 0.5 : 1), execute: work)
    }

    /// Doppeltippen mit dem Finger auf einen Fangpunkt: Punkt merken (wie 1 s Schweben mit dem Stift).
    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        // Das erste Tippen gehörte zum Doppeltippen: keinen Ebenenwechsel nachholen
        pendingPlaneSwitch?.cancel()
        pendingPlaneSwitch = nil
        if let sketch, !sketch.isActive {
            repeatLastExtrude(at: gesture.location(in: self))
            return
        }
        guard let sketch, sketch.isActive, !sketch.isChoosingPlane,
              let point = sketchPoint(at: gesture.location(in: self)) else { return }
        // Build 66 (Kai): Doppeltipp hebt die Finger-Sperre der Linie auf, statt einen Punkt zu merken
        if sketch.clearFingerLocks() || CACurrentMediaTime() - fingerLockTapAt < 0.6 {
            refresh()
            return
        }
        if !sketch.captureHovered(at: point, tolerance: snapTolerance) {
            sketch.notice = "Kein Punkt zum Merken – auf ein Ende, eine Mitte, ein Zentrum, einen Schnittpunkt oder eine Körperecke doppeltippen."
        }
        refresh()
    }

    /// Leere Skizze: auf die angetippte Fläche wechseln, sobald klar ist, dass kein Doppeltippen folgt.
    private func schedulePlaneSwitch(to plane: SketchPlane) {
        pendingPlaneSwitch?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingPlaneSwitch = nil
            guard let sketch = self.sketch, let workspace = self.workspace, sketch.isActive, !sketch.isChoosingPlane,
                  sketch.isEmpty, sketch.capturedPoints.isEmpty, sketch.marks.isEmpty else { return }
            workspace.chooseSketchPlane(plane)
            self.model?.message = nil
            self.refresh()
        }
        pendingPlaneSwitch = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Während ein Ziehpfeil gezogen wird, drehen und wählen die Finger nicht. Während der Stift zeichnet,
    /// verschiebt, dreht, zoomt und tippt kein Finger: ein aufgelegter Finger ist dann nur die Bogen-Taste
    /// (mit einem Finger begann sonst bei kleinster Bewegung das Verschieben).
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if handleDrag != nil || ringDrag != nil, gestureRecognizer === orbitGesture || gestureRecognizer === tapGesture {
            return false
        }
        if sketchTouch != nil || dimensionTap != nil,
           gestureRecognizer === orbitGesture || gestureRecognizer === panGesture
            || gestureRecognizer === pinchGesture || gestureRecognizer === tapGesture
            || gestureRecognizer === undoGesture || gestureRecognizer === redoGesture {
            return false
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    /// Zoomen bzw. Verschieben lief gerade (oder eben erst): dann kein Rückgängig/Wiederholen per Tippen.
    private var navigatedRecently: Bool {
        ProcessInfo.processInfo.systemUptime - navigationMovedAt < 0.6
            || pinchGesture?.state == .began || pinchGesture?.state == .changed
            || panGesture?.state == .began || panGesture?.state == .changed
    }

    @objc private func handleUndoTap(_ gesture: UITapGestureRecognizer) {
        guard handleDrag == nil, ringDrag == nil, !navigatedRecently else { return }
        workspace?.undo()
        refresh()
    }

    @objc private func handleRedoTap(_ gesture: UITapGestureRecognizer) {
        guard handleDrag == nil, ringDrag == nil, !navigatedRecently else { return }
        workspace?.redo()
        refresh()
    }

    /// Doppeltippen auf einen Skizzenbereich bzw. eine ebene Fläche: zuletzt verwendete Höhe extrudieren
    /// (Shapr3D). Die beiden Einzeltipps davor haben die Auswahl schon umgeschaltet; hier wird sie neu gesetzt.
    private func repeatLastExtrude(at location: CGPoint) {
        guard let renderer, let model, let workspace, workspace.tool == .select, handleDrag == nil,
              let ray = renderer.camera.ray(through: location, viewSize: bounds.size) else { return }
        let hit = model.pick(origin: ray.origin, direction: ray.direction)
        var region: RegionRef?
        if let regionHit = model.pickRegion(origin: ray.origin, direction: ray.direction),
           regionHit.t <= (hit.map { simd_dot($0.point - ray.origin, ray.direction) } ?? .infinity) + 0.05 {
            region = regionHit.ref
        }
        workspace.repeatLastExtrude(region: region, face: region == nil ? hit?.face : nil)
        refresh()
    }

    /// Werkzeugrad an der Stiftspitze (bzw. in der Mitte, wenn der Stift nicht schwebt).
    fileprivate func showQuickTools(at location: CGPoint?) {
        guard let workspace else { return }
        let point = location ?? CGPoint(x: bounds.midX, y: bounds.midY)
        workspace.quickToolsLocation = workspace.quickToolsLocation == nil ? point : nil
        workspace.quickToolsHoverIndex = nil
    }

    private func updateQuickToolHover(at point: CGPoint?) {
        guard let workspace, let sketch, let origin = workspace.quickToolsLocation else { return }
        let palette = QuickToolsPalette(workspace: workspace, sketch: sketch, location: origin)
        workspace.updateQuickToolsHover(point.flatMap { palette.hoverIndex(at: $0, in: bounds.size) })
    }

    @objc private func handleOrbit(_ gesture: UIPanGestureRecognizer) {
        // Greifen hält das Nachlaufen vom Ansichtswürfel an
        if gesture.state == .began { workspace?.cameraMotion.stop() }
        let t = gesture.translation(in: self)
        // Im Skizzenmodus verschiebt ein Finger nur – außer die 3D-Ansicht der Skizze ist an (Build 149), dann dreht er
        if let sketch, sketch.isActive, !sketch.isChoosingPlane, workspace?.sketch3D != true {
            renderer?.camera.pan(dx: Float(t.x), dy: Float(t.y), viewHeight: Float(bounds.height))
            gesture.setTranslation(.zero, in: self)
            refresh()
            return
        }
        renderer?.camera.orbit(dx: Float(t.x), dy: Float(t.y))
        gesture.setTranslation(.zero, in: self)
        cameraMoved()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let t = gesture.translation(in: self)
        navigationMovedAt = ProcessInfo.processInfo.systemUptime
        renderer?.camera.pan(dx: Float(t.x), dy: Float(t.y), viewHeight: Float(bounds.height))
        gesture.setTranslation(.zero, in: self)
        refresh()
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        navigationMovedAt = ProcessInfo.processInfo.systemUptime
        renderer?.camera.zoom(by: Float(gesture.scale))
        gesture.scale = 1
        refresh()
    }
}

// MARK: Text verformen

extension ViewportView {
    /// Rahmen bzw. Pfad und Griffe zum Verformen des gewählten Texts (nur mit aktivem Modus in der Leiste
    /// „Verformen“). Griffe als Ring (blau mit hellem Kern), Hülle/Pfad-Griffe in Bernstein.
    fileprivate func addTextDeformHandles(to groups: inout [LineGroup], sketch: SketchController, perPoint: Double,
                                          world: (Point2) -> SIMD3<Float>) {
        let geometry = sketch.textDeformGeometry(unit: perPoint)
        guard !geometry.knobs.isEmpty || !geometry.accents.isEmpty || !geometry.frame.isEmpty || !geometry.path.isEmpty
        else { return }
        let frame = geometry.frame.flatMap { dashed($0, dash: 4 * perPoint) }
        if !frame.isEmpty {
            groups.append(LineGroup(polylines: frame.map { $0.map(world) }, color: Self.previewBlue, width: 1.2))
        }
        if !geometry.path.isEmpty {
            groups.append(LineGroup(polylines: geometry.path.map { $0.map(world) }, color: Self.helperOrange, width: 2.2))
        }
        let core: SIMD3<Float> = Self.themed(SIMD3<Float>(1, 1, 1), SketchTheme.Metal.halo)
        if !geometry.knobs.isEmpty {
            groups.append(LineGroup(polylines: [], color: Self.previewBlue, width: 0,
                                    dots: geometry.knobs.map(world), dotRadius: 6.5))
            groups.append(LineGroup(polylines: [], color: core, width: 0, dots: geometry.knobs.map(world), dotRadius: 3.5))
        }
        if !geometry.accents.isEmpty {
            groups.append(LineGroup(polylines: [], color: Self.helperOrange, width: 0,
                                    dots: geometry.accents.map(world), dotRadius: 7))
            groups.append(LineGroup(polylines: [], color: core, width: 0, dots: geometry.accents.map(world), dotRadius: 3.5))
        }
    }
}

extension ViewportView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // Rückgängig/Wiederholen (Zwei-/Drei-Finger-Tippen) nie zugleich mit Zoomen bzw. Verschieben
        let taps: [UIGestureRecognizer?] = [undoGesture, redoGesture]
        let navigation: [UIGestureRecognizer?] = [pinchGesture, panGesture]
        let pair: [UIGestureRecognizer] = [gestureRecognizer, other]
        let hasTap = pair.contains { g in taps.contains { $0 === g } }
        let hasNavigation = pair.contains { g in navigation.contains { $0 === g } }
        return !(hasTap && hasNavigation)
    }

    /// Antippen eines Maßfelds öffnet nur das Feld.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let view = touch.view else { return true }
        return !(view is UITextField) && !view.isDescendant(of: keypad)
    }
}

extension ViewportView: UITextFieldDelegate {
    func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool {
        (textField as? DimensionField)?.allowsEditing ?? false
    }

    /// Cursor hinter die letzte Ziffer (nicht davor, nicht alles markiert) und das Ziffernfeld daneben öffnen.
    func textFieldDidBeginEditing(_ textField: UITextField) {
        if let field = textField as? DimensionField {
            field.appliesOnEnd = true
            // Neu tippen hebt einen Konflikt auf (Feld wieder neutral mit Cursor)
            if liveConflicts.removeValue(forKey: field.dimensionID) != nil { field.hasConflict = false }
            // Verknüpftes Maß: Formel zum Bearbeiten zeigen
            if let expression = field.expression { field.text = expression }
            field.textAtBegin = field.text
            field.inputView = UIView(frame: .zero)
            field.keyboardType = .decimalPad
            keypad.lockState = field.lockState
            keypad.variableNames = model?.variables.map(\.name) ?? []
        }
        let toEnd = { [weak textField] in
            guard let textField else { return }
            textField.selectedTextRange = textField.textRange(from: textField.endOfDocument, to: textField.endOfDocument)
        }
        toEnd()
        // Das Antippen setzt den Cursor erst nach diesem Aufruf – darum gleich danach nochmal ans Ende
        DispatchQueue.main.async(execute: toEnd)
        placeKeypad()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        if let field = textField as? DimensionField, field.dimensionID.hasPrefix("box-"),
           liveConflicts[field.dimensionID] == nil {
            sketch?.placeLocked()
            refresh()
        }
        return false
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        keypad.isHidden = true
        guard let field = textField as? DimensionField else { return }
        // Aufgeklapptes festes Maß wieder zum Schloss machen
        expandedDimensions.remove(field.dimensionID)
        // Erst nach diesem Aufruf neu anordnen (refresh kann selbst Felder schließen)
        DispatchQueue.main.async { [weak self] in self?.refresh() }
        guard field.appliesOnEnd else { return }
        apply(field)
    }
}

extension ViewportView: UIPencilInteractionDelegate {
    /// Apple Pencil Pro: Drücken öffnet sofort das Rad; Schweben wählt, Loslassen übernimmt.
    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard UIPencilInteraction.preferredSqueezeAction != .ignore else { return }
        let location = squeeze.hoverPose?.location ?? lastHoverLocation
        switch squeeze.phase {
        case .began:
            guard let sketch, sketch.isActive, !sketch.isChoosingPlane, sketchTouch == nil,
                  heldFingers.isEmpty, CACurrentMediaTime() - strokeEndedAt > 0.8,
                  let workspace else { return }
            workspace.quickToolsLocation = location ?? CGPoint(x: bounds.midX, y: bounds.midY)
            workspace.quickToolsHoverIndex = nil
            squeezePaletteActive = true
            canvasFeedback.prepare()
        case .changed:
            if squeezePaletteActive { updateQuickToolHover(at: location) }
        case .ended:
            if squeezePaletteActive {
                updateQuickToolHover(at: location)
                squeezePaletteActive = false
                if let index = workspace?.quickToolsHoverIndex, let workspace, let sketch {
                    QuickToolsPalette.performSelection(index, workspace: workspace, sketch: sketch)
                }
            } else {
                // Druck während eines Strichs behält seine bisherige Fang-Umschaltung.
                pencilAction(at: location)
            }
        case .cancelled:
            if squeezePaletteActive {
                workspace?.quickToolsLocation = nil
                workspace?.quickToolsHoverIndex = nil
                squeezePaletteActive = false
            }
        @unknown default: break
        }
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        guard UIPencilInteraction.preferredTapAction != .ignore else { return }
        pencilAction(at: tap.hoverPose?.location)
    }

    /// Ältere Systeme: Doppeltippen auf den Apple Pencil (2. Gen.).
    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        guard UIPencilInteraction.preferredTapAction != .ignore else { return }
        pencilAction(at: nil)
    }
}

/// Auswahlrahmen: durchgezogen blau (nach rechts, nur ganz umschlossene Körper),
/// gestrichelt grün (nach links, auch angeschnittene).
final class SelectionBoxView: UIView {
    private let outline = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        outline.lineWidth = 1.5
        layer.addSublayer(outline)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isUserInteractionEnabled = false
        outline.lineWidth = 1.5
        layer.addSublayer(outline)
    }

    func show(_ rect: CGRect, crossing: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frame = rect
        outline.frame = bounds
        outline.path = UIBezierPath(rect: bounds).cgPath
        let tint = crossing ? UIColor.systemGreen : UIColor.systemBlue
        outline.strokeColor = tint.cgColor
        outline.fillColor = tint.withAlphaComponent(0.12).cgColor
        outline.lineDashPattern = crossing ? [6, 4] : nil
        CATransaction.commit()
        isHidden = false
    }
}

private extension DragHandle {
    var isMove: Bool {
        if case .move = kind { return true }
        return false
    }
}

private extension CGPoint {
    func distance(toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let ab = CGPoint(x: b.x - a.x, y: b.y - a.y)
        let lengthSquared = ab.x * ab.x + ab.y * ab.y
        var t: CGFloat = 0
        if lengthSquared > 0 {
            t = min(max(((x - a.x) * ab.x + (y - a.y) * ab.y) / lengthSquared, 0), 1)
        }
        let dx = a.x + t * ab.x - x, dy = a.y + t * ab.y - y
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// Etikett mit Innenabstand für das Maß am Ziehpfeil.
extension ViewportView {
    /// Build 104 (Kai): Etikett „2 mm“ neben dem Pfeil antippen öffnet ein Eingabefeld.
    @objc func valueLabelTapped() {
        guard let handle = valueLabelHandle else { return }
        let alert = UIAlertController(title: "Wert eingeben", message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.keyboardType = .decimalPad
            field.text = handle.value.formatted(.number.precision(.fractionLength(0...3)))
            field.clearButtonMode = .always
            DispatchQueue.main.async { field.selectAll(nil) }
        }
        alert.addAction(UIAlertAction(title: "Abbrechen", style: .cancel))
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self, weak alert] _ in
            let text = alert?.textFields?.first?.text?.replacingOccurrences(of: ",", with: ".") ?? ""
            guard let self, let value = Double(text.trimmingCharacters(in: .whitespaces)), value.isFinite else { return }
            self.workspace?.apply(handle.kind, value: value)
            self.refresh()
        })
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController { controller = presented }
        controller?.present(alert, animated: true)
    }
}

final class PaddedLabel: UILabel {
    var insets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let fitted = super.sizeThatFits(size)
        return CGSize(width: fitted.width + insets.left + insets.right, height: fitted.height + insets.top + insets.bottom)
    }
}

/// Maß direkt am Skizzenelement; antippen zum Ändern, Return übernimmt.
final class DimensionField: UITextField {
    /// Kennung des Maßes (SketchDimension.id)
    let dimensionID: String
    /// Formel, mit der das Maß verknüpft ist
    var expression: String?
    /// false, wenn das Feld geschlossen wird, weil sein Element nicht mehr das aktuelle ist.
    var appliesOnEnd = true
    /// Text beim Öffnen der Eingabe (Build 149: nur ein geänderter Wert wird beim nächsten Strich übernommen)
    var textAtBegin: String?
    var allowsEditing = false {
        didSet { updateStyle() }
    }
    var prefix = "" {
        didSet { prefixLabel.text = prefix.isEmpty ? nil : prefix }
    }
    /// Feine, dünne Schrift (Maß zwischen gemerkten Punkten)
    var isFine = false {
        didSet {
            guard isFine != oldValue else { return }
            font = .monospacedDigitSystemFont(ofSize: isFine ? 12 : 13, weight: isFine ? .light : .medium)
            updateStyle()
        }
    }
    /// Wertfeld beim Zeichnen (SolidCraft „box-…“): feine neutrale Darstellung, grün erst bestätigt (LiveDimensionStyle)
    var isLive = false {
        didSet {
            guard isLive != oldValue else { return }
            font = isLive ? LiveDimensionStyle.font
                : .monospacedDigitSystemFont(ofSize: isFine ? 12 : 13, weight: isFine ? .light : .medium)
            updateLock()
        }
    }
    /// Wertfeld beim Zeichnen: getippter Wert ungültig (rot, bis neu getippt wird)
    var hasConflict = false {
        didSet {
            guard hasConflict != oldValue else { return }
            updateStyle()
        }
    }
    /// Zustand des Wertfelds beim Zeichnen: Tippen geht vor gesperrt, damit erst Enter grün macht
    var liveState: LiveDimensionStyle.State {
        if hasConflict { return .conflict }
        if isFirstResponder { return .editing }
        return lockState == true ? .locked : .free
    }
    /// Festes Maß nur als kleines, dünnes Schloss (Kai); antippen ruft onLockTap (Viewport klappt es auf)
    var isCollapsed = false {
        didSet {
            guard isCollapsed != oldValue else { return }
            leftViewMode = isCollapsed ? .never : .always
            updateLock()
            setNeedsDisplay()
        }
    }
    private let prefixLabel = UILabel()
    /// Schloss am treibenden Maß: true = fest (grün), false = gelöst (rot), nil = keins
    var lockState: Bool? {
        didSet {
            guard lockState != oldValue else { return }
            updateLock()
        }
    }
    var onLockTap: (() -> Void)?
    private lazy var lockButton: UIButton = {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: 0, y: 0, width: 16, height: 22)
        button.addAction(UIAction { [weak self] _ in self?.onLockTap?() }, for: .touchUpInside)
        return button
    }()

    init(dimensionID: String) {
        self.dimensionID = dimensionID
        super.init(frame: .zero)
        // Schlank (Kai): kleine Schrift, feiner Rand, kleiner Radius
        font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        textAlignment = .center
        keyboardType = .decimalPad
        returnKeyType = .done
        autocorrectionType = .no
        // Keine Bildschirmtastatur (sie verdeckte die Maße): der Viewport zeigt ein kleines Ziffernfeld daneben
        inputView = UIView(frame: .zero)
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        backgroundColor = SketchTheme.UI.field
        textColor = SketchTheme.UI.fieldText
        layer.cornerRadius = 5
        layer.borderWidth = 0.75
        prefixLabel.font = .systemFont(ofSize: 11, weight: .regular)
        prefixLabel.textColor = .gray
        leftView = prefixLabel
        leftViewMode = .always
        updateStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht verwendet")
    }

    /// Grünes geschlossenes bzw. rotes offenes Schloss rechts im Feld; antippen schaltet um. Klein, schmal und
    /// dünnlinig (Kai), ohne Füllung.
    private func updateLock() {
        guard let lockState else {
            rightView = nil
            rightViewMode = .never
            updateStyle()
            return
        }
        let configuration = UIImage.SymbolConfiguration(pointSize: isCollapsed ? 11 : isLive ? 8 : 9,
                                                        weight: isLive ? .thin : .light)
        lockButton.setImage(UIImage(systemName: lockState ? "lock" : "lock.open", withConfiguration: configuration),
                            for: .normal)
        lockButton.tintColor = lockState ? .systemGreen : .systemRed
        lockButton.accessibilityLabel = lockState ? "Maß fest – antippen löst es" : "Maß gelöst – antippen macht es fest"
        rightView = lockButton
        rightViewMode = .always
        updateStyle()
    }

    private func updateStyle() {
        if isCollapsed {
            // Nur das Schloss: kein Rahmen, leicht hinterlegt, damit es auf Linien lesbar bleibt
            layer.borderWidth = 0
            layer.cornerRadius = 9
            backgroundColor = SketchTheme.UI.fieldCollapsed
            isUserInteractionEnabled = true
            return
        }
        if isLive {
            let state = liveState
            layer.cornerRadius = LiveDimensionStyle.cornerRadius
            layer.borderWidth = LiveDimensionStyle.borderWidth
            backgroundColor = LiveDimensionStyle.backgroundColor(state)
            layer.borderColor = LiveDimensionStyle.borderColor(state).resolvedColor(with: traitCollection).cgColor
            textColor = LiveDimensionStyle.textColor(state)
            // Cursor beim Tippen neutral statt Systemblau
            tintColor = LiveDimensionStyle.text
            if lockState != nil { lockButton.tintColor = LiveDimensionStyle.lockTint(state) }
            isUserInteractionEnabled = allowsEditing || lockState != nil
            return
        }
        layer.cornerRadius = 5
        layer.borderWidth = isFine ? 0.5 : 0.75
        let fieldColor: UIColor = lockState == true ? SketchTheme.UI.fieldLocked : SketchTheme.UI.field
        backgroundColor = fieldColor.withAlphaComponent(isFine ? 0.8 : 0.92)
        let neutralBorder: UIColor = SketchTheme.UI.fieldBorder.resolvedColor(with: traitCollection)
        layer.borderColor = (lockState == false ? UIColor.systemRed.withAlphaComponent(0.7)
            : allowsEditing ? UIColor.systemBlue.withAlphaComponent(0.55) : neutralBorder).cgColor
        isUserInteractionEnabled = allowsEditing || lockState != nil
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        if isCollapsed { return CGSize(width: 18, height: 18) }
        let text = (self.text ?? "") as NSString
        let width = text.size(withAttributes: [.font: font ?? UIFont.systemFont(ofSize: 13)]).width
        let prefixWidth = prefix.isEmpty ? 0 : prefixLabel.intrinsicContentSize.width + 2
        let lockWidth: CGFloat = lockState == nil ? 0 : 13
        let height: CGFloat = isLive ? LiveDimensionStyle.fieldHeight : 22
        return CGSize(width: max(width + prefixWidth + lockWidth + 12, 30), height: height)
    }

    // Tippen beginnt bzw. endet: Wertfeld beim Zeichnen wechselt zwischen neutral (Cursor) und bestätigt
    @discardableResult
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if isLive { updateStyle() }
        return became
    }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if isLive { updateStyle() }
        return resigned
    }

    /// Eingeklappt: kein Wert, nur das Schloss
    override func drawText(in rect: CGRect) {
        guard !isCollapsed else { return }
        super.drawText(in: rect)
    }

    override func rightViewRect(forBounds bounds: CGRect) -> CGRect {
        if isCollapsed { return bounds }
        return CGRect(x: bounds.maxX - 16, y: 0, width: 14, height: bounds.height)
    }

    override func sizeToFit() {
        bounds.size = sizeThatFits(.zero)
    }

    override func leftViewRect(forBounds bounds: CGRect) -> CGRect {
        guard !prefix.isEmpty, !isCollapsed else { return .zero }
        let width = prefixLabel.intrinsicContentSize.width
        return CGRect(x: 5, y: 0, width: width, height: bounds.height)
    }

    override func textRect(forBounds bounds: CGRect) -> CGRect {
        let left: CGFloat = prefix.isEmpty ? 5 : 5 + prefixLabel.intrinsicContentSize.width + 2
        let right: CGFloat = lockState == nil ? 5 : 16
        return bounds.inset(by: UIEdgeInsets(top: 0, left: left, bottom: 0, right: right))
    }

    override func editingRect(forBounds bounds: CGRect) -> CGRect {
        textRect(forBounds: bounds)
    }
}

/// Rechner-Tastatur für Maße wie bei Shapr3D (schwebt neben dem Maß statt der großen Bildschirmtastatur):
/// Ziffern, Rechenzeichen, Klammern, Einheiten, Schloss, Variablen und Umschalten auf die Bildschirmtastatur.
final class DimensionKeypad: UIView {
    enum Key {
        case text(String)
        case delete, clear, cancel, done, negate, lock, keyboard
        case createVariable
    }

    var onKey: (Key) -> Void = { _ in }
    /// Namen der Projektvariablen für das Menü „Variable einfügen“
    var variableNames: [String] = [] {
        didSet {
            guard variableNames != oldValue else { return }
            updateVariableMenu()
        }
    }
    /// Schloss-Taste: nil = Maß ohne Schloss (ausgegraut)
    var lockState: Bool? {
        didSet {
            guard lockState != oldValue else { return }
            updateLockKey()
        }
    }

    private static let keySize = CGSize(width: 50, height: 40)
    private static let spacing: CGFloat = 6
    private static let padding: CGFloat = 8
    private static let headerHeight: CGFloat = 32
    private static let columns = 5

    /// Erste Zeile: Klammern und Einheiten (schmaler, sieben Tasten)
    private static let unitRow: [(String, Key)] = [
        ("(", .text("(")), (")", .text(")")), ("mm", .text(" mm")), ("cm", .text(" cm")), ("m", .text(" m")),
        ("in", .text(" in")), ("°", .text("°")),
    ]

    /// Ziffernblock: Titel und Taste; „✓“ doppelt breit
    private static let rows: [[(String, Key)]] = [
        [("7", .text("7")), ("8", .text("8")), ("9", .text("9")), ("÷", .text("÷")), ("⌫", .delete)],
        [("4", .text("4")), ("5", .text("5")), ("6", .text("6")), ("×", .text("×")), ("🔒", .lock)],
        [("1", .text("1")), ("2", .text("2")), ("3", .text("3")), ("−", .text("−")), ("+", .text("+"))],
        [("±", .negate), ("0", .text("0")), (",", .text(",")), ("✓", .done)],
    ]

    private let variableButton = UIButton(type: .system)
    private var lockButton: UIButton?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.systemBackground.withAlphaComponent(0.97)
        layer.cornerRadius = 16
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.2
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 3)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = Self.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(header())
        let fullWidth = Self.keySize.width * CGFloat(Self.columns) + Self.spacing * CGFloat(Self.columns - 1)
        let unitWidth = (fullWidth - Self.spacing * CGFloat(Self.unitRow.count - 1)) / CGFloat(Self.unitRow.count)
        stack.addArrangedSubview(line(Self.unitRow, width: { _ in unitWidth }, height: 32, font: 15))
        for row in Self.rows {
            stack.addArrangedSubview(line(row, width: { key in
                if case .done = key { return Self.keySize.width * 2 + Self.spacing }
                return Self.keySize.width
            }, height: Self.keySize.height, font: 20))
        }
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.padding),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding),
        ])
        updateVariableMenu()
        updateLockKey()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht verwendet")
    }

    /// Kopfzeile: Variable einfügen, Bildschirmtastatur, Löschen, Abbrechen.
    private func header() -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = Self.spacing
        row.alignment = .center
        var configuration = UIButton.Configuration.tinted()
        configuration.image = UIImage(systemName: "x.squareroot")
        configuration.title = "Variable"
        configuration.imagePadding = 4
        configuration.buttonSize = .small
        configuration.cornerStyle = .capsule
        variableButton.configuration = configuration
        variableButton.showsMenuAsPrimaryAction = true
        row.addArrangedSubview(variableButton)
        row.addArrangedSubview(UIView())
        for (symbol, key, label) in [("keyboard", Key.keyboard, "Buchstaben eingeben"), ("c.circle", Key.clear, "Leeren"),
                                     ("xmark.circle", Key.cancel, "Abbrechen")] {
            let button = UIButton(type: .system)
            if case .keyboard = key {
                button.setTitle("abc", for: .normal)
                button.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
                button.accessibilityHint = "Öffnet die iPad-Tastatur für Formeln und Variablennamen."
            } else {
                button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)),
                                for: .normal)
            }
            button.accessibilityLabel = label
            button.widthAnchor.constraint(equalToConstant: 36).isActive = true
            button.heightAnchor.constraint(equalToConstant: Self.headerHeight).isActive = true
            button.addAction(UIAction { [weak self] _ in self?.onKey(key) }, for: .touchUpInside)
            row.addArrangedSubview(button)
        }
        let width = Self.keySize.width * CGFloat(Self.columns) + Self.spacing * CGFloat(Self.columns - 1)
        row.widthAnchor.constraint(equalToConstant: width).isActive = true
        row.heightAnchor.constraint(equalToConstant: Self.headerHeight).isActive = true
        return row
    }

    private func line(_ keys: [(String, Key)], width: (Key) -> CGFloat, height: CGFloat, font: CGFloat) -> UIView {
        let line = UIStackView()
        line.axis = .horizontal
        line.spacing = Self.spacing
        for (title, key) in keys {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .monospacedDigitSystemFont(ofSize: font, weight: .semibold)
            var isDone = false, isAction = false
            switch key {
            case .done: isDone = true
            case .delete, .lock, .negate: isAction = true
            case .text(let text): isAction = !text.allSatisfy { $0.isNumber || $0 == "," }
            default: break
            }
            button.backgroundColor = isDone ? .systemBlue : isAction ? .tertiarySystemFill : .secondarySystemBackground
            button.setTitleColor(isDone ? .white : .label, for: .normal)
            button.layer.cornerRadius = 10
            button.widthAnchor.constraint(equalToConstant: width(key)).isActive = true
            button.heightAnchor.constraint(equalToConstant: height).isActive = true
            button.addAction(UIAction { [weak self] _ in
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                self?.onKey(key)
            }, for: .touchUpInside)
            if case .lock = key { lockButton = button }
            line.addArrangedSubview(button)
        }
        return line
    }

    private func updateVariableMenu() {
        var actions: [UIMenuElement] = variableNames.sorted().map { name in
            UIAction(title: name, image: UIImage(systemName: "function")) { [weak self] _ in self?.onKey(.text(name)) }
        }
        let create = UIAction(title: "Variable erstellen …", image: UIImage(systemName: "plus")) { [weak self] _ in
            self?.onKey(.createVariable)
        }
        if actions.isEmpty {
            actions = [create]
        } else {
            actions.append(UIMenu(options: .displayInline, children: [create]))
        }
        variableButton.menu = UIMenu(title: "Variable einfügen", children: actions)
    }

    private func updateLockKey() {
        guard let lockButton else { return }
        lockButton.setTitle(lockState == false ? "🔓" : "🔒", for: .normal)
        lockButton.isEnabled = lockState != nil
        lockButton.alpha = lockState == nil ? 0.35 : 1
        lockButton.accessibilityLabel = lockState == true ? "Maß lösen" : "Maß festlegen"
    }

    // Berührungen neben den Tasten nicht an den Viewport weiterreichen (sonst begänne dort ein Strich)
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {}
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {}
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {}

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = Self.keySize.width * CGFloat(Self.columns) + Self.spacing * CGFloat(Self.columns - 1)
        let height = Self.headerHeight + 32 + Self.keySize.height * CGFloat(Self.rows.count)
            + Self.spacing * CGFloat(Self.rows.count + 1)
        return CGSize(width: width + Self.padding * 2, height: height + Self.padding * 2)
    }
}

/// Runde Lupe mit Fadenkreuz für das Kalibrieren eines Fotos.
final class CalibrationLoupe: UIView {
    private let imageView = UIImageView()
    private let cross = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .white
        layer.cornerRadius = frame.width / 2
        layer.borderWidth = 1
        layer.borderColor = UIColor.systemGray3.cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 2)
        imageView.frame = bounds
        imageView.layer.cornerRadius = frame.width / 2
        imageView.clipsToBounds = true
        imageView.contentMode = .scaleToFill
        addSubview(imageView)
        // Feines Fadenkreuz mit Lücke in der Mitte
        let path = UIBezierPath()
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let gap: CGFloat = 4, arm: CGFloat = 18
        path.move(to: CGPoint(x: c.x - gap - arm, y: c.y))
        path.addLine(to: CGPoint(x: c.x - gap, y: c.y))
        path.move(to: CGPoint(x: c.x + gap, y: c.y))
        path.addLine(to: CGPoint(x: c.x + gap + arm, y: c.y))
        path.move(to: CGPoint(x: c.x, y: c.y - gap - arm))
        path.addLine(to: CGPoint(x: c.x, y: c.y - gap))
        path.move(to: CGPoint(x: c.x, y: c.y + gap))
        path.addLine(to: CGPoint(x: c.x, y: c.y + gap + arm))
        cross.path = path.cgPath
        cross.strokeColor = UIColor.systemOrange.cgColor
        cross.lineWidth = 1
        layer.addSublayer(cross)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht verwendet")
    }

    /// Ausschnitt von span × span Bildpixeln um pixel (Bildkoordinaten, y nach unten) zeigen.
    func show(_ image: UIImage, around pixel: CGPoint, span: CGFloat) {
        let size = bounds.size
        let scale = size.width / span
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let origin = CGPoint(x: size.width / 2 - pixel.x * scale, y: size.height / 2 - pixel.y * scale)
            let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(origin: origin, size: drawn))
        }
        imageView.image = rendered
    }
}

