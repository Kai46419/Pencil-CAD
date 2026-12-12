import SwiftUI
import simd

// Build 151 (Kai): Werkzeug „Belastung prüfen“ (PRÜFEN). Ablauf im Panel:
// ① Festhalten: Flächen antippen, an denen das Teil sitzt (Schraubfläche, Auflage) – sie werden grün.
// ② Kraftstelle: Stelle antippen, an der gedrückt wird – oranger Pfeil. Kraft in kg oder N, Richtung, Druckfläche.
// Material wählen, „Berechnen“. Danach liegt die Spannung farbig auf dem Körper (blau = wenig, rot = am meisten bzw.
// an der Grenze des Materials), dazu höchste Spannung, Sicherheit, Durchbiegung und die Kraft, bei der es kritisch
// wird. Gerechnet wird im Hintergrund (StressCheck.swift, PCKStress.c); OK bzw. ✕ schließt nur – das Modell bleibt.

/// Farbstufen der Spannungsanzeige (ohne Bindung an den Hauptthread, auch für die Anleitung im Menü)
enum StressColors {
    static let binCount = 12

    /// Farbe einer Stufe (blau → grün → gelb → rot)
    static func color(_ bin: Int) -> SIMD3<Float> {
        let x = (Float(bin) + 0.5) / Float(binCount)
        func ramp(_ center: Float) -> Float { min(max(1.5 - abs(4 * x - center), 0), 1) }
        return SIMD3<Float>(ramp(3), ramp(2), ramp(1))
    }
}

@MainActor
final class StressState: ObservableObject {
    static let shared = StressState()

    @Published var result: StressResult?
    @Published var isRunning = false
    @Published var message: String?
    /// false = Farben zeigen die Schwachstellen (rot = höchste Spannung im Teil), true = Auslastung (rot = Festigkeit)
    @Published var absoluteScale = false

    private var cancelFlag: UnsafeMutablePointer<Int32>?
    private var runID = 0
    private var cache: (key: String, fills: [FillGroup])?

    func cancel() {
        cancelFlag?.pointee = 1
        cancelFlag = nil
        runID += 1
        isRunning = false
    }

    /// Eingaben geändert: das alte Ergebnis passt nicht mehr
    func invalidate() {
        cancel()
        result = nil
        message = nil
        cache = nil
    }

    func start(_ setup: StressSetup, finished: @escaping () -> Void) {
        cancel()
        let flag = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        flag.initialize(to: 0)
        cancelFlag = flag
        runID += 1
        let id = runID
        isRunning = true
        message = nil
        result = nil
        cache = nil
        Task.detached(priority: .userInitiated) {
            let outcome = StressCheck.run(setup, cancel: flag)
            await MainActor.run {
                if self.cancelFlag == flag { self.cancelFlag = nil }
                flag.deallocate()
                guard self.runID == id else { return }
                self.isRunning = false
                switch outcome {
                case .success(let result):
                    self.result = result
                case .failure(let failure):
                    self.message = failure.message
                }
                finished()
            }
        }
    }

    /// Farbflächen für den Viewport
    func fills() -> [FillGroup] {
        guard let result else { return [] }
        let key = "\(result.seconds)|\(result.values.count)|\(absoluteScale)"
        if let cache, cache.key == key { return cache.fills }
        let top = Float(absoluteScale ? result.material.strength : max(result.peak, 1e-9))
        var bins = [[SIMD3<Float>]](repeating: [], count: StressColors.binCount)
        for t in result.values.indices {
            let ratio = min(max(result.values[t] / top, 0), 1)
            let bin = min(StressColors.binCount - 1, Int(ratio * Float(StressColors.binCount)))
            bins[bin].append(result.points[t * 3])
            bins[bin].append(result.points[t * 3 + 1])
            bins[bin].append(result.points[t * 3 + 2])
        }
        var groups: [FillGroup] = []
        for (bin, triangles) in bins.enumerated() where !triangles.isEmpty {
            let c = StressColors.color(bin)
            groups.append(FillGroup(triangles: triangles, color: SIMD4<Float>(c.x, c.y, c.z, 0.95)))
        }
        cache = (key, groups)
        return groups
    }
}

enum StressCommand: ModelCommandDriver {
    static let id: ModelCommandID = .stress
    static let title = "Belastung prüfen"
    static let icon = "scalemass"
    static var explanation: String? {
        "① Flächen antippen, an denen das Teil festgehalten wird. ② Stelle antippen, an der gedrückt wird, Kraft und "
            + "Material wählen. „Berechnen“ zeigt farbig, wo das Teil am stärksten beansprucht ist, und ob es hält. "
            + "Abschätzung – gedruckte Teile halten quer zu den Schichten weniger."
    }

    static let fixedInput = "fixed"

    static func make(_ ws: Workspace) -> ModelCommand {
        var input = PickInput(id: fixedInput, title: "Festgehalten", accepts: [.faces], multiple: true,
                              hint: "Flächen antippen, an denen das Teil sitzt (Schraubfläche, Auflage)")
        input.isOptional = true
        let cmd = ModelCommand(.stress, inputs: [input])
        cmd.choices["step"] = "fix"
        cmd.choices["unit"] = "kg"
        cmd.choices["dir"] = "push"
        cmd.choices["detail"] = "normal"
        cmd.values["force"] = "5"
        cmd.values["patch"] = "10"
        // Material des gewählten Körpers übernehmen (TPU ohne Härte = 95A)
        let model = ws.model
        if let body = model.selectedBodies.first ?? model.selectedBody, model.bodies.indices.contains(body) {
            cmd.choices["material"] = StressMaterial.named(model.bodies[body].material).id
        } else {
            cmd.choices["material"] = StressMaterial.all[0].id
        }
        StressState.shared.invalidate()
        return cmd
    }

    static func faces(_ cmd: ModelCommand) -> [FaceRef] {
        cmd.items(fixedInput).compactMap { pick -> FaceRef? in
            if case .face(let face) = pick { return face }
            return nil
        }
    }

    /// Kraftstelle (Punkt, Flächennormale nach außen, Körper)
    static func load(_ cmd: ModelCommand) -> (point: SIMD3<Double>, normal: SIMD3<Double>, body: Int)? {
        guard let body = Int(cmd.choices["lbody"] ?? ""), cmd.values["lx"] != nil else { return nil }
        let point = SIMD3<Double>(cmd.number("lx", default: 0), cmd.number("ly", default: 0), cmd.number("lz", default: 0))
        let normal = SIMD3<Double>(cmd.number("nx", default: 0), cmd.number("ny", default: 0), cmd.number("nz", default: 1))
        return (point, normal, body)
    }

    /// Richtung der Kraft (Einheitsvektor)
    static func direction(_ cmd: ModelCommand, normal: SIMD3<Double>) -> SIMD3<Double> {
        let n = simd_length(normal) > 1e-9 ? simd_normalize(normal) : SIMD3<Double>(0, 0, 1)
        switch cmd.choice("dir", default: "push") {
        case "pull": return n
        case "down": return SIMD3<Double>(0, 0, -1)
        default: return -n
        }
    }

    static func newtons(_ cmd: ModelCommand) -> Double {
        cmd.number("force", default: 5) * (cmd.choice("unit", default: "kg") == "kg" ? 9.81 : 1)
    }

    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        let model = ws.model
        guard let face = tap.face, model.bodies.indices.contains(face.body) else {
            if !tap.isEmpty { model.message = "Belastung prüfen: eine Fläche des Körpers antippen." }
            return true
        }
        StressState.shared.invalidate()
        if cmd.choice("step", default: "fix") == "fix" {
            var chosen = faces(cmd)
            // Ein anderer Körper: von vorn beginnen (eine Rechnung = ein Körper)
            if let first = chosen.first, first.body != face.body {
                chosen = []
                cmd.choices["lbody"] = nil
                cmd.values["lx"] = nil
            }
            if let index = chosen.firstIndex(of: face) {
                chosen.remove(at: index)
            } else {
                chosen.append(face)
            }
            cmd.setItems(fixedInput, chosen.map { Pick.face($0) })
            model.message = nil
        } else {
            guard let point = tap.point else { return true }
            if let first = faces(cmd).first, first.body != face.body {
                model.message = "Die Kraftstelle muss am selben Körper liegen wie die festgehaltenen Flächen."
                return true
            }
            guard !faces(cmd).contains(face) else {
                model.message = "Diese Fläche ist festgehalten – die Kraft an einer anderen Stelle ansetzen."
                return true
            }
            var normal = SIMD3<Double>(0, 0, 1)
            if let hit = model.bodies[face.body].shape.surfacePoint(ofFace: face.face, near: point)?.map(\.doubleValue),
               hit.count >= 6 {
                normal = SIMD3<Double>(hit[3], hit[4], hit[5])
            }
            cmd.setNumber("lx", point.x)
            cmd.setNumber("ly", point.y)
            cmd.setNumber("lz", point.z)
            cmd.setNumber("nx", normal.x)
            cmd.setNumber("ny", normal.y)
            cmd.setNumber("nz", normal.z)
            cmd.choices["lbody"] = String(face.body)
            model.message = nil
        }
        ws.objectWillChange.send()
        return true
    }

    static func preview(_ cmd: ModelCommand, _ ws: Workspace) -> String? { nil }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool { true }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        StressState.shared.invalidate()
        ws.model.dropPreview()
    }

    static func cancel(_ cmd: ModelCommand, _ ws: Workspace) {
        StressState.shared.invalidate()
    }

    /// Eingaben für die Rechnung; nil mit Hinweis, was noch fehlt
    static func setup(_ cmd: ModelCommand, _ model: ModelStore) -> (setup: StressSetup?, missing: String?) {
        let fixed = faces(cmd)
        guard let body = fixed.first?.body, model.bodies.indices.contains(body) else {
            return (nil, "Erst ① die Flächen antippen, an denen das Teil festgehalten wird.")
        }
        guard let spot = load(cmd), spot.body == body else {
            return (nil, "Jetzt ② die Stelle antippen, an der gedrückt wird.")
        }
        let force = newtons(cmd)
        guard force > 0 else { return (nil, "Die Kraft muss größer als 0 sein.") }
        let triangles = model.stressTriangles(body: body)
        let held = model.stressTriangles(body: body, faces: Set(fixed.map(\.face)))
        guard !triangles.isEmpty, !held.isEmpty else { return (nil, "Der Körper hat kein Netz.") }
        let target: Int
        var layers = 2
        switch cmd.choice("detail", default: "normal") {
        case "fast":
            target = 3000
            layers = 1
        case "fine": target = 25000
        default: target = 8000
        }
        return (StressSetup(triangles: triangles, fixedTriangles: held, loadPoint: spot.point,
                            force: direction(cmd, normal: spot.normal) * force,
                            patchRadius: max(cmd.number("patch", default: 10), 0.1) / 2,
                            material: StressMaterial.named(cmd.choices["material"]), targetCells: target, thinLayers: layers),
                nil)
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(StressRows(cmd: cmd, ws: ws, state: StressState.shared))
    }

    /// Viewport: festgehaltene Flächen grün, Kraftpfeil orange, nach der Rechnung die Farbflächen
    static func overlay(_ cmd: ModelCommand, _ model: ModelStore, groups: inout [LineGroup], fills: inout [FillGroup]) {
        let state = StressState.shared
        let colored = state.fills()
        if colored.isEmpty {
            for face in faces(cmd) {
                let triangles = model.mesh.trianglePoints(of: face)
                if !triangles.isEmpty {
                    fills.append(FillGroup(triangles: triangles, color: SIMD4<Float>(0.1, 0.7, 0.3, 0.55)))
                }
            }
        } else {
            fills.append(contentsOf: colored)
        }
        guard let spot = load(cmd) else { return }
        // Pfeil: zeigt in Kraftrichtung auf die Kraftstelle
        let along = direction(cmd, normal: spot.normal)
        var reach = 20.0
        if let box = model.mesh.bounds(ofBody: spot.body) {
            reach = max(Double(simd_length(box.max - box.min)) * 0.18, 6)
        }
        let tip = SIMD3<Float>(spot.point), tail = SIMD3<Float>(spot.point - along * reach)
        let orange = SIMD3<Float>(1, 0.55, 0.05)
        groups.append(LineGroup(polylines: [[tail, tip]], color: orange, width: 4, dots: [tip], dotRadius: 7, onTop: true))
        // Pfeilspitze aus zwei kurzen Strichen
        var side = simd_cross(along, SIMD3<Double>(0, 0, 1))
        if simd_length(side) < 1e-6 { side = SIMD3<Double>(1, 0, 0) }
        side = simd_normalize(side) * reach * 0.18
        let back = spot.point - along * reach * 0.3
        groups.append(LineGroup(polylines: [[SIMD3<Float>(back + side), tip, SIMD3<Float>(back - side)]], color: orange,
                                width: 4, onTop: true))
        if let result = state.result {
            // Stelle der höchsten Spannung
            groups.append(LineGroup(polylines: [], color: SIMD3<Float>(0.75, 0, 0.1), width: 0,
                                    dots: [SIMD3<Float>(result.peakPoint)], dotRadius: 8, onTop: true))
        }
    }
}

private struct StressRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace
    @ObservedObject var state: StressState

    private var unit: String { cmd.choice("unit", default: "kg") }

    private func changed() {
        state.invalidate()
        ws.objectWillChange.send()
    }

    private func number(_ value: Double, _ digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    var body: some View {
        let prepared = StressCommand.setup(cmd, ws.model)
        VStack(alignment: .leading, spacing: 10) {
            Group {
            PanelSegmentRow(title: "Antippen setzt", options: [SegmentOption(id: "fix", label: "① Festhalten"),
                                                              SegmentOption(id: "load", label: "② Kraftstelle")],
                            selected: cmd.choice("step", default: "fix")) { id in
                cmd.choices["step"] = id
                ws.objectWillChange.send()
            }
            let held = StressCommand.faces(cmd).count
            CommandStatusRow(title: "Festgehalten", text: held == 0 ? "Flächen antippen" : "\(held) Fläche\(held == 1 ? "" : "n") (grün)",
                             isDone: held > 0)
            CommandStatusRow(title: "Kraftstelle", text: StressCommand.load(cmd) == nil ? "Stelle antippen" : "gesetzt (Pfeil)",
                             isDone: StressCommand.load(cmd) != nil)
            CommandValueRow(title: "Kraft", key: "force", command: cmd, unit: unit == "kg" ? "kg" : "N",
                            value: cmd.number("force", default: 5)) { value in
                cmd.setNumber("force", max(0.001, value))
                changed()
            }
            PanelSegmentRow(title: nil, options: [SegmentOption(id: "kg", label: "kg (Gewicht)"),
                                                  SegmentOption(id: "N", label: "Newton")], selected: unit) { id in
                // Wert umrechnen, damit die Kraft dieselbe bleibt
                let newtons = StressCommand.newtons(cmd)
                cmd.choices["unit"] = id
                cmd.setNumber("force", id == "kg" ? (newtons / 9.81 * 100).rounded() / 100 : (newtons * 10).rounded() / 10)
                ws.objectWillChange.send()
            }
            }
            Group {
            PanelSegmentRow(title: "Richtung", options: [SegmentOption(id: "push", label: "Drücken"),
                                                         SegmentOption(id: "pull", label: "Ziehen"),
                                                         SegmentOption(id: "down", label: "Nach unten")],
                            selected: cmd.choice("dir", default: "push")) { id in
                cmd.choices["dir"] = id
                changed()
            }
            CommandValueRow(title: "Druckfläche Ø", key: "patch", command: cmd, value: cmd.number("patch", default: 10)) { value in
                cmd.setNumber("patch", max(0.1, value))
                changed()
            }
            SheetMenuRow(title: "Material", options: StressMaterial.all.map { SheetOption($0.id, $0.name) },
                         selected: StressMaterial.named(cmd.choices["material"]).id) { id in
                cmd.choices["material"] = id
                changed()
            }
            PanelSegmentRow(title: "Genauigkeit", options: [SegmentOption(id: "fast", label: "Schnell"),
                                                            SegmentOption(id: "normal", label: "Normal"),
                                                            SegmentOption(id: "fine", label: "Fein")],
                            selected: cmd.choice("detail", default: "normal")) { id in
                cmd.choices["detail"] = id
                changed()
            }
            }
            if state.isRunning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Rechnet … dünne große Teile brauchen am längsten")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Abbrechen") {
                        state.cancel()
                        ws.objectWillChange.send()
                    }
                    .font(.footnote)
                }
            } else {
                PrimaryWideButton(title: state.result == nil ? "Berechnen" : "Neu berechnen", systemImage: "play.fill") {
                    guard let setup = prepared.setup else {
                        state.message = prepared.missing
                        return
                    }
                    let workspace = ws
                    state.start(setup) { workspace.objectWillChange.send() }
                    ws.objectWillChange.send()
                }
                .opacity(prepared.setup == nil ? 0.5 : 1)
            }
            if let message = state.message ?? (state.result == nil && !state.isRunning ? prepared.missing : nil) {
                Label(message, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let result = state.result {
                resultCard(result)
            }
        }
    }

    @ViewBuilder private func resultCard(_ result: StressResult) -> some View {
        let shown = verdict(result)
        VStack(alignment: .leading, spacing: 6) {
            Label(shown.text, systemImage: shown.icon)
                .font(.callout.weight(.semibold))
                .foregroundStyle(shown.color)
                .fixedSize(horizontal: false, vertical: true)
            Text("Höchste Spannung \(number(result.peak)) MPa (roter Punkt) · \(result.material.name) hält etwa "
                 + "\(number(result.material.strength, 0)) MPa")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            Text("Durchbiegung \(number(result.deflection, 2)) mm · kritisch ab etwa \(number(result.limitForce / 9.81)) kg "
                 + "(\(number(result.limitForce, 0)) N)")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            // Farbskala
            HStack(spacing: 0) {
                ForEach(0..<StressColors.binCount, id: \.self) { bin in
                    let c = StressColors.color(bin)
                    Rectangle().fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)))
                }
            }
            .frame(height: 10)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            HStack {
                Text("0")
                Spacer()
                Text(state.absoluteScale ? "\(number(result.material.strength, 0)) MPa (Grenze)"
                                         : "\(number(result.peak)) MPa (höchste)")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            PanelSegmentRow(title: "Farben zeigen", options: [SegmentOption(id: "rel", label: "Schwachstellen"),
                                                             SegmentOption(id: "abs", label: "Auslastung")],
                            selected: state.absoluteScale ? "abs" : "rel") { id in
                state.absoluteScale = id == "abs"
                ws.objectWillChange.send()
            }
            Text(caveat(result))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shown.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private struct Verdict {
        let text: String
        let color: Color
        let icon: String
    }

    private func verdict(_ result: StressResult) -> Verdict {
        let safety = result.safety
        if safety >= 2 {
            return Verdict(text: "Hält: \(number(min(safety, 999)))-fache Sicherheit", color: Color.green,
                           icon: "checkmark.seal.fill")
        }
        if safety >= 1 {
            return Verdict(text: "Knapp: nur \(number(safety, 2))-fache Sicherheit", color: Color.orange,
                           icon: "exclamationmark.triangle.fill")
        }
        return Verdict(text: "Hält nicht: Material zu \(number(100 / max(safety, 1e-6), 0)) % ausgelastet",
                       color: Color.red, icon: "xmark.octagon.fill")
    }

    private func caveat(_ result: StressResult) -> String {
        var text = "Abschätzung für Vollmaterial (\(result.cells) Zellen, \(number(result.seconds)) s)."
        if result.material.isPrinted {
            text += " Gedruckte Teile halten quer zu den Schichten und mit wenig Füllung deutlich weniger – Reserve einplanen."
        }
        if result.material.isSoft {
            text += " TPU verformt sich stark: die Rechnung gilt nur für kleine Verformungen und ist ein grober Anhalt."
        }
        if result.deflection > 0.05 * result.extent {
            text += " Große Durchbiegung: in Wirklichkeit versteift oder knickt das Teil anders."
        }
        return text
    }
}
