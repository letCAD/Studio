import StudioCore
import SwiftUI

// a 2D sketch in place of the model: its lines with their names, sizes and rules, and what they are in a list beside it
struct FlatView: View {
    @ObservedObject var flat: FlatTool
    var below: CGFloat = 0  // the button that brings the left panel back
    static let parts: CGFloat = 352  // room for the list of parts, when that stays

    private static let side = Theme.color(0x1d4ed8, 0x7db3ff), free = Theme.color(0xc2410c, 0xfb923c), rule = Theme.color(0x15803d, 0x4ade80), axis = Theme.color(0xa1a1aa, 0x63636b)

    var body: some View {
        if flat.isOpen {
            GeometryReader { all in
                HStack(spacing: 0) {
                    if flat.isBeside { Color.clear.frame(width: Self.parts) } else { list.padding(.top, below).overlay(alignment: .trailing) { Rectangle().fill(Theme.line).frame(width: 1) } }
                    VStack(spacing: 0) {
                        header
                        GeometryReader { picture($0.size) }.clipped()
                    }
                    if flat.isBeside, all.size.width > 860 { list.overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) } }
                }
            }
            .background(Theme.bg)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            let choices = flat.choices
            if choices.count > 1 {
                Picker("Sketch", selection: Binding { flat.choice } set: { flat.choose($0) }) { ForEach(choices, id: \.id) { Text($0.label).tag($0.id) } }
                    .labelsHidden().frame(maxWidth: 280)
            } else if let one = choices.first { Text(one.label).font(Theme.font).fontWeight(.semibold).lineLimit(1) }
            if let summary = flat.sketch?.summary {
                Text(summary.text).font(Theme.small).fontWeight(.medium).fixedSize()
                    .foregroundStyle(summary.kind == .decided ? Self.rule : summary.kind == .broken ? Theme.bad : summary.kind == .plain ? Theme.dim : Self.free)
            }
            Spacer(minLength: 0)
            Button("Fit") { flat.window = nil; flat.objectWillChange.send() }.buttonStyle(WebButton(height: 28)).fixedSize().help("Fit the sketch in the view")
            Button("3D model") { flat.close() }.buttonStyle(WebButton(height: 28)).fixedSize().help("Back to the model (Esc)")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    // MARK: - the drawing

    private static func font(_ isBold: Bool = false) -> Font { .system(size: 12, weight: isBold ? .semibold : .regular).monospacedDigit() }
    private static let measured = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private static func wide(_ text: String) -> Double { (text as NSString).size(withAttributes: [.font: measured]).width }

    private func color(_ kind: FlatSketch.Kind, else other: Color) -> Color { kind == .broken ? Theme.bad : kind == .free ? Self.free : other }
    private func color(_ state: FlatSketch.Rule.State) -> Color { state == .holds ? Self.rule : state == .twice ? Self.free : Theme.bad }

    // the sketch stays where it is while its sizes change, so the window goes back to the tool
    private func layout(_ sketch: FlatSketch, _ size: CGSize) -> FlatSketchLayout {
        let sizes = flat.sizes, typing = flat.typing
        let isOver = typing.map { FlatSketchLayout.edit($0.side, sizes[$0.side]) == $0 } ?? false  // the field takes the label's place, or goes under a sum
        let made = FlatSketchLayout(sketch, sizes: sizes, in: .init(size.width, size.height), was: flat.window, lit: flat.lit, picked: flat.picked, without: isOver ? typing?.side : nil, wide: Self.wide)
        flat.window = made.window
        return made
    }

    @ViewBuilder private func picture(_ size: CGSize) -> some View {
        if let sketch = flat.sketch, size.width > 40, size.height > 40 {
            let made = layout(sketch, size)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in draw(made, in: &context, size) }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let p) = phase {
                            let hit = made.hit(.init(p.x, p.y))
                            flat.light(hit)
                            (hit == nil ? NSCursor.arrow : .pointingHand).set()
                        } else { flat.light(nil) }
                    }
                    .gesture(SpatialTapGesture().onEnded { flat.click(made.hit(.init($0.location.x, $0.location.y))) })
                    .accessibilityElement().accessibilityLabel("Sketch of \(sketch.sides.count) lines and arcs. \(sketch.summary.text)")
                if let typing = flat.typing { SizeField(flat: flat, name: typing.name).position(spot(typing.side, made, size)) }
            }
            .overlay(alignment: .top) {
                if let late = flat.late { Text(late).font(Theme.small).padding(.horizontal, 12).padding(.vertical, 6).background(.regularMaterial, in: Capsule()).padding(.top, 8) }
            }
            .overlay(alignment: .bottom) { Group { if let n = flat.point { PointFields(flat: flat, n: n).id(n) } else { offer } }.padding(12) }
        } else if let late = flat.late {
            VStack(spacing: 10) { ProgressView().controlSize(.small); Text(late).font(Theme.small).foregroundStyle(Theme.dim) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // where a size is typed: under its label, or on its side when that has none
    private func spot(_ side: Int, _ made: FlatSketchLayout, _ size: CGSize) -> CGPoint {
        let points = made.lines[side].points, middle = points.count == 2 ? (points[0] + points[1]) / 2 : points[points.count / 2], box = made.labels.first { $0.side == side }?.runs.last?.box
        let at = box.map { CGPoint(x: $0.x, y: $0.y + 34) } ?? CGPoint(x: middle.x, y: middle.y + 14)
        return CGPoint(x: min(max(at.x, 80), size.width - 80), y: min(max(at.y, 20), size.height - 20))
    }

    private func draw(_ made: FlatSketchLayout, in context: inout GraphicsContext, _ size: CGSize) {
        func path(_ all: [[SIMD2<Double>]], closed: Bool = false) -> Path {
            Path { p in for line in all { p.addLines(line.map { CGPoint(x: $0.x, y: $0.y) }); if closed { p.closeSubpath() } } }
        }
        func line(_ width: Double, _ dash: [CGFloat] = []) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash) }
        func rect(_ b: FlatSketchLayout.Box) -> CGRect { CGRect(x: b.x, y: b.y, width: b.width, height: b.height) }
        // on a little of the background, so that a line under it doesn't cross it out
        func write(_ text: String, _ box: FlatSketchLayout.Box, _ color: Color, bold: Bool) {
            context.fill(Path(roundedRect: rect(box).insetBy(dx: 0, dy: 1), cornerRadius: 3), with: .color(Theme.bg.opacity(0.8)))
            context.draw(Text(text).font(Self.font(bold)).foregroundColor(color), at: CGPoint(x: box.x, y: box.y + box.height / 2), anchor: .leading)
        }
        context.stroke(path(made.grid), with: .color(Theme.line), lineWidth: 1)
        context.stroke(path(made.axes), with: .color(Self.axis), lineWidth: 1)
        context.draw(Text(made.gridText).font(Self.font()).foregroundColor(Theme.dim), at: CGPoint(x: size.width - 12, y: 16), anchor: .trailing)
        context.fill(path(made.inside, closed: true), with: .color(Self.side.opacity(0.08)), style: FillStyle(eoFill: true))
        context.stroke(path(made.mirrored), with: .color(Self.side.opacity(0.6)), style: line(1.5, [5, 5]))
        for one in made.lines {
            if one.isPicked { context.stroke(path([one.points]), with: .color(Theme.tint.opacity(0.45)), style: line(9)) }
            context.stroke(path([one.points]), with: .color(color(one.state, else: Self.side)), style: line(one.isLit || one.isPicked ? 4 : 2.2))
        }
        for p in made.dots {
            let dot = Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
            context.fill(dot, with: .color(Theme.bg))
            context.stroke(dot, with: .color(Theme.label), lineWidth: 1.4)
        }
        for p in made.points {
            let isLit = p.isLit || flat.point == p.n, r = isLit ? 6.0 : 4.5, dot = Path(ellipseIn: CGRect(x: p.at.x - r, y: p.at.y - r, width: 2 * r, height: 2 * r)), color = p.isPlain ? Self.side : Theme.dim
            context.fill(dot, with: .color(isLit ? color : Theme.bg))
            context.stroke(dot, with: .color(color), lineWidth: 1.8)
        }
        for corner in made.corners {
            let color = color(corner.state).opacity(corner.isQuiet && !corner.isLit ? 0.55 : 1)
            context.stroke(path([corner.from]), with: .color(color.opacity(0.6)), style: line(1.4, [3, 3]))
            context.stroke(path(corner.lines), with: .color(color), style: line(corner.isLit ? 2.4 : 1.4))
            if let (text, box) = corner.text { write(text, box, color, bold: corner.isLit) }
        }
        for label in made.labels {
            for run in label.runs { write(run.text, run.box, color(label.state, else: run.style == .name ? Theme.text : run.style == .variable ? Self.side : Theme.dim), bold: label.isLit) }
        }
        for badge in made.badges {
            let box = Path(roundedRect: rect(badge.box), cornerRadius: 4), color = color(badge.state)
            context.fill(box, with: .color(badge.isLit ? color : Theme.bg))
            context.stroke(box, with: .color(color.opacity(badge.isLit ? 1 : 0.35)), lineWidth: 1)
            context.stroke(Glyph(kind: badge.kind).path(in: rect(badge.box).insetBy(dx: 2, dy: 2)), with: .color(badge.isLit ? Theme.bg : color), style: line(1.4))
        }
    }

    // MARK: - the rules to add

    @ViewBuilder private var offer: some View {
        if let (choices, says, isBad) = flat.offer, let sketch = flat.sketch {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(flat.picked.map { sketch.sides[$0].name }.joined(separator: " and ")).font(Theme.small).fontWeight(.semibold).fixedSize().padding(.trailing, 4)
                    ForEach(choices, id: \.title) { choice in
                        Button { flat.add(choice) } label: {
                            HStack(spacing: 5) {
                                if let kind = choice.kind { Glyph(kind: kind).stroke(Self.rule, style: StrokeStyle(lineWidth: 1.4, lineCap: .round)).frame(width: 12, height: 12) }
                                Text(choice.title)
                            }
                        }
                        .buttonStyle(WebButton(height: 26)).fixedSize().disabled(choice.isThere || flat.isAdding).opacity(choice.isThere || flat.isAdding ? 0.45 : 1)
                        .help(choice.isThere ? "It has this rule already" : choice.code)
                    }
                    Button { flat.pick(nil) } label: { Image(systemName: "xmark").font(.system(size: 10)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help("Pick nothing").accessibilityLabel("Pick nothing")
                }
                if !says.isEmpty { Text(says).font(Theme.tiny).foregroundStyle(isBad ? Theme.bad : Theme.dim) }
            }
            .panel()
        }
    }

    // MARK: - the list

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if let sketch = flat.sketch {
                    ForEach(sketch.notes, id: \.self) { Text($0).font(Theme.small).foregroundStyle(Theme.label).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8) }
                    if !sketch.points.isEmpty {
                        title("Points")
                        ForEach(sketch.points.indices, id: \.self) { point(sketch.points[$0], $0) }
                        Spacer().frame(height: 10)
                    }
                    title("Lines and arcs")
                    ForEach(sketch.sides.indices, id: \.self) { side(sketch, $0) }
                    if !sketch.rules.isEmpty {
                        title("Rules").padding(.top, 10)
                        ForEach(sketch.rules.indices, id: \.self) { rule(sketch, $0) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }
        .frame(width: 250)
    }

    private func title(_ text: String) -> some View { Text(text.uppercased()).font(.system(size: 11, weight: .medium)).kerning(0.6).foregroundStyle(Theme.dim).padding(.bottom, 2) }

    private func row(isLit: Bool, _ hit: FlatSketchLayout.Hit, _ content: some View) -> some View {
        content.font(Theme.small).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).padding(.vertical, 4)
            .background(isLit ? Theme.muted : .clear, in: RoundedRectangle(cornerRadius: 5)).contentShape(Rectangle())
            .onHover { flat.light($0 ? hit : nil) }
            .onTapGesture { flat.click(hit) }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    // blue: a number that can be changed here
    private func point(_ p: OutlinePoint, _ n: Int) -> some View {
        row(isLit: flat.lit.point == n || flat.point == n, .point(n), HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(n + 1)").foregroundStyle(Theme.dim).frame(width: 16, alignment: .leading)
            p.parts.enumerated().reduce(Text("")) { all, one in
                all + Text(one.offset == 0 ? "" : one.element.name == "r" ? "  r " : ", ").foregroundColor(Theme.dim) + Text(one.element.text).foregroundColor(one.element.column == nil ? Theme.dim : Self.side)
            }
            .monospacedDigit().fixedSize(horizontal: false, vertical: true)
        })
    }

    private func side(_ sketch: FlatSketch, _ i: Int) -> some View {
        let side = sketch.sides[i], names = flat.sizes.indices.contains(i) ? flat.sizes[i]?.text ?? "" : ""
        let isRound = !side.isStraight && !side.isCurve, angle = isRound && !side.isCircle ? ", \(FlatSketch.digits(abs(side.curvature * side.length) * 180 / .pi))°" : ""
        return row(isLit: flat.lit.sides.contains(i) || flat.picked.contains(i), .side(i), VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(side.name).foregroundStyle(sketch.state(of: i) == .broken ? Theme.bad : Theme.text)
                Spacer(minLength: 4)
                if !names.isEmpty { Text(names).foregroundStyle(Self.side).lineLimit(1).truncationMode(.tail); Text("=").foregroundStyle(Theme.dim) }
                Text(side.sizeText + (isRound ? angle : " mm")).monospacedDigit().fixedSize()
            }
            if !side.open.isEmpty { Text("free: \(side.open.joined(separator: ", "))").font(Theme.tiny).foregroundStyle(Self.free) }
        })
    }

    private func rule(_ sketch: FlatSketch, _ i: Int) -> some View {
        let rule = sketch.rules[i], names = flat.read.flatMap { $0.rules.indices.contains(i) ? $0.rules[i]?.text : nil } ?? ""
        return row(isLit: flat.lit.rule == i, .look(i, rule: i), HStack(alignment: .firstTextBaseline, spacing: 6) {
            Group { if let kind = sketch.symbol(rule)?.kind { Glyph(kind: kind).stroke(color(rule.state), style: StrokeStyle(lineWidth: 1.4, lineCap: .round)) } else { Color.clear } }.frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 1) {
                Text(rule.label).foregroundStyle(rule.state == .holds ? Theme.text : color(rule.state)).fixedSize(horizontal: false, vertical: true)
                if !names.isEmpty { Text(names).foregroundStyle(Self.side) }
                if rule.state != .holds { Text(rule.state == .twice ? "already decided, remove it" : "can’t hold").font(Theme.tiny).foregroundStyle(color(rule.state)) }
            }
        })
    }
}

// a size typed over the drawing: Return writes it, Escape leaves it
private struct SizeField: View {
    @ObservedObject var flat: FlatTool
    let name: String?
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 5) {
            if let name { Text("\(name) =").foregroundStyle(Theme.side) }
            TextField("", text: $text).textFieldStyle(.roundedBorder).frame(width: 62).focused($isFocused)
                .onSubmit { flat.typed(text) }.onExitCommand { flat.leave() }.accessibilityLabel(name ?? "Size")
        }
        .font(Theme.small).padding(5).background(Theme.bg, in: RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line)).shadow(color: .black.opacity(0.2), radius: 6, y: 3)
        .fixedSize()
        .onAppear { text = flat.typedNow; DispatchQueue.main.async { isFocused = true } }
    }
}

// the numbers of a point of the code: Return or Tab writes one, and what is worked out is only shown
private struct PointFields: View {
    @ObservedObject var flat: FlatTool
    let n: Int
    @State private var texts: [Int: String] = [:]
    @FocusState private var focus: Int?

    var body: some View {
        if let sketch = flat.sketch, sketch.points.indices.contains(n) {
            let point = sketch.points[n]
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text("Point \(n + 1)").fontWeight(.semibold).fixedSize()
                    ForEach(point.parts.indices, id: \.self) { k in
                        let part = point.parts[k]
                        HStack(spacing: 5) {
                            if !part.name.isEmpty { Text(part.name).foregroundStyle(Theme.dim) }
                            if part.column == nil { Text(part.text).foregroundStyle(Theme.label).lineLimit(1) } else {
                                TextField("", text: Binding { texts[k] ?? part.text } set: { texts[k] = $0 }).textFieldStyle(.roundedBorder).frame(width: 62).focused($focus, equals: k)
                                    .onSubmit { write(k) }.onExitCommand { texts[k] = nil; flat.leave() }.accessibilityLabel(part.name)
                            }
                        }
                    }
                    Button { flat.leave() } label: { Image(systemName: "xmark").font(.system(size: 10)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help("Close").accessibilityLabel("Close")
                }
                if point.parts.contains(where: { $0.column == nil }) { Text("What the code works out is changed there").font(Theme.tiny).foregroundStyle(Theme.dim) }
            }
            .font(Theme.small).panel()
            .onChange(of: focus) { [focus] _ in if let focus { write(focus) } }
            .onAppear { DispatchQueue.main.async { focus = point.parts.firstIndex { $0.column != nil } } }
        }
    }

    private func write(_ k: Int) {
        if let text = texts[k] { flat.typed(text, part: k) }
        texts[k] = nil
    }
}

// the symbols of the rules, as other CAD programs draw them, in a square of 12
private struct Glyph: Shape {
    let kind: FlatSketch.Symbol.Kind

    func path(in rect: CGRect) -> Path {
        func line(_ p: inout Path, _ points: [(Double, Double)], closed: Bool = false) { p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }); if closed { p.closeSubpath() } }
        func ring(_ p: inout Path, _ x: Double, _ y: Double, _ r: Double) { p.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        return Path { p in
            switch kind {
            case .horizontal: line(&p, [(2, 6), (10, 6)])
            case .vertical: line(&p, [(6, 2), (6, 10)])
            case .parallel: line(&p, [(2.5, 10), (5.5, 2)]); line(&p, [(6.5, 10), (9.5, 2)])
            case .perpendicular: line(&p, [(2, 10), (10, 10)]); line(&p, [(6, 10), (6, 2.5)])
            case .tangent: line(&p, [(1.5, 10), (10.5, 10)]); ring(&p, 6, 6.5, 3.5)
            case .equal: line(&p, [(2.5, 4.3), (9.5, 4.3)]); line(&p, [(2.5, 7.7), (9.5, 7.7)])
            case .fixed: line(&p, [(6, 2), (2.8, 7.5), (9.2, 7.5)], closed: true); line(&p, [(1.5, 10), (10.5, 10)])
            // fixed one way and free the other: on wheels
            case .fixedY: line(&p, [(6, 1.8), (2.8, 6.6), (9.2, 6.6)], closed: true); ring(&p, 4.2, 9.3, 1.1); ring(&p, 7.8, 9.3, 1.1)
            case .fixedX: line(&p, [(10.2, 6), (5.4, 2.8), (5.4, 9.2)], closed: true); ring(&p, 2.7, 4.2, 1.1); ring(&p, 2.7, 7.8, 1.1)
            case .angle:
                line(&p, [(10.5, 10), (1.5, 10), (8, 2.5)])
                line(&p, (0...6).map { let a = Double($0) * .pi * 49 / 180 / 6; return (1.5 + 5.3 * cos(a), 10 - 5.3 * sin(a)) })
            }
        }
        .applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / 12, y: rect.height / 12))
    }
}
