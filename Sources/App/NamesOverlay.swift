import AppKit
import StudioCore
import SwiftUI

// The names of the sizes over the model, see SizeNames: a line to a surface each changes, and an arrow to pull. Anywhere else
// the mouse goes through to the model
struct NamesOverlay: View {
    @ObservedObject var names: SizeNames
    @State private var opened: String?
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }

    private func isOn(_ key: String) -> Bool { (names.pulling ?? names.pointed ?? opened) == key }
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
        return Color.clear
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
            switch names.open(name.key) {
            case .number, .list: opened = name.key
            case nil: break
            }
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
        .popover(isPresented: Binding(get: { opened == name.key }, set: { if !$0, opened == name.key { opened = nil } })) {
            ChangeSize(names: names, key: name.key, name: name.name) { opened = nil }
        }
        .help(name.kind == .need ? "Requirement. Point at it to see all it changes, click to see it in the code"
              : "\(own ? "Constant" : "Variable"). Point at it to see all it changes, click to change it")
        .offset(x: name.frame.minX, y: name.frame.minY)
    }
}

// a size changed beside its name: typed, or picked where it has only some values
private struct ChangeSize: View {
    let names: SizeNames
    let key, name: String
    let close: () -> Void
    @State private var choice: SizeNames.Choice?
    @State private var text = ""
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
            case .number:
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
            case nil: EmptyView()
            }
        }
        .font(Theme.small)
        .padding(10)
        .onAppear {
            choice = names.open(key)
            if case .number(let now) = choice { (text, typing) = (numberText(now), true) }
        }
        .onExitCommand(perform: close)
    }
}

// which sizes are named, among the tools
struct NamesSwitches: View {
    @ObservedObject var names: SizeNames

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Names").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.label)
                Spacer()
                button("Variables", $names.variables, .variable, "Name the sizes that have a slider on the model")
                button("Constants", $names.constants, .constant, "Name the numbers your code keeps in a let on the model")
            }
            if names.on, names.hasAdvanced {
                Toggle("Advanced sizes too", isOn: $names.advanced).toggleStyle(WebSwitch())
            }
            if let note = names.note { Text(note).font(Theme.tiny).foregroundStyle(Theme.dim) }
        }
    }

    private func button(_ title: String, _ on: Binding<Bool>, _ kind: SizeNames.Kind, _ help: String) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            HStack(spacing: 5) {
                Text(kind == .variable ? "x" : "π").font(.system(size: 14, design: .serif).italic())
                Text(title).font(Theme.small)
            }
            .opacity(names.finding.contains(kind) ? 0.5 : 1)  // still looking for some of them
            .padding(.horizontal, 10)
            .frame(height: 26)
            .foregroundStyle(on.wrappedValue ? Theme.accent : Theme.dim)
            .background(on.wrappedValue ? Theme.accentSoft : Theme.muted, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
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
