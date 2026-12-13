// Objective-C-Schnittstelle zum Geometriekernel (OpenCASCADE).
// Swift sieht nur diese Klassen; alles C++ bleibt in PCKShape.mm.
#import <Foundation/Foundation.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

/// Dreiecksnetz und Kantenlinien für den Renderer.
@interface PCKMesh : NSObject
/// Float32 je Vertex: x, y, z, nx, ny, nz
@property (nonatomic, readonly) NSData *vertexData;
/// UInt32, drei Indizes je Dreieck
@property (nonatomic, readonly) NSData *indexData;
/// UInt32 je Dreieck: Nummer der Fläche (ab 1), passend zu planeOfFace:, edgeNumbersOfFace: usw.
@property (nonatomic, readonly) NSData *faceIndexData;
/// Float32-Punktpaare (x, y, z, x, y, z) der sichtbaren Kanten
@property (nonatomic, readonly) NSData *edgeData;
/// UInt32 je Punktpaar: Nummer der Kante (ab 1, 0 = unbekannt), passend zu filletingEdges: usw.
@property (nonatomic, readonly) NSData *edgeIndexData;
@end

typedef NS_ENUM(NSInteger, PCKBlendCorner)     { PCKBlendCornerRollingBall = 0, PCKBlendCornerSetback = 1 };
typedef NS_ENUM(NSInteger, PCKBlendContinuity) {
    PCKBlendContinuityG1 NS_SWIFT_NAME(g1) = 0,
    PCKBlendContinuityG2 NS_SWIFT_NAME(g2) = 1
};
typedef NS_ENUM(NSInteger, PCKBlendProfile)    { PCKBlendProfileCircle = 0, PCKBlendProfileConic = 1 };
typedef NS_ENUM(NSInteger, PCKBlendOverflow)   { PCKBlendOverflowAutomatic = 0, PCKBlendOverflowKeepEdge = 1 };

/// Rundungsoptionen (Shapr3D „Corners / Continuity / Profile / Overflow“). Standard = Rolling Ball, G1, Kreis, Auto.
/// Bei Standard delegieren die options-Methoden bitgleich an die alten Methoden; sonst gibt es keinen stillen Rückfall:
/// entweder das gewünschte Ergebnis oder nil.
@interface PCKBlendOptions : NSObject <NSCopying>
@property (nonatomic) PCKBlendCorner corner;
/// mm ab Eckpunkt entlang jeder Kante; nur bei corner == Setback; > 0 und endlich
@property (nonatomic) double setback;
@property (nonatomic) PCKBlendContinuity continuity;
@property (nonatomic) PCKBlendProfile profile;
/// 0,1 … 0,9; nur bei profile == Conic (und continuity == G2)
@property (nonatomic) double rho;
@property (nonatomic) PCKBlendOverflow overflow;
@property (nonatomic, readonly) BOOL isStandard;
/// Werte plausibel (setback > 0 bei Setback, rho 0,1…0,9 bei Kegelschnitt, Kegelschnitt nur mit G2)?
@property (nonatomic, readonly) BOOL isValid;
+ (instancetype)standardOptions NS_SWIFT_NAME(standard());
@end

/// Unveränderlicher Volumenkörper (B-Rep). Jede Operation liefert einen neuen Körper.
@interface PCKShape : NSObject

/// YES, wenn die App mit OpenCASCADE gebaut wurde.
@property (class, nonatomic, readonly) BOOL kernelAvailable;
/// YES, wenn STEP-Import/-Export verfügbar ist.
@property (class, nonatomic, readonly) BOOL stepAvailable;

/// Quader, in X/Y zentriert, Unterseite auf Z = 0. Maße in mm.
+ (PCKShape *)boxWithWidth:(double)width depth:(double)depth height:(double)height
    NS_SWIFT_NAME(box(width:depth:height:));

/// Zylinder: Grundkreis um base, entlang axis (wird normiert) um height > 0.
+ (nullable PCKShape *)cylinderWithBase:(simd_double3)base axis:(simd_double3)axis
                                 radius:(double)radius height:(double)height
    NS_SWIFT_NAME(cylinder(base:axis:radius:height:));

/// Kugel um center.
+ (nullable PCKShape *)sphereWithCenter:(simd_double3)center radius:(double)radius
    NS_SWIFT_NAME(sphere(center:radius:));

/// Kegel bzw. Kegelstumpf: Grundkreis um base, entlang axis um height > 0. topRadius darf 0 sein.
+ (nullable PCKShape *)coneWithBase:(simd_double3)base axis:(simd_double3)axis
                       bottomRadius:(double)bottomRadius topRadius:(double)topRadius height:(double)height
    NS_SWIFT_NAME(cone(base:axis:bottomRadius:topRadius:height:));

/// Ellipse in der Ebene durch center mit Normale normal (xAxis liegt in der Ebene), verschoben um direction.
+ (nullable PCKShape *)ellipsePrismWithCenter:(simd_double3)center normal:(simd_double3)normal
                                        xAxis:(simd_double3)xAxis radiusX:(double)radiusX
                                      radiusY:(double)radiusY direction:(simd_double3)direction
    NS_SWIFT_NAME(ellipsePrism(center:normal:xAxis:radiusX:radiusY:direction:));

/// Gerades Prisma: geschlossenes ebenes Polygon (xyz abwechselnd), verschoben um direction.
/// nil bei ungültigem Profil.
+ (nullable PCKShape *)prismWithPointsXYZ:(NSArray<NSNumber *> *)xyz direction:(simd_double3)direction
    NS_SWIFT_NAME(prism(pointsXYZ:direction:));

/// Prisma aus einem Skizzenprofil mit exakten Kurven, verschoben um direction.
/// wires[0] ist die Außenkontur, weitere Einträge sind Löcher. Jede Kontur ist eine Folge von Segmenten,
/// jeweils Typnummer und Werte in Weltkoordinaten:
///   0 Linie: p1, p2
///   1 Bogen durch drei Punkte: Start, Punkt auf dem Bogen, Ende
///   2 Kette kubischer Bézierkurven: n, dann n = 3k + 1 Pole (Fit-Spline)
///   3 Vollkreis: Mitte, Normale, Radius
///   4 Vollellipse: Mitte, Normale, X-Achse, Radius X, Radius Y
///   5 B-Spline durch Kontrollpunkte, Enden fest: n, dann n Pole
///   6 geschlossener (periodischer) kubischer B-Spline: n, dann n Pole
/// nil bei ungültigem Profil oder ohne Kernel.
+ (nullable PCKShape *)prismWithProfileWires:(NSArray<NSArray<NSNumber *> *> *)wires direction:(simd_double3)direction
    NS_SWIFT_NAME(prism(profileWires:direction:));

/// Prisma wie prismWithProfileWires:, die Seitenflächen um degrees geneigt (Verjüngung wie in Fusion 360,
/// Neutralebene = Profilebene). nil, wenn der Kernel die Neigung nicht bilden kann.
+ (nullable PCKShape *)draftPrismWithProfileWires:(NSArray<NSArray<NSNumber *> *> *)wires
                                        direction:(simd_double3)direction angle:(double)degrees
    NS_SWIFT_NAME(draftPrism(profileWires:direction:angle:));

/// Ebene Fläche aus einem Skizzenprofil (Kodierung wie oben), z. B. zum Einfärben eines Bereichs.
+ (nullable PCKShape *)faceWithProfileWires:(NSArray<NSArray<NSNumber *> *> *)wires
    NS_SWIFT_NAME(face(profileWires:));

/// Torus um center, Achse axis; minorRadius < majorRadius.
+ (nullable PCKShape *)torusWithCenter:(simd_double3)center axis:(simd_double3)axis
                           majorRadius:(double)majorRadius minorRadius:(double)minorRadius
    NS_SWIFT_NAME(torus(center:axis:majorRadius:minorRadius:));

/// Rotationskörper eines Skizzenprofils um eine Achse; Winkel im Bogenmaß (negativ = Gegenrichtung, max. 2π).
+ (nullable PCKShape *)revolveProfileWires:(NSArray<NSArray<NSNumber *> *> *)wires axisOrigin:(simd_double3)origin
                             axisDirection:(simd_double3)direction angle:(double)radians
    NS_SWIFT_NAME(revolve(profileWires:axisOrigin:axisDirection:angle:));

/// Profil entlang eines offenen Pfads ziehen (Pfad kodiert wie eine Kontur).
+ (nullable PCKShape *)sweepProfileWires:(NSArray<NSArray<NSNumber *> *> *)wires path:(NSArray<NSNumber *> *)path
    NS_SWIFT_NAME(sweep(profileWires:path:));

/// Übergangskörper durch mehrere geschlossene Konturen (in Reihenfolge).
+ (nullable PCKShape *)loftThroughWires:(NSArray<NSArray<NSNumber *> *> *)sections NS_SWIFT_NAME(loft(sections:));

/// Loft mit Tangentenbedingung (näherungsweise): startOffset bzw. endOffset ≠ 0 fügt hinter dem ersten bzw. vor
/// dem letzten Querschnitt eine um diesen Vektor verschobene Kopie ein, sodass die Fläche dort in dieser Richtung
/// ausläuft (z. B. senkrecht zur Skizzenebene). Nullvektor = frei.
+ (nullable PCKShape *)loftThroughWires:(NSArray<NSArray<NSNumber *> *> *)sections
                            startOffset:(simd_double3)startOffset endOffset:(simd_double3)endOffset
    NS_SWIFT_NAME(loft(sections:startOffset:endOffset:));

/// Loft entlang von Führungskurven (offene Pfade, kodiert wie eine Kontur). Die erste Führung ist die Leitkurve:
/// die Querschnitte werden an ihr entlanggeführt und ineinander übergeblendet (BRepOffsetAPI_MakePipeShell mit
/// mehreren Profilen). Eine zweite Führung steuert die Verdrehung (Hilfsleitkurve). Die Führungen sollten am
/// ersten Querschnitt beginnen und durch alle Querschnitte laufen. nil bei Fehlschlag oder ohne Kernel.
+ (nullable PCKShape *)loftThroughWires:(NSArray<NSArray<NSNumber *> *> *)sections
                                 guides:(NSArray<NSArray<NSNumber *> *> *)guides
    NS_SWIFT_NAME(loft(sections:guides:));

/// Dünn extrudieren (Fusion 360 „Dünn“): jede Kontur wird zu einer Wand der Stärke thickness und um direction
/// verschoben. wires wie prismWithProfileWires: (wires[0] Außenkontur, weitere Löcher); offene Konturen sind
/// erlaubt (Linienzug). side: 0 = mittig, 1 = innen (ins Profil; bei offenen Konturen Seite 1),
/// 2 = außen (Seite 2). planeOrigin/planeNormal: Skizzenebene (für offene, gerade Konturen nötig).
+ (nullable PCKShape *)thinPrismWithProfileWires:(NSArray<NSArray<NSNumber *> *> *)wires
                                     planeOrigin:(simd_double3)origin planeNormal:(simd_double3)normal
                                       thickness:(double)thickness side:(NSInteger)side
                                       direction:(simd_double3)direction
    NS_SWIFT_NAME(thinPrism(profileWires:planeOrigin:planeNormal:thickness:side:direction:));

/// Feder: Kreisquerschnitt (wireDiameter) entlang einer Schraubenlinie um die Achse base/axis mit radius
/// (Mitte des Drahts), Steigung pitch je Umdrehung und Gesamthöhe height. nil bei Fehler oder ohne Kernel.
+ (nullable PCKShape *)springWithBase:(simd_double3)base axis:(simd_double3)axis radius:(double)radius
                                pitch:(double)pitch height:(double)height leftHanded:(BOOL)leftHanded
                         wireDiameter:(double)wireDiameter
    NS_SWIFT_NAME(spring(base:axis:radius:pitch:height:leftHanded:wireDiameter:));

/// Schraubenkörper mit beliebigem Querschnitt (Gewinde, Vierkantfeder): profileRZ ist ein geschlossenes
/// Polygon in der Achsebene als Paare (r, z) – r = Abstand von der Achse, z = Höhe ab base. Die Schraubenlinie
/// hat den Radius radius (Bezug für die Führung), Steigung pitch und Höhe height.
+ (nullable PCKShape *)helixSweepWithBase:(simd_double3)base axis:(simd_double3)axis radius:(double)radius
                                    pitch:(double)pitch height:(double)height leftHanded:(BOOL)leftHanded
                                profileRZ:(NSArray<NSNumber *> *)profileRZ
    NS_SWIFT_NAME(helixSweep(base:axis:radius:pitch:height:leftHanded:profileRZ:));

/// Gewindekörper (Werkzeug „Gewinde“): ein Gang als geschlossenes Polygon profileRZ in der Achsebene (Paare r, z;
/// r = Abstand von der Achse bei z = 0, z relativ zur Gangmitte) wird entlang einer Schraubenlinie mit der Steigung
/// lead je Umdrehung gezogen (feste Binormale = Achse; zylindrisch je Umdrehung eine Kante), starts Gänge
/// gleichmäßig verteilt. Der Gang läuft eine Umdrehung über beide Enden hinaus und wird dann eben bei 0 und length
/// (entlang axis ab base) abgeschnitten. Das Profil wird axial auf höchstens Steigung/Gangzahl − 2 µm begrenzt
/// (Windungen berühren sich nie); nach dem Zug wird die Orientierung geprüft und bei Bedarf repariert.
/// taper = Radiusänderung je mm entlang axis (0 = zylindrisch, Kegel 1:16 = 1/32; Kegelschraubenlinie auf einer
/// Kegelfläche). Ergebnis ist ein Verbund aus einem Kernzylinder mit coreRadius (nur wenn > 0, auch bei Kegel
/// zylindrisch) und einem Verbund aller Gänge – nicht vereinigt, zum Abziehen mit cutting(_:fuzzy:).
/// nil bei Fehler oder ohne Kernel.
+ (nullable PCKShape *)threadWithBase:(simd_double3)base axis:(simd_double3)axis length:(double)length
                                 lead:(double)lead starts:(NSInteger)starts taper:(double)taper
                           leftHanded:(BOOL)leftHanded profileRZ:(NSArray<NSNumber *> *)profileRZ
                           coreRadius:(double)coreRadius
    NS_SWIFT_NAME(thread(base:axis:length:lead:starts:taper:leftHanded:profileRZ:coreRadius:));

/// Fasst mehrere Körper zu einem Verbund zusammen (ohne Kernel: nur der erste).
+ (nullable PCKShape *)compoundOfShapes:(NSArray<PCKShape *> *)shapes NS_SWIFT_NAME(compound(_:));

/// Boolesche Operationen. nil, wenn die Operation fehlschlägt oder kein Kernel vorhanden ist.
- (nullable PCKShape *)cutting:(PCKShape *)tool NS_SWIFT_NAME(cutting(_:));
- (nullable PCKShape *)fusing:(PCKShape *)other NS_SWIFT_NAME(fusing(_:));
/// Abziehen mehrerer Werkzeuge in einem Schritt: jedes Teil der obersten Ebene eines Verbunds ist ein eigenes
/// Werkzeug (Werkzeuge dürfen sich überlappen; ein verschachtelter Verbund wie die Gänge eines Gewindes bleibt ein
/// Werkzeug). fuzzy > 0 setzt den Fuzzy-Wert (z. B. 1e-5 mm bei Gewindegängen). Scheitert der Schritt oder ist das
/// Ergebnis ungültig, wird Werkzeug für Werkzeug abgezogen (mit, dann ohne Fuzzy-Wert). nil bei Fehler/ohne Kernel.
- (nullable PCKShape *)cuttingTool:(PCKShape *)tool fuzzy:(double)fuzzy NS_SWIFT_NAME(cutting(_:fuzzy:));
- (nullable PCKShape *)intersecting:(PCKShape *)other NS_SWIFT_NAME(intersecting(_:));

/// Zieht eine ebene Fläche entlang ihrer Normale: distance > 0 trägt Material auf, < 0 trägt ab.
- (nullable PCKShape *)extrudingFace:(NSInteger)face distance:(double)distance
    NS_SWIFT_NAME(extruding(face:distance:));

/// Mehrere ebene Flächen zugleich entlang ihrer eigenen Normale ziehen (Nummern bleiben gültig, weil alle
/// Prismen aus dem Ausgangskörper entstehen).
- (nullable PCKShape *)extrudingFaces:(NSArray<NSNumber *> *)faces distance:(double)distance
    NS_SWIFT_NAME(extruding(faces:distance:));

/// Fläche versetzen (Shapr3D „Offset Face“): Flächen um distance nach außen (> 0) bzw. innen verschieben,
/// Nachbarflächen werden verlängert oder gekürzt; geht auch mit Zylinderflächen (Bohrung weiter/enger).
- (nullable PCKShape *)offsettingFaces:(NSArray<NSNumber *> *)faces distance:(double)distance
    NS_SWIFT_NAME(offsetting(faces:distance:));

/// Fläche ersetzen (Shapr3D „Replace Face“): ebene Flächen bis an die Zielebene verlängern bzw. kürzen.
- (nullable PCKShape *)replacingFaces:(NSArray<NSNumber *> *)faces planeOrigin:(simd_double3)origin
                          planeNormal:(simd_double3)normal NS_SWIFT_NAME(replacing(faces:planeOrigin:planeNormal:));

/// Zylinderfläche als [ox, oy, oz, dx, dy, dz, r] (Achse und Radius); nil bei anderen Flächen.
- (nullable NSArray<NSNumber *> *)cylinderOfFace:(NSInteger)face NS_SWIFT_NAME(cylinder(ofFace:));

/// Körper zwischen zwei geschlossenen Linienzügen gleicher Punktzahl (x, y, z je Punkt), Seiten geradlinig
/// verbunden (für „Umhüllen und Prägen“).
+ (nullable PCKShape *)ruledSolidBetween:(NSArray<NSNumber *> *)first and:(NSArray<NSNumber *> *)second
    NS_SWIFT_NAME(ruledSolid(between:and:));

/// Kante abdrücken (Imprint): teilt die Körperflächen entlang der Werkzeugform (z. B. einer Skizzenfläche auf
/// der Körperfläche); der Körper bleibt ganz, bekommt aber neue Kanten und Teilflächen.
- (nullable PCKShape *)imprinting:(PCKShape *)tool NS_SWIFT_NAME(imprinting(_:));

/// Schale: entfernt die Fläche (Nummer aus faceIndexData) und höhlt den Körper mit der Wandstärke aus.
- (nullable PCKShape *)shellingRemovingFace:(NSInteger)face thickness:(double)thickness
    NS_SWIFT_NAME(shelling(removingFace:thickness:));
/// Schale mit mehreren offenen Flächen; ohne Flächen entsteht ein geschlossener Hohlkörper.
- (nullable PCKShape *)shellingRemovingFaces:(NSArray<NSNumber *> *)faces thickness:(double)thickness
    NS_SWIFT_NAME(shelling(removingFaces:thickness:));

/// Ganzen Körper aufdicken (distance > 0) bzw. verjüngen (< 0): alle Flächen um distance versetzt, Kanten bleiben
/// scharf (Schnitt der Nachbarflächen), sonst gerundet. Für das Spiel beim Abziehen und die Negativform.
/// nil, wenn der Versatz scheitert oder kein gültiger Körper entsteht (bzw. ohne Kernel).
- (nullable PCKShape *)offsetSolidBy:(double)distance NS_SWIFT_NAME(offsetSolid(distance:));

/// Lageänderungen; liefern jeweils einen neuen Körper.
- (nullable PCKShape *)translatedBy:(simd_double3)offset NS_SWIFT_NAME(translated(by:));
- (nullable PCKShape *)rotatedAroundOrigin:(simd_double3)origin axis:(simd_double3)axis angle:(double)radians
    NS_SWIFT_NAME(rotated(origin:axis:angle:));
- (nullable PCKShape *)mirroredAtPlaneOrigin:(simd_double3)origin normal:(simd_double3)normal
    NS_SWIFT_NAME(mirrored(planeOrigin:normal:));

/// Skalieren um center, je Achse ein Faktor (gleiche Faktoren = gleichmäßig).
- (nullable PCKShape *)scaledAboutPoint:(simd_double3)center factors:(simd_double3)factors
    NS_SWIFT_NAME(scaled(center:factors:));

/// Teilt den Körper an einer Ebene in zwei Körper; nil, wenn die Ebene ihn nicht schneidet.
- (nullable NSArray<PCKShape *> *)splitAtPlaneOrigin:(simd_double3)origin normal:(simd_double3)normal
    NS_SWIFT_NAME(split(planeOrigin:normal:));
/// Teilt den Körper mit einem Werkzeug (anderer Körper, Prisma aus Skizzenbereichen …) in alle entstehenden
/// Teilkörper; nil, wenn weniger als zwei Teile entstehen.
- (nullable NSArray<PCKShape *> *)splitByTool:(PCKShape *)tool NS_SWIFT_NAME(split(by:));
/// Getrennte Teilkörper: sich berührende Solids werden verschmolzen, voneinander getrennte einzeln geliefert
/// (mindestens ein Eintrag; ohne Kernel bzw. bei Fehler der Körper selbst).
- (NSArray<PCKShape *> *)separatedSolids NS_SWIFT_NAME(separatedSolids());
/// Wie separatedSolids, aber jeder Teil eines Verbunds (Compound aus mehreren Formen, z. B. je Skizzenbereich ein
/// Prisma) bleibt ein eigener Körper, auch wenn er andere berührt; verschmolzen wird nur innerhalb eines Teils.
- (NSArray<PCKShape *> *)separatedParts NS_SWIFT_NAME(separatedParts());
/// Jeder Solid einzeln, auch sich berührende (In Einzelkörper trennen); ein Solid bzw. ohne Kernel: der Körper selbst.
- (NSArray<PCKShape *> *)solidParts NS_SWIFT_NAME(solidParts());

/// YES, wenn der Punkt im Inneren eines Teilkörpers liegt (BRepClass3d_SolidClassifier); ohne Kernel NO.
- (BOOL)containsPoint:(simd_double3)point NS_SWIFT_NAME(contains(point:));

/// Gültiger, geschlossener Körper: dieser selbst, wenn BRepCheck_Analyzer ihn als gültig erkennt, sonst die mit
/// ShapeFix_Shape reparierte Fassung; nil, wenn er ungültig bleibt oder kein Volumen hat (ohne Kernel: dieser selbst).
- (nullable PCKShape *)validatedSolid NS_SWIFT_NAME(validatedSolid());
/// Topologische Prüfung ohne Reparatur; insbesondere für Worker-Ergebnisse vor einer Vorschau.
@property (nonatomic, readonly) BOOL isBRepValid;
/// Prüft BRep und sichtbares Netz eines Worker-Ergebnisses gegen den Ausgangskörper.
- (BOOL)isValidBlendPreviewFromShape:(PCKShape *)source NS_SWIFT_NAME(isValidBlendPreview(from:));
/// Konservative Volumengrenze für eine einzelne gerade, rechtwinklige Kante zwischen ebenen Flächen.
/// Bei nicht abgedeckter Topologie wird keine Aussage getroffen (YES).
- (BOOL)hasPlausibleSingleEdgeFilletVolumeFromShape:(PCKShape *)source edge:(NSInteger)edge radius:(double)radius
    NS_SWIFT_NAME(hasPlausibleSingleEdgeFilletVolume(from:edge:radius:));

/// Messwerte (mm, mm², mm³); 0 ohne Kernel.
@property (nonatomic, readonly) double volume;
/// Anzahl der Flächen (Flächennummern laufen von 1 bis faceCount).
@property (nonatomic, readonly) NSInteger faceCount;
/// Schwerpunkt [x, y, z] (gleichmäßige Dichte); nil ohne Kernel.
@property (nonatomic, readonly, nullable) NSArray<NSNumber *> *centerOfMass;
/// Hüllquader aus der Geometrie (nicht aus dem Anzeigenetz): [xmin, ymin, zmin, xmax, ymax, zmax]; nil ohne Kernel.
@property (nonatomic, readonly, nullable) NSArray<NSNumber *> *boundingBox;
/// Kürzester Abstand zu einem anderen Körper: [Abstand, x1, y1, z1, x2, y2, z2]; nil bei Fehler.
- (nullable NSArray<NSNumber *> *)minimumDistanceTo:(PCKShape *)other NS_SWIFT_NAME(minimumDistance(to:));
- (double)lengthOfEdge:(NSInteger)edge NS_SWIFT_NAME(length(ofEdge:));
- (double)areaOfFace:(NSInteger)face NS_SWIFT_NAME(area(ofFace:));
/// Messen: Geometrie einer Kante als [Art, Länge, Start x, y, z, Ende x, y, z, Mitte x, y, z, Achse x, y, z,
/// Radius, zweiter Radius, Öffnungswinkel (Bogenmaß), geschlossen (0/1)]. Art: 0 Strecke, 1 Kreis bzw. Kreisbogen,
/// 2 Ellipse (Radius = große, zweiter Radius = kleine Halbachse), 3 sonstige Kurve. nil ohne Kernel bzw. bei Fehler.
- (nullable NSArray<NSNumber *> *)geometryOfEdge:(NSInteger)edge NS_SWIFT_NAME(geometry(ofEdge:));
/// Messen: Art der Fläche als [Art, a, b]. Art: 0 eben, 1 Zylinder (a = Radius), 2 Kegel (a = halber
/// Öffnungswinkel im Bogenmaß, b = Bezugsradius), 3 Kugel (a = Radius), 4 Torus (a, b = Radien), 5 sonstige.
- (nullable NSArray<NSNumber *> *)surfaceOfFace:(NSInteger)face NS_SWIFT_NAME(surface(ofFace:));
/// Messen: Punkte entlang aller Randkanten einer Fläche (x, y, z hintereinander), fein abgetastet
/// (Sehnenfehler höchstens deflection mm). Für Länge × Breite ebener Flächen und die Höhe von Zylindern.
- (nullable NSArray<NSNumber *> *)outlineOfFace:(NSInteger)face deflection:(double)deflection
    NS_SWIFT_NAME(outline(ofFace:deflection:));
/// Kantennummern einer Fläche (ohne Nahtkanten).
- (NSArray<NSNumber *> *)edgeNumbersOfFace:(NSInteger)face NS_SWIFT_NAME(edgeNumbers(ofFace:));
/// Alle über echte Eckpunkte zusammenhängenden Randkanten derselben Fläche, beginnend bei edge.
/// Andere geschlossene Ränder (z. B. Bohrungen) bleiben getrennt. Leeres Array, wenn edge nicht zu face gehört.
- (NSArray<NSNumber *> *)connectedEdgeNumbersOfFace:(NSInteger)face startingAtEdge:(NSInteger)edge
    NS_SWIFT_NAME(connectedEdges(ofFace:startingAt:));
/// Tangential anschließende BRep-Kanten auf mindestens einer gemeinsamen Fläche (max. 3° Abweichung).
/// Die Startkante ist enthalten; eine rechtwinklige Ecke beendet die Kette.
- (NSArray<NSNumber *> *)tangentEdgeNumbersStartingAtEdge:(NSInteger)edge
    NS_SWIFT_NAME(tangentEdges(startingAt:));

/// Rundet bzw. fast einzelne Kanten (Nummern aus edgeIndexData). nil bei Fehler.
- (nullable PCKShape *)filletingEdges:(NSArray<NSNumber *> *)edges radius:(double)radius
    NS_SWIFT_NAME(filleting(edges:radius:));
/// Teilabrundung: relative Start- und Endposition auf einer einzelnen geraden oder höchstens halbkreisförmigen Kante.
/// Das verrundete Material wird auf den Abschnitt begrenzt; an Start und Ende entstehen ebene Abschlussflächen.
- (nullable PCKShape *)partiallyFilletingEdge:(NSInteger)edge radius:(double)radius start:(double)start end:(double)end
    NS_SWIFT_NAME(partiallyFilleting(edge:radius:start:end:));
- (nullable PCKShape *)chamferingEdges:(NSArray<NSNumber *> *)edges distance:(double)distance
    NS_SWIFT_NAME(chamfering(edges:distance:));
/// Fase mit zwei Abständen (distance auf der einen, distance2 auf der anderen Nachbarfläche).
- (nullable PCKShape *)chamferingEdges:(NSArray<NSNumber *> *)edges distance:(double)distance
                             distance2:(double)distance2 NS_SWIFT_NAME(chamfering(edges:distance:distance2:));
/// Diagnose nach einer gescheiterten Mehrfachauswahl: die Kanten (Nummern aus edgeIndexData), die OCCT schon
/// beim Hinzufügen ablehnt (je Kante eigener Builder, nur Add, Contour == 0: Naht, tangentialer Übergang,
/// veraltete Nummer). Kein Filter – das Ergebnis dient nur der Meldung. Ohne Kernel: alle Kanten.
- (NSArray<NSNumber *> *)unblendableEdges:(NSArray<NSNumber *> *)edges value:(double)value chamfer:(BOOL)chamfer
    NS_SWIFT_NAME(unblendableEdges(_:value:chamfer:));

/// Unabhängige Kopie (Geometrie kopiert, gleiche Flächen- und Kantennummern) für Rechnungen im Hintergrund,
/// während der Vordergrund diesen Körper weiter benutzt (vernetzt). nil bei Fehler bzw. abweichender Nummerierung.
- (nullable PCKShape *)independentCopy NS_SWIFT_NAME(independentCopy());
/// OCCT-BRep für die Übertragung in einen isolierten Geometrieprozess.
- (nullable NSData *)brepData NS_SWIFT_NAME(brepData());
+ (nullable PCKShape *)shapeFromBRepData:(NSData *)data NS_SWIFT_NAME(fromBRepData(_:));
/// Wie independentCopy, aber das vorhandene Netz wird als eigene Kopie mitgenommen: ein Ergebnis im Hintergrund muss
/// dann nur die neuen Flächen vernetzen.
- (nullable PCKShape *)independentCopyKeepingMesh NS_SWIFT_NAME(independentCopyKeepingMesh());

/// Variable Rundung (Fusion 360 „Variabler Radius“): Radius radius am Anfang, endRadius am Ende jeder Kante
/// bzw. tangentialen Kantenkette. nil bei Fehler.
- (nullable PCKShape *)filletingEdges:(NSArray<NSNumber *> *)edges radius:(double)radius endRadius:(double)endRadius
    NS_SWIFT_NAME(filleting(edges:radius:endRadius:));
/// Ein Radius je gewählter Kante, gemeinsam in einem Fillet-Builder gerechnet.
- (nullable PCKShape *)filletingEdges:(NSArray<NSNumber *> *)edges radii:(NSArray<NSNumber *> *)radii
    NS_SWIFT_NAME(filleting(edges:radii:));

/// Trägt der Kernel diese Optionskombination? Die Oberfläche schaltet Zeilen danach frei. Ohne OCCT nur Standard.
+ (BOOL)supportsBlendOptions:(PCKBlendOptions *)options NS_SWIFT_NAME(supports(blendOptions:));
/// Rundung mit Optionen (Setback-Ecken, G2, Profil). Standard → wie filletingEdges:radius:. Sonst Ergebnis oder nil,
/// nie ein stiller Rückfall auf Rolling Ball/G1. Radius = Ansatzlinien wie die G1-Rundung mit diesem Radius.
- (nullable PCKShape *)filletingEdges:(NSArray<NSNumber *> *)edges radius:(double)radius
                              options:(PCKBlendOptions *)options NS_SWIFT_NAME(filleting(edges:radius:options:));
/// Ein Radius je Kante, mit Optionen (siehe filletingEdges:radius:options:).
- (nullable PCKShape *)filletingEdges:(NSArray<NSNumber *> *)edges radii:(NSArray<NSNumber *> *)radii
                              options:(PCKBlendOptions *)options NS_SWIFT_NAME(filleting(edges:radii:options:));

/// Sweep entlang Körperkanten (SketchUp „Folge mir“): Profil (Kodierung wie prismWithProfileWires:) entlang der
/// zusammenhängenden Kanten (Nummern aus edgeIndexData) dieses Körpers ziehen; Ecken werden auf Gehrung
/// gesetzt. Liefert nur den neuen Körper.
- (nullable PCKShape *)sweepProfileWires:(NSArray<NSArray<NSNumber *> *> *)wires alongEdges:(NSArray<NSNumber *> *)edges
    NS_SWIFT_NAME(sweep(profileWires:alongEdges:));

/// Entformungsschräge (Fusion 360 „Verjüngung“): Flächen um degrees gegen die Zugrichtung neigen; die
/// Neutralebene geht durch neutralOrigin senkrecht zu pull. nil bei Fehler.
- (nullable PCKShape *)draftingFaces:(NSArray<NSNumber *> *)faces pull:(simd_double3)pull
                       neutralOrigin:(simd_double3)neutralOrigin angle:(double)degrees
    NS_SWIFT_NAME(drafting(faces:pull:neutralOrigin:angle:));

/// Ziehpfeil für eine Kante als [px, py, pz, dx, dy, dz]: Kantenmitte und Richtung ins Material
/// (Winkelhalbierende der beiden Flächen). nil ohne Kernel oder bei ungültiger Kante.
- (nullable NSArray<NSNumber *> *)handleOfEdge:(NSInteger)edge NS_SWIFT_NAME(handle(ofEdge:));

/// Vorhandene Rundung bzw. Fase einer Fläche als [Art, Wert]: Art 1 = Rundung (Radius der Zylinder- bzw.
/// Torusfläche), Art 2 = Fase (Schenkellänge einer schmalen, schräg anschließenden ebenen Fläche).
/// nil bei anderen Flächen oder ohne Kernel.
- (nullable NSArray<NSNumber *> *)blendOfFace:(NSInteger)face NS_SWIFT_NAME(blend(ofFace:));

/// Ebene einer planaren Fläche als [ox, oy, oz, nx, ny, nz], Normale zeigt aus dem Körper heraus.
/// nil bei gekrümmten Flächen.
- (nullable NSArray<NSNumber *> *)planeOfFace:(NSInteger)face NS_SWIFT_NAME(plane(ofFace:));
/// Punkt einer beliebigen Fläche (eben oder gewölbt), der point am nächsten liegt, mit der Flächennormale dort:
/// [px, py, pz, nx, ny, nz], Normale zeigt aus dem Körper heraus (Gewindebohrung auf Rundungen).
/// nil bei Fehler bzw. an entarteten Stellen (z. B. Kugelpol) oder ohne Kernel.
- (nullable NSArray<NSNumber *> *)surfacePointOfFace:(NSInteger)face near:(simd_double3)point
    NS_SWIFT_NAME(surfacePoint(ofFace:near:));

/// Trianguliert den Körper. deflection = maximale Sehnenabweichung in mm.
- (PCKMesh *)triangulateWithDeflection:(double)deflection NS_SWIFT_NAME(triangulate(deflection:));

/// Build 166: wie oben, dazu die Winkelabweichung in rad (Standard 0,10). Größerer Winkel = deutlich weniger Dreiecke
/// an gewölbten Flächen – für die Anzeige sehr schwerer Körper.
- (PCKMesh *)triangulateWithDeflection:(double)deflection angle:(double)angle NS_SWIFT_NAME(triangulate(deflection:angle:));

/// Build 167: nur die Kanten als Linienzüge, ohne die Flächen zu vernetzen (Darstellung „Drahtmodell leicht“) –
/// keine Dreiecke, sehr schnell und sparsam auch bei schweren Körpern.
- (PCKMesh *)edgeMeshWithDeflection:(double)deflection NS_SWIFT_NAME(edgeMesh(deflection:));

/// Build 165: Netz dieses Körpers freigeben (gemerktes Netz und die Dreiecke im Geometriekern). Für Körper, die nicht
/// mehr angezeigt werden, aber im Verlauf bleiben (Rückgängig) – bei Bedarf wird das Netz neu gerechnet.
- (void)dropMeshCache;

/// Netz (STL/3MF) als Körper: points = Float64 x, y, z je Punkt, triangles = UInt32, drei Punktnummern je Dreieck
/// (von außen gesehen gegen den Uhrzeigersinn). Jedes Dreieck wird eine ebene Fläche, Nachbarn teilen sich ihre
/// Kanten; ein geschlossenes Netz wird ein Volumenkörper. Gleich liegende Dreiecke werden zu einer Fläche
/// verschmolzen (Würfelseite = eine Fläche). Offene Netze ergeben eine Schale (isClosedSolid = NO).
/// nil bei Fehler oder ohne Kernel.
+ (nullable PCKShape *)solidFromMeshPoints:(NSData *)points triangles:(NSData *)triangles tolerance:(double)tolerance
    NS_SWIFT_NAME(solid(meshPoints:triangles:tolerance:));
/// Build 180 (Freiform mit exakten Flächen, FormCage.swift): Körper aus bikubischen Bézierflächen. points = Float64,
/// je Fläche 16 Kontrollpunkte × (x, y, z), Reihenfolge u + 4·v. Die Flächen müssen lückenlos aneinanderstoßen;
/// sie werden vernäht, eine geschlossene Schale wird ein Volumenkörper. nil bei Fehler, ohne Kernel oder wenn
/// dabei nicht genau ein Körper entsteht.
+ (nullable PCKShape *)solidFromBezierPatches:(NSData *)points NS_SWIFT_NAME(solid(bezierPatches:));
/// YES, wenn der Körper nur aus geschlossenen Volumen besteht (z. B. nach einem Netzimport).
@property (nonatomic, readonly) BOOL isClosedSolid;

/// STEP (AP214, Einheit mm). nil bzw. NO bei Fehler oder ohne STEP-Unterstützung.
+ (nullable NSArray<PCKShape *> *)shapesFromSTEPFile:(NSString *)path NS_SWIFT_NAME(readSTEP(path:));
/// Interne Projektdatei: übertragene STEP-Wurzeln erhalten, damit ein mehrteiliger Normkörper
/// nach dem Öffnen derselbe logische Körper mit derselben bodies.json-Metazeile bleibt.
+ (nullable NSArray<PCKShape *> *)bodyShapesFromSTEPFile:(NSString *)path NS_SWIFT_NAME(readSTEPBodies(path:));
+ (BOOL)writeShapes:(NSArray<PCKShape *> *)shapes toSTEPFile:(NSString *)path
    NS_SWIFT_NAME(writeSTEP(_:path:));

/// Ansicht für technische Zeichnungen mit Verdeckung (OpenCASCADE Hidden Line Removal, exakt): Blick aus
/// Richtung toEye (vom Modell zum Betrachter), xAxis = Rechtsrichtung der Ansicht (senkrecht zu toEye).
/// Liefert [sichtbar, verdeckt], je Float64-Daten mit 2D-Punktpaaren (x1, y1, x2, y2, …) in mm in der
/// Ansichtsebene (y = toEye × xAxis). nil ohne Kernel bzw. ohne HLR-Toolkit oder bei Fehler.
+ (nullable NSArray<NSData *> *)hiddenLineViewOfShapes:(NSArray<PCKShape *> *)shapes toEye:(simd_double3)toEye
                                                 xAxis:(simd_double3)xAxis deflection:(double)deflection
    NS_SWIFT_NAME(hiddenLineView(_:toEye:xAxis:deflection:));

@end

NS_ASSUME_NONNULL_END
