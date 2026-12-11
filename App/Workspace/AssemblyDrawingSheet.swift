import SwiftUI
import simd

// Build 142 (Kai, Idee von extrudo): Baugruppenzeichnung. Isometrie aller sichtbaren Körper (wahlweise als
// Explosion), Positionsnummern (Ballons) mit Hinweislinie an jedem Teil, Stückliste (Pos., Menge, Benennung,
// Abmessungen) und Schriftfeld auf A3 quer; Teilen als PDF. Gleiche Teile (gleiches Volumen und gleiche Maße)
// bekommen eine gemeinsame Position mit Stückzahl.

struct AssemblyItem: Identifiable {
    var id: Int { position }
    var position: Int
    var count: Int
    var name: String
    var size: String
    var members: [Int]
    /// Build 143: Werkstoff und Masse je Stück
    var material = ""
    var mass = 0.0
}

/// Gerechnete Zeichnung (in mm in der Ansichtsebene)
struct AssemblyLayout {
    var visible: [Double] = []
    var hidden: [Double] = []
    /// Je Position: Punkt am Teil (Ansichtsebene)
    var anchors: [Int: SIMD2<Double>] = [:]
    var items: [AssemblyItem] = []
}

enum AssemblyDrawing {
    static let width = 420.0
    static let height = 297.0

    /// Positionen der Stückliste: gleiche Teile zusammengefasst, nach erstem Auftreten nummeriert
    @MainActor static func items(_ model: ModelStore) -> [AssemblyItem] {
        var result: [AssemblyItem] = []
        var keys: [String] = []
        for index in model.bodies.indices where !model.bodies[index].isHidden && !model.bodies[index].isNegative {
            let shape = model.bodies[index].shape
            let box = shape.boundingBox?.map(\.doubleValue) ?? []
            let dims: [Double] = box.count == 6 ? [box[3] - box[0], box[4] - box[1], box[5] - box[2]] : []
            let sorted = dims.sorted(by: >)
            let key = "\((shape.volume * 10).rounded())|" + sorted.map { "\(($0 * 10).rounded())" }.joined(separator: "|")
            let n = { (v: Double) in v.formatted(.number.precision(.fractionLength(0...1))) }
            if let k = keys.firstIndex(of: key) {
                result[k].count += 1
                result[k].members.append(index)
            } else {
                keys.append(key)
                let material = model.weighingMaterial(ofBody: index)
                result.append(AssemblyItem(position: result.count + 1, count: 1, name: baseName(model.bodies[index].name),
                                           size: dims.count == 3 ? "\(n(dims[0]))×\(n(dims[1]))×\(n(dims[2]))" : "",
                                           members: [index],
                                           material: model.bodies[index].bodyMaterial?.name ?? "\(material.name) (Std.)",
                                           mass: shape.volume / 1000 * material.density))
            }
        }
        return result
    }

    /// „Rohr – 3“, „Teil 12“, „Körper 2.3“ → Grundname
    static func baseName(_ name: String) -> String {
        var text = name
        if let range = text.range(of: #"\s*[–-]\s*\d+$"#, options: .regularExpression) { text.removeSubrange(range) }
        if let range = text.range(of: #"\s*\(Kopie.*\)$"#, options: .regularExpression) { text.removeSubrange(range) }
        if let range = text.range(of: #"(\.\d+)+$"#, options: .regularExpression) { text.removeSubrange(range) }
        if let range = text.range(of: #"\s+\d+$"#, options: .regularExpression) { text.removeSubrange(range) }
        return text.isEmpty ? name : text
    }

    /// Ansicht rechnen (Verdeckung, exakt). Läuft im Hintergrund.
    static func compute(shapes: [PCKShape], items: [AssemblyItem], offsets: [Int: SIMD3<Double>],
                        centers: [Int: SIMD3<Double>]) -> AssemblyLayout {
        var layout = AssemblyLayout(items: items)
        let view = DrawingView.iso
        if let data = PCKShape.hiddenLineView(shapes, toEye: view.toEye, xAxis: view.xAxis, deflection: 0.05),
           data.count == 2 {
            layout.visible = data[0].withUnsafeBytes { Array($0.bindMemory(to: Double.self)) }
            layout.hidden = data[1].withUnsafeBytes { Array($0.bindMemory(to: Double.self)) }
        }
        for item in items {
            guard let member = item.members.first, let center = centers[member] else { continue }
            let p = center + (offsets[member] ?? .zero)
            layout.anchors[item.position] = SIMD2(simd_dot(p, view.xAxis), simd_dot(p, view.yAxis))
        }
        return layout
    }

    // MARK: Zeichnen (Koordinaten in mm, Ursprung oben links)

    static func draw(_ layout: AssemblyLayout, in context: CGContext, scale k: CGFloat, title: String, explode: Bool) {
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: CGFloat(x) * k, y: CGFloat(y) * k) }
        func text(_ string: String, at point: CGPoint, font: UIFont, center: Bool, maxWidth: CGFloat? = nil) {
            UIGraphicsPushContext(context)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
            var size = (string as NSString).size(withAttributes: attributes)
            var shown = string
            if let maxWidth, size.width > maxWidth {
                while shown.count > 1, (shown + "…" as NSString).size(withAttributes: attributes).width > maxWidth {
                    shown.removeLast()
                }
                shown += "…"
                size = (shown as NSString).size(withAttributes: attributes)
            }
            let origin = CGPoint(x: center ? point.x - size.width / 2 : point.x, y: point.y - size.height / 2)
            (shown as NSString).draw(at: origin, withAttributes: attributes)
            UIGraphicsPopContext()
        }
        context.setFillColor(UIColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width) * k, height: CGFloat(height) * k))
        context.setFillColor(UIColor.black.cgColor)
        context.setStrokeColor(UIColor.black.cgColor)
        context.setLineCap(.round)

        // Rahmen
        let frame = CGRect(origin: pt(20, 10), size: CGSize(width: 390 * k, height: 277 * k))
        context.setLineWidth(0.7 * k)
        context.stroke(frame)

        // Stückliste rechts oben, Schriftfeld rechts unten
        let tableX = 410.0 - 150
        let rowHeight = 6.0
        let titleTop = 287.0 - 30
        let maxRows = Int((titleTop - 10 - 12) / rowHeight) - 1
        let rows = Array(layout.items.prefix(maxRows))
        let tableBottom = 10 + rowHeight * Double(rows.count + 1)

        // Ansicht in die freie Fläche links einpassen
        let area = CGRect(x: 26, y: 16, width: tableX - 26 - 30, height: 287 - 16 - 10)
        var lo = SIMD2<Double>(repeating: .infinity), hi = SIMD2<Double>(repeating: -.infinity)
        var k2 = 0
        while k2 + 1 < layout.visible.count {
            let p = SIMD2(layout.visible[k2], layout.visible[k2 + 1])
            lo = simd_min(lo, p); hi = simd_max(hi, p)
            k2 += 2
        }
        if lo.x > hi.x { lo = .zero; hi = SIMD2(1, 1) }
        let sizeX = max(hi.x - lo.x, 1e-3), sizeY = max(hi.y - lo.y, 1e-3)
        let fit = min((Double(area.width) - 40) / sizeX, (Double(area.height) - 40) / sizeY)
        let viewCenter = SIMD2(Double(area.midX), Double(area.midY))
        let mid = (lo + hi) / 2
        func map(_ p: SIMD2<Double>) -> SIMD2<Double> {
            SIMD2(viewCenter.x + (p.x - mid.x) * fit, viewCenter.y - (p.y - mid.y) * fit)
        }
        func lines(_ data: [Double], width lineWidth: Double, dash: Bool) {
            context.setLineWidth(CGFloat(lineWidth) * k)
            context.setLineDash(phase: 0, lengths: dash ? [2 * k, 1.2 * k] : [])
            context.beginPath()
            var i = 0
            while i + 3 < data.count {
                let a = map(SIMD2(data[i], data[i + 1])), b = map(SIMD2(data[i + 2], data[i + 3]))
                context.move(to: pt(a.x, a.y))
                context.addLine(to: pt(b.x, b.y))
                i += 4
            }
            context.strokePath()
            context.setLineDash(phase: 0, lengths: [])
        }
        lines(layout.hidden, width: 0.18, dash: true)
        lines(layout.visible, width: 0.35, dash: false)

        // Ballons: radial nach außen, außerhalb des Bilds
        let radius = 4.0
        let ring = SIMD2(Double(area.width) / 2 - radius - 2, Double(area.height) / 2 - radius - 2)
        var placed: [SIMD2<Double>] = []
        let font = UIFont.systemFont(ofSize: 3.2 * k, weight: .semibold)
        for item in layout.items {
            guard let anchor = layout.anchors[item.position] else { continue }
            let a = map(anchor)
            var direction = a - viewCenter
            if simd_length(direction) < 1e-6 { direction = SIMD2(0, -1) }
            direction = simd_normalize(direction)
            // Schnittpunkt der Richtung mit der Ellipse um die Fläche
            let t = 1 / sqrt(pow(direction.x / ring.x, 2) + pow(direction.y / ring.y, 2))
            var b = viewCenter + direction * t
            // Überlappungen vermeiden: entlang des Rands weiterrücken
            var tries = 0
            while placed.contains(where: { simd_distance($0, b) < radius * 2.3 }), tries < 40 {
                let angle = atan2(b.y - viewCenter.y, b.x - viewCenter.x) + 0.06
                b = viewCenter + SIMD2(cos(angle) * ring.x, sin(angle) * ring.y)
                tries += 1
            }
            placed.append(b)
            context.setLineWidth(0.25 * k)
            let toward = simd_normalize(a - b)
            context.beginPath()
            context.move(to: pt(b.x + toward.x * radius, b.y + toward.y * radius))
            context.addLine(to: pt(a.x, a.y))
            context.strokePath()
            context.fillEllipse(in: CGRect(origin: pt(a.x - 0.6, a.y - 0.6), size: CGSize(width: 1.2 * k, height: 1.2 * k)))
            context.setFillColor(UIColor.white.cgColor)
            let circle = CGRect(origin: pt(b.x - radius, b.y - radius), size: CGSize(width: CGFloat(2 * radius) * k, height: CGFloat(2 * radius) * k))
            context.fillEllipse(in: circle)
            context.setFillColor(UIColor.black.cgColor)
            context.setLineWidth(0.35 * k)
            context.strokeEllipse(in: circle)
            text("\(item.position)", at: pt(b.x, b.y), font: font, center: true)
        }

        // Stückliste
        context.setLineWidth(0.35 * k)
        let columns: [(String, Double)] = [("Pos.", 9), ("Menge", 11), ("Benennung", 50), ("Abmessungen (mm)", 38),
                                           ("Werkstoff", 22), ("Masse", 20)]
        let small = UIFont.systemFont(ofSize: 2.6 * k)
        let bold = UIFont.systemFont(ofSize: 2.6 * k, weight: .semibold)
        var y = 10.0
        func row(_ values: [String], font: UIFont) {
            var x = tableX
            for (index, column) in columns.enumerated() {
                context.stroke(CGRect(origin: pt(x, y), size: CGSize(width: CGFloat(column.1) * k, height: CGFloat(rowHeight) * k)))
                text(values[index], at: pt(x + 1.5, y + rowHeight / 2), font: font, center: false, maxWidth: CGFloat(column.1 - 3) * k)
                x += column.1
            }
            y += rowHeight
        }
        row(columns.map(\.0), font: bold)
        func weight(_ g: Double) -> String {
            g >= 1000 ? String(format: "%.2f kg", g / 1000) : String(format: "%.0f g", g)
        }
        for item in rows {
            row(["\(item.position)", "\(item.count)", item.name, item.size, item.material, weight(item.mass)], font: small)
        }
        if layout.items.count > rows.count {
            text("… \(layout.items.count - rows.count) weitere Positionen", at: pt(tableX + 1.5, tableBottom + 3),
                 font: small, center: false)
        }

        // Schriftfeld
        let title1 = CGRect(origin: pt(tableX, titleTop), size: CGSize(width: 150 * k, height: 30 * k))
        context.stroke(title1)
        context.stroke(CGRect(origin: pt(tableX, titleTop + 15), size: CGSize(width: 150 * k, height: 15 * k)))
        context.stroke(CGRect(origin: pt(tableX + 100, titleTop + 15), size: CGSize(width: 50 * k, height: 15 * k)))
        text(title, at: pt(tableX + 3, titleTop + 7.5), font: UIFont.systemFont(ofSize: 5 * k, weight: .bold), center: false,
             maxWidth: 144 * k)
        text(explode ? "Baugruppe · Explosionsdarstellung · Isometrie" : "Baugruppe · Isometrie",
             at: pt(tableX + 3, titleTop + 19), font: small, center: false)
        let total = layout.items.reduce(0) { $0 + $1.count }
        let totalMass = layout.items.reduce(0.0) { $0 + Double($1.count) * $1.mass }
        text("\(layout.items.count) Positionen · \(total) Teile · \(weight(totalMass)) gesamt", at: pt(tableX + 3, titleTop + 25),
             font: small, center: false)
        text(Date.now.formatted(date: .numeric, time: .omitted), at: pt(tableX + 103, titleTop + 19), font: small, center: false)
        text("A3 · PencilCAD", at: pt(tableX + 103, titleTop + 25), font: small, center: false)

    }

    static func pdf(_ layout: AssemblyLayout, title: String, explode: Bool) -> Data {
        let k: CGFloat = 72 / 25.4
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: CGFloat(width) * k, height: CGFloat(height) * k))
        return renderer.pdfData { context in
            context.beginPage()
            draw(layout, in: context.cgContext, scale: k, title: title, explode: explode)
        }
    }

    static func image(_ layout: AssemblyLayout, title: String, explode: Bool) -> UIImage {
        let k: CGFloat = 4
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: CGFloat(width) * k, height: CGFloat(height) * k), format: format)
        return renderer.image { context in
            draw(layout, in: context.cgContext, scale: k, title: title, explode: explode)
        }
    }
}

/// „Baugruppenzeichnung“: Vorschau, Explosion ein/aus und Abstand, Teilen als PDF
struct AssemblyDrawingSheet: View {
    @ObservedObject var model: ModelStore
    let projectName: String
    @Environment(\.dismiss) private var dismiss

    @State private var explode = true
    @State private var factor = 0.6
    @State private var layout: AssemblyLayout?
    @State private var preview: UIImage?
    @State private var working = false
    @State private var pdfURL: URL?
    @State private var generation = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    if let preview {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    if working {
                        ProgressView("Ansicht wird berechnet …")
                            .padding()
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .aspectRatio(AssemblyDrawing.width / AssemblyDrawing.height, contentMode: .fit)
                HStack(spacing: 16) {
                    Toggle("Explosion", isOn: $explode)
                        .fixedSize()
                    Slider(value: $factor, in: 0.1...2) { editing in
                        if !editing { recompute() }
                    }
                    .disabled(!explode)
                    Text("\(Int((factor * 100).rounded())) %")
                        .font(.footnote.monospacedDigit())
                        .frame(width: 48)
                }
                if let layout, layout.items.count > 0 {
                    Text("\(layout.items.count) Positionen · gleiche Teile sind zusammengefasst")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle("Baugruppenzeichnung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fertig") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if let pdfURL {
                        ShareLink(item: pdfURL) {
                            Label("PDF teilen", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .onAppear { recompute() }
            .onChange(of: explode) { recompute() }
        }
    }

    private func recompute() {
        guard PCKShape.kernelAvailable else { return }
        generation += 1
        let current = generation
        working = true
        let items = AssemblyDrawing.items(model)
        let indices = items.flatMap(\.members).sorted()
        // Explosion wie in der Ansicht, mit eigenem Faktor
        var offsets: [Int: SIMD3<Double>] = [:]
        if explode {
            for (index, offset) in model.explodeOffsets(model.bodies, factor: factor) { offsets[index] = SIMD3<Double>(offset) }
        }
        var centers: [Int: SIMD3<Double>] = [:]
        var shapes: [PCKShape] = []
        for index in indices {
            let shape = model.bodies[index].shape
            if let b = shape.boundingBox?.map(\.doubleValue), b.count == 6 {
                centers[index] = SIMD3((b[0] + b[3]) / 2, (b[1] + b[4]) / 2, (b[2] + b[5]) / 2)
            }
            if let offset = offsets[index], let moved = shape.translated(by: offset) {
                shapes.append(moved)
            } else {
                shapes.append(shape)
            }
        }
        let title = projectName
        let exploding = explode
        Task.detached(priority: .userInitiated) {
            let result = AssemblyDrawing.compute(shapes: shapes, items: items, offsets: offsets, centers: centers)
            let image = AssemblyDrawing.image(result, title: title, explode: exploding)
            let data = AssemblyDrawing.pdf(result, title: title, explode: exploding)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(title) Baugruppe.pdf")
            try? data.write(to: url)
            await MainActor.run {
                guard current == generation else { return }
                layout = result
                preview = image
                pdfURL = url
                working = false
            }
        }
    }
}
