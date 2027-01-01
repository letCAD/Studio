import AppKit
import StudioCore
import SwiftUI

// The names of the sizes over the model, see SizeNames: a line to a surface each changes, and an arrow to pull. Anywhere else
// the mouse goes through to the model
struct NamesOverlay: View {
    @ObservedObject var names: SizeNames
    @State private var opened: (name: SizeNames.Drawn, choice: SizeNames.Choice)?  // as it was then: the name moves with its surface while the slider is dragged
    @State private var taken = false  // in this drag, so that it isn't again after Escape

    static let space = "model"

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for name in names.drawn { draw(name, in: context) }
            }
            .allowsHitTesting(false)
            ForEach(names.drawn) { name in
                if let arrow = name.arrow { grip(name.key, arrow) }
            }
            ForEach(names.drawn) { label($0) }
            if let (name, choice) = opened {
                Rectangle().fill(.clear).allowsHitTesting(false)
                    .frame(width: name.frame.width, height: name.frame.height)
                    .popover(isPresented: Binding(get: { opened != nil }, set: { if !$0 { opened = nil } })) {
                        ChangeSize(names: names, key: name.key, name: name.name, choice: choice) { opened = nil }
                    }
                    .id(name.key)
                    .offset(x: name.frame.minX, y: name.frame.minY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }

    private func isOn(_ key: String) -> Bool { (names.pulling ?? names.pointed ?? opened?.name.key) == key }
    // with one pointed at, the others step back
    private func strength(_ name: SizeNames.Drawn) -> Double {
        isOn(name.key) ? 1 : (names.pulling ?? names.pointed) != nil ? 0.25 : name.behind ? 0.55 : 1
    }

    private func color(_ name: SizeNames.Drawn) -> Color {
        if isOn(name.key) { return Theme.pink }
        return name.kind == .need ? Theme.good : name.tint.map { Theme.readable($0, by: 0.2) } ?? Theme.side
    }

    private func draw(_ name: SizeNames.Drawn, in context: GraphicsContext) {
        var context = context
        context.opacity = strength(name)
        let color = GraphicsContext.Shading.color(color(name)), edge = GraphicsContext.Shading.color(Theme.bg.opacity(0.8))
        func path(_ lines: [[CGPoint]], closed: Bool = false) -> Path {
            Path { path in
                for line in lines { path.addLines(line); if closed { path.closeSubpath() } }
            }
        }
        // each with an edge, to be seen over a part of the same colour
        let line = path([[name.from, name.to]]), dash: [CGFloat] = name.behind ? [3, 3] : []
        context.stroke(line, with: .color(Theme.bg.opacity(0.4)), lineWidth: 3)
        context.stroke(line, with: color, style: StrokeStyle(lineWidth: isOn(name.key) ? 1.6 : 1, dash: dash))
        let dot = Path(ellipseIn: CGRect(x: name.to.x - 3, y: name.to.y - 3, width: 6, height: 6))
        context.fill(dot, with: color)
        context.stroke(dot, with: .color(Theme.bg), lineWidth: 1)
        guard let arrow = name.arrow else { return }
        let round = { (width: CGFloat) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        context.stroke(path(arrow.ends), with: color, lineWidth: 1)
        context.stroke(path(arrow.lines), with: edge, style: round(4.5))
        context.stroke(path(arrow.heads, closed: true), with: edge, style: round(2))
        context.stroke(path(arrow.lines), with: color, style: round(2.5))
        context.fill(path(arrow.heads, closed: true), with: color)
    }

    private func grip(_ key: String, _ arrow: SizeNames.Arrow) -> some View {
        let reach = Path { $0.addLines([arrow.from, arrow.to]) }.strokedPath(StrokeStyle(lineWidth: 20, lineCap: .round))
        return Rectangle().fill(.clear)  // not Color.clear: that goes under the window's toolbar too, and is taken as far off as that is high
            .contentShape(reach)
            .onContinuousHover(coordinateSpace: .named(Self.space)) { hover in
                if case .active(let at) = hover, reach.contains(at) {
                    names.point(key)
                    (names.pulling == nil ? NSCursor.openHand : .closedHand).set()
                } else if names.pointed == key {
                    names.point(nil)
                    NSCursor.arrow.set()
                }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
                .onChanged { drag in
                    if names.pulling == nil, !taken { (taken, _) = (true, names.take(key, at: drag.startLocation)) }
                    if names.pulling == key { names.pull(to: drag.location, fine: NSEvent.modifierFlags.contains(.shift)) }
                }
                .onEnded { _ in taken = false; names.letGo() })
    }

    private func label(_ name: SizeNames.Drawn) -> some View {
        let on = isOn(name.key), own = name.kind == .constant
        return Button {
            if let choice = names.open(name.key) { opened = (name, choice) }
        } label: {
            (Text(name.name).fontWeight(.medium).foregroundColor(own ? Theme.text : name.kind == .need ? Theme.good : name.tint.map { Theme.readable($0, by: 0.45) } ?? Theme.side)
                + Text(" = \(name.value)").foregroundColor(Theme.dim))
                .font(.system(size: 12).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .frame(width: name.frame.width, height: name.frame.height)
                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(own && !on ? Theme.line : color(name)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(strength(name))
        .onHover { over in if over { names.point(name.key) } else if names.pointed == name.key { names.point(nil) } }
        .help(name.kind == .need ? "Requirement. Point at it to see all it changes, click to see it in the code"
              : "\(own ? "Constant" : "Variable"). Point at it to see all it changes, click to change it")
        .offset(x: name.frame.minX, y: name.frame.minY)
    }
}

// a size changed beside its name: typed, slid, or picked where it has only some values. Escape takes back what was slid
private struct ChangeSize: View {
    let names: SizeNames
    let key, name: String
    let choice: SizeNames.Choice  // as it was when this opened
    let close: () -> Void
    @State private var text = ""
    @State private var slid = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch choice {
            case .list(let all, let now):
                ForEach(all, id: \.value) { one in
                    Button { names.change(key, to: one.value); close() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).opacity(one.value == now ? 1 : 0)
                            Text(one.name)
                            Spacer(minLength: 12)
                        }
                        .frame(height: 24)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            case .number(let was):
                HStack(spacing: 6) {
                    Text(name).foregroundStyle(Theme.dim)
                    TextField("", text: $text).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 80)
                        .focused($typing)
                        .onSubmit {
                            guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value.isFinite else { return NSSound.beep() }
                            names.change(key, to: value)
                            close()
                        }
                }
                if let size = names.slider(key) {
                    HStack(spacing: 8) {
                        Text(numberText(size.min))
                        WebSlider(value: Binding(get: { Double(text.replacingOccurrences(of: ",", with: ".")) ?? was }, set: { new in
                            guard slid else { return }
                            let step = size.whole == true ? 1 : size.max - size.min > 20 ? 0.1 : 0.05
                            let next = numberText(min(max((new / step).rounded() * step, size.min), size.max))
                            guard next != text, let value = Double(next) else { return }  // 60.8, not 60.800000000000004
                            text = next
                            names.slide(key, to: value)
                        }), range: size.min...max(size.max, size.min + 0.001), fill: names.tint(key)) { held in
                            slid = names.hold(held) || slid
                            if !held { typing = true }  // for Return and Escape
                        }
                            .frame(width: 180)
                        Text(numberText(size.max))
                    }
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.dim)
                    .padding(.top, 4)
                }
            }
        }
        .font(Theme.small)
        .fixedSize()  // a popover makes its texts as narrow as they go
        .padding(10)
        .onAppear {
            if case .number(let now) = choice { (text, typing) = (numberText(now), true) }
        }
        .onExitCommand {
            if slid, case .number(let was) = choice { names.change(key, to: was) }
            close()
        }
    }
}

// where the panels are, for the names to stay clear of them
struct PanelFrames: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

extension View {
    func besideNames() -> some View {
        background(GeometryReader { Color.clear.preference(key: PanelFrames.self, value: [$0.frame(in: .named(NamesOverlay.space))].filter { $0.height > 1 }) })
    }
}
