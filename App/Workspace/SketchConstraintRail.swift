import SwiftUI

// Build 128 (Kai, nach Shapr3D): Bedingungen als schmale, immer sichtbare Spalte rechts neben dem Skizzenfenster –
// vorher zugeklappt unter dem Fenster und oft unten abgeschnitten. Was zur Auswahl passt, ist farbig; der Rest
// ausgegraut. Oben Bemaßen und Trennen, unten die Schalter „Bedingungen/Bemaßungen anzeigen“.

struct SketchConstraintRail: View {
    @ObservedObject var sketch: SketchController
    var maxHeight: CGFloat = 640

    static let width: CGFloat = 74

    private var kinds: [ConstraintKind] {
        ConstraintKind.allCases.filter { $0 != .lock && $0 != .dimension } + [.lock]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    cell(title: "Bemaßen", icon: ConstraintKind.dimension.systemImage, active: true,
                         pending: false, tip: ConstraintKind.dimension.selectionHint) {
                        if sketch.pendingAction != nil { sketch.cancelPending() }
                        sketch.tool = .select
                        sketch.notice = ConstraintKind.dimension.selectionHint
                    }
                    cell(title: "Trennen", icon: "link.badge.plus", active: true,
                         pending: sketch.pendingAction == .detach, tip: "Verbundene Punkte lösen.") {
                        sketch.start(.detach)
                    }
                    Divider().padding(.vertical, 4)
                    ForEach(kinds, id: \.self) { kind in
                        let pending = sketch.pendingAction == .constraint(kind)
                        cell(title: Self.shortTitle(kind), icon: kind.systemImage,
                             active: sketch.canApply(kind) || pending, pending: pending, tip: kind.selectionHint) {
                            sketch.start(.constraint(kind))
                        }
                    }
                    Divider().padding(.vertical, 4)
                    toggle("Bedingungen zeigen", icon: "tag", isOn: $sketch.showsConstraintBadges)
                    toggle("Maße zeigen", icon: "ruler", isOn: $sketch.showsDimensions)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
            }
            .frame(maxHeight: maxHeight)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: Self.width)
        .disabled(sketch.isChoosingPlane)
        .background(PaletteStyle.background)
        .clipShape(RoundedRectangle(cornerRadius: PaletteStyle.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: PaletteStyle.radius, style: .continuous)
                .strokeBorder(PaletteStyle.controlBorder, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .elevationShadow(.floating)
    }

    static func shortTitle(_ kind: ConstraintKind) -> String {
        switch kind {
        case .horizontalVertical: "Horiz./Vert."
        case .coincident: "Zusammen"
        case .equalAngle: "Gl. Winkel"
        case .symmetric: "Symmetrie"
        default: kind.rawValue
        }
    }

    private func cell(title: String, icon: String, active: Bool, pending: Bool, tip: String,
                      action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: PaletteStyle.controlRadius, style: .continuous)
        return Button(action: action) {
            VStack(spacing: 2) {
                glyph(icon, active: active)
                    .frame(height: 24)
                Text(title)
                    .font(.system(size: 9.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(active ? Color.primary : Color.secondary.opacity(0.7))
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(pending ? Color.accentColor.opacity(0.22) : Color.clear, in: shape)
            .overlay { if pending { shape.strokeBorder(Color.accentColor, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityAddTraits(pending ? .isSelected : [])
        .hoverTip(title, tip)
    }

    private func toggle(_ title: String, icon: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: isOn.wrappedValue ? "eye" : "eye.slash")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isOn.wrappedValue ? Color.accentColor : Color.secondary)
                    .frame(height: 20)
                Text(title)
                    .font(.system(size: 8.5, weight: .medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn.wrappedValue ? "An" : "Aus")
    }

    @ViewBuilder private func glyph(_ icon: String, active: Bool) -> some View {
        if ToolIcon.isCustom(icon) {
            ToolIcon(icon, size: 22)
                .saturation(active ? 1 : 0)
                .opacity(active ? 1 : 0.4)
        } else {
            Image(systemName: icon)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.primary.opacity(0.35))
        }
    }
}
