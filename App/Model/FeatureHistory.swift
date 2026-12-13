import Foundation
import simd

// Parametrischer Verlauf (Fahrplan Nr. 1, Vorbild Fusion 360/Onshape): Jeder Schritt, der Körper erzeugt oder
// ändert, wird als Feature mit seinen Werten aufgezeichnet (Extrudieren, Drehen, Grundkörper, Abrunden/Fase,
// Fläche ziehen, Schale, Boolesch, Verschieben/Drehen, Spiegeln, Muster, Löschen). Ändern sich eine Skizze, ein
// Maß, eine Variable oder ein Feature-Wert, rechnet der Nachbau ab dem betroffenen Feature alle folgenden neu.
//
// Pragmatische Lösung des Topologie-Namensproblems: Skizzenbereiche werden über einen Punkt im Bereich gefunden,
// Kanten über Mitte, Richtung ins Material und Länge, Flächen über Mitte, Normale und Größe – beim Nachbau gilt
// die nächstgelegene passende Kante bzw. Fläche. Schritte, die sich nicht nachbauen lassen (Direktmodellierung,
// Import, KI, Fläche versetzen …), werden als „fester Stand“ gespeichert (die geänderten Körper als STEP im Ordner
// features/), damit der Nachbau trotzdem durchläuft und ab dort mit dem gespeicherten Stand weitermacht.

// MARK: - Datenmodell

enum FeatureKind: String, Codable, CaseIterable {
    /// Fester Stand: Körper zum Zeitpunkt einer nicht nachbaubaren Änderung (bzw. Ausgangsstand alter Projekte)
    case snapshot
    case extrude
    case revolve
    case primitive
    case fillet
    case chamfer
    /// Ebene Fläche(n) eines Körpers ziehen
    case faceExtrude
    case shell
    case boolean
    case move
    case rotate
    case mirror
    case pattern
    case delete
    /// Blechschritt (App/Sheet/SheetModelReplay.swift)
    case sheetMetal

    var systemImage: String {
        switch self {
        case .snapshot: "cube.transparent"
        case .extrude: "sc.extrude"
        case .revolve: "sc.revolve"
        case .primitive: "sc.box"
        case .fillet: "sc.fillet"
        case .chamfer: "sc.chamfer"
        case .faceExtrude: "sc.presspull"
        case .shell: "sc.shell"
        case .boolean: "sc.combine"
        case .move: "sc.move"
        case .rotate: "rotate.3d"
        case .mirror: "sc.mirror"
        case .pattern: "sc.pattern_rect"
        case .delete: "sc.delete"
        case .sheetMetal: "sc.flange"
        }
    }
}

/// Art eines Feature-Werts: bestimmt Einheit und wie eine Formel ausgerechnet wird.
enum FeatureUnit: String, Codable {
    /// mm; Zahlen in Formeln zählen in der Projekteinheit
    case length
    /// Grad
    case angle
    /// Anzahl (ganzzahlig)
    case count
    /// Position entlang einer Kante in Prozent.
    case percent

    func evaluate(_ text: String, variables: [String: Double]) throws -> Double {
        switch self {
        case .length:
            return try Formula.evaluateLength(text, variables: variables)
        case .angle, .percent:
            return try Formula.evaluate(text, variables: variables)
        case .count:
            let value = try Formula.evaluate(text, variables: variables)
            // Anzahl begrenzen (1…10 000), bevor irgendwo Int(...) daraus wird (C1: Int(1e20) stürzte ab)
            return Double(clampedCount(value))
        }
    }
}

/// Änderbarer Wert eines Features; formula (z. B. „wand * 2“) lässt ihn Variablen folgen.
struct FeatureParameter: Codable, Identifiable, Hashable {
    var key: String
    var title: String
    var value: Double
    var unit: FeatureUnit
    var formula: String?

    var id: String { key }

    static func length(_ key: String, _ title: String, _ value: Double) -> FeatureParameter {
        FeatureParameter(key: key, title: title, value: value, unit: .length)
    }

    static func angle(_ key: String, _ title: String, _ value: Double) -> FeatureParameter {
        FeatureParameter(key: key, title: title, value: value, unit: .angle)
    }

    static func count(_ key: String, _ title: String, _ value: Int) -> FeatureParameter {
        FeatureParameter(key: key, title: title, value: Double(value), unit: .count)
    }

    static func percent(_ key: String, _ title: String, _ value: Double) -> FeatureParameter {
        FeatureParameter(key: key, title: title, value: value, unit: .percent)
    }
}

/// Skizzenbereich als Punkt im Bereich (lokale Skizzenkoordinaten) statt als Index; Index und Anzahl der
/// Bereiche dienen als Rückfall, wenn der Punkt nach einer Änderung in keinem Bereich mehr liegt.
struct RegionProbe: Codable, Hashable {
    var sketchID: UUID
    var point: SIMD2<Double>
    var index: Int
    var regionCount: Int
}

/// Kante als geometrische Signatur: Mitte, Richtung ins Material (Winkelhalbierende) und Länge.
struct EdgeSignature: Codable, Hashable {
    var body: Int
    var midpoint: SIMD3<Double>
    var direction: SIMD3<Double>
    var length: Double
}

/// Fläche als geometrische Signatur: Mitte, mittlere Normale (0 bei rundum gekrümmten Flächen) und Größe.
struct FaceSignature: Codable, Hashable {
    var body: Int
    var center: SIMD3<Double>
    var normal: SIMD3<Double>
    var area: Double
}

/// Darstellung eines gespeicherten Körpers (wie bodies.json).
struct SnapshotBodyMeta: Codable, Hashable {
    var name: String
    var color: [Float]
    var isHidden: Bool
    var sketchID: UUID?
    var folder: String?
    var componentID: UUID?
    var placement: [Double]?
    /// Material (Materials.swift); fehlt in älteren Ständen
    var material: String? = nil
    /// Gewinde (ThreadNotes.swift); fehlt in älteren Ständen
    var threads: [ThreadNote]? = nil
    /// Oberfläche (SurfaceFinish.swift); fehlt in älteren Ständen
    var finish: String? = nil
    /// Inhalt des Texts bei Textkörpern (SketchTextEdit.swift); fehlt in älteren Ständen
    var textLabel: String? = nil
    /// Blechrezept (App/Sheet/SheetModel.swift); fehlt in älteren Ständen
    var sheetMetal: SheetBodyInfo? = nil
    /// Eingefügtes Normteil; optional für ältere Snapshots.
    var standardPart: StandardPartSpec? = nil
    /// Negativteil (Build 109)
    var negative: Bool? = nil
    var negativeGhostHidden: Bool? = nil
    /// Build 139
    var negativeSettings: NegativeSettings? = nil
    /// Build 152: Teil-Kennung für Gelenke und Bewegung seither
    var partID: UUID? = nil
    var partMotion: [Double]? = nil
    /// Build 180: Käfig der Freiform (FormCage.swift)
    var form: FormCage? = nil
}

/// Fester Stand: full = alle Körper, sonst nur die geänderten (changed, in dieser Reihenfolge) und die neuen.
struct SnapshotInfo: Codable, Hashable {
    var full: Bool
    var changed: [Int] = []
    var metas: [SnapshotBodyMeta] = []
}

/// Eingaben eines Features (je nach Art belegt).
struct FeatureData: Codable {
    /// ExtrudeMode, BooleanKind bzw. Musterart („linear“/„kreis“) als Rohwert
    var mode: String?
    var direction: String?
    var thinSide: String?
    var thin: Bool?
    var throughHoles: Bool?
    /// Skizze lag beim Aufzeichnen auf einer Körperfläche (Richtung beim Abziehen)
    var onFace: Bool?
    var regions: [RegionProbe]?
    /// Kopien gelöschter Skizzen, damit der Nachbau auch ohne sie gelingt
    var sketchCopies: [StoredSketch]?
    var edges: [EdgeSignature]?
    /// Parameter-Schlüssel je Kante bei gemeinsam berechneten Rundungen mit verschiedenen Radien.
    var edgeRadiusKeys: [String]?
    /// Optionaler Eingabemodus für eine konstante Rundung zwischen ebenen Flächen.
    /// Der Radius bleibt als Kernel-Parameter gespeichert; chordWidth ist das bearbeitbare Nutzereingabemaß.
    var chordFactor: Double?
    /// Build 42: Rundungsoptionen (BlendOptions-Rohwerte); nil = Standard (Rolling Ball, G1, Kreis, Automatisch).
    /// Werte dazu als Parameter „setback“ (mm) und „rhoPercent“ (%). Fehlen in älteren Ständen und bei Standard.
    var blendCorner: String?
    var blendContinuity: String?
    var blendProfile: String?
    var blendOverflow: String?
    var faces: [FaceSignature]?
    /// Ziel-Körper (Index)
    var target: Int?
    /// Betroffene Körper (Indizes)
    var bodies: [Int]?
    var tools: [Int]?
    var keepTools: Bool?
    var primitive: String?
    /// Punkt: Einfügepunkt, Achsursprung bzw. Ebenenpunkt
    var origin: SIMD3<Double>?
    /// Richtung: Achse bzw. Normale
    var axis: SIMD3<Double>?
    var axis2: SIMD3<Double>?
    /// Je Körper: Drehmitte bzw. Spiegelpunkt
    var points: [SIMD3<Double>]?
    var copies: Bool?
    var divides: Bool?
    var closed: Bool?
    var snapshot: SnapshotInfo?
    /// Neuer Körper: jeder Skizzenbereich ein eigener Körper (separatedParts). Fehlt in älteren Ständen: dort wurden
    /// angrenzende Bereiche zusammengefasst und berührende Teile verschmolzen – beim Nachbau ebenso, damit die
    /// Körpernummern späterer Schritte stimmen.
    var separateParts: Bool?
    // Eigenschaften-Panel nach SolidCraft (ExtrudeCommand.swift, RevolveCommand.swift, PrimitiveCommand.swift):
    // was das Panel beim Bearbeiten braucht. Fehlt in älteren Ständen.
    /// Ausmaß (ExtrudeExtent bzw. „Winkel“/„Bis Objekt“ beim Drehen) als Rohwert
    var extent: String?
    /// Start versetzt (mm entlang der Skizzennormale)
    var startOffset: Double?
    /// Bis Objekt bzw. Von Objekt: angetippter Punkt
    var toObject: SIMD3<Double>?
    var fromObject: SIMD3<Double>?
    /// Symmetrisch als Gesamtabstand: Parameter „distance“ ist je Seite gespeichert (Nachbau), das Panel zeigt
    /// das Doppelte. nil/false = alter Weg (Wert je Seite)
    var symmetricTotal: Bool?
    /// Operation von der Automatik gewählt (nicht von Hand)
    var operationAuto: Bool?
    /// Richtung umgekehrt (Panel-Schalter)
    var flipped: Bool?
    /// Blechschritt (App/Sheet/SheetModelReplay.swift); fehlt in älteren Ständen
    var sheet: SheetFeatureData?
}

/// Ein Schritt im parametrischen Verlauf.
struct Feature: Codable, Identifiable {
    var id = UUID()
    var name: String
    var kind: FeatureKind
    var parameters: [FeatureParameter] = []
    var data = FeatureData()
    /// Unterdrückt: beim Nachbau übersprungen (ausgegraut in der Zeitleiste)
    var isSuppressed = false
    /// Beim letzten Nachbau fehlgeschlagen (rot in der Zeitleiste) und übersprungen
    var failed = false
    /// Grund des Fehlschlags
    var problem: String?

    init(name: String, kind: FeatureKind) {
        self.name = name
        self.kind = kind
    }

    var systemImage: String {
        if kind == .primitive, let primitive = data.primitive.flatMap(Primitive.init(rawValue:)) {
            return primitive.systemImage
        }
        if kind == .boolean, let boolean = data.mode.flatMap(BooleanKind.init(rawValue:)) {
            return boolean.systemImage
        }
        if kind == .pattern, data.mode == "kreis" { return "sc.pattern_circ" }
        return kind.systemImage
    }

    func value(_ key: String) -> Double? {
        parameters.first { $0.key == key }?.value
    }

    var usesFormulas: Bool { parameters.contains { $0.formula != nil } }
}

// MARK: Rundungsoptionen (Build 42)

extension Feature {
    /// Rundungsoptionen dieses Features (Standard, wenn keine gespeichert sind; Fase: immer Standard).
    /// Unbekannte Rohwerte (neuere App) zählen als nicht standard und ungültig: kein stiller Rückfall beim Nachbau.
    var blendOptions: BlendOptions {
        guard kind == .fillet else { return .standard }
        // Unbekannter Rohwert: absichtlich ungültig (Setback ohne gültigen Abstand) → Nachbau meldet einen Fehler
        let unknown = BlendOptions(corner: .setback, setback: Double.nan)
        var options = BlendOptions.standard
        if let raw = data.blendCorner {
            guard let corner = BlendOptions.Corner(rawValue: raw) else { return unknown }
            options.corner = corner
        }
        if let raw = data.blendContinuity {
            guard let continuity = BlendOptions.Continuity(rawValue: raw) else { return unknown }
            options.continuity = continuity
        }
        if let raw = data.blendProfile {
            guard let profile = BlendOptions.Profile(rawValue: raw) else { return unknown }
            options.profile = profile
        }
        if let raw = data.blendOverflow {
            guard let overflow = BlendOptions.Overflow(rawValue: raw) else { return unknown }
            options.overflow = overflow
        }
        if options.corner == .setback { options.setback = value("setback") }
        if options.profile == .conic { options.rho = value("rhoPercent").map { $0 / 100 } }
        return options
    }

    /// Optionen setzen (normalisiert). Standard entfernt alle Optionsfelder und die Parameter „setback“/„rhoPercent“ –
    /// ein Standard-Feature schreibt keine neuen Schlüssel. Eine unveränderte Formel am Parameter bleibt stehen.
    mutating func applyBlendOptions(_ options: BlendOptions) {
        let normalized = kind == .fillet ? options.normalized : nil
        data.blendCorner = normalized.flatMap { $0.corner == .rollingBall ? nil : $0.corner.rawValue }
        data.blendContinuity = normalized.flatMap { $0.continuity == .g1 ? nil : $0.continuity.rawValue }
        data.blendProfile = normalized.flatMap { $0.profile == .circle ? nil : $0.profile.rawValue }
        data.blendOverflow = normalized.flatMap { $0.overflow == .automatic ? nil : $0.overflow.rawValue }
        setOptionParameter("setback", "Setback-Abstand", unit: .length, normalized?.setback)
        setOptionParameter("rhoPercent", "Profil Rho", unit: .percent, normalized?.rho.map { $0 * 100 })
    }

    private mutating func setOptionParameter(_ key: String, _ title: String, unit: FeatureUnit, _ value: Double?) {
        guard let value else {
            parameters.removeAll { $0.key == key }
            return
        }
        if let index = parameters.firstIndex(where: { $0.key == key }) {
            if abs(parameters[index].value - value) > 1e-9 || !value.isFinite {
                parameters[index].value = value
                parameters[index].formula = nil
            }
        } else {
            parameters.append(FeatureParameter(key: key, title: title, value: value, unit: unit))
        }
    }
}

struct FeatureError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Aufzeichnung, die erst beim Übernehmen vervollständigt wird (Bereiche, Kanten, Flächen → Signaturen).
struct PendingFeature {
    var feature: Feature
    var regions: [RegionRef] = []
    var edges: [EdgeRef] = []
    var faces: [FaceRef] = []
}

/// Zustand des Verlaufs, der nicht veröffentlicht wird (ModelStore.featureRecorder).
final class FeatureRecorder {
    /// Feature der offenen Vorschau (wird mit commitPreview übernommen)
    var preview: PendingFeature?
    /// Feature des nächsten commit
    var pending: PendingFeature?
    /// Nachbau: neue Feature-Liste für den nächsten commit
    var replacement: [Feature]?
    /// Körper nach jedem Feature (nur im Speicher; beschleunigt den Nachbau)
    var cache: [UUID: [SceneBody]] = [:]
    /// N6 (Build 41): Stände gelungener Schritte NACH einem Fehler, nur für die Zeitleiste (bodies(afterFeatures:)).
    /// Bewusst getrennt von `cache`: ein teilweise ungültiger Stand wird keine Basis für Nachbau, Rundung oder
    /// Vorzustand. Wird geleert, sobald sich die Feature-Liste ändert (ModelStore.features didSet).
    var timelineCache: [UUID: [SceneBody]] = [:]
    /// Entbehrlicher Zwischenstand vor dem letzten Fillet. Die Feature-ID verhindert Nutzung nach Verlaufsänderungen.
    var preBlendShape: (featureID: UUID, body: Int, shape: PCKShape)?
    var preBlendCacheID: UUID?
    /// Nur für die nächste Übernahme einer gemeinsam berechneten Nachbarrundung.
    var preBlendCandidate: (featureID: UUID, body: Int, shape: PCKShape)?
    /// Körper der festen Stände (aus features/<id>.step nachgeladen)
    var snapshots: [UUID: [SceneBody]] = [:]
    /// Vorschau einer Rundung bzw. Fase, die vor spätere Schnitte eingefügt wird (BlendBeforeCuts.swift); wird
    /// mit commitPreview zur neuen Feature-Liste
    var orderedPreview: OrderedBlendPreview?
    /// Gemerkte Suche nach der ursprünglichen Kante (je Kantenauswahl und Körper, BlendBeforeCuts.swift)
    var blendPlacement: BlendPlacement?
    /// Gemerkte Suche nach einer angrenzenden vorigen Rundung (ineinanderlaufende Rundungen, BlendBeforeCuts.swift)
    var blendMerge: BlendMergeMemo?
}

/// Was nach einem fehlgeschlagenen Schritt im Nachbau gesperrt bleibt (Build 41, schwache Bugfixe 1 und 2).
struct ReplayFailureState {
    /// Körper, deren Stand nach dem Fehler nicht stimmt
    var bodies = Set<Int>()
    /// Ab diesem Index sind Körpernummern unsicher (ein neuer Körper fehlt); nil = keine
    var from: Int?
    /// Wirkung unbekannt: alles Folgende gesperrt bis zum nächsten vollständigen Stand
    var global = false
    /// Name des ersten fehlgeschlagenen Schritts; nil = kein Fehler
    var blocking: String?
}

/// Inhalt von features.json.
private struct FeatureFile: Codable {
    var features: [Feature]
    var bodyCount: Int
    var preBlendCache: PreBlendCache?
}

private struct PreBlendCache: Codable {
    var id: UUID
    var featureID: UUID
    var body: Int
    var finalVolume: Double
}

/// Bereich samt Skizze (beim Nachbau aufgelöst).
private struct ResolvedRegion {
    var region: SketchRegion
    var sketch: StoredSketch
}

/// Mitte, mittlere Normale und Größe einer Fläche (aus dem Anzeigenetz).
private struct FaceStats {
    var center: SIMD3<Double>
    var normal: SIMD3<Double>
    var area: Double
}

// MARK: - Aufzeichnen

extension ModelStore {
    /// Gewählte Skizzenbereiche extrudiert (Vorschau).
    func noteExtrude(mode: ExtrudeMode, distance: Double) {
        guard let first = selectedRegions.first, sketches.indices.contains(first.sketch) else { return }
        let plane = sketches[first.sketch].plane
        let name = mode == .newBody ? "Extrudieren" : "Extrudieren (\(mode.rawValue))"
        var feature = Feature(name: name, kind: .extrude)
        feature.parameters.append(.length("distance", "Abstand", distance))
        if regionDirection == .twoSides {
            feature.parameters.append(.length("second", "Zweite Seite", regionSecondValue))
        }
        if regionTaper != 0 {
            feature.parameters.append(.angle("taper", "Verjüngung", regionTaper))
        }
        if regionThin {
            feature.parameters.append(.length("thickness", "Wandstärke", regionThinThickness))
        }
        feature.data.mode = mode.rawValue
        feature.data.direction = regionDirection.rawValue
        feature.data.thin = regionThin
        feature.data.thinSide = regionThinSide.rawValue
        feature.data.throughHoles = regionThroughHoles
        feature.data.onFace = plane.isOnFace
        feature.data.target = unionTarget(plane.sourceBody)
        feature.data.separateParts = true
        feature.data.symmetricTotal = regionDirection == .symmetric && regionSymmetricTotal ? true : nil
        // Versetzter Start und Dünn „Zwei Seiten“ kennt der Nachbau nicht: fester Stand statt falschem Feature
        if regionStartOffset != 0 || (regionThin && regionThinThickness2 != nil) {
            featureRecorder.preview = nil
            return
        }
        featureRecorder.preview = PendingFeature(feature: feature, regions: selectedRegions)
    }

    /// Angaben des Eigenschaften-Panels an die offene Extrusion bzw. Drehung hängen (nach noteExtrude/noteRevolve).
    func notePanelData(extent: String?, toObject: SIMD3<Double>?, fromObject: SIMD3<Double>?, operationAuto: Bool,
                       flipped: Bool) {
        guard var pending = featureRecorder.preview,
              pending.feature.kind == .extrude || pending.feature.kind == .revolve else { return }
        pending.feature.data.extent = extent
        pending.feature.data.toObject = toObject
        pending.feature.data.fromObject = fromObject
        pending.feature.data.operationAuto = operationAuto
        pending.feature.data.flipped = flipped ? true : nil
        featureRecorder.preview = pending
    }

    /// Bereiche um eine Achse gedreht (Vorschau).
    func noteRevolve(axisOrigin: SIMD3<Double>, axis: SIMD3<Double>, degrees: Double, mode: ExtrudeMode) {
        guard hasPreview, let first = selectedRegions.first, sketches.indices.contains(first.sketch) else { return }
        let name = mode == .newBody ? "Drehen" : "Drehen (\(mode.rawValue))"
        var feature = Feature(name: name, kind: .revolve)
        feature.parameters.append(.angle("angle", "Winkel", degrees))
        feature.data.mode = mode.rawValue
        feature.data.origin = axisOrigin
        feature.data.axis = axis
        feature.data.target = unionTarget(sketches[first.sketch].plane.sourceBody)
        feature.data.separateParts = true
        feature.data.direction = ExtrudeDirection.oneSide.rawValue
        feature.data.extent = "angle"
        featureRecorder.preview = PendingFeature(feature: feature, regions: selectedRegions)
    }

    /// Grundkörper eingefügt (Vorschau).
    func notePrimitive(_ primitive: Primitive, size: SIMD3<Double>, base: SIMD3<Double>) {
        var feature = Feature(name: primitive.rawValue, kind: .primitive)
        switch primitive {
        case .box:
            feature.parameters = [.length("x", "Breite", size.x), .length("y", "Tiefe", size.y), .length("z", "Höhe", size.z)]
        case .cylinder, .cone:
            feature.parameters = [.length("x", "Durchmesser", size.x), .length("z", "Höhe", size.z)]
        case .sphere:
            feature.parameters = [.length("x", "Durchmesser", size.x)]
        case .torus:
            feature.parameters = [.length("x", "Durchmesser", size.x), .length("z", "Rohr-Ø", size.z)]
        }
        feature.data.primitive = primitive.rawValue
        feature.data.origin = base
        feature.data.mode = ExtrudeMode.newBody.rawValue
        featureRecorder.preview = PendingFeature(feature: feature)
    }

    /// Kanten abgerundet bzw. gefast (Vorschau). value = tatsächlich verwendeter Wert.
    /// edges = tatsächlich verrundete Kanten (nil = die gewählten).
    func noteBlend(_ operation: EdgeOperation, value: Double, second: Double? = nil, end: Double? = nil,
                   partialRange: ClosedRange<Double>? = nil,
                   edges: [EdgeRef]? = nil, options: BlendOptions? = nil) {
        guard let body = selectedEdges.first?.body else { return }
        var feature = Self.blendFeature(operation, value: value, second: second, end: end,
                                        partialRange: partialRange, options: options)
        feature.data.target = body
        let used = edges ?? selectedEdges
        featureRecorder.preview = PendingFeature(feature: feature, edges: used.filter { $0.body == body })
    }

    /// Die Sehnenbreite an der fertigen Vorschau und damit am nächsten Verlaufsschritt erhalten.
    /// Ein mit einer früheren Rundung verschmolzener Mehrfachradius bleibt im Radiusmodus.
    func noteBlendChord(width: Double, factor: Double) {
        guard width.isFinite, width > 0, factor.isFinite, factor > 0 else { return }
        if var pending = featureRecorder.preview, pending.feature.kind == .fillet,
           pending.feature.value("end") == nil, pending.feature.value("startPercent") == nil {
            let actualWidth = (pending.feature.value("radius") ?? width / factor) * factor
            pending.feature.data.chordFactor = factor
            pending.feature.parameters.append(.length("chordWidth", "Sehnenbreite", actualWidth))
            featureRecorder.preview = pending
            return
        }
        guard var ordered = featureRecorder.orderedPreview else { return }
        // Schwacher Bugfix 4 (Build 41, HANDOFF-A H1): Eine mit einer früheren bzw. der letzten Rundung
        // zusammengefasste Rundung (BlendBeforeCuts.blendMerge vergibt eine neue UUID) ERSETZT features[index] – die
        // Anzahl bleibt gleich. Sie ist kein neues Feature und bleibt im Radiusmodus; sonst würde chordWidth = alter
        // Radius × Faktor der neuen Kanten gesetzt und beim Bearbeiten der Radius des früheren Kantensatzes verändert.
        guard ordered.features.count > features.count else { return }
        let oldIDs = Set(features.map(\.id))
        let newIndices = ordered.features.indices.filter {
            !oldIDs.contains(ordered.features[$0].id) && ordered.features[$0].kind == .fillet
        }
        guard newIndices.count == 1 else { return }
        let index = newIndices[0]
        // Wie im ersten Zweig: variable Rundung und Teilrundung kennen keine Sehnenbreite
        guard ordered.features[index].value("end") == nil, ordered.features[index].value("startPercent") == nil else {
            return
        }
        let actualWidth = (ordered.features[index].value("radius") ?? width / factor) * factor
        ordered.features[index].data.chordFactor = factor
        ordered.features[index].parameters.append(.length("chordWidth", "Sehnenbreite", actualWidth))
        featureRecorder.orderedPreview = ordered
    }

    /// Feature „Abrunden“ bzw. „Fase“ mit seinen Werten (ohne Kanten und Ziel).
    /// Build 42: options nur bei Abrunden (Standard bzw. nil = keine neuen Schlüssel).
    static func blendFeature(_ operation: EdgeOperation, value: Double, second: Double? = nil,
                             end: Double? = nil, partialRange: ClosedRange<Double>? = nil,
                             options: BlendOptions? = nil) -> Feature {
        var feature: Feature
        if operation == .fillet {
            feature = Feature(name: partialRange != nil ? "Teilweise abrunden"
                              : end == nil ? "Abrunden" : "Variabel abrunden", kind: .fillet)
            feature.parameters.append(.length("radius", end == nil ? "Radius" : "Anfangsradius", value))
            if let end { feature.parameters.append(.length("end", "Endradius", end)) }
            if let partialRange {
                feature.parameters.append(.percent("startPercent", "Start", partialRange.lowerBound * 100))
                feature.parameters.append(.percent("stopPercent", "Ende", partialRange.upperBound * 100))
            }
            if let options { feature.applyBlendOptions(options) }
        } else {
            feature = Feature(name: "Fase", kind: .chamfer)
            feature.parameters.append(.length("distance", "Abstand", value))
            if let second { feature.parameters.append(.length("second", "Zweiter Abstand", second)) }
        }
        return feature
    }

    /// Ebene Flächen gezogen (Vorschau).
    func noteFaceExtrude(distance: Double) {
        let faces = selectedFaces.filter { bodies.indices.contains($0.body) }
        guard !faces.isEmpty else { return }
        var feature = Feature(name: faces.count > 1 ? "Flächen ziehen" : "Fläche ziehen", kind: .faceExtrude)
        feature.parameters.append(.length("distance", "Abstand", distance))
        featureRecorder.preview = PendingFeature(feature: feature, faces: faces)
    }

    /// Schale (Vorschau).
    func noteShell(thickness: Double, closed: Bool) {
        guard let face = selection else { return }
        var feature = Feature(name: "Schale", kind: .shell)
        feature.parameters.append(.length("thickness", "Wandstärke", thickness))
        feature.data.target = face.body
        feature.data.closed = closed
        let faces = closed ? [] : selectedFaces.filter { $0.body == face.body }
        featureRecorder.preview = PendingFeature(feature: feature, faces: faces)
    }

    /// Boolesche Operation (direkt übernommen).
    func noteBoolean(_ kind: BooleanKind, target: Int, tools: [Int], keepTools: Bool, clearance: Double = 0) {
        var feature = Feature(name: kind.rawValue, kind: .boolean)
        if kind == .subtract, clearance > 0 {
            // Spiel beim Abziehen (MoldTools.swift): in der Zeitleiste änderbar
            feature.parameters.append(.length("clearance", "Spiel", clearance))
        }
        feature.data.mode = kind.rawValue
        feature.data.target = target
        feature.data.tools = tools
        feature.data.keepTools = keepTools
        featureRecorder.pending = PendingFeature(feature: feature)
    }

    /// Körper gelöscht (direkt übernommen).
    func noteDelete(_ indices: [Int]) {
        var feature = Feature(name: indices.count == 1 ? "Löschen" : "\(indices.count) Körper löschen", kind: .delete)
        feature.data.bodies = indices
        featureRecorder.pending = PendingFeature(feature: feature)
    }

    /// Gewählte Körper verschoben bzw. als Reihe kopiert (Vorschau).
    func noteMove(offset: SIMD3<Double>, copies: Bool, count: Int, divides: Bool) {
        let name = count > 1 ? "Reihe kopieren" : copies ? "Kopieren" : "Verschieben"
        var feature = Feature(name: name, kind: .move)
        feature.parameters = [.length("x", "X", offset.x), .length("y", "Y", offset.y), .length("z", "Z", offset.z)]
        if copies { feature.parameters.append(.count("count", "Anzahl", count)) }
        feature.data.bodies = selectedBodies
        feature.data.copies = copies
        feature.data.divides = divides
        featureRecorder.preview = PendingFeature(feature: feature)
    }

    /// Körper gedreht: centers je Körper (direct = sofort übernommen statt Vorschau).
    func noteRotate(_ indices: [Int], centers: [SIMD3<Double>], axis: SIMD3<Double>, degrees: Double, copies: Bool,
                    direct: Bool) {
        var feature = Feature(name: copies ? "Gedreht kopieren" : "Drehen", kind: .rotate)
        feature.parameters.append(.angle("angle", "Winkel", degrees))
        feature.data.bodies = indices
        feature.data.points = centers
        feature.data.axis = axis
        feature.data.copies = copies
        if direct {
            featureRecorder.pending = PendingFeature(feature: feature)
        } else {
            featureRecorder.preview = PendingFeature(feature: feature)
        }
    }

    /// Gespiegelt (Vorschau). Die Spiegelpunkte sind die Körpermitten bzw. der Punkt der Bezugsebene.
    func noteMirror(_ plane: MirrorPlane, keepOriginal: Bool, fixed: (origin: SIMD3<Double>, normal: SIMD3<Double>)?) {
        let indices = selectedBodies.filter { bodies.indices.contains($0) }
        var points: [SIMD3<Double>] = []
        for index in indices {
            // Spiegeln an einer achsparallelen Ebene durch die Mitte lässt den Hüllquader gleich
            let point = fixed?.origin ?? center(ofBody: index) ?? SIMD3<Double>(0, 0, 0)
            points.append(point)
        }
        var feature = Feature(name: "Spiegeln", kind: .mirror)
        feature.data.bodies = indices
        feature.data.points = points
        feature.data.axis = fixed?.normal ?? plane.normal
        feature.data.copies = keepOriginal
        featureRecorder.preview = PendingFeature(feature: feature)
    }

    /// Rechteckmuster (Vorschau).
    func noteLinearPattern(count: Int, spacing: Double, direction: SIMD3<Double>, count2: Int, spacing2: Double,
                           direction2: SIMD3<Double>) {
        var feature = Feature(name: "Muster linear", kind: .pattern)
        feature.parameters = [.count("count", "Anzahl", count), .length("spacing", "Abstand", spacing)]
        if count2 > 1 {
            feature.parameters.append(.count("count2", "Anzahl 2", count2))
            feature.parameters.append(.length("spacing2", "Abstand 2", spacing2))
        }
        feature.data.mode = "linear"
        feature.data.bodies = selectedBodies
        feature.data.axis = direction
        feature.data.axis2 = direction2
        featureRecorder.preview = PendingFeature(feature: feature)
    }

    /// Kreismuster (Vorschau).
    func noteCircularPattern(count: Int, angle: Double, axisOrigin: SIMD3<Double>, axis: SIMD3<Double>) {
        var feature = Feature(name: "Muster kreisförmig", kind: .pattern)
        feature.parameters = [.count("count", "Anzahl", count), .angle("angle", "Winkel", angle)]
        feature.data.mode = "kreis"
        feature.data.bodies = selectedBodies
        feature.data.origin = axisOrigin
        feature.data.axis = axis
        featureRecorder.preview = PendingFeature(feature: feature)
    }

    /// commitPreview: das Feature der Vorschau wird mit dem folgenden commit aufgezeichnet.
    func takePreviewFeature() {
        let recorder = featureRecorder
        recorder.pending = recorder.preview
        recorder.preview = nil
        // Rundung vor Schnitt: die umgestellte Liste samt ihren Zwischenständen übernehmen
        if let ordered = recorder.orderedPreview {
            recorder.orderedPreview = nil
            recorder.pending = nil
            recorder.replacement = ordered.features
            for (id, state) in ordered.states { recorder.cache[id] = state }
        }
    }

    /// Skizze wird gelöscht: Features, die sie verwenden, behalten eine Kopie (Nachbau bleibt möglich).
    func embedSketchCopy(_ sketch: StoredSketch) {
        var list = features
        var changed = false
        for index in list.indices {
            let uses = (list[index].data.regions ?? []).contains { $0.sketchID == sketch.id }
            guard uses else { continue }
            var copies = list[index].data.sketchCopies ?? []
            copies.removeAll { $0.id == sketch.id }
            copies.append(sketch)
            list[index].data.sketchCopies = copies
            changed = true
        }
        if changed { features = list }
    }

    /// Ziel beim Vereinigen wie extrusionResult: Körper der Skizzenfläche, sonst der zuletzt erzeugte.
    private func unionTarget(_ sourceBody: Int?) -> Int? {
        if let sourceBody, bodies.indices.contains(sourceBody) { return sourceBody }
        return bodies.indices.last
    }

    /// Haken in commit: Feature anhängen, Liste des Nachbaus übernehmen oder einen festen Stand speichern.
    /// previous = Körper vor dem Schritt.
    func recordFeature(name: String, previous: [SceneBody]) {
        let recorder = featureRecorder
        let candidate = recorder.preBlendCandidate
        let cachedPreBlend = recorder.preBlendShape
        let cachedPreBlendID = recorder.preBlendCacheID
        recorder.preBlendShape = nil
        recorder.preBlendCacheID = nil
        recorder.preBlendCandidate = nil
        defer {
            recorder.pending = nil
            recorder.replacement = nil
        }
        if let replacement = recorder.replacement {
            features = replacement
            if let last = replacement.last, last.kind == .fillet, let candidate,
               candidate.featureID == last.id {
                recorder.preBlendShape = candidate
            }
            return
        }
        if let pending = recorder.pending {
            var feature = pending.feature
            completeSignatures(&feature, pending: pending, previous: previous)
            features.append(feature)
            recorder.cache[feature.id] = bodies
            if feature.kind == .fillet, let body = feature.data.target ?? feature.data.edges?.first?.body,
               previous.indices.contains(body) {
                recorder.preBlendShape = (feature.id, body, previous[body].shape)
            }
            trimFeatureCache()
            return
        }
        var sameShapes = previous.count == bodies.count
        if sameShapes {
            for index in bodies.indices where previous[index].shape !== bodies[index].shape {
                sameShapes = false
                break
            }
        }
        if sameShapes {
            if previous.count == bodies.count,
               previous.indices.contains(where: { previous[$0].standardPart != bodies[$0].standardPart }) {
                appendSnapshot(name: name, previous: previous)
                return
            }
            // Nur Skizzen, Farbe, Ordner … geändert: kein Feature
            if let last = features.last { recorder.cache[last.id] = bodies }
            recorder.preBlendShape = cachedPreBlend
            recorder.preBlendCacheID = cachedPreBlendID
            return
        }
        if bodies.isEmpty, sketches.isEmpty {
            // „Alles löschen“: neuer Anfang
            features = []
            recorder.cache = [:]
            return
        }
        appendSnapshot(name: name, previous: previous)
    }

    /// Fester Stand: nur die geänderten und neuen Körper, bei weniger Körpern alle.
    private func appendSnapshot(name: String, previous: [SceneBody]) {
        let current = bodies
        var info = SnapshotInfo(full: true)
        var stored: [SceneBody] = current
        if current.count >= previous.count, !previous.isEmpty {
            var changed: [Int] = []
            for index in previous.indices where previous[index].shape !== current[index].shape
                || previous[index].standardPart != current[index].standardPart {
                changed.append(index)
            }
            if changed.count < previous.count {
                let replaced: [SceneBody] = changed.map { current[$0] }
                let added: [SceneBody] = Array(current[previous.count...])
                info = SnapshotInfo(full: false, changed: changed)
                stored = replaced + added
            }
        }
        info.metas = stored.map { Self.snapshotMeta($0) }
        var feature = Feature(name: name, kind: .snapshot)
        feature.data.snapshot = info
        featureRecorder.snapshots[feature.id] = stored
        features.append(feature)
        featureRecorder.cache[feature.id] = current
        trimFeatureCache()
    }

    /// Bereiche → Punkte im Bereich, Kanten und Flächen → Signaturen (am Körper vor dem Schritt).
    private func completeSignatures(_ feature: inout Feature, pending: PendingFeature, previous: [SceneBody]) {
        if !pending.regions.isEmpty {
            feature.data.regions = pending.regions.compactMap { probe(for: $0) }
        }
        if !pending.edges.isEmpty {
            var signatures: [EdgeSignature] = []
            for ref in pending.edges where previous.indices.contains(ref.body) {
                if let signature = Self.edgeSignature(previous[ref.body].shape, edge: ref.edge, body: ref.body) {
                    signatures.append(signature)
                }
            }
            feature.data.edges = signatures
        }
        if !pending.faces.isEmpty {
            var tables: [Int: [Int: FaceStats]] = [:]
            var signatures: [FaceSignature] = []
            for ref in pending.faces where previous.indices.contains(ref.body) {
                let table = tables[ref.body] ?? Self.faceTable(previous[ref.body].shape)
                tables[ref.body] = table
                if let stats = table[ref.face] {
                    signatures.append(FaceSignature(body: ref.body, center: stats.center, normal: stats.normal, area: stats.area))
                }
            }
            feature.data.faces = signatures
        }
    }

    /// Punkt, der sicher im Bereich liegt: Polygonmitte oder Mitte eines seiner größten Dreiecke.
    private func probe(for ref: RegionRef) -> RegionProbe? {
        guard sketches.indices.contains(ref.sketch) else { return nil }
        let sketch = sketches[ref.sketch]
        guard sketch.regions.indices.contains(ref.region) else { return nil }
        let polygon = sketch.regions[ref.region].polygon
        var candidates: [Point2] = []
        if !polygon.isEmpty {
            let sum = polygon.reduce(Point2.zero, +)
            candidates.append(sum / Double(polygon.count))
        }
        if sketch.fills.indices.contains(ref.region) {
            let triangles = sketch.fills[ref.region]
            var inner: [(point: Point2, area: Double)] = []
            var t = 0
            while t + 2 < triangles.count {
                let a = sketch.plane.local(SIMD3<Double>(triangles[t]))
                let b = sketch.plane.local(SIMD3<Double>(triangles[t + 1]))
                let c = sketch.plane.local(SIMD3<Double>(triangles[t + 2]))
                let ab = b - a
                let ac = c - a
                let cross = ab.x * ac.y - ac.x * ab.y
                let middle = (a + b + c) / 3
                inner.append((middle, abs(cross) / 2))
                t += 3
            }
            inner.sort { $0.area > $1.area }
            for entry in inner.prefix(12) { candidates.append(entry.point) }
        }
        let inside = candidates.first { sketch.region(containing: $0) == ref.region }
        let point = inside ?? candidates.first ?? Point2.zero
        return RegionProbe(sketchID: sketch.id, point: point, index: ref.region, regionCount: sketch.regions.count)
    }

    private func trimFeatureCache() {
        let recorder = featureRecorder
        guard recorder.cache.count > 80 else { return }
        // Älteste Zwischenstände verwerfen (der Nachbau rechnet sie bei Bedarf neu)
        let keep = Set(features.suffix(40).map(\.id))
        recorder.cache = recorder.cache.filter { keep.contains($0.key) }
    }

    /// Undo/Redo: Zwischenstände passen nicht mehr; der Stand nach dem letzten Feature sind die Körper.
    func featuresRestored() {
        featureRecorder.cache = [:]
        featureRecorder.preBlendShape = nil
        featureRecorder.preBlendCacheID = nil
        featureRecorder.preBlendCandidate = nil
        featureRecorder.preview = nil
        featureRecorder.orderedPreview = nil
        featureRecorder.blendPlacement = nil
        featureRecorder.blendMerge = nil
        // Der Stand nach dem letzten Feature darf als Startpunkt dienen; ob davor ein Schritt fehlgeschlagen ist,
        // leitet runFeatures aus den Fehlermarken der Liste ab (Build 41) – der Zwischenspeicher allein kennt es nicht.
        if let last = features.last { featureRecorder.cache[last.id] = bodies }
    }

    /// Stand nach einem Verlaufsschritt für die Zeitleiste. Nach dem Öffnen ist zunächst nur der letzte Stand
    /// im Speicher; ältere werden beim ersten Aufruf aus den gespeicherten Features rekonstruiert und gemerkt.
    func bodies(afterFeatures count: Int) -> [SceneBody]? {
        guard count >= 0, count <= features.count else { return nil }
        if count == 0 { return [] }
        let id = features[count - 1].id
        if let cached = featureRecorder.cache[id] ?? featureRecorder.timelineCache[id] { return cached }
        var replay = features
        // N6 (Build 41): ab dem nächsten gemerkten Zwischenstand davor rechnen (runFeatures sucht ihn rückwärts),
        // nicht jedes Mal ab Schritt 0; Stände nach einem Fehler landen in timelineCache
        guard let run = runFeatures(&replay, from: count, until: count,
                                    sketches: sketches, values: variableValues),
              !replay[count - 1].failed else { return nil }
        return run.bodies
    }
}

// MARK: - Nachbau

extension ModelStore {
    /// Skizzen bzw. Variablen geändert: abhängige Features nachbauen (ein Undo-Schritt). changed = geänderte
    /// Skizzen. false = nichts zu tun (keine neuen Skizzen und kein abhängiges Feature).
    @discardableResult
    func rebuildFeatures(sketches newSketches: [StoredSketch]?, changed ids: Set<UUID>, name: String) -> Bool {
        let values = variableValues
        let list = features
        let affected = list.indices.first { index in
            let feature = list[index]
            guard !feature.isSuppressed else { return false }
            return Self.usesSketch(feature, ids) || Self.formulasChanged(feature, values: values)
        }
        guard let start = affected, PCKShape.kernelAvailable else {
            guard let newSketches else { return false }
            commit(bodies, sketches: newSketches, name: name)
            return true
        }
        replayFeatures(from: start, features: list, sketches: newSketches, name: name)
        return true
    }

    /// Wert(e) eines Features ändern und ab dort nachbauen.
    func updateFeature(_ id: UUID, parameters: [FeatureParameter]) {
        commitPreview()
        guard let index = features.firstIndex(where: { $0.id == id }) else { return }
        var list = features
        list[index].parameters = parameters
        replayFeatures(from: index, features: list, sketches: nil, name: "„\(list[index].name)“ ändern")
    }

    /// Build 42: Werte UND Rundungsoptionen eines Abrunden-Features ändern und ab dort nachbauen. Die Optionen werden
    /// normalisiert (Standard entfernt alle Optionsfelder und die Parameter „setback“/„rhoPercent“). Ungültige
    /// Optionen bzw. Optionen an einer variablen/teilweisen Rundung: Meldung, nichts geändert. Fase: wie
    /// updateFeature(_:parameters:).
    func updateFeature(_ id: UUID, parameters: [FeatureParameter], blendOptions: BlendOptions) {
        guard let current = features.first(where: { $0.id == id }) else { return }
        guard current.kind == .fillet else {
            updateFeature(id, parameters: parameters)
            return
        }
        guard blendOptions.isValid else {
            message = Self.blendOptionsInvalidMessage
            return
        }
        var edited = current
        edited.parameters = parameters
        edited.applyBlendOptions(blendOptions)
        if blendOptions.normalized != nil,
           edited.value("end") != nil || edited.value("startPercent") != nil {
            message = Self.blendOptionsConstantOnlyMessage
            return
        }
        commitPreview()
        guard let index = features.firstIndex(where: { $0.id == id }) else { return }
        var list = features
        list[index].parameters = edited.parameters
        list[index].data = edited.data
        replayFeatures(from: index, features: list, sketches: nil, name: "„\(list[index].name)“ ändern")
    }

    /// Feature unterdrücken bzw. wieder aktivieren (mit Nachbau).
    func setFeatureSuppressed(_ suppressed: Bool, id: UUID) {
        commitPreview()
        guard let index = features.firstIndex(where: { $0.id == id }) else { return }
        var list = features
        list[index].isSuppressed = suppressed
        let verb = suppressed ? "unterdrücken" : "aktivieren"
        replayFeatures(from: index, features: list, sketches: nil, name: "„\(list[index].name)“ \(verb)")
    }

    /// Feature aus dem Verlauf löschen (mit Nachbau).
    func deleteFeature(_ id: UUID) {
        commitPreview()
        guard let index = features.firstIndex(where: { $0.id == id }) else { return }
        var list = features
        let removed = list.remove(at: index)
        replayFeatures(from: index, features: list, sketches: nil, name: "„\(removed.name)“ aus Verlauf löschen")
    }

    /// Alle Features ab start neu rechnen und das Ergebnis als ein Schritt übernehmen.
    func replayFeatures(from start: Int, features input: [Feature], sketches newSketches: [StoredSketch]?, name: String) {
        guard PCKShape.kernelAvailable else {
            if let newSketches { commit(bodies, sketches: newSketches, name: name) }
            message = "Der Nachbau des Verlaufs braucht OpenCASCADE (siehe README)."
            return
        }
        var list = input
        let sketchList = newSketches ?? sketches
        guard let run = runFeatures(&list, from: start, sketches: sketchList, values: variableValues) else {
            if let newSketches { commit(bodies, sketches: newSketches, name: name) }
            message = "Nachbau nicht möglich: ein gespeicherter Zwischenstand fehlt."
            return
        }
        let result = carryingBodyDetails(run.bodies)
        featureRecorder.replacement = list
        commit(result, sketches: newSketches, name: name)
        if let note = run.note { message = note }
    }

    /// Nach dem Nachbau: Name, Farbe, Sichtbarkeit, Ordner … der Körper bleiben, nur die Geometrie ist neu.
    func carryingBodyDetails(_ rebuilt: [SceneBody]) -> [SceneBody] {
        var result = rebuilt
        guard result.count == bodies.count else {
            // Bei geänderter Körperzahl sind Listenindizes keine verlässlichen Identitäten.
            // Metadaten nur übernehmen, wenn die Skizzen-ID auf BEIDEN Seiten eindeutig ist.
            // Mehrere Körper können dieselbe Skizze nutzen: diese bleiben bewusst unverändert.
            var oldCounts: [UUID: Int] = [:]
            var newCounts: [UUID: Int] = [:]
            for body in bodies {
                if let id = body.sketchID { oldCounts[id, default: 0] += 1 }
            }
            for body in result {
                if let id = body.sketchID { newCounts[id, default: 0] += 1 }
            }
            let uniqueOld = Dictionary(uniqueKeysWithValues: bodies.indices.compactMap { index -> (UUID, Int)? in
                guard let id = bodies[index].sketchID, oldCounts[id] == 1, newCounts[id] == 1 else { return nil }
                return (id, index)
            })
            // C5 (Build 41): SceneBody hat keine eigene ID. Zusätzlich zuordnen über (1) dieselbe Form (unverändert
            // durchgereichter Körper, eindeutig), (2) die eindeutige Skizzen-ID wie bisher und (3) einen eindeutigen, selbst vergebenen Namen auf beiden Seiten
            // (STL, Grundkörper, Boolesche Ergebnisse). Standardnamen „Körper N“ zählen nicht: sie folgen der Position.
            var used = Set<Int>()
            var match = [Int?](repeating: nil, count: result.count)
            var oldByShape: [ObjectIdentifier: Int] = [:]
            var shapeCounts: [ObjectIdentifier: Int] = [:]
            for (index, body) in bodies.enumerated() {
                let key = ObjectIdentifier(body.shape)
                shapeCounts[key, default: 0] += 1
                oldByShape[key] = index
            }
            var newShapeCounts: [ObjectIdentifier: Int] = [:]
            for body in result { newShapeCounts[ObjectIdentifier(body.shape), default: 0] += 1 }
            for index in result.indices {
                let key = ObjectIdentifier(result[index].shape)
                if shapeCounts[key] == 1, newShapeCounts[key] == 1, let old = oldByShape[key], !used.contains(old) {
                    match[index] = old
                    used.insert(old)
                }
            }
            for index in result.indices where match[index] == nil {
                if let id = result[index].sketchID, let old = uniqueOld[id], !used.contains(old) {
                    match[index] = old
                    used.insert(old)
                }
            }
            func isDefaultName(_ name: String) -> Bool {
                name.hasPrefix("Körper ") && Int(name.dropFirst("Körper ".count)) != nil
            }
            var oldNames: [String: Int] = [:]
            for body in bodies where !isDefaultName(body.name) { oldNames[body.name, default: 0] += 1 }
            var newNames: [String: Int] = [:]
            for body in result where !isDefaultName(body.name) { newNames[body.name, default: 0] += 1 }
            for index in result.indices where match[index] == nil {
                let name = result[index].name
                guard oldNames[name] == 1, newNames[name] == 1,
                      let old = bodies.indices.first(where: { bodies[$0].name == name }), !used.contains(old) else { continue }
                match[index] = old
                used.insert(old)
            }
            for index in result.indices {
                guard let matched = match[index] else { continue }
                let old = bodies[matched]
                result[index].name = old.name
                result[index].color = old.color
                result[index].isHidden = old.isHidden
                result[index].folder = old.folder
                result[index].material = old.material
                result[index].finish = old.finish
                result[index].threads = old.threads
                result[index].textLabel = old.textLabel
                result[index].standardPart = old.standardPart
                result[index].isNegative = old.isNegative
                result[index].negativeGhostHidden = old.negativeGhostHidden
                result[index].negativeSettings = old.negativeSettings
                // Build 152: Teil einer Baugruppe bleibt es auch nach dem Neuaufbau
                result[index].partID = old.partID
                result[index].partMotion = old.partMotion
            }
            // Blechkörper anhand ihres Rezeptes zuordnen (App/Sheet/SheetModelReplay.swift).
            sheetCarryDetails(&result)
            return result
        }
        for index in result.indices {
            var body = bodies[index]
            body.shape = result[index].shape
            body.sketchID = result[index].sketchID
            body.componentID = result[index].componentID
            body.placement = result[index].placement
            body.sheetMetal = result[index].sheetMetal
            body.standardPart = result[index].standardPart
            // Text nach dem Extrudieren geändert: Textkörper neu benennen (SketchTextEdit.swift)
            body = body.takingTextLabel(from: result[index])
            result[index] = body
        }
        return result
    }

    /// Rechnet list ab start (bzw. ab dem nächsten bekannten Zwischenstand davor) und markiert Fehlschläge.
    /// nil = ein nötiger fester Stand fehlt. until = nur bis vor dieses Feature rechnen (Stand davor).
    /// collect: Zwischenstände dorthin statt in den Speicher (Vorschau einer umgestellten Liste, die noch
    /// verworfen werden kann).
    func runFeatures(_ list: inout [Feature], from start: Int, until end: Int? = nil,
                     sketches sketchList: [StoredSketch], values: [String: Double],
                     collect: ((UUID, [SceneBody]) -> Void)? = nil) -> (bodies: [SceneBody], note: String?)? {
        let recorder = featureRecorder
        var state: [SceneBody] = []
        var begin = 0
        // Nur nachweislich körperzahlstabile Änderungen isolieren. Bei unbekannter Wirkung
        // bleiben alle Folgeschritte gesperrt, bis ein vollständiger Stand sie ersetzt.
        var failure = ReplayFailureState()
        var k = min(start, list.count) - 1
        while k >= 0 {
            let feature = list[k]
            if !feature.failed, let cached = recorder.cache[feature.id] {
                state = cached
                begin = k + 1
                // Build 41 (schwacher Bugfix 1): Fehler vor dem Zwischenstand weiter berücksichtigen. Nach Undo bzw.
                // Öffnen liegt der letzte Stand ohne Fehlerzustand im Speicher; ein neuer Schritt rechnete dann auf
                // dem nicht gerundeten Körper statt gesperrt zu sein.
                failure = Self.failureState(before: begin, in: list)
                break
            }
            if feature.kind == .snapshot, !feature.isSuppressed, feature.data.snapshot?.full == true {
                guard let stored = snapshotBodies(feature) else { return nil }
                state = stored
                begin = k + 1
                break
            }
            k -= 1
        }
        var failures: [String] = []
        var blockedCount = 0
        var fixedStand: String?
        var index = begin
        let stop = min(end ?? list.count, list.count)
        while index < stop {
            if list[index].isSuppressed {
                list[index].failed = false
                list[index].problem = nil
            } else if let blockingFailure = failure.blocking,
                      !Self.canReplay(list[index], after: failure, bodyCount: state.count) {
                list[index].failed = true
                list[index].problem = "Nicht berechnet: vorausgehender Schritt „\(blockingFailure)“ fehlgeschlagen."
                blockedCount += 1
                // Auch ein übersprungener Schritt kann weitere Körper abhängig machen.
                // Deren späterer Stand darf nicht als unabhängig gelten.
                Self.noteFailure(of: list[index], bodyCount: state.count, in: &failure)
            } else {
                do {
                    // Hänger-Marke (HangGuard.swift): bleibt sie nach einem Einfrieren liegen, öffnet das Projekt sicher
                    HangGuard.willRun(list[index], in: folder)
                    state = try applyFeature(&list[index], to: state, sketches: sketchList, values: values)
                    list[index].failed = false
                    list[index].problem = nil
                    if list[index].kind == .snapshot, list[index].data.snapshot?.full == true {
                        failure = ReplayFailureState()
                    }
                    if index > start, fixedStand == nil, list[index].kind == .snapshot {
                        fixedStand = list[index].name
                    }
                } catch {
                    list[index].failed = true
                    list[index].problem = error.localizedDescription
                    failures.append(list[index].name)
                    failure.blocking = failure.blocking ?? list[index].name
                    Self.noteFailure(of: list[index], bodyCount: state.count, in: &failure)
                }
            }
            if let collect {
                collect(list[index].id, state)
            } else if failure.blocking == nil {
                recorder.cache[list[index].id] = state
                recorder.timelineCache.removeValue(forKey: list[index].id)
            } else {
                recorder.cache.removeValue(forKey: list[index].id)
                // N6: gelungene Schritte nach einem Fehler nur für die Zeitleiste merken (Ziehen ohne vollen Nachbau)
                if list[index].failed {
                    recorder.timelineCache.removeValue(forKey: list[index].id)
                } else {
                    recorder.timelineCache[list[index].id] = state
                }
            }
            index += 1
        }
        HangGuard.didRun(in: folder)
        var note: String?
        if !failures.isEmpty {
            let names = failures.prefix(3).map { "„\($0)“" }.joined(separator: ", ")
            let more = failures.count > 3 ? " und \(failures.count - 3) weitere" : ""
            note = "Nachbau: \(names)\(more) fehlgeschlagen; \(blockedCount) weitere aktive Schritte aus Sicherheitsgründen nicht berechnet (rot in der Zeitleiste)."
        } else if blockedCount > 0, let blocking = failure.blocking {
            note = "Nachbau: \(blockedCount) Schritte nicht berechnet, weil „\(blocking)“ fehlgeschlagen ist (rot in der Zeitleiste)."
        } else if let fixedStand {
            note = "Ab „\(fixedStand)“ gilt ein fester Stand (direkte Änderung); davor geänderte Körper werden dort "
                + "nicht weitergeführt."
        }
        return (state, note)
    }

    /// Nicht-ankopierende Schritte mit festen Körperindizes. Ein fehlgeschlagener
    /// solcher Schritt ändert weder den Zustand noch die Indizes der anderen Körper.
    private static func stableBodyReferences(of feature: Feature) -> Set<Int>? {
        switch feature.kind {
        case .fillet, .chamfer:
            guard let body = feature.data.target ?? feature.data.edges?.first?.body,
                  body >= 0, let edges = feature.data.edges, !edges.isEmpty,
                  edges.allSatisfy({ $0.body == body }) else { return nil }
            return [body]
        case .faceExtrude:
            guard let faces = feature.data.faces, !faces.isEmpty,
                  faces.allSatisfy({ $0.body >= 0 }) else { return nil }
            return Set(faces.map(\.body))
        case .shell:
            guard let body = feature.data.target, body >= 0 else { return nil }
            return [body]
        case .move, .rotate, .mirror:
            guard feature.data.copies != true, let bodies = feature.data.bodies,
                  !bodies.isEmpty, bodies.allSatisfy({ $0 >= 0 }) else { return nil }
            return Set(bodies)
        default:
            return nil
        }
    }

    /// Schritte, die nur neue Körper anhängen bzw. genau einen bekannten Zielkörper vereinigen (Build 41, schwacher
    /// Bugfix 2): Extrudieren/Drehen aus Skizze als neuer Körper oder mit Vereinigen in `target`.
    /// Ein Fehler trifft dort nur den Zielkörper und die neuen Körper (alle Nummern ab der bisherigen Anzahl), nicht
    /// das ganze Modell. Der Nachbau rechnet mit dem gespeicherten Abstand bzw. Winkel, liest also keine anderen
    /// Körper. Abziehen und Schnittmenge wirken auf alle Körper: weiter global (nil). Ein fehlgeschlagener Grundkörper
    /// bleibt bewusst global (testFullSnapshotResumesAfterEarlierFailure erwartet die Sperre bis zum festen Stand).
    private static func appendingBodyReferences(of feature: Feature) -> Set<Int>? {
        switch feature.kind {
        case .extrude, .revolve:
            switch ExtrudeMode(rawValue: feature.data.mode ?? "") ?? .newBody {
            case .newBody:
                return []
            case .union:
                guard let target = feature.data.target, target >= 0 else { return nil }
                return [target]
            case .cut, .intersect:
                return nil
            }
        default:
            return nil
        }
    }

    /// Fehlgeschlagenen bzw. gesperrten Schritt in den Fehlerzustand aufnehmen. bodyCount = Körper vor dem Schritt.
    private static func noteFailure(of feature: Feature, bodyCount: Int, in failure: inout ReplayFailureState) {
        if let affected = stableBodyReferences(of: feature) {
            failure.bodies.formUnion(affected)
        } else if let affected = appendingBodyReferences(of: feature) {
            failure.bodies.formUnion(affected)
            failure.from = min(failure.from ?? bodyCount, bodyCount)
        } else {
            failure.global = true
        }
    }

    /// Fehlerzustand aus den Fehlermarken vor `begin` (seit dem letzten vollständigen Stand), wenn der Zwischenstand
    /// ohne gemerkten Zustand im Speicher liegt (Undo, Öffnen, neu aufgezeichneter Schritt). Die Körperzahl vor einem
    /// früheren Schritt ist hier unbekannt: neue Körper gelten dann ab Nummer 0 als unsicher (vorsichtig).
    private static func failureState(before begin: Int, in list: [Feature]) -> ReplayFailureState {
        var failure = ReplayFailureState()
        for feature in list.prefix(begin) where !feature.isSuppressed {
            if feature.failed {
                failure.blocking = failure.blocking ?? feature.name
                noteFailure(of: feature, bodyCount: 0, in: &failure)
            } else if feature.kind == .snapshot, feature.data.snapshot?.full == true {
                failure = ReplayFailureState()
            }
        }
        return failure
    }

    private static func canReplay(_ feature: Feature, after failure: ReplayFailureState, bodyCount: Int) -> Bool {
        if feature.kind == .snapshot, feature.data.snapshot?.full == true { return true }
        guard !failure.global else { return false }
        if feature.kind == .primitive { return true }
        let referenced: Set<Int>
        if let stable = stableBodyReferences(of: feature) {
            referenced = stable
        } else if let appending = appendingBodyReferences(of: feature) {
            // Vereinigen braucht seinen Zielkörper unter der gespeicherten Nummer
            guard appending.allSatisfy({ $0 < bodyCount }) else { return false }
            referenced = appending
        } else {
            return false
        }
        if let from = failure.from, referenced.contains(where: { $0 >= from }) { return false }
        return referenced.isDisjoint(with: failure.bodies)
    }

    /// Ein Feature auf die Körper anwenden (Formeln vorher neu ausrechnen).
    private func applyFeature(_ feature: inout Feature, to state: [SceneBody], sketches list: [StoredSketch],
                              values: [String: Double]) throws -> [SceneBody] {
        try Self.evaluateFormulas(&feature, values: values)
        switch feature.kind {
        case .snapshot: return try replaySnapshot(feature, state)
        case .extrude: return try replayExtrude(feature, state, list)
        case .revolve: return try replayRevolve(feature, state, list)
        case .primitive: return try Self.replayPrimitive(feature, state)
        case .fillet, .chamfer: return try Self.replayBlend(feature, state)
        case .faceExtrude: return try Self.replayFaceExtrude(feature, state)
        case .shell: return try Self.replayShell(feature, state)
        case .boolean: return try Self.replayBoolean(feature, state)
        case .move: return try Self.replayMove(feature, state)
        case .rotate: return try Self.replayRotate(feature, state)
        case .mirror: return try Self.replayMirror(feature, state)
        case .pattern: return try Self.replayPattern(feature, state)
        case .delete: return Self.replayDelete(feature, state)
        case .sheetMetal: return try replaySheetMetal(feature, state)
        }
    }

    private static func evaluateFormulas(_ feature: inout Feature, values: [String: Double]) throws {
        for index in feature.parameters.indices {
            guard let formula = feature.parameters[index].formula else { continue }
            do {
                feature.parameters[index].value = try feature.parameters[index].unit.evaluate(formula, variables: values)
            } catch {
                throw FeatureError("Formel „\(formula)“: \(error.localizedDescription)")
            }
        }
        if feature.kind == .fillet, let factor = feature.data.chordFactor,
           let width = feature.value("chordWidth"),
           let index = feature.parameters.firstIndex(where: { $0.key == "radius" }) {
            guard factor.isFinite, factor > 0, width.isFinite, width > 0 else {
                throw FeatureError("Sehnenbreite muss größer als 0 sein.")
            }
            feature.parameters[index].value = width / factor
            feature.parameters[index].formula = nil
        }
    }

    private static func usesSketch(_ feature: Feature, _ ids: Set<UUID>) -> Bool {
        guard !ids.isEmpty else { return false }
        return (feature.data.regions ?? []).contains { ids.contains($0.sketchID) }
    }

    /// Ergibt eine Formel des Features jetzt einen anderen Wert (oder einen Fehler)?
    private static func formulasChanged(_ feature: Feature, values: [String: Double]) -> Bool {
        for parameter in feature.parameters {
            guard let formula = parameter.formula else { continue }
            guard let value = try? parameter.unit.evaluate(formula, variables: values) else { return true }
            if abs(value - parameter.value) > 1e-9 { return true }
        }
        return false
    }

    // MARK: Skizzenbereiche

    private func resolvedRegions(_ feature: Feature, sketches list: [StoredSketch]) throws -> [ResolvedRegion] {
        var result: [ResolvedRegion] = []
        for probe in feature.data.regions ?? [] {
            let live = list.first { $0.id == probe.sketchID }
            let copy = feature.data.sketchCopies?.first { $0.id == probe.sketchID }
            guard let sketch = live ?? copy else { throw FeatureError("Die Skizze fehlt.") }
            var found = sketch.region(containing: probe.point)
            if found == nil, sketch.regions.count == probe.regionCount, sketch.regions.indices.contains(probe.index) {
                found = probe.index
            }
            guard let index = found else { throw FeatureError("Bereich in „\(sketch.name)“ nicht mehr gefunden.") }
            result.append(ResolvedRegion(region: sketch.regions[index], sketch: sketch))
        }
        guard !result.isEmpty else { throw FeatureError("Kein Skizzenbereich.") }
        return result
    }

    /// Wie filledRegions in ModelStore: innere Konturen ignorieren, in Löchern liegende Bereiche entfallen.
    private static func filledForFeature(_ regions: [SketchRegion]) -> [SketchRegion] {
        var filled: [SketchRegion] = []
        for region in regions {
            filled.append(SketchRegion(outer: region.outer, holes: [], polygon: region.polygon,
                                       area: abs(signedArea(region.polygon))))
        }
        var result: [SketchRegion] = []
        for index in filled.indices {
            let polygon = filled[index].polygon
            guard !polygon.isEmpty else { continue }
            let probe = polygon.reduce(Point2.zero, +) / Double(polygon.count)
            var covered = false
            for other in filled.indices where other != index && filled[other].area > filled[index].area {
                if polygonContains(filled[other].polygon, probe) {
                    covered = true
                    break
                }
            }
            if !covered { result.append(filled[index]) }
        }
        return result
    }

    private func replayExtrude(_ feature: Feature, _ state: [SceneBody], _ list: [StoredSketch]) throws -> [SceneBody] {
        let entries = try resolvedRegions(feature, sketches: list)
        let sketch = entries[0].sketch
        var plane = sketch.plane
        if let onFace = feature.data.onFace { plane.isOnFace = onFace }
        let chosen: [SketchRegion] = entries.filter { $0.sketch.id == sketch.id }.map { $0.region }
        let filled = feature.data.throughHoles == true ? Self.filledForFeature(chosen) : chosen
        let separate = feature.data.separateParts == true
        // Ältere Stände: angrenzende Bereiche wie damals zu einem Profil zusammengefasst
        let regions = separate || feature.data.thin == true ? filled : SketchRegionMerge.merged(filled)
        let mode = ExtrudeMode(rawValue: feature.data.mode ?? "") ?? .newBody
        let direction = ExtrudeDirection(rawValue: feature.data.direction ?? "") ?? .oneSide
        var distance = feature.value("distance") ?? 0
        guard distance != 0 else { throw FeatureError("Abstand 0.") }
        // Wie in der Vorschau (setRegionValue): Abziehen bis an die Rückseite schneidet durchgehend, auch nach
        // „Bearbeiten“ mit genau der Materialstärke (sonst bliebe dort eine Haut)
        if mode == .cut, direction == .oneSide,
           let through = cutThroughDistance(regions, plane: plane, distance: distance, in: state) {
            distance = through
        }
        let second = feature.value("second") ?? 0
        let solid: PCKShape?
        if feature.data.thin == true {
            let side = ThinSide(rawValue: feature.data.thinSide ?? "") ?? .inside
            solid = Self.thinSolid(regions, plane: plane, distance: distance, mode: mode, direction: direction,
                                   second: second, thickness: feature.value("thickness") ?? 2, side: side)
        } else {
            solid = extrudeRegions(regions, plane: plane, distance: distance, mode: mode, direction: direction,
                                   secondDistance: second, taper: feature.value("taper") ?? 0)
        }
        guard let solid else { throw FeatureError("Bereich lässt sich nicht extrudieren.") }
        var result = try Self.combine(solid, into: state, target: feature.data.target, mode: mode, sketch: sketch.id,
                                      separate: separate)
        // Textkörper mit dem aktuellen Inhalt benennen (SketchTextEdit.swift)
        if mode == .newBody, let content = sketch.textContent(of: filled) {
            SceneBody.labelText(&result, from: state.count, content: content)
        }
        return result
    }

    /// Wie thinExtrudeRegions, mit festen Werten statt der Werkzeugeinstellungen.
    private static func thinSolid(_ regions: [SketchRegion], plane: SketchPlane, distance: Double, mode: ExtrudeMode,
                                  direction: ExtrudeDirection, second: Double, thickness: Double,
                                  side: ThinSide) -> PCKShape? {
        guard !regions.isEmpty, distance != 0, thickness > 0 else { return nil }
        let sign = plane.extrusionSign(mode: mode)
        let main = sign * distance
        let from: Double
        let length: Double
        switch direction {
        case .oneSide:
            from = mode == .cut ? -sign * 0.01 : 0
            length = main - from
        case .symmetric:
            from = -main
            length = 2 * main
        case .twoSides:
            let back = abs(second) * (main >= 0 ? -1 : 1)
            from = back
            length = main - back
        }
        guard length != 0 else { return nil }
        let start: SIMD3<Double> = plane.origin + plane.normal * from
        let vector: SIMD3<Double> = plane.normal * length
        var shapes: [PCKShape] = []
        for region in regions {
            guard let shape = PCKShape.thinPrism(profileWires: profileWires(region, plane: plane, offset: from),
                                                 planeOrigin: start, planeNormal: plane.normal, thickness: thickness,
                                                 side: side.kernelValue, direction: vector) else { return nil }
            shapes.append(shape)
        }
        return shapes.count == 1 ? shapes[0] : PCKShape.compound(shapes)
    }

    private func replayRevolve(_ feature: Feature, _ state: [SceneBody], _ list: [StoredSketch]) throws -> [SceneBody] {
        let entries = try resolvedRegions(feature, sketches: list)
        guard let origin = feature.data.origin, let axis = feature.data.axis, simd_length(axis) > 1e-12 else {
            throw FeatureError("Achse fehlt.")
        }
        let degrees = feature.value("angle") ?? 360
        guard degrees != 0 else { throw FeatureError("Winkel 0.") }
        let radians = max(-360, min(360, degrees)) * .pi / 180
        var shapes: [PCKShape] = []
        for entry in entries {
            guard let shape = PCKShape.revolve(profileWires: profileWires(entry.region, plane: entry.sketch.plane),
                                               axisOrigin: origin, axisDirection: simd_normalize(axis),
                                               angle: radians) else {
                throw FeatureError("Drehen nicht möglich (Achse darf das Profil nicht schneiden).")
            }
            shapes.append(shape)
        }
        let combined: PCKShape? = shapes.count == 1 ? shapes.first : PCKShape.compound(shapes)
        guard let solid = combined else { throw FeatureError("Drehen nicht möglich.") }
        let mode = ExtrudeMode(rawValue: feature.data.mode ?? "") ?? .newBody
        return try Self.combine(solid, into: state, target: feature.data.target, mode: mode, sketch: entries[0].sketch.id,
                                separate: feature.data.separateParts == true)
    }

    /// Wie extrusionResult, aber auf einem Zwischenstand.
    /// separate: jeder Teil des Verbunds ein eigener Körper (sonst berührende verschmolzen, ältere Stände).
    private static func combine(_ solid: PCKShape, into state: [SceneBody], target: Int?, mode: ExtrudeMode,
                                sketch: UUID?, separate: Bool) throws -> [SceneBody] {
        switch mode {
        case .newBody:
            var result = state
            let parts: [PCKShape] = separate ? solid.separatedParts() : solid.separatedSolids()
            for part in parts {
                let color = SceneBody.defaultColor
                result.append(SceneBody(shape: part, name: "Körper \(result.count + 1)", color: color, sketchID: sketch))
            }
            return result
        case .union:
            var chosen = state.indices.last
            if let target, state.indices.contains(target) { chosen = target }
            guard let index = chosen else {
                let color = SceneBody.defaultColor
                let body = SceneBody(shape: solid, name: "Körper \(state.count + 1)", color: color, sketchID: sketch)
                return state + [body]
            }
            guard let fused = state[index].shape.fusing(solid) else { throw FeatureError("Vereinigen fehlgeschlagen.") }
            var result = state
            result[index] = result[index].with(fused)
            return result
        case .cut:
            var result: [SceneBody] = []
            for body in state {
                guard let cut = body.shape.cutting(solid) else { throw FeatureError("Abziehen fehlgeschlagen.") }
                result.append(body.with(cut))
            }
            return result
        case .intersect:
            var result: [SceneBody] = []
            var touched = false
            for body in state {
                if let common = body.shape.intersecting(solid), common.volume > 1e-9 {
                    result.append(body.with(common))
                    touched = true
                } else {
                    result.append(body)
                }
            }
            guard touched else { throw FeatureError("Schnittmenge leer – das Profil berührt keinen Körper.") }
            return result
        }
    }

    // MARK: Grundkörper, Kanten, Flächen

    private static func replayPrimitive(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        guard let primitive = feature.data.primitive.flatMap(Primitive.init(rawValue:)) else {
            throw FeatureError("Unbekannter Grundkörper.")
        }
        let base = feature.data.origin ?? SIMD3<Double>(0, 0, 0)
        let x = feature.value("x") ?? 40
        let y = feature.value("y") ?? x
        let z = feature.value("z") ?? x
        guard x > 0, y > 0, z > 0 else { throw FeatureError("Maße müssen größer als 0 sein.") }
        let shape: PCKShape?
        switch primitive {
        case .box:
            shape = PCKShape.box(width: x, depth: y, height: z).translated(by: base)
        case .cylinder:
            shape = PCKShape.cylinder(base: base, axis: [0, 0, 1], radius: x / 2, height: z)
        case .sphere:
            let center: SIMD3<Double> = base + SIMD3<Double>(0, 0, x / 2)
            shape = PCKShape.sphere(center: center, radius: x / 2)
        case .cone:
            shape = PCKShape.cone(base: base, axis: [0, 0, 1], bottomRadius: x / 2, topRadius: 0, height: z)
        case .torus:
            let center: SIMD3<Double> = base + SIMD3<Double>(0, 0, z / 2)
            shape = z < x ? PCKShape.torus(center: center, axis: [0, 0, 1], majorRadius: x / 2, minorRadius: z / 2) : nil
        }
        guard let shape else { throw FeatureError("Maße ungültig.") }
        let color = SceneBody.defaultColor
        let body = SceneBody(shape: shape, name: "\(primitive.rawValue) \(state.count + 1)", color: color)
        return state + [body]
    }

    private static func replayBlend(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        guard let signatures = feature.data.edges, let first = signatures.first else { throw FeatureError("Keine Kanten.") }
        var body = first.body
        if let target = feature.data.target { body = target }
        guard state.indices.contains(body) else { throw FeatureError("Körper fehlt.") }
        let shape = state[body].shape
        let numbers = try matchEdges(signatures, in: shape).map { NSNumber(value: $0) }
        let result: PCKShape?
        // Build 42: Rundungsoptionen (nil = Standard → bitgleich wie bisher)
        let options = feature.kind == .fillet ? feature.blendOptions.normalized : nil
        if let options {
            guard options.isValid else { throw FeatureError(Self.blendOptionsInvalidMessage) }
            guard feature.value("end") == nil, feature.value("startPercent") == nil else {
                throw FeatureError(Self.blendOptionsConstantOnlyMessage)
            }
            guard PCKShape.supports(blendOptions: options.kernel) else {
                throw FeatureError(Self.blendOptionsUnsupportedMessage)
            }
        }
        if feature.kind == .fillet {
            let radius = feature.value("radius") ?? 0
            guard radius > 0 else { throw FeatureError("Radius muss größer als 0 sein.") }
            if let keys = feature.data.edgeRadiusKeys {
                guard keys.count == numbers.count else { throw FeatureError("Kantenradien passen nicht zur Kantenauswahl.") }
                let radii = try keys.map { key -> Double in
                    guard let value = feature.value(key), value.isFinite, value > 0 else {
                        throw FeatureError("Kantenradius fehlt oder ist ungültig.")
                    }
                    return value
                }
                result = IsolatedBlend.run(shape: shape, edges: numbers, mode: 5,
                                           value: radius, radii: radii, options: options)
            } else if let start = feature.value("startPercent"), let stop = feature.value("stopPercent") {
                guard numbers.count == 1, start >= 0, stop <= 100, stop - start >= 5 else {
                    throw FeatureError("Teilabrundung: eine Kante und mindestens 5 % Abschnitt nötig.")
                }
                result = IsolatedBlend.run(shape: shape, edges: numbers, mode: 2, value: radius,
                                           start: start / 100, stop: stop / 100)
            } else if let end = feature.value("end") {
                result = IsolatedBlend.run(shape: shape, edges: numbers, mode: 3, value: radius,
                                           second: max(0.01, end))
            } else {
                result = IsolatedBlend.run(shape: shape, edges: numbers, mode: 0, value: radius, options: options)
            }
        } else {
            let distance = feature.value("distance") ?? 0
            guard distance > 0 else { throw FeatureError("Fase muss größer als 0 sein.") }
            if let second = feature.value("second") {
                result = IsolatedBlend.run(shape: shape, edges: numbers, mode: 4, value: distance,
                                           second: max(0.01, second))
            } else {
                result = IsolatedBlend.run(shape: shape, edges: numbers, mode: 1, value: distance)
            }
        }
        guard let result else {
            // Build 42: „Abrunden (Setback) an diesen Kanten nicht möglich.“ – sagt, welche Option scheiterte
            let label = options.map { " (\($0.shortLabel))" } ?? ""
            throw FeatureError("\(feature.name)\(label) an diesen Kanten nicht möglich.")
        }
        var bodies = state
        bodies[body] = bodies[body].with(result)
        return bodies
    }

    private static func replayFaceExtrude(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        guard let signatures = feature.data.faces, !signatures.isEmpty else { throw FeatureError("Keine Flächen.") }
        let distance = feature.value("distance") ?? 0
        guard distance != 0 else { throw FeatureError("Abstand 0.") }
        var result = state
        var order: [Int] = []
        for signature in signatures where !order.contains(signature.body) { order.append(signature.body) }
        for body in order {
            guard state.indices.contains(body) else { throw FeatureError("Körper fehlt.") }
            let group = signatures.filter { $0.body == body }
            let numbers = try matchFaces(group, in: state[body].shape).map { NSNumber(value: $0) }
            // An einer Kopie auf großem Stapel mit Zeitlimit (FaceExtrudeJobs.swift): rot statt Absturz bzw. Hänger
            let outcome = FaceExtrudeKernel.extrudeGuarded(state[body].shape, faces: numbers, distance: distance)
            guard let shape = outcome.shape else {
                throw FeatureError(outcome.timedOut ? "Fläche ziehen zu aufwendig (Zeitlimit) – übersprungen."
                                   : "Fläche ziehen nicht möglich.")
            }
            result[body] = result[body].with(shape)
        }
        return result
    }

    private static func replayShell(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        guard let body = feature.data.target, state.indices.contains(body) else { throw FeatureError("Körper fehlt.") }
        let thickness = feature.value("thickness") ?? 0
        guard thickness > 0 else { throw FeatureError("Wandstärke muss größer als 0 sein.") }
        var numbers: [NSNumber] = []
        if feature.data.closed != true, let signatures = feature.data.faces, !signatures.isEmpty {
            numbers = try matchFaces(signatures, in: state[body].shape).map { NSNumber(value: $0) }
        }
        guard let shape = state[body].shape.shelling(removingFaces: numbers, thickness: thickness) else {
            throw FeatureError("Schale mit \(thickness.formatted()) mm nicht möglich.")
        }
        var result = state
        result[body] = result[body].with(shape)
        return result
    }

    // MARK: Kombinieren, Bewegen, Löschen

    private static func replayBoolean(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        guard let kind = feature.data.mode.flatMap(BooleanKind.init(rawValue:)), let target = feature.data.target,
              state.indices.contains(target) else { throw FeatureError("Zielkörper fehlt.") }
        let tools = (feature.data.tools ?? []).filter { state.indices.contains($0) && $0 != target }
        guard !tools.isEmpty else { throw FeatureError("Werkzeugkörper fehlen.") }
        var shape = state[target].shape
        let clearance = feature.value("clearance") ?? 0
        for tool in tools {
            guard let other = booleanTool(state[tool].shape, kind: kind, clearance: clearance) else {
                throw FeatureError(clearanceFailure(clearance))
            }
            let combined: PCKShape?
            switch kind {
            case .union: combined = shape.fusing(other)
            case .subtract: combined = shape.cutting(other)
            case .intersect: combined = shape.intersecting(other)
            }
            guard let combined else { throw FeatureError("\(kind.rawValue) fehlgeschlagen.") }
            shape = combined
        }
        var result = state
        result[target] = result[target].with(shape)
        // Build 141: getrennte Stücke als eigene Körper (wie applyBoolean)
        if kind != .union { result = splittingDisconnected(result, at: target) }
        if feature.data.keepTools != true {
            for tool in tools.sorted(by: >) where result.indices.contains(tool) {
                result.remove(at: tool)
            }
        }
        return result
    }

    private static func replayMove(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        let offset = SIMD3<Double>(feature.value("x") ?? 0, feature.value("y") ?? 0, feature.value("z") ?? 0)
        let copies = feature.data.copies == true
        let count = copies ? clampedCount(feature.value("count") ?? 1, min: 1, max: 200) : 1
        let step: SIMD3<Double> = feature.data.divides == true ? offset / Double(count) : offset
        var result = state
        for index in feature.data.bodies ?? [] where state.indices.contains(index) {
            for k in 1...count {
                let shift: SIMD3<Double> = step * Double(k)
                guard let moved = state[index].shape.translated(by: shift) else { throw FeatureError("Verschieben nicht möglich.") }
                let motion = simd_double4x4.translation(shift)
                if copies {
                    var copy = state[index].with(moved, moving: motion)
                    copy.name += count > 1 ? " (Kopie \(k))" : " (Kopie)"
                    result.append(copy)
                } else {
                    result[index] = result[index].with(moved, moving: motion)
                }
            }
        }
        return result
    }

    private static func replayRotate(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        guard let axis = feature.data.axis, simd_length(axis) > 1e-12 else { throw FeatureError("Achse fehlt.") }
        let radians = (feature.value("angle") ?? 0) * .pi / 180
        let points = feature.data.points ?? []
        let copies = feature.data.copies == true
        var result = state
        for (n, index) in (feature.data.bodies ?? []).enumerated() where state.indices.contains(index) {
            let center = points.indices.contains(n) ? points[n] : (points.last ?? SIMD3<Double>(0, 0, 0))
            guard let rotated = state[index].shape.rotated(origin: center, axis: axis, angle: radians) else {
                throw FeatureError("Drehen nicht möglich.")
            }
            let motion = simd_double4x4.rotation(origin: center, axis: axis, angle: radians)
            if copies {
                var copy = state[index].with(rotated, moving: motion)
                copy.name += " (Kopie)"
                result.append(copy)
            } else {
                result[index] = result[index].with(rotated, moving: motion)
            }
        }
        return result
    }

    private static func replayMirror(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        guard let normal = feature.data.axis, simd_length(normal) > 1e-12 else { throw FeatureError("Ebene fehlt.") }
        let points = feature.data.points ?? []
        let keep = feature.data.copies == true
        var result = state
        for (n, index) in (feature.data.bodies ?? []).enumerated() where state.indices.contains(index) {
            let origin = points.indices.contains(n) ? points[n] : (points.last ?? SIMD3<Double>(0, 0, 0))
            guard let mirrored = state[index].shape.mirrored(planeOrigin: origin, normal: normal) else {
                throw FeatureError("Spiegeln nicht möglich.")
            }
            if keep {
                var copy = state[index].with(mirrored).unlinked()
                copy.name += " (gespiegelt)"
                result.append(copy)
            } else {
                result[index] = result[index].with(mirrored).unlinked()
            }
        }
        return result
    }

    private static func replayPattern(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        let indices = (feature.data.bodies ?? []).filter { state.indices.contains($0) }
        // Erst klemmen, dann wandeln; 0 bzw. negative Werte werden zu 1 und scheitern unten an „mindestens 2“
        let count = clampedCount(feature.value("count") ?? 1, min: 1, max: 10_000)
        var result = state
        if feature.data.mode == "kreis" {
            guard count >= 2, count <= 1000, let origin = feature.data.origin, let rawAxis = feature.data.axis,
                  simd_length(rawAxis) > 1e-12 else { throw FeatureError("Anzahl mindestens 2.") }
            let axis = simd_normalize(rawAxis)
            let degrees = feature.value("angle") ?? 360
            let full = abs(abs(degrees) - 360) < 1e-6
            let divisions = Double(full ? count : count - 1)
            let step = degrees / divisions * .pi / 180
            for index in indices {
                for k in 1..<count {
                    let angle = step * Double(k)
                    guard let copy = state[index].shape.rotated(origin: origin, axis: axis, angle: angle) else {
                        throw FeatureError("Muster nicht möglich.")
                    }
                    let motion = simd_double4x4.rotation(origin: origin, axis: axis, angle: angle)
                    var body = state[index].with(copy, moving: motion)
                    body.name += " (\(k + 1))"
                    result.append(body)
                }
            }
            return result
        }
        let rows = clampedCount(feature.value("count2") ?? 1, min: 1, max: 10_000)
        // count und rows ≤ 10 000: das Produkt (≤ 10⁸) läuft nicht über
        guard count >= 1, count * rows >= 2, count * rows <= 10000, let rawAxis = feature.data.axis,
              simd_length(rawAxis) > 1e-12 else { throw FeatureError("Anzahl mindestens 2.") }
        let d = simd_normalize(rawAxis)
        let rawSecond = feature.data.axis2 ?? SIMD3<Double>(0, 1, 0)
        let d2: SIMD3<Double> = rows > 1 && simd_length(rawSecond) > 1e-12 ? simd_normalize(rawSecond) : SIMD3<Double>(0, 0, 0)
        let spacing = feature.value("spacing") ?? 0
        let spacing2 = feature.value("spacing2") ?? 0
        for index in indices {
            var number = 1
            for row in 0..<rows {
                for k in 0..<count where row > 0 || k > 0 {
                    let along: SIMD3<Double> = d * (spacing * Double(k))
                    let across: SIMD3<Double> = d2 * (spacing2 * Double(row))
                    let offset = along + across
                    guard let copy = state[index].shape.translated(by: offset) else { throw FeatureError("Muster nicht möglich.") }
                    number += 1
                    var body = state[index].with(copy, moving: .translation(offset))
                    body.name += " (\(number))"
                    result.append(body)
                }
            }
        }
        return result
    }

    private static func replayDelete(_ feature: Feature, _ state: [SceneBody]) -> [SceneBody] {
        var result = state
        for index in (feature.data.bodies ?? []).sorted(by: >) where result.indices.contains(index) {
            result.remove(at: index)
        }
        return result
    }

    // MARK: Feste Stände

    private func replaySnapshot(_ feature: Feature, _ state: [SceneBody]) throws -> [SceneBody] {
        guard let info = feature.data.snapshot, let stored = snapshotBodies(feature) else {
            throw FeatureError("Gespeicherter Stand fehlt.")
        }
        if info.full { return stored }
        var result = state
        for (k, index) in info.changed.enumerated() where k < stored.count {
            if result.indices.contains(index) {
                result[index] = stored[k]
            } else {
                result.append(stored[k])
            }
        }
        if stored.count > info.changed.count {
            result += stored[info.changed.count...]
        }
        return result
    }

    /// Körper eines festen Stands (im Speicher oder aus features/<id>.step); nil, wenn die Datei fehlt.
    func snapshotBodies(_ feature: Feature) -> [SceneBody]? {
        if let stored = featureRecorder.snapshots[feature.id] { return stored }
        guard let info = feature.data.snapshot else { return nil }
        if info.metas.isEmpty { return [] }
        guard PCKShape.stepAvailable, let url = snapshotURL(feature.id) else { return nil }
        let path = url.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path), let shapes = PCKShape.readSTEPBodies(path: path),
              shapes.count == info.metas.count else { return nil }
        var restored: [SceneBody] = []
        for (index, shape) in shapes.enumerated() {
            restored.append(Self.snapshotBody(shape, meta: info.metas[index], number: index))
        }
        featureRecorder.snapshots[feature.id] = restored
        return restored
    }

    private static func snapshotMeta(_ body: SceneBody) -> SnapshotBodyMeta {
        SnapshotBodyMeta(name: body.name, color: [body.color.x, body.color.y, body.color.z], isHidden: body.isHidden,
                         sketchID: body.sketchID, folder: body.folder, componentID: body.componentID,
                         placement: body.componentID == nil && body.effectiveStandardPart == nil ? nil : body.placementValues,
                         material: body.material, threads: body.threads, finish: body.finish, textLabel: body.textLabel,
                         sheetMetal: body.sheetMetal, standardPart: body.standardPart,
                         negative: body.isNegative ? true : nil,
                         negativeGhostHidden: body.negativeGhostHidden ? true : nil,
                         negativeSettings: body.isNegative ? body.negativeSettings : nil, partID: body.partID,
                         partMotion: body.partID == nil ? nil : body.partMotion.flatValues, form: body.form)
    }

    private static func snapshotBody(_ shape: PCKShape, meta: SnapshotBodyMeta, number: Int) -> SceneBody {
        guard meta.color.count == 3 else {
            let color = SceneBody.defaultColor
            return SceneBody(shape: shape, name: meta.name, color: color)
        }
        let color = SIMD3<Float>(meta.color[0], meta.color[1], meta.color[2])
        var body = SceneBody(shape: shape, name: meta.name, color: color, isHidden: meta.isHidden,
                             sketchID: meta.sketchID, folder: meta.folder)
        body.material = meta.material
        body.threads = meta.threads
        body.finish = meta.finish
        body.textLabel = meta.textLabel
        body.sheetMetal = meta.sheetMetal
        body.standardPart = meta.standardPart
        body.isNegative = meta.negative ?? false
        body.negativeGhostHidden = meta.negativeGhostHidden ?? false
        body.negativeSettings = meta.negativeSettings
        body.partID = meta.partID
        if let motion = simd_double4x4(flatValues: meta.partMotion) { body.partMotion = motion }
        body.form = meta.form
        return body.restoringComponent(meta.componentID, placement: meta.placement)
    }

    // MARK: Kanten und Flächen wiederfinden

    static func edgeSignature(_ shape: PCKShape, edge: Int, body: Int) -> EdgeSignature? {
        guard let values = shape.handle(ofEdge: edge)?.map(\.doubleValue), values.count == 6 else { return nil }
        let midpoint = SIMD3<Double>(values[0], values[1], values[2])
        let direction = SIMD3<Double>(values[3], values[4], values[5])
        return EdgeSignature(body: body, midpoint: midpoint, direction: direction, length: shape.length(ofEdge: edge))
    }

    /// Nächstgelegene Kante gleicher Ausrichtung (Richtung ins Material) je Signatur.
    static func matchEdges(_ signatures: [EdgeSignature], in shape: PCKShape) throws -> [Int] {
        let mesh = Mesh(shape.triangulate(deflection: 0.05), body: 0)
        var numbers: [Int] = []
        for ref in mesh.edgeRefs where ref.edge > 0 && !numbers.contains(ref.edge) {
            numbers.append(ref.edge)
        }
        var candidates: [EdgeSignature] = []
        var candidateNumbers: [Int] = []
        for number in numbers {
            if let signature = edgeSignature(shape, edge: number, body: 0) {
                candidates.append(signature)
                candidateNumbers.append(number)
            }
        }
        var chosen: [Int] = []
        for signature in signatures {
            var best: (edge: Int, score: Double)?
            for (k, candidate) in candidates.enumerated() where !chosen.contains(candidateNumbers[k]) {
                guard simd_dot(candidate.direction, signature.direction) > 0.8 else { continue }
                let distance = simd_distance(candidate.midpoint, signature.midpoint)
                let score = distance + 0.5 * abs(candidate.length - signature.length)
                if score < (best?.score ?? .infinity) { best = (candidateNumbers[k], score) }
            }
            guard let best else { throw FeatureError("Kante nicht mehr gefunden.") }
            chosen.append(best.edge)
        }
        return chosen
    }

    /// Je Flächennummer: Mitte, mittlere Normale und Größe (aus dem Anzeigenetz).
    private static func faceTable(_ shape: PCKShape) -> [Int: FaceStats] {
        let mesh = Mesh(shape.triangulate(deflection: 0.05), body: 0)
        var sums: [Int: FaceStats] = [:]
        for t in 0..<mesh.triangleCount where t < mesh.triangleFaces.count {
            let face = mesh.triangleFaces[t].face
            let ia = Int(mesh.indices[t * 3])
            let ib = Int(mesh.indices[t * 3 + 1])
            let ic = Int(mesh.indices[t * 3 + 2])
            let a = SIMD3<Double>(mesh.vertices[ia].position)
            let b = SIMD3<Double>(mesh.vertices[ib].position)
            let c = SIMD3<Double>(mesh.vertices[ic].position)
            let weight = simd_length(simd_cross(b - a, c - a)) / 2
            let middle: SIMD3<Double> = (a + b + c) / 3
            let na = SIMD3<Double>(mesh.vertices[ia].normal)
            let nb = SIMD3<Double>(mesh.vertices[ib].normal)
            let nc = SIMD3<Double>(mesh.vertices[ic].normal)
            let normal: SIMD3<Double> = (na + nb + nc) / 3
            var entry = sums[face] ?? FaceStats(center: SIMD3<Double>(0, 0, 0), normal: SIMD3<Double>(0, 0, 0), area: 0)
            entry.center += middle * weight
            entry.normal += normal * weight
            entry.area += weight
            sums[face] = entry
        }
        var result: [Int: FaceStats] = [:]
        for (face, entry) in sums where entry.area > 1e-12 {
            let center = entry.center / entry.area
            let average = entry.normal / entry.area
            // Rundum gekrümmte Flächen (Zylindermantel) haben keine Hauptrichtung
            let normal = simd_length(average) > 0.3 ? simd_normalize(average) : SIMD3<Double>(0, 0, 0)
            result[face] = FaceStats(center: center, normal: normal, area: entry.area)
        }
        return result
    }

    private static func sameFacing(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool {
        if simd_length(b) < 0.5 { return simd_length(a) < 0.5 }
        return simd_dot(a, b) > 0.9
    }

    /// Nächstgelegene Fläche gleicher Ausrichtung je Signatur.
    private static func matchFaces(_ signatures: [FaceSignature], in shape: PCKShape) throws -> [Int] {
        let table = faceTable(shape)
        var chosen: [Int] = []
        for signature in signatures {
            var best: (face: Int, score: Double)?
            for (face, stats) in table where !chosen.contains(face) && sameFacing(stats.normal, signature.normal) {
                let distance = simd_distance(stats.center, signature.center)
                let size = abs(stats.area.squareRoot() - signature.area.squareRoot())
                let score = distance + 0.5 * size
                if score < (best?.score ?? .infinity) { best = (face, score) }
            }
            guard let best else { throw FeatureError("Fläche nicht mehr gefunden.") }
            chosen.append(best.face)
        }
        return chosen
    }
}

// MARK: - Speichern

extension ModelStore {
    private var featuresURL: URL? { folder?.appending(path: "features.json") }

    private func snapshotURL(_ id: UUID) -> URL? {
        folder?.appending(path: "features").appending(path: "\(id.uuidString).step")
    }

    private func preBlendURL(_ id: UUID) -> URL? {
        folder?.appending(path: "features").appending(path: "preblend-\(id.uuidString).step")
    }

    /// Nach dem Laden der Körper: features.json lesen. Alte Projekte (bzw. von älteren Versionen geänderte)
    /// beginnen mit einem festen Stand der geladenen Körper.
    func loadFeatures() {
        // Ohne STEP gibt es keine gespeicherten Körper; features.json bleibt dann unangetastet
        guard PCKShape.stepAvailable else { return }
        let recorder = featureRecorder
        var list: [Feature] = []
        var preBlendCache: PreBlendCache?
        var stale = true
        if let url = featuresURL, FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            if let data = try? Data(contentsOf: url),
               let file = try? JSONDecoder().decode(FeatureFile.self, from: data) {
                list = file.features
                stale = file.bodyCount != bodies.count || modelIsNewer(than: url)
                preBlendCache = file.preBlendCache
            } else {
                // Build 41 (N1/C3): defekte features.json nicht still durch einen neuen Verlauf ersetzen
                markLoadFailure("features.json ist nicht lesbar", file: url)
            }
        }
        if stale, !bodies.isEmpty {
            var feature = Feature(name: list.isEmpty ? "Ausgangsstand" : "Stand beim Öffnen", kind: .snapshot)
            feature.data.snapshot = SnapshotInfo(full: true, metas: bodies.map { Self.snapshotMeta($0) })
            recorder.snapshots[feature.id] = bodies
            list.append(feature)
        } else if stale {
            list = []
        }
        features = list
        recorder.cache = [:]
        recorder.preBlendShape = nil
        recorder.preBlendCacheID = nil
        if !stale, let info = preBlendCache, let last = list.last,
           last.kind == .fillet, !last.failed, !last.isSuppressed,
           last.id == info.featureID, bodies.indices.contains(info.body),
           // STEP exportiert B-Splines approximiert; Projekt 8 weicht beim erneuten Lesen um ca. 0,06 mm³ ab.
           abs(bodies[info.body].shape.volume - info.finalVolume) <= max(0.1, abs(info.finalVolume) * 1e-4),
           let url = preBlendURL(info.id),
           let shape = PCKShape.readSTEP(path: url.path(percentEncoded: false))?.first,
           shape.isClosedSolid, shape.isBRepValid {
            recorder.preBlendShape = (info.featureID, info.body, shape)
            recorder.preBlendCacheID = info.id
        }
        if let last = list.last { recorder.cache[last.id] = bodies }
        // Nach einem Ladefehler nichts löschen: die festen Stände gehören zum (nicht geladenen) gespeicherten Verlauf
        if !loadFailed { removeUnusedSnapshotFiles() }
    }

    /// model.step wurde nach features.json geschrieben (z. B. von einer älteren Version ohne Verlauf).
    private func modelIsNewer(than featuresFile: URL) -> Bool {
        guard let model = folder?.appending(path: "model.step") else { return false }
        let manager = FileManager.default
        guard let modelDate = (try? manager.attributesOfItem(atPath: model.path(percentEncoded: false)))?[.modificationDate] as? Date,
              let featuresDate = (try? manager.attributesOfItem(atPath: featuresFile.path(percentEncoded: false)))?[.modificationDate] as? Date
        else { return false }
        return modelDate.timeIntervalSince(featuresDate) > 2
    }

    /// Beim Öffnen: STEP-Dateien fester Stände entfernen, die kein Feature mehr braucht.
    func removeUnusedSnapshotFiles() {
        guard let directory = folder?.appending(path: "features") else { return }
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        var used = Set(features.map { $0.id.uuidString })
        if let id = featureRecorder.preBlendCacheID { used.insert("preblend-\(id.uuidString)") }
        for file in files where file.pathExtension == "step" {
            if !used.contains(file.deletingPathExtension().lastPathComponent) {
                try? manager.removeItem(at: file)
            }
        }
    }

    /// Nur features.json bzw. neue feste Stände schreiben (z. B. Umbenennen in der Zeitleiste). Fehler als Meldung;
    /// nach einem Ladefehler wird nichts überschrieben (Build 41).
    func saveFeatures() {
        guard !loadFailed else {
            message = Self.loadFailedSaveMessage
            return
        }
        // C4/N3: geschlossenes, neu geöffnetes oder gelöschtes Projekt nicht anfassen
        guard canWriteProject else { return }
        do {
            try writeFeatures()
        } catch {
            message = "Verlauf konnte nicht gespeichert werden: \(error.localizedDescription)"
        }
    }

    /// Mit save(): features.json (atomar) und noch nicht geschriebene feste Stände (features/<id>.step).
    /// Wirft, wenn ein fester Stand oder features.json nicht geschrieben werden konnte (Build 41, schwacher Bugfix 6).
    func writeFeatures() throws {
        guard PCKShape.stepAvailable, let url = featuresURL else { return }
        if let directory = folder?.appending(path: "features") {
            let manager = FileManager.default
            for feature in features where feature.kind == .snapshot {
                guard let stored = featureRecorder.snapshots[feature.id], !stored.isEmpty,
                      let file = snapshotURL(feature.id) else { continue }
                let path = file.path(percentEncoded: false)
                guard !manager.fileExists(atPath: path) else { continue }
                try manager.createDirectory(at: directory, withIntermediateDirectories: true)
                guard PCKShape.writeSTEP(stored.map(\.shape), path: path) else {
                    // Halb geschriebene Datei entfernen, sonst gälte sie beim nächsten Speichern als vorhanden
                    try? manager.removeItem(at: file)
                    throw CocoaError(.fileWriteUnknown)
                }
            }
        }
        var preBlendCache: PreBlendCache?
        if let last = features.last, last.kind == .fillet, !last.failed, !last.isSuppressed,
           let body = last.data.target ?? last.data.edges?.first?.body,
           bodies.indices.contains(body) {
            let cached = featureRecorder.preBlendShape
            var shape: PCKShape?
            if cached?.featureID == last.id, cached?.body == body { shape = cached?.shape }
            if shape == nil, features.count > 1,
               let prior = featureRecorder.cache[features[features.count - 2].id], prior.indices.contains(body) {
                shape = prior[body].shape
            }
            if let shape {
                let id = featureRecorder.preBlendCacheID ?? UUID()
                if let path = preBlendURL(id)?.path(percentEncoded: false) {
                    let exists = FileManager.default.fileExists(atPath: path)
                    if !exists, let directory = preBlendURL(id)?.deletingLastPathComponent() {
                        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    }
                    if exists || PCKShape.writeSTEP([shape], path: path) {
                        preBlendCache = PreBlendCache(id: id, featureID: last.id, body: body,
                                                      finalVolume: bodies[body].shape.volume)
                        featureRecorder.preBlendShape = (last.id, body, shape)
                        featureRecorder.preBlendCacheID = id
                    }
                }
            }
        }
        let file = FeatureFile(features: features, bodyCount: bodies.count, preBlendCache: preBlendCache)
        let data = try JSONEncoder().encode(file)
        try data.write(to: url, options: .atomic)
    }
}

// MARK: - Formeln in Skizzenmaßen

extension ModelStore {
    /// Gespeicherter Wert eines Formelmaßes: Längen in der Projekteinheit („10“ im Zollprojekt = 10 in, „10 mm“
    /// bleibt 10 mm), Winkel wie an der Ecke gezeigt und – wie SketchController.storedValue – gespiegelt, wenn die
    /// Einschränkung mit den Linienrichtungen rechnet (180° − gezeigt). nil bei Fehler oder Wert ≤ 0.
    static func formulaDimensionValue(_ formula: String, for variant: SketchConstraint.Variant, entities: [SketchEntity],
                               values: [String: Double]) -> Double? {
        if case .angle(let a, let b, _) = variant {
            guard let shown = try? Formula.evaluate(formula, variables: values), shown > 0 else { return nil }
            return angleIsFlipped(a, b, entities: entities) ? 180 - shown : shown
        }
        guard let value = try? Formula.evaluateLength(formula, variables: values), value > 0 else { return nil }
        return value
    }

    /// Wie cornerAngle in Sketch.swift: Treffen sich die Linien mit gegenläufigen Richtungen an der Ecke, ist der
    /// gezeigte Winkel 180° minus dem gespeicherten.
    private static func angleIsFlipped(_ a: SketchCurveRef, _ b: SketchCurveRef, entities: [SketchEntity]) -> Bool {
        guard case .line(let p1, let p2) = ConstraintSolver.curve(a, entities),
              case .line(let q1, let q2) = ConstraintSolver.curve(b, entities),
              simd_distance(p1, p2) > 1e-9, simd_distance(q1, q2) > 1e-9 else { return false }
        let firstEnds: [(Point2, Double)] = [(p1, 1), (p2, -1)]
        let secondEnds: [(Point2, Double)] = [(q1, 1), (q2, -1)]
        for (vertex, s1) in firstEnds {
            for (other, s2) in secondEnds where simd_distance(vertex, other) < 1e-6 {
                return s1 * s2 < 0
            }
        }
        return false
    }
}
