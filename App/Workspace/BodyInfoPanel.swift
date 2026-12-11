import SwiftUI

// Build 109 (Kai): Körper antippen → rechts erscheint immer ein Infofenster (Maße, Volumen, Negativteil, Eigenschaften,
// Oberfläche, Ausblenden, Löschen) – auch nachdem das Extrudieren-Fenster geschlossen ist.

struct BodyInfoPanel: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore
    let index: Int
    let openProperties: () -> Void
    @AppStorage("bodyInfo.collapsed") private var collapsed = false

    var body: some View {
        // Build 122 (Kai): nach „Löschen“ gibt es den Körper nicht mehr – vorher Absturz beim Neuzeichnen
        if model.bodies.indices.contains(index) {
            panel(model.bodies[index])
        }
    }

    @ViewBuilder
    private func panel(_ body: SceneBody) -> some View {
        let box = body.shape.boundingBox?.map(\.doubleValue)
        ScrollView {
            VStack(alignment: .leading, spacing: PaletteStyle.spacing) {
                HStack(spacing: 8) {
                    Image(systemName: body.isNegative ? "cube.transparent" : "cube")
                        .foregroundStyle(body.isNegative ? Color.red : Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(body.isNegative ? "NEGATIVTEIL" : "KÖRPER")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.5)
                            .foregroundStyle(.secondary)
                        Text(body.name)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        collapsed.toggle()
                    } label: {
                        Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(collapsed ? "Aufklappen" : "Zuklappen")
                }
                if !collapsed {
                    if let box, box.count == 6 {
                        detail("Größe (L × B × H)",
                               [box[3] - box[0], box[4] - box[1], box[5] - box[2]]
                                   .map { $0.formatted(.number.precision(.fractionLength(0...2))) }
                                   .joined(separator: " × ") + " mm")
                    }
                    let volume = body.shape.volume
                    if volume > 0 {
                        detail("Volumen", (volume / 1000).formatted(.number.precision(.fractionLength(0...2))) + " cm³")
                    }
                    Divider()
                    Toggle(isOn: Binding(get: { model.bodies.indices.contains(index) && model.bodies[index].isNegative },
                                         set: { model.setNegative(index, $0) })) {
                        Label("Negativteil", systemImage: "minus.square")
                            .font(.callout.weight(.semibold))
                    }
                    Text(body.isNegative
                         ? "Wird von jedem Körper abgezogen, den es berührt – auch von später gezeichneten. Verschieben "
                           + "oder Drehen schneidet live neu; Ausschalten schließt die Aussparungen wieder."
                         : "Einschalten: dieser Körper wird von allen Körpern abgezogen, die ihn berühren – jetzt und bei "
                           + "jedem weiteren Schritt.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if body.isNegative {
                        Toggle(isOn: Binding(get: { model.bodies.indices.contains(index) && !model.bodies[index].negativeGhostHidden },
                                             set: { model.setNegativeGhostHidden(!$0, body: index) })) {
                            Label("Negativteil rot anzeigen", systemImage: "eye")
                                .font(.callout)
                        }
                        negativeOptions(body)
                    }
                    Divider()
                    HStack(spacing: 6) {
                        action("Eigenschaften", "info.circle", openProperties)
                        action("Oberfläche", "paintpalette") { workspace.showsSurfacePalette = true }
                    }
                    HStack(spacing: 6) {
                        if body.isNegative {
                            action(body.negativeGhostHidden ? "Einblenden" : "Ausblenden",
                                   body.negativeGhostHidden ? "eye" : "eye.slash") {
                                model.setNegativeGhostHidden(!body.negativeGhostHidden, body: index)
                            }
                        } else {
                            action(body.isHidden ? "Einblenden" : "Ausblenden", body.isHidden ? "eye" : "eye.slash") {
                                model.setHidden(!body.isHidden, body: index)
                            }
                        }
                        Button(role: .destructive) {
                            model.deleteSelected()
                        } label: {
                            Label("Löschen", systemImage: "trash")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .controlSize(.small)
                    }
                }
            }
            .padding(PaletteStyle.inset)
        }
        .frame(width: PaletteStyle.width)
        .frame(maxHeight: 520)
        .fixedSize(horizontal: false, vertical: true)
        .background(PaletteStyle.background)
        .clipShape(RoundedRectangle(cornerRadius: PaletteStyle.radius, style: .continuous))
    }

    /// Build 139 (Kai): Einstellungen des Negativteils – Spiel, Wirkt auf, Fest anwenden
    @ViewBuilder
    private func negativeOptions(_ body: SceneBody) -> some View {
        let settings = body.negativeSettings ?? NegativeSettings()
        HStack {
            Text("Spiel").font(.callout)
            Spacer(minLength: 4)
            NumberField(title: "Spiel", value: settings.effectiveClearance, width: 64) { value in
                var changed = settings
                changed.clearance = max(0, value)
                model.setNegativeSettings(changed, body: index)
            }
        }
        Text("Rundum größer abziehen, z. B. 0,2 mm, damit ein Teil später hineinpasst (3D-Druck).")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        Picker("Wirkt auf", selection: Binding(get: { settings.targets == nil ? 0 : 1 }, set: { choice in
            var changed = settings
            changed.targets = choice == 0 ? nil : touchedBodyNames(body)
            model.setNegativeSettings(changed, body: index)
        })) {
            Text("Alle berührten").tag(0)
            Text("Nur bestimmte").tag(1)
        }
        .pickerStyle(.segmented)
        if let targets = settings.targets {
            let candidates = model.bodies.filter { !$0.isNegative && $0.effectiveStandardPart == nil }.map(\.name)
            ForEach(Array(Set(candidates)).sorted(), id: \.self) { name in
                Button {
                    var changed = settings
                    var list = targets
                    if let found = list.firstIndex(of: name) { list.remove(at: found) } else { list.append(name) }
                    changed.targets = list
                    model.setNegativeSettings(changed, body: index)
                } label: {
                    HStack {
                        Image(systemName: targets.contains(name) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(targets.contains(name) ? Color.red : Color.secondary)
                        Text(name).font(.callout).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        Button {
            model.applyNegativePermanently(index)
        } label: {
            Label("Fest anwenden", systemImage: "checkmark.seal")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .hoverTip("Fest anwenden", "Aussparungen bleiben dauerhaft, das Negativteil wird entfernt.")
    }

    /// Körper, die das Negativteil gerade berührt (Vorauswahl für „Nur bestimmte“)
    private func touchedBodyNames(_ negative: SceneBody) -> [String] {
        model.bodies.filter { !$0.isNegative && !$0.isHidden && ModelStore.boxesOverlap($0.shape, negative.shape) }
            .map(\.name)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).monospacedDigit()
        }
        .font(.caption)
    }

    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
