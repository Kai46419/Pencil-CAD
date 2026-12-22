import SwiftUI

// Befehlssuche (wie Fusion 360 „S“ bzw. Shapr3D-Suche): jedes Werkzeug per Name finden und starten.
// Mit Tastatur: ⌘K öffnet die Suche, Eingabetaste startet den ersten Treffer.

struct CommandItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let systemImage: String
    /// Weitere Suchwörter (englische Namen aus Fusion 360 und Shapr3D)
    var keywords = ""
    let action: () -> Void
}

extension Workspace {
    /// Alle Befehle für die Suche.
    var commandItems: [CommandItem] {
        func toolItem(_ tool: ModelTool, _ subtitle: String, _ systemImage: String, _ keywords: String = "") -> CommandItem {
            CommandItem(id: "tool.\(tool.title)", title: tool.title, subtitle: subtitle, systemImage: systemImage,
                        keywords: keywords) { [weak self] in self?.activate(tool) }
        }
        var items: [CommandItem] = [
            CommandItem(id: "sketch", title: "Skizze", subtitle: "Neue Skizze", systemImage: ToolGroup.sketch.systemImage,
                        keywords: "sketch zeichnen") { [weak self] in self?.startSketch() },
            CommandItem(id: "extrude", title: "Extrudieren", subtitle: "Bereich oder Fläche antippen, am Pfeil ziehen",
                        systemImage: ToolGroup.extrude.systemImage, keywords: "extrude push pull") { [weak self] in
                self?.activate(.select)
                self?.model.message = "Skizzenbereich oder ebene Fläche antippen, dann am blauen Pfeil ziehen."
            },
        ]
        // Reihenfolge ungefähr wie die Gruppen der Leiste: Formen, Löcher, Vervielfältigen, Abrundungen, Flächen,
        // Kombinieren, Verschieben, Einfügen …
        items += [
            toolItem(.revolve, "Bereich um Achse drehen", "sc.revolve", "revolve drehen"),
            toolItem(.sweep, "Bereich entlang Pfad", "sc.sweep", "sweep"),
            toolItem(.loft, "Durch Querschnitte", "sc.loft", "loft"),
            toolItem(.part(.thinLines), "Linien einer Skizze als Wand", PartTool.thinLines.systemImage, "thin dünn wand linie"),
            toolItem(.part(.helix), "Feder, Gewinde", PartTool.helix.systemImage, "helix spirale feder gewinde thread spring"),
            toolItem(.hole, "Schrauben, Gewindeeinsätze, Senkungen", "sc.hole", "hole bohren gewinde ruthex"),
            CommandItem(id: "tappedHole", title: "Gewindebohrung", subtitle: "Bohrung mit Gewinde, Kernloch nach Tabelle",
                        systemImage: "sc.hole", keywords: "tapped hole gewinde bohrung m3 m4 m5 m6") { [weak self] in
                guard let self else { return }
                self.activate(.hole)
                self.setHoleThread(self.holeSpec.thread ?? HoleThread())
            },
            toolItem(.part(.thread), "Metrisch, UNC, G, Trapez … an Bolzen, Bohrung oder als Gewindebohrung", PartTool.thread.systemImage,
                     "gewinde thread schraube mutter metrisch m6 m8 unc unf trapez whitworth npt rohrgewinde"),
            toolItem(.mirror, "Körper spiegeln", "sc.mirror", "mirror"),
            toolItem(.pattern(.linear), "Körper in Reihe", PatternKind.linear.systemImage, "pattern array"),
            toolItem(.pattern(.circular), "Körper im Kreis", PatternKind.circular.systemImage, "pattern circular"),
            toolItem(.mold, "Form aus Block, mit Spiel, zweiteilig", "cube.transparent",
                     "mold negativ form gussform abformen block würfel spiel"),
        ]
        // ABRUNDUNGEN, FLÄCHEN, KOMBINIEREN
        items += EdgeOperation.allCases.map { operation in
            CommandItem(id: "edge.\(operation.rawValue)", title: operation.rawValue, subtitle: "Kanten",
                        systemImage: operation == .fillet ? "sc.fillet" : "sc.chamfer",
                        keywords: operation == .fillet ? "fillet round radius" : "chamfer") { [weak self] in
                self?.startEdgeOperation(operation)
            }
        }
        items += [
            toolItem(.shell, "Hohl machen, Wandstärke", "sc.shell", "shell aushöhlen"),
            toolItem(.part(.draft), "Flächen neigen, Entformungsschräge", PartTool.draft.systemImage, "draft verjüngung schräge"),
            toolItem(.offsetFace, "Fläche verschieben, Bohrung weiten", "sc.offset_face", "offset face"),
            toolItem(.replaceFace, "Bis Zielfläche", "sc.replace_face", "replace face"),
            toolItem(.offsetEdges, "Kanten einer Fläche versetzen", SketchTool.offset.systemImage, "offset edge"),
            toolItem(.wrap, "Text oder Logo auf Zylinder", "sc.emboss", "wrap emboss gravieren"),
            toolItem(.imprint, "Skizze auf Fläche übertragen", "sc.project_surface", "imprint"),
        ]
        items += BooleanKind.allCases.map { toolItem(.boolean($0), "Körper kombinieren", $0.systemImage, "boolean combine") }
        items += [
            toolItem(.split, "Mit Ebene, Körper oder Skizze", "sc.split_body", "split teilen schneiden"),
            toolItem(.meshSculpt, "Pinsel für Netze (STL, 3MF)", "paintbrush.pointed", "mesh netz sculpt pinsel stl 3mf glätten"),
        ]
        // VERSCHIEBEN
        items += [
            toolItem(.move, "Körper oder Skizze, mit Kopien", "sc.move", "move rotate drehen kopieren"),
            CommandItem(id: "copy", title: "Kopieren", subtitle: "Verschieben mit Kopie", systemImage: "sc.copy",
                        keywords: "copy kopie duplizieren duplicate") { [weak self] in
                guard let self else { return }
                self.activate(.move)
                self.model.moveCopies = self.model.movingSketch == nil
            },
            toolItem(.translate, "Punkt zu Punkt", "point.topleft.down.to.point.bottomright.curvepath", "translate"),
            toolItem(.scale, "Körper skalieren", "sc.scale", "scale größe"),
            toolItem(.align, "Körper ausrichten", "sc.align", "align"),
        ]
        // EINFÜGEN
        items += [
            toolItem(.part(.standard), "Schrauben, Muttern, Scheiben, Kugellager", PartTool.standard.systemImage,
                     "normteil schraube mutter iso din lager bearing"),
            toolItem(.part(.template), "Gehäuse, Stirnrad", PartTool.template.systemImage, "vorlage gehäuse box zahnrad gear"),
        ]
        items += Primitive.allCases.map { toolItem(.insert($0), "Grundkörper", $0.systemImage, "primitive insert") }
        items += ConstructionKind.allCases.map { toolItem(.construct($0), "Konstruktion", $0.systemImage, "construct plane axis point") }
        items += [
            toolItem(.measure, "Länge, Fläche, Winkel, Radius, Abstand", "sc.measure", "measure"),
            toolItem(.printCheck, "Überhang, Wände, beste Ausrichtung", "printer", "print 3d druck slicer"),
            toolItem(.section, "Schnitt durch das Modell", "sc.section", "section cut"),
            CommandItem(id: "fit", title: "Einpassen", subtitle: "Alles zeigen", systemImage: "arrow.up.left.and.arrow.down.right",
                        keywords: "fit zoom") { [weak self] in self?.send(.fitAll) },
            CommandItem(id: "saveView", title: "Ansicht speichern", subtitle: "Blickwinkel merken", systemImage: "camera.viewfinder",
                        keywords: "view kamera") { [weak self] in self?.saveCurrentView() },
            CommandItem(id: "layers", title: "Ebenen", subtitle: "Browser mit Körpern und Skizzen", systemImage: "square.3.layers.3d",
                        keywords: "browser layers") { [weak self] in self?.showsLayers = true },
            CommandItem(id: "variables", title: "Variablen", subtitle: "Name = Wert", systemImage: "sc.params",
                        keywords: "parameter variable") { [weak self] in self?.showsVariables = true },
            CommandItem(id: "image", title: "Bild aus Fotos", subtitle: "Foto aus dem Album als Vorlage",
                        systemImage: "sc.canvas", keywords: "bild einfügen canvas foto album vorlage") { [weak self] in
                self?.isPickingImage = true
            },
            CommandItem(id: "imageFile", title: "Bild aus Dateien", subtitle: "PNG, JPEG, HEIC oder PDF als Vorlage",
                        systemImage: "folder", keywords: "bild einfügen canvas datei pdf png jpeg heic vorlage") { [weak self] in
                self?.isImportingImageFile = true
            },
            CommandItem(id: "camera", title: "Foto aufnehmen", subtitle: "Mit der Kamera, als Vorlage",
                        systemImage: "camera", keywords: "bild einfügen kamera camera foto vorlage") { [weak self] in
                if CameraCapture.isAvailable {
                    self?.isTakingPhoto = true
                } else {
                    self?.model.message = "Keine Kamera verfügbar."
                }
            },
            CommandItem(id: "project", title: "Projekt einfügen", subtitle: "Körper eines anderen Projekts",
                        systemImage: "folder.badge.plus", keywords: "insert") { [weak self] in self?.showsProjectPicker = true },
            CommandItem(id: "isolate", title: "Isolieren", subtitle: "Nur den gewählten Körper zeigen", systemImage: "scope",
                        keywords: "isolate") { [weak self] in self?.toggleIsolate() },
            CommandItem(id: "drawing", title: "Zeichnung erstellen", subtitle: "Ansichten mit Maßen als PDF oder DXF",
                        systemImage: "doc.richtext", keywords: "drawing zeichnung technische pdf dxf ansichten") { [weak self] in
                self?.showsDrawing = true
            },
            CommandItem(id: "display.hiddenEdges", title: DisplayMode.hiddenEdges.rawValue, subtitle: "Anzeigemodus",
                        systemImage: DisplayMode.hiddenEdges.systemImage, keywords: "hidden lines verdeckt gestrichelt") { [weak self] in
                self?.displayMode = .hiddenEdges
            },
            CommandItem(id: "display.zebra", title: DisplayMode.zebra.rawValue, subtitle: "Flächenübergänge prüfen",
                        systemImage: DisplayMode.zebra.systemImage, keywords: "zebra stripes streifen tangential") { [weak self] in
                self?.displayMode = .zebra
            },
            CommandItem(id: "component", title: "Als Komponente", subtitle: "Kopien bleiben verknüpft",
                        systemImage: "shippingbox", keywords: "component instance verknüpfen") { [weak self] in
                guard let self else { return }
                let chosen = self.model.selectedBodies.isEmpty ? (self.model.selectedBody.map { [$0] } ?? [])
                    : self.model.selectedBodies
                if chosen.isEmpty {
                    self.model.message = "Erst einen Körper wählen, dann „Als Komponente“."
                } else {
                    self.model.makeComponent(chosen)
                }
            },
            CommandItem(id: "undo", title: "Rückgängig", subtitle: "Zwei Finger tippen", systemImage: "arrow.uturn.backward",
                        keywords: "undo") { [weak self] in self?.undo() },
            CommandItem(id: "redo", title: "Wiederholen", subtitle: "Drei Finger tippen", systemImage: "arrow.uturn.forward",
                        keywords: "redo") { [weak self] in self?.redo() },
        ]
        // Blech (App/Sheet/SheetUI.swift)
        items += SheetUI.searchItems(self)
        // Build 152: Baugruppe, KI, Prüfungen und die Kurzanleitung sind auch über die Suche erreichbar
        items += [
            CommandItem(id: "joint", title: "Gelenk", subtitle: "Zwei Teile drehbar oder verschiebbar verbinden",
                        systemImage: "link", keywords: "joint mate scharnier gelenk baugruppe assembly drehen schieben") { [weak self] in
                self?.startCommand(.joint)
            },
            CommandItem(id: "assembly", title: "Baugruppe bewegen", subtitle: "Gelenke mit Regler, Kollisionen",
                        systemImage: "gearshape.2", keywords: "assembly baugruppe bewegen gelenk motion kollision") { [weak self] in
                self?.startCommand(.assembly)
            },
            CommandItem(id: "motion", title: "Bewegung prüfen", subtitle: "Einen Körper drehen oder schieben, Kollisionen",
                        systemImage: "arrow.triangle.2.circlepath", keywords: "motion bewegung kollision scharnier") { [weak self] in
                self?.startCommand(.motion)
            },
            CommandItem(id: "stress", title: "Belastung prüfen", subtitle: "Kraft, Material, Schwachstellen farbig",
                        systemImage: "scalemass", keywords: "stress belastung festigkeit kraft simulation fem last") { [weak self] in
                self?.startCommand(.stress)
            },
            CommandItem(id: "closure", title: "Verschlussgenerator", subtitle: "Rohr mit Schraub-, Bajonett-, Steck- oder Schnappdeckel – passend für den 3D-Druck",
                        systemImage: "cylinder.split.1x2",
                        keywords: "verschluss röhre rohr röhrengenerator dose behälter deckel schraubdeckel bajonett schnappdeckel steckdeckel kappe stopfen gewinde tube cap container") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.closure)
            },
            CommandItem(id: "genBox", title: "Boxen-Generator", subtitle: "Box mit Fächern und Stülp-, Einlege-, Schiebe- oder Klappdeckel",
                        systemImage: "shippingbox",
                        keywords: "box kiste dose schachtel behälter kasten fächer trennwand sortierkasten deckel stülpdeckel schiebedeckel einlegedeckel klappdeckel scharnier schnappverschluss vorhängeschloss schloss öse generator container bin") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genBox)
            },
            CommandItem(id: "genBin", title: "Stapelkasten", subtitle: "Vorn offener Kasten für Schrauben und Kleinteile – stapelbar, mit Schild",
                        systemImage: "tray.2",
                        keywords: "stapelkasten sichtlagerkasten lagerkasten schraubendose schraubenkasten kleinteile sortierkasten stapelbox regal werkstatt schild etikett bin stackable generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genBin)
            },
            CommandItem(id: "genGrille", title: "Mustergenerator", subtitle: "Gitterplatte mit Rahmen: Wabe, Raute, Dreieck, Quadrat, Lochblech, Langloch, Lamellen",
                        systemImage: "circle.hexagongrid",
                        keywords: "muster mustergenerator gitter wabe waben wabengitter honeycomb raute rauten renngitter kühlergitter tuning dreieck dreiecke quadrat lochblech rundloch langloch lamellen lüftungsgitter grill abdeckung sieb lautsprecher pattern generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genGrille)
            },
            CommandItem(id: "genGear", title: "Zahnrad-Generator", subtitle: "Stirnrad mit Evolventenverzahnung, Radpaar im Eingriff, Rad mit Zahnstange",
                        systemImage: "gearshape",
                        keywords: "zahnrad zahnräder stirnrad getriebe übersetzung modul zähne evolvente ritzel zahnstange radpaar gear spur rack pinion generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genGear)
            },
            CommandItem(id: "genHinge", title: "Scharnier-Generator", subtitle: "Rollenscharnier mit zwei Blättern – am Stück gedruckt oder mit Stift",
                        systemImage: "book",
                        keywords: "scharnier scharniere gelenk klappe deckel tür band rollenscharnier print in place stift bolzen hinge generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genHinge)
            },
            CommandItem(id: "genPipe", title: "Rohrverbinder", subtitle: "Gerader Adapter zwischen zwei Rohren oder Schläuchen – Muffe, Reduzierung, Schlauchtülle",
                        systemImage: "arrow.up.and.down.circle",
                        keywords: "rohrverbinder rohr adapter muffe reduzierung schlauch schlauchtülle tülle staubsauger absaugung ht-rohr gartenschlauch verbinder kupplung pipe hose fitting generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genPipe)
            },
            CommandItem(id: "genKnob", title: "Knauf-Generator", subtitle: "Drehknauf für Schraube oder Mutter: Stern, Rändel oder glatt, auch für D-Welle",
                        systemImage: "seal",
                        keywords: "knauf knäufe knopf drehknopf drehgriff sterngriff griff rändel rändelknopf flügelmutter mutter schraube klemmhebel potiknopf knob handle generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genKnob)
            },
            CommandItem(id: "genClip", title: "Schellen-Generator", subtitle: "Schnappclip und Sattelschelle für Rohre und Kabel, zum Schrauben oder Kleben",
                        systemImage: "paperclip",
                        keywords: "schelle schellen rohrschelle rohrclip kabelclip kabelhalter clip klemme halter rohr kabel leitung schlauch sattelschelle schnappclip clamp generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genClip)
            },
            CommandItem(id: "genHook", title: "Haken-Generator", subtitle: "Wandhaken aus einem Stück, auch als Gabel für Stangen und Werkzeugstiele",
                        systemImage: "arrow.turn.right.up",
                        keywords: "haken wandhaken garderobenhaken kleiderhaken wandhalter halter gabel werkzeughalter aufhängen garage werkstatt hook generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genHook)
            },
            CommandItem(id: "genPulley", title: "Riemenscheiben-Generator", subtitle: "Zahnriemenscheiben für GT2 und HTD, glatte Umlenkrollen, Scheiben mit Keilrille",
                        systemImage: "circle.circle",
                        keywords: "riemenscheibe riemenscheiben zahnriemen zahnriemenrad zahnriemenscheibe gt2 htd riemen umlenkrolle rolle keilriemen rundriemen pulley belt generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genPulley)
            },
            CommandItem(id: "genVent", title: "Lüftungsgitter", subtitle: "Schutzgitter für Lüfter 40 bis 140 mm mit passendem Lochabstand",
                        systemImage: "fanblades",
                        keywords: "lüftungsgitter lüftergitter lüfter gitter fingerschutz schutzgitter ventilator fan grill pc gehäuse ringe speichen abdeckung generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genVent)
            },
            CommandItem(id: "genSpring", title: "Feder", subtitle: "Federn zum Drucken: Zickzack, Flachspirale, Schraubenfeder",
                        systemImage: "alternatingcurrent",
                        keywords: "feder federn zickzack druckfeder zugfeder spiralfeder flachspirale drehfeder schraubenfeder wendel spring federrate generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genSpring)
            },
            CommandItem(id: "genBearing", title: "Lager", subtitle: "Rollenlager und Drehteller, die fertig zusammengebaut aus dem Drucker kommen",
                        systemImage: "smallcircle.filled.circle",
                        keywords: "lager kugellager rollenlager wälzlager drehteller drehlager drehkranz drehscheibe lazy susan bearing print in place generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genBearing)
            },
            CommandItem(id: "genSnapFit", title: "Schnapphaken", subtitle: "Verbindungen ohne Schrauben: Schnapphaken mit Gegenstück, Schwalbenschwanz",
                        systemImage: "arrow.turn.right.down",
                        keywords: "schnapphaken schnappverbindung rastnase rasthaken clip steckverbindung schwalbenschwanz zinken nut verbindung snap fit dovetail generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genSnapFit)
            },
            CommandItem(id: "genSpacer", title: "Buchse / Scheibe", subtitle: "Unterlegscheiben, Abstandshalter und Bundbuchsen für M3 bis M8",
                        systemImage: "circle.dashed.inset.filled",
                        keywords: "buchse scheibe unterlegscheibe abstandshalter distanzhülse distanzbuchse bundbuchse hülse spacer washer standoff senkung m3 m4 m5 m6 m8 generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genSpacer)
            },
            CommandItem(id: "genSign", title: "Schild", subtitle: "Namens-, Tür- und Typenschilder mit Text",
                        systemImage: "textformat.abc",
                        keywords: "schild schilder namensschild türschild typenschild etikett anhänger schlüsselanhänger text beschriftung label sign nameplate gravur generator") { [weak self] in
                self?.showsCommandSearch = false
                self?.startCommand(.genSign)
            },
            CommandItem(id: "start.freeform", title: "Neue Freiform", subtitle: "Glatte Form am Käfig ziehen – exakte Flächen",
                        systemImage: "hand.draw", keywords: "freiform form formen modellieren käfig ziehen herausziehen skulptur organisch t-spline fusion") { [weak self] in
                self?.showsCommandSearch = false
                self?.startFreeform()
            },
            CommandItem(id: "start.ai", title: "Mit KI bauen", subtitle: "Beschreiben, Foto oder Maße – die KI konstruiert",
                        systemImage: "sparkles", keywords: "ki ai claude assistent") { [weak self] in
                self?.showsCommandSearch = false
                self?.showsAI = true
            },
            CommandItem(id: "start.guide", title: "So geht's", subtitle: "Die fünf Arbeitswege in Kurzform",
                        systemImage: "map", keywords: "anleitung hilfe workflow einstieg") { [weak self] in
                self?.helpTopic = .workflow
            },
        ]
        return items
    }
}

struct CommandSearchSheet: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var results: [CommandItem] {
        let items = workspace.commandItems
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return items }
        return items.filter {
            $0.title.localizedStandardContains(text) || $0.subtitle.localizedStandardContains(text)
                || $0.keywords.localizedStandardContains(text)
        }
    }

    var body: some View {
        NavigationStack {
            List(results) { item in
                Button {
                    run(item)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            Text(item.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        ToolIcon(item.systemImage, size: 24)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .foregroundStyle(.primary)
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Befehl suchen")
            .onSubmit(of: .search) {
                if let first = results.first { run(first) }
            }
            .navigationTitle("Befehle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func run(_ item: CommandItem) {
        dismiss()
        // Erst nach dem Schließen ausführen, sonst überlagern sich Blätter (Variablen, Projekte)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { item.action() }
    }
}
