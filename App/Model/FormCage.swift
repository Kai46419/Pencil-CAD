import Foundation
import simd

// Build 180 (Kai: „exakte Flächen … Sachen verformen wie bei Fusion“, statt Kneten mit Dreiecken): Freiform als
// glatter Körper, der von einem groben Käfig aus Vierecken gesteuert wird (Fusion „Form“, T-Splines).
//
// Der Käfig (FormCage) ist ein geschlossenes Netz aus Vierecken. Aus jedem Viereck wird eine bikubische
// Bézierfläche (Loop/Schaefer, „Approximating Catmull-Clark Subdivision Surfaces with Bicubic Patches“, 2008):
// Die Flächen schließen lückenlos aneinander und gehen überall glatt ineinander über, außer an den wenigen
// Punkten, an denen nicht genau vier Vierecke zusammentreffen – dort bleibt ein Knick von wenigen Grad. Damit er
// klein ist, wird der Käfig vor dem Umrechnen intern verfeinert (smoothed). Der Geometriekern näht die Flächen zu
// einem Volumenkörper (PCKShape.solid(bezierPatches:)); das Ergebnis ist ein gewöhnlicher Körper aus exakten
// Flächen. Der Rechenweg ist mit einem Python-Nachbau geprüft (lückenlos, Normalen außen, Knick ≤ 3° nach einer
// Verfeinerung).

/// Grundformen, aus denen eine Freiform beginnt
enum FormPrimitive: String, CaseIterable, Identifiable {
    case sphere = "Kugel"
    case almond = "Mandel"
    case disc = "Scheibe"
    case box = "Quader"
    case cylinder = "Zylinder"
    case ring = "Ring"

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .sphere: return "circle"
        case .almond: return "oval"
        case .disc: return "circle.dashed"
        case .box: return "cube"
        case .cylinder: return "cylinder"
        case .ring: return "circle.circle"
        }
    }

    /// Name für die KI (form_add)
    var key: String {
        switch self {
        case .sphere: return "sphere"
        case .almond: return "almond"
        case .disc: return "disc"
        case .box: return "box"
        case .cylinder: return "cylinder"
        case .ring: return "ring"
        }
    }
}

/// Käfig einer Freiform: Punkte und Vierecke (je vier Punktnummern, von außen gesehen gegen den Uhrzeigersinn)
struct FormCage: Codable, Hashable {
    var points: [SIMD3<Double>]
    var faces: [[Int]]
    /// Volumen des Körpers, der zuletzt aus diesem Käfig entstand – weicht der Körper davon ab, wurde er seither
    /// anders bearbeitet (Bohrung, Rundung …)
    var volume: Double?
    /// Zahl der Flächen dieses Körpers (zweite Prüfung, schnell)
    var faceCount: Int?

    init(points: [SIMD3<Double>], faces: [[Int]]) {
        self.points = points
        self.faces = faces
    }

    // MARK: Aufbau

    static func edgeKey(_ a: Int, _ b: Int) -> UInt64 {
        let low = UInt64(min(a, b)), high = UInt64(max(a, b))
        return low << 32 | high
    }

    static func edgeEnds(_ key: UInt64) -> (Int, Int) {
        (Int(key >> 32), Int(key & 0xFFFF_FFFF))
    }

    struct Topology {
        /// Zahl der Vierecke je Punkt
        var valence: [Int]
        /// Vierecke je Kante
        var edgeFaces: [UInt64: [Int]]
        /// Geschlossen und brauchbar: jede Kante an genau zwei Vierecken, jedes Viereck mit vier verschiedenen Punkten
        var isClosed: Bool
    }

    func topology() -> Topology {
        var valence = [Int](repeating: 0, count: points.count)
        var edgeFaces: [UInt64: [Int]] = [:]
        var valid = !faces.isEmpty
        for (index, face) in faces.enumerated() {
            guard face.count == 4, Set(face).count == 4, face.allSatisfy({ points.indices.contains($0) }) else {
                valid = false
                continue
            }
            for k in 0..<4 {
                let a = face[k], b = face[(k + 1) % 4]
                valence[a] += 1
                edgeFaces[Self.edgeKey(a, b), default: []].append(index)
            }
        }
        if valid {
            for list in edgeFaces.values where list.count != 2 {
                valid = false
                break
            }
        }
        if valid {
            for count in valence where count > 0 && count < 3 {
                valid = false
                break
            }
        }
        return Topology(valence: valence, edgeFaces: edgeFaces, isClosed: valid)
    }

    /// Alle Kanten (sortiert, damit die Reihenfolge stabil ist)
    var edgeKeys: [UInt64] {
        var keys = Set<UInt64>()
        for face in faces where face.count == 4 {
            for k in 0..<4 { keys.insert(Self.edgeKey(face[k], face[(k + 1) % 4])) }
        }
        return keys.sorted()
    }

    func faceCenter(_ index: Int) -> SIMD3<Double> {
        let face = faces[index]
        var sum = SIMD3<Double>(repeating: 0)
        for point in face { sum += points[point] }
        return sum / Double(max(face.count, 1))
    }

    /// Nach außen zeigende Normale eines Vierecks (nicht normiert: Länge ≈ doppelte Fläche)
    func faceNormal(_ index: Int) -> SIMD3<Double> {
        let face = faces[index]
        guard face.count == 4 else { return SIMD3<Double>(0, 0, 1) }
        let diagonalA: SIMD3<Double> = points[face[2]] - points[face[0]]
        let diagonalB: SIMD3<Double> = points[face[3]] - points[face[1]]
        return simd_cross(diagonalA, diagonalB)
    }

    /// Mittlere Kantenlänge (Maß für Schrittweiten)
    var averageEdge: Double {
        let keys = edgeKeys
        guard !keys.isEmpty else { return 1 }
        var sum = 0.0
        for key in keys {
            let ends = Self.edgeEnds(key)
            sum += simd_distance(points[ends.0], points[ends.1])
        }
        return sum / Double(keys.count)
    }

    /// Hüllquader der Käfigpunkte
    var bounds: (min: SIMD3<Double>, max: SIMD3<Double>) {
        guard var low = points.first else { return (SIMD3<Double>(repeating: 0), SIMD3<Double>(repeating: 0)) }
        var high = low
        for p in points {
            low = simd_min(low, p)
            high = simd_max(high, p)
        }
        return (low, high)
    }

    // MARK: Glatte Flächen

    /// Bikubische Bézierflächen, eine je Viereck: 16 Kontrollpunkte, Index u + 4·v (u entlang der ersten Kante des
    /// Vierecks, v entlang der letzten). nil, wenn der Käfig nicht geschlossen ist.
    func patches() -> [[SIMD3<Double>]]? {
        let topo = topology()
        guard topo.isClosed else { return nil }
        let count = points.count
        let zero = SIMD3<Double>(repeating: 0)
        // Je Punkt: Summe der Kantennachbarn und der Flächendiagonalen
        var edgeSum = [SIMD3<Double>](repeating: zero, count: count)
        var diagonalSum = [SIMD3<Double>](repeating: zero, count: count)
        for face in faces {
            for k in 0..<4 {
                let a = face[k], b = face[(k + 1) % 4], c = face[(k + 2) % 4], d = face[(k + 3) % 4]
                // jede Kante gehört zu zwei Vierecken: je halb zählen
                let neighbors: SIMD3<Double> = points[b] + points[d]
                edgeSum[a] += neighbors * 0.5
                diagonalSum[a] += points[c]
            }
        }
        // Eckpunkte der Flächen: Grenzlage der Käfigpunkte
        var corner = [SIMD3<Double>](repeating: zero, count: count)
        for v in 0..<count {
            let n = Double(topo.valence[v])
            guard n > 0 else { continue }
            var weighted: SIMD3<Double> = points[v] * (n * n)
            weighted += edgeSum[v] * 4.0
            weighted += diagonalSum[v]
            corner[v] = weighted / (n * (n + 5))
        }
        /// Im Viereck: der Nachbar von a, der nicht b ist, und der Punkt schräg gegenüber von a
        func others(_ face: [Int], _ a: Int, _ b: Int) -> (side: Int, diagonal: Int)? {
            guard let k = face.firstIndex(of: a) else { return nil }
            let next = face[(k + 1) % 4], previous = face[(k + 3) % 4], diagonal = face[(k + 2) % 4]
            return (next == b ? previous : next, diagonal)
        }
        /// Kontrollpunkt auf der Kante a–b, auf der Seite von a
        func edgePoint(_ faceIndex: Int, _ a: Int, _ b: Int) -> SIMD3<Double>? {
            guard let pair = topo.edgeFaces[Self.edgeKey(a, b)], pair.count == 2,
                  let own = others(faces[faceIndex], a, b) else { return nil }
            let otherFace = pair[0] == faceIndex ? pair[1] : pair[0]
            guard let other = others(faces[otherFace], a, b) else { return nil }
            let n = Double(topo.valence[a])
            let sides: SIMD3<Double> = points[own.side] + points[other.side]
            let diagonals: SIMD3<Double> = points[own.diagonal] + points[other.diagonal]
            var weighted: SIMD3<Double> = points[a] * (2 * n)
            weighted += points[b] * 4.0
            weighted += sides * 2.0
            weighted += diagonals
            return weighted / (2 * n + 10)
        }
        /// Innerer Kontrollpunkt bei der Ecke k des Vierecks
        func innerPoint(_ face: [Int], _ k: Int) -> SIMD3<Double> {
            let a = face[k], b = face[(k + 1) % 4], c = face[(k + 2) % 4], d = face[(k + 3) % 4]
            let n = Double(topo.valence[a])
            var weighted: SIMD3<Double> = points[a] * n
            weighted += points[b] * 2.0
            weighted += points[d] * 2.0
            weighted += points[c]
            return weighted / (n + 5)
        }
        var result: [[SIMD3<Double>]] = []
        result.reserveCapacity(faces.count)
        for (index, face) in faces.enumerated() {
            let a = face[0], b = face[1], c = face[2], d = face[3]
            guard let ab = edgePoint(index, a, b), let ba = edgePoint(index, b, a),
                  let bc = edgePoint(index, b, c), let cb = edgePoint(index, c, b),
                  let cd = edgePoint(index, c, d), let dc = edgePoint(index, d, c),
                  let da = edgePoint(index, d, a), let ad = edgePoint(index, a, d) else { return nil }
            var grid = [SIMD3<Double>](repeating: zero, count: 16)
            // Zeile v = 0: Kante a → b
            grid[0] = corner[a]
            grid[1] = ab
            grid[2] = ba
            grid[3] = corner[b]
            // Zeile v = 1
            grid[4] = ad
            grid[5] = innerPoint(face, 0)
            grid[6] = innerPoint(face, 1)
            grid[7] = bc
            // Zeile v = 2
            grid[8] = da
            grid[9] = innerPoint(face, 3)
            grid[10] = innerPoint(face, 2)
            grid[11] = cb
            // Zeile v = 3: Kante d → c
            grid[12] = corner[d]
            grid[13] = dc
            grid[14] = cd
            grid[15] = corner[c]
            result.append(grid)
        }
        return result
    }

    private static func bernstein(_ t: Double) -> [Double] {
        let s = 1 - t
        return [s * s * s, 3 * t * s * s, 3 * t * t * s, t * t * t]
    }

    private static func bernsteinDerivative(_ t: Double) -> [Double] {
        let s = 1 - t
        return [-3 * s * s, 3 * s * s - 6 * t * s, 6 * t * s - 3 * t * t, 3 * t * t]
    }

    /// Punkt und (nicht normierte) Außennormale einer Fläche bei (u, v)
    static func evaluate(_ grid: [SIMD3<Double>], _ u: Double, _ v: Double) -> (point: SIMD3<Double>, normal: SIMD3<Double>) {
        let bu = bernstein(u), bv = bernstein(v)
        let du = bernsteinDerivative(u), dv = bernsteinDerivative(v)
        var point = SIMD3<Double>(repeating: 0)
        var alongU = SIMD3<Double>(repeating: 0)
        var alongV = SIMD3<Double>(repeating: 0)
        for j in 0..<4 {
            for i in 0..<4 {
                let p = grid[i + 4 * j]
                point += p * (bu[i] * bv[j])
                alongU += p * (du[i] * bv[j])
                alongV += p * (bu[i] * dv[j])
            }
        }
        return (point, simd_cross(alongU, alongV))
    }

    /// Dreiecke der glatten Fläche für die Vorschau beim Formen: divisions Teilungen je Fläche und Richtung
    static func tessellate(_ patches: [[SIMD3<Double>]], divisions: Int)
        -> (positions: [SIMD3<Float>], normals: [SIMD3<Float>], indices: [UInt32]) {
        let steps = max(divisions, 1)
        var basis: [[Double]] = []
        var slope: [[Double]] = []
        for k in 0...steps {
            let t = Double(k) / Double(steps)
            basis.append(bernstein(t))
            slope.append(bernsteinDerivative(t))
        }
        let perPatch = (steps + 1) * (steps + 1)
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(patches.count * perPatch)
        normals.reserveCapacity(patches.count * perPatch)
        indices.reserveCapacity(patches.count * steps * steps * 6)
        let row = UInt32(steps + 1)
        for grid in patches where grid.count == 16 {
            let start = UInt32(positions.count)
            for j in 0...steps {
                for i in 0...steps {
                    var point = SIMD3<Double>(repeating: 0)
                    var alongU = SIMD3<Double>(repeating: 0)
                    var alongV = SIMD3<Double>(repeating: 0)
                    for b in 0..<4 {
                        let weightV: Double = basis[j][b]
                        let slopeV: Double = slope[j][b]
                        for a in 0..<4 {
                            let p = grid[a + 4 * b]
                            let weightU: Double = basis[i][a]
                            let slopeU: Double = slope[i][a]
                            point += p * (weightU * weightV)
                            alongU += p * (slopeU * weightV)
                            alongV += p * (weightU * slopeV)
                        }
                    }
                    let cross = simd_cross(alongU, alongV)
                    let length = simd_length(cross)
                    let normal: SIMD3<Double> = length > 1e-12 ? cross / length : SIMD3<Double>(0, 0, 1)
                    positions.append(SIMD3<Float>(point))
                    normals.append(SIMD3<Float>(normal))
                }
            }
            for j in 0..<UInt32(steps) {
                for i in 0..<UInt32(steps) {
                    let a: UInt32 = start + j * row + i
                    let b: UInt32 = a + 1
                    let c: UInt32 = a + row + 1
                    let d: UInt32 = a + row
                    indices.append(a)
                    indices.append(b)
                    indices.append(c)
                    indices.append(a)
                    indices.append(c)
                    indices.append(d)
                }
            }
        }
        return (positions, normals, indices)
    }

    /// Käfig für das Umrechnen in Flächen: bei wenigen Vierecken intern verfeinert, damit die Knicke an den
    /// besonderen Punkten klein bleiben (die Form der glatten Fläche ändert sich dadurch nicht)
    func smoothed() -> FormCage {
        var result = self
        if faces.count <= 64 {
            result = result.refined().refined()
        } else if faces.count <= 260 {
            result = result.refined()
        }
        return result
    }

    /// Kontrollpunkte aller Flächen für den Kernel: Float64, je Fläche 16 Punkte × (x, y, z)
    func patchData() -> Data? {
        guard let all = smoothed().patches(), !all.isEmpty else { return nil }
        var numbers: [Double] = []
        numbers.reserveCapacity(all.count * 48)
        for grid in all {
            for p in grid {
                numbers.append(p.x)
                numbers.append(p.y)
                numbers.append(p.z)
            }
        }
        return numbers.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// Hüllquader der glatten Fläche (aus Stützpunkten der Flächen)
    func surfaceBounds() -> (min: SIMD3<Double>, max: SIMD3<Double>)? {
        guard let all = patches(), !all.isEmpty else { return nil }
        var low = SIMD3<Double>(repeating: .infinity)
        var high = SIMD3<Double>(repeating: -.infinity)
        for grid in all {
            for t in [0.0, 0.5, 1.0] {
                for s in [0.0, 0.5, 1.0] {
                    let p = Self.evaluate(grid, s, t).point
                    low = simd_min(low, p)
                    high = simd_max(high, p)
                }
            }
        }
        return (low, high)
    }

    // MARK: Verfeinern (Catmull-Clark)

    /// Jedes Viereck in vier teilen; die glatte Fläche bleibt dieselbe, der Käfig bekommt mehr Punkte zum Ziehen
    func refined() -> FormCage {
        let topo = topology()
        guard topo.isClosed else { return self }
        let count = points.count
        let zero = SIMD3<Double>(repeating: 0)
        var facePoints: [SIMD3<Double>] = []
        facePoints.reserveCapacity(faces.count)
        for index in faces.indices { facePoints.append(faceCenter(index)) }
        var newPoints = points
        let faceStart = newPoints.count
        newPoints += facePoints
        var edgeIndex: [UInt64: Int] = [:]
        for key in topo.edgeFaces.keys.sorted() {
            guard let pair = topo.edgeFaces[key], pair.count == 2 else { continue }
            let ends = Self.edgeEnds(key)
            var sum: SIMD3<Double> = points[ends.0] + points[ends.1]
            sum += facePoints[pair[0]]
            sum += facePoints[pair[1]]
            edgeIndex[key] = newPoints.count
            newPoints.append(sum / 4)
        }
        var faceSum = [SIMD3<Double>](repeating: zero, count: count)
        var middleSum = [SIMD3<Double>](repeating: zero, count: count)
        for (index, face) in faces.enumerated() {
            for point in face { faceSum[point] += facePoints[index] }
        }
        for key in topo.edgeFaces.keys {
            let ends = Self.edgeEnds(key)
            let middle: SIMD3<Double> = (points[ends.0] + points[ends.1]) / 2
            middleSum[ends.0] += middle
            middleSum[ends.1] += middle
        }
        for v in 0..<count {
            let n = Double(topo.valence[v])
            guard n > 0 else { continue }
            var average: SIMD3<Double> = faceSum[v] / n
            average += middleSum[v] * (2 / n)
            average += points[v] * (n - 3)
            newPoints[v] = average / n
        }
        var newFaces: [[Int]] = []
        newFaces.reserveCapacity(faces.count * 4)
        for (index, face) in faces.enumerated() {
            let a = face[0], b = face[1], c = face[2], d = face[3]
            guard let ab = edgeIndex[Self.edgeKey(a, b)], let bc = edgeIndex[Self.edgeKey(b, c)],
                  let cd = edgeIndex[Self.edgeKey(c, d)], let da = edgeIndex[Self.edgeKey(d, a)] else { return self }
            let middle = faceStart + index
            newFaces.append([a, ab, middle, da])
            newFaces.append([b, bc, middle, ab])
            newFaces.append([c, cd, middle, bc])
            newFaces.append([d, da, middle, cd])
        }
        return FormCage(points: newPoints, faces: newFaces)
    }

    // MARK: Vergröbern

    /// Build 181: Käfig vergröbern – die Umkehrung von refined(): je vier Vierecke werden wieder eines. Geht nur, wenn
    /// der Käfig den Aufbau eines verfeinerten Käfigs hat (Eckpunkte, Kantenpunkte, Flächenmitten). Die Punkte werden
    /// so gelegt, dass erneutes Verfeinern die bisherigen Lagen der Eckpunkte wieder trifft; was nur an den
    /// wegfallenden Punkten hing, geht verloren. nil = geht nicht. (Mit einem Python-Nachbau geprüft: Verfeinern und
    /// Vergröbern liefert den Ausgangskäfig auf 1e-6 genau, auch bei verformten Käfigen bleibt es stabil.)
    func coarsened() -> FormCage? {
        let topo = topology()
        guard topo.isClosed, faces.count % 4 == 0, faces.count >= 24 else { return nil }
        let count = points.count
        var neighbors = [[Int]](repeating: [], count: count)
        var diagonals = [[Int]](repeating: [], count: count)
        for face in faces {
            for k in 0..<4 {
                let a = face[k], b = face[(k + 1) % 4]
                neighbors[a].append(b)
                neighbors[b].append(a)
            }
            diagonals[face[0]].append(face[2])
            diagonals[face[2]].append(face[0])
            diagonals[face[1]].append(face[3])
            diagonals[face[3]].append(face[1])
        }
        var used = [Bool](repeating: false, count: count)
        for index in 0..<count where topo.valence[index] > 0 { used[index] = true }
        // Entlang der Kanten wechseln sich Kantenpunkte mit Eckpunkten/Flächenmitten ab
        guard let color = Self.twoColoring(neighbors, members: used) else { return nil }
        var best: (corners: [Int], faces: [[Int]])?
        var bestScore = Int.max
        for edgeClass in 0..<2 {
            // Kantenpunkte hängen immer an genau vier Vierecken
            var fits = true
            var other = [Bool](repeating: false, count: count)
            var otherCount = 0
            for index in 0..<count where used[index] {
                if color[index] == edgeClass {
                    if topo.valence[index] != 4 { fits = false }
                } else {
                    other[index] = true
                    otherCount += 1
                }
            }
            guard fits, otherCount > 0 else { continue }
            // Über die Diagonalen der Vierecke wechseln sich Eckpunkte und Flächenmitten ab
            guard let kind = Self.twoColoring(diagonals, members: other) else { continue }
            for centerClass in 0..<2 {
                var isCenter = [Bool](repeating: false, count: count)
                var isCorner = [Bool](repeating: false, count: count)
                var valid = true
                for index in 0..<count where other[index] {
                    if kind[index] == centerClass {
                        isCenter[index] = true
                        if topo.valence[index] != 4 { valid = false }
                    } else {
                        isCorner[index] = true
                    }
                }
                guard valid, let found = coarseFaces(isCenter: isCenter, isCorner: isCorner) else { continue }
                let trial = FormCage(points: found.corners.map { points[$0] }, faces: found.faces)
                guard trial.topology().isClosed else { continue }
                // Beim Verfeinern behalten die Eckpunkte die kleinsten Nummern: diese Zuordnung bevorzugen
                var score = 0
                for index in found.corners { score += index }
                if score < bestScore {
                    bestScore = score
                    best = found
                }
            }
        }
        guard let chosen = best else { return nil }
        // Lagen anpassen: so lange nachführen, bis das Verfeinern die bisherigen Eckpunkte trifft
        let targets: [SIMD3<Double>] = chosen.corners.map { points[$0] }
        var guess = FormCage(points: targets, faces: chosen.faces)
        let box = guess.bounds
        let size = max(simd_distance(box.min, box.max), 1e-9)
        for _ in 0..<80 {
            let fine = guess.refined()
            guard fine.points.count >= targets.count, fine.faces.count == faces.count else { return nil }
            var worst = 0.0
            for index in targets.indices {
                let miss: SIMD3<Double> = targets[index] - fine.points[index]
                guess.points[index] += miss
                worst = max(worst, simd_length(miss))
            }
            if worst < size * 1e-6 { break }
        }
        for p in guess.points where !(p.x.isFinite && p.y.isFinite && p.z.isFinite) { return nil }
        return guess
    }

    /// Punkte in zwei Gruppen teilen, sodass verbundene Punkte nie in derselben liegen. nil = geht nicht bzw. die
    /// Punkte hängen nicht alle zusammen. Ergebnis je Punkt 0 oder 1 (−1 = gehört nicht dazu).
    private static func twoColoring(_ adjacency: [[Int]], members: [Bool]) -> [Int]? {
        var color = [Int](repeating: -1, count: members.count)
        guard let start = members.firstIndex(of: true) else { return nil }
        color[start] = 0
        var queue: [Int] = [start]
        while let current = queue.popLast() {
            for next in adjacency[current] where members[next] {
                if color[next] < 0 {
                    color[next] = 1 - color[current]
                    queue.append(next)
                } else if color[next] == color[current] {
                    return nil
                }
            }
        }
        for index in members.indices where members[index] && color[index] < 0 { return nil }
        return color
    }

    /// Grobe Vierecke aus den Flächenmitten: um jede Mitte liegen vier feine Vierecke, deren Eckpunkte das grobe
    /// Viereck bilden (Umlaufsinn bleibt erhalten). corners = Nummern der Eckpunkte im feinen Käfig.
    private func coarseFaces(isCenter: [Bool], isCorner: [Bool]) -> (corners: [Int], faces: [[Int]])? {
        var step: [UInt64: (corner: Int, next: Int)] = [:]
        var starts: [Int: Int] = [:]
        for face in faces {
            var at = -1
            var centers = 0
            for k in 0..<4 where isCenter[face[k]] {
                at = k
                centers += 1
            }
            guard centers == 1 else { return nil }
            let center = face[at], first = face[(at + 1) % 4], corner = face[(at + 2) % 4], last = face[(at + 3) % 4]
            guard isCorner[corner] else { return nil }
            let key = UInt64(center) << 32 | UInt64(first)
            guard step[key] == nil else { return nil }
            step[key] = (corner, last)
            if starts[center] == nil { starts[center] = first }
        }
        var number: [Int: Int] = [:]
        var corners: [Int] = []
        for index in points.indices where isCorner[index] {
            number[index] = corners.count
            corners.append(index)
        }
        var result: [[Int]] = []
        for center in starts.keys.sorted() {
            guard let begin = starts[center] else { return nil }
            var edge = begin
            var ring: [Int] = []
            for _ in 0..<4 {
                guard let onward = step[UInt64(center) << 32 | UInt64(edge)], let mapped = number[onward.corner] else {
                    return nil
                }
                ring.append(mapped)
                edge = onward.next
            }
            guard edge == begin else { return nil }
            result.append(ring)
        }
        guard result.count * 4 == faces.count else { return nil }
        return (corners, result)
    }

    // MARK: Schleifen

    /// Kantenzug durch eine Kante: läuft an jedem Punkt mit vier Vierecken geradeaus weiter
    func edgeLoop(through key: UInt64) -> Set<UInt64> {
        var result: Set<UInt64> = [key]
        let topo = topology()
        guard topo.isClosed, topo.edgeFaces[key] != nil else { return result }
        var around = [[Int]](repeating: [], count: points.count)
        for edge in topo.edgeFaces.keys {
            let ends = Self.edgeEnds(edge)
            around[ends.0].append(ends.1)
            around[ends.1].append(ends.0)
        }
        let ends = Self.edgeEnds(key)
        let directions: [(Int, Int)] = [(ends.0, ends.1), (ends.1, ends.0)]
        for direction in directions {
            var previous = direction.0
            var current = direction.1
            var steps = 0
            while steps < topo.edgeFaces.count {
                steps += 1
                guard topo.valence[current] == 4, let pair = topo.edgeFaces[Self.edgeKey(previous, current)] else { break }
                // Geradeaus = die Kante, die mit der bisherigen kein Viereck teilt
                var corners = Set<Int>()
                for index in pair {
                    for point in faces[index] { corners.insert(point) }
                }
                var onward: Int?
                for candidate in around[current] where !corners.contains(candidate) { onward = candidate }
                guard let next = onward else { break }
                let nextKey = Self.edgeKey(current, next)
                if result.contains(nextKey) { break }
                result.insert(nextKey)
                previous = current
                current = next
            }
        }
        return result
    }

    /// Ring von Vierecken durch zwei benachbarte Vierecke. nil = die beiden teilen keine Kante.
    func faceLoop(through first: Int, _ second: Int) -> Set<Int>? {
        guard faces.indices.contains(first), faces.indices.contains(second), first != second else { return nil }
        let topo = topology()
        guard topo.isClosed else { return nil }
        let shared: [Int] = faces[first].filter { faces[second].contains($0) }
        guard shared.count == 2, topo.edgeFaces[Self.edgeKey(shared[0], shared[1])] != nil else { return nil }
        var result: Set<Int> = [first, second]
        for start in [second, first] {
            var face = start
            var entry = shared
            var steps = 0
            while steps < faces.count {
                steps += 1
                // Weiter über die Kante gegenüber der, über die es hereinging
                let opposite: [Int] = faces[face].filter { !entry.contains($0) }
                guard opposite.count == 2, let pair = topo.edgeFaces[Self.edgeKey(opposite[0], opposite[1])],
                      pair.count == 2 else { break }
                let next = pair[0] == face ? pair[1] : pair[0]
                if result.contains(next) { break }
                result.insert(next)
                face = next
                entry = opposite
            }
        }
        return result
    }

    // MARK: Bearbeiten

    /// Gewählte Vierecke herausziehen (bzw. eindrücken, distance < 0): ringsum entstehen neue Vierecke.
    /// Die gewählten Vierecke behalten ihre Nummern. false, wenn es nicht geht.
    @discardableResult
    mutating func extrude(_ chosen: Set<Int>, distance: Double) -> Bool {
        let topo = topology()
        let selected = chosen.filter { faces.indices.contains($0) }
        guard topo.isClosed, !selected.isEmpty, selected.count < faces.count, abs(distance) > 1e-9 else { return false }
        // Randkanten der Auswahl, gerichtet wie im gewählten Viereck
        var boundary: [(Int, Int)] = []
        var direction = SIMD3<Double>(repeating: 0)
        for index in selected.sorted() {
            let face = faces[index]
            direction += faceNormal(index)
            for k in 0..<4 {
                let a = face[k], b = face[(k + 1) % 4]
                guard let pair = topo.edgeFaces[Self.edgeKey(a, b)], pair.count == 2 else { return false }
                let other = pair[0] == index ? pair[1] : pair[0]
                if !selected.contains(other) { boundary.append((a, b)) }
            }
        }
        guard simd_length(direction) > 1e-12, !boundary.isEmpty else { return false }
        let offset: SIMD3<Double> = simd_normalize(direction) * distance
        var rim = Set<Int>()
        for edge in boundary {
            rim.insert(edge.0)
            rim.insert(edge.1)
        }
        var twin: [Int: Int] = [:]
        for point in rim.sorted() {
            twin[point] = points.count
            points.append(points[point] + offset)
        }
        var inner = Set<Int>()
        for index in selected {
            for point in faces[index] where !rim.contains(point) { inner.insert(point) }
        }
        for point in inner { points[point] += offset }
        for index in selected {
            faces[index] = faces[index].map { twin[$0] ?? $0 }
        }
        for edge in boundary {
            guard let a2 = twin[edge.0], let b2 = twin[edge.1] else { continue }
            faces.append([edge.0, edge.1, b2, a2])
        }
        return true
    }

    /// Build 183: Kantenschleife einfügen. Alle Kanten des Rings quer durch die Kante key werden in der Mitte
    /// geteilt, jedes Viereck des Rings wird zu zweien (mit einem Python-Nachbau geprüft: der Käfig bleibt
    /// geschlossen und einheitlich orientiert). Liefert die Kanten der neuen Schleife; nil = geht hier nicht.
    mutating func insertLoop(across key: UInt64) -> Set<UInt64>? {
        let topo = topology()
        guard topo.isClosed, let first = topo.edgeFaces[key]?.first else { return nil }
        var ring: [(face: Int, a: Int, b: Int, c: Int, d: Int)] = []
        var seen = Set<Int>()
        var current = key
        var face = first
        var closed = false
        for _ in 0...faces.count {
            // Läuft der Ring zweimal durch dasselbe Viereck, lässt er sich so nicht teilen
            guard !seen.contains(face) else { return nil }
            seen.insert(face)
            let corners = faces[face]
            var at = -1
            for k in 0..<4 where Self.edgeKey(corners[k], corners[(k + 1) % 4]) == current { at = k }
            guard at >= 0 else { return nil }
            let a = corners[at], b = corners[(at + 1) % 4], c = corners[(at + 2) % 4], d = corners[(at + 3) % 4]
            ring.append((face, a, b, c, d))
            current = Self.edgeKey(d, c)
            guard let pair = topo.edgeFaces[current], pair.count == 2 else { return nil }
            face = pair[0] == face ? pair[1] : pair[0]
            if current == key {
                closed = true
                break
            }
        }
        guard closed else { return nil }
        var newPoints = points
        var middle: [UInt64: Int] = [:]
        func split(_ a: Int, _ b: Int) -> Int {
            let edge = Self.edgeKey(a, b)
            if let found = middle[edge] { return found }
            let sum: SIMD3<Double> = newPoints[a] + newPoints[b]
            middle[edge] = newPoints.count
            newPoints.append(sum / 2)
            return newPoints.count - 1
        }
        var newFaces = faces
        var loop = Set<UInt64>()
        for part in ring {
            let front = split(part.a, part.b)
            let back = split(part.d, part.c)
            newFaces[part.face] = [part.a, front, back, part.d]
            newFaces.append([front, part.b, part.c, back])
            loop.insert(Self.edgeKey(front, back))
        }
        points = newPoints
        faces = newFaces
        return loop
    }

    /// Build 183: Vierecke einrücken. In jedem gewählten Viereck entsteht ein kleineres (factor < 1), ringsum vier
    /// neue. Die gewählten Vierecke behalten ihre Nummern (sie sind danach die kleinen).
    @discardableResult
    mutating func inset(_ chosen: Set<Int>, factor: Double) -> Bool {
        let selected = chosen.filter { faces.indices.contains($0) && faces[$0].count == 4 }
        guard !selected.isEmpty, factor > 0.05, factor < 0.95 else { return false }
        for index in selected.sorted() {
            let corners = faces[index]
            let center = faceCenter(index)
            var fresh: [Int] = []
            for point in corners {
                let arm: SIMD3<Double> = points[point] - center
                fresh.append(points.count)
                points.append(center + arm * factor)
            }
            for k in 0..<4 {
                faces.append([corners[k], corners[(k + 1) % 4], fresh[(k + 1) % 4], fresh[k]])
            }
            faces[index] = fresh
        }
        return true
    }

    /// Spiegelpartner eines Punkts an der Ebene quer zu axis durch center (nil = keiner, der Punkt selbst = auf der Ebene)
    func mirrorTwin(of index: Int, axis: Int, center: SIMD3<Double>, tolerance: Double) -> Int? {
        var target = points[index]
        target[axis] = 2 * center[axis] - target[axis]
        var best: Int?
        var bestDistance = tolerance
        for (other, p) in points.enumerated() {
            let distance = simd_distance(p, target)
            if distance < bestDistance {
                bestDistance = distance
                best = other
            }
        }
        return best
    }

    /// Bereich weich verschieben (Werkzeug der KI): alle Käfigpunkte im Radius um point wandern um offset,
    /// zum Rand hin auslaufend. Liefert die Zahl der bewegten Punkte.
    @discardableResult
    mutating func pull(at point: SIMD3<Double>, offset: SIMD3<Double>, radius: Double) -> Int {
        guard radius > 0 else { return 0 }
        var moved = 0
        for index in points.indices {
            let distance = simd_distance(points[index], point)
            guard distance < radius else { continue }
            let x: Double = 1 - (distance * distance) / (radius * radius)
            points[index] += offset * (x * x)
            moved += 1
        }
        return moved
    }

    // MARK: Grundformen

    /// Quader-Käfig mit Unterteilungen, Punkte zunächst im Würfel −1…1; shape legt sie um (Kugel, Zylinder …)
    static func grid(_ nx: Int, _ ny: Int, _ nz: Int, shape: (SIMD3<Double>) -> SIMD3<Double> = { $0 }) -> FormCage {
        var ids: [SIMD3<Int>: Int] = [:]
        var raw: [SIMD3<Double>] = []
        func id(_ i: Int, _ j: Int, _ k: Int) -> Int {
            let key = SIMD3<Int>(i, j, k)
            if let found = ids[key] { return found }
            let x: Double = 2 * Double(i) / Double(nx) - 1
            let y: Double = 2 * Double(j) / Double(ny) - 1
            let z: Double = 2 * Double(k) / Double(nz) - 1
            ids[key] = raw.count
            raw.append(SIMD3<Double>(x, y, z))
            return raw.count - 1
        }
        var faces: [[Int]] = []
        func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
            var center: SIMD3<Double> = raw[a] + raw[b]
            center += raw[c]
            center += raw[d]
            let sideB: SIMD3<Double> = raw[b] - raw[a]
            let sideD: SIMD3<Double> = raw[d] - raw[a]
            let normal = simd_cross(sideB, sideD)
            // Außen = weg von der Würfelmitte
            faces.append(simd_dot(normal, center) > 0 ? [a, b, c, d] : [a, d, c, b])
        }
        for i in [0, nx] {
            for j in 0..<ny {
                for k in 0..<nz { quad(id(i, j, k), id(i, j + 1, k), id(i, j + 1, k + 1), id(i, j, k + 1)) }
            }
        }
        for j in [0, ny] {
            for i in 0..<nx {
                for k in 0..<nz { quad(id(i, j, k), id(i + 1, j, k), id(i + 1, j, k + 1), id(i, j, k + 1)) }
            }
        }
        for k in [0, nz] {
            for i in 0..<nx {
                for j in 0..<ny { quad(id(i, j, k), id(i + 1, j, k), id(i + 1, j + 1, k), id(i, j + 1, k)) }
            }
        }
        return FormCage(points: raw.map(shape), faces: faces)
    }

    static func torus(around: Int, across: Int, major: Double, minor: Double) -> FormCage {
        var points: [SIMD3<Double>] = []
        var faces: [[Int]] = []
        for i in 0..<around {
            let a = 2 * Double.pi * Double(i) / Double(around)
            for j in 0..<across {
                let b = 2 * Double.pi * Double(j) / Double(across)
                let ring: Double = major + minor * cos(b)
                points.append(SIMD3<Double>(ring * cos(a), ring * sin(a), minor * sin(b)))
            }
        }
        for i in 0..<around {
            for j in 0..<across {
                let a = i * across + j
                let b = ((i + 1) % around) * across + j
                let c = ((i + 1) % around) * across + (j + 1) % across
                let d = i * across + (j + 1) % across
                faces.append([a, b, c, d])
            }
        }
        return FormCage(points: points, faces: faces)
    }

    /// Grundform, deren glatte Fläche in ihrer größten Ausdehnung size misst, Mitte im Ursprung
    static func primitive(_ kind: FormPrimitive, size: Double) -> FormCage {
        /// Quadrat auf Kreis legen (x und y), z bleibt
        func onCircle(_ p: SIMD3<Double>) -> SIMD3<Double> {
            let x: Double = p.x * (1 - p.y * p.y / 2).squareRoot()
            let y: Double = p.y * (1 - p.x * p.x / 2).squareRoot()
            return SIMD3<Double>(x, y, p.z)
        }
        var cage: FormCage
        switch kind {
        case .sphere:
            cage = grid(2, 2, 2) { simd_normalize($0) }
        case .almond:
            cage = grid(2, 2, 2) { simd_normalize($0) * SIMD3<Double>(1, 0.6, 0.38) }
        case .disc:
            cage = grid(4, 4, 1) { onCircle($0) * SIMD3<Double>(1, 1, 0.14) }
        case .box:
            cage = grid(2, 2, 2) { $0 * SIMD3<Double>(1, 0.7, 0.5) }
        case .cylinder:
            cage = grid(2, 2, 3) { onCircle($0) * SIMD3<Double>(0.5, 0.5, 1) }
        case .ring:
            cage = torus(around: 8, across: 4, major: 1, minor: 0.32)
        }
        cage.fit(size: size)
        return cage
    }

    /// Käfig so skalieren und verschieben, dass die glatte Fläche size groß ist und um den Ursprung liegt
    mutating func fit(size: Double) {
        guard size > 0, let box = surfaceBounds() else { return }
        let extent: SIMD3<Double> = box.max - box.min
        let largest = max(extent.x, extent.y, extent.z)
        guard largest > 1e-9 else { return }
        let center: SIMD3<Double> = (box.min + box.max) / 2
        let factor = size / largest
        for index in points.indices {
            points[index] = (points[index] - center) * factor
        }
    }

    mutating func translate(by offset: SIMD3<Double>) {
        for index in points.indices { points[index] += offset }
    }

    /// Starre Bewegung (Verschieben, Drehen) des Körpers: der Käfig wandert mit
    mutating func move(by motion: simd_double4x4) {
        for index in points.indices {
            let p = points[index]
            let moved: SIMD4<Double> = motion * SIMD4<Double>(p.x, p.y, p.z, 1)
            points[index] = SIMD3<Double>(moved.x, moved.y, moved.z)
        }
    }

    /// Vierecke, an denen ein Punkt hängt
    func faces(around chosen: Set<Int>) -> [Int] {
        var result: [Int] = []
        for (index, face) in faces.enumerated() where face.contains(where: { chosen.contains($0) }) {
            result.append(index)
        }
        return result
    }

    /// Viereck, dessen vier Punkte genau diese sind
    func face(with corners: Set<Int>) -> Int? {
        faces.firstIndex(where: { Set($0) == corners })
    }

    /// Viereck, dessen Mitte einem Punkt am nächsten liegt
    func nearestFace(to point: SIMD3<Double>) -> Int? {
        var best: Int?
        var bestDistance = Double.infinity
        for index in faces.indices {
            let distance = simd_distance(faceCenter(index), point)
            if distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return best
    }

    /// Käfigpunkt, der einem Punkt am nächsten liegt
    func nearestPoint(to point: SIMD3<Double>) -> Int? {
        var best: Int?
        var bestDistance = Double.infinity
        for (index, p) in points.enumerated() {
            let distance = simd_distance(p, point)
            if distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return best
    }

    /// Kante, deren Mitte einem Punkt am nächsten liegt
    func nearestEdge(to point: SIMD3<Double>) -> UInt64? {
        var best: UInt64?
        var bestDistance = Double.infinity
        for key in edgeKeys {
            let ends = Self.edgeEnds(key)
            let middle: SIMD3<Double> = (points[ends.0] + points[ends.1]) / 2
            let distance = simd_distance(middle, point)
            if distance < bestDistance {
                bestDistance = distance
                best = key
            }
        }
        return best
    }
}
