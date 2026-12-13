import QuartzCore
import SwiftUI
import UIKit
import simd

// Build 180 (Kai: „exakte Flächen … das mit dem Kneten bitte wieder entfernen. Und dann lieber Sachen verformen wie
// bei Fusion“): Freiform mit Käfig, wie die Form-Umgebung von Fusion.
//
// Um den glatten Körper liegt ein grober Käfig aus Punkten, Kanten und Vierecken (FormCage.swift). Mit dem Stift
// greift man einen Punkt, eine Kante oder ein Viereck und zieht – der Körper folgt weich. Vierecke lassen sich
// herausziehen (neue Arme, Beulen, Griffe), der Käfig lässt sich verfeinern, und mit Spiegeln formt man beide Seiten
// zugleich. „OK“ rechnet daraus einen gewöhnlichen Körper aus exakten Flächen; sein Käfig bleibt gespeichert, er
// lässt sich später weiterformen. Freiformen liegen in den Ebenen im Ordner „Freiformen“.
//
// Das Werkzeug läuft über den Befehl .form (FormDriver) und nutzt die Stift-Anbindung von „Netz bearbeiten“
// (ModelTool.meshSculpt, MeshSculpt.swift): solange form.isActive gilt, gehen Stift und Antippen hierher.

/// Was der Stift greift
enum FormPick: String, CaseIterable, Identifiable {
    case points = "Punkte"
    case edges = "Kanten"
    case faces = "Flächen"

    var id: Self { self }
}

/// Wohin gezogen wird
enum FormDirection: String, CaseIterable, Identifiable {
    case free = "Frei"
    case x = "X"
    case y = "Y"
    case z = "Z"
    case normal = "Senkrecht"

    var id: Self { self }
}

/// Spiegeln an der Ebene quer zu einer Achse durch die Mitte der Form
enum FormSymmetry: String, CaseIterable, Identifiable {
    case off = "Aus"
    case x = "X"
    case y = "Y"
    case z = "Z"

    var id: Self { self }

    var axis: Int? {
        switch self {
        case .off: return nil
        case .x: return 0
        case .y: return 1
        case .z: return 2
        }
    }

    /// Name für die KI
    static func named(_ key: String?) -> FormSymmetry {
        switch key ?? "" {
        case "x": return .x
        case "y": return .y
        case "z": return .z
        default: return .off
        }
    }
}

/// Ein Element des Käfigs
enum FormElement: Equatable {
    case point(Int)
    case edge(UInt64)
    case face(Int)
}

// MARK: - Modell

extension ModelStore {
    /// Ordner der Ebenen, in dem Freiformen liegen
    static let formFolder = "Freiformen"

    /// Körper aus einem Käfig rechnen (Kernel, großer Stapel; der Aufrufer wartet). Liefert den Körper und den
    /// Käfig mit seinen Prüfwerten.
    func formSolid(_ cage: FormCage) -> (shape: PCKShape, cage: FormCage)? {
        guard let data = cage.patchData() else { return nil }
        CrashLog.note("Freiform: \(data.count / 384) Flächen werden zum Körper")
        let result = KernelThread.wait("PencilCAD.form", limit: 120) { () -> UncheckedBox<PCKShape?> in
            UncheckedBox(PCKShape.solid(bezierPatches: data))
        }
        guard let box = result, let shape = box.value, shape.isClosedSolid else { return nil }
        let volume = shape.volume
        guard volume > 1e-9 else { return nil }
        var stored = cage
        stored.volume = volume
        stored.faceCount = shape.faceCount
        return (shape, stored)
    }

    /// Käfig eines Körpers – nur, wenn der Körper noch genau die Freiform dieses Käfigs ist (nicht gebohrt,
    /// gerundet, gespiegelt …)
    func formCage(of index: Int) -> FormCage? {
        formCheck(of: index).cage
    }

    /// Build 182: wie formCage, aber mit dem Grund, falls der Körper nicht mehr als Freiform gilt. Wurde der Körper
    /// nur verschoben, ohne dass der Käfig mitkam (Kopie, Muster), wandert der Käfig hier nach.
    func formCheck(of index: Int) -> (cage: FormCage?, reason: String) {
        guard bodies.indices.contains(index), let cage = bodies[index].form else { return (nil, "kein Käfig gespeichert") }
        let shape = bodies[index].shape
        if let count = cage.faceCount, count != shape.faceCount {
            return (nil, "Flächenzahl \(shape.faceCount) statt \(count) – gebohrt, gerundet oder verschmolzen")
        }
        if let volume = cage.volume {
            let now = shape.volume
            if abs(now - volume) > max(abs(volume) * 2e-3, 1e-6) {
                return (nil, "Volumen geändert – skaliert oder beschnitten")
            }
        }
        // Lage: Hüllquader des Körpers gegen den der Käfigfläche. Lässt sich das nicht prüfen, gilt der Käfig.
        guard let numbers = shape.boundingBox?.map(\.doubleValue), numbers.count == 6,
              let surface = cage.smoothed().surfaceBounds() else { return (cage, "") }
        let low = SIMD3<Double>(numbers[0], numbers[1], numbers[2])
        let high = SIMD3<Double>(numbers[3], numbers[4], numbers[5])
        let tolerance = max(simd_distance(low, high) * 0.04, 1e-3)
        let sizeNow: SIMD3<Double> = high - low
        let sizeCage: SIMD3<Double> = surface.max - surface.min
        guard simd_distance(sizeNow, sizeCage) <= tolerance * 2 else {
            return (nil, "Größe oder Ausrichtung passt nicht mehr – gedreht kopiert, gespiegelt oder skaliert")
        }
        let centerNow: SIMD3<Double> = (low + high) / 2
        let centerCage: SIMD3<Double> = (surface.min + surface.max) / 2
        let shift: SIMD3<Double> = centerNow - centerCage
        if simd_length(shift) > tolerance {
            var moved = cage
            moved.translate(by: shift)
            return (moved, "")
        }
        return (cage, "")
    }

    /// Körper, die einen Käfig tragen (für die Liste „Vorhandene Freiformen“)
    var formBodies: [Int] {
        bodies.indices.filter { bodies[$0].form != nil }
    }

    /// Mitte für eine neue Freiform der Größe size: rechts neben dem Modell, leere Szene: über dem Ursprung
    func formPlace(size: Double, height: Double) -> SIMD3<Double> {
        if bodies.contains(where: { !$0.isHidden }), let box = mesh.bounds {
            let low = SIMD3<Double>(box.min), high = SIMD3<Double>(box.max)
            return SIMD3<Double>(high.x + size * 0.75, (low.y + high.y) / 2, (low.z + high.z) / 2)
        }
        return SIMD3<Double>(0, 0, height / 2)
    }

    /// Neue Freiform als Körper anlegen (ein Verlaufsschritt). Liefert den Index des Körpers.
    @discardableResult
    func addForm(_ cage: FormCage, name: String? = nil, step: String) -> Int? {
        guard requireKernel() else { return nil }
        guard let built = formSolid(cage) else {
            message = "Freiform: Aus dem Käfig ließ sich kein geschlossener Körper rechnen."
            return nil
        }
        commitPreview()
        var body = newBody(built.shape, name: "Freiform")
        if let name, !name.isEmpty { body.name = name }
        body.folder = Self.formFolder
        body.form = built.cage
        commit(bodies + [body], name: step)
        return bodies.count - 1
    }

    /// Geänderten Käfig auf seinen Körper übertragen (ein Verlaufsschritt). nil = gelungen, sonst der Grund.
    func applyForm(_ cage: FormCage, to index: Int, step: String) -> String? {
        guard bodies.indices.contains(index) else { return "Körper nicht gefunden." }
        guard let built = formSolid(cage) else {
            return "Aus dieser Form ließ sich kein geschlossener Körper rechnen (durchdringt sie sich selbst?)."
        }
        commitPreview()
        var list = bodies
        var body = list[index].with(built.shape)
        body.form = built.cage
        list[index] = body
        commit(list, name: step)
        return nil
    }

    /// Freiform fest mit einem Körper verschmelzen (Vereinigen). true = gelungen.
    @discardableResult
    func mergeForm(_ index: Int, into target: Int) -> Bool {
        guard bodies.indices.contains(index), bodies.indices.contains(target), index != target else { return false }
        let before = bodies.count
        applyBoolean(.union, target: target, tools: [index])
        return bodies.count == before - 1
    }
}

// MARK: - Werkzeug

/// Zustand des Werkzeugs „Freiform“.
@MainActor
final class FormEditor: ObservableObject {
    /// Das Werkzeug ist offen (Stift und Antippen von „Netz bearbeiten“ gehen dann hierher)
    @Published var isActive = false
    @Published var pick: FormPick = .faces {
        didSet { if pick != oldValue { clearSelection() } }
    }
    @Published var direction: FormDirection = .free
    @Published var symmetry: FormSymmetry = .off {
        didSet { if symmetry != oldValue { symmetryChanged() } }
    }
    /// Größe neuer Grundformen in mm
    @Published var size: Double = 60
    /// Körper, der geformt wird
    @Published private(set) var body: Int?
    @Published private(set) var selectedPoints: Set<Int> = []
    @Published private(set) var selectedEdges: Set<UInt64> = []
    @Published private(set) var selectedFaces: Set<Int> = []
    @Published private(set) var canUndo = false
    /// Der Käfig weicht vom Körper ab (wird mit „OK“ übernommen)
    @Published private(set) var changed = false
    /// Eine verworfene bzw. nicht umrechenbare Form lässt sich zurückholen
    @Published private(set) var hasStash = false
    /// Hinweis in der Karte (z. B. nach dem Einschalten des Spiegelns)
    @Published private(set) var note: String?

    private(set) var cage: FormCage?
    /// Stift, der gerade zieht
    private(set) var strokeTouch: UITouch?
    /// Element unter dem schwebenden Stift
    private(set) var hoverElement: FormElement?
    /// Zeitpunkt, zu dem der Stift zuletzt ein Element gegriffen hat (das Antippen danach gilt nicht noch einmal)
    private var lastClaim: CFTimeInterval = 0

    private var original: FormCage?
    /// Körperstand, zu dem der Käfig gehört (Rückgängig o. Ä. erkennt man daran)
    private var shapeRef: PCKShape?
    private var color = SceneBody.defaultColor
    private var undoStack: [FormCage] = []
    /// Szenennetz ohne den geformten Körper
    private var base: Mesh?
    private var shownRevision = -1
    private var previewShown = false
    private var lastPush: CFTimeInterval = 0
    private var symmetryCenter = SIMD3<Double>(repeating: 0)
    private var stash: (body: Int, shape: PCKShape, cage: FormCage)?
    /// Build 182: Körper, mit dem das Werkzeug gleich öffnen soll („Freiform weiterformen“)
    var pendingBody: Int?

    private struct Mover {
        var index: Int
        /// Spiegelpartner; gleich index = der Punkt liegt auf der Spiegelebene
        var twin: Int?
    }

    private struct Drag {
        var startPoints: [SIMD3<Double>]
        var movers: [Mover]
        /// Punkt unter dem Stift beim Aufsetzen (auf der Zugebene)
        var grab: SIMD3<Double>
        var anchor: SIMD3<Double>
        var planeNormal: SIMD3<Double>
        /// Auge beim Aufsetzen (für die Zugrichtung, die erst beim ersten Stück Weg feststeht)
        var startOrigin: SIMD3<Double>
        /// Richtung, auf die der Zug beschränkt ist
        var axis: SIMD3<Double>?
        var axisStart: Double
        var startLocation: CGPoint
        var moved: Bool
        var wasSelected: Bool
        var element: FormElement
    }

    private var drag: Drag?

    static let maxFaces = 2400

    // MARK: Beginn und Ende

    /// Werkzeug geöffnet: eine gewählte Freiform gleich übernehmen
    func start(model: ModelStore, body chosen: Int?) {
        isActive = true
        reset()
        note = nil
        // Build 182: eine gewählte Freiform gleich übernehmen – geht das nicht, sagt load den Grund
        if let chosen, model.bodies.indices.contains(chosen), model.bodies[chosen].form != nil {
            _ = load(chosen, model: model)
        }
    }

    private func reset() {
        body = nil
        cage = nil
        original = nil
        shapeRef = nil
        undoStack = []
        canUndo = false
        changed = false
        base = nil
        previewShown = false
        strokeTouch = nil
        drag = nil
        hoverElement = nil
        clearSelection()
    }

    /// Der Körper ist noch der, zu dem der Käfig gehört
    private func isValid(model: ModelStore) -> Bool {
        guard let body, let shapeRef, model.bodies.indices.contains(body) else { return false }
        return model.bodies[body].shape === shapeRef
    }

    /// Nach Rückgängig o. Ä.: die Form passt nicht mehr zum Körper – loslassen
    private func dropIfInvalid(model: ModelStore) {
        guard body != nil, !isValid(model: model) else { return }
        if previewShown { model.endSculptMesh() }
        reset()
        note = "Der Körper hat sich geändert – Freiform noch einmal antippen."
    }

    /// Freiform zum Formen übernehmen. false = dieser Körper ist keine (unveränderte) Freiform.
    @discardableResult
    func load(_ index: Int, model: ModelStore) -> Bool {
        let check = model.formCheck(of: index)
        guard let found = check.cage else {
            if model.bodies.indices.contains(index), model.bodies[index].form != nil {
                model.message = "\(model.bodies[index].name) lässt sich nicht mehr als Freiform bearbeiten: \(check.reason)."
            } else {
                model.message = "Das ist keine Freiform – in der Karte eine Grundform wählen oder eine Freiform antippen."
            }
            return false
        }
        if body == index, isValid(model: model) { return true }
        // Offene Änderungen der bisherigen Form erst übernehmen
        if body != nil, !applyChanges(model: model) { return false }
        guard model.bodies.indices.contains(index) else { return false }
        if previewShown { model.endSculptMesh() }
        reset()
        body = index
        cage = found
        original = found
        shapeRef = model.bodies[index].shape
        color = model.bodies[index].renderColor
        let box = found.bounds
        symmetryCenter = (box.min + box.max) / 2
        note = nil
        if symmetry != .off { symmetryChanged() }
        return true
    }

    /// Grundform als neue Freiform einfügen und gleich zum Formen übernehmen
    func insert(_ primitive: FormPrimitive, model: ModelStore) {
        guard size >= 1 else {
            model.message = "Freiform: Die Größe muss mindestens 1 mm sein."
            return
        }
        if body != nil, !applyChanges(model: model) { return }
        var fresh = FormCage.primitive(primitive, size: size)
        let height: Double = (fresh.surfaceBounds().map { $0.max.z - $0.min.z }) ?? size
        fresh.translate(by: model.formPlace(size: size, height: height))
        guard let index = model.addForm(fresh, step: "Freiform \(primitive.rawValue)") else { return }
        if load(index, model: model) {
            model.message = "\(model.bodies[index].name) eingefügt – mit dem Stift eine Fläche greifen und ziehen."
        }
    }

    /// Offene Änderungen als Körper übernehmen. false = ging nicht (die Form bleibt zum Zurückholen gemerkt).
    private func applyChanges(model: ModelStore) -> Bool {
        guard let body, let cage else { return true }
        guard isValid(model: model) else {
            dropIfInvalid(model: model)
            return true
        }
        guard cage != original else { return true }
        if let error = model.applyForm(cage, to: body, step: "Freiform formen") {
            if let shapeRef { stash = (body, shapeRef, cage) }
            hasStash = stash != nil
            model.message = "Freiform: \(error)"
            return false
        }
        // Der Körper ist neu: Stand nachführen
        previewShown = false
        base = nil
        if model.bodies.indices.contains(body) {
            shapeRef = model.bodies[body].shape
            original = model.bodies[body].form ?? cage
            self.cage = original
        }
        undoStack = []
        canUndo = false
        changed = false
        return true
    }

    /// „OK“: Form übernehmen und schließen
    func finish(model: ModelStore) {
        let applied = applyChanges(model: model)
        if !applied, previewShown { model.endSculptMesh() }
        let failure = applied ? nil : model.message
        if applied, previewShown { model.endSculptMesh() }
        reset()
        isActive = false
        if let failure { model.message = failure + " Sie ist nicht verloren: „Neue Freiform“ › „Letzte Form zurückholen“." }
    }

    /// „Abbrechen“: Änderungen seit dem letzten Übernehmen verwerfen
    func cancel(model: ModelStore) {
        if let body, let cage, let shapeRef, isValid(model: model), cage != original {
            stash = (body, shapeRef, cage)
            hasStash = true
        }
        if previewShown { model.endSculptMesh() }
        reset()
        isActive = false
    }

    /// Verworfene Form wieder aufnehmen
    func restoreStash(model: ModelStore) {
        guard let kept = stash else { return }
        guard model.bodies.indices.contains(kept.body), model.bodies[kept.body].shape === kept.shape,
              load(kept.body, model: model) else {
            stash = nil
            hasStash = false
            model.message = "Die gemerkte Form gehört zu einem Körper, den es so nicht mehr gibt."
            return
        }
        pushUndo()
        cage = kept.cage
        stash = nil
        hasStash = false
        afterEdit(model: model)
    }

    /// Form übernehmen und mit einem anderen Körper verschmelzen. true = gelungen (das Werkzeug kann schließen).
    func merge(into target: Int, model: ModelStore) -> Bool {
        guard let index = body, applyChanges(model: model) else { return false }
        if previewShown { model.endSculptMesh() }
        reset()
        guard model.mergeForm(index, into: target) else {
            if model.message == nil { model.message = "Verschmelzen ging nicht – die Freiform bleibt ein eigenes Teil." }
            return false
        }
        return true
    }

    // MARK: Auswahl

    func clearSelection() {
        if !selectedPoints.isEmpty { selectedPoints = [] }
        if !selectedEdges.isEmpty { selectedEdges = [] }
        if !selectedFaces.isEmpty { selectedFaces = [] }
    }

    func selectAll() {
        guard let cage else { return }
        switch pick {
        case .points: selectedPoints = Set(cage.points.indices)
        case .edges: selectedEdges = Set(cage.edgeKeys)
        case .faces: selectedFaces = Set(cage.faces.indices)
        }
    }

    var selectionCount: Int {
        switch pick {
        case .points: return selectedPoints.count
        case .edges: return selectedEdges.count
        case .faces: return selectedFaces.count
        }
    }

    private func isSelected(_ element: FormElement) -> Bool {
        switch element {
        case .point(let index): return selectedPoints.contains(index)
        case .edge(let key): return selectedEdges.contains(key)
        case .face(let index): return selectedFaces.contains(index)
        }
    }

    private func select(_ element: FormElement) {
        switch element {
        case .point(let index): selectedPoints.insert(index)
        case .edge(let key): selectedEdges.insert(key)
        case .face(let index): selectedFaces.insert(index)
        }
    }

    private func deselect(_ element: FormElement) {
        switch element {
        case .point(let index): selectedPoints.remove(index)
        case .edge(let key): selectedEdges.remove(key)
        case .face(let index): selectedFaces.remove(index)
        }
    }

    /// Build 181 (Kai: „ich möchte auch mehrere Felder auswählen können“): Antippen sammelt – jedes weitere Element
    /// kommt zur Auswahl dazu, erneutes Antippen nimmt es wieder heraus. Neben den Käfig tippen hebt die Auswahl auf.
    private func toggle(_ element: FormElement) {
        note = nil
        if isSelected(element) {
            deselect(element)
        } else {
            select(element)
        }
    }

    /// Auswahl um die angrenzenden Elemente erweitern
    func growSelection() {
        guard let cage else { return }
        guard selectionCount > 0 else {
            note = "Erweitern: erst ein Element antippen."
            return
        }
        let touched = selectionPoints(cage)
        switch pick {
        case .faces:
            var grown = selectedFaces
            for index in cage.faces(around: touched) { grown.insert(index) }
            selectedFaces = grown
        case .points:
            var grown = selectedPoints
            for key in cage.edgeKeys {
                let ends = FormCage.edgeEnds(key)
                if touched.contains(ends.0) || touched.contains(ends.1) {
                    grown.insert(ends.0)
                    grown.insert(ends.1)
                }
            }
            selectedPoints = grown
        case .edges:
            var grown = selectedEdges
            for key in cage.edgeKeys {
                let ends = FormCage.edgeEnds(key)
                if touched.contains(ends.0) || touched.contains(ends.1) { grown.insert(key) }
            }
            selectedEdges = grown
        }
    }

    /// Ganze Schleife wählen: bei Kanten die Kantenzüge durch die gewählten Kanten, bei Flächen der Ring durch zwei
    /// benachbarte gewählte Vierecke
    func selectLoop() {
        guard let cage else { return }
        switch pick {
        case .points:
            note = "Schleife: gibt es für Kanten und Flächen – oben „Kanten“ oder „Flächen“ wählen."
        case .edges:
            guard !selectedEdges.isEmpty else {
                note = "Schleife: erst eine Kante antippen – der ganze Kantenzug durch sie wird gewählt."
                return
            }
            var grown = selectedEdges
            for key in selectedEdges { grown.formUnion(cage.edgeLoop(through: key)) }
            selectedEdges = grown
            note = "Schleife: \(grown.count) Kanten gewählt."
        case .faces:
            let chosen = selectedFaces.sorted()
            guard chosen.count == 2, let ring = cage.faceLoop(through: chosen[0], chosen[1]) else {
                note = "Schleife: genau zwei benachbarte Vierecke antippen – der Ring läuft durch beide weiter um den Körper."
                return
            }
            selectedFaces = ring
            note = "Schleife: \(ring.count) Vierecke gewählt."
        }
    }

    /// Käfigpunkte der Auswahl
    private func selectionPoints(_ cage: FormCage) -> Set<Int> {
        var result = Set<Int>()
        switch pick {
        case .points:
            result = selectedPoints
        case .edges:
            for key in selectedEdges {
                let ends = FormCage.edgeEnds(key)
                result.insert(ends.0)
                result.insert(ends.1)
            }
        case .faces:
            for index in selectedFaces where cage.faces.indices.contains(index) {
                for point in cage.faces[index] { result.insert(point) }
            }
        }
        return result.filter { cage.points.indices.contains($0) }
    }

    private func center(of element: FormElement, in cage: FormCage) -> SIMD3<Double> {
        switch element {
        case .point(let index):
            return cage.points[index]
        case .edge(let key):
            let ends = FormCage.edgeEnds(key)
            return (cage.points[ends.0] + cage.points[ends.1]) / 2
        case .face(let index):
            return cage.faceCenter(index)
        }
    }

    /// Antippen im Viewport (Finger oder Stift neben dem Käfig): body = getroffener Körper, point = Punkt darauf
    func tapped(body hit: Int?, point: SIMD3<Double>?, model: ModelStore) {
        // Der Stift hat gerade schon ein Element gegriffen: dieses Antippen gehört dazu
        guard CACurrentMediaTime() - lastClaim > 0.45 else { return }
        dropIfInvalid(model: model)
        guard let hit else {
            clearSelection()
            return
        }
        if hit != body {
            _ = load(hit, model: model)
            return
        }
        guard let cage, let point else { return }
        var found: FormElement?
        switch pick {
        case .points: found = cage.nearestPoint(to: point).map { FormElement.point($0) }
        case .edges: found = cage.nearestEdge(to: point).map { FormElement.edge($0) }
        case .faces: found = cage.nearestFace(to: point).map { FormElement.face($0) }
        }
        if let found { toggle(found) }
    }

    // MARK: Greifen

    private struct Candidate {
        var element: FormElement
        var distance: CGFloat
        var depth: Float
    }

    /// Element des Käfigs unter einem Bildschirmpunkt
    func element(at location: CGPoint, ray: (origin: SIMD3<Float>, direction: SIMD3<Float>),
                 project: (SIMD3<Float>) -> CGPoint?) -> FormElement? {
        guard let cage else { return nil }
        switch pick {
        case .faces:
            return hitFace(cage, ray: ray).map { FormElement.face($0) }
        case .points:
            var found: [Candidate] = []
            for (index, p) in cage.points.enumerated() {
                let world = SIMD3<Float>(p)
                guard let screen = project(world) else { continue }
                let distance = hypot(screen.x - location.x, screen.y - location.y)
                guard distance <= 30 else { continue }
                found.append(Candidate(element: .point(index), distance: distance,
                                       depth: simd_dot(world - ray.origin, ray.direction)))
            }
            return Self.front(found)
        case .edges:
            var found: [Candidate] = []
            for key in cage.edgeKeys {
                let ends = FormCage.edgeEnds(key)
                let a = SIMD3<Float>(cage.points[ends.0]), b = SIMD3<Float>(cage.points[ends.1])
                guard let screenA = project(a), let screenB = project(b) else { continue }
                let distance = Self.distance(location, toSegment: screenA, screenB)
                guard distance <= 24 else { continue }
                let middle: SIMD3<Float> = (a + b) * 0.5
                found.append(Candidate(element: .edge(key), distance: distance,
                                       depth: simd_dot(middle - ray.origin, ray.direction)))
            }
            return Self.front(found)
        }
    }

    /// Von den Treffern im Umkreis den vordersten unter den nächsten
    private static func front(_ found: [Candidate]) -> FormElement? {
        var nearest = CGFloat.infinity
        for candidate in found { nearest = min(nearest, candidate.distance) }
        var best: Candidate?
        for candidate in found where candidate.distance <= nearest + 10 {
            if let current = best, current.depth <= candidate.depth { continue }
            best = candidate
        }
        return best?.element
    }

    private static func distance(_ p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 1e-9 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    /// Vorderstes Viereck des Käfigs auf dem Sehstrahl
    private func hitFace(_ cage: FormCage, ray: (origin: SIMD3<Float>, direction: SIMD3<Float>)) -> Int? {
        let origin = SIMD3<Double>(ray.origin), direction = SIMD3<Double>(ray.direction)
        var best: Int?
        var bestDistance = Double.infinity
        for (index, face) in cage.faces.enumerated() where face.count == 4 {
            let a = cage.points[face[0]], b = cage.points[face[1]], c = cage.points[face[2]], d = cage.points[face[3]]
            var hit = Self.intersect(origin, direction, a, b, c)
            if hit == nil { hit = Self.intersect(origin, direction, a, c, d) }
            if let distance = hit, distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return best
    }

    /// Strahl gegen Dreieck: Abstand entlang des Strahls
    private static func intersect(_ origin: SIMD3<Double>, _ direction: SIMD3<Double>, _ a: SIMD3<Double>,
                                  _ b: SIMD3<Double>, _ c: SIMD3<Double>) -> Double? {
        let edgeB: SIMD3<Double> = b - a
        let edgeC: SIMD3<Double> = c - a
        let p = simd_cross(direction, edgeC)
        let determinant = simd_dot(edgeB, p)
        guard abs(determinant) > 1e-14 else { return nil }
        let inverse = 1 / determinant
        let toOrigin: SIMD3<Double> = origin - a
        let u = simd_dot(toOrigin, p) * inverse
        guard u >= 0, u <= 1 else { return nil }
        let q = simd_cross(toOrigin, edgeB)
        let v = simd_dot(direction, q) * inverse
        guard v >= 0, u + v <= 1 else { return nil }
        let distance = simd_dot(edgeC, q) * inverse
        return distance > 1e-9 ? distance : nil
    }

    // MARK: Ziehen

    /// Stift setzt auf: true, wenn er ein Element des Käfigs greift
    func begin(_ touch: UITouch, at location: CGPoint, ray: (origin: SIMD3<Float>, direction: SIMD3<Float>),
               model: ModelStore, project: (SIMD3<Float>) -> CGPoint?) -> Bool {
        guard strokeTouch == nil else { return false }
        dropIfInvalid(model: model)
        guard let cage, let grabbed = self.element(at: location, ray: ray, project: project) else { return false }
        // Build 181: Ob das ein Antippen (sammelt) oder ein Zug wird, zeigt sich erst beim ersten Stück Weg – die
        // Auswahl bleibt bis dahin, wie sie ist
        let wasSelected = isSelected(grabbed)
        let anchor = center(of: grabbed, in: cage)
        let origin = SIMD3<Double>(ray.origin)
        let view = simd_normalize(SIMD3<Double>(ray.direction))
        // Punkt unter dem Stift auf der Ebene durch den Griff, quer zur Blickrichtung
        let along = simd_dot(anchor - origin, view)
        let grab: SIMD3<Double> = origin + view * along
        drag = Drag(startPoints: cage.points, movers: [], grab: grab, anchor: anchor, planeNormal: view,
                    startOrigin: origin, axis: nil, axisStart: 0, startLocation: location, moved: false,
                    wasSelected: wasSelected, element: grabbed)
        strokeTouch = touch
        hoverElement = nil
        lastClaim = CACurrentMediaTime()
        return true
    }

    /// Der Stift zieht wirklich: Auswahl festlegen (ein nicht gewähltes Element wird allein gezogen, ein gewähltes
    /// nimmt die ganze Auswahl mit), bewegte Punkte und Zugrichtung bestimmen
    private func prepare(_ current: inout Drag, cage: FormCage) {
        if !current.wasSelected {
            clearSelection()
            select(current.element)
        }
        let moving = selectionPoints(cage)
        var axis: SIMD3<Double>?
        switch direction {
        case .free: axis = nil
        case .x: axis = SIMD3<Double>(1, 0, 0)
        case .y: axis = SIMD3<Double>(0, 1, 0)
        case .z: axis = SIMD3<Double>(0, 0, 1)
        case .normal: axis = normal(of: moving, in: cage)
        }
        current.axis = axis
        current.axisStart = 0
        if let chosen = axis {
            current.axisStart = Self.axisParameter(origin: current.startOrigin, view: current.planeNormal,
                                                   anchor: current.anchor, axis: chosen) ?? 0
        }
        let side: Double = symmetry.axis.map { current.anchor[$0] - symmetryCenter[$0] } ?? 0
        current.movers = movers(moving, cage: cage, side: side)
    }

    /// Gemittelte Außenrichtung der Vierecke an den gewählten Punkten
    private func normal(of chosen: Set<Int>, in cage: FormCage) -> SIMD3<Double>? {
        var sum = SIMD3<Double>(repeating: 0)
        if pick == .faces {
            for index in selectedFaces where cage.faces.indices.contains(index) { sum += cage.faceNormal(index) }
        } else {
            for index in cage.faces(around: chosen) { sum += cage.faceNormal(index) }
        }
        return simd_length(sum) > 1e-12 ? simd_normalize(sum) : nil
    }

    /// Stelle auf der Geraden anchor + t · axis, die dem Sehstrahl am nächsten kommt. nil = Gerade zeigt (fast)
    /// genau in Blickrichtung.
    private static func axisParameter(origin: SIMD3<Double>, view: SIMD3<Double>, anchor: SIMD3<Double>,
                                      axis: SIMD3<Double>) -> Double? {
        let between: SIMD3<Double> = anchor - origin
        let cosine = simd_dot(axis, view)
        let denominator = 1 - cosine * cosine
        guard denominator > 0.02 else { return nil }
        return (cosine * simd_dot(view, between) - simd_dot(axis, between)) / denominator
    }

    /// Bewegte Punkte mit ihren Spiegelpartnern. side = Seite des Griffs (Vorzeichen), wenn beide Partner gewählt sind.
    private func movers(_ chosen: Set<Int>, cage: FormCage, side: Double) -> [Mover] {
        guard let axis = symmetry.axis else { return chosen.sorted().map { Mover(index: $0, twin: nil) } }
        let tolerance = max(cage.averageEdge * 0.02, 1e-6)
        let positive = side >= -tolerance
        var result: [Mover] = []
        for index in chosen.sorted() {
            let twin = cage.mirrorTwin(of: index, axis: axis, center: symmetryCenter, tolerance: tolerance)
            if let twin, twin != index, chosen.contains(twin) {
                // Beide Seiten gewählt: der Punkt auf der Seite des Griffs führt, sein Partner folgt gespiegelt
                let own: Double = cage.points[index][axis] - symmetryCenter[axis]
                if (own >= 0) != positive { continue }
            }
            result.append(Mover(index: index, twin: twin))
        }
        return result
    }

    private func apply(_ offset: SIMD3<Double>, drag: Drag, to cage: inout FormCage) {
        let axis = symmetry.axis
        for mover in drag.movers {
            guard drag.startPoints.indices.contains(mover.index) else { continue }
            var own = offset
            if let axis, mover.twin == mover.index { own[axis] = 0 }
            cage.points[mover.index] = drag.startPoints[mover.index] + own
            if let axis, let twin = mover.twin, twin != mover.index, drag.startPoints.indices.contains(twin) {
                var mirrored = offset
                mirrored[axis] = -mirrored[axis]
                cage.points[twin] = drag.startPoints[twin] + mirrored
            }
        }
    }

    func move(to location: CGPoint, ray: (origin: SIMD3<Float>, direction: SIMD3<Float>), model: ModelStore) {
        guard strokeTouch != nil, var current = drag, var shaped = cage else { return }
        if !current.moved {
            // Erst ab ein paar Punkten Weg ist es ein Zug (sonst Antippen)
            guard hypot(location.x - current.startLocation.x, location.y - current.startLocation.y) > 7 else { return }
            current.moved = true
            prepare(&current, cage: shaped)
            pushUndo()
        }
        let origin = SIMD3<Double>(ray.origin)
        let view = simd_normalize(SIMD3<Double>(ray.direction))
        var offset = SIMD3<Double>(repeating: 0)
        if let axis = current.axis {
            if let now = Self.axisParameter(origin: origin, view: view, anchor: current.anchor, axis: axis) {
                offset = axis * (now - current.axisStart)
            } else {
                note = "Die Zugrichtung zeigt genau auf dich zu – Ansicht etwas drehen."
            }
        } else {
            let facing = simd_dot(view, current.planeNormal)
            if abs(facing) > 1e-6 {
                let distance = simd_dot(current.anchor - origin, current.planeNormal) / facing
                let now: SIMD3<Double> = origin + view * distance
                offset = now - current.grab
            }
        }
        // Die Punkte ohne zweiten Verweis ändern (sonst kopiert jede Bewegung das ganze Feld)
        cage = nil
        apply(offset, drag: current, to: &shaped)
        cage = shaped
        drag = current
        lastClaim = CACurrentMediaTime()
        pushPreview(model: model, force: false)
    }

    /// Stift abgesetzt
    func end(model: ModelStore) {
        guard strokeTouch != nil else { return }
        strokeTouch = nil
        lastClaim = CACurrentMediaTime()
        guard let finished = drag else { return }
        drag = nil
        if finished.moved {
            afterEdit(model: model)
        } else {
            // Antippen: sammeln bzw. wieder herausnehmen
            toggle(finished.element)
        }
    }

    /// Stift schwebt über dem Käfig (nil = weg)
    func hover(_ element: FormElement?) {
        guard strokeTouch == nil else { return }
        hoverElement = element
    }

    // MARK: Bearbeiten

    private func pushUndo() {
        guard let cage else { return }
        undoStack.append(cage)
        if undoStack.count > 40 { undoStack.removeFirst(undoStack.count - 40) }
        canUndo = true
    }

    private func afterEdit(model: ModelStore) {
        changed = cage != original
        pushPreview(model: model, force: true)
    }

    /// Letzten Formschritt zurücknehmen
    func undo(model: ModelStore) {
        guard strokeTouch == nil, let previous = undoStack.popLast() else { return }
        cage = previous
        canUndo = !undoStack.isEmpty
        // Nummern von Punkten und Flächen können sich geändert haben
        clearSelection()
        afterEdit(model: model)
    }

    /// Gewählte Vierecke herausziehen (sign +1) bzw. eindrücken (−1)
    func extrude(sign: Double, model: ModelStore) {
        dropIfInvalid(model: model)
        guard strokeTouch == nil, var shaped = cage else { return }
        let chosenFaces = selectedFaces.filter { shaped.faces.indices.contains($0) }
        guard pick == .faces, !chosenFaces.isEmpty else {
            model.message = "Herausziehen: erst „Flächen“ wählen und ein Viereck des Käfigs antippen."
            return
        }
        guard chosenFaces.count < shaped.faces.count else {
            model.message = "Herausziehen: nicht alle Flächen auf einmal – einzelne Vierecke wählen."
            return
        }
        let distance = sign * shaped.averageEdge * 0.6
        var sets: [Set<Int>] = [chosenFaces]
        if let axis = symmetry.axis {
            let tolerance = max(shaped.averageEdge * 0.02, 1e-6)
            var mirrored = Set<Int>()
            var complete = true
            for index in chosenFaces {
                var corners = Set<Int>()
                for point in shaped.faces[index] {
                    if let twin = shaped.mirrorTwin(of: point, axis: axis, center: symmetryCenter, tolerance: tolerance) {
                        corners.insert(twin)
                    }
                }
                if corners.count == 4, let partner = shaped.face(with: corners) {
                    mirrored.insert(partner)
                } else {
                    complete = false
                }
            }
            if complete, mirrored != chosenFaces {
                let ownPoints = Set(chosenFaces.flatMap { shaped.faces[$0] })
                let twinPoints = Set(mirrored.flatMap { shaped.faces[$0] })
                if ownPoints.isDisjoint(with: twinPoints) {
                    // Getrennte Stellen links und rechts: jede für sich herausziehen
                    sets = [chosenFaces, mirrored]
                } else {
                    sets = [chosenFaces.union(mirrored)]
                }
            }
        }
        let extra = sets.reduce(0) { $0 + $1.count * 4 }
        guard shaped.faces.count + extra <= Self.maxFaces else {
            model.message = "Herausziehen: Der Käfig hat schon \(shaped.faces.count) Flächen – mehr werden zu schwer."
            return
        }
        let before = shaped
        for chosen in sets {
            guard shaped.extrude(chosen, distance: distance) else {
                model.message = "Herausziehen ging an dieser Stelle nicht."
                return
            }
        }
        undoStack.append(before)
        canUndo = true
        cage = shaped
        note = "Herausgezogen – die Flächen sind noch gewählt: jetzt weiterziehen (Richtung „Senkrecht“)."
        afterEdit(model: model)
    }

    /// Käfig verfeinern: jedes Viereck wird zu vier (die Form bleibt gleich, es gibt mehr Punkte zum Ziehen)
    func refine(model: ModelStore) {
        dropIfInvalid(model: model)
        guard strokeTouch == nil, let shaped = cage else { return }
        guard shaped.faces.count * 4 <= Self.maxFaces else {
            model.message = "Feiner: Der Käfig hat schon \(shaped.faces.count) Flächen – noch feiner wird zu schwer."
            return
        }
        let finer = shaped.refined()
        guard finer.faces.count > shaped.faces.count else { return }
        pushUndo()
        cage = finer
        clearSelection()
        note = "Käfig verfeinert: \(finer.faces.count) Flächen."
        afterEdit(model: model)
    }

    /// Build 181 (Kai: „es wäre schön, wenn man das wieder gröber machen kann“): Käfig vergröbern – die Umkehrung
    /// von „Feiner“. Je vier Vierecke werden wieder eines; feine Details gehen dabei verloren.
    func coarsen(model: ModelStore) {
        dropIfInvalid(model: model)
        guard strokeTouch == nil, let shaped = cage else { return }
        guard let coarser = shaped.coarsened() else {
            model.message = "Gröber geht bei diesem Käfig nicht: Das klappt nur, solange er den Aufbau von „Feiner“ hat "
                + "(nach Herausziehen erst wieder, wenn danach verfeinert wurde) und noch mindestens 24 Flächen."
            return
        }
        pushUndo()
        cage = coarser
        clearSelection()
        note = "Käfig vergröbert: \(coarser.faces.count) Flächen. Feine Details sind dabei geglättet – „Schritt zurück“ holt sie wieder."
        afterEdit(model: model)
    }

    // MARK: Build 183 – weitere Werkzeuge (nach Fusion Form, Rhino SubD, Alias)

    /// Kantenschleife einfügen: quer durch die gewählte Kante und alle Kanten des Rings daneben
    func insertLoop(model: ModelStore) {
        dropIfInvalid(model: model)
        guard strokeTouch == nil, var shaped = cage else { return }
        guard pick == .edges, selectedEdges.count == 1, let key = selectedEdges.first else {
            model.message = "Schleife einfügen: oben „Kanten“ wählen und genau eine Kante antippen – quer durch sie und "
                + "alle Kanten daneben läuft dann eine neue Kantenschleife um den Körper."
            return
        }
        let before = shaped
        guard var loop = shaped.insertLoop(across: key) else {
            model.message = "Schleife einfügen ging an dieser Kante nicht."
            return
        }
        if let axis = symmetry.axis {
            // Spiegelbild der Kante: liegt es in einem anderen Ring, bekommt auch der eine Schleife
            let tolerance = max(before.averageEdge * 0.02, 1e-6)
            let ends = FormCage.edgeEnds(key)
            if let a = before.mirrorTwin(of: ends.0, axis: axis, center: symmetryCenter, tolerance: tolerance),
               let b = before.mirrorTwin(of: ends.1, axis: axis, center: symmetryCenter, tolerance: tolerance), a != b {
                let twinKey = FormCage.edgeKey(a, b)
                if twinKey != key, shaped.topology().edgeFaces[twinKey] != nil,
                   let second = shaped.insertLoop(across: twinKey) {
                    loop.formUnion(second)
                }
            }
        }
        guard shaped.faces.count <= Self.maxFaces else {
            model.message = "Schleife einfügen: Der Käfig würde mit \(shaped.faces.count) Flächen zu schwer."
            return
        }
        undoStack.append(before)
        canUndo = true
        cage = shaped
        selectedEdges = loop
        note = "Kantenschleife eingefügt und gewählt – jetzt ziehen oder mit Größer/Kleiner verändern."
        afterEdit(model: model)
    }

    /// Spiegelbilder der Vierecke (nil = nicht alle haben eines)
    private func mirrorFaces(_ chosen: Set<Int>, in shaped: FormCage, axis: Int) -> Set<Int>? {
        let tolerance = max(shaped.averageEdge * 0.02, 1e-6)
        var result = Set<Int>()
        for index in chosen {
            var corners = Set<Int>()
            for point in shaped.faces[index] {
                if let twin = shaped.mirrorTwin(of: point, axis: axis, center: symmetryCenter, tolerance: tolerance) {
                    corners.insert(twin)
                }
            }
            guard corners.count == 4, let partner = shaped.face(with: corners) else { return nil }
            result.insert(partner)
        }
        return result
    }

    /// Gewählte Vierecke einrücken: in jedem entsteht ein kleineres, das gewählt bleibt
    func inset(model: ModelStore) {
        dropIfInvalid(model: model)
        guard strokeTouch == nil, var shaped = cage else { return }
        var chosen = selectedFaces.filter { shaped.faces.indices.contains($0) }
        guard pick == .faces, !chosen.isEmpty else {
            model.message = "Einrücken: oben „Flächen“ wählen und ein oder mehrere Vierecke antippen."
            return
        }
        if let axis = symmetry.axis, let mirrored = mirrorFaces(chosen, in: shaped, axis: axis) {
            chosen.formUnion(mirrored)
        }
        guard shaped.faces.count + chosen.count * 4 <= Self.maxFaces else {
            model.message = "Einrücken: Der Käfig hat schon \(shaped.faces.count) Flächen – mehr werden zu schwer."
            return
        }
        let before = shaped
        guard shaped.inset(chosen, factor: 0.6) else { return }
        undoStack.append(before)
        canUndo = true
        cage = shaped
        note = "Eingerückt – die kleinen Vierecke sind gewählt: jetzt herausziehen, eindrücken oder ziehen."
        afterEdit(model: model)
    }

    /// Auswahl (ohne Auswahl: alles) Punkt für Punkt neu legen; mit Spiegeln folgt die andere Seite.
    /// target liefert zu (Punktnummer, Mitte der Auswahl, bisherige Lagen) die neue Lage.
    private func reshape(model: ModelStore,
                         _ target: (_ index: Int, _ middle: SIMD3<Double>, _ start: [SIMD3<Double>]) -> SIMD3<Double>) {
        dropIfInvalid(model: model)
        guard strokeTouch == nil, var shaped = cage else { return }
        var chosen = selectionPoints(shaped)
        if chosen.isEmpty { chosen = Set(shaped.points.indices) }
        guard !chosen.isEmpty else { return }
        var sum = SIMD3<Double>(repeating: 0)
        for index in chosen { sum += shaped.points[index] }
        let middle: SIMD3<Double> = sum / Double(chosen.count)
        let side: Double = symmetry.axis.map { middle[$0] - symmetryCenter[$0] } ?? 0
        let list = movers(chosen, cage: shaped, side: side)
        let start = shaped.points
        pushUndo()
        let axis = symmetry.axis
        for mover in list {
            var moved = target(mover.index, middle, start)
            if let axis, mover.twin == mover.index { moved[axis] = start[mover.index][axis] }
            shaped.points[mover.index] = moved
            if let axis, let twin = mover.twin, twin != mover.index {
                var mirrored = moved
                mirrored[axis] = 2 * symmetryCenter[axis] - moved[axis]
                shaped.points[twin] = mirrored
            }
        }
        cage = shaped
        afterEdit(model: model)
    }

    /// Achse aus der Einstellung „Richtung“ (Frei = Z, Senkrecht = quer zur Auswahl)
    private func settingAxis(_ shaped: FormCage) -> SIMD3<Double> {
        switch direction {
        case .x: return SIMD3<Double>(1, 0, 0)
        case .y: return SIMD3<Double>(0, 1, 0)
        case .z, .free: return SIMD3<Double>(0, 0, 1)
        case .normal: return normal(of: selectionPoints(shaped), in: shaped) ?? SIMD3<Double>(0, 0, 1)
        }
    }

    /// Auswahl (ohne Auswahl: alles) um ihre Mitte drehen; die Achse folgt der Einstellung „Richtung“
    func rotate(by degrees: Double, model: ModelStore) {
        guard let shaped = cage else { return }
        let axis = settingAxis(shaped)
        let rotation = simd_quatd(angle: degrees * Double.pi / 180, axis: axis)
        reshape(model: model) { index, middle, start in
            let arm: SIMD3<Double> = start[index] - middle
            return middle + rotation.act(arm)
        }
        let name = direction == .free ? "Z" : direction.rawValue
        note = "Gedreht um \(Int(abs(degrees)))° um die Achse „\(name)“ – die Achse stellst du unter „Richtung“ ein."
    }

    /// Auswahl in eine Ebene drücken: quer zur Achse aus „Richtung“ (Frei/Senkrecht = quer zur Auswahl)
    func flatten(model: ModelStore) {
        guard let shaped = cage else { return }
        let chosen = selectionPoints(shaped)
        guard chosen.count >= 3 else {
            model.message = "Abflachen: mindestens drei Punkte wählen (z. B. mehrere Vierecke)."
            return
        }
        var across = settingAxis(shaped)
        if direction == .free, let own = normal(of: chosen, in: shaped) { across = own }
        reshape(model: model) { index, middle, start in
            let arm: SIMD3<Double> = start[index] - middle
            return start[index] - across * simd_dot(arm, across)
        }
        note = "Abgeflacht: die Auswahl liegt jetzt in einer Ebene."
    }

    /// Auswahl (ohne Auswahl: alles) glätten: jeder Punkt rückt halb zur Mitte seiner Nachbarn
    func smooth(model: ModelStore) {
        guard let shaped = cage else { return }
        var around = [[Int]](repeating: [], count: shaped.points.count)
        for key in shaped.edgeKeys {
            let ends = FormCage.edgeEnds(key)
            around[ends.0].append(ends.1)
            around[ends.1].append(ends.0)
        }
        reshape(model: model) { index, _, start in
            let list = around[index]
            guard !list.isEmpty else { return start[index] }
            var sum = SIMD3<Double>(repeating: 0)
            for neighbor in list { sum += start[neighbor] }
            let average: SIMD3<Double> = sum / Double(list.count)
            let step: SIMD3<Double> = average - start[index]
            return start[index] + step * 0.5
        }
        note = "Geglättet."
    }

    /// Auswahl (ohne Auswahl: alles) um ihre Mitte vergrößern bzw. verkleinern
    func scale(by factor: Double, model: ModelStore) {
        dropIfInvalid(model: model)
        guard strokeTouch == nil, var shaped = cage, factor > 0 else { return }
        var chosen = selectionPoints(shaped)
        if chosen.isEmpty { chosen = Set(shaped.points.indices) }
        var sum = SIMD3<Double>(repeating: 0)
        for index in chosen { sum += shaped.points[index] }
        let middle: SIMD3<Double> = sum / Double(chosen.count)
        let side: Double = symmetry.axis.map { middle[$0] - symmetryCenter[$0] } ?? 0
        let list = movers(chosen, cage: shaped, side: side)
        let start = shaped.points
        pushUndo()
        let axis = symmetry.axis
        for mover in list {
            var target: SIMD3<Double> = middle + (start[mover.index] - middle) * factor
            if let axis, mover.twin == mover.index { target[axis] = start[mover.index][axis] }
            shaped.points[mover.index] = target
            if let axis, let twin = mover.twin, twin != mover.index {
                var mirrored = target
                mirrored[axis] = 2 * symmetryCenter[axis] - target[axis]
                shaped.points[twin] = mirrored
            }
        }
        cage = shaped
        afterEdit(model: model)
    }

    private func symmetryChanged() {
        guard let cage, let axis = symmetry.axis else {
            if symmetry == .off { note = nil }
            return
        }
        let box = cage.bounds
        symmetryCenter = (box.min + box.max) / 2
        let tolerance = max(cage.averageEdge * 0.02, 1e-6)
        var paired = 0
        for index in cage.points.indices
        where cage.mirrorTwin(of: index, axis: axis, center: symmetryCenter, tolerance: tolerance) != nil {
            paired += 1
        }
        if paired == cage.points.count {
            note = "Spiegeln \(symmetry.rawValue): beide Seiten formen sich zugleich."
        } else {
            note = "Spiegeln \(symmetry.rawValue): \(paired) von \(cage.points.count) Punkten haben ein Spiegelbild – "
                + "die übrigen bewegen sich allein."
        }
    }

    // MARK: Anzeige

    private func pushPreview(model: ModelStore, force: Bool) {
        let now = CACurrentMediaTime()
        guard force || now - lastPush > 1.0 / 30 else { return }
        lastPush = now
        guard let body, let cage, model.bodies.indices.contains(body) else { return }
        // Bei wenigen Vierecken einmal verfeinern: die Vorschau gleicht dann dem fertigen Körper
        let source = cage.faces.count <= 300 ? cage.refined() : cage
        guard let patches = source.patches() else { return }
        let divisions = patches.count <= 400 ? 6 : (patches.count <= 1400 ? 4 : 3)
        let surface = FormCage.tessellate(patches, divisions: divisions)
        var part = Mesh()
        part.vertices.reserveCapacity(surface.positions.count)
        for index in surface.positions.indices {
            part.vertices.append(Vertex(position: surface.positions[index], normal: surface.normals[index], color: color))
        }
        part.indices = surface.indices
        part.triangleFaces = [FaceRef](repeating: FaceRef(body: body, face: 1), count: surface.indices.count / 3)
        // Hat inzwischen jemand anderes das Szenennetz neu gerechnet (Ausblenden o. Ä.), die übrigen Körper neu holen
        if base == nil || model.revision != shownRevision {
            base = SculptMesh.mesh(model.mesh, without: body)
        }
        var combined = base ?? Mesh()
        combined.append(part)
        model.showSculptMesh(combined)
        shownRevision = model.revision
        previewShown = true
    }

    /// Linien und Punkte des Käfigs für den Viewport
    func overlay(model: ModelStore) -> [LineGroup] {
        guard let cage, isValid(model: model) else { return [] }
        var groups: [LineGroup] = []
        let cageColor = SIMD3<Float>(0.2, 0.42, 0.85)
        let chosenColor = SIMD3<Float>(0.98, 0.45, 0.05)
        let hoverColor = SIMD3<Float>(0.35, 0.7, 1)
        func world(_ index: Int) -> SIMD3<Float> { SIMD3<Float>(cage.points[index]) }
        func outline(_ face: Int) -> [SIMD3<Float>] {
            let corners = cage.faces[face]
            var line: [SIMD3<Float>] = corners.map { world($0) }
            if let first = line.first { line.append(first) }
            return line
        }
        func segment(_ key: UInt64) -> [SIMD3<Float>] {
            let ends = FormCage.edgeEnds(key)
            return [world(ends.0), world(ends.1)]
        }
        // Käfig
        var lines: [[SIMD3<Float>]] = []
        for key in cage.edgeKeys { lines.append(segment(key)) }
        var all = LineGroup(polylines: lines, color: cageColor, width: 1.2, onTop: false)
        if pick == .points {
            all.dots = cage.points.map { SIMD3<Float>($0) }
            all.dotRadius = 4.5
        }
        groups.append(all)
        // Spiegelebene
        if let axis = symmetry.axis {
            let box = cage.bounds
            let extent: SIMD3<Double> = (box.max - box.min) * 0.65
            let u = (axis + 1) % 3, v = (axis + 2) % 3
            var corners: [SIMD3<Float>] = []
            for (su, sv) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0)] {
                var p = symmetryCenter
                p[u] += su * max(extent[u], 1e-3)
                p[v] += sv * max(extent[v], 1e-3)
                corners.append(SIMD3<Float>(p))
            }
            groups.append(LineGroup(polylines: [corners], color: SIMD3<Float>(0.55, 0.3, 0.85), width: 1.5, onTop: false))
        }
        // Stift schwebt
        if let hoverElement {
            switch hoverElement {
            case .point(let index) where cage.points.indices.contains(index):
                groups.append(LineGroup(polylines: [], color: hoverColor, width: 0, dots: [world(index)], dotRadius: 8,
                                        onTop: true))
            case .edge(let key) where cage.points.indices.contains(FormCage.edgeEnds(key).1):
                groups.append(LineGroup(polylines: [segment(key)], color: hoverColor, width: 3, onTop: true))
            case .face(let index) where cage.faces.indices.contains(index):
                groups.append(LineGroup(polylines: [outline(index)], color: hoverColor, width: 3, onTop: true))
            default:
                break
            }
        }
        // Auswahl
        var chosenLines: [[SIMD3<Float>]] = []
        var chosenDots: [SIMD3<Float>] = []
        switch pick {
        case .points:
            for index in selectedPoints where cage.points.indices.contains(index) { chosenDots.append(world(index)) }
        case .edges:
            for key in selectedEdges where cage.points.indices.contains(FormCage.edgeEnds(key).1) {
                chosenLines.append(segment(key))
            }
        case .faces:
            for index in selectedFaces where cage.faces.indices.contains(index) { chosenLines.append(outline(index)) }
        }
        if !chosenLines.isEmpty || !chosenDots.isEmpty {
            groups.append(LineGroup(polylines: chosenLines, color: chosenColor, width: 3.5, dots: chosenDots,
                                    dotRadius: 7, onTop: true))
        }
        return groups
    }
}

// MARK: - Viewport

extension ViewportView {
    /// Freiform: Stift setzt auf einem Element des Käfigs auf (true = die Berührung gehört dem Formwerkzeug)
    func formBegan(_ touch: UITouch) -> Bool {
        guard let workspace, workspace.tool == .meshSculpt, workspace.form.isActive, !workspace.sketch.isActive,
              let renderer else { return false }
        let location = touch.location(in: self)
        let size = bounds.size
        let camera = renderer.camera
        guard let ray = camera.ray(through: location, viewSize: size) else { return false }
        let claimed = workspace.form.begin(touch, at: location, ray: ray, model: workspace.model) { point in
            camera.project(point, viewSize: size)
        }
        if claimed { refresh() }
        return claimed
    }

    func formMoved(_ touches: Set<UITouch>) -> Bool {
        guard let workspace, let touch = workspace.form.strokeTouch, touches.contains(touch), let renderer else { return false }
        let location = touch.location(in: self)
        if let ray = renderer.camera.ray(through: location, viewSize: bounds.size) {
            workspace.form.move(to: location, ray: ray, model: workspace.model)
            refresh()
        }
        return true
    }

    func formEnded(_ touches: Set<UITouch>) -> Bool {
        guard let workspace, let touch = workspace.form.strokeTouch, touches.contains(touch) else { return false }
        workspace.form.end(model: workspace.model)
        refresh()
        return true
    }

    func formHover(at location: CGPoint?) {
        guard let workspace, workspace.form.isActive, let renderer else { return }
        var found: FormElement?
        if let location {
            let size = bounds.size
            let camera = renderer.camera
            if let ray = camera.ray(through: location, viewSize: size) {
                found = workspace.form.element(at: location, ray: ray) { point in
                    camera.project(point, viewSize: size)
                }
            }
        }
        if found != workspace.form.hoverElement {
            workspace.form.hover(found)
            refresh()
        }
    }

    func addFormOverlay(to groups: inout [LineGroup]) {
        guard let workspace else { return }
        groups.append(contentsOf: workspace.form.overlay(model: workspace.model))
    }
}

// MARK: - Befehl

/// Befehl „Freiform“ (START › Neue Freiform). Nutzt das Werkzeug .meshSculpt für Stift und Antippen.
enum FormDriver: LegacyTapDriver {
    static let id = ModelCommandID.form
    static let title = "Freiform"
    static let icon = "hand.draw"
    static let legacyTool = ModelTool.meshSculpt

    @MainActor static func build(_ ws: Workspace) -> ModelCommand {
        let chosen = ws.form.pendingBody ?? ws.model.selectedBody
        ws.form.pendingBody = nil
        ws.activate(legacyTool)
        ws.toolExplanation = nil
        ws.form.start(model: ws.model, body: chosen)
        return ModelCommand(id, inputs: [])
    }

    @MainActor static func content(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(FormCard(workspace: ws, model: ws.model, form: ws.form))
    }

    @MainActor static func finish(_ cmd: ModelCommand, _ ws: Workspace) {
        ws.form.finish(model: ws.model)
        LegacyFinish.commit(ws)
    }

    @MainActor static func abort(_ cmd: ModelCommand, _ ws: Workspace) {
        ws.form.cancel(model: ws.model)
        LegacyFinish.cancel(ws)
    }
}

// MARK: - Karte

/// Karte des Werkzeugs: Grundformen, Greifen, Richtung, Spiegeln, Herausziehen, Verfeinern.
struct FormCard: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore
    @ObservedObject var form: FormEditor

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Freiform", systemImage: "hand.draw")
                    .font(.headline)
                if form.body == nil {
                    startSection
                } else {
                    grabSection
                    Divider()
                    toolSection
                    Divider()
                    moreSection
                }
                infoBox(status)
            }
            .frame(minWidth: 280, idealWidth: 380, maxWidth: 440, alignment: .leading)
        }
    }

    // MARK: Beginn

    private var startSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Grundform wählen")
                .font(.subheadline.weight(.semibold))
            primitiveGrid
            NumberField(title: "Größe", value: form.size) { value in
                if value >= 1 { form.size = value }
            }
            existingSection
            if form.hasStash {
                Button {
                    form.restoreStash(model: model)
                } label: {
                    Label("Letzte Form zurückholen", systemImage: "arrow.uturn.backward.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .hoverTip("Letzte Form zurückholen", "Holt die zuletzt verworfene bzw. nicht umrechenbare Form wieder in den Käfig.")
            }
        }
    }

    /// Build 182 (Kai: „wenn ich das Teil auswähle, kann ich es nicht mehr weiter bearbeiten“): vorhandene
    /// Freiformen als Liste zum Weiterformen
    @ViewBuilder
    private var existingSection: some View {
        let existing = model.formBodies
        if existing.isEmpty {
            Text("Eine fertige Freiform lässt sich später hier oder durch Antippen wieder öffnen.")
                .font(.footnote)
                .foregroundStyle(Color.primary.opacity(0.75))
        } else {
            Text("Vorhandene Freiform weiterformen")
                .font(.subheadline.weight(.semibold))
            ForEach(existing, id: \.self) { index in
                Button {
                    form.load(index, model: model)
                } label: {
                    Label(model.bodies[index].name, systemImage: "hand.draw")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .tint(Color.primary)
            }
        }
    }

    private var primitiveGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(FormPrimitive.allCases) { primitive in
                gridButton(primitive.rawValue, primitive.systemImage) { form.insert(primitive, model: model) }
            }
        }
    }

    // MARK: Greifen

    private var grabSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Greifen", selection: $form.pick) {
                ForEach(FormPick.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .hoverTip("Greifen", "Was der Stift am Käfig greift: einzelne Punkte, Kanten oder ganze Vierecke.")
            HStack(spacing: 8) {
                Text("Richtung")
                    .frame(width: 70, alignment: .leading)
                Picker("Richtung", selection: $form.direction) {
                    ForEach(FormDirection.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
            }
            .hoverTip("Richtung", "Frei = in der Bildebene ziehen. X, Y, Z = nur entlang dieser Achse. Senkrecht = aus der Fläche heraus bzw. hinein.")
            HStack(spacing: 8) {
                Text("Spiegeln")
                    .frame(width: 70, alignment: .leading)
                Picker("Spiegeln", selection: $form.symmetry) {
                    ForEach(FormSymmetry.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
            }
            .hoverTip("Spiegeln", "Formt beide Seiten zugleich: gespiegelt an der Ebene quer zu dieser Achse durch die Mitte der Form.")
            selectionTools
        }
    }

    // MARK: Werkzeuge

    private var toolSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            toolHeading("Käfig")
            cageTools
            toolHeading("Flächen")
            faceTools
            toolHeading("Auswahl verändern")
            changeTools
        }
    }

    private func toolHeading(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.secondary)
    }

    private var cageTools: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
            gridButton("Feiner", "square.grid.3x3") { form.refine(model: model) }
                .hoverTip("Feiner", "Teilt jedes Viereck des Käfigs in vier: die Form bleibt gleich, es gibt mehr Punkte für Details.")
            gridButton("Gröber", "square.grid.2x2") { form.coarsen(model: model) }
                .hoverTip("Gröber", "Macht „Feiner“ rückgängig: je vier Vierecke werden wieder eines. Feine Details gehen dabei verloren.")
            gridButton("Schleife einfügen", "rectangle.split.2x1") { form.insertLoop(model: model) }
                .hoverTip("Schleife einfügen", "Kanten wählen, eine Kante antippen: quer durch sie läuft eine neue Kantenschleife um den Körper – mehr Punkte nur an dieser Stelle.")
            gridButton("Schritt zurück", "arrow.uturn.backward") { form.undo(model: model) }
                .disabled(!form.canUndo)
                .hoverTip("Schritt zurück", "Nimmt den letzten Formschritt zurück (bis zu 40).")
        }
    }

    private var faceTools: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
            gridButton("Herausziehen", "arrow.up.square") { form.extrude(sign: 1, model: model) }
                .hoverTip("Herausziehen", "Die gewählten Vierecke wachsen als neuer Abschnitt heraus (Arm, Beule, Griff) – danach weiterziehen.")
            gridButton("Eindrücken", "arrow.down.square") { form.extrude(sign: -1, model: model) }
                .hoverTip("Eindrücken", "Wie Herausziehen, aber nach innen (Mulde).")
            gridButton("Einrücken", "square.on.square.dashed") { form.inset(model: model) }
                .hoverTip("Einrücken", "In jedem gewählten Viereck entsteht ein kleineres – z. B. als Ansatz für einen Zapfen oder eine Mulde.")
        }
    }

    private var changeTools: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
            gridButton("Größer", "plus.magnifyingglass") { form.scale(by: 1.1, model: model) }
                .hoverTip("Größer", "Vergrößert die Auswahl um 10 % um ihre Mitte (ohne Auswahl: die ganze Form).")
            gridButton("Kleiner", "minus.magnifyingglass") { form.scale(by: 1 / 1.1, model: model) }
                .hoverTip("Kleiner", "Verkleinert die Auswahl um ihre Mitte (ohne Auswahl: die ganze Form).")
            gridButton("Drehen +15°", "arrow.counterclockwise") { form.rotate(by: 15, model: model) }
                .hoverTip("Drehen", "Dreht die Auswahl um ihre Mitte. Die Achse folgt der Einstellung „Richtung“ (Frei = Z).")
            gridButton("Drehen −15°", "arrow.clockwise") { form.rotate(by: -15, model: model) }
                .hoverTip("Drehen", "Dreht die Auswahl um ihre Mitte in die andere Richtung.")
            gridButton("Abflachen", "square.3.layers.3d.down.right") { form.flatten(model: model) }
                .hoverTip("Abflachen", "Drückt die Auswahl in eine Ebene – quer zur Achse aus „Richtung“ (Frei/Senkrecht = quer zur Auswahl).")
            gridButton("Glätten", "wand.and.stars") { form.smooth(model: model) }
                .hoverTip("Glätten", "Beruhigt die Auswahl: jeder Punkt rückt halb zur Mitte seiner Nachbarn (ohne Auswahl: die ganze Form).")
        }
    }

    /// Build 181: Auswahl – Antippen sammelt mehrere Elemente
    private var selectionTools: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Antippen wählt mehrere nacheinander, erneut antippen nimmt eines wieder heraus. Ziehen bewegt die ganze Auswahl.")
                .font(.footnote)
                .foregroundStyle(Color.primary.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
                gridButton("Erweitern", "plus.square.dashed") { form.growSelection() }
                    .hoverTip("Erweitern", "Nimmt alle Elemente dazu, die an die Auswahl grenzen.")
                gridButton("Schleife", "circle.dashed") { form.selectLoop() }
                    .hoverTip("Schleife", "Kanten: der ganze Kantenzug durch die gewählte Kante. Flächen: zwei benachbarte Vierecke wählen – der Ring läuft um den Körper.")
                gridButton("Alles wählen", "checkmark.square") { form.selectAll() }
                    .hoverTip("Alles wählen", "Wählt den ganzen Käfig: Ziehen verschiebt dann die ganze Form.")
                gridButton("Auswahl aufheben", "square.dashed") { form.clearSelection() }
            }
        }
    }

    // MARK: Einsetzen

    private var mergeTargets: [Int] {
        model.bodies.indices.filter { $0 != form.body && !model.bodies[$0].isHidden }
    }

    private var moreSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("OK übernimmt die Form als eigenes Teil.")
                .font(.footnote)
                .foregroundStyle(Color.primary.opacity(0.75))
            if !mergeTargets.isEmpty {
                Menu {
                    ForEach(mergeTargets, id: \.self) { index in
                        Button(model.bodies[index].name) {
                            if form.merge(into: index, model: model) { workspace.cancelCommand() }
                        }
                    }
                } label: {
                    Label("Mit Körper verschmelzen …", systemImage: "square.on.square")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .tint(Color.primary)
                .hoverTip("Verschmelzen", "Übernimmt die Form und vereinigt sie fest mit dem gewählten Körper. Danach ist sie keine Freiform mehr.")
            }
            Menu {
                ForEach(FormPrimitive.allCases) { primitive in
                    Button {
                        form.insert(primitive, model: model)
                    } label: {
                        Label(primitive.rawValue, systemImage: primitive.systemImage)
                    }
                }
            } label: {
                Label("Weitere Grundform", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .tint(Color.primary)
        }
    }

    // MARK: Bausteine

    private func gridButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .tint(Color.primary)
    }

    private func infoBox(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .foregroundStyle(Color.secondary)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12)))
    }

    private var status: String {
        guard let index = form.body, model.bodies.indices.contains(index), let cage = form.cage else {
            return "Die Grundform erscheint mit einem Käfig aus Vierecken. Mit dem Stift greifen und ziehen – der Körper folgt weich."
        }
        if let note = form.note { return note }
        let chosen = form.selectionCount
        let chosenText = chosen == 0 ? "mit dem Stift ein Element greifen und ziehen" : "\(chosen) gewählt"
        let open = form.changed ? " · noch nicht übernommen" : ""
        return "\(model.bodies[index].name): Käfig mit \(cage.faces.count) Flächen, \(chosenText)\(open)"
    }
}

// MARK: - Wiedereinstieg

/// Build 182 (Kai: „wenn ich das Teil auswähle, kann ich es nicht mehr weiter bearbeiten“): Ist im Auswählen-Modus
/// eine Freiform gewählt, erscheint unten ein Knopf, der sie wieder im Freiform-Werkzeug öffnet.
struct FormEditPill: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore

    private var candidate: Int? {
        guard workspace.command == nil, workspace.tool == .select, !workspace.sketch.isActive,
              let index = model.selectedBody, model.bodies.indices.contains(index),
              model.bodies[index].form != nil else { return nil }
        return index
    }

    var body: some View {
        if let index = candidate {
            Button {
                workspace.editForm(index)
            } label: {
                Label("Freiform weiterformen", systemImage: "hand.draw")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.accentColor, in: Capsule())
            }
            .buttonStyle(.plain)
            .transition(.opacity)
        }
    }
}
