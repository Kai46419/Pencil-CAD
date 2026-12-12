import SwiftUI
import simd

// Build 144 (Kai): Anleitung zum Werkzeug. Im aufgeklappten Menü steht oben das Werkzeug unter dem Stift; der Knopf
// „Anleitung“ daneben öffnet rechts eine Spalte mit einer kurzen Animation in Schleife (ca. 4 s) und den drei
// Schritten – der gerade gezeigte ist hervorgehoben. Gezeichnet statt Video: bleibt scharf, folgt Hell/Dunkel und
// kostet keinen Speicher. Zuerst für KONSTR. (alle Ebenen, Achsen, Punkt) und die meistgenutzten Werkzeuge
// Extrudieren, Abrunden, Fasen, Verschieben.

enum GuideScene: Equatable {
    case offsetPlane, midPlane, threePoints, normalToEdge, edgeAngle, parallelThroughPoint, onCurve
    case axisPick, axisTwoPoints, axisTwoPlanes, axisCylinder, axisNormalAtPoint, axisNormalToFace, point
    case extrude, fillet, chamfer, move
    // Build 146: weitere Modell-Werkzeuge
    case revolve, sweep, loft, shell, patternRect, patternCircular, mirror, measure, section, hole, thread
    case split, combine, scale, copy, draft, offsetFace, delete, insert, view, generic
    // Skizze (2D, von oben)
    case sketchLine, sketchRect, sketchCircle, sketchArc, sketchPolygon, sketchSlot, sketchSpline, sketchTrim
    case sketchOffset, sketchConstraint, sketchDimension, sketchImage
    /// Build 148: eigene Szene je Werkzeug (ToolGuideNamed.swift, ToolGuideSketch.swift); „s.…“ = Skizze von oben
    case named(String)
}

struct ToolGuide {
    let scene: GuideScene
    let steps: [String]
}

enum ToolGuides {
    /// Jedes Werkzeug bekommt eine Anleitung: eigene Szene, sonst nach Stichwort, sonst eine allgemeine.
    static func guide(for item: TopMenuItem) -> ToolGuide {
        if let exact = exactGuide(item) { return exact }
        // Build 148 (Kai): jedes Werkzeug mit eigener Animation – erst danach die Stichwort-Regeln
        if let named = namedGuide(item) { return named }
        let key = (item.id + " " + item.title).lowercased()
        func has(_ words: String...) -> Bool { words.contains { key.contains($0) } }
        let sketch = item.id.hasPrefix("sketch.") || item.id.hasPrefix("item.") || item.id.hasPrefix("arc.")
            || item.id.hasPrefix("circle.") || item.id.hasPrefix("polygon.") || item.id.hasPrefix("slot.")
        if sketch || ConstraintKind.allCases.contains(where: { key.contains($0.rawValue.lowercased()) }) || item.id == "dim" {
            if has("rechteck") { return g(.sketchRect, "Ersten Eckpunkt antippen", "Zur zweiten Ecke ziehen – Maße erscheinen", "Loslassen oder Maß eintippen") }
            if has("langloch", "slot") { return g(.sketchSlot, "Mitte des ersten Bogens antippen", "Länge ziehen, dann Breite", "Fertig – geschlossener Bereich") }
            if has("polygon") { return g(.sketchPolygon, "Mittelpunkt antippen", "Radius und Drehung ziehen, Eckenzahl wählen", "Fertig") }
            if has("bogen", "arc") { return g(.sketchArc, "Startpunkt antippen", "Endpunkt antippen", "Wölbung ziehen") }
            if has("kreis", "circle") { return g(.sketchCircle, "Mittelpunkt antippen", "Radius ziehen oder eintippen", "Fertig") }
            if has("spline", "brücke", "bridge") { return g(.sketchSpline, "Punkte nacheinander antippen", "Kurve folgt weich", "Ende antippen oder schließen") }
            if has("schneiden", "cut", "trim", "löschen", "delete") { return g(.sketchTrim, "Überstehendes Stück antippen", "Es verschwindet bis zum nächsten Schnittpunkt", "Weitere antippen oder fertig") }
            if has("versetz", "offset") { return g(.sketchOffset, "Kurve oder Umriss antippen", "Abstand ziehen oder eintippen", "Fertig – parallele Kopie") }
            if has("bemaß", "dim", "maß") { return g(.sketchDimension, "Linie oder zwei Punkte antippen", "Maß an die Seite ziehen", "Wert eintippen – Form passt sich an") }
            if has("bild", "foto", "image", "camera", "kamera") { return g(.sketchImage, "Bild wählen", "Zwei Punkte antippen, echtes Maß eingeben", "Nachzeichnen") }
            if ConstraintKind.allCases.contains(where: { key.contains($0.rawValue.lowercased()) }) || has("bedingung", "verank") {
                return g(.sketchConstraint, "Erstes Element antippen", "Zweites Element antippen", "Bedingung sitzt – Symbol erscheint")
            }
            if has("linie", "line") { return g(.sketchLine, "Startpunkt antippen", "Weitere Punkte antippen (Linienzug)", "Auf den Start tippen schließt den Bereich") }
        }
        if has("drehen", "revolve", "achsendrehung") && !has("rotieren") { return g(.revolve, "Skizzenbereich antippen", "Achse wählen (Linie, Kante, X/Y/Z)", "Winkel ziehen – OK") }
        if has("sweep") { return g(.sweep, "Profil (Bereich) antippen", "Pfad (Kurve, Kante) antippen", "OK – Profil läuft den Pfad entlang") }
        if has("loft") { return g(.loft, "Erstes Profil antippen", "Weitere Profile der Reihe nach", "OK – Übergang dazwischen") }
        if has("schale", "shell") { return g(.shell, "Fläche antippen, die offen bleibt", "Wandstärke ziehen oder eintippen", "OK – Körper ist hohl") }
        if has("rechteckmuster") { return g(.patternRect, "Körper oder Fläche wählen", "Richtung, Anzahl und Abstand", "OK – Kopien im Raster") }
        if has("kreismuster") { return g(.patternCircular, "Körper oder Fläche wählen", "Achse wählen, Anzahl eintippen", "OK – Kopien im Kreis") }
        if has("spiegel", "mirror") { return g(.mirror, "Körper wählen", "Spiegelebene antippen", "OK – gespiegelte Kopie") }
        if has("mess", "measure", "druckprüf") { return g(.measure, "Ersten Punkt, Kante oder Fläche antippen", "Zweiten antippen", "Abstand, Winkel oder Fläche ablesen") }
        if has("schnittansicht", "section") { return g(.section, "Schnittansicht einschalten", "Am Pfeil die Ebene schieben, am Ring kippen", "Nochmal antippen – aus") }
        if has("gewinde", "thread") { return g(.thread, "Zylinderfläche oder Bohrung antippen", "Größe (M6, M8 …) und Länge wählen", "OK – Gewinde modelliert oder angedeutet") }
        if has("bohrung", "hole") { return g(.hole, "Stelle auf einer Fläche antippen", "Durchmesser, Tiefe, Senkung wählen", "OK – Bohrung im Verlauf") }
        if has("teilen", "split") { return g(.split, "Körper wählen", "Ebene, Fläche oder Skizze als Schnitt wählen", "OK – zwei Körper") }
        if has("kombinieren", "combine", "vereinig") { return g(.combine, "Zielkörper wählen", "Werkzeugkörper wählen, Vereinigen/Abziehen/Schneiden", "OK – ein Ergebnis") }
        if has("skalier", "scale") { return g(.scale, "Körper oder Skizze wählen", "Faktor ziehen oder eintippen", "OK") }
        if has("kopier", "copy") { return g(.copy, "Körper wählen", "Kopie an die Stelle ziehen", "OK – Original bleibt") }
        if has("formschräge", "draft") { return g(.draft, "Seitenflächen antippen", "Neutrale Ebene wählen, Winkel ziehen", "OK – Flächen geneigt") }
        if has("fläche versetzen", "press pull", "fläche ersetzen", "offsetface", "presspull", "replaceface") {
            return g(.offsetFace, "Fläche antippen", "Am Pfeil ziehen oder Abstand eintippen", "OK – Körper wächst oder schrumpft")
        }
        if has("extrud", "dünn") { return g(.extrude, "Bereich oder Fläche antippen", "Am Pfeil ziehen oder Höhe eintippen", "OK") }
        if has("abrund", "fillet") { return g(.fillet, "Kante(n) antippen", "Radius ziehen oder eintippen", "OK") }
        if has("fase", "chamfer") { return g(.chamfer, "Kante(n) antippen", "Abstand ziehen oder eintippen", "OK") }
        if has("kante versetzen", "offsetedges") { return g(.sketchOffset, "Kante(n) antippen", "Abstand ziehen", "OK – versetzte Linie auf der Fläche") }
        if has("neue skizze", "sketch.new", "context.sketch", "context.text", "skizze bearbeiten") {
            return g(.sketchRect, "Ebene oder Fläche antippen", "Ansicht dreht sich davor – zeichnen", "Fertig – Bereiche lassen sich extrudieren")
        }
        if has("bewegung", "motion") { return g(.revolve, "Bewegten Körper wählen", "Achse wählen, Bereich und Schritte eingeben", "Ergebnis: frei oder Kollision") }
        if has("ebene", "plane") { return g(.offsetPlane, "Fläche antippen", "Abstand ziehen", "OK") }
        if has("achse", "axis") { return g(.axisNormalToFace, "Fläche wählen", "Achse erscheint", "Fertig") }
        if has("verschieb", "rotier", "punkt zu punkt", "übersetzen", "ausrichten", "align", "translate") { return g(.move, "Körper wählen", "Am Pfeil ziehen oder am Ring drehen", "OK – neue Lage") }
        if has("löschen", "delete") { return g(.delete, "Element wählen", "Löschen antippen", "Weg – Rückgängig holt es zurück") }
        if has("meshsculpt", "netz bearbeiten") { return g(.generic, "Netzkörper wählen", "Mit dem Stift über die Fläche streichen", "Fertig") }
        if has("insert.", "normteil", "katalog", "vorlage", "step", "stl", "svg", "bild", "foto", "projekt", "variable", "netz") {
            return g(.insert, "Quelle wählen (Datei, Fotos, Katalog)", "Teil erscheint im Modell", "Verschieben, kalibrieren oder weiterbauen")
        }
        if has("visualize.", "farbe", "zeichnung", "orthograf", "isolieren", "ansicht", "explosion", "kontext") {
            return g(.view, "Werkzeug antippen", "Ansicht ändert sich sofort", "Nochmal antippen – zurück")
        }
        return g(.generic, "Werkzeug starten, Auswahl antippen", item.detail ?? ToolTips.detail(for: item.title) ?? "Wert ziehen oder eintippen",
                 "OK übernimmt, ✕ bricht ab")
    }

    private static func g(_ scene: GuideScene, _ a: String, _ b: String, _ c: String) -> ToolGuide {
        ToolGuide(scene: scene, steps: [a, b, c])
    }

    private static func exactGuide(_ item: TopMenuItem) -> ToolGuide? {
        switch item.id {
        case "plane.\(PlaneMethod.offset.rawValue)":
            return ToolGuide(scene: .offsetPlane, steps: ["Fläche oder Ebene antippen", "Am Pfeil ziehen oder Abstand eintippen",
                                                          "OK – die Ebene steht im Verlauf"])
        case "plane.\(PlaneMethod.midplane.rawValue)":
            return ToolGuide(scene: .midPlane, steps: ["Erste Fläche antippen", "Gegenüberliegende Fläche antippen",
                                                       "OK – die Ebene liegt genau in der Mitte"])
        case "plane.\(PlaneMethod.threePoints.rawValue)":
            return ToolGuide(scene: .threePoints, steps: ["Ersten Punkt antippen (Ecke, Kantenmitte …)",
                                                          "Zweiten und dritten Punkt antippen", "OK – Ebene durch alle drei"])
        case "plane.\(PlaneMethod.normalToEdge.rawValue)":
            return ToolGuide(scene: .normalToEdge, steps: ["Gerade Kante antippen", "Ebene entlang der Kante schieben (Position in %)",
                                                           "OK – darauf skizzieren oder schneiden"])
        case "plane.\(PlaneMethod.edgeAngle.rawValue)":
            return ToolGuide(scene: .edgeAngle, steps: ["Kante antippen (wird zur Drehachse)", "Winkel ziehen oder eintippen",
                                                        "OK – schräge Ebene durch die Kante"])
        case "plane.\(PlaneMethod.parallelThroughPoint.rawValue)":
            return ToolGuide(scene: .parallelThroughPoint, steps: ["Fläche oder Ebene antippen (gibt die Richtung)",
                                                                   "Punkt antippen, durch den sie gehen soll",
                                                                   "OK – parallele Ebene durch den Punkt"])
        case "plane.\(PlaneMethod.onCurve.rawValue)":
            return ToolGuide(scene: .onCurve, steps: ["Kante oder Kurve antippen (auch gebogen)", "Stelle auf der Kurve wählen",
                                                      "OK – Ebene steht quer zur Kurve"])
        case "axis.\(AxisMethod.pick.rawValue)":
            return ToolGuide(scene: .axisPick, steps: ["Gerade Kante oder Linie antippen", "Achse liegt auf der Kante",
                                                       "OK – für Drehen, Muster, Bewegung"])
        case "axis.\(AxisMethod.twoPoints.rawValue)":
            return ToolGuide(scene: .axisTwoPoints, steps: ["Ersten Punkt antippen", "Zweiten Punkt antippen",
                                                            "OK – Achse durch beide Punkte"])
        case "axis.\(AxisMethod.twoPlanes.rawValue)":
            return ToolGuide(scene: .axisTwoPlanes, steps: ["Erste Fläche oder Ebene antippen", "Zweite antippen",
                                                            "OK – Achse auf der Schnittlinie"])
        case "axis.\(AxisMethod.cylinder.rawValue)":
            return ToolGuide(scene: .axisCylinder, steps: ["Runde Fläche (Zylinder, Bohrung) antippen",
                                                           "Achse liegt in der Mitte", "OK – z. B. zum Drehen oder Kreismuster"])
        case "axis.\(AxisMethod.normalAtPoint.rawValue)":
            return ToolGuide(scene: .axisNormalAtPoint, steps: ["Ebene Fläche antippen", "Punkt auf der Fläche antippen",
                                                                "OK – Achse steht senkrecht darauf"])
        case "axis.normal":
            return ToolGuide(scene: .axisNormalToFace, steps: ["Fläche wählen", "Achse senkrecht durch die Flächenmitte",
                                                               "Sofort fertig – steht im Verlauf"])
        case ModelCommandID.constructPoint.rawValue:
            return ToolGuide(scene: .point, steps: ["Stelle im Modell antippen (Ecke, Mitte, Fläche)",
                                                    "Oder X/Y/Z eintippen", "OK – Punkt zum Fangen und Messen"])
        case ModelCommandID.extrude.rawValue:
            return ToolGuide(scene: .extrude, steps: ["Skizzenbereich oder Fläche antippen", "Am Pfeil ziehen oder Höhe eintippen",
                                                      "OK – neuer Körper, anfügen oder abziehen"])
        case ModelCommandID.fillet.rawValue:
            return ToolGuide(scene: .fillet, steps: ["Kante(n) antippen", "Am Pfeil ziehen oder Radius eintippen",
                                                     "OK – Kante ist abgerundet"])
        case ModelCommandID.chamfer.rawValue:
            return ToolGuide(scene: .chamfer, steps: ["Kante(n) antippen", "Am Pfeil ziehen oder Abstand eintippen",
                                                      "OK – Kante ist gefast"])
        case ModelCommandID.move.rawValue:
            return ToolGuide(scene: .move, steps: ["Körper antippen", "Am Pfeil ziehen (oder Ring zum Drehen)",
                                                   "OK – Körper steht an der neuen Stelle"])
        default:
            return nil
        }
    }
}

/// Spalte rechts im Menü: Animation + Schritte
struct ToolGuidePanel: View {
    /// Feste Höhe, damit das Menü beim Werkzeugwechsel nicht springt
    static let height: CGFloat = 430
    let title: String
    let guide: ToolGuide
    let close: () -> Void

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4.5) / 4.5
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("SO GEHT'S")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(Color.secondary.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Anleitung schließen")
                }
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Canvas { ctx, size in
                    GuideDrawing(context: ctx, size: size, t: t).draw(guide.scene)
                    GuideDrawing.progress(ctx, size: size, t: t)
                }
                .frame(height: 190)
                // Build 152 (Kai: „ein bisschen schicker“): Bühne mit weichem Verlauf und feinem Rand
                .background(LinearGradient(colors: [Color.accentColor.opacity(0.07), Color.secondary.opacity(0.11)],
                                           startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.14), lineWidth: 0.8))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Animation: \(guide.steps.joined(separator: ", "))")
                let active = t < 0.34 ? 0 : (t < 0.72 ? 1 : 2)
                ForEach(guide.steps.indices, id: \.self) { k in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(k + 1)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(k == active ? Color.white : Color.accentColor)
                            .frame(width: 22, height: 22)
                            .background(k == active ? Color.accentColor : Color.accentColor.opacity(0.12), in: Circle())
                        Text(guide.steps[k])
                            .font(.system(size: 13, weight: k == active ? .semibold : .regular))
                            .lineLimit(3)
                            .foregroundStyle(k == active ? Color.primary : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .animation(.easeOut(duration: 0.2), value: active)
                }
            }
        }
        .padding(12)
        .frame(width: 290, height: ToolGuidePanel.height, alignment: .top)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.secondary.opacity(0.15)))
    }
}

// MARK: Zeichnen

/// Kleine Isometrie: X nach rechts unten, Y nach links unten, Z nach oben. t = Phase 0…1 der Schleife.
struct GuideDrawing {
    let context: GraphicsContext
    let size: CGSize
    let t: Double

    let blue = Color(red: 0.15, green: 0.39, blue: 0.92)
    let soft = Color(red: 0.58, green: 0.77, blue: 0.99)
    let line = Color.secondary.opacity(0.75)
    let fill = Color.secondary.opacity(0.10)

    /// Übergang 0…1 zwischen a und b (weich)
    func e(_ a: Double, _ b: Double) -> Double {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Ein- und Ausblenden an Schleifenanfang und -ende (Build 152: auch weich hinein, kein Sprung beim Neustart)
    var fade: Double { e(0, 0.045) * (1 - e(0.9, 1.0)) }

    /// Drei Abschnitte am unteren Rand der Bühne: zeigen, bei welchem Schritt die Schleife ist
    static func progress(_ context: GraphicsContext, size: CGSize, t: Double) {
        let bounds: [Double] = [0, 0.34, 0.72, 1]
        let gap = 4.0, inset = 10.0
        let width = (Double(size.width) - 2 * inset - 2 * gap) / 3
        let y = Double(size.height) - 7
        for k in 0..<3 {
            let x = inset + Double(k) * (width + gap)
            let rect = CGRect(x: x, y: y, width: width, height: 3)
            context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(Color.secondary.opacity(0.18)))
            let part = min(max((t - bounds[k]) / (bounds[k + 1] - bounds[k]), 0), 1)
            if part > 0 {
                let filled = CGRect(x: x, y: y, width: width * part, height: 3)
                context.fill(Path(roundedRect: filled, cornerRadius: 1.5), with: .color(Color.accentColor.opacity(0.85)))
            }
        }
    }

    /// Stift (Build 152: heller Schaft mit Schatten, dunkle Spitze – wie der Apple Pencil), Spitze bei tip
    static func drawPen(_ context: GraphicsContext, tip: CGPoint, opacity: Double) {
        guard opacity > 0.01 else { return }
        let x = Double(tip.x), y = Double(tip.y)
        func outline(_ dx: Double, _ dy: Double) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: x + dx, y: y + dy))
            path.addLine(to: CGPoint(x: x + 5.5 + dx, y: y - 9.5 + dy))
            path.addLine(to: CGPoint(x: x + 27 + dx, y: y - 39 + dy))
            path.addQuadCurve(to: CGPoint(x: x + 36 + dx, y: y - 32.5 + dy), control: CGPoint(x: x + 34.5 + dx, y: y - 40.5 + dy))
            path.addLine(to: CGPoint(x: x + 13.5 + dx, y: y - 3.5 + dy))
            path.closeSubpath()
            return path
        }
        var c = context
        c.opacity = opacity
        c.fill(outline(2.5, 3), with: .color(Color.black.opacity(0.16)))
        let body = outline(0, 0)
        c.fill(body, with: .color(Color(white: 0.97)))
        c.stroke(body, with: .color(Color(white: 0.45)), lineWidth: 1)
        // Spitze
        var nib = Path()
        nib.move(to: CGPoint(x: x, y: y))
        nib.addLine(to: CGPoint(x: x + 5.5, y: y - 9.5))
        nib.addLine(to: CGPoint(x: x + 13.5, y: y - 3.5))
        nib.closeSubpath()
        c.fill(nib, with: .color(Color(white: 0.3)))
        // Glanzstreifen
        var shine = Path()
        shine.move(to: CGPoint(x: x + 11, y: y - 11))
        shine.addLine(to: CGPoint(x: x + 29, y: y - 35.5))
        c.stroke(shine, with: .color(Color.white.opacity(0.9)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    /// Antippen: zwei Ringe laufen auseinander, in der Mitte blitzt ein Punkt (k = 0…1)
    static func drawTap(_ context: GraphicsContext, at q: CGPoint, k: Double, color: Color) {
        guard k > 0, k < 1 else { return }
        let x = Double(q.x), y = Double(q.y)
        var c = context
        c.opacity = (1 - k) * 0.9
        let r = 4 + k * 17
        c.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color), lineWidth: 2.2)
        let inner = 3 + k * 9
        c.opacity = (1 - k) * 0.55
        c.stroke(Path(ellipseIn: CGRect(x: x - inner, y: y - inner, width: 2 * inner, height: 2 * inner)),
                 with: .color(color), lineWidth: 1.4)
        c.opacity = (1 - k) * (1 - k) * 0.5
        c.fill(Path(ellipseIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10)), with: .color(color))
    }

    /// Schild: Schatten, Farbfläche, heller Rand (alle Schilder und Kapseln sehen gleich aus)
    static func drawTag(_ context: GraphicsContext, rect: CGRect, radius: Double, color: Color) {
        context.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 1.5), cornerRadius: radius), with: .color(Color.black.opacity(0.18)))
        context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(color))
        context.stroke(Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: radius),
                       with: .color(Color.white.opacity(0.28)), lineWidth: 0.8)
    }

    func p(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
        let s = min(size.width, size.height) / 150
        let cx = size.width / 2 - 8 * s, cy = size.height * 0.62
        return CGPoint(x: cx + (x - y) * 0.866 * s, y: cy + (x + y) * 0.5 * s - z * s)
    }

    func poly(_ points: [SIMD3<Double>], fill color: Color, stroke: Color? = nil, width: Double = 1.5, opacity: Double = 1) {
        guard let first = points.first else { return }
        var path = Path()
        path.move(to: p(first.x, first.y, first.z))
        for q in points.dropFirst() { path.addLine(to: p(q.x, q.y, q.z)) }
        path.closeSubpath()
        var c = context
        c.opacity = opacity
        c.fill(path, with: .color(color))
        if let stroke { c.stroke(path, with: .color(stroke), lineWidth: width) }
    }

    func seg(_ a: SIMD3<Double>, _ b: SIMD3<Double>, color: Color, width: Double = 1.5, dash: [CGFloat] = [], opacity: Double = 1) {
        var path = Path()
        path.move(to: p(a.x, a.y, a.z))
        path.addLine(to: p(b.x, b.y, b.z))
        var c = context
        c.opacity = opacity
        c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dash))
    }

    func dot(_ a: SIMD3<Double>, radius: Double = 4, color: Color? = nil, opacity: Double = 1) {
        let q = p(a.x, a.y, a.z)
        var c = context
        c.opacity = opacity
        c.fill(Path(ellipseIn: CGRect(x: q.x - radius, y: q.y - radius, width: 2 * radius, height: 2 * radius)),
               with: .color(color ?? blue))
    }

    /// Quader mit sichtbaren Kanten
    func box(_ o: SIMD3<Double>, _ s: SIMD3<Double>, top: Color? = nil, front: Color? = nil, side: Color? = nil,
             opacity: Double = 1) {
        let x0 = o.x, y0 = o.y, z0 = o.z, x1 = o.x + s.x, y1 = o.y + s.y, z1 = o.z + s.z
        // Build 152: steht der Quader auf dem Boden, wirft er einen weichen Schatten (zwei versetzte Flächen)
        if abs(z0) < 0.01, opacity > 0.3, s.z > 0.5 {
            let reach = min(s.z * 0.22, 7)
            for step in 1...2 {
                let d = reach * Double(step) / 2
                poly([[x0 + d, y0 + d, 0], [x1 + d, y0 + d, 0], [x1 + d, y1 + d, 0], [x0 + d, y1 + d, 0]],
                     fill: Color.black.opacity(0.045), opacity: opacity)
            }
        }
        poly([[x0, y1, z0], [x1, y1, z0], [x1, y1, z1], [x0, y1, z1]], fill: front ?? fill, stroke: line, opacity: opacity)
        poly([[x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1]], fill: side ?? Color.secondary.opacity(0.17), stroke: line, opacity: opacity)
        poly([[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]], fill: top ?? Color.secondary.opacity(0.05), stroke: line,
             opacity: opacity)
    }

    /// Stift: kommt an, tippt bei tapAt, geht wieder
    func pen(at a: SIMD3<Double>, tapAt: Double) {
        let appear = e(tapAt - 0.16, tapAt - 0.03), leave = e(tapAt + 0.08, tapAt + 0.2)
        let alpha = appear * (1 - leave)
        guard alpha > 0.01 else { return }
        let q = p(a.x, a.y, a.z)
        let offset = (1 - appear) * 28 + leave * 18
        // Antippen zuerst, der Stift liegt darüber
        GuideDrawing.drawTap(context, at: q, k: e(tapAt, tapAt + 0.14), color: blue)
        GuideDrawing.drawPen(context, tip: CGPoint(x: q.x + offset, y: q.y - offset), opacity: alpha)
    }

    func label(_ text: String, at a: SIMD3<Double>, opacity: Double) {
        guard opacity > 0.01 else { return }
        var c = context
        c.opacity = opacity
        let q = p(a.x, a.y, a.z)
        let resolved = c.resolve(Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white))
        let s = resolved.measure(in: CGSize(width: 200, height: 40))
        let rect = CGRect(x: q.x - s.width / 2 - 6, y: q.y - s.height / 2 - 3, width: s.width + 12, height: s.height + 6)
        GuideDrawing.drawTag(c, rect: rect, radius: 6, color: blue)
        c.draw(resolved, at: q)
    }

    func arrow(from a: SIMD3<Double>, to b: SIMD3<Double>, opacity: Double) {
        guard opacity > 0.01 else { return }
        seg(a, b, color: blue, width: 2.5, opacity: opacity)
        let pa = p(a.x, a.y, a.z), pb = p(b.x, b.y, b.z)
        let d = CGVector(dx: pb.x - pa.x, dy: pb.y - pa.y)
        let len = max(hypot(d.dx, d.dy), 1e-6)
        let u = CGVector(dx: d.dx / len, dy: d.dy / len), n = CGVector(dx: -u.dy, dy: u.dx)
        var head = Path()
        head.move(to: CGPoint(x: pb.x + u.dx * 6, y: pb.y + u.dy * 6))
        head.addLine(to: CGPoint(x: pb.x - u.dx * 6 + n.dx * 6, y: pb.y - u.dy * 6 + n.dy * 6))
        head.addLine(to: CGPoint(x: pb.x - u.dx * 6 - n.dx * 6, y: pb.y - u.dy * 6 - n.dy * 6))
        head.closeSubpath()
        var c = context
        c.opacity = opacity
        c.fill(head, with: .color(blue))
    }

    // MARK: Szenen

    func draw(_ scene: GuideScene) {
        let f = fade
        switch scene {
        case .offsetPlane:
            let glow = e(0.25, 0.32) * f
            box([0, 0, 0], [70, 50, 30], top: soft.opacity(0.25 + 0.5 * glow))
            let h = 30 + 30 * e(0.38, 0.7)
            poly([[-6, -6, h], [76, -6, h], [76, 56, h], [-6, 56, h]], fill: soft.opacity(0.45), stroke: blue,
                 opacity: e(0.34, 0.42) * f)
            arrow(from: [35, 25, 30], to: [35, 25, h + 4], opacity: e(0.36, 0.44) * f * (1 - e(0.75, 0.85)))
            label("\(Int((h - 30).rounded())) mm", at: [70, 0, h + 10], opacity: e(0.45, 0.5) * f)
            pen(at: [35, 25, 30], tapAt: 0.26)
        case .midPlane:
            box([0, 0, 0], [12, 50, 40], side: soft.opacity(0.2 + 0.6 * e(0.2, 0.26) * f))
            box([68, 0, 0], [12, 50, 40], front: nil, side: nil)
            poly([[68, 0, 0], [68, 50, 0], [68, 50, 40], [68, 0, 40]], fill: soft.opacity(0.7 * e(0.42, 0.48) * f), stroke: line)
            poly([[40, -6, -4], [40, 56, -4], [40, 56, 46], [40, -6, 46]], fill: soft.opacity(0.5), stroke: blue,
                 opacity: e(0.52, 0.66) * f)
            label("Mitte", at: [40, 0, 54], opacity: e(0.6, 0.66) * f)
            pen(at: [12, 25, 20], tapAt: 0.2)
            pen(at: [68, 25, 20], tapAt: 0.44)
        case .threePoints:
            box([0, 0, 0], [70, 50, 30])
            let points: [SIMD3<Double>] = [[0, 50, 30], [70, 50, 0], [70, 0, 30]]
            for (k, q) in points.enumerated() {
                dot(q, radius: 4.5, opacity: e(0.16 + Double(k) * 0.14, 0.2 + Double(k) * 0.14) * f)
            }
            poly(points, fill: soft.opacity(0.55), stroke: blue, opacity: e(0.55, 0.68) * f)
            pen(at: points[0], tapAt: 0.18)
            pen(at: points[1], tapAt: 0.32)
            pen(at: points[2], tapAt: 0.46)
        case .normalToEdge:
            box([0, 0, 0], [80, 40, 35])
            seg([0, 40, 35], [80, 40, 35], color: blue, width: 1.5 + 3 * e(0.26, 0.32) * f, opacity: e(0.22, 0.3) * f + 0.0001)
            let x = 30 + 30 * e(0.48, 0.72)
            poly([[x, -8, -6], [x, 52, -6], [x, 52, 50], [x, -8, 50]], fill: soft.opacity(0.5), stroke: blue,
                 opacity: e(0.34, 0.44) * f)
            label("\(Int((x / 80 * 100).rounded())) %", at: [x, 52, 58], opacity: e(0.48, 0.52) * f)
            pen(at: [30, 40, 35], tapAt: 0.28)
        case .edgeAngle:
            box([0, 0, 0], [80, 40, 30])
            seg([0, 40, 30], [80, 40, 30], color: blue, width: 4, opacity: e(0.26, 0.32) * f)
            let a = e(0.45, 0.72) * Double.pi / 4
            let reach = 45.0
            let dy = -cos(a) * reach, dz = sin(a) * reach
            poly([[0, 40, 30], [80, 40, 30], [80, 40 + dy, 30 + dz], [0, 40 + dy, 30 + dz]], fill: soft.opacity(0.5),
                 stroke: blue, opacity: e(0.36, 0.44) * f)
            label("\(Int((a * 180 / .pi).rounded()))°", at: [80, 40 + dy, 30 + dz + 8], opacity: e(0.45, 0.5) * f)
            pen(at: [40, 40, 30], tapAt: 0.28)
        case .parallelThroughPoint:
            box([0, 0, 0], [70, 50, 50], top: soft.opacity(0.15 + 0.6 * e(0.2, 0.26) * f))
            let point: SIMD3<Double> = [70, 50, 22]
            dot(point, opacity: e(0.42, 0.46) * f)
            poly([[-6, -6, 22], [76, -6, 22], [76, 56, 22], [-6, 56, 22]], fill: soft.opacity(0.45), stroke: blue,
                 opacity: e(0.52, 0.66) * f)
            pen(at: [35, 25, 50], tapAt: 0.2)
            pen(at: point, tapAt: 0.44)
        case .onCurve:
            // Viertelbogen in der Grundebene
            var curve: [SIMD3<Double>] = []
            for k in 0...24 {
                let a = Double(k) / 24 * .pi / 2
                curve.append([cos(a) * 60, sin(a) * 60, 0])
            }
            for k in 1..<curve.count {
                seg(curve[k - 1], curve[k], color: k > 0 && e(0.24, 0.3) > 0 ? blue : line, width: 1.5 + 2 * e(0.24, 0.3) * f)
            }
            let a = (0.2 + 0.55 * e(0.42, 0.74)) * .pi / 2
            let c: SIMD3<Double> = [cos(a) * 60, sin(a) * 60, 0]
            let tangent: SIMD3<Double> = [-sin(a), cos(a), 0]
            let normal: SIMD3<Double> = [cos(a), sin(a), 0]
            let w = 18.0
            poly([c - normal * w, c + normal * w, c + normal * w + [0, 0, 36], c - normal * w + [0, 0, 36]],
                 fill: soft.opacity(0.5), stroke: blue, opacity: e(0.34, 0.44) * f)
            arrow(from: c + [0, 0, 18], to: c + tangent * 14 + [0, 0, 18], opacity: e(0.4, 0.46) * f * (1 - e(0.78, 0.86)))
            dot(c, opacity: e(0.3, 0.34) * f)
            pen(at: [cos(0.2 * .pi / 2) * 60, sin(0.2 * .pi / 2) * 60, 0], tapAt: 0.27)
        case .axisPick:
            box([0, 0, 0], [70, 45, 30])
            seg([70, 0, 0], [70, 0, 30], color: blue, width: 4, opacity: e(0.26, 0.32) * f)
            seg([70, 0, -25], [70, 0, 60], color: blue, width: 1.8, dash: [6, 4], opacity: e(0.42, 0.56) * f)
            label("Achse", at: [70, 0, 68], opacity: e(0.5, 0.56) * f)
            pen(at: [70, 0, 15], tapAt: 0.28)
        case .axisTwoPoints:
            let a: SIMD3<Double> = [0, 40, 0], b: SIMD3<Double> = [60, 0, 40]
            box([0, 0, 0], [60, 40, 40], opacity: 0.6)
            dot(a, opacity: e(0.16, 0.2) * f)
            dot(b, opacity: e(0.38, 0.42) * f)
            let d = b - a
            seg(a - d * 0.35, a - d * 0.35 + d * 1.7 * e(0.48, 0.7), color: blue, width: 2, dash: [6, 4], opacity: f)
            pen(at: a, tapAt: 0.18)
            pen(at: b, tapAt: 0.4)
        case .axisTwoPlanes:
            box([0, 0, 0], [70, 50, 35], top: soft.opacity(0.1 + 0.55 * e(0.18, 0.24) * f),
                front: Color.secondary.opacity(0.1).opacity(1), side: nil)
            poly([[0, 50, 0], [70, 50, 0], [70, 50, 35], [0, 50, 35]], fill: soft.opacity(0.65 * e(0.4, 0.46) * f), stroke: line)
            seg([-25, 50, 35], [95, 50, 35], color: blue, width: 2.2, dash: [6, 4], opacity: e(0.52, 0.66) * f)
            pen(at: [35, 25, 35], tapAt: 0.2)
            pen(at: [35, 50, 18], tapAt: 0.42)
        case .axisCylinder:
            let r = 22.0, h = 50.0
            var bottom: [SIMD3<Double>] = [], top: [SIMD3<Double>] = []
            for k in 0..<32 {
                let a = Double(k) / 32 * 2 * .pi
                bottom.append([cos(a) * r + 30, sin(a) * r + 20, 0])
                top.append([cos(a) * r + 30, sin(a) * r + 20, h])
            }
            poly(bottom, fill: fill, stroke: line)
            // Mantel: Umriss links/rechts
            seg([30 + r * cos(2.36), 20 + r * sin(2.36), 0], [30 + r * cos(2.36), 20 + r * sin(2.36), h], color: line)
            seg([30 + r * cos(-0.79), 20 + r * sin(-0.79), 0], [30 + r * cos(-0.79), 20 + r * sin(-0.79), h], color: line)
            poly(top, fill: soft.opacity(0.15 + 0.45 * e(0.26, 0.32) * f), stroke: line)
            seg([30, 20, -20], [30, 20, h + 25], color: blue, width: 2.2, dash: [6, 4], opacity: e(0.42, 0.58) * f)
            pen(at: [30 + r * cos(0.8), 20 + r * sin(0.8), 30], tapAt: 0.28)
        case .axisNormalAtPoint, .axisNormalToFace:
            box([0, 0, 0], [70, 50, 25], top: soft.opacity(0.15 + 0.5 * e(0.2, 0.26) * f))
            let q: SIMD3<Double> = scene == .axisNormalToFace ? [35, 25, 25] : [48, 18, 25]
            dot(q, opacity: e(scene == .axisNormalToFace ? 0.28 : 0.42, 0.46) * f)
            seg(q - [0, 0, 20], q + [0, 0, 60 * e(0.5, 0.68)], color: blue, width: 2.2, dash: [6, 4], opacity: f)
            pen(at: [20, 30, 25], tapAt: 0.2)
            if scene == .axisNormalAtPoint { pen(at: q, tapAt: 0.42) }
        case .point:
            box([0, 0, 0], [70, 50, 30], opacity: 0.7)
            let q: SIMD3<Double> = [70, 0, 30]
            dot(q, radius: 5, opacity: e(0.28, 0.32) * f)
            seg(q - [12, 0, 0], q + [12, 0, 0], color: blue, width: 1.5, opacity: e(0.3, 0.36) * f)
            seg(q - [0, 0, 12], q + [0, 0, 12], color: blue, width: 1.5, opacity: e(0.3, 0.36) * f)
            label("X 70 · Y 0 · Z 30", at: q + [0, 0, 24], opacity: e(0.45, 0.52) * f)
            pen(at: q, tapAt: 0.28)
        case .extrude:
            let h = 40 * e(0.4, 0.72)
            poly([[0, 0, 0], [70, 0, 0], [70, 50, 0], [0, 50, 0]], fill: soft.opacity(0.2 + 0.5 * e(0.24, 0.3) * f), stroke: blue)
            if h > 0.5 { box([0, 0, 0], [70, 50, h], top: soft.opacity(0.45), opacity: f) }
            arrow(from: [35, 25, h], to: [35, 25, h + 22], opacity: e(0.34, 0.4) * f * (1 - e(0.8, 0.88)))
            label("\(Int(h.rounded())) mm", at: [70, 0, h + 12], opacity: e(0.42, 0.48) * f)
            pen(at: [35, 25, 0], tapAt: 0.26)
        case .fillet, .chamfer:
            let r = 14 * e(0.42, 0.72) * f
            let chamfer = scene == .chamfer
            // Quader 80×50×36 mit bearbeiteter oberer Vorderkante (y = 50, z = 36)
            let x1 = 80.0, y1 = 50.0, z1 = 36.0
            var profile: [SIMD2<Double>] = [[0, 0], [y1, 0], [y1, z1 - r]]   // (y, z) im Querschnitt
            if r > 0.3 {
                if chamfer {
                    profile.append([y1 - r, z1])
                } else {
                    for k in 1...8 {
                        let a = Double(k) / 8 * .pi / 2
                        profile.append([y1 - r + r * cos(a), z1 - r + r * sin(a)])
                    }
                }
            }
            profile.append([0, z1])
            // Seitenfläche bei x = x1, oben, Vorderflächen
            poly(profile.map { [x1, $0.x, $0.y] }, fill: fill.opacity(0.6), stroke: line)
            poly([[0, 0, z1], [x1, 0, z1], [x1, y1 - r, z1], [0, y1 - r, z1]], fill: Color.secondary.opacity(0.05), stroke: line)
            poly([[0, y1, 0], [x1, y1, 0], [x1, y1, z1 - r], [0, y1, z1 - r]], fill: fill, stroke: line)
            if r > 0.3 {
                for k in 1..<profile.count - 2 where k >= 2 {
                    let a = profile[k], b = profile[k + 1]
                    poly([[0, a.x, a.y], [x1, a.x, a.y], [x1, b.x, b.y], [0, b.x, b.y]], fill: soft.opacity(0.45), stroke: nil)
                }
            }
            seg([0, y1, z1], [x1, y1, z1], color: blue, width: 4, opacity: e(0.26, 0.32) * (1 - e(0.42, 0.5)) * f)
            arrow(from: [40, y1 - r * 0.3, z1 - r * 0.3], to: [40, y1 + 6, z1 + 14], opacity: e(0.36, 0.42) * f * (1 - e(0.8, 0.88)))
            label(chamfer ? "\(Int(r.rounded())) mm" : "R \(Int(r.rounded()))", at: [x1, y1, z1 + 16], opacity: e(0.45, 0.5) * f)
            pen(at: [40, y1, z1], tapAt: 0.28)
        case .revolve:
            // Profil neben der Achse dreht sich zu einem Ring
            seg([0, 0, -10], [0, 0, 55], color: blue, width: 1.8, dash: [6, 4], opacity: f)
            let sweep = e(0.45, 0.8) * 2 * .pi
            let steps = max(1, Int(sweep / (2 * .pi) * 28))
            for k in 0..<steps {
                let a0 = Double(k) / 28 * 2 * .pi, a1 = Double(k + 1) / 28 * 2 * .pi
                poly([[cos(a0) * 20, sin(a0) * 20, 40], [cos(a1) * 20, sin(a1) * 20, 40], [cos(a1) * 40, sin(a1) * 40, 40],
                      [cos(a0) * 40, sin(a0) * 40, 40]], fill: soft.opacity(0.35), stroke: nil, opacity: f)
                seg([cos(a0) * 40, sin(a0) * 40, 0], [cos(a0) * 40, sin(a0) * 40, 40], color: line.opacity(0.4), width: 1, opacity: f)
            }
            poly([[20, 0, 0], [40, 0, 0], [40, 0, 40], [20, 0, 40]], fill: soft.opacity(0.4 + 0.4 * e(0.22, 0.28)), stroke: blue)
            label("\(Int((sweep * 180 / .pi).rounded()))°", at: [0, 0, 64], opacity: e(0.45, 0.5) * f)
            pen(at: [30, 0, 20], tapAt: 0.24)
        case .sweep:
            var path: [SIMD3<Double>] = []
            for k in 0...20 {
                let a = Double(k) / 20 * .pi / 2
                path.append([60 - cos(a) * 60, 0, sin(a) * 50])
            }
            for k in 1..<path.count { seg(path[k - 1], path[k], color: e(0.4, 0.46) > 0 ? blue : line, width: 2) }
            let reach = Int(e(0.5, 0.8) * Double(path.count - 1))
            for k in 0...reach { dot(path[k], radius: 8, color: soft.opacity(0.55), opacity: f) }
            dot(path[0], radius: 8, color: blue.opacity(0.5), opacity: e(0.2, 0.26))
            pen(at: path[0], tapAt: 0.2)
            pen(at: path[10], tapAt: 0.42)
        case .loft:
            poly([[0, 0, 0], [50, 0, 0], [50, 50, 0], [0, 50, 0]], fill: soft.opacity(0.3 + 0.4 * e(0.18, 0.24)), stroke: blue)
            var circle: [SIMD3<Double>] = []
            for k in 0..<24 {
                let a = Double(k) / 24 * 2 * .pi
                circle.append([25 + cos(a) * 15, 25 + sin(a) * 15, 50])
            }
            poly(circle, fill: soft.opacity(0.3 + 0.4 * e(0.38, 0.44)), stroke: blue)
            let o = e(0.52, 0.72) * f
            let corners: [SIMD3<Double>] = [[0, 0, 0], [50, 0, 0], [50, 50, 0], [0, 50, 0]]
            for (a, b) in zip(corners, [circle[15], circle[21], circle[3], circle[9]]) {
                seg(a, b, color: blue, width: 1.5, opacity: o)
            }
            pen(at: [25, 0, 0], tapAt: 0.2)
            pen(at: circle[18], tapAt: 0.4)
        case .shell:
            let wall = 6 * e(0.45, 0.72)
            box([0, 0, 0], [70, 50, 35], top: soft.opacity(0.15 + 0.5 * e(0.22, 0.28) * (1 - e(0.45, 0.5))))
            if wall > 0.3 {
                poly([[wall, wall, 35], [70 - wall, wall, 35], [70 - wall, 50 - wall, 35], [wall, 50 - wall, 35]],
                     fill: Color.secondary.opacity(0.25), stroke: line, opacity: f)
                seg([70 - wall, 50 - wall, 35], [70 - wall, 50 - wall, 6], color: line, opacity: f)
            }
            label("\(String(format: "%.0f", wall)) mm", at: [70, 0, 45], opacity: e(0.5, 0.55) * f)
            pen(at: [35, 25, 35], tapAt: 0.24)
        case .patternRect:
            for i in 0..<3 {
                for j in 0..<2 {
                    let k = Double(i + j * 3)
                    let show = i == 0 && j == 0 ? 1 : e(0.38 + k * 0.05, 0.44 + k * 0.05) * f
                    box([Double(i) * 32, Double(j) * 32, 0], [20, 20, 16], top: i == 0 && j == 0 ? soft.opacity(0.5) : nil,
                        opacity: show)
                }
            }
            pen(at: [10, 10, 16], tapAt: 0.22)
        case .patternCircular:
            seg([30, 30, -10], [30, 30, 40], color: blue, width: 1.8, dash: [6, 4], opacity: f)
            for k in 0..<6 {
                let a = Double(k) / 6 * 2 * .pi
                let show = k == 0 ? 1 : e(0.4 + Double(k) * 0.05, 0.46 + Double(k) * 0.05) * f
                box([30 + cos(a) * 32 - 6, 30 + sin(a) * 32 - 6, 0], [12, 12, 14], top: k == 0 ? soft.opacity(0.5) : nil, opacity: show)
            }
            pen(at: [62, 30, 14], tapAt: 0.22)
        case .mirror:
            box([0, 0, 0], [30, 40, 30], top: soft.opacity(0.4))
            poly([[45, -10, -5], [45, 50, -5], [45, 50, 45], [45, -10, 45]], fill: soft.opacity(0.25), stroke: blue,
                 opacity: e(0.3, 0.36) * f)
            box([60, 0, 0], [30, 40, 30], opacity: e(0.5, 0.66) * f)
            pen(at: [15, 20, 30], tapAt: 0.2)
            pen(at: [45, 20, 20], tapAt: 0.38)
        case .measure:
            box([0, 0, 0], [70, 40, 30], opacity: 0.8)
            let a: SIMD3<Double> = [0, 40, 30], b: SIMD3<Double> = [70, 40, 30]
            dot(a, opacity: e(0.18, 0.22) * f)
            dot(b, opacity: e(0.4, 0.44) * f)
            seg(a + [0, 0, 12], b + [0, 0, 12], color: blue, width: 1.5, opacity: e(0.5, 0.58) * f)
            seg(a, a + [0, 0, 15], color: blue, width: 1, opacity: e(0.5, 0.58) * f)
            seg(b, b + [0, 0, 15], color: blue, width: 1, opacity: e(0.5, 0.58) * f)
            label("70,0 mm", at: (a + b) / 2 + [0, 0, 20], opacity: e(0.56, 0.62) * f)
            pen(at: a, tapAt: 0.2)
            pen(at: b, tapAt: 0.42)
        case .section:
            let x = 70 - 35 * e(0.35, 0.7)
            box([0, 0, 0], [x, 50, 35])
            poly([[x, 0, 0], [x, 50, 0], [x, 50, 35], [x, 0, 35]], fill: Color.orange.opacity(0.35), stroke: Color.orange)
            poly([[x, -10, -6], [x, 60, -6], [x, 60, 44], [x, -10, 44]], fill: soft.opacity(0.2), stroke: blue, opacity: 0.6 * f)
            arrow(from: [x, 25, 40], to: [x - 18, 25, 40], opacity: e(0.3, 0.36) * f * (1 - e(0.78, 0.86)))
        case .hole:
            box([0, 0, 0], [70, 50, 25])
            var rim: [SIMD3<Double>] = []
            let r = 9 * e(0.4, 0.55)
            for k in 0..<24 {
                let a = Double(k) / 24 * 2 * .pi
                rim.append([35 + cos(a) * r, 25 + sin(a) * r, 25])
            }
            if r > 0.5 { poly(rim, fill: Color.secondary.opacity(0.45), stroke: line, opacity: f) }
            seg([35, 25, 25], [35, 25, 25 - 25 * e(0.5, 0.72)], color: blue, width: 2, dash: [4, 3], opacity: f)
            label("Ø 8", at: [35, 25, 42], opacity: e(0.5, 0.56) * f)
            pen(at: [35, 25, 25], tapAt: 0.26)
        case .thread:
            var side: [SIMD3<Double>] = []
            for k in 0..<32 {
                let a = Double(k) / 32 * 2 * .pi
                side.append([30 + cos(a) * 18, 25 + sin(a) * 18, 0])
            }
            poly(side, fill: fill, stroke: line)
            poly(side.map { $0 + [0, 0, 50] }, fill: Color.secondary.opacity(0.05), stroke: line)
            seg([30 - 12.7, 25 + 12.7, 0], [30 - 12.7, 25 + 12.7, 50], color: line)
            seg([30 + 12.7, 25 - 12.7, 0], [30 + 12.7, 25 - 12.7, 50], color: line)
            let turns = Int(e(0.45, 0.75) * 10)
            for k in 0..<turns {
                let z = 4 + Double(k) * 4.4
                seg([30 - 12.7, 25 + 12.7, z], [30 + 12.7, 25 - 12.7, z + 2.2], color: blue, width: 1.5, opacity: f)
            }
            label("M36", at: [30, 25, 62], opacity: e(0.5, 0.56) * f)
            pen(at: [30 + 12.7, 25 - 12.7, 25], tapAt: 0.24)
        case .split:
            let gap = 14 * e(0.5, 0.75)
            box([0, 0, 0], [35, 50, 30], opacity: 1)
            box([35 + gap, 0, 0], [35, 50, 30], top: soft.opacity(0.25))
            poly([[35 + gap / 2, -8, -5], [35 + gap / 2, 58, -5], [35 + gap / 2, 58, 40], [35 + gap / 2, -8, 40]],
                 fill: soft.opacity(0.3), stroke: blue, opacity: e(0.3, 0.36) * f * (1 - e(0.6, 0.7)))
            pen(at: [35, 25, 30], tapAt: 0.3)
        case .combine:
            let merge = e(0.45, 0.72)
            box([0, 0, 0], [45, 45, 30], top: soft.opacity(0.4 * merge))
            box([30 - 0 * merge, 15, 10], [40, 40, 30], top: soft.opacity(0.4), opacity: 1 - 0.3 * merge)
            pen(at: [20, 20, 30], tapAt: 0.2)
            pen(at: [50, 35, 40], tapAt: 0.38)
        case .scale:
            let k = 1 + 0.5 * e(0.42, 0.74)
            box([0, 0, 0], [40 * k, 30 * k, 25 * k], top: soft.opacity(0.35))
            arrow(from: [40 * k, 0, 25 * k], to: [40 * k + 12, 0, 25 * k + 10], opacity: e(0.34, 0.4) * f * (1 - e(0.8, 0.88)))
            label("× \(String(format: "%.1f", k))", at: [40 * k, 0, 25 * k + 22], opacity: e(0.45, 0.5) * f)
            pen(at: [20, 15, 25], tapAt: 0.24)
        case .copy:
            let dx = 50 * e(0.42, 0.74)
            box([0, 0, 0], [40, 40, 30], top: soft.opacity(0.3))
            if dx > 0.5 { box([dx, 0, 0], [40, 40, 30], top: soft.opacity(0.5), opacity: f) }
            pen(at: [20, 20, 30], tapAt: 0.24)
        case .draft:
            let tilt = 10 * e(0.45, 0.74)
            poly([[0, 50, 0], [70, 50, 0], [70 - tilt, 50 - tilt, 35], [tilt, 50 - tilt, 35]], fill: soft.opacity(0.35), stroke: line)
            poly([[70, 0, 0], [70, 50, 0], [70 - tilt, 50 - tilt, 35], [70 - tilt, tilt, 35]], fill: fill, stroke: line)
            poly([[tilt, tilt, 35], [70 - tilt, tilt, 35], [70 - tilt, 50 - tilt, 35], [tilt, 50 - tilt, 35]],
                 fill: Color.secondary.opacity(0.05), stroke: line)
            label("\(Int(tilt.rounded()))°", at: [70, 50, 40], opacity: e(0.5, 0.55) * f)
            pen(at: [35, 50, 15], tapAt: 0.24)
        case .offsetFace:
            let d = 20 * e(0.42, 0.72)
            box([0, 0, 0], [50 + d, 50, 30], side: soft.opacity(0.25 + 0.4 * e(0.22, 0.28) * f))
            arrow(from: [50 + d, 25, 15], to: [50 + d + 18, 25, 15], opacity: e(0.32, 0.38) * f * (1 - e(0.8, 0.88)))
            label("\(Int(d.rounded())) mm", at: [50 + d, 0, 42], opacity: e(0.45, 0.5) * f)
            pen(at: [50, 25, 15], tapAt: 0.24)
        case .delete:
            box([0, 0, 0], [50, 40, 30], top: soft.opacity(0.4 * e(0.2, 0.26)), opacity: 1 - e(0.45, 0.65) * f)
            pen(at: [25, 20, 30], tapAt: 0.24)
        case .insert:
            let drop = 40 * (1 - e(0.3, 0.6))
            poly([[0, 0, 0], [70, 0, 0], [70, 50, 0], [0, 50, 0]], fill: Color.secondary.opacity(0.05), stroke: line.opacity(0.4))
            box([15, 10, drop], [40, 30, 25], top: soft.opacity(0.4), opacity: e(0.2, 0.3) * f)
        case .view:
            let turn = e(0.3, 0.7) * .pi / 3
            let c = cos(turn), sn = sin(turn)
            func rot(_ v: SIMD3<Double>) -> SIMD3<Double> { [25 + (v.x - 25) * c - (v.y - 25) * sn, 25 + (v.x - 25) * sn + (v.y - 25) * c, v.z] }
            let corners: [SIMD3<Double>] = [[0, 0, 0], [50, 0, 0], [50, 50, 0], [0, 50, 0]]
            poly(corners.map(rot), fill: fill, stroke: line)
            poly(corners.map { rot($0 + [0, 0, 30]) }, fill: soft.opacity(0.3), stroke: line)
            for q in corners { seg(rot(q), rot(q + [0, 0, 30]), color: line) }
        case .generic:
            box([0, 0, 0], [60, 45, 30], top: soft.opacity(0.15 + 0.5 * e(0.24, 0.3) * f))
            arrow(from: [30, 22, 30], to: [30, 22, 30 + 25 * e(0.4, 0.7)], opacity: e(0.36, 0.42) * f * (1 - e(0.8, 0.88)))
            pen(at: [30, 22, 30], tapAt: 0.26)
        case .sketchLine, .sketchRect, .sketchCircle, .sketchArc, .sketchPolygon, .sketchSlot, .sketchSpline,
             .sketchTrim, .sketchOffset, .sketchConstraint, .sketchDimension, .sketchImage:
            Sketch2D(drawing: self).draw(scene)
        case .named(let key):
            if key.hasPrefix("s.") {
                Sketch2D(drawing: self).drawNamed(key)
            } else {
                drawNamed(key)
            }
        case .move:
            let dx = 40 * e(0.42, 0.74)
            box([0, 0, 0], [40, 40, 30], opacity: 0.25 * e(0.42, 0.5))
            box([dx, 0, 0], [40, 40, 30], top: soft.opacity(0.2 + 0.4 * e(0.24, 0.3) * f), opacity: f)
            arrow(from: [dx + 40, 20, 15], to: [dx + 62, 20, 15], opacity: e(0.32, 0.38) * f * (1 - e(0.8, 0.88)))
            label("\(Int(dx.rounded())) mm", at: [dx + 20, 0, 44], opacity: e(0.44, 0.5) * f)
            pen(at: [20, 20, 30], tapAt: 0.26)
        }
    }
}

// MARK: Skizzen-Szenen (Draufsicht)

struct Sketch2D {
    let drawing: GuideDrawing
    var t: Double { drawing.t }
    var context: GraphicsContext { drawing.context }

    func q(_ x: Double, _ y: Double) -> CGPoint {
        let s = min(drawing.size.width, drawing.size.height) / 130
        return CGPoint(x: drawing.size.width / 2 + x * s, y: drawing.size.height / 2 - y * s)
    }

    func stroke(_ path: Path, _ color: Color, _ width: Double = 2.2, dash: [CGFloat] = [], opacity: Double = 1) {
        var c = context
        c.opacity = opacity
        c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
    }

    func polyline(_ points: [(Double, Double)], progress: Double, closed: Bool = false) -> Path {
        var path = Path()
        guard points.count > 1 else { return path }
        var all = points
        if closed { all.append(points[0]) }
        var lengths: [Double] = [0]
        for k in 1..<all.count { lengths.append(lengths[k - 1] + hypot(all[k].0 - all[k - 1].0, all[k].1 - all[k - 1].1)) }
        let target = (lengths.last ?? 0) * progress
        path.move(to: q(all[0].0, all[0].1))
        for k in 1..<all.count {
            if lengths[k] <= target {
                path.addLine(to: q(all[k].0, all[k].1))
            } else {
                let part = (target - lengths[k - 1]) / max(lengths[k] - lengths[k - 1], 1e-9)
                path.addLine(to: q(all[k - 1].0 + (all[k].0 - all[k - 1].0) * part, all[k - 1].1 + (all[k].1 - all[k - 1].1) * part))
                break
            }
        }
        return path
    }

    /// Stift in der Draufsicht, Spitze bei (x, y)
    func pen(_ x: Double, _ y: Double, opacity: Double) {
        guard opacity > 0.01 else { return }
        GuideDrawing.drawPen(context, tip: q(x, y), opacity: opacity)
    }

    func grid() {
        var path = Path()
        for k in -5...5 {
            path.move(to: q(Double(k) * 12, -60)); path.addLine(to: q(Double(k) * 12, 60))
            path.move(to: q(-60, Double(k) * 12)); path.addLine(to: q(60, Double(k) * 12))
        }
        stroke(path, Color.secondary.opacity(0.12), 0.5)
    }

    func badge(_ text: String, _ x: Double, _ y: Double, opacity: Double) {
        guard opacity > 0.01 else { return }
        var c = context
        c.opacity = opacity
        let resolved = c.resolve(Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white))
        let s = resolved.measure(in: CGSize(width: 200, height: 40))
        let p = q(x, y)
        GuideDrawing.drawTag(c, rect: CGRect(x: p.x - s.width / 2 - 6, y: p.y - s.height / 2 - 3, width: s.width + 12,
                                             height: s.height + 6), radius: 6, color: drawing.blue)
        c.draw(resolved, at: p)
    }

    func draw(_ scene: GuideScene) {
        let f = drawing.fade
        let e = drawing.e
        let blue = drawing.blue
        grid()
        let draw = e(0.28, 0.72)
        let penOn = e(0.08, 0.2) * (1 - e(0.76, 0.86))
        switch scene {
        case .sketchLine:
            let pts: [(Double, Double)] = [(-40, -25), (35, -25), (35, 25), (-40, 25)]
            stroke(polyline(pts, progress: draw, closed: true), blue, opacity: f)
            for p in pts { context.fill(Path(ellipseIn: CGRect(origin: q(p.0, p.1), size: .zero).insetBy(dx: -3, dy: -3)), with: .color(blue)) }
            let tip = tipOf(pts, progress: draw, closed: true)
            pen(tip.0, tip.1, opacity: penOn)
        case .sketchRect:
            let w = 80 * draw, h = 50 * draw
            var path = Path()
            path.addRect(CGRect(x: q(-40, -25 + h).x, y: q(-40, -25 + h).y, width: q(-40 + w, 0).x - q(-40, 0).x,
                                height: q(0, -25).y - q(0, -25 + h).y))
            stroke(path, blue, opacity: f)
            badge("\(Int(w.rounded())) × \(Int(h.rounded()))", -40 + w / 2, -25 + h + 9, opacity: e(0.3, 0.36) * f)
            pen(-40 + w, -25 + h, opacity: penOn)
        case .sketchCircle:
            let r = 32 * draw
            let c = q(0, 0), edge = q(r, 0)
            let rr = edge.x - c.x
            stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr)), blue, opacity: f)
            stroke(polyline([(0, 0), (r, 0)], progress: 1), blue.opacity(0.6), 1.2, dash: [4, 3], opacity: f)
            badge("R \(Int(r.rounded()))", r / 2, 8, opacity: e(0.32, 0.38) * f)
            pen(r, 0, opacity: penOn)
        case .sketchArc:
            var pts: [(Double, Double)] = []
            for k in 0...24 {
                let a = Double.pi - Double(k) / 24 * .pi
                pts.append((cos(a) * 40, sin(a) * 30 * e(0.5, 0.75) - 10))
            }
            let reach = e(0.15, 0.45)
            stroke(polyline([(-40, -10), (40, -10)], progress: reach), blue.opacity(0.35), 1.2, dash: [4, 3], opacity: (1 - e(0.5, 0.6)) * f)
            stroke(polyline(pts, progress: 1), blue, opacity: e(0.48, 0.52) * f)
            pen(e(0.5, 0.75) > 0 ? 0 : -40 + 80 * reach, e(0.5, 0.75) > 0 ? 30 * e(0.5, 0.75) - 10 : -10, opacity: penOn)
        case .sketchPolygon:
            let r = 34 * draw
            var pts: [(Double, Double)] = []
            for k in 0..<6 {
                let a = Double(k) / 6 * 2 * .pi + .pi / 6
                pts.append((cos(a) * r, sin(a) * r))
            }
            stroke(polyline(pts, progress: 1, closed: true), blue, opacity: f)
            badge("6 Ecken", 0, -r - 10, opacity: e(0.4, 0.46) * f)
            pen(pts[0].0, pts[0].1, opacity: penOn)
        case .sketchSlot:
            let len = 60 * e(0.25, 0.5), w = 24 * e(0.5, 0.72)
            var pts: [(Double, Double)] = [(-30, w / 2), (-30 + len, w / 2)]
            for k in 0...12 { let a = Double.pi / 2 - Double(k) / 12 * .pi; pts.append((-30 + len + cos(a) * w / 2, sin(a) * w / 2)) }
            pts.append((-30, -w / 2))
            for k in 0...12 { let a = -Double.pi / 2 - Double(k) / 12 * .pi; pts.append((-30 + cos(a) * w / 2, sin(a) * w / 2)) }
            stroke(polyline(pts, progress: 1), blue, opacity: f)
            pen(-30 + len, w / 2, opacity: penOn)
        case .sketchSpline:
            var pts: [(Double, Double)] = []
            for k in 0...40 {
                let x = -45 + Double(k) / 40 * 90
                pts.append((x, sin(x / 14) * 20))
            }
            stroke(polyline(pts, progress: draw), blue, opacity: f)
            for k in stride(from: 0, through: 40, by: 10) where Double(k) / 40 <= draw + 0.01 {
                let p = q(pts[k].0, pts[k].1)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(blue))
            }
            let tip = tipOf(pts, progress: draw, closed: false)
            pen(tip.0, tip.1, opacity: penOn)
        case .sketchTrim:
            let gone = e(0.32, 0.45) * f
            stroke(polyline([(-45, 0), (20, 0)], progress: 1), Color.secondary)
            stroke(polyline([(20, 0), (45, 0)], progress: 1), Color.secondary, opacity: 1 - gone)
            stroke(polyline([(-15, -35), (-15, 35)], progress: 1), Color.secondary)
            stroke(polyline([(20, -35), (20, 35)], progress: 1), Color.secondary)
            stroke(polyline([(20, 0), (45, 0)], progress: 1), Color.red.opacity(0.8), 3, opacity: e(0.24, 0.3) * (1 - gone))
            pen(34, 0, opacity: penOn)
        case .sketchOffset:
            let d = 12 * e(0.4, 0.72)
            stroke(polyline([(-30, -20), (30, -20), (30, 20), (-30, 20)], progress: 1, closed: true), Color.secondary)
            stroke(polyline([(-30 - d, -20 - d), (30 + d, -20 - d), (30 + d, 20 + d), (-30 - d, 20 + d)], progress: 1, closed: true),
                   blue, opacity: e(0.36, 0.42) * f)
            badge("\(Int(d.rounded())) mm", 30 + d + 6, 0, opacity: e(0.45, 0.5) * f)
            pen(30, 0, opacity: penOn)
        case .sketchConstraint:
            let snap = e(0.45, 0.65)
            stroke(polyline([(-40, -20), (40, -20)], progress: 1), e(0.18, 0.24) > 0 ? blue : Color.secondary)
            let tilt = 14 * (1 - snap)
            stroke(polyline([(-40, 10 - tilt), (40, 10 + tilt)], progress: 1), e(0.36, 0.4) > 0 ? blue : Color.secondary)
            badge("∥", 0, 28, opacity: e(0.6, 0.66) * f)
            pen(e(0.3, 0.32) > 0 ? 20 : -20, e(0.3, 0.32) > 0 ? 10 + tilt * 0.5 : -20, opacity: penOn)
        case .sketchDimension:
            stroke(polyline([(-35, -10), (35, -10)], progress: 1), Color.secondary)
            let up = 22 * e(0.35, 0.55)
            stroke(polyline([(-35, -10), (-35, -6 + up)], progress: 1), blue, 1.2, opacity: e(0.3, 0.36) * f)
            stroke(polyline([(35, -10), (35, -6 + up)], progress: 1), blue, 1.2, opacity: e(0.3, 0.36) * f)
            stroke(polyline([(-35, -10 + up), (35, -10 + up)], progress: 1), blue, 1.5, opacity: e(0.3, 0.36) * f)
            badge(e(0.62, 0.66) > 0 ? "80 mm" : "70 mm", 0, -10 + up + 8, opacity: e(0.4, 0.46) * f)
            pen(0, -10 + up, opacity: penOn)
        case .sketchImage:
            var c = context
            c.opacity = e(0.15, 0.3)
            let a = q(-45, 35), b = q(45, -35)
            c.fill(Path(roundedRect: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y), cornerRadius: 6),
                   with: .color(Color.orange.opacity(0.25)))
            stroke(polyline([(-30, -20), (30, -20)], progress: e(0.35, 0.5)), blue, 2, opacity: f)
            badge("100 mm", 0, -10, opacity: e(0.5, 0.56) * f)
            stroke(polyline([(-30, 20), (0, 28), (30, 20)], progress: e(0.6, 0.8)), blue, 2.2, opacity: f)
            pen(e(0.5, 0.6) > 0 ? 30 : -30, e(0.5, 0.6) > 0 ? 20 : -20, opacity: penOn)
        default:
            break
        }
    }

    func tipOf(_ points: [(Double, Double)], progress: Double, closed: Bool) -> (Double, Double) {
        var all = points
        if closed { all.append(points[0]) }
        var lengths: [Double] = [0]
        for k in 1..<all.count { lengths.append(lengths[k - 1] + hypot(all[k].0 - all[k - 1].0, all[k].1 - all[k - 1].1)) }
        let target = (lengths.last ?? 0) * progress
        for k in 1..<all.count where lengths[k] >= target {
            let part = (target - lengths[k - 1]) / max(lengths[k] - lengths[k - 1], 1e-9)
            return (all[k - 1].0 + (all[k].0 - all[k - 1].0) * part, all[k - 1].1 + (all[k].1 - all[k - 1].1) * part)
        }
        return all.last ?? (0, 0)
    }
}
