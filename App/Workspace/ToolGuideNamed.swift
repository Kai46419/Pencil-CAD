import SwiftUI
import simd

// Build 148 (Kai: „Viele Erklär-Animationen sind dieselben“): Jedes Werkzeug der Menüs bekommt seine eigene
// Animation. Hier die Zuordnung (Werkzeug → Szene + drei Schritte) und alle Szenen der 3D-Werkzeuge; die Szenen der
// Skizzenwerkzeuge (Draufsicht) stehen in ToolGuideSketch.swift. Gleich bleiben nur dieselben Werkzeuge an zwei
// Stellen (z. B. „Extrudieren“ im Menü ERSTELLEN und im Menü AUSWAHL).

extension ToolGuides {
    /// Eigene Szene je Werkzeug; nil = die älteren Szenen bzw. Stichwort-Regeln in ToolGuide.swift entscheiden.
    static func namedGuide(_ item: TopMenuItem) -> ToolGuide? {
        func n(_ key: String, _ a: String, _ b: String, _ c: String) -> ToolGuide {
            ToolGuide(scene: .named(key), steps: [a, b, c])
        }
        func x(_ scene: GuideScene, _ a: String, _ b: String, _ c: String) -> ToolGuide {
            ToolGuide(scene: scene, steps: [a, b, c])
        }
        let id = item.id

        // MARK: Skizze – Bedingungen
        if item.category == .constrain {
            switch id {
            case "Parallel":
                return x(.sketchConstraint, "Erste Linie antippen", "Zweite Linie antippen", "Sie dreht sich parallel zur ersten")
            case "Kollinear":
                return n("s.cCollinear", "Erste Linie antippen", "Zweite Linie antippen", "Beide liegen auf einer gemeinsamen Geraden")
            case "Senkrecht":
                return n("s.cPerp", "Erste Linie antippen", "Zweite Linie antippen", "Sie stehen im rechten Winkel")
            case "Tangential":
                return n("s.cTangent", "Kreis oder Bogen antippen", "Linie (oder zweite Kurve) antippen", "Sie berühren sich ohne Knick")
            case "Zusammenfallend":
                return n("s.cCoincident", "Ersten Punkt antippen", "Zweiten Punkt oder eine Kurve antippen", "Der Punkt springt darauf und bleibt dort")
            case "Mittelpunkt":
                return n("s.cMidpoint", "Punkt antippen", "Linie antippen", "Der Punkt sitzt auf ihrer Mitte")
            case "Konzentrisch":
                return n("s.cConcentric", "Ersten Kreis antippen", "Zweiten Kreis antippen", "Beide haben denselben Mittelpunkt")
            case "Horizontal/Vertikal":
                return n("s.cHV", "Schräge Linie antippen", "Sie wird waagerecht oder senkrecht – je nachdem, was näher liegt", "Auch für zwei Punkte möglich")
            case "Gleich":
                return n("s.cEqual", "Erste Linie (oder Kreis) antippen", "Zweite antippen", "Beide sind gleich lang bzw. gleich groß")
            case "Gleicher Winkel":
                return n("s.cEqualAngle", "Erste Linie antippen", "Zweite Linie antippen", "Beide Winkel sind gleich")
            case "Symmetrien":
                return n("s.cSymmetric", "Zwei Elemente antippen", "Mittellinie antippen", "Sie liegen gespiegelt zur Linie")
            case "Verankern":
                return n("s.cLock", "Punkt oder Kurve antippen", "Er ist verankert (Schloss)", "Beim Ziehen an anderen Teilen bleibt er stehen")
            case "dim":
                return x(.sketchDimension, "Linie oder zwei Punkte antippen", "Maß an die Seite ziehen", "Wert eintippen – die Form passt sich an")
            case "detach":
                return n("s.detach", "Gemeinsamen Punkt antippen", "Die Verbindung wird gelöst", "Beide Enden lassen sich einzeln ziehen")
            case "showBadges":
                return n("s.showBadges", "Antippen blendet die Bedingungs-Symbole ein", "Nochmal antippen blendet sie aus", "Die Bedingungen selbst bleiben erhalten")
            case "showDims":
                return n("s.showDims", "Antippen blendet alle Maße ein", "Nochmal antippen blendet sie aus", "Die Maße gelten weiter")
            default:
                break
            }
        }

        // MARK: Skizze – Werkzeuge und Varianten
        if id.hasPrefix("item.") {
            if id.hasPrefix("item.Beschneiden") {
                return x(.sketchTrim, "Überstehendes Stück antippen", "Es verschwindet bis zum nächsten Schnittpunkt", "Weitere antippen oder fertig")
            }
            if id.hasPrefix("item.Teilen an Punkt") {
                return n("s.splitAt", "Stelle auf der Kurve antippen", "Sie wird dort in zwei Stücke geteilt", "Beide Stücke lassen sich einzeln wählen")
            }
            if id.hasPrefix("item.Unterbrechen") {
                return n("s.break", "Ersten Punkt auf der Kurve antippen", "Zweiten Punkt antippen", "Das Stück dazwischen fällt weg")
            }
            if id.hasPrefix("item.Verlängern") {
                return n("s.extend", "Linienende antippen", "Es wächst bis zur nächsten Kurve", "Passt nichts, bleibt es unverändert")
            }
            if id.hasPrefix("item.Spline.Kontrollpunkte") {
                return n("s.splineControl", "Kontrollpunkte nacheinander antippen", "Die Kurve läuft weich zwischen ihnen", "Punkte ziehen formt die Kurve")
            }
            if id.hasPrefix("item.Spline") {
                return x(.sketchSpline, "Punkte nacheinander antippen", "Die Kurve läuft genau durch jeden Punkt", "Ende antippen oder auf den Start schließen")
            }
        }
        switch id {
        case "sketch.finish":
            return n("s.finish", "Fertig antippen", "Die Skizze wird geschlossen, Bereiche sind gefüllt", "Zurück in 3D: extrudieren, drehen …")
        case "sketch.select", "sketch.Auswählen":
            return n("s.select", "Element antippen – es wird blau", "Ziehen verschiebt, Eckpunkte ziehen verformt", "Ins Leere tippen wählt ab")
        case "select.box":
            return n("s.selBox", "Ins Leere tippen und ziehen", "Nach rechts: alles im Rahmen. Nach links: alles Berührte", "Loslassen wählt aus")
        case "select.lasso":
            return n("s.selLasso", "Ins Leere tippen und frei umfahren", "Alles Umschlossene wird gewählt", "Loslassen – verschieben oder löschen")
        case "sketch.rectangle", "rect.Diagonal":
            return x(.sketchRect, "Ersten Eckpunkt antippen", "Zur gegenüberliegenden Ecke ziehen", "Loslassen oder Maße eintippen")
        case "rect.Mitte":
            return n("s.rectCenter", "Mittelpunkt antippen", "Zur Ecke ziehen – wächst nach allen Seiten", "Loslassen oder Maße eintippen")
        case "rect.3 Punkte":
            return n("s.rect3", "Erste Ecke antippen", "Zweite Ecke antippen – die Kante darf schräg sein", "Breite quer dazu aufziehen")
        case "rect.Abgerundet":
            return n("s.rectRound", "Rechteck diagonal aufziehen", "Eckenradius ziehen oder eintippen", "Alle vier Ecken sind gleich gerundet")
        case "sketch.circle", "circle.Mittelpunkt":
            return x(.sketchCircle, "Mittelpunkt antippen", "Radius ziehen oder eintippen", "Fertig")
        case "circle.2 Punkte":
            return n("s.circle2", "Ersten Punkt auf dem Kreis antippen", "Zum gegenüberliegenden Punkt ziehen", "Der Abstand ist der Durchmesser")
        case "circle.3 Punkte":
            return n("s.circle3", "Ersten Punkt antippen", "Zweiten und dritten Punkt antippen", "Der Kreis geht durch alle drei")
        case "circle.2 Tangenten":
            return n("s.circleTT", "Erste Linie antippen", "Zweite Linie antippen", "Radius ziehen – der Kreis berührt beide")
        case "circle.3 Tangenten":
            return n("s.circleTTT", "Erste Linie antippen", "Zweite und dritte antippen", "Der Kreis berührt alle drei")
        case "sketch.arc", "arc.3 Punkte":
            return x(.sketchArc, "Startpunkt antippen", "Endpunkt antippen", "Wölbung aufziehen")
        case "arc.Mittelpunkt":
            return n("s.arcCenter", "Mittelpunkt antippen", "Startpunkt antippen – das ist der Radius", "Winkel aufziehen")
        case "arc.Tangential":
            return n("s.arcTangent", "Ende einer Linie antippen", "Bogen aufziehen – er schließt ohne Knick an", "Loslassen am Endpunkt")
        case "sketch.polygon", "polygon.Ecke":
            return n("s.polyIn", "Mittelpunkt antippen", "Bis zur Ecke ziehen (Umkreis)", "Eckenzahl rechts einstellen")
        case "polygon.Kante":
            return n("s.polyOut", "Mittelpunkt antippen", "Bis zur Kantenmitte ziehen (Inkreis, Schlüsselweite)", "Eckenzahl rechts einstellen")
        case "sketch.slot", "slot.Mitte zu Mitte":
            return x(.sketchSlot, "Mitte des ersten Bogens antippen", "Zur Mitte des zweiten ziehen", "Breite aufziehen")
        case "slot.Gesamt":
            return n("s.slotOverall", "Äußerstes Ende antippen", "Zum anderen Ende ziehen – das ist die Gesamtlänge", "Breite aufziehen")
        case "slot.Mittelpunkt":
            return n("s.slotCenter", "Mitte des Langlochs antippen", "Halbe Länge ziehen – wächst nach beiden Seiten", "Breite aufziehen")
        case "sketch.spline":
            return x(.sketchSpline, "Punkte nacheinander antippen", "Die Kurve läuft genau durch jeden Punkt", "Ende antippen oder auf den Start schließen")
        case "spline.Punkte":
            return n("s.splinePoints", "Antippen setzt einen Punkt", "Nach jedem Punkt wächst die Kurve weiter", "Auf den Start tippen schließt sie")
        case "spline.Freihand":
            return n("s.splineFreehand", "Mit dem Stift frei zeichnen", "Loslassen", "Der Strich wird eine glatte Spline")
        case "spline.Punkt einfügen":
            return n("s.splineInsert", "Vorhandene Spline antippen", "Dort entsteht ein neuer Punkt", "Punkt ziehen formt die Kurve")
        case "sketch.Ellipse":
            return n("s.ellipse", "Mittelpunkt antippen", "Lange Achse ziehen", "Kurze Achse aufziehen")
        case "sketch.Punkt":
            return n("s.point", "Stelle antippen", "Ein Punkt entsteht – zum Fangen und Bemaßen", "Weitere antippen")
        case "sketch.Text":
            return n("s.text", "Stelle antippen", "Text eintippen, Schrift und Höhe wählen", "Die Buchstaben sind Bereiche zum Extrudieren")
        case "sketch.construction":
            return n("s.construction", "Linie wählen", "Konstruktion antippen – sie wird gestrichelt", "Hilfslinien zählen nicht zum Bereich")
        case "sketch.cut":
            return x(.sketchTrim, "Überstehendes Stück antippen", "Es verschwindet bis zum nächsten Schnittpunkt", "Weitere antippen oder fertig")
        case "sketch.Kante versetzen":
            return x(.sketchOffset, "Kurve oder Umriss antippen", "Abstand ziehen oder eintippen", "Fertig – parallele Kopie")
        case "sketch.Abrunden":
            return n("s.fillet", "Ecke antippen", "Radius ziehen oder eintippen", "Die Ecke ist gerundet")
        case "sketch.Fase":
            return n("s.chamfer", "Ecke antippen", "Abstand ziehen oder eintippen", "Die Ecke ist schräg abgeschnitten")
        case "sketch.Skalieren":
            return n("s.scale", "Form wählen", "Festpunkt antippen", "Faktor ziehen oder eintippen")
        case "sketch.bridge":
            return n("s.bridge", "Erste Kurve wählen", "Zweite Kurve wählen", "Kurvenbrücke verbindet die Enden weich")
        case "sketch.delete":
            return n("s.delete", "Element wählen", "Löschen antippen", "Weg – Rückgängig holt es zurück")
        case "sketch.Spiegeln":
            return n("s.mirror", "Form wählen", "Spiegellinie antippen", "Gespiegelte Kopie entsteht")
        case "sketch.Kreismuster":
            return n("s.circPattern", "Form wählen", "Drehpunkt antippen", "Anzahl eintippen – Kopien im Kreis")
        case "sketch.Rechteckmuster":
            return n("s.rectPattern", "Form wählen", "Anzahl und Abstand je Richtung", "Kopien im Raster")
        case "sketch.shapes":
            return n("s.shapes", "Form in der Liste antippen", "Sie landet in der Skizze", "Größe ziehen oder Maße eintippen")
        case "sketch.Projizieren":
            return n("s.project", "Kante oder Fläche des Körpers antippen", "Ihr Umriss erscheint als Bezugslinie", "Daran fangen, bemaßen, weiterzeichnen")
        case "sketch.sectionCurve":
            return n("s.sectionCurve", "Schnittkurve antippen", "Wo die Skizzenebene den Körper schneidet, entstehen Linien", "Als Bezug zum Weiterzeichnen")
        case "sketch.image":
            return x(.sketchImage, "Foto aus dem Album wählen", "Zwei Punkte antippen, echtes Maß eingeben", "Maßstabsgetreu nachzeichnen")
        case "sketch.imageFile":
            return n("s.imageFile", "Datei wählen (PNG, JPEG, PDF)", "Das Bild liegt auf der Skizzenebene", "Zwei Punkte antippen, echtes Maß eingeben")
        case "sketch.camera":
            return n("s.camera", "Vorlage möglichst gerade fotografieren", "Das Foto liegt auf der Skizzenebene", "Kalibrieren und nachzeichnen")
        case "sketch.Messen":
            return n("s.measure", "Erstes Element antippen", "Zweites antippen", "Abstand ablesen – es ändert nichts")
        case "sketch.section":
            return n("sketchSection", "Schnittansicht einschalten", "Alles vor der Skizzenebene wird ausgeblendet", "Die Skizze im Inneren liegt frei – nochmal antippen: aus")
        case "sketch.view3D":
            return n("sketchView3D", "3D-Ansicht antippen – die Skizze kippt schräg", "Ein Finger dreht, der Stift zeichnet weiter auf der Ebene",
                     "„Normal zu Skizze“ stellt wieder gerade")
        default:
            break
        }

        // MARK: Modell
        switch id {
        case "sketch.new", "sheet.sketch", "context.sketch":
            return n("newSketch", "Ebene oder ebene Fläche antippen", "Die Ansicht dreht sich davor – zeichnen", "Fertig: Bereiche lassen sich extrudieren")
        case "context.editSketch":
            return n("editSketch", "Skizze antippen", "Punkte und Maße ändern", "Fertig – der Körper baut sich neu auf")
        case "context.text":
            return n("text", "Fläche oder Ebene antippen", "Text eintippen", "Extrudieren macht ihn erhaben oder vertieft")
        case "thinExtrude":
            return n("thinExtrude", "Offene Linie oder Skizze antippen", "Wandstärke und Höhe einstellen", "OK – dünne Wand entlang der Linie")
        case "helix":
            return n("helix", "Kreis oder Achse wählen", "Steigung, Windungen und Querschnitt einstellen", "OK – Feder bzw. Spirale")
        case "frame":
            return n("frame", "Skizze mit Linien wählen", "Profil und Größe wählen (Rohr, Winkel …)", "OK – Stäbe mit Gehrung und Zuschnittliste")
        case "hole.tapped":
            return n("tappedHole", "Stelle auf einer Fläche antippen", "Gewindegröße wählen (M6, M8 …)", "OK – Kernloch mit Gewinde")
        case "offsetEdges", "context.offsetEdges":
            return n("offsetEdges", "Kanten einer Fläche antippen", "Abstand ziehen oder eintippen", "OK – versetzte Linien auf der Fläche")
        case "pressPull":
            return n("pressPull", "Fläche antippen", "Herausziehen oder hineindrücken", "OK – der Körper wächst oder schrumpft")
        case "replaceFace", "context.replaceFace":
            return n("replaceFace", "Fläche des Körpers antippen", "Zielfläche antippen", "OK – der Körper endet an der neuen Fläche")
        case "wrap", "context.wrap":
            return n("wrap", "Skizze wählen", "Runde Fläche antippen", "OK – aufgewickelt und geprägt")
        case "imprint", "context.imprint":
            return n("imprint", "Kanten oder Körper wählen", "Zielfläche antippen", "OK – der Umriss teilt die Fläche")
        case "mold":
            return n("mold", "Körper wählen", "Blockgröße und Spiel einstellen", "OK – Block mit dem Abdruck des Körpers")
        case "scaleSketch", "context.scaleSketch":
            return n("scaleSketch", "Skizze wählen", "Festpunkt antippen, Faktor ziehen", "OK – alle Maße wachsen mit")
        case "modify.sheetConvert", "sheetConvert":
            return n("sheetConvert", "Körper wählen", "Grundfläche antippen, Blechregel wählen", "OK – aus dem Körper wird ein Blechteil")
        case "translate", "context.translate":
            return n("translate", "Punkt am Körper antippen", "Zielpunkt antippen", "Der Körper springt Punkt auf Punkt")
        case "align":
            return n("align", "Fläche am bewegten Körper antippen", "Fläche am Ziel antippen", "Beide liegen bündig in einer Ebene")
        case "printCheck":
            return n("printCheck", "Druckprüfung starten", "Überhänge und dünne Wände werden rot", "Drehen oder Stützen einplanen")
        case "stress":
            return n("stress", "① Flächen antippen, an denen das Teil festsitzt (grün)", "② Kraftstelle antippen, Kraft und Material wählen",
                     "Berechnen – rot zeigt die Schwachstellen")
        case "motion":
            return n("motion", "Bewegten Körper und Achse wählen", "Bereich und Schritte eingeben", "Ergebnis: frei oder Kollision mit Winkel")
        case "joint":
            return n("joint", "Teil antippen, das sich bewegen soll", "Achse antippen: Scharnierkante, Bolzen oder Bohrung",
                     "OK – das Gelenk hält beide Teile beweglich zusammen")
        case "assembly":
            return n("assembly", "Regler eines Gelenks ziehen", "Alles, was daran hängt, bewegt sich mit",
                     "Rot = Kollision · OK übernimmt die Stellung")
        case "genBox":
            return n("genBox", "Länge, Breite und Höhe eingeben", "Fächer und Deckel wählen",
                     "OK – Box und Deckel liegen druckfertig nebeneinander")
        case "genSign":
            return n("genSign", "Text eintippen – bis zu drei Zeilen", "Vorlage oder eigene Maße, Form und Löcher wählen",
                     "Schrift erhaben, vertieft, bündig oder ausgeschnitten – dann OK")
        case "genSpacer":
            return n("genSpacer", "Art und Schraubengröße wählen – Loch und Außenmaß stehen dann schon", "Länge, Form und Senkung einstellen",
                     "OK – mit „Anzahl“ liegen mehrere Teile druckfertig nebeneinander")
        case "genSnapFit":
            return n("genSnapFit", "Art wählen: Schnapphaken oder Schwalbenschwanz", "Maße eingeben – links steht, wie stark der Haken gedehnt wird",
                     "OK – Teil und Gegenstück liegen druckfertig nebeneinander")
        case "genBearing":
            return n("genBearing", "Art wählen: Rollenlager oder Drehteller", "Bohrung, Außen-Ø, Höhe und Spiel eingeben",
                     "OK – drei Körper, die zusammen gedruckt werden")
        case "genSpring":
            return n("genSpring", "Art der Feder wählen", "Maße eingeben – links stehen Federrate und Federweg",
                     "OK – Zickzack und Spirale liegen flach und drucken ohne Stützen")
        case "genVent":
            return n("genVent", "Größe des Lüfters wählen", "Muster, Öffnung und Steg einstellen",
                     "OK – das Gitter liegt flach und druckt ohne Stützen")
        case "genPulley":
            return n("genPulley", "Profil und Zähnezahl wählen", "Riemenbreite, Borde, Bohrung und Nabe einstellen",
                     "OK – die Scheibe steht aufrecht, die Nabe oben")
        case "genHook":
            return n("genHook", "Weite der Öffnung, Lippe und Stärke eingeben", "Breite, Rückplatte und Schrauben wählen",
                     "OK – der Haken liegt auf der Seite, so wird gedruckt")
        case "genClip":
            return n("genClip", "Art wählen und den Durchmesser von Rohr oder Kabel eingeben", "Breite, Wand und Befestigung einstellen",
                     "OK – die Schelle liegt auf der Seite, so wird gedruckt")
        case "genKnob":
            return n("genKnob", "Form wählen, Durchmesser und Höhe eingeben", "Befestigung wählen: Mutter, Schraubenkopf, Loch oder D-Welle",
                     "OK – der Knauf liegt mit der Außenseite unten und druckt ohne Stützen")
        case "genPipe":
            return n("genPipe", "Für jedes Ende die Art wählen und das Maß des Gegenstücks eingeben", "Wand, Spiel und Konus einstellen",
                     "OK – der Verbinder steht aufrecht und druckt ohne Stützen")
        case "genHinge":
            return n("genHinge", "Länge, Blattbreite und Dicke eingeben", "Am Stück gedruckt oder mit Stift wählen",
                     "OK – das Scharnier liegt flach und druckt ohne Stützen")
        case "genGear":
            return n("genGear", "Modul und Zähnezahl eingeben", "Ein Rad, Radpaar oder Rad mit Zahnstange wählen",
                     "OK – die Räder liegen flach im richtigen Achsabstand")
        case "genGrille":
            return n("genGrille", "Form und Maße der Platte eingeben", "Muster wählen, Öffnung und Steg einstellen",
                     "OK – die Gitterplatte liegt flach und druckt ohne Stützen")
        case "genBin":
            return n("genBin", "Breite, Tiefe und Höhe eingeben", "Frontlippe, Schild und Stapelnasen wählen",
                     "OK – Kasten und Schild liegen druckfertig nebeneinander")
        case "closure":
            return n("closure", "Innen-Ø, Außen-Ø und Länge eingeben", "Verschluss wählen: Schraubdeckel, Bajonett, Steck-, Schnappdeckel oder Stopfen",
                     "OK – Rohr und passender Deckel liegen druckfertig nebeneinander")
        case "start.freeform":
            return n("startFreeform", "Grundform einfügen: Kugel, Mandel, Scheibe, Quader …",
                     "Mit dem Stift ein Viereck des Käfigs greifen und ziehen – der Körper folgt weich",
                     "OK: ein Körper aus exakten Flächen, eigenes Teil oder verschmolzen")
        case "start.ai":
            return n("startAI", "Beschreiben, was du brauchst – gern mit Foto oder Maßen", "Die KI baut Schritt für Schritt und misst nach",
                     "Es entsteht ein normaler Körper – weiterbearbeiten wie immer")
        case "start.guide":
            return n("startGuide", "Teil: Skizze → Extrudieren → Abrunden", "Blech, Baugruppe, KI und Belastung haben je einen eigenen Weg",
                     "Antippen öffnet die Kurzanleitung mit allen fünf")
        case "isolate", "context.isolate":
            return n("isolate", "Körper wählen", "Isolieren – alle anderen verschwinden", "Nochmal antippen zeigt wieder alles")
        case "insert.standard":
            return n("insStandard", "Normteil wählen (Schraube, Mutter, Lager)", "Größe wählen", "Es liegt als Körper im Modell")
        case "insert.catalog":
            return n("insCatalog", "Im Katalog suchen", "Teil als STEP laden", "Es wird direkt eingefügt")
        case "insert.template":
            return n("insTemplate", "Vorlage wählen (Gehäuse, Stirnrad)", "Maße eintippen", "Fertiger Körper zum Weiterbauen")
        case "insert.step":
            return n("insStep", "STEP-Datei wählen", "Jedes Teil wird ein eigener Körper", "Verschieben oder weiterbearbeiten")
        case "insert.mesh":
            return n("insMesh", "STL- oder 3MF-Datei wählen", "Sie kommt als Netz aus Dreiecken", "Mit NETZ bearbeiten oder Flächen erkennen")
        case "insert.vector":
            return n("insVector", "SVG- oder DXF-Datei wählen", "Die Linien werden eine Skizze", "Bereiche extrudieren")
        case "insert.image":
            return n("insImage", "Foto im Album antippen", "Zwei Punkte antippen, echtes Maß eingeben", "Das Bild liegt maßstabsgetreu als Vorlage")
        case "insert.imageFile":
            return n("insImageFile", "Bild oder PDF aus Dateien wählen", "Kalibrieren: zwei Punkte, echtes Maß", "Darauf nachkonstruieren")
        case "insert.camera":
            return n("insCamera", "Teil oder Skizze fotografieren", "Kalibrieren: zwei Punkte, echtes Maß", "Das Foto liegt als Vorlage im Modell")
        case "insert.fonts":
            return n("insFonts", "Schriftseite wählen, z. B. DaFont", "Schrift antippen und herunterladen",
                     "Sie steht im Textwerkzeug unter „Eigene Schriften“")
        case "insert.project":
            return n("insProject", "Anderes Projekt wählen", "Seine Körper werden kopiert", "Hier verschieben und weiterbauen")
        case "insert.variable":
            return n("insVariable", "Namen und Wert eingeben (b = 40)", "In Maßen „b“ statt der Zahl eintippen", "Wert ändern – alles passt sich an")
        case "meshSculpt":
            return n("meshSculpt", "Netzkörper wählen", "Mit dem Stift über die Fläche streichen", "Auftragen, abtragen, glätten")
        case "mesh.round":
            return n("meshRound", "Streifen der Rundung antippen", "Die Facetten werden als Zylinder erkannt", "Echte runde Fläche statt Dreiecke")
        case "visualize.Schattiert":
            return n("visShaded", "Antippen", "Flächen gefüllt, Kanten sichtbar", "Die normale Arbeitsansicht")
        case "visualize.Schattiert ohne Kanten":
            return n("visShadedPlain", "Antippen", "Die Kantenlinien verschwinden", "Gut für Bilder und runde Formen")
        case "visualize.Drahtgitter":
            return n("visWire", "Antippen", "Nur noch Kanten – auch die hinteren", "Gut, um Verdecktes anzutippen")
        case "visualize.Röntgen":
            return n("visXray", "Antippen", "Flächen werden durchsichtig", "Deckkraft rechts einstellbar")
        case "visualize.Verdeckte Kanten":
            return n("visHidden", "Antippen", "Hintere Kanten erscheinen gestrichelt", "Wie in einer technischen Zeichnung")
        case "visualize.Zebra":
            return n("visZebra", "Antippen", "Streifen laufen über die Flächen", "Knicke in den Streifen zeigen unsaubere Übergänge")
        case "visualize.ortho":
            return n("visOrtho", "Antippen", "Parallele Kanten bleiben parallel", "Nochmal antippen: Perspektive")
        case "visualize.color":
            return n("visColor", "Körper wählen", "Farbe oder Material antippen", "Der Körper übernimmt sie")
        case "visualize.drawing":
            return n("visDrawing", "Körper wählen", "Ansichten und Maße werden aufs Blatt gelegt", "Als PDF oder DXF teilen")
        case "visualize.assembly":
            return n("visAssembly", "Öffnen", "Explosion mit Positionsnummern und Stückliste", "Als PDF teilen")
        case "visualize.context":
            return n("visContext", "Einschalten", "Fläche oder Kante antippen", "Passende Werkzeuge erscheinen als Vorschlag")
        case "deselect", "context.clear":
            return n("deselect", "Antippen", "Alle Markierungen verschwinden", "Oder einfach ins Leere tippen")
        case "context.hideSketch":
            return n("hide", "Element wählen", "Ausblenden antippen", "In den Ebenen am Auge wieder einblenden")
        case "context.more":
            return n("allTools", "Antippen", "Alle Werkzeuge zur Auswahl erscheinen", "Eines antippen startet es")
        case "sheetBaseFlange":
            return n("sheetBase", "Geschlossenen Skizzenbereich antippen", "Er bekommt die Blechdicke der Regel", "OK – flaches Blechteil")
        case "sheetEdgeFlange":
            return n("sheetLasche", "Kante des Blechs antippen", "Länge und Winkel ziehen", "OK – Lasche mit Biegung")
        case "sheetContourFlange":
            return n("sheetProfil", "Offenes Profil (Linienzug) antippen", "Tiefe ziehen", "OK – das Profil wird als Blech gebogen")
        case "sheetKanten":
            return n("sheetKanten", "Mehrere Kanten antippen", "Höhe und Winkel einstellen", "OK – alle Kanten stehen auf einmal hoch")
        case "sheetBox":
            return n("sheetBox", "Länge, Breite, Höhe eintippen", "Der Kasten entsteht aus einem Blech", "OK – mit Ecken und Abwicklung")
        case "sheetPathFlange":
            return n("sheetPath", "Kanten als Pfad antippen (auch rund)", "Höhe ziehen", "OK – Flansch folgt dem Pfad")
        case "sheetHem":
            return n("sheetHem", "Kante antippen", "Art und Länge der Umkantung wählen", "OK – Kante ist umgelegt (kein scharfer Rand)")
        case "sheetFold":
            return n("sheetFold", "Linie auf dem Blech zeichnen bzw. wählen", "Winkel ziehen", "OK – das Blech knickt an der Linie")
        case "sheetPerforate":
            return n("sheetPerf", "Fläche antippen", "Lochgröße und Abstand einstellen", "OK – Lochbild über die Fläche")
        case "sheetUnfold":
            return n("sheetUnfold", "Feste Fläche antippen", "Biegungen wählen (oder alle)", "Das Blech liegt flach – Löcher einbringen")
        case "sheetRefold":
            return n("sheetRefold", "Wieder falten antippen", "Alle Biegungen klappen zurück", "Neue Löcher sitzen richtig")
        case "sheetFlatPattern":
            return n("sheetFlat", "Blechteil wählen", "Flachmuster mit Biegelinien entsteht", "Für Laser, DXF und Zeichnung")
        case "sheetRules":
            return n("sheetRules", "Dicke, Radius, K-Faktor eintippen", "Die Regel gilt für das Blechteil", "Abwicklung rechnet damit")
        case "sheetRuleList":
            return n("sheetRuleList", "Liste der Blechregeln öffnen", "Regel antippen (Stahl, Alu …)", "Neue Regeln anlegen")
        case "sheet.exportDXF":
            return n("sheetDXF", "Blechteil wählen", "Abwicklung wird gerechnet", "DXF-Datei teilen (Laser, Stanze)")
        case "sheet.flatDrawing":
            return n("sheetFlatDrawing", "Blechteil wählen", "Blatt mit Abwicklung, Maßen und Biegetabelle", "Als PDF teilen")
        case "box":
            return n("primBox", "Stelle auf Ebene oder Fläche antippen", "Grundfläche aufziehen, dann die Höhe", "OK – Quader (Maße auch eintippen)")
        case "cylinder":
            return n("primCylinder", "Mittelpunkt antippen", "Durchmesser ziehen, dann die Höhe", "OK – Zylinder")
        case "sphere":
            return n("primSphere", "Mittelpunkt antippen", "Durchmesser ziehen oder eintippen", "OK – Kugel")
        case "torus":
            return n("primTorus", "Mittelpunkt antippen", "Ringdurchmesser und Rohrdurchmesser einstellen", "OK – Torus (Ring)")
        case "cone":
            return n("primCone", "Mittelpunkt antippen", "Durchmesser unten, dann Höhe (oben auch stumpf)", "OK – Kegel")
        case "sheet.exportBendTable":
            return n("sheetBendTable", "Blechteil wählen", "Tabelle: Biegung, Winkel, Radius, Richtung", "Als CSV teilen")
        default:
            return nil
        }
    }
}

// MARK: Hilfen (3D und Bildschirm)

extension GuideDrawing {
    typealias V = SIMD3<Double>

    var red: Color { Color(red: 0.86, green: 0.2, blue: 0.18) }
    var orange: Color { Color.orange }
    var W: Double { Double(size.width) }
    var H: Double { Double(size.height) }

    func ring(_ c: V, _ r: Double, n: Int = 32) -> [V] {
        var pts: [V] = []
        for k in 0..<n {
            let a = Double(k) / Double(n) * 2 * Double.pi
            pts.append(V(c.x + cos(a) * r, c.y + sin(a) * r, c.z))
        }
        return pts
    }

    /// Stehender Zylinder (Mantel vorn + Deckel)
    func cyl(_ c: V, r: Double, h: Double, top: Color? = nil, opacity: Double = 1) {
        guard r > 0.2, h > 0.2, opacity > 0.005 else { return }
        var body: [V] = []
        let n = 16
        for k in 0...n {
            let a = -Double.pi / 4 + Double(k) / Double(n) * Double.pi
            body.append(V(c.x + cos(a) * r, c.y + sin(a) * r, c.z))
        }
        for k in 0...n {
            let a = 3 * Double.pi / 4 - Double(k) / Double(n) * Double.pi
            body.append(V(c.x + cos(a) * r, c.y + sin(a) * r, c.z + h))
        }
        poly(body, fill: fill, stroke: line, opacity: opacity)
        poly(ring(V(c.x, c.y, c.z + h), r), fill: top ?? Color.secondary.opacity(0.05), stroke: line, opacity: opacity)
    }

    /// Linienzug im Raum, anteilig gezeichnet
    func path3(_ pts: [V], progress: Double = 1, closed: Bool = false, color: Color, width: Double = 2,
               dash: [CGFloat] = [], opacity: Double = 1) {
        guard pts.count > 1, progress > 0.001, opacity > 0.005 else { return }
        var all = pts
        if closed { all.append(pts[0]) }
        var lengths: [Double] = [0]
        for k in 1..<all.count { lengths.append(lengths[k - 1] + simd_distance(all[k], all[k - 1])) }
        let target = (lengths.last ?? 0) * min(max(progress, 0), 1)
        var path = Path()
        path.move(to: p(all[0].x, all[0].y, all[0].z))
        for k in 1..<all.count {
            if lengths[k] <= target + 1e-9 {
                path.addLine(to: p(all[k].x, all[k].y, all[k].z))
            } else {
                let part = (target - lengths[k - 1]) / max(lengths[k] - lengths[k - 1], 1e-9)
                let m = all[k - 1] + (all[k] - all[k - 1]) * part
                path.addLine(to: p(m.x, m.y, m.z))
                break
            }
        }
        var c = context
        c.opacity = opacity
        c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
    }

    /// Blechstreifen, an der Kante a–b angelenkt: Länge len, waagerechte Richtung out, um angle hochgeklappt
    func flap(_ a: V, _ b: V, out: V, len: Double, angle: Double, color: Color? = nil, opacity: Double = 1) {
        guard len > 0.3, opacity > 0.005 else { return }
        let flat = cos(angle) * len
        let d: V = V(out.x * flat, out.y * flat, sin(angle) * len)
        let a2: V = a + d, b2: V = b + d
        poly([a, b, b2, a2], fill: color ?? soft.opacity(0.45), stroke: line, opacity: opacity)
    }

    // Bildschirm (Anteile der Fläche)

    func sp(_ fx: Double, _ fy: Double) -> CGPoint { CGPoint(x: W * fx, y: H * fy) }

    func sr(_ fx: Double, _ fy: Double, _ fw: Double, _ fh: Double) -> CGRect {
        CGRect(x: W * fx, y: H * fy, width: W * fw, height: H * fh)
    }

    func srect(_ rect: CGRect, fill color: Color? = nil, stroke: Color? = nil, radius: Double = 0, width: Double = 1.2,
               opacity: Double = 1) {
        guard opacity > 0.005 else { return }
        var c = context
        c.opacity = opacity
        let path = Path(roundedRect: rect, cornerRadius: radius)
        if let color { c.fill(path, with: .color(color)) }
        if let stroke { c.stroke(path, with: .color(stroke), lineWidth: width) }
    }

    func paper(_ rect: CGRect, opacity: Double) {
        srect(rect, fill: Color(.systemBackground), stroke: line, radius: 6, opacity: opacity)
    }

    func sline(_ a: CGPoint, _ b: CGPoint, color: Color, width: Double = 1.5, dash: [CGFloat] = [], opacity: Double = 1) {
        guard opacity > 0.005 else { return }
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        var c = context
        c.opacity = opacity
        c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dash))
    }

    func sarrow(from a: CGPoint, to b: CGPoint, opacity: Double) {
        guard opacity > 0.005 else { return }
        sline(a, b, color: blue, width: 2.5, opacity: opacity)
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
        let len = max(hypot(dx, dy), 1e-6)
        let ux = dx / len, uy = dy / len
        var head = Path()
        head.move(to: CGPoint(x: Double(b.x) + ux * 6, y: Double(b.y) + uy * 6))
        head.addLine(to: CGPoint(x: Double(b.x) - ux * 6 - uy * 6, y: Double(b.y) - uy * 6 + ux * 6))
        head.addLine(to: CGPoint(x: Double(b.x) - ux * 6 + uy * 6, y: Double(b.y) - uy * 6 - ux * 6))
        head.closeSubpath()
        var c = context
        c.opacity = opacity
        c.fill(head, with: .color(blue))
    }

    func text(_ s: String, at q: CGPoint, size: Double = 11, weight: Font.Weight = .regular, color: Color = .primary,
              anchor: UnitPoint = .center, opacity: Double = 1) {
        guard opacity > 0.005 else { return }
        var c = context
        c.opacity = opacity
        let resolved = c.resolve(Text(s).font(.system(size: size, weight: weight)).foregroundStyle(color))
        c.draw(resolved, at: q, anchor: anchor)
    }

    func pill(_ s: String, at q: CGPoint, color: Color? = nil, opacity: Double) {
        guard opacity > 0.005 else { return }
        var c = context
        c.opacity = opacity
        let resolved = c.resolve(Text(s).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white))
        let m = resolved.measure(in: CGSize(width: 240, height: 40))
        let rect = CGRect(x: q.x - m.width / 2 - 7, y: q.y - m.height / 2 - 3, width: m.width + 14, height: m.height + 6)
        GuideDrawing.drawTag(c, rect: rect, radius: 7, color: color ?? blue)
        c.draw(resolved, at: q)
    }

    /// Dateisymbol mit Kürzel (STEP, STL, DXF …)
    func fileCard(_ s: String, at q: CGPoint, opacity: Double) {
        guard opacity > 0.005 else { return }
        var c = context
        c.opacity = opacity
        let x = Double(q.x), y = Double(q.y)
        var page = Path()
        page.move(to: CGPoint(x: x - 20, y: y - 25))
        page.addLine(to: CGPoint(x: x + 8, y: y - 25))
        page.addLine(to: CGPoint(x: x + 20, y: y - 13))
        page.addLine(to: CGPoint(x: x + 20, y: y + 25))
        page.addLine(to: CGPoint(x: x - 20, y: y + 25))
        page.closeSubpath()
        c.fill(page, with: .color(Color(.systemBackground)))
        c.stroke(page, with: .color(line), lineWidth: 1.5)
        var fold = Path()
        fold.move(to: CGPoint(x: x + 8, y: y - 25))
        fold.addLine(to: CGPoint(x: x + 8, y: y - 13))
        fold.addLine(to: CGPoint(x: x + 20, y: y - 13))
        c.stroke(fold, with: .color(line), lineWidth: 1.2)
        let resolved = c.resolve(Text(s).font(.system(size: 10, weight: .bold)).foregroundStyle(blue))
        c.draw(resolved, at: CGPoint(x: x, y: y + 8))
    }

    /// Auge (Sichtbarkeit), optional durchgestrichen
    func eye(at q: CGPoint, slash: Double, opacity: Double) {
        guard opacity > 0.005 else { return }
        var c = context
        c.opacity = opacity
        let x = Double(q.x), y = Double(q.y)
        var lid = Path()
        lid.move(to: CGPoint(x: x - 13, y: y))
        lid.addQuadCurve(to: CGPoint(x: x + 13, y: y), control: CGPoint(x: x, y: y - 13))
        lid.addQuadCurve(to: CGPoint(x: x - 13, y: y), control: CGPoint(x: x, y: y + 13))
        c.stroke(lid, with: .color(Color.primary), lineWidth: 1.8)
        c.fill(Path(ellipseIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8)), with: .color(Color.primary))
        if slash > 0.01 {
            var s = Path()
            s.move(to: CGPoint(x: x - 12, y: y - 10))
            s.addLine(to: CGPoint(x: x - 12 + 24 * slash, y: y - 10 + 20 * slash))
            c.stroke(s, with: .color(red), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
    }

    func penShape(tip: CGPoint, opacity: Double) {
        GuideDrawing.drawPen(context, tip: tip, opacity: opacity)
    }

    /// Stift an einer Bildschirmstelle: kommt, tippt bei tapAt, geht
    func penScreen(_ q: CGPoint, tapAt: Double) {
        let appear = e(tapAt - 0.16, tapAt - 0.03), leave = e(tapAt + 0.08, tapAt + 0.2)
        let offset = (1 - appear) * 28 + leave * 18
        GuideDrawing.drawTap(context, at: q, k: e(tapAt, tapAt + 0.14), color: blue)
        penShape(tip: CGPoint(x: Double(q.x) + offset, y: Double(q.y) - offset), opacity: appear * (1 - leave))
    }

    /// Stift, der zwischen from und to an einer Stelle im Raum bleibt (Ziehen)
    func penHold(at a: V, from: Double, to: Double) {
        penShape(tip: p(a.x, a.y, a.z), opacity: e(from - 0.05, from) * (1 - e(to, to + 0.06)))
    }

    /// Bild auf der Grundebene (Foto bzw. Zeichnung)
    func picture(_ o: V, w: Double, h: Double, drawing: Bool, opacity: Double) {
        guard opacity > 0.005 else { return }
        func at(_ fx: Double, _ fy: Double) -> V { V(o.x + w * fx, o.y + h * fy, o.z) }
        let frame: [V] = [at(0, 0), at(1, 0), at(1, 1), at(0, 1)]
        poly(frame, fill: Color.orange.opacity(0.2), stroke: Color.orange, opacity: opacity)
        if drawing {
            let part: [V] = [at(0.15, 0.2), at(0.85, 0.2), at(0.85, 0.8), at(0.15, 0.8)]
            path3(part, closed: true, color: Color.orange, width: 1.3, opacity: opacity)
            path3(ring(at(0.5, 0.5), min(w, h) * 0.18, n: 16), closed: true, color: Color.orange, width: 1.3, opacity: opacity)
        } else {
            let hills: [V] = [at(0.08, 0.88), at(0.38, 0.3), at(0.58, 0.62), at(0.74, 0.42), at(0.94, 0.88)]
            path3(hills, color: Color.orange, width: 1.5, opacity: opacity)
            path3(ring(at(0.8, 0.2), 4, n: 12), closed: true, color: Color.orange, width: 1.5, opacity: opacity)
        }
    }

    /// Quader für die Darstellungsarten: Flächen, sichtbare und verdeckte Kanten einzeln steuerbar
    func styledBox(_ o: V, _ s: V, face: Double, edge: Double, hidden: Double, hiddenDash: Bool, tint: Color? = nil) {
        let x0 = o.x, y0 = o.y, z0 = o.z, x1 = o.x + s.x, y1 = o.y + s.y, z1 = o.z + s.z
        let shade = tint ?? Color(red: 0.5, green: 0.58, blue: 0.7)
        if face > 0.01 {
            poly([V(x0, y1, z0), V(x1, y1, z0), V(x1, y1, z1), V(x0, y1, z1)], fill: shade.opacity(0.8 * face))
            poly([V(x1, y0, z0), V(x1, y1, z0), V(x1, y1, z1), V(x1, y0, z1)], fill: shade.opacity(0.55 * face))
            poly([V(x0, y0, z1), V(x1, y0, z1), V(x1, y1, z1), V(x0, y1, z1)], fill: shade.opacity(0.32 * face))
        }
        if hidden > 0.01 {
            let dash: [CGFloat] = hiddenDash ? [4, 3] : []
            seg(V(x0, y0, z0), V(x1, y0, z0), color: line, width: 1.2, dash: dash, opacity: hidden)
            seg(V(x0, y0, z0), V(x0, y1, z0), color: line, width: 1.2, dash: dash, opacity: hidden)
            seg(V(x0, y0, z0), V(x0, y0, z1), color: line, width: 1.2, dash: dash, opacity: hidden)
        }
        if edge > 0.01 {
            let ink = Color.primary.opacity(0.75)
            path3([V(x0, y0, z1), V(x1, y0, z1), V(x1, y1, z1), V(x0, y1, z1)], closed: true, color: ink, width: 1.5, opacity: edge)
            path3([V(x0, y1, z1), V(x0, y1, z0), V(x1, y1, z0), V(x1, y1, z1)], color: ink, width: 1.5, opacity: edge)
            path3([V(x1, y1, z0), V(x1, y0, z0), V(x1, y0, z1)], color: ink, width: 1.5, opacity: edge)
        }
    }

    func viewMode(_ name: String, from a: (Double, Double, Double), to b: (Double, Double, Double), dashed: Bool = false,
                  zebra: Bool = false) {
        let k = e(0.36, 0.56)
        let o: V = V(5, 5, 0), s: V = V(62, 46, 34)
        styledBox(o, s, face: a.0 + (b.0 - a.0) * k, edge: a.1 + (b.1 - a.1) * k, hidden: a.2 + (b.2 - a.2) * k,
                  hiddenDash: dashed)
        if zebra, k > 0.01 {
            for j in 0..<6 {
                let xa = o.x + 3 + Double(j) * 10.5, xb = xa + 5
                poly([V(xa, o.y, 34), V(xb, o.y, 34), V(xb + 6, o.y + s.y, 34), V(xa + 6, o.y + s.y, 34)],
                     fill: Color.black.opacity(0.6), opacity: k * fade)
                poly([V(xa + 6, o.y + s.y, 34), V(xb + 6, o.y + s.y, 34), V(xb + 6, o.y + s.y, 0), V(xa + 6, o.y + s.y, 0)],
                     fill: Color.black.opacity(0.6), opacity: k * fade)
            }
        }
        pill(name, at: sp(0.5, 0.1), opacity: fade)
        penScreen(sp(0.5, 0.1), tapAt: 0.26)
    }

    /// Kreuzförmiges Flachmuster (abgewickelter Kasten) auf der Grundebene
    var crossPattern: [V] {
        [V(20, 0, 0), V(50, 0, 0), V(50, 12, 0), V(70, 12, 0), V(70, 38, 0), V(50, 38, 0), V(50, 50, 0), V(20, 50, 0),
         V(20, 38, 0), V(0, 38, 0), V(0, 12, 0), V(20, 12, 0)]
    }
}

// MARK: Szenen der 3D-Werkzeuge

extension GuideDrawing {
    func drawNamed(_ key: String) {
        let f = fade
        switch key {
        case "newSketch":
            box(V(0, 0, 0), V(70, 50, 25), top: soft.opacity(0.12 + 0.4 * e(0.2, 0.26) * f))
            path3([V(12, 10, 25), V(58, 10, 25), V(58, 40, 25), V(12, 40, 25)], progress: e(0.36, 0.62), closed: true,
                  color: blue, opacity: f)
            path3(ring(V(35, 25, 25), 8, n: 24), progress: e(0.62, 0.78), closed: true, color: blue, opacity: f)
            label("Skizze 1", at: V(35, 25, 44), opacity: e(0.3, 0.36) * f)
            pen(at: V(35, 25, 25), tapAt: 0.22)
        case "editSketch":
            box(V(0, 0, 0), V(70, 50, 25))
            let on = e(0.22, 0.28)
            let w = 30 + 18 * e(0.48, 0.74)
            path3([V(12, 12, 25), V(12 + w, 12, 25), V(12 + w, 38, 25), V(12, 38, 25)], closed: true,
                  color: on > 0.5 ? blue : line, width: 2 + on, opacity: f)
            dot(V(12 + w, 38, 25), radius: 4, opacity: on * f)
            label("\(Int(w.rounded())) mm", at: V(12 + w / 2, 12, 38), opacity: e(0.48, 0.52) * f)
            pen(at: V(42, 38, 25), tapAt: 0.24)
            penHold(at: V(12 + w, 38, 25), from: 0.46, to: 0.78)
        case "text":
            box(V(0, 0, 0), V(80, 40, 20), top: soft.opacity(0.12 + 0.3 * e(0.2, 0.26) * f))
            let z = 20.0
            let strokes: [[V]] = [
                [V(10, 32, z), V(17, 8, z), V(24, 32, z)],
                [V(13, 23, z), V(21, 23, z)],
                [V(32, 32, z), V(32, 8, z), V(42, 10, z), V(42, 18, z), V(32, 20, z), V(44, 23, z), V(44, 30, z), V(32, 32, z)],
                [V(66, 12, z), V(58, 8, z), V(53, 16, z), V(53, 25, z), V(58, 32, z), V(66, 28, z)]
            ]
            for (k, stroke) in strokes.enumerated() {
                let start = 0.34 + Double(k) * 0.1
                path3(stroke, progress: e(start, start + 0.1), color: blue, width: 2.5, opacity: f)
            }
            label("Text", at: V(40, 0, 36), opacity: e(0.3, 0.36) * f)
            pen(at: V(12, 30, z), tapAt: 0.22)
        case "thinExtrude":
            let h = 34 * e(0.42, 0.72)
            path3([V(0, 45, 0), V(0, 0, 0), V(65, 0, 0)], color: blue, width: 2 + e(0.22, 0.28), opacity: f)
            if h > 0.5 {
                box(V(0, 0, 0), V(65, 3, h), top: soft.opacity(0.5), opacity: f)
                box(V(0, 0, 0), V(3, 45, h), top: soft.opacity(0.5), opacity: f)
            }
            label("Wand 2 mm", at: V(65, 0, h + 12), opacity: e(0.45, 0.5) * f)
            pen(at: V(30, 0, 0), tapAt: 0.24)
        case "helix":
            seg(V(30, 25, -8), V(30, 25, 70), color: blue, width: 1.5, dash: [6, 4], opacity: f)
            path3(ring(V(30, 25, 0), 20, n: 28), closed: true, color: line, width: 1.5, dash: [3, 3])
            let turns = 5.0 * e(0.3, 0.78)
            let count = max(2, Int(turns * 24))
            var spiral: [V] = []
            for k in 0...count {
                let a = Double(k) / 24 * 2 * Double.pi
                spiral.append(V(30 + cos(a) * 20, 25 + sin(a) * 20, Double(k) / 24 * 11))
            }
            path3(spiral, color: blue, width: 3, opacity: f * (turns > 0.05 ? 1 : 0))
            label(String(format: "%.1f Windungen", turns), at: V(30, 25, 78), opacity: e(0.34, 0.4) * f)
            pen(at: V(50, 25, 0), tapAt: 0.2)
        case "frame":
            let on = e(0.42, 0.66) * f
            path3([V(0, 0, 0), V(70, 0, 0), V(70, 50, 0), V(0, 50, 0)], closed: true, color: blue,
                  width: 2 + e(0.2, 0.26), opacity: f)
            if on > 0.02 {
                box(V(-4, -4, -4), V(78, 8, 8), opacity: on)
                box(V(-4, -4, -4), V(8, 58, 8), opacity: on)
                box(V(66, -4, -4), V(8, 58, 8), opacity: on)
                box(V(-4, 46, -4), V(78, 8, 8), top: soft.opacity(0.4), opacity: on)
                seg(V(-4, 54, 4), V(4, 46, 4), color: line, opacity: on)
                seg(V(74, 54, 4), V(66, 46, 4), color: line, opacity: on)
            }
            label("Rohr 40×40×2 · Gehrung", at: V(35, 25, 26), opacity: e(0.5, 0.56) * f)
            pen(at: V(35, 50, 0), tapAt: 0.22)
        case "tappedHole":
            box(V(0, 0, 0), V(70, 50, 25))
            let r = 8 * e(0.38, 0.5)
            if r > 0.5 {
                poly(ring(V(35, 25, 25), r, n: 24), fill: Color.secondary.opacity(0.45), stroke: line, opacity: f)
                var arc: [V] = []
                for k in 0...18 {
                    let a = Double(k) / 24 * 2 * Double.pi
                    arc.append(V(35 + cos(a) * (r + 3.5), 25 + sin(a) * (r + 3.5), 25))
                }
                path3(arc, progress: e(0.52, 0.72), color: blue, width: 1.8, opacity: f)
            }
            label("M8", at: V(35, 25, 44), opacity: e(0.55, 0.6) * f)
            pen(at: V(35, 25, 25), tapAt: 0.26)
        case "offsetEdges":
            box(V(0, 0, 0), V(70, 50, 25))
            path3([V(0, 0, 25), V(70, 0, 25), V(70, 50, 25), V(0, 50, 25)], closed: true, color: blue, width: 3,
                  opacity: e(0.22, 0.28) * f)
            let d = 10 * e(0.42, 0.72)
            if d > 0.3 {
                path3([V(d, d, 25), V(70 - d, d, 25), V(70 - d, 50 - d, 25), V(d, 50 - d, 25)], closed: true, color: blue,
                      width: 2, dash: [5, 3], opacity: f)
            }
            label("\(Int(d.rounded())) mm", at: V(70, 50, 38), opacity: e(0.45, 0.5) * f)
            pen(at: V(35, 50, 25), tapAt: 0.24)
        case "pressPull":
            let d = 16 * e(0.34, 0.52) - 28 * e(0.58, 0.8)
            box(V(0, 0, 0), V(50 + d, 50, 30), side: soft.opacity(0.25 + 0.4 * e(0.2, 0.26) * f))
            path3([V(50, 50, 0), V(50, 50, 30)], color: red, width: 1.2, dash: [3, 3], opacity: e(0.3, 0.36) * f)
            label(d >= 0 ? "+\(Int(d.rounded())) mm" : "−\(Int((-d).rounded())) mm", at: V(50 + d, 0, 44),
                  opacity: e(0.36, 0.4) * f)
            pen(at: V(50, 25, 15), tapAt: 0.22)
            penHold(at: V(50 + d, 25, 15), from: 0.34, to: 0.82)
        case "replaceFace":
            let k = e(0.5, 0.74)
            let zb = 30 + 22 * k
            poly([V(-5, -5, 52), V(75, -5, 74), V(75, 55, 74), V(-5, 55, 52)], fill: soft.opacity(0.35), stroke: blue,
                 opacity: (0.45 + 0.55 * e(0.36, 0.42)) * (1 - 0.75 * k) * f)
            poly([V(0, 50, 0), V(70, 50, 0), V(70, 50, zb), V(0, 50, 30)], fill: fill, stroke: line)
            poly([V(70, 0, 0), V(70, 50, 0), V(70, 50, zb), V(70, 0, zb)], fill: fill.opacity(0.6), stroke: line)
            poly([V(0, 0, 30), V(70, 0, zb), V(70, 50, zb), V(0, 50, 30)], fill: soft.opacity(0.15 + 0.4 * e(0.2, 0.26)),
                 stroke: line)
            pen(at: V(35, 25, 30), tapAt: 0.22)
            pen(at: V(50, 25, 67), tapAt: 0.4)
        case "wrap":
            cyl(V(35, 25, 0), r: 26, h: 55)
            let k = e(0.42, 0.68)
            poly([V(58, 38, 16), V(44, 52, 16), V(44, 52, 40), V(58, 38, 40)], fill: soft.opacity(0.3), stroke: blue,
                 opacity: (1 - k) * f * e(0.08, 0.16))
            if k > 0.02 {
                let r = 26 + 3 * e(0.68, 0.84)
                var low: [V] = [], high: [V] = []
                for j in 0...10 {
                    let a = (20.0 + Double(j) * 5) * Double.pi / 180
                    low.append(V(35 + cos(a) * r, 25 + sin(a) * r, 16))
                    high.append(V(35 + cos(a) * r, 25 + sin(a) * r, 40))
                }
                let patch: [V] = low + Array(high.reversed())
                poly(patch, fill: soft.opacity(0.7), stroke: blue, opacity: k * f)
            }
            label("Prägen 1 mm", at: V(35, 25, 68), opacity: e(0.68, 0.74) * f)
            pen(at: V(51, 45, 28), tapAt: 0.2)
            pen(at: V(53, 43, 28), tapAt: 0.38)
        case "imprint":
            box(V(0, 0, 0), V(70, 50, 10))
            let gone = e(0.56, 0.76)
            path3([V(20, 15, 10), V(45, 15, 10), V(45, 35, 10), V(20, 35, 10)], progress: e(0.38, 0.56), closed: true,
                  color: blue, width: 2.5, opacity: f)
            box(V(20, 15, 10), V(25, 20, 22), opacity: 1 - gone)
            label("Abdruck auf der Fläche", at: V(32, 25, 26), opacity: gone * f)
            pen(at: V(45, 25, 20), tapAt: 0.2)
            pen(at: V(60, 42, 10), tapAt: 0.36)
        case "mold":
            let block = e(0.3, 0.46) * f
            let lift = 38 * e(0.58, 0.82)
            if block > 0.02 {
                box(V(5, 0, 0), V(60, 50, 30), opacity: block)
                poly(ring(V(35, 25, 30), 14, n: 28), fill: Color.secondary.opacity(0.5), stroke: line,
                     opacity: block * e(0.58, 0.64))
            }
            cyl(V(35, 25, 4 + lift), r: 14, h: 26, top: soft.opacity(0.4), opacity: f)
            label("Abdruck bleibt im Block", at: V(35, 0, 46), opacity: e(0.62, 0.7) * f)
            pen(at: V(35, 25, 30), tapAt: 0.2)
        case "scaleSketch":
            poly([V(-10, -10, 0), V(80, -10, 0), V(80, 60, 0), V(-10, 60, 0)], fill: Color.secondary.opacity(0.04),
                 stroke: line.opacity(0.4))
            let k = 1 + 0.6 * e(0.42, 0.74)
            let wide = 5 + 35 * k, high = 5 + 20 * k
            let shape: [V] = [V(5, 5, 0), V(wide, 5, 0), V(wide, high, 0), V(5 + 18 * k, 5 + 30 * k, 0), V(5, high, 0)]
            path3(shape, closed: true, color: blue, width: 2.2, opacity: f)
            dot(V(5, 5, 0), radius: 4, color: orange, opacity: e(0.3, 0.34) * f)
            label(String(format: "× %.1f", k), at: V(wide, 5, 14), opacity: e(0.44, 0.5) * f)
            pen(at: V(22, 5, 0), tapAt: 0.18)
            pen(at: V(5, 5, 0), tapAt: 0.32)
        case "sheetConvert":
            let k = e(0.42, 0.66)
            if k < 0.98 { box(V(0, 0, 0), V(70, 50, 30), top: soft.opacity(0.3 * e(0.2, 0.26)), opacity: (1 - k) * f) }
            if k > 0.02 {
                box(V(0, 0, 0), V(70, 50, 3), opacity: k * f)
                box(V(0, 0, 3), V(70, 3, 27), opacity: k * f)
                box(V(0, 0, 3), V(3, 50, 27), opacity: k * f)
                path3([V(3, 3, 3), V(70, 3, 3)], color: orange, width: 1.5, dash: [4, 3], opacity: k * f)
                path3([V(3, 3, 3), V(3, 50, 3)], color: orange, width: 1.5, dash: [4, 3], opacity: k * f)
            }
            label("Blech 2 mm", at: V(35, 25, 44), opacity: k * f)
            pen(at: V(35, 25, 30), tapAt: 0.22)
        case "translate":
            let k = e(0.5, 0.76)
            let from: V = V(30, 45, 25), to: V = V(62, 45, 25)
            let d = (to - from) * k
            box(V(0, 10, 0) + d, V(30, 35, 25), top: soft.opacity(0.35), opacity: f)
            box(V(62, 10, 0), V(30, 35, 25))
            path3([from + d, to], color: blue, width: 1.2, dash: [3, 3], opacity: e(0.4, 0.44) * (1 - k) * f)
            dot(from + d, opacity: e(0.2, 0.24) * f)
            dot(to, color: orange, opacity: e(0.38, 0.42) * f)
            pen(at: from, tapAt: 0.22)
            pen(at: to, tapAt: 0.4)
        case "align":
            let k = e(0.5, 0.76)
            box(V(0, 0, 0), V(45, 50, 30), front: soft.opacity(0.2 + 0.5 * e(0.38, 0.44) * (1 - k)))
            let y = 6 + 24 * k
            box(V(50, y, 0), V(30, 20, 20), front: soft.opacity(0.2 + 0.5 * e(0.2, 0.26) * (1 - k)), opacity: f)
            path3([V(0, 50, 0), V(92, 50, 0)], color: blue, width: 1.2, dash: [4, 3], opacity: e(0.44, 0.5) * f)
            label("bündig", at: V(80, 50, 32), opacity: e(0.74, 0.8) * f)
            pen(at: V(65, 26, 10), tapAt: 0.22)
            pen(at: V(22, 50, 15), tapAt: 0.4)
        case "printCheck":
            let prof: [(Double, Double)] = [(0, 0), (28, 0), (28, 22), (70, 40), (70, 52), (0, 52)]
            let warn = e(0.38, 0.5) * f
            poly([V(70, 0, 40), V(70, 30, 40), V(70, 30, 52), V(70, 0, 52)], fill: fill.opacity(0.6), stroke: line)
            poly([V(0, 0, 52), V(70, 0, 52), V(70, 30, 52), V(0, 30, 52)], fill: Color.secondary.opacity(0.05), stroke: line)
            var front: [V] = []
            for q in prof { front.append(V(q.0, 30, q.1)) }
            poly(front, fill: fill, stroke: line)
            path3([V(28, 30, 22), V(70, 30, 40)], color: red, width: 2 + 2 * warn, opacity: warn)
            for k in 0..<5 {
                let x = 34.0 + Double(k) * 8
                let zTop = 22 + (x - 28) / 42 * 18
                let start = 0.52 + Double(k) * 0.04
                path3([V(x, 30, 0), V(x, 30, zTop)], color: red, width: 1.2, dash: [3, 3], opacity: e(start, start + 0.06) * f)
            }
            label("Überhang – Stützen nötig", at: V(46, 30, 66), opacity: e(0.5, 0.56) * f)
        case "motion":
            box(V(34, 44, 0), V(22, 16, 26))
            seg(V(8, 8, -8), V(8, 8, 52), color: blue, width: 1.5, dash: [6, 4], opacity: f)
            let deg = 64 * e(0.26, 0.66)
            let a = deg * Double.pi / 180
            let tip: V = V(8 + cos(a) * 52, 8 + sin(a) * 52, 0)
            let tipTop: V = V(tip.x, tip.y, 40)
            let hit = deg > 60
            poly([V(8, 8, 0), tip, tipTop, V(8, 8, 40)], fill: (hit ? red : soft).opacity(0.5), stroke: hit ? red : blue,
                 opacity: f)
            label(hit ? "Kollision bei \(Int(deg.rounded()))°" : "\(Int(deg.rounded()))° frei", at: V(30, 8, 62),
                  opacity: e(0.28, 0.32) * f)
            pen(at: V(34, 8, 20), tapAt: 0.14)
        case "isolate":
            let k = e(0.36, 0.56)
            box(V(0, 0, 0), V(26, 30, 20), opacity: 1 - 0.9 * k)
            box(V(32, 5, 0), V(26, 34, 28), top: soft.opacity(0.15 + 0.45 * e(0.2, 0.26)))
            box(V(64, 10, 0), V(26, 30, 34), opacity: 1 - 0.9 * k)
            label("isoliert", at: V(45, 5, 42), opacity: k * f)
            pen(at: V(45, 22, 28), tapAt: 0.22)
        case "insStandard":
            box(V(0, 0, 0), V(70, 50, 14))
            poly(ring(V(35, 25, 14), 6, n: 24), fill: Color.secondary.opacity(0.5), stroke: line)
            let show = e(0.2, 0.3) * f
            let zHead = 14 + 40 * (1 - e(0.3, 0.64))
            let shaftBottom = max(14, zHead - 18)
            if zHead - shaftBottom > 0.5 { cyl(V(35, 25, shaftBottom), r: 4.5, h: zHead - shaftBottom, opacity: show) }
            cyl(V(35, 25, zHead), r: 9, h: 6, top: soft.opacity(0.5), opacity: show)
            label("M8 × 20", at: V(35, 25, zHead + 20), opacity: show)
        case "insCatalog":
            let panel = sr(0.05, 0.12, 0.42, 0.76)
            paper(panel, opacity: f)
            for k in 0..<4 {
                let row = CGRect(x: Double(panel.minX) + 8, y: Double(panel.minY) + 12 + Double(k) * 32,
                                 width: Double(panel.width) - 16, height: 24)
                srect(row, fill: k == 1 ? blue.opacity(0.15 + 0.4 * e(0.26, 0.32)) : Color.secondary.opacity(0.1), radius: 5,
                      opacity: f)
                srect(CGRect(x: Double(row.minX) + 6, y: Double(row.midY) - 6, width: 12, height: 12), stroke: line, radius: 6,
                      opacity: f)
                sline(CGPoint(x: Double(row.minX) + 26, y: Double(row.midY)), CGPoint(x: Double(row.maxX) - 10, y: Double(row.midY)),
                      color: line, width: 3, opacity: 0.5 * f)
            }
            penScreen(CGPoint(x: Double(panel.midX), y: Double(panel.minY) + 12 + 32 + 12), tapAt: 0.26)
            let show = e(0.42, 0.6) * f
            cyl(V(72, -5, 0), r: 20, h: 12, top: soft.opacity(0.4), opacity: show)
            poly(ring(V(72, -5, 12), 9, n: 24), fill: Color.secondary.opacity(0.5), stroke: line, opacity: show)
            pill("Kugellager 6204", at: sp(0.74, 0.14), opacity: show)
        case "insTemplate":
            let k = e(0.3, 0.56)
            var gear: [V] = []
            let teeth = 12
            for j in 0..<(teeth * 4) {
                let a = Double(j) / Double(teeth * 4) * 2 * Double.pi
                let r = (j % 4 < 2) ? 30.0 : 23.0
                gear.append(V(35 + cos(a) * r * k, 25 + sin(a) * r * k, 10))
            }
            if k > 0.05 {
                var base: [V] = []
                for q in gear { base.append(V(q.x, q.y, 0)) }
                poly(base, fill: fill, stroke: line, opacity: f)
                poly(gear, fill: soft.opacity(0.35), stroke: line, opacity: f)
                poly(ring(V(35, 25, 10), 7 * k, n: 20), fill: Color.secondary.opacity(0.5), stroke: line, opacity: f)
            }
            pill("Vorlage: Stirnrad · z = 12", at: sp(0.5, 0.1), opacity: e(0.14, 0.22) * f)
            penScreen(sp(0.5, 0.1), tapAt: 0.24)
        case "insStep":
            fileCard("STEP", at: sp(0.15, 0.3), opacity: e(0.06, 0.14) * f)
            sarrow(from: sp(0.26, 0.36), to: sp(0.38, 0.46), opacity: e(0.3, 0.38) * f)
            let show = e(0.4, 0.6) * f
            box(V(25, 0, 0), V(55, 45, 18), opacity: show)
            cyl(V(52, 22, 18), r: 12, h: 16, top: soft.opacity(0.4), opacity: show)
            penScreen(sp(0.15, 0.3), tapAt: 0.2)
        case "insMesh":
            fileCard("STL", at: sp(0.15, 0.3), opacity: e(0.06, 0.14) * f)
            sarrow(from: sp(0.26, 0.36), to: sp(0.38, 0.46), opacity: e(0.3, 0.38) * f)
            let show = e(0.4, 0.6) * f
            box(V(25, 0, 0), V(50, 45, 30), opacity: show)
            for k in 0..<5 {
                let a = 25 + Double(k) * 10
                seg(V(a, 45, 0), V(a + 10, 45, 30), color: line, width: 1, opacity: show)
                seg(V(a + 10, 45, 0), V(a + 10, 45, 30), color: line, width: 1, opacity: show)
                seg(V(a, 0, 30), V(a + 10, 45, 30), color: line, width: 1, opacity: show)
                seg(V(a + 10, 0, 30), V(a + 10, 45, 30), color: line, width: 1, opacity: show)
            }
            for k in 0..<4 {
                let b = Double(k) * 11.25
                seg(V(75, b, 0), V(75, b + 11.25, 30), color: line, width: 1, opacity: show)
                seg(V(75, b + 11.25, 0), V(75, b + 11.25, 30), color: line, width: 1, opacity: show)
            }
            pill("Netz aus Dreiecken", at: sp(0.64, 0.1), opacity: show)
            penScreen(sp(0.15, 0.3), tapAt: 0.2)
        case "insVector":
            fileCard("SVG", at: sp(0.15, 0.3), opacity: e(0.06, 0.14) * f)
            poly([V(10, -8, 0), V(82, -8, 0), V(82, 52, 0), V(10, 52, 0)], fill: Color.secondary.opacity(0.04),
                 stroke: line.opacity(0.4))
            var star: [V] = []
            for j in 0..<10 {
                let a = Double(j) / 10 * 2 * Double.pi - Double.pi / 2
                let r = j % 2 == 0 ? 28.0 : 12.0
                star.append(V(46 + cos(a) * r, 22 + sin(a) * r, 0))
            }
            path3(star, progress: e(0.36, 0.74), closed: true, color: blue, width: 2.2, opacity: f)
            pill("Linien werden Skizze", at: sp(0.64, 0.1), opacity: e(0.5, 0.56) * f)
            penScreen(sp(0.15, 0.3), tapAt: 0.2)
        case "insImage":
            // Fotoalbum links, Bild auf der Ebene, zwei Punkte kalibrieren
            for k in 0..<4 {
                let cell = CGRect(x: W * 0.05 + Double(k % 2) * 30, y: H * 0.14 + Double(k / 2) * 30, width: 26, height: 26)
                srect(cell, fill: k == 1 ? Color.orange.opacity(0.35 + 0.3 * e(0.2, 0.26)) : Color.secondary.opacity(0.18),
                      stroke: k == 1 ? Color.orange : nil, radius: 4, opacity: f)
            }
            penScreen(CGPoint(x: W * 0.05 + 43, y: H * 0.14 + 13), tapAt: 0.2)
            let show = e(0.32, 0.46) * f
            picture(V(18, -2, 0), w: 62, h: 46, drawing: false, opacity: show)
            dot(V(26, 38, 0), opacity: e(0.56, 0.6) * f)
            dot(V(72, 38, 0), opacity: e(0.68, 0.72) * f)
            path3([V(26, 38, 0), V(72, 38, 0)], progress: e(0.6, 0.7), color: blue, width: 1.8, opacity: f)
            label("100 mm", at: V(49, 38, 10), opacity: e(0.74, 0.8) * f)
        case "insImageFile":
            fileCard("PDF", at: sp(0.15, 0.3), opacity: e(0.06, 0.14) * f)
            sarrow(from: sp(0.26, 0.36), to: sp(0.38, 0.46), opacity: e(0.3, 0.38) * f)
            picture(V(18, -2, 0), w: 62, h: 46, drawing: true, opacity: e(0.4, 0.54) * f)
            path3([V(27, 44, 0), V(71, 44, 0)], progress: e(0.62, 0.74), color: blue, width: 1.8, opacity: f)
            label("56 mm", at: V(49, 44, 10), opacity: e(0.74, 0.8) * f)
            penScreen(sp(0.15, 0.3), tapAt: 0.2)
        case "insCamera":
            // Sucher, Auslöser, Blitz, dann liegt das Foto im Modell
            let taken = e(0.4, 0.5)
            let corners: [(Double, Double, Double, Double)] = [(0.2, 0.18, 1, 1), (0.8, 0.18, -1, 1), (0.2, 0.74, 1, -1), (0.8, 0.74, -1, -1)]
            for c in corners {
                let q = sp(c.0, c.1)
                sline(q, CGPoint(x: Double(q.x) + 16 * c.2, y: Double(q.y)), color: Color.primary, width: 2.5, opacity: (1 - taken) * f)
                sline(q, CGPoint(x: Double(q.x), y: Double(q.y) + 16 * c.3), color: Color.primary, width: 2.5, opacity: (1 - taken) * f)
            }
            srect(CGRect(x: W * 0.5 - 13, y: H * 0.86 - 13, width: 26, height: 26), fill: Color.primary.opacity(0.8), radius: 13,
                  opacity: (1 - taken) * f)
            penScreen(sp(0.5, 0.86), tapAt: 0.3)
            srect(sr(0, 0, 1, 1), fill: Color.white, opacity: e(0.3, 0.34) * (1 - e(0.34, 0.44)) * 0.9)
            picture(V(14, -4, 0), w: 66, h: 48, drawing: false, opacity: taken * f)
            label("Foto als Vorlage", at: V(47, 20, 16), opacity: e(0.56, 0.62) * f)
        case "insProject":
            let card = sr(0.04, 0.1, 0.3, 0.36)
            paper(card, opacity: f)
            text("Projekt B", at: CGPoint(x: Double(card.midX), y: Double(card.minY) + 11), size: 10, weight: .semibold, opacity: f)
            srect(CGRect(x: Double(card.midX) - 14, y: Double(card.midY) - 4, width: 28, height: 20),
                  fill: blue.opacity(0.2 + 0.4 * e(0.2, 0.26)), stroke: blue, radius: 3, opacity: f)
            penScreen(CGPoint(x: Double(card.midX), y: Double(card.midY) + 6), tapAt: 0.2)
            box(V(52, 5, 0), V(32, 36, 22))
            let k = e(0.36, 0.64)
            box(V(12, 18, 26 * (1 - k)), V(30, 30, 30), top: soft.opacity(0.45), opacity: k * f)
            label("eingefügt", at: V(27, 18, 44), opacity: e(0.64, 0.7) * f)
        case "insVariable":
            let k = e(0.5, 0.76)
            let b = 40 + 25 * k
            box(V(0, 0, 0), V(b, 40, 25), top: soft.opacity(0.3))
            path3([V(0, 40, -8), V(b, 40, -8)], color: blue, width: 1.5, opacity: f)
            seg(V(0, 40, 0), V(0, 40, -11), color: blue, width: 1, opacity: f)
            seg(V(b, 40, 0), V(b, 40, -11), color: blue, width: 1, opacity: f)
            label("b", at: V(b / 2, 40, -16), opacity: f)
            pill("b = \(Int(b.rounded())) mm", at: sp(0.5, 0.1), opacity: f)
            penScreen(sp(0.5, 0.1), tapAt: 0.34)
        case "meshSculpt":
            let k = e(0.26, 0.74)
            let bx = 12 + 46 * k, by = 24.0
            var rows: [[V]] = []
            for i in 0...8 {
                var row: [V] = []
                for j in 0...6 {
                    let x = Double(i) * 9, y = Double(j) * 8
                    var h = 0.0
                    var s = 12.0
                    while s <= bx {
                        let dd = (x - s) * (x - s) + (y - by) * (y - by)
                        h = max(h, 12 * exp(-dd / 80))
                        s += 4
                    }
                    row.append(V(x, y, 16 + h * min(1, k * 5)))
                }
                rows.append(row)
            }
            for row in rows { path3(row, color: line, width: 1) }
            for j in 0...6 {
                var col: [V] = []
                for i in 0...8 { col.append(rows[i][j]) }
                path3(col, color: line, width: 1)
            }
            let tipZ = 16 + 12 * min(1, k * 5)
            dot(V(bx, by, tipZ), radius: 10, color: blue.opacity(0.22), opacity: f)
            penHold(at: V(bx, by, tipZ), from: 0.2, to: 0.78)
            label("Auftragen", at: V(36, 0, 44), opacity: e(0.3, 0.36) * f)
        case "meshRound":
            let k = e(0.44, 0.68)
            if k < 0.98 {
                var bottom: [V] = [], top: [V] = []
                for j in 0..<8 {
                    let a = Double(j) / 8 * 2 * Double.pi + Double.pi / 8
                    bottom.append(V(35 + cos(a) * 24, 25 + sin(a) * 24, 0))
                    top.append(V(35 + cos(a) * 24, 25 + sin(a) * 24, 44))
                }
                for j in 0..<8 {
                    let m = (j + 1) % 8
                    let mid = (bottom[j] + bottom[m]) * 0.5
                    if (mid.x - 35) + (mid.y - 25) > -2 {
                        poly([bottom[j], bottom[m], top[m], top[j]], fill: j == 0 ? soft.opacity(0.5 * e(0.28, 0.34)) : fill,
                             stroke: line, opacity: (1 - k) * f)
                    }
                }
                poly(top, fill: Color.secondary.opacity(0.05), stroke: line, opacity: (1 - k) * f)
            }
            if k > 0.02 { cyl(V(35, 25, 0), r: 24, h: 44, top: soft.opacity(0.3), opacity: k * f) }
            label(k > 0.5 ? "Zylinder Ø 48 erkannt" : "Streifen antippen", at: V(35, 25, 60), opacity: e(0.1, 0.18) * f)
            pen(at: V(50, 44, 22), tapAt: 0.3)
        case "visShaded":
            viewMode("Schattiert", from: (0, 1, 1), to: (1, 1, 0))
        case "visShadedPlain":
            viewMode("Schattiert ohne Kanten", from: (1, 1, 0), to: (1, 0, 0))
        case "visWire":
            viewMode("Drahtgitter", from: (1, 1, 0), to: (0, 1, 1))
        case "visXray":
            viewMode("Röntgen", from: (1, 1, 0), to: (0.22, 1, 0.9))
        case "visHidden":
            viewMode("Verdeckte Kanten", from: (1, 1, 0), to: (1, 1, 1), dashed: true)
        case "visZebra":
            viewMode("Zebra", from: (1, 1, 0), to: (0.5, 1, 0), zebra: true)
        case "visOrtho":
            let k = e(0.4, 0.66)
            var corners: [V] = []
            let boxCorners: [V] = [V(0, 0, 0), V(70, 0, 0), V(70, 50, 0), V(0, 50, 0), V(0, 0, 36), V(70, 0, 36), V(70, 50, 36),
                                   V(0, 50, 36)]
            for c in boxCorners {
                let depth = (120 - (c.x + c.y)) / 120
                let s = 1 - 0.4 * depth * (1 - k)
                corners.append(V(35 + (c.x - 35) * s, 25 + (c.y - 25) * s, c.z * s))
            }
            let ink = Color.primary.opacity(0.75)
            path3([corners[0], corners[1], corners[2], corners[3]], closed: true, color: line, width: 1.2)
            path3([corners[4], corners[5], corners[6], corners[7]], closed: true, color: ink, width: 1.6)
            for j in 0..<4 { seg(corners[j], corners[j + 4], color: j == 0 ? line : ink, width: j == 0 ? 1.2 : 1.6) }
            pill(k > 0.5 ? "Orthografisch" : "Perspektive", at: sp(0.5, 0.1), opacity: f)
            penScreen(sp(0.5, 0.1), tapAt: 0.34)
        case "visColor":
            let colors: [Color] = [Color(red: 0.5, green: 0.58, blue: 0.7), Color.orange, Color.green, blue]
            let step = min(3, Int(t * 4.2))
            styledBox(V(5, 5, 0), V(62, 46, 34), face: 1, edge: 1, hidden: 0, hiddenDash: false, tint: colors[step])
            for k in 0..<4 {
                let q = sp(0.32 + Double(k) * 0.12, 0.1)
                srect(CGRect(x: Double(q.x) - 9, y: Double(q.y) - 9, width: 18, height: 18), fill: colors[k],
                      stroke: k == step ? Color.primary : nil, radius: 9, width: 2.5, opacity: f)
            }
            penShape(tip: sp(0.32 + Double(step) * 0.12, 0.1), opacity: step > 0 ? f : 0)
        case "visDrawing":
            let sheet = sr(0.12, 0.06, 0.76, 0.88)
            paper(sheet, opacity: f)
            let ink = Color.primary.opacity(0.8)
            srect(sr(0.2, 0.5, 0.3, 0.26), stroke: ink, width: 1.5, opacity: e(0.16, 0.26) * f)
            srect(sr(0.2, 0.18, 0.3, 0.2), stroke: ink, width: 1.5, opacity: e(0.3, 0.4) * f)
            srect(sr(0.6, 0.5, 0.16, 0.26), stroke: ink, width: 1.5, opacity: e(0.44, 0.54) * f)
            srect(CGRect(x: W * 0.68 - 8, y: H * 0.63 - 8, width: 16, height: 16), stroke: ink, radius: 8, opacity: e(0.44, 0.54) * f)
            sline(sp(0.2, 0.82), sp(0.5, 0.82), color: blue, width: 1.2, opacity: e(0.6, 0.68) * f)
            pill("80", at: sp(0.35, 0.82), opacity: e(0.64, 0.7) * f)
            srect(sr(0.62, 0.84, 0.24, 0.08), stroke: line, opacity: f)
            text("PDF · DXF", at: sp(0.74, 0.88), size: 9, weight: .semibold, opacity: e(0.7, 0.76) * f)
        case "visAssembly":
            let k = e(0.22, 0.56)
            box(V(10, 5, 0), V(50, 40, 8))
            box(V(10, 5, 8 + 14 * k), V(50, 40, 8), opacity: f)
            cyl(V(35, 25, 16 + 34 * k), r: 10, h: 10, top: soft.opacity(0.4), opacity: f)
            let parts: [V] = [V(60, 5, 4), V(60, 5, 12 + 14 * k), V(45, 25, 21 + 34 * k)]
            for (j, q) in parts.enumerated() {
                let b: V = V(86, -6, q.z + 6)
                let on = e(0.58 + Double(j) * 0.07, 0.64 + Double(j) * 0.07) * f
                seg(q, b, color: Color.primary.opacity(0.7), width: 1, opacity: on)
                label("\(j + 1)", at: b, opacity: on)
            }
            pill("Stückliste · 3 Positionen", at: sp(0.5, 0.93), opacity: e(0.78, 0.84) * f)
        case "visContext":
            box(V(0, 0, 0), V(70, 50, 28), top: soft.opacity(0.15 + 0.5 * e(0.2, 0.26) * f))
            pen(at: V(35, 25, 28), tapAt: 0.22)
            let names = ["Extrudieren", "Versetzen", "Skizze"]
            for (k, name) in names.enumerated() {
                let start = 0.36 + Double(k) * 0.08
                pill(name, at: sp(0.2 + Double(k) * 0.3, 0.1), opacity: e(start, start + 0.08) * f)
            }
        case "deselect":
            let off = e(0.4, 0.52)
            box(V(0, 0, 0), V(70, 50, 28))
            poly([V(0, 0, 28), V(70, 0, 28), V(70, 50, 28), V(0, 50, 28)], fill: soft.opacity(0.6), stroke: blue,
                 opacity: (1 - off) * f)
            poly([V(70, 0, 0), V(70, 50, 0), V(70, 50, 28), V(70, 0, 28)], fill: soft.opacity(0.5), stroke: blue,
                 opacity: (1 - off) * f)
            penScreen(sp(0.14, 0.24), tapAt: 0.36)
            pill("Auswahl aufgehoben", at: sp(0.5, 0.1), opacity: off * f)
        case "hide":
            let k = e(0.38, 0.58)
            box(V(0, 5, 0), V(30, 35, 24))
            if k < 0.98 { box(V(40, 5, 0), V(34, 35, 34), top: soft.opacity(0.4 * e(0.2, 0.26)), opacity: (1 - k) * f) }
            eye(at: sp(0.5, 0.12), slash: k, opacity: e(0.3, 0.36) * f)
            pen(at: V(57, 22, 34), tapAt: 0.22)
        case "allTools":
            for k in 0..<8 {
                let tile = sr(0.1 + 0.21 * Double(k % 4), 0.2 + 0.36 * Double(k / 4), 0.17, 0.28)
                let start = 0.14 + Double(k) * 0.05
                srect(tile, fill: k == 5 ? blue.opacity(0.2 + 0.4 * e(0.64, 0.7)) : Color.secondary.opacity(0.12), stroke: line,
                      radius: 8, opacity: e(start, start + 0.06) * f)
            }
            penScreen(sp(0.1 + 0.21 + 0.085, 0.2 + 0.36 + 0.14), tapAt: 0.64)
        case "sheetBase":
            let k = e(0.4, 0.62)
            let outline: [V] = [V(0, 0, 0), V(70, 0, 0), V(70, 50, 0), V(40, 50, 0), V(40, 30, 0), V(0, 30, 0)]
            let tz = 4 * k
            if tz > 0.2 {
                poly([V(40, 50, 0), V(70, 50, 0), V(70, 50, tz), V(40, 50, tz)], fill: fill, stroke: line)
                poly([V(0, 30, 0), V(40, 30, 0), V(40, 30, tz), V(0, 30, tz)], fill: fill, stroke: line)
                poly([V(70, 0, 0), V(70, 50, 0), V(70, 50, tz), V(70, 0, tz)], fill: fill.opacity(0.6), stroke: line)
                var top: [V] = []
                for q in outline { top.append(V(q.x, q.y, tz)) }
                poly(top, fill: soft.opacity(0.4), stroke: line)
            } else {
                path3(outline, closed: true, color: blue, width: 2 + e(0.2, 0.26), opacity: f)
            }
            label("Blech 2 mm", at: V(35, 15, 18), opacity: e(0.5, 0.56) * f)
            pen(at: V(30, 15, 0), tapAt: 0.22)
        case "sheetLasche":
            box(V(0, 0, 0), V(70, 45, 3))
            path3([V(0, 45, 3), V(70, 45, 3)], color: blue, width: 3.5, opacity: e(0.22, 0.28) * (1 - e(0.4, 0.5)) * f)
            let a = e(0.46, 0.74) * Double.pi / 2
            flap(V(10, 45, 3), V(60, 45, 3), out: V(0, 1, 0), len: 26 * e(0.34, 0.46), angle: a, opacity: f)
            label("\(Int((a * 180 / Double.pi).rounded()))°", at: V(70, 62, 22), opacity: e(0.46, 0.5) * f)
            pen(at: V(35, 45, 3), tapAt: 0.24)
        case "sheetProfil":
            let prof: [(Double, Double)] = [(0, 0), (28, 0), (28, 26), (60, 26)]
            let d = 44 * e(0.42, 0.72)
            if d > 0.5 {
                for k in 0..<(prof.count - 1) {
                    let a = prof[k], b = prof[k + 1]
                    poly([V(a.0, 48, a.1), V(b.0, 48, b.1), V(b.0, 48 - d, b.1), V(a.0, 48 - d, a.1)], fill: soft.opacity(0.35),
                         stroke: line, opacity: f)
                }
            }
            var front: [V] = []
            for q in prof { front.append(V(q.0, 48, q.1)) }
            path3(front, color: blue, width: 2.5, opacity: f)
            label("Tiefe \(Int(d.rounded())) mm", at: V(60, 48 - d, 40), opacity: e(0.46, 0.5) * f)
            pen(at: V(28, 48, 13), tapAt: 0.24)
        case "sheetKanten":
            let a = e(0.58, 0.8) * Double.pi / 2
            let show = e(0.5, 0.56) * f
            flap(V(0, 0, 3), V(70, 0, 3), out: V(0, -1, 0), len: 18, angle: a, opacity: show)
            box(V(0, 0, 0), V(70, 45, 3))
            flap(V(70, 0, 3), V(70, 45, 3), out: V(1, 0, 0), len: 18, angle: a, opacity: show)
            flap(V(0, 45, 3), V(70, 45, 3), out: V(0, 1, 0), len: 18, angle: a, opacity: show)
            path3([V(0, 45, 3), V(70, 45, 3)], color: blue, width: 3, opacity: e(0.16, 0.22) * (1 - show) * f)
            path3([V(70, 0, 3), V(70, 45, 3)], color: blue, width: 3, opacity: e(0.28, 0.34) * (1 - show) * f)
            path3([V(0, 0, 3), V(70, 0, 3)], color: blue, width: 3, opacity: e(0.4, 0.46) * (1 - show) * f)
            pen(at: V(35, 45, 3), tapAt: 0.18)
            pen(at: V(70, 22, 3), tapAt: 0.3)
            pen(at: V(35, 0, 3), tapAt: 0.42)
            label("3 Kanten · 90°", at: V(35, 22, 34), opacity: e(0.6, 0.66) * f)
        case "sheetBox":
            let base = e(0.3, 0.42) * f
            let a = e(0.48, 0.76) * Double.pi / 2
            if base > 0.02 {
                flap(V(0, 0, 3), V(70, 0, 3), out: V(0, -1, 0), len: 22, angle: a, opacity: base)
                flap(V(0, 0, 3), V(0, 45, 3), out: V(-1, 0, 0), len: 22, angle: a, opacity: base)
                box(V(0, 0, 0), V(70, 45, 3), opacity: base)
                flap(V(70, 0, 3), V(70, 45, 3), out: V(1, 0, 0), len: 22, angle: a, opacity: base)
                flap(V(0, 45, 3), V(70, 45, 3), out: V(0, 1, 0), len: 22, angle: a, opacity: base)
            }
            pill("L 120 · B 80 · H 40", at: sp(0.5, 0.1), opacity: f)
            penScreen(sp(0.5, 0.1), tapAt: 0.2)
        case "sheetPath":
            var edge: [V] = [V(0, 45, 3), V(40, 45, 3)]
            for j in 1...8 {
                let a = Double.pi / 2 - Double(j) / 8 * Double.pi / 2
                edge.append(V(40 + cos(a) * 25, 20 + sin(a) * 25, 3))
            }
            edge.append(V(65, 0, 3))
            var plate: [V] = [V(0, 0, 3)]
            plate.append(contentsOf: edge)
            poly(plate, fill: fill, stroke: line)
            path3(edge, color: blue, width: 3, opacity: e(0.22, 0.28) * (1 - e(0.4, 0.5)) * f)
            let h = 20 * e(0.42, 0.72)
            if h > 0.5 {
                var rim: [V] = []
                for q in edge { rim.append(V(q.x, q.y, q.z + h)) }
                for j in 0..<(edge.count - 1) {
                    poly([edge[j], edge[j + 1], rim[j + 1], rim[j]], fill: soft.opacity(0.4), opacity: f)
                }
                path3(rim, color: line, width: 1.5, opacity: f)
                seg(edge[0], rim[0], color: line, opacity: f)
                seg(edge[edge.count - 1], rim[rim.count - 1], color: line, opacity: f)
            }
            label("Flansch folgt dem Rand", at: V(40, 30, 36), opacity: e(0.5, 0.56) * f)
            pen(at: V(20, 45, 3), tapAt: 0.24)
        case "sheetHem":
            box(V(0, 0, 0), V(70, 45, 3))
            let a = e(0.4, 0.74) * Double.pi
            flap(V(0, 45, 3), V(70, 45, 3), out: V(0, 1, 0), len: 12, angle: a, opacity: e(0.3, 0.38) * f)
            label("umgelegt", at: V(35, 45, 22), opacity: e(0.72, 0.78) * f)
            pen(at: V(35, 45, 3), tapAt: 0.22)
        case "sheetFold":
            let a = e(0.48, 0.76) * Double.pi / 3
            poly([V(0, 0, 0), V(40, 0, 0), V(40, 45, 0), V(0, 45, 0)], fill: fill, stroke: line)
            flap(V(40, 0, 0), V(40, 45, 0), out: V(1, 0, 0), len: 32, angle: a, color: soft.opacity(0.35), opacity: f)
            path3([V(40, -6, 0), V(40, 51, 0)], color: blue, width: 2, dash: [5, 3], opacity: e(0.14, 0.24) * f)
            label("\(Int((a * 180 / Double.pi).rounded()))°", at: V(64, 0, 26), opacity: e(0.5, 0.54) * f)
            pen(at: V(40, 22, 0), tapAt: 0.3)
        case "sheetPerf":
            box(V(0, 0, 0), V(72, 48, 3), top: soft.opacity(0.1 + 0.3 * e(0.2, 0.26)))
            for i in 0..<5 {
                for j in 0..<3 {
                    let start = 0.36 + Double(i + j * 5) * 0.025
                    poly(ring(V(12 + Double(i) * 12, 12 + Double(j) * 12, 3), 3.5, n: 12), fill: Color.secondary.opacity(0.55),
                         stroke: line, opacity: e(start, start + 0.05) * f)
                }
            }
            label("Ø 5 · Abstand 10", at: V(36, 0, 20), opacity: e(0.4, 0.46) * f)
            pen(at: V(36, 24, 3), tapAt: 0.22)
        case "sheetUnfold", "sheetRefold":
            let unfold = key == "sheetUnfold"
            let k = unfold ? 1 - e(0.4, 0.72) : e(0.4, 0.72)
            box(V(0, 0, 0), V(70, 45, 3))
            flap(V(0, 45, 3), V(70, 45, 3), out: V(0, 1, 0), len: 28, angle: k * Double.pi / 2, opacity: f)
            path3([V(0, 45, 3), V(70, 45, 3)], color: orange, width: 1.5, dash: [4, 3], opacity: (1 - k) * f)
            if unfold {
                poly(ring(V(35, 60, 3), 4, n: 14), fill: Color.secondary.opacity(0.5), stroke: line, opacity: e(0.78, 0.84) * f)
            }
            label(unfold ? "flach – Loch einbringen" : "wieder gefaltet", at: V(35, 22, 30), opacity: e(0.72, 0.78) * f)
            pen(at: V(35, 20, 3), tapAt: 0.24)
        case "sheetFlat":
            poly(crossPattern, fill: soft.opacity(0.25), opacity: e(0.5, 0.6) * f)
            path3(crossPattern, progress: e(0.18, 0.56), closed: true, color: blue, width: 2.2, opacity: f)
            path3([V(20, 12, 0), V(50, 12, 0), V(50, 38, 0), V(20, 38, 0)], closed: true, color: orange, width: 1.5,
                  dash: [4, 3], opacity: e(0.56, 0.66) * f)
            label("Flachmuster 1:1", at: V(35, 25, 16), opacity: e(0.62, 0.68) * f)
        case "sheetRules":
            let card = sr(0.14, 0.12, 0.72, 0.76)
            paper(card, opacity: f)
            let rows = [("Dicke", "2,0 mm"), ("Biegeradius", "2,0 mm"), ("K-Faktor", "0,44")]
            for (k, row) in rows.enumerated() {
                let y = 0.28 + Double(k) * 0.22
                text(row.0, at: sp(0.22, y), size: 12, anchor: .leading, opacity: f)
                pill(k == 0 && e(0.5, 0.54) > 0.5 ? "1,5 mm" : row.1, at: sp(0.7, y), opacity: f)
            }
            penScreen(sp(0.7, 0.28), tapAt: 0.4)
        case "sheetRuleList":
            let names = ["Stahl 1,0 mm", "Alu 2,0 mm", "Edelstahl 1,5 mm"]
            for (k, name) in names.enumerated() {
                let row = sr(0.14, 0.14 + Double(k) * 0.26, 0.72, 0.2)
                let start = 0.1 + Double(k) * 0.08
                let chosen = k == 1 ? e(0.5, 0.56) : 0
                srect(row, fill: k == 1 ? blue.opacity(0.08 + 0.2 * chosen) : Color.secondary.opacity(0.1), stroke: line, radius: 8,
                      opacity: e(start, start + 0.08) * f)
                text(name, at: sp(0.2, 0.24 + Double(k) * 0.26), size: 12, weight: .medium, anchor: .leading,
                     opacity: e(start, start + 0.08) * f)
                if k == 1 { text("✓", at: sp(0.8, 0.24 + Double(k) * 0.26), size: 15, weight: .bold, color: blue, opacity: chosen * f) }
            }
            penScreen(sp(0.5, 0.5), tapAt: 0.48)
        case "sheetDXF":
            path3(crossPattern, closed: true, color: blue, width: 2, opacity: f)
            path3([V(20, 12, 0), V(50, 12, 0), V(50, 38, 0), V(20, 38, 0)], closed: true, color: orange, width: 1.3,
                  dash: [4, 3], opacity: f)
            sarrow(from: sp(0.62, 0.5), to: sp(0.74, 0.4), opacity: e(0.36, 0.46) * f)
            fileCard("DXF", at: sp(0.84, 0.3), opacity: e(0.5, 0.62) * f)
            pen(at: V(35, 25, 0), tapAt: 0.2)
        case "sheetFlatDrawing":
            let sheet = sr(0.12, 0.06, 0.76, 0.88)
            paper(sheet, opacity: f)
            // Abwicklung als Kreuz auf dem Blatt
            let cx = W * 0.4, cy = H * 0.44, u = H * 0.012
            var cross = Path()
            let pts: [(Double, Double)] = [(-15, -25), (15, -25), (15, -13), (35, -13), (35, 13), (15, 13), (15, 25), (-15, 25),
                                           (-15, 13), (-35, 13), (-35, -13), (-15, -13)]
            cross.move(to: CGPoint(x: cx + pts[0].0 * u, y: cy + pts[0].1 * u))
            for q in pts.dropFirst() { cross.addLine(to: CGPoint(x: cx + q.0 * u, y: cy + q.1 * u)) }
            cross.closeSubpath()
            var c = context
            c.opacity = e(0.16, 0.3) * f
            c.stroke(cross, with: .color(Color.primary.opacity(0.8)), lineWidth: 1.5)
            srect(CGRect(x: cx - 15 * u, y: cy - 13 * u, width: 30 * u, height: 26 * u), stroke: orange, opacity: e(0.3, 0.4) * f)
            sline(CGPoint(x: cx - 35 * u, y: cy + 32 * u), CGPoint(x: cx + 35 * u, y: cy + 32 * u), color: blue, width: 1.2,
                  opacity: e(0.44, 0.52) * f)
            pill("140", at: CGPoint(x: cx, y: cy + 32 * u), opacity: e(0.48, 0.54) * f)
            for k in 0..<3 {
                srect(sr(0.66, 0.2 + Double(k) * 0.1, 0.18, 0.08), stroke: line, opacity: e(0.6 + Double(k) * 0.05, 0.66 + Double(k) * 0.05) * f)
            }
            text("PDF", at: sp(0.75, 0.84), size: 10, weight: .bold, color: blue, opacity: e(0.78, 0.84) * f)
        case "primBox":
            let a = e(0.24, 0.46), h = 30 * e(0.5, 0.74)
            let w = 60 * a, d = 40 * a
            dot(V(5, 5, 0), opacity: e(0.14, 0.18) * f)
            if h > 0.5 {
                box(V(5, 5, 0), V(w, d, h), top: soft.opacity(0.35), opacity: f)
            } else if a > 0.02 {
                poly([V(5, 5, 0), V(5 + w, 5, 0), V(5 + w, 5 + d, 0), V(5, 5 + d, 0)], fill: soft.opacity(0.3), stroke: blue,
                     opacity: f)
            }
            label("\(Int(w.rounded())) × \(Int(d.rounded())) × \(Int(h.rounded()))", at: V(35, 5, h + 18), opacity: e(0.28, 0.34) * f)
            pen(at: V(5, 5, 0), tapAt: 0.16)
            penHold(at: V(5 + w, 5 + d, h), from: 0.26, to: 0.78)
        case "primCylinder":
            let r = 22 * e(0.24, 0.46), h = 46 * e(0.5, 0.74)
            dot(V(35, 25, 0), opacity: e(0.14, 0.18) * f)
            if h > 0.5 {
                cyl(V(35, 25, 0), r: r, h: h, top: soft.opacity(0.35), opacity: f)
            } else if r > 0.5 {
                poly(ring(V(35, 25, 0), r), fill: soft.opacity(0.3), stroke: blue, opacity: f)
            }
            label("Ø \(Int((2 * r).rounded())) × \(Int(h.rounded()))", at: V(35, 25, h + 18), opacity: e(0.28, 0.34) * f)
            pen(at: V(35, 25, 0), tapAt: 0.16)
        case "primSphere":
            let r = 26 * e(0.26, 0.62)
            let c: V = V(35, 25, 26)
            dot(V(35, 25, 0), opacity: e(0.14, 0.18) * f)
            if r > 0.5 {
                // Die Kugel bleibt in dieser Projektion ein Kreis (Radius × 1,2247)
                let m = p(c.x, c.y, c.z)
                let screenR = r * 1.2247 * Double(min(size.width, size.height)) / 150
                srect(CGRect(x: Double(m.x) - screenR, y: Double(m.y) - screenR, width: 2 * screenR, height: 2 * screenR),
                      fill: soft.opacity(0.35), stroke: line, radius: screenR, width: 1.5, opacity: f)
                path3(ring(c, r), closed: true, color: line, width: 1, opacity: f)
            }
            label("Ø \(Int((2 * r).rounded()))", at: V(35, 25, 64), opacity: e(0.3, 0.36) * f)
            pen(at: V(35, 25, 0), tapAt: 0.16)
        case "primTorus":
            let k = e(0.26, 0.62)
            let ringR = 26 * k, tubeR = 8 * k
            dot(V(35, 25, 10), opacity: e(0.14, 0.18) * (1 - k) * f)
            if k > 0.05 {
                for j in 0..<24 {
                    let a = Double(j) / 24 * 2 * Double.pi
                    var tube: [V] = []
                    for i in 0..<12 {
                        let b = Double(i) / 12 * 2 * Double.pi
                        let rad = ringR + tubeR * cos(b)
                        tube.append(V(35 + cos(a) * rad, 25 + sin(a) * rad, 10 + tubeR * sin(b)))
                    }
                    path3(tube, closed: true, color: line, width: 1, opacity: f)
                }
                path3(ring(V(35, 25, 10), ringR + tubeR, n: 40), closed: true, color: blue, width: 1.6, opacity: f)
                path3(ring(V(35, 25, 10), ringR - tubeR, n: 40), closed: true, color: blue, width: 1.6, opacity: f)
            }
            label("Ring Ø 52 · Rohr Ø 16", at: V(35, 25, 40), opacity: e(0.6, 0.66) * f)
            pen(at: V(35, 25, 10), tapAt: 0.16)
        case "primCone":
            let r = 22 * e(0.24, 0.46), h = 48 * e(0.5, 0.74)
            dot(V(35, 25, 0), opacity: e(0.14, 0.18) * f)
            if r > 0.5 {
                poly(ring(V(35, 25, 0), r), fill: soft.opacity(0.2), stroke: line, opacity: f)
                if h > 0.5 {
                    var front: [V] = [V(35, 25, h)]
                    for j in 0...16 {
                        let a = -Double.pi / 4 + Double(j) / 16 * Double.pi
                        front.append(V(35 + cos(a) * r, 25 + sin(a) * r, 0))
                    }
                    poly(front, fill: fill, stroke: line, opacity: f)
                }
            }
            label("Ø \(Int((2 * r).rounded())) × \(Int(h.rounded()))", at: V(35, 25, h + 16), opacity: e(0.28, 0.34) * f)
            pen(at: V(35, 25, 0), tapAt: 0.16)
        case "sketchSection":
            let k = e(0.34, 0.56)
            box(V(0, 0, 0), V(70, 50, 20))
            if k < 0.98 { box(V(0, 0, 20), V(70, 50, 20), opacity: (1 - k) * f) }
            poly([V(0, 0, 20), V(70, 0, 20), V(70, 50, 20), V(0, 50, 20)], fill: orange.opacity(0.18), stroke: orange,
                 opacity: k * f)
            var shift = -20.0
            while shift < 70 {
                let xa = max(shift, 0), xb = min(shift + 25, 70)
                if xb > xa {
                    seg(V(xa, (xa - shift) * 2, 20), V(xb, (xb - shift) * 2, 20), color: orange, width: 1, opacity: k * 0.8 * f)
                }
                shift += 8
            }
            path3(ring(V(35, 25, 20), 12, n: 24), closed: true, color: blue, width: 2.2, opacity: f)
            pill("Schnittansicht", at: sp(0.5, 0.1), opacity: f)
            penScreen(sp(0.5, 0.1), tapAt: 0.26)
            label("Skizze liegt frei", at: V(35, 25, 34), opacity: e(0.58, 0.64) * f)
        case "stress":
            // Wand links, Balken ragt heraus; Kraft am freien Ende, danach Farben von rot (Einspannung) nach blau
            box(V(-8, 5, 0), V(8, 40, 52))
            poly([V(0, 5, 20), V(0, 45, 20), V(0, 45, 30), V(0, 5, 30)], fill: Color.green.opacity(0.6),
                 opacity: e(0.16, 0.22) * f)
            let done = e(0.56, 0.72)
            let sag = 9 * done
            let pieces = 8
            for j in 0..<pieces {
                let x0 = Double(j) * 10, x1 = x0 + 10
                let z0 = 30 - sag * (x0 / 80) * (x0 / 80), z1 = 30 - sag * (x1 / 80) * (x1 / 80)
                let c = StressColors.color(Int((1 - Double(j) / Double(pieces - 1)) * Double(StressColors.binCount - 1)))
                let tint = Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
                let top: [V] = [V(x0, 5, z0), V(x1, 5, z1), V(x1, 45, z1), V(x0, 45, z0)]
                let front: [V] = [V(x0, 45, z0 - 10), V(x1, 45, z1 - 10), V(x1, 45, z1), V(x0, 45, z0)]
                poly(front, fill: fill, stroke: line)
                poly(top, fill: Color.secondary.opacity(0.05), stroke: line)
                poly(front, fill: tint.opacity(0.85), opacity: done * f)
                poly(top, fill: tint.opacity(0.7), opacity: done * f)
            }
            let tipZ = 30 - sag
            seg(V(72, 25, tipZ + 30), V(72, 25, tipZ + 2), color: orange, width: 4, opacity: e(0.36, 0.42) * f)
            dot(V(72, 25, tipZ), radius: 5, color: orange, opacity: e(0.36, 0.42) * f)
            label("5 kg · PLA", at: V(72, 25, tipZ + 40), opacity: e(0.42, 0.48) * f)
            label("Schwachstelle", at: V(8, 45, 44), opacity: e(0.72, 0.8) * f)
            pen(at: V(0, 25, 25), tapAt: 0.18)
            pen(at: V(72, 25, 30), tapAt: 0.34)
        case "sketchView3D":
            // Körper mit Skizze dreht sich um die Hochachse; der Stift zeichnet dabei weiter auf der Deckfläche
            let turn = 0.9 * e(0.3, 0.72)
            func spin(_ x: Double, _ y: Double, _ z: Double) -> V {
                let dx = x - 35, dy = y - 25
                return V(35 + dx * cos(turn) - dy * sin(turn), 25 + dx * sin(turn) + dy * cos(turn), z)
            }
            let low: [V] = [spin(0, 0, 0), spin(70, 0, 0), spin(70, 50, 0), spin(0, 50, 0)]
            let high: [V] = [spin(0, 0, 18), spin(70, 0, 18), spin(70, 50, 18), spin(0, 50, 18)]
            for j in 0..<4 {
                let m = (j + 1) % 4
                poly([low[j], low[m], high[m], high[j]], fill: fill, stroke: line)
            }
            poly(high, fill: soft.opacity(0.2), stroke: blue)
            let drawn: [V] = [spin(14, 12, 18), spin(56, 12, 18), spin(56, 38, 18), spin(14, 38, 18)]
            path3(drawn, closed: true, color: blue, width: 2.2, opacity: f)
            path3(ring(V(35, 25, 18), 9, n: 20), progress: e(0.74, 0.88), closed: true, color: blue, width: 2.2, opacity: f)
            pill("3D-Ansicht", at: sp(0.5, 0.1), opacity: f)
            penScreen(sp(0.5, 0.1), tapAt: 0.2)
            penHold(at: V(44, 25, 18), from: 0.74, to: 0.88)
        case "sheetBendTable":
            let rows = ["Nr.   Winkel   Radius", "1      90°       R 2", "2      90°       R 2", "3      45°       R 2"]
            for (k, row) in rows.enumerated() {
                let rect = sr(0.08, 0.14 + Double(k) * 0.18, 0.56, 0.16)
                let start = 0.1 + Double(k) * 0.1
                srect(rect, fill: k == 0 ? Color.secondary.opacity(0.15) : nil, stroke: line, opacity: e(start, start + 0.1) * f)
                text(row, at: sp(0.11, 0.22 + Double(k) * 0.18), size: 11, weight: k == 0 ? .semibold : .regular, anchor: .leading,
                     opacity: e(start, start + 0.1) * f)
            }
            sarrow(from: sp(0.67, 0.5), to: sp(0.76, 0.5), opacity: e(0.56, 0.64) * f)
            fileCard("CSV", at: sp(0.87, 0.5), opacity: e(0.62, 0.72) * f)
        case "joint":
            // Kasten mit Deckel: Deckel antippen, Scharnierkante antippen, der Deckel schwenkt auf
            box(V(0, 0, 0), V(70, 50, 22))
            let chosen = e(0.16, 0.22)
            let axisOn = e(0.44, 0.5)
            let swing = 1.15 * e(0.6, 0.84)
            flap(V(0, 0, 22), V(70, 0, 22), out: V(0, 1, 0), len: 50, angle: swing, color: soft.opacity(0.3 + 0.4 * chosen))
            seg(V(-10, 0, 22), V(80, 0, 22), color: orange, width: 2.5, dash: [6, 4], opacity: axisOn * f)
            dot(V(35, 0, 22), radius: 4, color: orange, opacity: axisOn * f)
            label("Drehgelenk", at: V(35, 0, 62), opacity: e(0.52, 0.58) * f)
            pen(at: V(35, 30, 22), tapAt: 0.16)
            pen(at: V(60, 0, 22), tapAt: 0.44)
        case "assembly":
            // Arm aus zwei Gliedern: erst hebt das erste Gelenk alles, dann knickt das zweite nur das Vorderteil
            box(V(0, 14, 0), V(16, 22, 14))
            let lift = 0.15 + 0.75 * e(0.2, 0.5)
            let bend = -1.1 * e(0.52, 0.8)
            let a: V = V(8, 25, 14)
            let b: V = V(a.x + cos(lift) * 36, 25, a.z + sin(lift) * 36)
            let c: V = V(b.x + cos(lift + bend) * 28, 25, b.z + sin(lift + bend) * 28)
            seg(a, b, color: line, width: 9, opacity: f)
            seg(b, c, color: soft, width: 8, opacity: f)
            dot(a, radius: 5, color: orange, opacity: f)
            dot(b, radius: 5, color: e(0.5, 0.54) > 0.5 ? orange : blue, opacity: f)
            // Zwei Regler oben links
            for k in 0..<2 {
                let y = 0.13 + Double(k) * 0.12
                let part = k == 0 ? e(0.2, 0.5) : e(0.52, 0.8)
                sline(sp(0.07, y), sp(0.4, y), color: Color.secondary.opacity(0.35), width: 3, opacity: f)
                sline(sp(0.07, y), sp(0.07 + 0.33 * part, y), color: blue, width: 3, opacity: f)
                let knob = sp(0.07 + 0.33 * part, y)
                srect(CGRect(x: Double(knob.x) - 6, y: Double(knob.y) - 6, width: 12, height: 12), fill: Color.white,
                      stroke: blue, radius: 6, width: 2, opacity: f)
            }
            penScreen(sp(0.07 + 0.33 * e(0.2, 0.5), 0.13), tapAt: 0.2)
            label("alles Dahinter fährt mit", at: V(46, 25, 70), opacity: e(0.3, 0.36) * (1 - e(0.5, 0.56)) * f)
            label("nur das Vorderteil", at: V(46, 25, 70), opacity: e(0.6, 0.66) * f)
        case "startAI":
            // Sprechblase mit Auftrag, daraus wächst Schritt für Schritt ein Körper
            let ask = e(0.06, 0.14)
            srect(sr(0.06, 0.08, 0.5, 0.2), fill: Color.secondary.opacity(0.14), stroke: line, radius: 9, opacity: ask * f)
            text("Halter 60 × 40, 2 Löcher", at: sp(0.1, 0.18), size: 11, weight: .semibold, anchor: .leading, opacity: ask * f)
            let plate = e(0.3, 0.42), wall = e(0.44, 0.58), holes = e(0.6, 0.72)
            if plate > 0.01 { box(V(0, 0, 0), V(60, 40, 6 * plate), opacity: f) }
            if wall > 0.01 { box(V(0, 0, 6), V(8, 40, 30 * wall), opacity: f) }
            path3(ring(V(26, 20, 6), 5, n: 20), closed: true, color: blue, width: 2, opacity: holes * f)
            path3(ring(V(46, 20, 6), 5, n: 20), closed: true, color: blue, width: 2, opacity: holes * f)
            pill("✦ baut …", at: sp(0.78, 0.18), opacity: e(0.24, 0.3) * (1 - e(0.74, 0.8)) * f)
            pill("60 × 40 × 36 ✓", at: sp(0.76, 0.18), color: Color.green, opacity: e(0.78, 0.84) * f)
        case "insFonts":
            // Seite mit Schriften: eine antippen, sie landet in der Schriftliste
            srect(sr(0.08, 0.14, 0.84, 0.6), fill: Color.secondary.opacity(0.08), stroke: line, radius: 10, opacity: f)
            let samples = ["Aa", "Bb", "Cc"]
            for k in 0..<3 {
                let rect = sr(0.14 + Double(k) * 0.26, 0.26, 0.2, 0.28)
                let on = k == 1 ? e(0.3, 0.38) : 0
                srect(rect, fill: blue.opacity(0.08 + 0.5 * on), stroke: on > 0.4 ? blue : line, radius: 8, opacity: f)
                text(samples[k], at: CGPoint(x: Double(rect.midX), y: Double(rect.midY)), size: 20, weight: .bold,
                     color: on > 0.5 ? Color.white : Color.primary, opacity: f)
            }
            penScreen(sp(0.5, 0.4), tapAt: 0.3)
            pill("Download", at: sp(0.5, 0.66), opacity: e(0.4, 0.46) * (1 - e(0.6, 0.66)) * f)
            pill("In der Schriftliste ✓", at: sp(0.5, 0.88), color: Color.green, opacity: e(0.66, 0.74) * f)
        case "genSign":
            // Build 208: Platte erscheint, die Buchstaben zeichnen sich und wachsen aus der Platte
            let appear = e(0.04, 0.14) * f
            let draw = e(0.2, 0.52)
            let lift = e(0.58, 0.8)
            let o = V(10, 18, 0)
            box(o, V(50, 20, 2), top: Color.secondary.opacity(0.08), opacity: appear)
            let z: Double = 2 + 2.5 * lift
            // Drei einfache Buchstaben: A, B, C
            let a: [V] = [V(o.x + 8, o.y + 5, z), V(o.x + 12, o.y + 15, z), V(o.x + 16, o.y + 5, z)]
            let bar: [V] = [V(o.x + 9.6, o.y + 9, z), V(o.x + 14.4, o.y + 9, z)]
            let b: [V] = [V(o.x + 21, o.y + 5, z), V(o.x + 21, o.y + 15, z), V(o.x + 26, o.y + 14, z), V(o.x + 26, o.y + 10.5, z),
                          V(o.x + 21, o.y + 10, z), V(o.x + 27, o.y + 9, z), V(o.x + 27, o.y + 5.5, z), V(o.x + 21, o.y + 5, z)]
            let c: [V] = [V(o.x + 41, o.y + 13.5, z), V(o.x + 38, o.y + 15, z), V(o.x + 34, o.y + 13, z), V(o.x + 33, o.y + 10, z),
                          V(o.x + 34, o.y + 7, z), V(o.x + 38, o.y + 5, z), V(o.x + 41, o.y + 6.5, z)]
            path3(a, progress: draw, color: blue, width: 2.4, opacity: f)
            path3(bar, progress: draw, color: blue, width: 2.4, opacity: f)
            path3(b, progress: draw, color: blue, width: 2.4, opacity: f)
            path3(c, progress: draw, color: blue, width: 2.4, opacity: f)
            pill("Text eintippen", at: sp(0.5, 0.1), opacity: e(0.2, 0.26) * (1 - e(0.52, 0.58)) * f)
            pill("erhaben, vertieft oder ausgeschnitten", at: sp(0.5, 0.1), opacity: e(0.6, 0.66) * (1 - e(0.9, 0.96)) * f)
        case "genSpacer":
            // Build 207: Scheibe, Buchse und Bundbuchse erscheinen nebeneinander, eine Schraube fährt durch die Buchse
            let first = e(0.05, 0.18) * f
            let second = e(0.2, 0.34) * f
            let third = e(0.36, 0.5) * f
            let drive = e(0.58, 0.86)
            cyl(V(14, 26, 0), r: 7, h: 1.5, top: Color.secondary.opacity(0.08), opacity: first)
            path3(ring(V(14, 26, 1.5), 3, n: 20), closed: true, color: blue, width: 1.6, opacity: first)
            cyl(V(34, 26, 0), r: 6, h: 14, top: Color.secondary.opacity(0.08), opacity: second)
            path3(ring(V(34, 26, 14), 3, n: 20), closed: true, color: blue, width: 1.6, opacity: second)
            cyl(V(56, 26, 0), r: 9, h: 2, top: Color.secondary.opacity(0.08), opacity: third)
            cyl(V(56, 26, 2), r: 5.5, h: 10, top: Color.secondary.opacity(0.08), opacity: third)
            path3(ring(V(56, 26, 12), 3, n: 20), closed: true, color: blue, width: 1.6, opacity: third)
            // Schraube von oben durch die Buchse
            let screwZ: Double = 34 - 18 * drive
            path3([V(34, 26, screwZ), V(34, 26, screwZ + 16)], color: line, width: 3, opacity: e(0.54, 0.6) * f)
            path3(ring(V(34, 26, screwZ + 16), 4.5, n: 20), closed: true, color: line, width: 2, opacity: e(0.54, 0.6) * f)
            pill("Scheibe · Buchse · Bundbuchse", at: sp(0.5, 0.1), opacity: e(0.36, 0.42) * (1 - e(0.9, 0.96)) * f)
        case "genSnapFit":
            // Build 206: Haken steht auf dem Sockel, die Wand kommt von oben, der Haken federt zurück und rastet ein
            let appear = e(0.04, 0.14) * f
            let down = e(0.24, 0.6)
            let o = V(22, 24, 0)
            // Auslenkung: am größten, während die Nase durch das Fenster geht
            let bend: Double = sin(min(max((down - 0.25) / 0.6, 0), 1) * Double.pi) * 3
            box(V(o.x - 8, o.y - 4, 0), V(34, 12, 3), top: Color.secondary.opacity(0.08), opacity: appear)
            let foot = V(o.x, o.y, 3)
            let tipX: Double = o.x - bend
            let beam: [V] = [foot, V(tipX, o.y, 27), V(tipX + 4, o.y, 27), V(tipX + 4, o.y, 29), V(tipX + 1, o.y, 34),
                             V(tipX - 2, o.y, 34), V(o.x - 3, o.y, 3)]
            path3(beam, closed: true, color: blue, width: 2, opacity: appear)
            // Wand mit Fenster, im Schnitt: zwei Blöcke links und rechts vom Haken
            let wallZ: Double = 44 - 37 * down
            let wall: [V] = [V(o.x + 1.2, o.y, wallZ), V(o.x + 14, o.y, wallZ), V(o.x + 14, o.y, wallZ + 20), V(o.x + 1.2, o.y, wallZ + 20)]
            let other: [V] = [V(o.x - 16, o.y, wallZ), V(o.x - 6.5, o.y, wallZ), V(o.x - 6.5, o.y, wallZ + 20), V(o.x - 16, o.y, wallZ + 20)]
            path3(wall, closed: true, color: line, width: 1.4, opacity: e(0.16, 0.24) * f)
            path3(other, closed: true, color: line, width: 1.4, opacity: e(0.16, 0.24) * f)
            pill("federt zurück …", at: sp(0.5, 0.1), opacity: e(0.3, 0.36) * (1 - e(0.58, 0.64)) * f)
            pill("… und rastet ein", at: sp(0.5, 0.1), opacity: e(0.66, 0.72) * (1 - e(0.9, 0.96)) * f)
        case "genBearing":
            // Build 205: zwei Ringe erscheinen, die Rollen dazwischen, dann dreht sich der Innenring
            let appear = e(0.04, 0.16) * f
            let gather = e(0.2, 0.5)
            let turn = e(0.56, 0.9)
            let c = V(34, 28, 6)
            path3(ring(c, 22, n: 48), closed: true, color: line, width: 1.6, opacity: appear)
            path3(ring(c, 18, n: 48), closed: true, color: line, width: 1.2, opacity: appear)
            path3(ring(c, 9, n: 36), closed: true, color: line, width: 1.2, opacity: appear)
            path3(ring(c, 5, n: 24), closed: true, color: line, width: 1.6, opacity: appear)
            let rollers = 8
            for index in 0..<rollers {
                let shown: Double = min(max(gather * Double(rollers) - Double(index), 0), 1)
                let angle: Double = 2 * Double.pi * Double(index) / Double(rollers) + turn * Double.pi / 4
                let m = V(c.x + 13.5 * cos(angle), c.y + 13.5 * sin(angle), c.z)
                path3(ring(m, 4, n: 20), closed: true, color: blue, width: 1.8, opacity: shown * f)
            }
            // Marke am Innenring zeigt die Drehung
            let mark: Double = turn * Double.pi / 2
            path3([V(c.x + 5 * cos(mark), c.y + 5 * sin(mark), c.z), V(c.x + 9 * cos(mark), c.y + 9 * sin(mark), c.z)],
                  color: blue, width: 2.2, opacity: appear)
            pill("in einem Stück gedruckt", at: sp(0.5, 0.1), opacity: e(0.22, 0.28) * (1 - e(0.5, 0.56)) * f)
            pill("läuft auf Rollen", at: sp(0.5, 0.1), opacity: e(0.58, 0.64) * (1 - e(0.9, 0.96)) * f)
        case "genSpring":
            // Build 204: Zickzack-Feder zeichnet sich, wird zusammengedrückt und federt zurück
            let draw = e(0.05, 0.4)
            let press = e(0.5, 0.64) - e(0.72, 0.86)
            let o = V(10, 16, 0)
            let total: Double = 46 - 14 * press
            let plate = 4.0
            let wide = 18.0
            box(o, V(plate, wide, 5), top: Color.secondary.opacity(0.08), opacity: f)
            box(V(o.x + total - plate, o.y, 0), V(plate, wide, 5), top: Color.secondary.opacity(0.08), opacity: f)
            var meander: [V] = []
            let blades = 7
            let span: Double = total - 2 * plate
            for index in 0...blades {
                let x: Double = o.x + plate + span * Double(index) / Double(blades)
                let low: Double = o.y + 1.5
                let high: Double = o.y + wide - 1.5
                if index % 2 == 0 {
                    meander.append(V(x, low, 5))
                    meander.append(V(x, high, 5))
                } else {
                    meander.append(V(x, high, 5))
                    meander.append(V(x, low, 5))
                }
            }
            path3(meander, progress: draw, color: blue, width: 2.2, opacity: f)
            pill("Zickzack-Feder", at: sp(0.5, 0.1), opacity: e(0.06, 0.12) * (1 - e(0.42, 0.48)) * f)
            pill("federt auf Druck und Zug", at: sp(0.5, 0.1), opacity: e(0.5, 0.56) * (1 - e(0.86, 0.92)) * f)
        case "genVent":
            // Build 203: Platte mit vier Löchern, Ringe und Speichen zeichnen sich von innen nach außen
            let appear = e(0.03, 0.12) * f
            let grow = e(0.2, 0.62)
            let o = V(12, 8, 0)
            let side = 40.0
            box(o, V(side, side, 2), top: Color.secondary.opacity(0.06), opacity: appear)
            let c = V(o.x + side / 2, o.y + side / 2, 2)
            for corner in 0..<4 {
                let dx: Double = corner % 2 == 0 ? -15 : 15
                let dy: Double = corner < 2 ? -15 : 15
                path3(ring(V(c.x + dx, c.y + dy, 2), 1.6, n: 12), closed: true, color: line, width: 1.2, opacity: appear)
            }
            for level in 0..<4 {
                let radius: Double = 4 + 4.3 * Double(level)
                let shown: Double = min(max(grow * 4 - Double(level), 0), 1)
                path3(ring(c, radius, n: 36), closed: true, color: blue, width: 1.6, opacity: shown * f)
            }
            for spoke in 0..<4 {
                let angle: Double = Double.pi / 4 + Double.pi / 2 * Double(spoke)
                path3([V(c.x + 4 * cos(angle), c.y + 4 * sin(angle), 2), V(c.x + 17 * cos(angle), c.y + 17 * sin(angle), 2)],
                      progress: grow, color: blue, width: 2, opacity: f)
            }
            pill("Lüfter 80 mm", at: sp(0.5, 0.1), opacity: e(0.04, 0.1) * (1 - e(0.22, 0.28)) * f)
            pill("Ringe und Speichen", at: sp(0.5, 0.1), opacity: e(0.3, 0.36) * (1 - e(0.8, 0.86)) * f)
        case "genPulley":
            // Build 202: zwei Scheiben, ein Riemen läuft um beide – die kleine dreht schneller
            let appear = e(0.03, 0.12) * f
            let run: Double = t
            let small = V(20, 30, 0)
            let large = V(50, 30, 0)
            let radiusSmall = 7.0, radiusLarge = 13.0
            path3(ring(small, radiusSmall, n: 28), closed: true, color: blue, width: 2, opacity: appear)
            path3(ring(large, radiusLarge, n: 36), closed: true, color: blue, width: 2, opacity: appear)
            // Riemen: obere und untere Gerade (Tangenten grob waagerecht versetzt)
            let lean: Double = (radiusLarge - radiusSmall) / 30
            path3([V(small.x - radiusSmall * lean, small.y + radiusSmall, 0), V(large.x - radiusLarge * lean, large.y + radiusLarge, 0)],
                  color: line, width: 2.4, opacity: appear)
            path3([V(small.x - radiusSmall * lean, small.y - radiusSmall, 0), V(large.x - radiusLarge * lean, large.y - radiusLarge, 0)],
                  color: line, width: 2.4, opacity: appear)
            // Markierungen drehen mit: klein schneller als groß
            let turnSmall: Double = 2 * Double.pi * run * 2
            let turnLarge: Double = turnSmall * radiusSmall / radiusLarge
            path3([small, V(small.x + radiusSmall * cos(turnSmall), small.y + radiusSmall * sin(turnSmall), 0)], color: blue,
                  width: 1.6, opacity: appear)
            path3([large, V(large.x + radiusLarge * cos(turnLarge), large.y + radiusLarge * sin(turnLarge), 0)], color: blue,
                  width: 1.6, opacity: appear)
            pill("Profil · Zähne", at: sp(0.5, 0.1), opacity: e(0.04, 0.1) * (1 - e(0.3, 0.36)) * f)
            pill("Riemen", at: sp(0.5, 0.1), opacity: e(0.4, 0.46) * (1 - e(0.84, 0.9)) * f)
        case "genHook":
            // Build 201: Seitenprofil zeichnet sich, wird zur Breite ausgezogen, eine Last hängt sich ein
            let draw = e(0.05, 0.4)
            let widen = e(0.44, 0.62)
            let hang = e(0.68, 0.84)
            let o = V(26, 22, 0)
            // Profil in der X/Z-Ebene: Platte hoch, Arm nach vorn, Lippe hoch
            let shape: [V] = [V(o.x, o.y, 0), V(o.x + 22, o.y, 0), V(o.x + 22, o.y, 10), V(o.x + 18, o.y, 10),
                              V(o.x + 18, o.y, 4), V(o.x + 4, o.y, 4), V(o.x + 4, o.y, 34), V(o.x, o.y, 34)]
            let deep: Double = 14 * widen
            path3(shape.map { V($0.x, $0.y + deep, $0.z) }, closed: true, color: line, width: 1.2, opacity: widen * f)
            for corner in shape {
                path3([corner, V(corner.x, corner.y + deep, corner.z)], color: line, width: 1, opacity: widen * f)
            }
            path3(shape, progress: draw, closed: true, color: blue, width: 2, opacity: f)
            // Last: ein Ring hängt in der Öffnung
            path3(ring(V(o.x + 11, o.y + 7, 4 + 16 * (1 - hang)), 5, n: 20).map { V($0.x, o.y + 7, 9 + 16 * (1 - hang) + ($0.y - o.y - 7)) },
                  closed: true, color: Color.orange, width: 2.4, opacity: e(0.64, 0.7) * f)
            pill("Seitenprofil", at: sp(0.5, 0.1), opacity: e(0.06, 0.12) * (1 - e(0.4, 0.46)) * f)
            pill("Breite", at: sp(0.5, 0.1), opacity: e(0.46, 0.52) * (1 - e(0.64, 0.7)) * f)
        case "genClip":
            // Build 200: Clip liegt auf der Wand, das Rohr drückt sich von vorn hinein und rastet ein
            let appear = e(0.03, 0.12) * f
            let push = e(0.3, 0.56)
            let c = V(34, 30, 0)
            // Grundplatte
            box(V(c.x - 20, c.y - 5, 0), V(40, 10, 2.5), top: Color.secondary.opacity(0.08), opacity: appear)
            // offener Ring (Öffnung oben), in der X/Z-Ebene
            var arc: [V] = []
            for step in 0...40 {
                // von 145° unten herum bis 395°: oben bleibt die Öffnung frei
                let angle: Double = (145 + 250 * Double(step) / 40) * Double.pi / 180
                arc.append(V(c.x + 9 * cos(angle), c.y, 11.5 + 9 * sin(angle)))
            }
            path3(arc, color: blue, width: 3, opacity: appear)
            // Rohr kommt von oben
            let lift: Double = 22 * (1 - push)
            path3(ring(V(c.x, c.y, 11.5 + lift), 7.4, n: 28).map { V($0.x, c.y, 11.5 + lift + ($0.y - c.y)) }, closed: true,
                  color: line, width: 2, opacity: e(0.2, 0.28) * f)
            pill("Schnappclip", at: sp(0.5, 0.1), opacity: e(0.04, 0.1) * (1 - e(0.24, 0.3)) * f)
            pill("Rastet ein ✓", at: sp(0.72, 0.86), color: Color.green, opacity: e(0.6, 0.68) * (1 - e(0.86, 0.92)) * f)
        case "genKnob":
            // Build 199: Sterngriff erscheint, die Mutter fällt in die Tasche, der Griff dreht sich
            let appear = e(0.03, 0.12) * f
            let drop = e(0.26, 0.46)
            let spin: Double = 2 * Double.pi * e(0.56, 0.9) / 5
            let c = V(34, 28, 0)
            let top = 8.0
            // Umriss des Sterns: fünf Lappen
            var star: [V] = []
            for step in 0..<60 {
                let angle: Double = 2 * Double.pi * Double(step) / 60 + spin
                let radius: Double = 15 + 3.2 * cos(5 * (angle - spin))
                star.append(V(c.x + radius * cos(angle), c.y + radius * sin(angle), top))
            }
            path3(star.map { V($0.x, $0.y, 0) }, closed: true, color: line, width: 1, opacity: appear * 0.6)
            path3(star, closed: true, color: blue, width: 1.8, opacity: appear)
            // Sechskant-Tasche und Mutter
            var pocket: [V] = []
            var nut: [V] = []
            for corner in 0..<6 {
                let angle: Double = Double.pi / 3 * Double(corner) + spin
                pocket.append(V(c.x + 5 * cos(angle), c.y + 5 * sin(angle), top))
                nut.append(V(c.x + 4.4 * cos(angle), c.y + 4.4 * sin(angle), top + 14 * (1 - drop)))
            }
            path3(pocket, closed: true, color: line, width: 1.2, opacity: appear)
            path3(nut, closed: true, color: blue, width: 2.2, opacity: e(0.22, 0.3) * f)
            pill("Stern · Rändel · Glatt", at: sp(0.5, 0.1), opacity: e(0.04, 0.1) * (1 - e(0.22, 0.28)) * f)
            pill("Mutter M6", at: sp(0.5, 0.1), opacity: e(0.3, 0.36) * (1 - e(0.5, 0.56)) * f)
        case "genPipe":
            // Build 198: Verbinder steht aufrecht, unten steckt er in ein Rohr, von oben schiebt sich eines darüber
            let appear = e(0.03, 0.12) * f
            let plug = e(0.22, 0.42)
            let slide = e(0.5, 0.72)
            let c = V(34, 28, 0)
            // Rohr unten (in das der Verbinder steckt) kommt von unten heran
            cyl(V(c.x, c.y, -14 + 12 * plug), r: 12, h: 12, top: Color.secondary.opacity(0.1), opacity: e(0.16, 0.24) * f)
            // Verbinder: unten dick, oben schlanker
            cyl(V(c.x, c.y, 0), r: 10, h: 12, top: blue.opacity(0.2), opacity: appear)
            cyl(V(c.x, c.y, 12), r: 8, h: 12, top: blue.opacity(0.28), opacity: appear)
            // Rohr oben schiebt sich über das obere Ende
            cyl(V(c.x, c.y, 34 - 18 * slide), r: 9.5, h: 12, top: Color.secondary.opacity(0.1), opacity: e(0.46, 0.54) * f)
            pill("Steckt in", at: sp(0.5, 0.1), opacity: e(0.18, 0.24) * (1 - e(0.42, 0.48)) * f)
            pill("Geht über", at: sp(0.5, 0.1), opacity: e(0.5, 0.56) * (1 - e(0.8, 0.86)) * f)
        case "genHinge":
            // Build 197: zwei Blätter liegen flach, das vordere klappt um die Rolle hoch und wieder zurück
            let appear = e(0.03, 0.12) * f
            let fold = e(0.3, 0.55) * (1 - e(0.68, 0.9))
            let long = 44.0, wide = 16.0, thick = 2.5
            let o = V(12, 26, 0)
            // Blatt A (hinten, liegt still)
            box(V(o.x, o.y - wide, 0), V(long, wide, thick), top: Color.secondary.opacity(0.08), opacity: appear)
            // Blatt B klappt um die Achse (y = o.y) nach oben: Winkel 0 = flach, 90° = senkrecht
            let turn: Double = fold * Double.pi * 0.55
            let reachY: Double = wide * cos(turn)
            let reachZ: Double = wide * sin(turn)
            poly([V(o.x, o.y, thick), V(o.x + long, o.y, thick), V(o.x + long, o.y + reachY, thick + reachZ),
                  V(o.x, o.y + reachY, thick + reachZ)], fill: blue.opacity(0.22), stroke: blue, opacity: appear)
            // Rolle als Reihe kurzer Stücke entlang der Achse
            for piece in 0..<5 {
                let from: Double = o.x + long * Double(piece) / 5 + 0.8
                let to: Double = o.x + long * Double(piece + 1) / 5 - 0.8
                path3([V(from, o.y, thick + 1.2), V(to, o.y, thick + 1.2)], color: piece % 2 == 0 ? line : blue, width: 4,
                      opacity: appear)
            }
            pill("Am Stück gedruckt", at: sp(0.5, 0.1), opacity: e(0.05, 0.11) * (1 - e(0.26, 0.32)) * f)
            pill("0° – 180°", at: sp(0.5, 0.1), opacity: e(0.34, 0.4) * (1 - e(0.84, 0.9)) * f)
        case "genGear":
            // Build 196: zwei Räder im Eingriff drehen gegeneinander – das kleine schneller
            let appear = e(0.03, 0.12) * f
            let turning: Double = 2 * Double.pi * t * 0.25
            let teethA = 8, teethB = 14
            let unit = 2.4
            let centerA = V(18, 30, 0)
            let spacing: Double = unit * Double(teethA + teethB) / 2
            let centerB = V(18 + spacing, 30, 0)
            for wheel in 0..<2 {
                let teeth: Int = wheel == 0 ? teethA : teethB
                let middle: V = wheel == 0 ? centerA : centerB
                let pitchRadius: Double = unit * Double(teeth) / 2
                let start: Double = wheel == 0 ? turning
                                               : Double.pi + Double.pi / Double(teethB) - turning * Double(teethA) / Double(teethB)
                var outline: [V] = []
                let part: Double = 2 * Double.pi / Double(teeth)
                for tooth in 0..<teeth {
                    let angle: Double = start + part * Double(tooth)
                    // je Zahn vier Punkte: Fuß, Kopf, Kopf, Fuß
                    let steps: [(Double, Double)] = [(-0.3, -1.1), (-0.14, 1), (0.14, 1), (0.3, -1.1)]
                    for (share, height) in steps {
                        let radius: Double = pitchRadius + unit * height
                        let at: Double = angle + part * share
                        outline.append(V(middle.x + radius * cos(at), middle.y + radius * sin(at), 0))
                    }
                }
                path3(outline, closed: true, color: wheel == 0 ? blue : line, width: 1.6, opacity: appear)
                path3(ring(middle, 2.2, n: 16), closed: true, color: line, width: 1, opacity: appear)
            }
            pill("Modul · Zähne", at: sp(0.5, 0.1), opacity: e(0.04, 0.1) * (1 - e(0.3, 0.36)) * f)
            pill("8 : 14", at: sp(0.5, 0.1), opacity: e(0.38, 0.44) * (1 - e(0.84, 0.9)) * f)
        case "genGrille":
            // Build 194: Platte erscheint, Waben füllen das Feld Reihe für Reihe, dann dreht das Muster auf Rauten
            let plateIn = e(0.04, 0.16)
            let filling = e(0.2, 0.56)
            let swap = e(0.64, 0.78)
            let o = V(8, 8, 0)
            let size = V(58, 40, 2.5)
            box(o, size, top: Color.secondary.opacity(0.06), opacity: plateIn * f)
            let top = size.z
            // Rahmen innen
            let rim = 5.0
            path3([V(o.x + rim, o.y + rim, top), V(o.x + size.x - rim, o.y + rim, top),
                   V(o.x + size.x - rim, o.y + size.y - rim, top), V(o.x + rim, o.y + size.y - rim, top)],
                  closed: true, color: line, width: 1, opacity: plateIn * f)
            // Öffnungen: vier Reihen, jede zweite versetzt; erst Sechsecke, dann Rauten
            let pitch = 9.0
            let rows = 4, columns = 5
            for row in 0..<rows {
                for column in 0..<columns {
                    let shift: Double = row % 2 == 0 ? 0 : pitch / 2
                    let cx: Double = o.x + rim + 5.5 + Double(column) * pitch + shift
                    let cy: Double = o.y + rim + 4.5 + Double(row) * pitch * 0.82
                    guard cx < o.x + size.x - rim - 3.5 else { continue }
                    let order: Double = Double(row * columns + column) / Double(rows * columns)
                    let shown: Double = min(max((filling - order * 0.8) / 0.2, 0), 1)
                    guard shown > 0.01 else { continue }
                    let radius = 3.6
                    var hexagon: [V] = []
                    for corner in 0..<6 {
                        let angle: Double = Double.pi / 6 + Double.pi / 3 * Double(corner)
                        hexagon.append(V(cx + radius * cos(angle), cy + radius * sin(angle), top))
                    }
                    path3(hexagon, closed: true, color: blue, width: 1.4, opacity: shown * (1 - swap) * f)
                    let diamond: [V] = [V(cx + 4.2, cy, top), V(cx, cy + 2.6, top), V(cx - 4.2, cy, top), V(cx, cy - 2.6, top)]
                    path3(diamond, closed: true, color: blue, width: 1.4, opacity: shown * swap * f)
                }
            }
            pill("Platte mit Rahmen", at: sp(0.5, 0.1), opacity: e(0.03, 0.09) * (1 - e(0.18, 0.24)) * f)
            pill("Wabe", at: sp(0.5, 0.1), opacity: e(0.24, 0.3) * (1 - e(0.6, 0.66)) * f)
            pill("Raute", at: sp(0.5, 0.1), opacity: e(0.68, 0.74) * (1 - e(0.86, 0.9)) * f)
        case "genBin":
            // Build 192: Kasten wächst, das Schild schiebt sich in den Halter, ein zweiter Kasten senkt sich auf die Nasen
            let grow = e(0.05, 0.24)
            let slide = e(0.3, 0.46)
            let down = e(0.58, 0.8)
            let wide = 34.0, deep = 46.0, lip = 7.0
            let high = 10 + 13 * grow
            let x0 = 14.0, y0 = 8.0
            let x1 = x0 + wide, y1 = y0 + deep
            let reach = y0 + deep * 0.42
            for level in 0..<2 {
                let alpha: Double = level == 0 ? f : e(0.5, 0.58) * f
                guard alpha > 0.01 else { continue }
                let z0: Double = level == 0 ? 0 : high + 22 * (1 - down)
                let z1: Double = z0 + high
                let tint: Color = level == 0 ? Color.secondary : blue
                // Rückwand innen, linke Seitenwand innen, rechte Seitenwand außen, Frontlippe
                poly([V(x0, y0, z0), V(x1, y0, z0), V(x1, y0, z1), V(x0, y0, z1)], fill: tint.opacity(0.07), stroke: line,
                     opacity: alpha)
                poly([V(x0, y0, z0), V(x0, y1, z0), V(x0, y1, z0 + lip), V(x0, reach, z1), V(x0, y0, z1)],
                     fill: tint.opacity(0.1), stroke: line, opacity: alpha)
                poly([V(x1, y0, z0), V(x1, y1, z0), V(x1, y1, z0 + lip), V(x1, reach, z1), V(x1, y0, z1)],
                     fill: tint.opacity(0.2), stroke: line, opacity: alpha)
                poly([V(x0, y1, z0), V(x1, y1, z0), V(x1, y1, z0 + lip), V(x0, y1, z0 + lip)], fill: tint.opacity(0.14),
                     stroke: line, opacity: alpha)
            }
            // Stapelnasen auf dem Rand hinten
            let tabs = e(0.46, 0.54) * f
            path3([V(x0 + 6, y0, high + 1), V(x0 + 12, y0, high + 1)], color: blue, width: 3, opacity: tabs)
            path3([V(x1 - 12, y0, high + 1), V(x1 - 6, y0, high + 1)], color: blue, width: 3, opacity: tabs)
            // Schild schiebt sich von oben in den Halter
            let drop = 12 * (1 - slide)
            poly([V(x0 + 7, y1, 1.5 + drop), V(x1 - 7, y1, 1.5 + drop), V(x1 - 7, y1, lip - 1 + drop),
                  V(x0 + 7, y1, lip - 1 + drop)], fill: blue.opacity(0.35), stroke: blue, opacity: e(0.28, 0.34) * f)
            pill("Breite · Tiefe · Höhe", at: sp(0.5, 0.1), opacity: e(0.03, 0.09) * (1 - e(0.24, 0.3)) * f)
            pill("Schild", at: sp(0.5, 0.1), opacity: e(0.3, 0.36) * (1 - e(0.46, 0.52)) * f)
            pill("Stapeln", at: sp(0.5, 0.1), opacity: e(0.54, 0.6) * (1 - e(0.8, 0.86)) * f)
            pill("Sitzt ✓", at: sp(0.72, 0.86), color: Color.green, opacity: e(0.82, 0.88) * f)
        case "genBox":
            // Build 191: Box wächst, Trennwände erscheinen, der Deckel senkt sich darauf
            let grow = e(0.06, 0.28)
            let split = e(0.3, 0.44)
            let down = e(0.5, 0.74)
            let o = V(14, 12, 0)
            let size = V(44, 28, 6 + 16 * grow)
            box(o, size, top: Color.secondary.opacity(0.05), opacity: f)
            // Öffnung und Trennwände auf der Oberseite
            let rim = 2.5
            let top = size.z
            path3([V(o.x + rim, o.y + rim, top), V(o.x + size.x - rim, o.y + rim, top),
                   V(o.x + size.x - rim, o.y + size.y - rim, top), V(o.x + rim, o.y + size.y - rim, top)],
                  closed: true, color: line, width: 1.2, opacity: f)
            path3([V(o.x + size.x / 2, o.y + rim, top), V(o.x + size.x / 2, o.y + size.y - rim, top)],
                  color: blue, width: 1.4, opacity: split * f)
            path3([V(o.x + rim, o.y + size.y / 2, top), V(o.x + size.x - rim, o.y + size.y / 2, top)],
                  color: blue, width: 1.4, opacity: split * f)
            // Deckel schwebt über der Box und senkt sich
            let lift = 20.0 * (1 - down)
            let lidOpacity = e(0.44, 0.52) * f
            box(V(o.x - 1.5, o.y - 1.5, top - 4 + lift + 4), V(size.x + 3, size.y + 3, 4),
                top: blue.opacity(0.25), front: blue.opacity(0.18), side: blue.opacity(0.12), opacity: lidOpacity)
            pill("Länge · Breite · Höhe", at: sp(0.5, 0.1), opacity: e(0.03, 0.09) * (1 - e(0.26, 0.32)) * f)
            pill("Fächer", at: sp(0.5, 0.1), opacity: e(0.32, 0.38) * (1 - e(0.46, 0.52)) * f)
            pill("Deckel", at: sp(0.5, 0.1), opacity: e(0.54, 0.6) * (1 - e(0.74, 0.8)) * f)
            pill("Passt ✓", at: sp(0.72, 0.86), color: Color.green, opacity: e(0.78, 0.86) * f)
        case "closure":
            // Build 186: Rohr wächst auf seine Länge, der Deckel kommt von oben und dreht sich fest
            let grow = e(0.08, 0.3)
            let down = e(0.42, 0.7)
            let c = V(34, 24, 0)
            let radius = 13.0
            let height = 10.0 + 30.0 * grow
            cyl(c, r: radius, h: height, top: Color.secondary.opacity(0.05), opacity: f)
            // Bohrung und Gewindegänge oben am Rohr
            path3(ring(V(c.x, c.y, height), radius - 3), closed: true, color: line, width: 1.2, opacity: f)
            for k in 1...3 {
                let z = height - Double(k) * 2.6
                path3(ring(V(c.x, c.y, z), radius + 0.6), closed: true, color: blue, width: 1.1,
                      opacity: e(0.3, 0.38) * f * 0.8)
            }
            // Deckel: schwebt über dem Rohr und senkt sich
            let lift = 22.0 * (1 - down)
            let capBottom = height - 8 + lift
            let capOpacity = e(0.32, 0.4) * f
            cyl(V(c.x, c.y, capBottom), r: radius + 2.5, h: 10, top: blue.opacity(0.25), opacity: capOpacity)
            let turn = down * 2 * Double.pi
            let mark = V(c.x + cos(turn) * (radius + 2.5), c.y + sin(turn) * (radius + 2.5), capBottom + 10)
            dot(mark, radius: 3.5, color: blue, opacity: capOpacity)
            pill("Innen-Ø · Außen-Ø · Länge", at: sp(0.5, 0.1), opacity: e(0.04, 0.1) * (1 - e(0.34, 0.4)) * f)
            pill("Verschluss wählen", at: sp(0.5, 0.1), opacity: e(0.4, 0.46) * (1 - e(0.7, 0.76)) * f)
            pill("Passt ✓", at: sp(0.72, 0.86), color: Color.green, opacity: e(0.74, 0.82) * f)
        case "startFreeform":
            // Build 180: glatter Körper im Käfig – der Stift greift das obere Viereck und zieht, der Körper folgt weich
            let pull = e(0.2, 0.58)
            let radius = 18.0
            let half = 24.0
            let lift = 12.0 * pull
            let c = V(34, 24, 20)
            for j in 1...6 {
                let theta = Double(j) / 7 * Double.pi
                let z = c.z - radius * cos(theta)
                let r = radius * sin(theta)
                let share = (z - (c.z - radius)) / (2 * radius)
                let raised = z + lift * share * share
                var pts: [V] = []
                for s in 0..<36 {
                    let a = Double(s) / 36 * 2 * Double.pi
                    pts.append(V(c.x + r * cos(a), c.y + r * sin(a), raised))
                }
                path3(pts, closed: true, color: line, width: 1.2)
            }
            // Käfig: Boden, Deckel (wandert mit dem Stift) und die vier Stützen
            let top = c.z + half + lift
            let bottom = c.z - half
            let floorRing: [V] = [V(c.x - half, c.y - half, bottom), V(c.x + half, c.y - half, bottom),
                                  V(c.x + half, c.y + half, bottom), V(c.x - half, c.y + half, bottom)]
            let topRing: [V] = [V(c.x - half, c.y - half, top), V(c.x + half, c.y - half, top),
                                V(c.x + half, c.y + half, top), V(c.x - half, c.y + half, top)]
            path3(floorRing, closed: true, color: blue, width: 1, opacity: f * 0.8)
            path3(topRing, closed: true, color: blue, width: 2.2, opacity: f)
            for k in 0..<4 {
                path3([floorRing[k], topRing[k]], closed: false, color: blue, width: 1, opacity: f * 0.8)
            }
            let grip = V(c.x, c.y, top)
            dot(grip, radius: 9, color: blue.opacity(0.22), opacity: f)
            penHold(at: grip, from: 0.16, to: 0.62)
            label("Ziehen", at: V(c.x + 32, c.y, top + 2), opacity: e(0.22, 0.28) * (1 - e(0.62, 0.68)) * f)
            pill("Käfig", at: sp(0.5, 0.1), opacity: e(0.06, 0.12) * f)
            pill("Exakte Flächen ✓", at: sp(0.72, 0.86), color: Color.green, opacity: e(0.7, 0.78) * f)
        case "startGuide":
            // Fünf Karten nebeneinander, eine nach der anderen leuchtet auf
            let names = ["Teil", "Blech", "Bau-\ngruppe", "KI", "Last"]
            for k in 0..<5 {
                let start = 0.08 + Double(k) * 0.15
                let on = e(start, start + 0.06) * (1 - e(start + 0.15, start + 0.2))
                let rect = sr(0.05 + Double(k) * 0.185, 0.3 - 0.05 * on, 0.16, 0.36)
                srect(rect, fill: blue.opacity(0.1 + 0.55 * on), stroke: on > 0.4 ? blue : line, radius: 8, opacity: f)
                text(names[k], at: CGPoint(x: Double(rect.midX), y: Double(rect.midY)), size: 11, weight: .semibold,
                     color: on > 0.5 ? Color.white : Color.primary, opacity: f)
            }
            pill("So geht's", at: sp(0.5, 0.84), opacity: f)
        default:
            box(V(0, 0, 0), V(60, 45, 30), top: soft.opacity(0.15 + 0.5 * e(0.24, 0.3) * f))
            pen(at: V(30, 22, 30), tapAt: 0.26)
        }
    }
}
