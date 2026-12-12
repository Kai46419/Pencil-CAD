import Foundation
import simd

// Build 151 (Kai: „simulierte Belastbarkeitsprüfung … du zeigst mir farblich, wo es rot wird“): Belastungsprüfung.
// Der Körper wird in ein Quadergitter zerlegt (am Hüllquader ausgerichtet, dünne Richtung mindestens zwei Lagen),
// an den gewählten Flächen festgehalten und an der angetippten Stelle mit der Kraft belastet. Gerechnet wird linear
// elastisch (PCKStress.c, gegen die Balkentheorie geprüft: Tests/Stress/stress_test.c). Ergebnis: Vergleichsspannung
// (von Mises) als Farbe auf der Oberfläche, höchste Spannung, Sicherheit gegen die Festigkeit des Materials,
// Durchbiegung. Es ist eine ABSCHÄTZUNG: gedruckte Teile (Schichten, Füllung) und schräge dünne Wände weichen ab.

/// Werkstoffwerte für die Belastungsprüfung (typische Datenblattwerte, Vollmaterial).
struct StressMaterial: Identifiable, Hashable {
    let id: String
    let name: String
    /// Elastizitätsmodul in MPa
    let modulus: Double
    /// Festigkeit in MPa: Streckgrenze bzw. bei Kunststoffen die Zugfestigkeit; bei TPU Spannung bei 50 % Dehnung
    let strength: Double
    let poisson: Double
    /// Weiches Material: große Verformung, die lineare Rechnung ist nur ein grober Anhalt
    var isSoft = false
    var isPrinted = true

    static let all: [StressMaterial] = [
        StressMaterial(id: "PLA", name: "PLA", modulus: 3300, strength: 50, poisson: 0.36),
        StressMaterial(id: "PETG", name: "PETG", modulus: 2000, strength: 45, poisson: 0.38),
        StressMaterial(id: "ABS", name: "ABS", modulus: 2200, strength: 38, poisson: 0.35),
        StressMaterial(id: "ASA", name: "ASA", modulus: 2000, strength: 40, poisson: 0.35),
        StressMaterial(id: "PA", name: "Nylon (PA12)", modulus: 1700, strength: 45, poisson: 0.39),
        StressMaterial(id: "PC", name: "Polycarbonat (PC)", modulus: 2300, strength: 60, poisson: 0.37),
        StressMaterial(id: "PMMA", name: "Acryl (PMMA)", modulus: 3000, strength: 65, poisson: 0.37, isPrinted: false),
        // TPU: Elastizitätsmodul aus der Shore-A-Härte (Formel nach Gent), Festigkeit = Spannung bei 50 % Dehnung
        StressMaterial(id: "TPU98A", name: "TPU 98A (hart)", modulus: 113, strength: 12, poisson: 0.45, isSoft: true),
        StressMaterial(id: "TPU", name: "TPU 95A", modulus: 44, strength: 9, poisson: 0.45, isSoft: true),
        StressMaterial(id: "TPU85A", name: "TPU 85A (weich)", modulus: 13, strength: 5, poisson: 0.45, isSoft: true),
        StressMaterial(id: "TPU75A", name: "TPU 75A (sehr weich)", modulus: 7, strength: 3, poisson: 0.45, isSoft: true),
        StressMaterial(id: "Aluminium", name: "Aluminium (6061-T6)", modulus: 69000, strength: 240, poisson: 0.33,
                       isPrinted: false),
        StressMaterial(id: "Stahl", name: "Stahl (S235)", modulus: 210_000, strength: 235, poisson: 0.30, isPrinted: false),
        StressMaterial(id: "Edelstahl", name: "Edelstahl (1.4301)", modulus: 200_000, strength: 210, poisson: 0.30,
                       isPrinted: false),
        StressMaterial(id: "Messing", name: "Messing", modulus: 100_000, strength: 200, poisson: 0.34, isPrinted: false),
        StressMaterial(id: "Titan", name: "Titan (Grade 5)", modulus: 114_000, strength: 830, poisson: 0.34,
                       isPrinted: false),
    ]

    static func named(_ id: String?) -> StressMaterial {
        guard let id else { return all[0] }
        let key = id.lowercased()
        return all.first { $0.id.lowercased() == key || $0.name.lowercased() == key }
            ?? all.first { $0.name.lowercased().hasPrefix(key) || key.hasPrefix($0.id.lowercased()) } ?? all[0]
    }
}

/// Eingaben der Belastungsprüfung (alles in Weltkoordinaten, mm und N).
struct StressSetup {
    /// Dreiecke des Körpers, je drei Punkte
    var triangles: [SIMD3<Float>]
    /// Dreiecke der festgehaltenen Flächen, je drei Punkte
    var fixedTriangles: [SIMD3<Float>]
    var loadPoint: SIMD3<Double>
    /// Kraftvektor in N
    var force: SIMD3<Double>
    /// Halber Durchmesser der Druckfläche
    var patchRadius: Double
    var material: StressMaterial
    /// Gewünschte Zellenzahl (Genauigkeit)
    var targetCells: Int
    /// Lagen über die dünnste Richtung mindestens (1 genügt den Elementen für Biegung, 2 ist genauer an Löchern/Stufen)
    var thinLayers = 2
}

struct StressResult {
    /// Höchste Vergleichsspannung in MPa (ohne die Stelle direkt unter der Kraft) und ihr Ort
    var peak: Double
    var peakPoint: SIMD3<Double>
    /// Größte Verschiebung in mm
    var deflection: Double
    var material: StressMaterial
    /// Kraft der Rechnung in N
    var force: Double
    var cells: Int
    var cellSize: SIMD3<Double>
    /// Raumdiagonale des Körpers in mm (zum Einordnen der Durchbiegung)
    var extent: Double
    var iterations: Int
    var seconds: Double
    /// Oberfläche fein unterteilt: je Dreieck drei Punkte und die Spannung dort
    var points: [SIMD3<Float>]
    var values: [Float]

    /// Sicherheit gegen die Festigkeit (> 1 = hält)
    var safety: Double { peak > 1e-12 ? material.strength / peak : .infinity }
    /// Kraft, bei der die Festigkeit erreicht wird (linear hochgerechnet)
    var limitForce: Double { force * safety }
}

struct StressFailure: Error {
    let message: String
}

enum StressCheck {
    static let minimumFill: Float = 0.1

    /// Gitter am Hüllquader: Zellen je Achse so, dass etwa target Zellen entstehen, dünne Achsen mindestens 2 Lagen,
    /// Seitenverhältnis einer Zelle höchstens 5.
    static func makeGrid(min lo: SIMD3<Double>, max hi: SIMD3<Double>, target: Int, thinLayers: Int = 2) -> PCKStressGrid? {
        let layers = max(1, thinLayers)
        let extent = hi - lo
        guard extent.x > 1e-6, extent.y > 1e-6, extent.z > 1e-6, target >= 8 else { return nil }
        var counts = [0, 0, 0]
        var free = [0, 1, 2]
        while true {
            var volume = 1.0, taken = 1.0
            for a in 0..<3 {
                if free.contains(a) { volume *= extent[a] } else { taken *= Double(counts[a]) }
            }
            let h = pow(volume / max(Double(target) / taken, 1), 1 / Double(max(free.count, 1)))
            if let thin = free.first(where: { extent[$0] / h < Double(layers) }) {
                counts[thin] = layers
                free.removeAll { $0 == thin }
                if free.isEmpty { break }
                continue
            }
            for a in free { counts[a] = max(layers, Int((extent[a] / h).rounded())) }
            break
        }
        let smallest = (0..<3).map { extent[$0] / Double(counts[$0]) }.min() ?? 1
        for a in 0..<3 where extent[a] / Double(counts[a]) > 5 * smallest {
            counts[a] = Int((extent[a] / (5 * smallest)).rounded(.up))
        }
        // Obergrenze: höchstens das Vierfache der gewünschten Zellen
        while counts[0] * counts[1] * counts[2] > 4 * target, let widest = (0..<3).max(by: { counts[$0] < counts[$1] }),
              counts[widest] > 2 {
            counts[widest] = max(2, counts[widest] * 9 / 10)
        }
        return PCKStressGrid(nx: Int32(counts[0]), ny: Int32(counts[1]), nz: Int32(counts[2]),
                             ox: lo.x, oy: lo.y, oz: lo.z,
                             hx: extent.x / Double(counts[0]), hy: extent.y / Double(counts[1]),
                             hz: extent.z / Double(counts[2]))
    }

    /// Dreieck so lange an der längsten Kante teilen, bis keine Kante länger als limit ist (höchstens budget Stücke).
    static func subdivide(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, limit: Float, budget: Int,
                          into result: inout [SIMD3<Float>]) {
        var stack: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [(a, b, c)]
        var produced = 0
        while let (p, q, r) = stack.popLast() {
            let pq = simd_distance(p, q), qr = simd_distance(q, r), rp = simd_distance(r, p)
            let longest = max(pq, qr, rp)
            if longest <= limit || produced + stack.count >= budget {
                result.append(p)
                result.append(q)
                result.append(r)
                produced += 1
                continue
            }
            if pq >= qr, pq >= rp {
                let m = (p + q) / 2
                stack.append((p, m, r))
                stack.append((m, q, r))
            } else if qr >= rp {
                let m = (q + r) / 2
                stack.append((p, q, m))
                stack.append((p, m, r))
            } else {
                let m = (r + p) / 2
                stack.append((p, q, m))
                stack.append((m, q, r))
            }
        }
    }

    /// Rechnet die Belastung. Läuft lange – nicht auf dem Hauptthread aufrufen. cancel: von außen auf 1 setzen bricht ab.
    static func run(_ setup: StressSetup, cancel: UnsafeMutablePointer<Int32>?) -> Result<StressResult, StressFailure> {
        let started = Date()
        guard setup.triangles.count >= 12 else { return .failure(StressFailure(message: "Der Körper hat kein Netz.")) }
        guard simd_length(setup.force) > 1e-9 else { return .failure(StressFailure(message: "Die Kraft ist 0.")) }
        var lo = SIMD3<Double>(repeating: .infinity), hi = SIMD3<Double>(repeating: -.infinity)
        for p in setup.triangles {
            lo = simd_min(lo, SIMD3<Double>(p))
            hi = simd_max(hi, SIMD3<Double>(p))
        }
        guard var grid = makeGrid(min: lo, max: hi, target: setup.targetCells, thinLayers: setup.thinLayers) else {
            return .failure(StressFailure(message: "Der Körper ist flach oder leer – keine Rechnung möglich."))
        }
        let nx = Int(grid.nx), ny = Int(grid.ny), nz = Int(grid.nz)
        let h = SIMD3<Double>(grid.hx, grid.hy, grid.hz)
        let origin = SIMD3<Double>(grid.ox, grid.oy, grid.oz)
        let cellCount = nx * ny * nz
        let rowNodes = nx + 1, layerNodes = (nx + 1) * (ny + 1)
        let nodeCount = layerNodes * (nz + 1)

        // Füllgrad je Zelle
        var flat = [Float](repeating: 0, count: setup.triangles.count * 3)
        for (k, p) in setup.triangles.enumerated() {
            flat[k * 3] = p.x
            flat[k * 3 + 1] = p.y
            flat[k * 3 + 2] = p.z
        }
        var alpha = [Float](repeating: 0, count: cellCount)
        let filled = flat.withUnsafeBufferPointer { tris in
            alpha.withUnsafeMutableBufferPointer { out in
                pck_stress_voxelize(tris.baseAddress, Int32(setup.triangles.count / 3), &grid, out.baseAddress)
            }
        }
        guard filled > 0 else {
            return .failure(StressFailure(message: "Der Körper ist nicht geschlossen – das Innere lässt sich nicht bestimmen."))
        }

        // Knoten an Material
        var used = [Bool](repeating: false, count: nodeCount)
        var active = 0
        for k in 0..<nz {
            for j in 0..<ny {
                for i in 0..<nx where alpha[i + nx * (j + ny * k)] >= minimumFill {
                    active += 1
                    for n in 0..<8 {
                        used[(i + (n & 1)) + rowNodes * (j + ((n >> 1) & 1)) + layerNodes * (k + ((n >> 2) & 1))] = true
                    }
                }
            }
        }
        func nodePosition(_ index: Int) -> SIMD3<Double> {
            let k = index / layerNodes, rest = index % layerNodes
            return origin + SIMD3<Double>(Double(rest % rowNodes), Double(rest / rowNodes), Double(k)) * h
        }
        func nearestNode(_ p: SIMD3<Double>) -> Int {
            let g = (p - origin) / h
            let i = min(max(Int(g.x.rounded()), 0), nx), j = min(max(Int(g.y.rounded()), 0), ny)
            let k = min(max(Int(g.z.rounded()), 0), nz)
            return i + rowNodes * j + layerNodes * k
        }

        // Einspannung: Knoten an den festgehaltenen Flächen
        var fixed = [UInt8](repeating: 0, count: nodeCount)
        var samples: [SIMD3<Float>] = []
        let fine = Float(min(h.x, h.y, h.z) * 0.5)
        for t in stride(from: 0, to: setup.fixedTriangles.count - 2, by: 3) {
            subdivide(setup.fixedTriangles[t], setup.fixedTriangles[t + 1], setup.fixedTriangles[t + 2], limit: fine,
                      budget: 4000, into: &samples)
        }
        var fixedCount = 0
        for p in samples {
            let node = nearestNode(SIMD3<Double>(p))
            if used[node], fixed[node] == 0 {
                fixed[node] = 1
                fixedCount += 1
            }
        }
        guard fixedCount > 0 else {
            return .failure(StressFailure(message: "An den festgehaltenen Flächen liegt kein Material des Gitters – "
                + "andere Fläche wählen oder feiner rechnen."))
        }

        // Kraft: auf die Knoten in der Druckfläche verteilt
        let reach = max(setup.patchRadius, 0.9 * max(h.x, h.y, h.z))
        var loaded: [Int] = []
        var closest: (node: Int, distance: Double)?
        for index in 0..<nodeCount where used[index] && fixed[index] == 0 {
            let distance = simd_distance(nodePosition(index), setup.loadPoint)
            if distance <= reach { loaded.append(index) }
            if distance < (closest?.distance ?? .infinity) { closest = (index, distance) }
        }
        if loaded.isEmpty, let closest { loaded = [closest.node] }
        guard !loaded.isEmpty else {
            return .failure(StressFailure(message: "Die Kraftstelle liegt auf der festgehaltenen Fläche."))
        }
        var force = [Double](repeating: 0, count: nodeCount * 3)
        for index in loaded {
            force[index * 3] = setup.force.x / Double(loaded.count)
            force[index * 3 + 1] = setup.force.y / Double(loaded.count)
            force[index * 3 + 2] = setup.force.z / Double(loaded.count)
        }

        // Lösen
        var u = [Double](repeating: 0, count: nodeCount * 3)
        var stress = [Double](repeating: 0, count: nodeCount)
        var residual = 0.0
        let iterations = alpha.withUnsafeBufferPointer { a in
            fixed.withUnsafeBufferPointer { f in
                force.withUnsafeBufferPointer { load in
                    u.withUnsafeMutableBufferPointer { out in
                        stress.withUnsafeMutableBufferPointer { s in
                            pck_stress_solve(&grid, a.baseAddress, minimumFill, f.baseAddress, load.baseAddress,
                                             setup.material.modulus, setup.material.poisson, 40000, 1e-5,
                                             out.baseAddress, s.baseAddress, cancel, &residual)
                        }
                    }
                }
            }
        }
        switch iterations {
        case -1: return .failure(StressFailure(message: "Abgebrochen."))
        case -2: return .failure(StressFailure(message: "Nichts festgehalten oder keine Kraft am Körper."))
        case -3: return .failure(StressFailure(message: "Zu wenig Speicher für diese Genauigkeit."))
        default: break
        }
        guard residual.isFinite, residual < 0.02 else {
            return .failure(StressFailure(message: "Die Rechnung ist nicht zur Ruhe gekommen – ist der Körper an einer "
                + "Stelle nur über eine Kante verbunden oder zu wenig festgehalten?"))
        }

        // Kennwerte: höchste Spannung ohne die Knoten direkt unter der Kraft (dort ist sie rechnerisch überhöht)
        let exclusion = reach + 1.5 * max(h.x, h.y, h.z)
        var peak = 0.0, peakNode = -1, anyPeak = 0.0, anyNode = -1, deflection = 0.0
        for index in 0..<nodeCount where used[index] {
            let value = stress[index]
            guard value.isFinite, value >= 0 else { continue }
            if value > anyPeak {
                anyPeak = value
                anyNode = index
            }
            if value > peak, simd_distance(nodePosition(index), setup.loadPoint) > exclusion {
                peak = value
                peakNode = index
            }
            let move = simd_length(SIMD3<Double>(u[index * 3], u[index * 3 + 1], u[index * 3 + 2]))
            if move.isFinite { deflection = max(deflection, move) }
        }
        if peakNode < 0 {
            peak = anyPeak
            peakNode = anyNode
        }
        guard peakNode >= 0 else { return .failure(StressFailure(message: "Kein Ergebnis.")) }

        // Farben: Oberfläche fein teilen, Spannung an jedem Stück aus den Knoten dazwischen
        func sample(_ p: SIMD3<Double>) -> Float {
            let g = simd_clamp((p - origin) / h, SIMD3<Double>(repeating: 0),
                               SIMD3<Double>(Double(nx), Double(ny), Double(nz)) - 1e-9)
            let i = Int(g.x), j = Int(g.y), k = Int(g.z)
            let f = g - SIMD3<Double>(Double(i), Double(j), Double(k))
            var sum = 0.0, weight = 0.0
            for n in 0..<8 {
                let di = n & 1, dj = (n >> 1) & 1, dk = (n >> 2) & 1
                let node = (i + di) + rowNodes * (j + dj) + layerNodes * (k + dk)
                let value = stress[node]
                guard value >= 0, value.isFinite else { continue }
                let w = (di == 1 ? f.x : 1 - f.x) * (dj == 1 ? f.y : 1 - f.y) * (dk == 1 ? f.z : 1 - f.z) + 1e-6
                sum += value * w
                weight += w
            }
            return weight > 0 ? Float(sum / weight) : 0
        }
        let display = Float(min(h.x, h.y, h.z) * 0.9)
        let triangleCount = setup.triangles.count / 3
        let budget = max(4, 90_000 / max(triangleCount, 1))
        var points: [SIMD3<Float>] = []
        points.reserveCapacity(min(triangleCount * budget, 120_000) * 3)
        for t in stride(from: 0, to: setup.triangles.count - 2, by: 3) {
            subdivide(setup.triangles[t], setup.triangles[t + 1], setup.triangles[t + 2], limit: display, budget: budget,
                      into: &points)
        }
        var values = [Float](repeating: 0, count: points.count / 3)
        let inward = min(h.x, h.y, h.z) * 0.15
        for t in 0..<values.count {
            let a = SIMD3<Double>(points[t * 3]), b = SIMD3<Double>(points[t * 3 + 1]), c = SIMD3<Double>(points[t * 3 + 2])
            var center = (a + b + c) / 3
            // Etwas ins Material hinein, damit die Zelle an der Oberfläche getroffen wird
            let normal = simd_cross(b - a, c - a)
            let length = simd_length(normal)
            if length > 1e-12 {
                let inside = center - normal / length * inward
                let outside = center + normal / length * inward
                center = sample(inside) >= sample(outside) ? inside : outside
            }
            values[t] = sample(center)
        }
        return .success(StressResult(peak: peak, peakPoint: nodePosition(peakNode), deflection: deflection,
                                     material: setup.material, force: simd_length(setup.force), cells: active, cellSize: h,
                                     extent: simd_length(hi - lo),
                                     iterations: Int(iterations), seconds: Date().timeIntervalSince(started),
                                     points: points, values: values))
    }
}

extension ModelStore {
    /// Dreiecke eines Körpers bzw. bestimmter Flächen des Körpers (Weltkoordinaten, je drei Punkte).
    func stressTriangles(body: Int, faces: Set<Int>? = nil) -> [SIMD3<Float>] {
        var result: [SIMD3<Float>] = []
        let count = min(mesh.indices.count / 3, mesh.triangleFaces.count)
        for t in 0..<count where mesh.triangleFaces[t].body == body {
            if let faces, !faces.contains(mesh.triangleFaces[t].face) { continue }
            for k in 0..<3 {
                let index = Int(mesh.indices[t * 3 + k])
                guard index < mesh.vertices.count else { return [] }
                result.append(mesh.vertices[index].position)
            }
        }
        return result
    }
}
