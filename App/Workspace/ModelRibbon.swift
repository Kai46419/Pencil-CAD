import SwiftUI

// Daten des Modell-Ribbons nach SolidCraft (B.1): Gruppen Skizze · Erstellen · Ändern · Anordnen · Konstruieren ·
// Prüfen · Einfügen · Ansicht, je Gruppe Befehle mit Zwischenüberschriften, hervorgehobene (1–4) und angeheftete
// (UserDefaults „ribbon.pins“). Jeder Eintrag startet einen Modellbefehl (`workspace.startCommand`) bzw. eine direkte
// Aktion (Import, Variable, Anzeige). Die Darstellung steht in ToolRail.swift.

/// Ein Befehl der Leiste (Kachel bzw. Zeile im Gruppenmenü).
struct RibbonCommand: Identifiable {
    /// Stabil, auch Schlüssel der Stecknadel (z. B. "fillet", "plane.Mittelebene")
    let id: String
    let title: String
    var subtitle: String?
    let icon: String
    /// Zwischenüberschrift im Gruppenmenü (KANTEN, FLÄCHEN …)
    var heading: String?
    /// Tastenkürzel (Anzeige rechts, Hardware-Tastatur)
    var shortcut: String?
    /// Hervorgehoben: steht als Kachel direkt in der Leiste
    var featured = false
    var isActive = false
    var isEnabled = true
    let run: () -> Void
}

/// Gemerkte Werkzeugnutzung für die erweiterte 3D-Leiste. IDs bleiben über App-Starts stabil.
struct RibbonUsage: Codable {
    var recent: [String] = []
    var counts: [String: Int] = [:]

    init() {}

    init(_ text: String) {
        guard let data = text.data(using: .utf8),
              let saved = try? JSONDecoder().decode(Self.self, from: data) else { return }
        self = saved
    }

    var text: String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    mutating func record(_ id: String) {
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        if recent.count > 30 { recent = Array(recent.prefix(30)) }
        counts[id] = min((counts[id] ?? 0) + 1, 100_000)
    }

    func ordered(_ commands: [RibbonCommand]) -> [RibbonCommand] {
        let recentRanks = Dictionary(uniqueKeysWithValues: recent.enumerated().map { ($0.element, $0.offset) })
        return commands.enumerated().sorted { a, b in
            let aCount = counts[a.element.id] ?? 0
            let bCount = counts[b.element.id] ?? 0
            if aCount != bCount { return aCount > bCount }
            let aRecent = recentRanks[a.element.id] ?? Int.max
            let bRecent = recentRanks[b.element.id] ?? Int.max
            if aRecent != bRecent { return aRecent < bRecent }
            return a.offset < b.offset
        }.map(\.element)
    }
}

@MainActor
enum ModelRibbon {
    /// Angeheftete Befehle (kommagetrennte IDs)
    static let pinsKey = "ribbon.pins"
    /// Einstellung „Kontextvorschläge (Shapr3D)“: Leiste mit Aktionen zur Auswahl statt Gruppen (Std. aus)
    static let contextKey = "model.contextSuggestions"
    /// Höchstens so viele Kacheln je Gruppe
    static let maxTiles = 4

    static func pins(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map(String.init).filter { !$0.isEmpty })
    }

    /// Stecknadel umschalten; Ergebnis wieder als Text für @AppStorage
    static func toggled(_ id: String, in raw: String) -> String {
        var set = pins(raw)
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        return set.sorted().joined(separator: ",")
    }

    /// Kacheln einer Gruppe: hervorgehobene und angeheftete in Menü-Reihenfolge
    static func tiles(_ commands: [RibbonCommand], pins: Set<String>, usage: RibbonUsage = RibbonUsage(),
                      limit: Int = maxTiles) -> [RibbonCommand] {
        let featured = commands.filter { $0.featured }
        let pinned = commands.filter { !$0.featured && pins.contains($0.id) }
        let chosen = featured + pinned
        let remaining = usage.ordered(commands.filter { command in !chosen.contains { $0.id == command.id } })
        return Array((chosen + remaining).prefix(max(limit, 1)))
    }

    // MARK: Gruppen

    static func commands(for group: ToolGroup, ws: Workspace, importFile: @escaping () -> Void) -> [RibbonCommand] {
        let model = ws.model
        switch group {
        case .sketch:
            // Build 152 (Kai: „neue Baugruppe erstellen oder neue KI-Skizze … dass wir das ein bisschen teilen“):
            // die erste Rubrik ist der Einstieg – selbst zeichnen, die KI bauen lassen oder Teile beweglich verbinden
            return [
                RibbonCommand(id: "sketch.new", title: "Neue Skizze", subtitle: "Selbst zeichnen", icon: "sc.sketch",
                              heading: "TEIL", featured: true, isActive: ws.sketch.isActive) { ws.startSketch() },
                RibbonCommand(id: "start.ai", title: "Mit KI bauen", subtitle: "Beschreiben, Foto oder Maße – die KI konstruiert",
                              icon: "sparkles", heading: "TEIL", featured: true) { ws.showsAI = true },
                // Build 177 (Kai: „oben neben der neuen Skizze, Konstruieren mit KI … Neue Freiform“), Build 180: mit Käfig
                RibbonCommand(id: "start.freeform", title: "Neue Freiform", subtitle: "Neu anlegen oder vorhandene weiterformen – exakte Flächen",
                              icon: "hand.draw", heading: "TEIL", featured: true,
                              isActive: ws.form.isActive) { ws.startFreeform() },
                command(.assembly, "Baugruppe bewegen", "Gelenke mit Regler, Kollisionen", "gearshape.2",
                        heading: "BAUGRUPPE", featured: true, ws),
                command(.joint, "Gelenk", "Zwei Teile drehbar oder verschiebbar verbinden", "link", heading: "BAUGRUPPE", ws),
                RibbonCommand(id: "start.guide", title: "So geht's", subtitle: "Die fünf Wege in Kurzform",
                              icon: "map", heading: "HILFE") { ws.helpTopic = .workflow },
            ]
        case .create:
            let drilling = ws.tool == .hole
            let threaded = ws.holeSpec.thread != nil
            var list: [RibbonCommand] = [
                command(.extrude, "Extrudieren", "Bereich oder Fläche, Pfeil ziehen", "sc.extrude", heading: "PROFIL",
                        shortcut: "E", featured: true, ws),
                command(.revolve, "Drehen", "Bereich um Achse", "sc.revolve", heading: "PROFIL", featured: true, ws),
                command(.sweep, "Sweep", "Bereich entlang Pfad", "sc.sweep", heading: "PROFIL", ws),
                command(.loft, "Loft", "Durch Querschnitte", "sc.loft", heading: "PROFIL", ws),
                command(.thinExtrude, "Dünn extrudieren", "Linien als Wand", PartTool.thinLines.systemImage,
                        heading: "PROFIL", ws),
                command(.helix, "Helix", "Feder, Spirale", PartTool.helix.systemImage, heading: "PROFIL", ws),
                // Build 142: Stahlprofile entlang Skizzenlinien, mit Zuschnittliste
                command(.frame, "Profilrahmen", "Rohr, Winkel, Flachstahl mit Zuschnitt", "square.dashed",
                        heading: "PROFIL", ws),
                RibbonCommand(id: "hole", title: "Bohrung", subtitle: "Senkung, Senkkopf, Einsätze", icon: "sc.hole",
                              heading: "BOHRUNGEN", featured: true, isActive: drilling && !threaded) {
                    ws.startCommand(.hole)
                    if ws.holeSpec.thread != nil { ws.setHoleThread(nil) }
                },
                // ★ Gewindebohrung als eigener Eintrag (Bohrung mit Gewinde)
                RibbonCommand(id: "hole.tapped", title: "Gewindebohrung", subtitle: "Kernloch mit Gewinde",
                              icon: "sc.hole", heading: "BOHRUNGEN", isActive: drilling && threaded) {
                    ws.startCommand(.hole)
                    ws.startTappedHole()
                },
                command(.thread, "Gewinde", "Bolzen, Bohrung, jede Fläche", PartTool.thread.systemImage,
                        heading: "BOHRUNGEN", ws),
            ]
            let primitives: [(ModelCommandID, Primitive)] = [(.box, .box), (.cylinder, .cylinder), (.sphere, .sphere),
                                                            (.torus, .torus), (.cone, .cone)]
            list += primitives.map { id, primitive in
                command(id, primitive.rawValue, "Grundkörper", primitive.systemImage, heading: "GRUNDKÖRPER", ws)
            }
            // Build 186 (Kai: „Röhrengenerator oder Verschlussgenerator“): Rohr mit passendem Deckel aus Maßen
            list.append(command(.closure, "Verschluss", "Rohr mit Schraub-, Bajonett-, Steck- oder Schnappdeckel",
                                "cylinder.split.1x2", heading: "GENERATOREN", featured: true, ws))
            // Build 191 (Kai: „Generator für Generator“): Box mit Fächern und Deckel
            list.append(command(.genBox, "Box", "Box mit Fächern, Stülp-, Einlege-, Schiebe- oder Klappdeckel",
                                "shippingbox", heading: "GENERATOREN", featured: true, ws))
            // Build 192 (Kai: „Schraubendosen“): vorn offener, stapelbarer Kasten mit Schild
            list.append(command(.genBin, "Stapelkasten", "Vorn offener Kasten für Kleinteile – stapelbar, mit Schild",
                                "tray.2", heading: "GENERATOREN", featured: true, ws))
            // Build 194 (Kai: „Mustergenerator … Wabengitter“): Gitterplatte mit Rahmen und Muster
            list.append(command(.genGrille, "Muster", "Gitterplatte: Wabe, Raute, Dreieck, Lochblech, Lamellen",
                                "circle.hexagongrid", heading: "GENERATOREN", featured: true, ws))
            // Build 196: Stirnräder mit Evolventenverzahnung – einzeln, als Paar, mit Zahnstange
            list.append(command(.genGear, "Zahnrad", "Stirnrad, Radpaar im Eingriff oder Rad mit Zahnstange",
                                "gearshape", heading: "GENERATOREN", featured: true, ws))
            // Build 197: Rollenscharnier – am Stück gedruckt oder mit Stift
            list.append(command(.genHinge, "Scharnier", "Rollenscharnier, am Stück gedruckt oder mit Stift",
                                "book", heading: "GENERATOREN", featured: true, ws))
            // Build 198: Rohrverbinder
            list.append(command(.genPipe, "Rohrverbinder", "Adapter, Muffe, Reduzierung, Schlauchtülle",
                                "arrow.up.and.down.circle", heading: "GENERATOREN", featured: true, ws))
            // Build 199: Knauf-Generator
            list.append(command(.genKnob, "Knauf", "Sterngriff, Rändelknopf oder glatter Knopf für Schraube oder Mutter",
                                "seal", heading: "GENERATOREN", featured: true, ws))
            // Build 200: Schellen-Generator
            list.append(command(.genClip, "Schelle", "Schnappclip oder Sattelschelle für Rohre und Kabel",
                                "paperclip", heading: "GENERATOREN", featured: true, ws))
            // Build 201: Haken-Generator
            list.append(command(.genHook, "Haken", "Wandhaken oder Gabel für Stangen – liegend gedruckt",
                                "arrow.turn.right.up", heading: "GENERATOREN", featured: true, ws))
            // Build 202: Riemenscheiben-Generator
            list.append(command(.genPulley, "Riemenscheibe", "Zahnriemenscheibe GT2 / HTD, Umlenkrolle, Keilrille",
                                "circle.circle", heading: "GENERATOREN", featured: true, ws))
            // Build 203: Lüftungsgitter
            list.append(command(.genVent, "Lüftungsgitter", "Schutzgitter für Lüfter 40 bis 140 mm",
                                "fanblades", heading: "GENERATOREN", featured: true, ws))
            // Build 204: Feder
            list.append(command(.genSpring, "Feder", "Zickzack, Spirale, Schraubenfeder",
                                "alternatingcurrent", heading: "GENERATOREN", featured: true, ws))
            // Build 205: Lager
            list.append(command(.genBearing, "Lager", "Rollenlager und Drehteller, fertig montiert",
                                "smallcircle.filled.circle", heading: "GENERATOREN", featured: true, ws))
            // Build 206: Schnapphaken
            list.append(command(.genSnapFit, "Schnapphaken", "Schnapphaken und Schwalbenschwanz",
                                "arrow.turn.right.down", heading: "GENERATOREN", featured: true, ws))
            // Build 207: Buchse / Scheibe
            list.append(command(.genSpacer, "Buchse / Scheibe", "Scheiben, Abstandshalter, Bundbuchsen",
                                "circle.dashed.inset.filled", heading: "GENERATOREN", featured: true, ws))
            // Build 208: Schild
            list.append(command(.genSign, "Schild", "Schilder mit Text, bis zu drei Zeilen",
                                "textformat.abc", heading: "GENERATOREN", featured: true, ws))
            // Build 100 (Kai): Drehen, Sweep, Loft und Dünn extrudieren brauchen eine sichtbare Skizze. Nach
            // „Skizze fertig“ und Extrudieren ist sie meist ausgeblendet – dann grau mit Hinweis statt wirkungslos.
            let visible = model.sketches.filter { !$0.isHidden }
            let profiles = visible.reduce(0) { $0 + $1.regions.count }
            let hasLines = visible.contains { !$0.entities.isEmpty }
            let needs: [String: (Bool, String)] = [
                ModelCommandID.revolve.rawValue: (profiles > 0, "Braucht eine sichtbare Skizze mit Bereich"),
                ModelCommandID.sweep.rawValue: (profiles > 0 && hasLines, "Braucht Skizzenbereich und Pfad"),
                ModelCommandID.loft.rawValue: (profiles > 1, "Braucht zwei Skizzenbereiche"),
                ModelCommandID.thinExtrude.rawValue: (hasLines, "Braucht eine sichtbare Skizze"),
                ModelCommandID.frame.rawValue: (hasLines, "Braucht eine Skizze mit Linien"),
            ]
            for index in list.indices {
                guard let (ok, why) = needs[list[index].id], !ok, !list[index].isActive else { continue }
                list[index].isEnabled = false
                list[index].subtitle = why
            }
            return list
        case .modify:
            let hasSelection = model.selection != nil || !model.selectedBodies.isEmpty || !model.selectedEdges.isEmpty
            return [
                command(.fillet, "Abrunden", "Kanten", "sc.fillet", heading: "KANTEN", shortcut: "F", featured: true, ws),
                command(.chamfer, "Fasen", "Kanten", "sc.chamfer", heading: "KANTEN", featured: true, ws),
                command(.offsetEdges, "Kante versetzen", "Ebene Fläche antippen", SketchTool.offset.systemImage,
                        heading: "KANTEN", ws),
                command(.pressPull, "Press Pull", "Fläche, Kante oder Profil", "sc.presspull", heading: "FLÄCHEN",
                        shortcut: "Q", featured: true, ws),
                command(.shell, "Schale", "Fläche öffnen, Wandstärke", "sc.shell", heading: "FLÄCHEN", featured: true, ws),
                command(.draft, "Formschräge", "Flächen neigen", "sc.draft", heading: "FLÄCHEN", ws),
                command(.offsetFace, "Fläche versetzen", "Auch Bohrungen", "sc.offset_face", heading: "FLÄCHEN", ws),
                command(.replaceFace, "Fläche ersetzen", "Bis Zielfläche", "sc.replace_face", heading: "FLÄCHEN", ws),
                command(.combine, "Kombinieren", "Vereinigen, Abziehen, Schneiden", "sc.combine", heading: "KÖRPER", ws),
                command(.splitBody, "Körper teilen", "Ebene, Körper, Skizze", "sc.split_body", heading: "KÖRPER", ws),
                command(.scale, "Skalieren", "Gleichmäßig", "sc.scale", heading: "KÖRPER", ws),
                RibbonCommand(id: "delete", title: "Löschen", subtitle: "Auswahl", icon: "sc.delete", heading: "KÖRPER",
                              isEnabled: hasSelection) {
                    model.deleteSelected()
                },
                command(.wrap, "Umhüllen und Prägen", "Auf Zylinder", "sc.emboss", heading: "SPEZIAL", ws),
                command(.imprint, "Kante abdrücken", "Skizze auf Fläche", "sc.project_surface", heading: "SPEZIAL", ws),
                command(.mold, "Negativform", "Form aus Block", "cube.transparent", heading: "SPEZIAL", ws),
                SheetUI.modifyCommand(ws),
            ]
        case .arrange:
            return [
                command(.move, "Verschieben", "Verschieben, Drehen, Punkt zu Punkt", "sc.move", featured: true, ws),
                command(.copy, "Kopieren", "Verschieben mit Kopie", "sc.copy", ws),
                command(.translate, "Punkt zu Punkt", "Mit Fangpunkten", "point.topleft.down.to.point.bottomright.curvepath",
                        ws),
                command(.align, "Ausrichten", "Am ersten Körper", "sc.align", ws),
                command(.mirror, "Spiegeln", "Körper", "sc.mirror", featured: true, ws),
                command(.patternRect, "Rechteckmuster", "Zwei Richtungen", "sc.pattern_rect", featured: true, ws),
                command(.patternCircular, "Kreismuster", "Um eine Achse", "sc.pattern_circ", ws),
                RibbonCommand(id: "scaleSketch", title: "Skizze skalieren", subtitle: "Bereich antippen",
                              icon: "sc.sketch_scale", isActive: ws.tool == .scaleSketch) {
                    ws.activate(.scaleSketch)
                },
            ]
        case .construct:
            var list: [RibbonCommand] = PlaneMethod.allCases.map { method in
                RibbonCommand(id: "plane.\(method.rawValue)", title: method == .offset ? "Versetzte Ebene" : method.rawValue,
                              subtitle: "Ebene", icon: "sc.plane", heading: "EBENEN", featured: method == .offset,
                              isActive: ws.tool == .construct(.plane) && ws.planeMethod == method) {
                    ws.planeMethod = method
                    ws.startCommand(.constructPlane)
                    ws.resetConstructPicks()
                }
            }
            list += AxisMethod.allCases.map { method in
                RibbonCommand(id: "axis.\(method.rawValue)", title: method == .pick ? "Achse" : method.rawValue,
                              subtitle: "Achse", icon: "sc.axis", heading: "ACHSEN",
                              isActive: ws.tool == .construct(.axis) && ws.axisMethod == method) {
                    ws.axisMethod = method
                    ws.constructCustomAxis = nil
                    ws.startCommand(.constructAxis)
                    ws.resetConstructPicks()
                }
            }
            list.append(RibbonCommand(id: "axis.normal", title: "Achse senkrecht", subtitle: "Zur gewählten Fläche",
                                      icon: "sc.axis_normal_to_face", heading: "ACHSEN",
                                      isEnabled: model.selection != nil && model.faceHandle != nil) {
                ws.createNormalAxis()
            })
            list.append(command(.constructPoint, "Punkt", "Koordinaten oder antippen", "sc.point", heading: "PUNKTE", ws))
            return list
        case .inspect:
            return [
                command(.measure, "Messen", "Länge, Fläche, Abstand", "sc.measure", featured: true, ws),
                RibbonCommand(id: "section", title: "Schnittansicht", subtitle: ws.section == nil ? "Aus" : "Ein",
                              icon: "sc.section", featured: true, isActive: ws.tool == .section || ws.section != nil) {
                    ws.startCommand(.section)
                },
                command(.printCheck, "Druckprüfung", "Überhang, Wände", "printer", ws),
                // Build 143: Scharnier/Schublade durchfahren, Kollisionen finden
                command(.motion, "Bewegung prüfen", "Drehen/Schieben, Kollisionen", "arrow.triangle.2.circlepath", ws),
                // Build 151 (Kai): Kraft auf eine Stelle, Material wählen – Schwachstellen farbig
                command(.stress, "Belastung prüfen", "Kraft, Material, Schwachstellen farbig", "scalemass", featured: true, ws),
                RibbonCommand(id: "isolate", title: "Isolieren", subtitle: model.isIsolated ? "Ein" : "Aus",
                              icon: "scope", isActive: model.isIsolated) {
                    ws.toggleIsolate()
                },
            ]
        case .insert:
            return insertCommands(ws, importFile: importFile)
        case .visualize:
            return visualizeCommands(ws)
        case .sheetMetal:
            return SheetUI.ribbonCommands(ws)
        }
    }

    private static func insertCommands(_ ws: Workspace, importFile: @escaping () -> Void) -> [RibbonCommand] {
        let model = ws.model
        return [
            RibbonCommand(id: "insert.standard", title: "Normteile", subtitle: "Schrauben, Muttern, Lager",
                          icon: PartTool.standard.systemImage, heading: "TEILE",
                          isActive: ws.tool == .part(.standard)) { ws.activate(.part(.standard)) },
            RibbonCommand(id: "insert.catalog", title: "Teilekatalog", subtitle: "McMaster-Carr, TraceParts …",
                          icon: "books.vertical", heading: "TEILE", featured: true) { ws.showsPartCatalog = true },
            // Build 178 (Kai): Schriften von DaFont und anderen Seiten für das Textwerkzeug
            RibbonCommand(id: "insert.fonts", title: "Schriften", subtitle: "DaFont, Google Fonts, eigene Seiten",
                          icon: "textformat", heading: "TEILE") { ws.showsFontSites = true },
            RibbonCommand(id: "insert.template", title: "Vorlagen", subtitle: "Gehäuse, Stirnrad",
                          icon: PartTool.template.systemImage, heading: "TEILE",
                          isActive: ws.tool == .part(.template)) { ws.activate(.part(.template)) },
            RibbonCommand(id: "insert.step", title: "STEP-Datei", subtitle: ".step / .stp", icon: "sc.import",
                          heading: "DATEIEN", featured: true, run: importFile),
            RibbonCommand(id: "insert.mesh", title: "STL / 3MF", subtitle: "Netz als Körper (3D-Druck)", icon: "triangle",
                          heading: "DATEIEN", run: importFile),
            RibbonCommand(id: "insert.vector", title: "SVG / DXF", subtitle: "Als Skizze (Laser, CNC, Logos)",
                          icon: "sc.svg", heading: "DATEIEN", run: importFile),
            command(.meshSculpt, "Netz bearbeiten", "Pinsel, STL/3MF", "paintbrush.pointed", heading: "DATEIEN", ws),
            RibbonCommand(id: "insert.image", title: "Bild aus Fotos", subtitle: "Fotoalbum, als Vorlage",
                          icon: "sc.canvas", heading: "BILD") { ws.isPickingImage = true },
            RibbonCommand(id: "insert.imageFile", title: "Bild aus Dateien", subtitle: "PNG, JPEG, HEIC, PDF",
                          icon: "folder", heading: "BILD") { ws.isImportingImageFile = true },
            RibbonCommand(id: "insert.camera", title: "Foto aufnehmen",
                          subtitle: CameraCapture.isAvailable ? "Kamera, als Vorlage" : "Keine Kamera verfügbar",
                          icon: "camera", heading: "BILD", isEnabled: CameraCapture.isAvailable) { ws.isTakingPhoto = true },
            RibbonCommand(id: "insert.project", title: "Projekt", subtitle: "Körper eines anderen Projekts",
                          icon: "folder.badge.plus", heading: "PROJEKT") { ws.showsProjectPicker = true },
            RibbonCommand(id: "insert.variable", title: "Variable",
                          subtitle: model.variables.isEmpty ? "Name = Wert" : "\(model.variables.count) im Projekt",
                          icon: "sc.params", heading: "PROJEKT") { ws.showsVariables = true },
        ]
    }

    private static func visualizeCommands(_ ws: Workspace) -> [RibbonCommand] {
        var list: [RibbonCommand] = DisplayMode.allCases.map { mode in
            RibbonCommand(id: "visualize.\(mode.rawValue)", title: mode.rawValue, icon: mode.systemImage,
                          heading: "DARSTELLUNG", isActive: ws.displayMode == mode) { ws.displayMode = mode }
        }
        list.append(RibbonCommand(id: "visualize.ortho", title: "Orthografisch", subtitle: "Projektion",
                                  icon: "cube.transparent", heading: "DARSTELLUNG", isActive: ws.isOrthographic) {
            ws.isOrthographic.toggle()
        })
        list.append(RibbonCommand(id: "visualize.color", title: "Farbe", subtitle: "Körper", icon: "sc.appearance",
                                  heading: "DARSTELLUNG", featured: true, isActive: ws.tool == .color) {
            ws.activate(.color)
        })
        list.append(RibbonCommand(id: "visualize.drawing", title: "Zeichnung", subtitle: "PDF, DXF",
                                  icon: "doc.richtext", heading: "AUSGABE") { ws.showsDrawing = true })
        // Build 142: Baugruppe mit Explosion, Positionsnummern und Stückliste
        list.append(RibbonCommand(id: "visualize.assembly", title: "Baugruppenzeichnung",
                                  subtitle: "Explosion, Stückliste, PDF", icon: "list.number",
                                  heading: "AUSGABE") { ws.showsAssemblyDrawing = true })
        let suggestions = UserDefaults.standard.bool(forKey: contextKey)
        list.append(RibbonCommand(id: "visualize.context", title: "Kontextvorschläge (Shapr3D)",
                                  subtitle: suggestions ? "Ein: Aktionen zur Auswahl links" : "Aus",
                                  icon: "rectangle.stack.badge.person.crop", heading: "LEISTE", isActive: suggestions) {
            UserDefaults.standard.set(!suggestions, forKey: contextKey)
        })
        return list
    }

    // MARK: Befehle

    static func command(_ id: ModelCommandID, _ title: String, _ subtitle: String?, _ icon: String,
                        heading: String? = nil, shortcut: String? = nil, featured: Bool = false,
                        _ ws: Workspace) -> RibbonCommand {
        RibbonCommand(id: id.rawValue, title: title, subtitle: subtitle, icon: icon, heading: heading, shortcut: shortcut,
                      featured: featured, isActive: isActive(id, ws)) {
            ws.startCommand(id)
        }
    }

    /// Läuft dieser Befehl gerade? Offenes Eigenschaften-Panel zuerst, sonst das bisherige Werkzeug.
    static func isActive(_ id: ModelCommandID, _ ws: Workspace) -> Bool {
        if let current = ws.command?.id { return current == id }
        let model = ws.model
        switch id {
        case .extrude, .pressPull:
            return ws.tool == .select && !ws.sketch.isActive
                && (!model.selectedRegions.isEmpty || model.faceHandle != nil) && model.selectedEdges.isEmpty
        case .fillet, .chamfer:
            return ws.tool == .select && !model.selectedEdges.isEmpty
                && model.edgeOperation == (id == .fillet ? EdgeOperation.fillet : EdgeOperation.chamfer)
        case .move:
            return ws.tool == .move && !model.moveCopies
        case .copy:
            return ws.tool == .move && model.moveCopies
        case .combine:
            if case .boolean = ws.tool { return true }
            return false
        case .patternRect, .patternCircular:
            return ws.tool == Workspace.legacyModelTool(for: id)
        default:
            guard let tool = Workspace.legacyModelTool(for: id) else { return false }
            return ws.tool == tool
        }
    }

    // MARK: Kontextvorschläge

    /// Befehle zur jetzigen Auswahl (früher die Kontextleiste): Menü „Auswahl“ oben im Ribbon (ToolRail.swift) und
    /// Werkzeugrad (QuickTools.swift).
    static func contextCommands(_ ws: Workspace) -> [RibbonCommand] {
        let model = ws.model
        let hasRegions = !model.selectedRegions.isEmpty
        let face = model.selection
        let planarFace = face != nil && model.faceHandle != nil
        var list: [RibbonCommand] = []
        // Build 183 (Kai: „wenn ich das Teil auswähle, kann ich es nicht mehr weiter bearbeiten“): gewählte Freiform –
        // Weiterformen als erste Kachel der Rubrik AUSWAHL
        if let index = model.selectedBody, model.bodies.indices.contains(index), model.bodies[index].form != nil {
            list.append(RibbonCommand(id: "context.editForm", title: "Freiform weiterformen",
                                      subtitle: model.bodies[index].name, icon: "hand.draw") {
                ws.editForm(index)
            })
        }
        if hasRegions || planarFace {
            list.append(command(.extrude, "Extrudieren", "Pfeil ziehen", "sc.extrude", ws))
        }
        if hasRegions {
            list.append(command(.revolve, "Drehen", nil, "sc.revolve", ws))
            list.append(command(.sweep, "Sweep", nil, "sc.sweep", ws))
            list.append(command(.loft, "Loft", nil, "sc.loft", ws))
            list.append(command(.wrap, "Umhüllen und Prägen", nil, "sc.emboss", ws))
            list.append(command(.imprint, "Kante abdrücken", nil, "sc.project_surface", ws))
            if let index = model.selectedRegions.first?.sketch, model.sketches.indices.contains(index) {
                list.append(RibbonCommand(id: "context.editSketch", title: "Skizze bearbeiten",
                                          subtitle: model.sketches[index].name, icon: "pencil.line") {
                    ws.editSketch(index)
                })
            }
        }
        if !model.selectedEdges.isEmpty {
            list.append(command(.fillet, "Abrunden", nil, "sc.fillet", ws))
            list.append(command(.chamfer, "Fasen", nil, "sc.chamfer", ws))
        }
        if face != nil {
            list.append(command(.offsetFace, "Fläche versetzen", nil, "sc.offset_face", ws))
            list.append(command(.shell, "Schale", nil, "sc.shell", ws))
            list.append(command(.draft, "Formschräge", nil, "sc.draft", ws))
        }
        if planarFace {
            list.append(command(.replaceFace, "Fläche ersetzen", nil, "sc.replace_face", ws))
            list.append(command(.offsetEdges, "Kante versetzen", nil, SketchTool.offset.systemImage, ws))
            list.append(RibbonCommand(id: "axis.normal", title: "Achse senkrecht", icon: "sc.axis_normal_to_face") {
                ws.createNormalAxis()
            })
        }
        if model.selectedBodies.count > 1 {
            list.append(command(.combine, "Kombinieren", "\(model.selectedBodies.count) Körper", "sc.combine", ws))
            list.append(command(.align, "Ausrichten", nil, "sc.align", ws))
        }
        if !model.selectedBodies.isEmpty || face != nil || !model.selectedEdges.isEmpty || hasRegions {
            list.append(command(.move, "Verschieben", nil, "sc.move", ws))
        }
        if !model.selectedBodies.isEmpty || face != nil || !model.selectedEdges.isEmpty {
            list.append(command(.copy, "Kopieren", nil, "sc.copy", ws))
            list.append(command(.mirror, "Spiegeln", nil, "sc.mirror", ws))
            list.append(command(.patternRect, "Rechteckmuster", nil, "sc.pattern_rect", ws))
            list.append(command(.scale, "Skalieren", nil, "sc.scale", ws))
            list.append(command(.splitBody, "Körper teilen", nil, "sc.split_body", ws))
        }
        list.append(command(.measure, "Messen", nil, "sc.measure", ws))
        return list
    }
}
