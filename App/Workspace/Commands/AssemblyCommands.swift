import SwiftUI
import simd

// Build 152 (Kai: „echte Baugruppen mit Gelenken“): zwei Werkzeuge zur Baugruppe (Kern in Model/Assembly.swift).
// „Gelenk“ legt ein Dreh- oder Schiebegelenk an: bewegtes Teil, Achse, wahlweise das Teil, an dem es sitzt.
// „Baugruppe bewegen“ zeigt alle Gelenke mit Regler: Teile samt allem, was daran hängt, bewegen sich live, gekoppelte
// Gelenke laufen mit, Kollisionen werden gemeldet; „Bereich abfahren“ fährt ein Gelenk durch und sagt, wo es klemmt.

final class AssemblyState: ObservableObject {
    static let shared = AssemblyState()
    /// Gelenk, dessen Einstellungen offen sind
    @Published var active: UUID?
    /// Kollisionen der gezeigten Stellung (Namenspaare)
    @Published var hits: [String] = []
    @Published var problems: [String] = []
    /// Ergebnis von „Bereich abfahren“
    @Published var sweep = ""
    @Published var playing = false
    var pose: AssemblyPose?
    /// Überschneidungen vor dem Bewegen (Bolzen im Scharnier zählt nicht als Kollision)
    var baseline: [String: Double] = [:]
    var task: Task<Void, Never>?

    func stop() {
        task?.cancel()
        task = nil
        playing = false
    }
}

// MARK: - Gelenk

enum JointCommand: ModelCommandDriver {
    static let id: ModelCommandID = .joint
    static let title = "Gelenk"
    static let icon = "link"
    static var explanation: String? {
        "Verbindet zwei Teile beweglich. ① Teil antippen, das sich bewegen soll. ② Achse antippen: Scharnierkante, "
            + "Bolzen oder Bohrung (runde Fläche), Linie oder X/Y/Z. Sitzt das Gelenk an einem anderen Teil (Arm am "
            + "Oberarm), dieses bei „Sitzt an“ wählen – dann wandert es mit. OK legt das Gelenk an und öffnet "
            + "„Baugruppe bewegen“."
    }

    static func make(_ ws: Workspace) -> ModelCommand {
        let moving = PickInput(id: "moving", title: "Bewegtes Teil", accepts: [.bodies], multiple: false,
                               hint: "Körper antippen, der sich bewegen soll (Tür, Hebel, Schlitten)")
        let axis = PickInput(id: "axis", title: "Achse", accepts: [.axes], multiple: false,
                             hint: "Scharnierkante, Bolzen/Bohrung (runde Fläche), Linie oder X/Y/Z")
        var base = PickInput(id: "base", title: "Sitzt an", accepts: [.bodies], multiple: false,
                             hint: "Teil, an dem das Gelenk sitzt – leer = fest im Raum")
        base.isOptional = true
        let cmd = ModelCommand(.joint, inputs: [moving, axis, base])
        cmd.choices["kind"] = "rotate"
        cmd.values["min"] = "0"
        cmd.values["max"] = "90"
        cmd.values["probe"] = "0"
        if let first = ws.model.selectedBodies.first ?? ws.model.selectedBody { cmd.setItems("moving", [.body(first)]) }
        cmd.advance()
        return cmd
    }

    static func bodyIndex(_ cmd: ModelCommand, _ input: String, _ model: ModelStore) -> Int? {
        guard let pick = cmd.items(input).first, case .body(let index) = pick, model.bodies.indices.contains(index) else {
            return nil
        }
        return index
    }

    static func kind(_ cmd: ModelCommand) -> AssemblyJoint.Kind {
        cmd.choice("kind", default: "rotate") == "slide" ? .slide : .rotate
    }

    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        guard !tap.isEmpty, cmd.inputs.indices.contains(cmd.activeInput) else { return false }
        let model = ws.model
        let field = cmd.inputs[cmd.activeInput].id
        if field == "axis" {
            guard let candidate = ws.pickCandidate(tap, accepts: [.axes]) else {
                cmd.error = "Für die Achse eine gerade Kante, eine runde Fläche (Bolzen, Bohrung) oder eine Linie antippen."
                return true
            }
            cmd.pick(candidate.pick, kind: candidate.kind)
            // Achse an einem anderen Teil angetippt: daran sitzt das Gelenk (Bolzen am Rahmen → Tür hängt am Rahmen)
            let owner = tap.edge?.body ?? tap.face?.body
            if let owner, cmd.items("base").isEmpty, let moving = bodyIndex(cmd, "moving", model), owner != moving,
               model.bodies.indices.contains(owner) {
                cmd.setItems("base", [.body(owner)])
            }
        } else {
            guard let body = tap.face?.body ?? tap.edge?.body, model.bodies.indices.contains(body) else { return true }
            let other = field == "moving" ? "base" : "moving"
            if bodyIndex(cmd, other, model) == body {
                cmd.error = "Bewegtes Teil und „Sitzt an“ müssen verschiedene Körper sein."
                return true
            }
            cmd.pick(.body(body), kind: .bodies)
        }
        cmd.error = nil
        cmd.advance()
        ws.refreshCommandPreview()
        return true
    }

    /// Alles, was das Gelenk braucht; Fehlertext, wenn etwas nicht passt
    static func parts(_ cmd: ModelCommand, _ model: ModelStore)
        -> (moving: Int, base: Int?, origin: SIMD3<Double>, axis: SIMD3<Double>)? {
        guard let moving = bodyIndex(cmd, "moving", model), let pick = cmd.items("axis").first,
              let axis = CommandGeometry.axis(pick, sketch: nil, model: model) else { return nil }
        let base = bodyIndex(cmd, "base", model)
        guard base != moving else { return nil }
        return (moving, base, axis.origin, simd_normalize(axis.direction))
    }

    static func preview(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        let model = ws.model
        guard bodyIndex(cmd, "moving", model) != nil, let pick = cmd.items("axis").first else {
            model.dropPreview()
            return nil
        }
        guard CommandGeometry.axis(pick, sketch: nil, model: model) != nil else {
            model.dropPreview()
            return "Diese Achse lässt sich nicht verwenden (gerade Kante, runde Fläche, Linie oder X/Y/Z)."
        }
        guard let found = parts(cmd, model) else {
            model.dropPreview()
            return "Bewegtes Teil und „Sitzt an“ müssen verschiedene Körper sein."
        }
        let low = cmd.number("min", default: 0), high = cmd.number("max", default: 90)
        let probe = min(max(cmd.number("probe", default: 0), min(low, high)), max(low, high))
        guard abs(probe) > 1e-9 else {
            model.dropPreview()
            return nil
        }
        // Probe: das Gelenk gibt es noch nicht – mit einem vorläufigen rechnen
        let list = ModelStore.withParts(model.bodies, for: [found.moving] + (found.base.map { [$0] } ?? []))
        guard let part = list[found.moving].partID else { return nil }
        let trial = AssemblyJoint(name: "Probe", kind: kind(cmd), moving: part, base: found.base.flatMap { list[$0].partID },
                                  origin: [found.origin.x, found.origin.y, found.origin.z],
                                  axis: [found.axis.x, found.axis.y, found.axis.z], minimum: min(low, high),
                                  maximum: max(low, high))
        let pose = model.assemblyPose([trial.id: probe], list: list, with: model.joints + [trial])
        model.showPreview(pose.bodies, name: "Gelenk")
        return pose.problems.first
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.isReady && cmd.error == nil && parts(cmd, ws.model) != nil
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        let model = ws.model
        model.dropPreview()
        guard let found = parts(cmd, model) else { return }
        let jointKind = kind(cmd)
        let name = "\(model.bodies[found.moving].name) \(jointKind == .rotate ? "drehen" : "schieben")"
        guard let joint = model.addJoint(name: name, kind: jointKind, moving: found.moving, base: found.base,
                                         origin: found.origin, axis: found.axis, minimum: cmd.number("min", default: 0),
                                         maximum: cmd.number("max", default: 90)) else { return }
        AssemblyState.shared.active = joint.id
        // Gleich ausprobieren: nach dem Schließen dieses Panels „Baugruppe bewegen“ öffnen
        DispatchQueue.main.async { ws.startCommand(.assembly) }
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(JointRows(cmd: cmd, ws: ws, model: ws.model))
    }

    /// Achse des entstehenden Gelenks im Viewport
    static func overlay(_ cmd: ModelCommand, _ model: ModelStore, groups: inout [LineGroup]) {
        guard let found = parts(cmd, model) else { return }
        AssemblyCommand.axisLine(origin: found.origin, axis: found.axis, body: found.moving, model: model, active: true,
                                 groups: &groups)
    }
}

private struct JointRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace
    @ObservedObject var model: ModelStore

    private var rotate: Bool { cmd.choice("kind", default: "rotate") == "rotate" }

    var body: some View {
        let unit = rotate ? "°" : "mm"
        let low = cmd.number("min", default: 0), high = cmd.number("max", default: 90)
        VStack(alignment: .leading, spacing: 10) {
            PanelSegmentRow(title: "Art", options: [SegmentOption(id: "rotate", label: "Drehen"),
                                                    SegmentOption(id: "slide", label: "Schieben")],
                            selected: cmd.choice("kind", default: "rotate")) { id in
                cmd.choices["kind"] = id
                cmd.setNumber("min", 0)
                cmd.setNumber("max", id == "slide" ? 100 : 90)
                cmd.setNumber("probe", 0)
                ws.refreshCommandPreview()
            }
            CommandValueRow(title: "Von", key: "min", command: cmd, unit: unit, value: low) { value in
                cmd.setNumber("min", value)
                ws.refreshCommandPreview()
            }
            CommandValueRow(title: "Bis", key: "max", command: cmd, unit: unit, value: high) { value in
                cmd.setNumber("max", value)
                ws.refreshCommandPreview()
            }
            if JointCommand.parts(cmd, model) != nil, low != high {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Probe: \(cmd.number("probe", default: 0).formatted(.number.precision(.fractionLength(0...1)))) \(unit)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: Binding(get: { min(max(cmd.number("probe", default: 0), min(low, high)), max(low, high)) },
                                          set: { value in
                                              cmd.setNumber("probe", (value * 10).rounded() / 10)
                                              ws.refreshCommandPreview()
                                          }), in: min(low, high)...max(low, high))
                }
            } else if JointCommand.parts(cmd, model) != nil {
                Text("Von = Bis: ohne Anschlag, frei beweglich – richtig für Rotor, Rad oder Welle.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Erst das Teil, dann die Achse antippen. Sitzt das Gelenk an einem anderen Teil, wird es bei „Sitzt an“ "
                    + "eingetragen, sobald die Achse an diesem Teil angetippt wird.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.joints.isEmpty {
                Text("\(model.joints.count) Gelenk\(model.joints.count == 1 ? "" : "e") vorhanden")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Baugruppe bewegen

enum AssemblyCommand: ModelCommandDriver {
    static let id: ModelCommandID = .assembly
    static let title = "Baugruppe bewegen"
    static let icon = "gearshape.2"
    static var explanation: String? {
        "Jedes Gelenk hat einen Regler: ziehen bewegt das Teil und alles, was daran hängt. „Folgt“ koppelt ein Gelenk "
            + "an ein anderes (Zahnrad, Gestänge). Rot = Kollision. „Bereich abfahren“ fährt das Gelenk von Anschlag zu "
            + "Anschlag und meldet, wo es klemmt. OK übernimmt die Stellung, Abbrechen stellt zurück."
    }

    static func key(_ joint: AssemblyJoint) -> String { "j.\(joint.id.uuidString)" }

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(.assembly, inputs: [])
        let model = ws.model
        let state = AssemblyState.shared
        state.stop()
        for joint in model.joints { cmd.setNumber(key(joint), joint.value) }
        if model.joint(state.active) == nil { state.active = model.joints.first?.id }
        state.pose = nil
        state.hits = []
        state.problems = []
        state.sweep = ""
        state.baseline = model.assemblyBaseline()
        return cmd
    }

    static func targets(_ cmd: ModelCommand, _ model: ModelStore) -> [UUID: Double] {
        var result: [UUID: Double] = [:]
        for joint in model.joints { result[joint.id] = cmd.number(key(joint), default: joint.value) }
        return result
    }

    static func preview(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        let model = ws.model
        let state = AssemblyState.shared
        let pose = model.assemblyPose(targets(cmd, model))
        state.pose = pose
        state.problems = pose.problems
        if pose.moved.isEmpty {
            model.dropPreview()
            state.hits = []
            return nil
        }
        model.showPreview(pose.bodies, name: "Baugruppe bewegen")
        state.hits = cmd.flag("nocheck") ? [] : model.assemblyCollisions(pose, baseline: state.baseline)
        return nil
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool { true }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        let state = AssemblyState.shared
        state.stop()
        let model = ws.model
        let pose = model.assemblyPose(targets(cmd, model))
        if pose.moved.isEmpty {
            model.dropPreview()
        } else {
            model.commitAssembly(pose)
        }
        state.pose = nil
    }

    static func cancel(_ cmd: ModelCommand, _ ws: Workspace) {
        let state = AssemblyState.shared
        state.stop()
        state.pose = nil
        state.hits = []
    }

    /// Körper antippen: sein Gelenk wird das aktive
    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        let model = ws.model
        guard let body = tap.face?.body ?? tap.edge?.body, model.bodies.indices.contains(body),
              let part = model.bodies[body].partID else { return true }
        if let joint = model.joints.first(where: { $0.moving == part }) { AssemblyState.shared.active = joint.id }
        return true
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(AssemblyRows(cmd: cmd, ws: ws, model: ws.model, state: AssemblyState.shared))
    }

    /// Gelenk von Anschlag zu Anschlag und zurück fahren, dabei Kollisionen sammeln
    static func sweep(_ joint: AssemblyJoint, _ cmd: ModelCommand, _ ws: Workspace) {
        let state = AssemblyState.shared
        if state.playing {
            state.stop()
            return
        }
        guard joint.minimum < joint.maximum else { return }
        state.playing = true
        state.sweep = ""
        let valueKey = key(joint)
        let start = cmd.number(valueKey, default: joint.value)
        let steps = 36
        state.task = Task { @MainActor in
            var results: [MotionStep] = []
            for k in 0...(steps * 2) {
                if Task.isCancelled || ws.command !== cmd { break }
                let phase = k <= steps ? Double(k) / Double(steps) : 2 - Double(k) / Double(steps)
                let value = joint.minimum + (joint.maximum - joint.minimum) * phase
                cmd.setNumber(valueKey, (value * 10).rounded() / 10)
                ws.refreshCommandPreview()
                if k <= steps { results.append((value: value, hits: state.hits)) }
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
            if ws.command === cmd {
                cmd.setNumber(valueKey, start)
                ws.refreshCommandPreview()
                if results.count == steps + 1 {
                    state.sweep = cmd.flag("nocheck") ? "Abgefahren (Kollisionsprüfung ist aus)."
                                                      : MotionCommand.summary(results, rotate: joint.kind == .rotate)
                }
            }
            state.playing = false
            state.task = nil
        }
    }

    /// Gelenk ohne Anschlag flüssig laufen lassen (drei Umdrehungen bzw. 100 mm hin und zurück), nur Darstellung
    static func spin(_ joint: AssemblyJoint, _ ws: Workspace) {
        let state = AssemblyState.shared
        if state.playing {
            state.stop()
            ws.model.setDisplayMotions([:])
            return
        }
        state.playing = true
        let rotate = joint.kind == .rotate
        state.task = Task { @MainActor in
            await ws.model.playJoint(joint.id, from: joint.value, to: joint.value + (rotate ? 360 : 100),
                                     cycles: rotate ? 3 : 2, seconds: 3, pingPong: !rotate)
            ws.model.setDisplayMotions([:])
            state.playing = false
            state.task = nil
        }
    }

    // MARK: Viewport

    static func axisLine(origin: SIMD3<Double>, axis: SIMD3<Double>, body: Int?, model: ModelStore, active: Bool,
                         groups: inout [LineGroup]) {
        var reach = 30.0
        if let body, let box = model.mesh.bounds(ofBody: body) {
            reach = max(Double(simd_length(box.max - box.min)) * 0.55, 12)
        }
        let a = SIMD3<Float>(origin - axis * reach), b = SIMD3<Float>(origin + axis * reach)
        let color: SIMD3<Float> = active ? SIMD3<Float>(1, 0.55, 0.05) : SIMD3<Float>(0.25, 0.55, 0.95)
        groups.append(LineGroup(polylines: [[a, b]], color: color, width: active ? 3 : 2, dots: [SIMD3<Float>(origin)],
                                dotRadius: active ? 6 : 4, onTop: true))
    }

    /// Achsen aller Gelenke (aktives orange), in der gezeigten Stellung
    static func overlay(_ cmd: ModelCommand, _ model: ModelStore, groups: inout [LineGroup]) {
        let state = AssemblyState.shared
        for joint in state.pose?.joints ?? model.joints {
            axisLine(origin: joint.originVector, axis: joint.axisVector, body: model.bodyIndex(part: joint.moving),
                     model: model, active: joint.id == state.active, groups: &groups)
        }
    }
}

private struct AssemblyRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace
    @ObservedObject var model: ModelStore
    @ObservedObject var state: AssemblyState

    private func shown(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.joints.isEmpty {
                Text("Noch keine Gelenke. Ein Gelenk verbindet zwei Körper beweglich – z. B. Deckel am Kasten (Drehen) "
                    + "oder Schublade im Korpus (Schieben).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.joints) { joint in
                jointRow(joint)
            }
            status
            PrimaryWideButton(title: "Gelenk anlegen", systemImage: "plus", isPrimary: model.joints.isEmpty) {
                ws.startCommand(.joint)
            }
            if !model.joints.isEmpty {
                CheckRow(title: "Kollisionen prüfen", isOn: Binding(get: { !cmd.flag("nocheck") }, set: { on in
                    cmd.flags["nocheck"] = !on
                    ws.refreshCommandPreview()
                }))
            }
        }
    }

    @ViewBuilder private var status: some View {
        if let problem = state.problems.first {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !state.hits.isEmpty {
            Label("Kollision: " + state.hits.joined(separator: ", "), systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        } else if !model.joints.isEmpty, !cmd.flag("nocheck"), state.pose?.moved.isEmpty == false {
            Label("Keine Kollision in dieser Stellung", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        }
        if !state.sweep.isEmpty {
            let free = state.sweep.hasPrefix("Frei")
            Label(state.sweep, systemImage: free ? "checkmark.circle.fill" : "info.circle.fill")
                .font(.callout)
                .foregroundStyle(free ? Color.green : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func jointRow(_ joint: AssemblyJoint) -> some View {
        let valueKey = AssemblyCommand.key(joint)
        let active = state.active == joint.id
        let driver = model.joint(joint.driver)
        let value: Double = state.pose?.joints.first(where: { $0.id == joint.id })?.value ?? joint.value
        VStack(alignment: .leading, spacing: 6) {
            Button {
                state.active = active ? nil : joint.id
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: joint.kind == .rotate ? "arrow.triangle.2.circlepath" : "arrow.left.and.right")
                        .foregroundStyle(active ? Color.orange : Color.accentColor)
                    Text(joint.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(shown(value)) \(joint.kind.unit)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: active ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let driver {
                Text("folgt „\(driver.name)“ × \(joint.ratio.formatted())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if joint.minimum < joint.maximum {
                Slider(value: Binding(get: { min(max(cmd.number(valueKey, default: joint.value), joint.minimum), joint.maximum) },
                                      set: { newValue in
                                          state.active = joint.id
                                          state.sweep = ""
                                          cmd.setNumber(valueKey, (newValue * 10).rounded() / 10)
                                          ws.refreshCommandPreview()
                                      }), in: joint.minimum...joint.maximum)
                    .disabled(state.playing)
            }
            if active { settings(joint, valueKey: valueKey) }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.secondary.opacity(active ? 0.14 : 0.07)))
    }

    @ViewBuilder private func settings(_ joint: AssemblyJoint, valueKey: String) -> some View {
        let unit = joint.kind.unit
        Text("\(model.partName(joint.moving)) an \(model.partName(joint.base))")
            .font(.caption)
            .foregroundStyle(.secondary)
        if joint.driver == nil {
            CommandValueRow(title: "Stellung", key: valueKey, command: cmd, unit: unit,
                            value: cmd.number(valueKey, default: joint.value)) { value in
                cmd.setNumber(valueKey, joint.clamped(value))
                ws.refreshCommandPreview()
            }
            .id("v" + valueKey)
        }
        Group {
            CommandValueRow(title: "Von", key: "min." + valueKey, command: cmd, unit: unit, value: joint.minimum) { value in
                var changed = joint
                changed.minimum = value
                model.updateJoint(changed)
                ws.refreshCommandPreview()
            }
            .id("a" + valueKey)
            CommandValueRow(title: "Bis", key: "max." + valueKey, command: cmd, unit: unit, value: joint.maximum) { value in
                var changed = joint
                changed.maximum = value
                model.updateJoint(changed)
                ws.refreshCommandPreview()
            }
            .id("b" + valueKey)
        }
        PanelMenuRow(title: "Folgt", value: model.joint(joint.driver)?.name ?? "frei") {
            Button("Frei (eigener Regler)") {
                var changed = joint
                changed.driver = nil
                model.updateJoint(changed)
                ws.refreshCommandPreview()
            }
            ForEach(model.joints.filter { $0.id != joint.id }) { other in
                Button(other.name) {
                    var changed = joint
                    changed.driver = other.id
                    model.updateJoint(changed)
                    ws.refreshCommandPreview()
                }
            }
        }
        if joint.driver != nil {
            CommandValueRow(title: "Übersetzung", key: "ratio." + valueKey, command: cmd, unit: "", value: joint.ratio) { value in
                var changed = joint
                changed.ratio = value
                model.updateJoint(changed)
                ws.refreshCommandPreview()
            }
            .id("r" + valueKey)
            Text("1 = gleich schnell, 2 = doppelt, −1 = gegenläufig. Bei Drehen → Schieben: mm je Grad.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if joint.minimum < joint.maximum {
            PrimaryWideButton(title: state.playing ? "Anhalten" : "Bereich abfahren",
                              systemImage: state.playing ? "stop.fill" : "play.fill", isPrimary: false) {
                AssemblyCommand.sweep(joint, cmd, ws)
            }
        } else {
            // Build 159: Gelenk ohne Anschlag – flüssig laufen lassen (nur Darstellung)
            PrimaryWideButton(title: state.playing ? "Anhalten" : (joint.kind == .rotate ? "Drehen lassen" : "Fahren lassen"),
                              systemImage: state.playing ? "stop.fill" : "play.fill", isPrimary: false) {
                AssemblyCommand.spin(joint, ws)
            }
        }
        Button(role: .destructive) {
            state.stop()
            cmd.values[valueKey] = nil
            model.removeJoint(joint.id)
            state.active = model.joints.first?.id
            ws.refreshCommandPreview()
        } label: {
            Label("Gelenk löschen", systemImage: "trash")
                .font(.caption)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.red)
    }
}
