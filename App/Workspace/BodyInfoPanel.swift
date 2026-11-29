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
                         ? "Wird von jedem Körper abgezogen, den es berührt – auch von später gezeichneten. Ausschalten "
                           + "macht es wieder zu einem normalen Körper (bereits ausgeschnittene Stellen bleiben)."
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
