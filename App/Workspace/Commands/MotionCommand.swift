import SwiftUI
import simd

// Build 143 (Kai, nach extrudo „Tür öffnet 110° in 11 Schritten ohne Kollision“): Bewegung prüfen. Ein Körper
// dreht sich um eine Achse (Scharnier: gerade Kante, Zylinderfläche, X/Y/Z, Skizzenlinie) oder schiebt sich entlang
// der Achse (Schublade). Der Bereich wird in Schritten durchgefahren; bei jedem Schritt wird geprüft, ob der Körper
// einen anderen sichtbaren Körper durchdringt. Ergebnis: „frei“ bzw. die Kollisionsbereiche mit Körpernamen. Mit
// dem Regler fährt man die Stellung live ab; OK übernimmt die eingestellte Stellung (sonst Abbrechen).

typealias MotionStep = (value: Double, hits: [String])

final class MotionState: ObservableObject {
    static let shared = MotionState()
    /// Ergebnis der letzten Prüfung: je Schritt (Wert, kollidierende Körpernamen)
    @Published var steps: [MotionStep] = []
    @Published var summary = ""
    var key = ""
}

enum MotionCommand: ModelCommandDriver {
    static let id: ModelCommandID = .motion
    static let title = "Bewegung prüfen"
    static let icon = "arrow.triangle.2.circlepath"
    static var explanation: String? {
        "Körper wählen, dann die Achse (Scharnierkante, Zylinderfläche, X/Y/Z). Drehen oder Schieben, Bereich und "
            + "Schritte eingeben: jede Stellung wird auf Kollisionen mit anderen Körpern geprüft. Der Regler fährt "
            + "die Bewegung ab, OK übernimmt die Stellung."
    }

    static func make(_ ws: Workspace) -> ModelCommand {
        let body = PickInput(id: "body", title: "Körper", accepts: [.bodies], multiple: false,
                             hint: "Bewegten Körper antippen (Tür, Deckel, Schublade)")
        let axis = PickInput(id: "axis", title: "Achse", accepts: [.axes], multiple: false,
                             hint: "Scharnierkante, Zylinderfläche, Linie oder X/Y/Z")
        let cmd = ModelCommand(.motion, inputs: [body, axis])
        cmd.choices["kind"] = "rotate"
        cmd.values["from"] = "0"
        cmd.values["to"] = "90"
        cmd.values["steps"] = "10"
        cmd.values["position"] = "0"
        if let first = ws.model.selectedBodies.first ?? ws.model.selectedBody { cmd.setItems("body", [.body(first)]) }
        cmd.advance()
        MotionState.shared.steps = []
        MotionState.shared.summary = ""
        MotionState.shared.key = ""
        return cmd
    }

    static func transformed(_ shape: PCKShape, value: Double, rotate: Bool,
                            axis: (origin: SIMD3<Double>, direction: SIMD3<Double>)) -> PCKShape? {
        if rotate {
            return abs(value) < 1e-9 ? shape : shape.rotated(origin: axis.origin, axis: simd_normalize(axis.direction),
                                                              angle: value * .pi / 180)
        }
        return abs(value) < 1e-9 ? shape : shape.translated(by: simd_normalize(axis.direction) * value)
    }

    static func preview(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        let model = ws.model
        guard let pick = cmd.items("body").first, case .body(let index) = pick, model.bodies.indices.contains(index) else {
            model.dropPreview()
            return nil
        }
        guard let axisPick = cmd.items("axis").first else {
            model.dropPreview()
            return nil
        }
        guard let axis = CommandGeometry.axis(axisPick, sketch: nil, model: model) else {
            model.dropPreview()
            return "Diese Achse lässt sich nicht verwenden (gerade Kante, Zylinderfläche, Linie oder X/Y/Z)."
        }
        let rotate = cmd.choice("kind", default: "rotate") == "rotate"
        let from = cmd.number("from", default: 0), to = cmd.number("to", default: 90)
        let steps = max(1, min(72, Int(cmd.number("steps", default: 10).rounded())))
        let shape = model.bodies[index].shape
        // Kollisionen nur neu rechnen, wenn sich Körper, Achse, Art oder Bereich geändert haben
        let key = "\(ObjectIdentifier(shape))|\(axis.origin)|\(axis.direction)|\(rotate)|\(from)|\(to)|\(steps)"
        let state = MotionState.shared
        if state.key != key {
            state.key = key
            var results: [MotionStep] = []
            let others = model.bodies.indices.filter { $0 != index && !model.bodies[$0].isHidden && !model.bodies[$0].isNegative }
            for k in 0...steps {
                let value = from + (to - from) * Double(k) / Double(steps)
                guard let moved = transformed(shape, value: value, rotate: rotate, axis: axis) else { continue }
                var hits: [String] = []
                for other in others where ModelStore.boxesOverlap(moved, model.bodies[other].shape) {
                    if let common = moved.intersecting(model.bodies[other].shape), common.volume > 0.01 {
                        hits.append(model.bodies[other].name)
                    }
                }
                results.append((value: value, hits: hits))
            }
            state.steps = results
            state.summary = summary(results, rotate: rotate)
        }
        let position = cmd.number("position", default: from)
        guard let moved = transformed(shape, value: position, rotate: rotate, axis: axis) else {
            model.dropPreview()
            return "Stellung nicht berechenbar."
        }
        var list = model.bodies
        list[index] = list[index].with(moved)
        model.showPreview(list, name: "Bewegung prüfen")
        return nil
    }

    static func summary(_ results: [MotionStep], rotate: Bool) -> String {
        let unit = rotate ? "°" : " mm"
        let n = { (v: Double) in v.formatted(.number.precision(.fractionLength(0...1))) }
        var ranges: [(start: Double, end: Double, names: Set<String>)] = []
        for (value, hits) in results {
            if hits.isEmpty { continue }
            if var last = ranges.last, let previous = results.firstIndex(where: { $0.0 == last.end }),
               results.indices.contains(previous + 1), results[previous + 1].0 == value {
                last.end = value
                last.names.formUnion(hits)
                ranges[ranges.count - 1] = last
            } else {
                ranges.append((value, value, Set(hits)))
            }
        }
        guard !ranges.isEmpty else {
            return "Frei: \(results.count) Stellungen ohne Kollision."
        }
        return "Kollision: " + ranges.map { range in
            let span = range.start == range.end ? "\(n(range.start))\(unit)" : "\(n(range.start))–\(n(range.end))\(unit)"
            return "\(span) mit \(range.names.sorted().joined(separator: ", "))"
        }.joined(separator: "; ")
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.isReady && cmd.error == nil && ws.model.hasPreview
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        if abs(cmd.number("position", default: 0)) < 1e-9 {
            ws.model.dropPreview()
        } else {
            ws.model.commitPreview()
        }
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(MotionRows(cmd: cmd, ws: ws, state: MotionState.shared))
    }
}

private struct MotionRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace
    @ObservedObject var state: MotionState

    private var rotate: Bool { cmd.choice("kind", default: "rotate") == "rotate" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelSegmentRow(title: "Bewegung", options: [SegmentOption(id: "rotate", label: "Drehen"),
                                                         SegmentOption(id: "slide", label: "Schieben")],
                            selected: cmd.choice("kind", default: "rotate")) { id in
                cmd.choices["kind"] = id
                if id == "slide" { cmd.setNumber("to", 100) } else { cmd.setNumber("to", 90) }
                cmd.setNumber("position", 0)
                ws.refreshCommandPreview()
            }
            CommandValueRow(title: "Von", key: "from", command: cmd, unit: rotate ? "°" : "mm",
                            value: cmd.number("from", default: 0)) { value in
                cmd.setNumber("from", value)
                ws.refreshCommandPreview()
            }
            CommandValueRow(title: "Bis", key: "to", command: cmd, unit: rotate ? "°" : "mm",
                            value: cmd.number("to", default: 90)) { value in
                cmd.setNumber("to", value)
                ws.refreshCommandPreview()
            }
            CommandValueRow(title: "Schritte", key: "steps", command: cmd, unit: "",
                            value: cmd.number("steps", default: 10)) { value in
                cmd.setNumber("steps", max(1, min(72, value.rounded())))
                ws.refreshCommandPreview()
            }
            let from = cmd.number("from", default: 0), to = cmd.number("to", default: 90)
            if from != to {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Stellung: \(cmd.number("position", default: from).formatted(.number.precision(.fractionLength(0...1))))\(rotate ? "°" : " mm")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: Binding(get: { cmd.number("position", default: from) }, set: { value in
                        cmd.setNumber("position", (value * 10).rounded() / 10)
                        ws.refreshCommandPreview()
                    }), in: min(from, to)...max(from, to))
                }
            }
            if !state.summary.isEmpty {
                let free = state.summary.hasPrefix("Frei")
                Label(state.summary, systemImage: free ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(free ? Color.green : Color.red)
                    .fixedSize(horizontal: false, vertical: true)
                if !free {
                    // Sprung zur ersten Kollision
                    if let first = state.steps.first(where: { !$0.hits.isEmpty }) {
                        Button("Zur ersten Kollision (\(first.value.formatted(.number.precision(.fractionLength(0...1))))\(rotate ? "°" : " mm"))") {
                            cmd.setNumber("position", first.value)
                            ws.refreshCommandPreview()
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }
}
