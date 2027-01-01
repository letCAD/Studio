import AppKit
import simd
import SwiftUI

// An icon of the browser viewer, the same SVG shapes as in its index.html, 16 points square. Those with class="slice" are yellow
struct WebIcon: View {
    let shapes: String
    var width = 1.1  // of its lines
    var box = 16  // it is drawn in
    private static var images: [String: NSImage] = [:]

    var body: some View {
        let all = shapes.components(separatedBy: "/>").filter { !$0.isEmpty }.map { $0 + "/>" }
        ZStack {
            ForEach(Array(all.enumerated()), id: \.offset) { _, shape in
                if shape.contains("slice") {
                    image(shape, "fill='#000' fill-opacity='0.4'").foregroundStyle(Theme.tint)
                    image(shape, "fill='none' stroke='#000' stroke-width='1.2'").foregroundStyle(Theme.accent)
                } else {
                    image(shape, "fill='none' stroke='#000' stroke-width='\(width)' stroke-linecap='\(width > 1.2 ? "round" : "butt")'")
                }
            }
        }
        .frame(width: 18, height: 18)
    }

    private func image(_ shape: String, _ style: String) -> some View {
        let svg = "<svg xmlns='http://www.w3.org/2000/svg' width='18' height='18' viewBox='0 0 \(box) \(box)'><g stroke-linejoin='round' \(style)>\(shape)</g></svg>"
        let image = Self.images[svg] ?? NSImage(data: Data(svg.utf8)) ?? NSImage()
        Self.images[svg] = image
        return Image(nsImage: image).renderingMode(.template)
    }
}

// those of the menus, as in the browser's
extension WebIcon {
    static let isolate = #"<circle cx="8" cy="8" r="4.7"/><circle cx="8" cy="8" r="0.5"/><path d="M8 1.3v3.4M8 11.3v3.4M1.3 8h3.4M11.3 8h3.4"/>"#
    static let code = #"<path d="M5.5 4.5 2 8l3.5 3.5M10.5 4.5 14 8l-3.5 3.5"/>"#
    static let rename = #"<path d="M2.5 13.5 3.3 10.4 10.9 2.8a1.4 1.4 0 0 1 2 0l.3.3a1.4 1.4 0 0 1 0 2L5.6 12.7zM9.6 4.1l2.3 2.3"/>"#
    static let material = #"<path d="M8 2 14 5 8 8 2 5zM2 8l6 3 6-3M2 11l6 3 6-3"/>"#
    static let cube = #"<path d="M8 1.8 13.6 5v6L8 14.2 2.4 11V5zM2.4 5 8 8.2 13.6 5M8 8.2v6"/>"#
    static let cylinder = #"<ellipse cx="8" cy="3.9" rx="4.8" ry="2.1"/><path d="M3.2 3.9v8.2c0 1.2 2.1 2.1 4.8 2.1s4.8-.9 4.8-2.1V3.9"/>"#
    static let duplicate = #"<path d="M5.5 5.5h7a1 1 0 0 1 1 1v7a1 1 0 0 1-1 1h-7a1 1 0 0 1-1-1v-7a1 1 0 0 1 1-1zM2.5 10.5v-8a1 1 0 0 1 1-1h7M9 7.8v4.4M6.8 10h4.4"/>"#
    static let mirror = #"<path d="M8 1.5v13M5.8 4v8H1.8zM10.2 4v8h4z"/>"#
    static let repeated = #"<rect x="2" y="2" width="4.5" height="4.5" rx="1"/><rect x="9.5" y="2" width="4.5" height="4.5" rx="1"/><rect x="2" y="9.5" width="4.5" height="4.5" rx="1"/><rect x="9.5" y="9.5" width="4.5" height="4.5" rx="1"/>"#
    static let flask = #"<path d="M6 1.8h4M6.8 1.8v4.4L2.9 12.6a1.1 1.1 0 0 0 1 1.6h8.2a1.1 1.1 0 0 0 1-1.6L9.2 6.2V1.8M4.7 10h6.6"/>"#
    static let save = #"<path d="M8 10V2M5 4.8 8 1.8l3 3M2.5 9.5v3a1.2 1.2 0 0 0 1.2 1.2h8.6a1.2 1.2 0 0 0 1.2-1.2v-3"/>"#
    static let bin = #"<path d="M2.5 4.2h11M6 4.2V2.8a.8.8 0 0 1 .8-.8h2.4a.8.8 0 0 1 .8.8v1.4M4 4.2l.6 8.7a1.1 1.1 0 0 0 1.1 1h4.6a1.1 1.1 0 0 0 1.1-1l.6-8.7M6.7 7v4M9.3 7v4"/>"#
    static let copy = #"<path d="M5.5 5.5h7a1 1 0 0 1 1 1v7a1 1 0 0 1-1 1h-7a1 1 0 0 1-1-1v-7a1 1 0 0 1 1-1zM2.5 10.5v-8a1 1 0 0 1 1-1h7"/>"#
    static let up = #"<path d="M8 13.5v-11M3.8 6.7 8 2.5l4.2 4.2"/>"#
    static let down = #"<path d="M8 2.5v11M3.8 9.3 8 13.5l4.2-4.2"/>"#
    static let eye = #"<path d="M1.5 8S4 3.6 8 3.6 14.5 8 14.5 8 12 12.4 8 12.4 1.5 8 1.5 8z"/><circle cx="8" cy="8" r="1.9"/>"#

    // for a menu, which takes its colour and only draws a whole picture
    static func menu(_ shapes: String) -> NSImage {
        let image = NSImage(data: Data("<svg xmlns='http://www.w3.org/2000/svg' width='16' height='16' viewBox='0 0 16 16'><g fill='none' stroke='#000' stroke-width='1.3' stroke-linecap='round' stroke-linejoin='round'>\(shapes)</g></svg>".utf8)) ?? NSImage()
        image.isTemplate = true
        return image
    }
}

// a row of a menu with its icon
struct MenuButton: View {
    let title, icon: String
    let action: () -> Void
    init(_ title: String, _ icon: String, action: @escaping () -> Void) { (self.title, self.icon, self.action) = (title, icon, action) }

    var body: some View {
        Button(action: action) { Label { Text(title) } icon: { Image(nsImage: WebIcon.menu(icon)) } }.labelStyle(.titleAndIcon)
    }
}

extension WebIcon {
    static let model = WebIcon(shapes: #"<path d="M8 1.8 13.5 5v6L8 14.2 2.5 11V5zM2.5 5 8 8.2 13.5 5M8 8.2v6"/>"#, width: 1.3)
    static let plus = WebIcon(shapes: #"<path d="M8 3v10M3 8h10"/>"#, width: 1.4)
    static let folder = #"<path d="M1.8 12V4a1 1 0 0 1 1-1h3.4l1.6 1.8h5.4a1 1 0 0 1 1 1V12a1 1 0 0 1-1 1H2.8a1 1 0 0 1-1-1z"/>"#
    static let explode = WebIcon(shapes: #"<path d="M2.5 6.2V2.5h11v3.7zM2.5 13.5V9.8h11v3.7z"/><path class="slice" d="M2.5 9.8h11v3.7h-11z"/>"#)
    static let cut = WebIcon(shapes: #"<path d="M1.5 4.2 7.2 1 14.5 3.5 14.5 11.8 8.8 15 1.5 12.5z"/><path class="slice" d="M5.2 13.7 10.8 10.5 10.8 2.3 5.2 5.5z"/>"#)
    static let measure = WebIcon(shapes: #"<path class="slice" d="M10.8 1.5 14.5 5.2 5.2 14.5 1.5 10.8z"/><path d="M8.9 3.4l1.5 1.5M6.8 5.5l2.2 2.2M4.7 7.6l1.5 1.5"/>"#)
    static let sketch = WebIcon(shapes: #"<path class="slice" d="M4 4h5.2A2.8 2.8 0 0 1 12 6.8V12H4z"/><path d="M4 1.5v13M1.5 12h13M1.5 4h7.7A2.8 2.8 0 0 1 12 6.8v7.7"/>"#)
    static let push = WebIcon(shapes: #"<path class="slice" d="M2 9.5h12v4.5H2z"/><path d="M2 9.5h12v4.5H2zM8 9.5v-8M5.2 4.3 8 1.5l2.8 2.8"/>"#)
    static let hole = WebIcon(shapes: #"<path d="M2 2h12v12H2z"/><circle class="slice" cx="8" cy="8" r="3.2"/>"#)
    static let move = WebIcon(shapes: #"<path class="slice" d="M5.5 5.5h5v5h-5z"/><path d="M8 5.5V1.5M6.3 3.2 8 1.5l1.7 1.7M8 10.5v4M6.3 12.8 8 14.5l1.7-1.7M5.5 8h-4M3.2 6.3 1.5 8l1.7 1.7M10.5 8h4M12.8 6.3 14.5 8l-1.7 1.7"/>"#)
    static let variables = WebIcon(shapes: #"<path d="M3 5.3c1.7-1.6 2.8-.8 3.5 1.1l1.9 4.8c.7 1.8 1.9 2.3 4 .5M12.7 4.7c-1.9-.6-3.2.8-4.7 3.4s-2.8 4.4-4.7 3.7"/>"#, width: 1.5)
    static let constants = WebIcon(shapes: #"<path d="M2.4 6.2c.6-1.5 1.4-2 2.7-2h8.5M6.2 4.2c0 3.7-.4 6.3-2 8.3M10.4 4.2v6c0 1.8.8 2.4 2.5 2"/>"#, width: 1.5)
    static let export = WebIcon(shapes: #"<path class="slice" d="M8 1.8 11.4 5.2H4.6z"/><path d="M8 5.2v5.3M2.5 8.8v4.7h11V8.8"/>"#)
    static let flat = WebIcon(shapes: #"<path d="M3 13V4.5h5.5A4.5 4.5 0 0 1 13 9v4z"/><circle cx="3" cy="13" r="1.3"/><circle cx="3" cy="4.5" r="1.3"/><circle cx="13" cy="13" r="1.3"/>"#, width: 1.3)

    static func edge(_ kind: EdgeTool.Kind) -> WebIcon {
        switch kind {
        case .chamfer: return WebIcon(shapes: #"<path d="M2 14V2h6.5L14 7.5V14z"/><path class="slice" d="M8.5 2 14 7.5V2z"/>"#)
        case .fillet: return WebIcon(shapes: #"<path d="M2 14V2h5a7 7 0 0 1 7 7v5z"/><path class="slice" d="M7 2a7 7 0 0 1 7 7V2z"/>"#)
        case .hollow: return WebIcon(shapes: #"<path d="M2 2v12h12V2h-3v9H5V2z"/><path class="slice" d="M5 2h6v9H5z"/>"#)
        }
    }

    // a box cut across x, y or z
    static func cut(_ axis: Int) -> WebIcon {
        let slice = ["M5.2 13.7 10.8 10.5 10.8 2.3 5.2 5.5z", "M4.4 10.9 11.6 13.4 11.6 5.1 4.4 2.6z", "M1.5 8.4 8.8 10.8 14.5 7.6 7.2 5.2z"][axis]
        return WebIcon(shapes: #"<path d="M1.5 4.2 7.2 1 14.5 3.5 14.5 11.8 8.8 15 1.5 12.5z M8.8 6.7 1.5 4.2 M8.8 6.7 14.5 3.5 M8.8 6.7 8.8 15"/><path class="slice" d=""# + slice + #""/>"#)
    }
}

// The tools down the right side of the model, as in the browser: bars of icons, and beside them what explode and cut are set with
struct ToolBars: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var names: SizeNames
    @ObservedObject var edges: EdgeTool
    @ObservedObject var hole: HoleTool
    @ObservedObject var push: PushTool
    @ObservedObject var move: MoveTool
    @ObservedObject var draw: SketchTool
    @ObservedObject var measure: MeasureTool
    @ObservedObject var steps: StepsTool
    @State private var exploding = false
    @State private var sharing = false
    @State private var axis = 0  // of the last cut
    @State private var over: String?

    init(workspace w: Workspace) {
        (workspace, names, edges, hole, push, move, draw, measure, steps) = (w, w.names, w.edges, w.hole, w.push, w.move, w.draw, w.measure, w.steps)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 8) {
                if exploding {
                    WebSlider(value: Binding { workspace.explode } set: { workspace.exploder.set($0) }, range: 0...1).modifier(Setting())
                }
                if workspace.cutAxis != nil {
                    VStack(spacing: 10) {
                        HStack(spacing: 2) { ForEach(0..<3, id: \.self, content: way) }
                            .padding(2)
                            .background(Theme.muted, in: RoundedRectangle(cornerRadius: 8))
                        WebSlider(value: $workspace.cutAt, range: 0...1)
                    }
                    .modifier(Setting())
                }
            }
            Columns {
                bar {
                    button("Explode (E)", .explode, on: workspace.explode > 0, open: exploding) { exploding.toggle() }
                    button("Cut", .cut, on: workspace.cutAxis != nil) { workspace.cutAxis = workspace.cutAxis == nil ? axis : nil }
                    button("Measure (I)", .measure, on: measure.isOn) { measure.toggle() }
                }
                bar {
                    button("Sketch on a face, then extrude (S)", .sketch, on: draw.isOn, off: off("Sketch", whole: true)) { draw.toggle() }
                    ForEach(EdgeTool.Kind.allCases, id: \.self) { kind in
                        button("\(kind.title)\(kind == .fillet ? ", a fillet" : "") (\(kind.key.uppercased()))", .edge(kind), on: edges.kind == kind, off: off(kind.title)) { edges.toggle(kind) }
                    }
                    button("Push or pull a face (P)", .push, on: push.isOn, off: off("Push and pull", whole: true)) { push.toggle() }
                    button("Hole or cutout", .hole, on: hole.isOn, off: off("Hole")) { hole.toggle() }
                    button("Move a part (M)", .move, on: move.isOn, off: off("Move", whole: true)) { move.toggle() }
                }
                bar {
                    button("Variables", .variables, on: names.variables, faint: names.finding.contains(.variable)) { names.variables.toggle() }
                    button("Constants", .constants, on: names.constants, faint: names.finding.contains(.constant)) { names.constants.toggle() }
                }
                .overlay(alignment: .trailing) { if let note = names.note, over == nil { tip(note) } }
                bar {
                    button("Export", .export, on: false, open: sharing) { sharing.toggle() }
                        .popover(isPresented: $sharing, arrowEdge: .leading) { if let engine = workspace.engine { ExportMenu(workspace: workspace, engine: engine) { sharing = false } } }
                }
            }
        }
        .onChange(of: workspace.cutAxis) { if let now = $0 { axis = now } }
        .onChange(of: workspace.engine?.project) { _ in exploding = false }
    }

    // why a tool can't be used at a step of the part
    private func off(_ name: String, whole: Bool = false) -> String? {
        steps.allows(whole: whole) ? nil : steps.allows() ? "\(name) works on the whole part: go back to now first" : "\(name) works on the part as its code makes it: go back to now first"
    }

    private func bar(@ViewBuilder _ buttons: () -> some View) -> some View {
        VStack(spacing: 2, content: buttons)
            .padding(4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
            .shadow(color: .black.opacity(0.10), radius: 12, y: 6)
            .besideNames()
    }

    private func button(_ name: String, _ icon: WebIcon, on: Bool, open: Bool = false, off: String? = nil, faint: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon.opacity(faint ? 0.35 : 1)
                .frame(width: 32, height: 30)
                .foregroundStyle(on || open || over == name ? Theme.text : Theme.dim)
                .background(on ? Theme.accentSoft : open || over == name ? Theme.muted : .clear, in: RoundedRectangle(cornerRadius: 7))
                .overlay { if on { RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.tint) } }
                .opacity(off == nil ? 1 : 0.4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 ? name : over == name ? nil : over }
        .overlay(alignment: .trailing) { if over == name, !open { tip(off ?? name) } }
        .accessibilityLabel(name)
    }

    // what an icon is, at once, beside it
    private func tip(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text)
            .fixedSize()
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
            .offset(x: -43)
            .allowsHitTesting(false)
    }

    private func way(_ to: Int) -> some View {
        let on = workspace.cutAxis == to
        return Button {
            if on { workspace.cutFlipped.toggle() } else { workspace.cutAxis = to }  // the chosen cut again shows the other side
        } label: {
            WebIcon.cut(to).frame(width: 38, height: 28)
                .foregroundStyle(on ? Theme.text : Theme.dim)
                .background(on ? Theme.bg : .clear, in: RoundedRectangle(cornerRadius: 6))
                .shadow(color: on ? .black.opacity(0.12) : .clear, radius: 1, y: 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(["Cut lengthwise", "Cut across", "Cut flat"][to] + ", click again to flip")
    }

    private struct Setting: ViewModifier {
        func body(content: Content) -> some View {
            content
                .frame(width: 176)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
                .shadow(color: .black.opacity(0.10), radius: 12, y: 6)
                .besideNames()
        }
    }

    // one under the other from the top right, in a second column to the left where that is too tall
    private struct Columns: Layout {
        private func places(_ views: Subviews, _ height: CGFloat) -> (at: [CGPoint], size: CGSize) {
            var at: [CGPoint] = [], x = CGFloat(0), y = CGFloat(0), size = CGSize.zero
            for view in views {
                let own = view.sizeThatFits(.unspecified)
                if y > 0, y + own.height > height { (x, y) = (x + own.width + 8, 0) }
                at.append(CGPoint(x: x + own.width, y: y))  // from the right
                size = CGSize(width: max(size.width, x + own.width), height: max(size.height, y + own.height))
                y += own.height + 8
            }
            return (at, size)
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(subviews, proposal.height ?? .infinity).size }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for (view, at) in zip(subviews, places(subviews, proposal.height ?? .infinity).at) {
                view.place(at: CGPoint(x: bounds.maxX - at.x, y: bounds.minY + at.y), proposal: .unspecified)
            }
        }
    }
}

// The view cube, as in the browser: a small one that turns with the camera. Click a face, edge or corner to look from there.
// With Home, and the model's own views that are none of its faces
struct ViewCube: View {
    let workspace: Workspace
    let views: [Report.View]
    @ObservedObject var compass: SizeNames.Compass
    @State private var over: Int?

    // each with the way its words run, and their up
    private static let faces: [(name: String, out: SIMD3<Double>, along: SIMD3<Double>, up: SIMD3<Double>)] = [
        ("Right", [1, 0, 0], [0, 1, 0], [0, 0, 1]), ("Left", [-1, 0, 0], [0, -1, 0], [0, 0, 1]),
        ("Top", [0, 0, 1], [1, 0, 0], [0, 1, 0]), ("Bottom", [0, 0, -1], [1, 0, 0], [0, -1, 0]),
        ("Front", [0, -1, 0], [1, 0, 0], [0, 0, 1]), ("Back", [0, 1, 0], [-1, 0, 0], [0, 0, 1]),
    ]
    private static let scale = 40.0  // points for 1, and the cube is 1.6 wide
    private static let cuts = [-64.0, -40, 40, 64]  // of a face, 128 wide

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(views.dropFirst().filter { face(of: $0) == nil }, id: \.label) { view in
                    Button(view.label) { workspace.lookFrom(view.direction) }.buttonStyle(WebButton(height: 30)).fixedSize()
                }
            }
            .padding(.bottom, 4)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    for (n, face) in Self.faces.enumerated() where sees(face.out) { draw(n, in: context) }
                }
                // each face in nine: near an edge or a corner it is seen with the faces beside it
                ForEach(Self.faces.indices.filter { sees(Self.faces[$0].out) }, id: \.self) { n in
                    ForEach(0..<9) { place in
                        let (i, j) = (place % 3, place / 3), way = Self.faces[n].out + Self.faces[n].along * Double(i - 1) - Self.faces[n].up * Double(j - 1)
                        Button { workspace.lookFrom(way.x == 0 && way.y == 0 ? [0, -0.0001, way.z] : [way.x, way.y, way.z]) } label: {  // straight down has no up
                            Color.clear.contentShape(Path(CGRect(x: Self.cuts[i], y: Self.cuts[j], width: Self.cuts[i + 1] - Self.cuts[i], height: Self.cuts[j + 1] - Self.cuts[j])).applying(flat(n)))
                        }
                        .buttonStyle(.plain)
                        .onHover { over = $0 ? n : over == n ? nil : over }
                        .accessibilityLabel("\(label(n)), \(place + 1) of 9")
                    }
                }
                Button { workspace.resetCamera() } label: {
                    Image(systemName: "house").font(.system(size: 12)).frame(width: 30, height: 30)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(x: -4)
                .help("Back to \(views.first?.label ?? "the first view") (⌘0)")
            }
            .frame(width: 116, height: 116)
        }
    }

    private func face(of view: Report.View) -> Int? {
        guard view.direction.count == 3 else { return nil }
        let way = simd_normalize(SIMD3(view.direction[0], view.direction[1], view.direction[2]))
        return Self.faces.firstIndex { simd_dot($0.out, way) > 0.99 }
    }

    private func label(_ n: Int) -> String { views.last { face(of: $0) == n }?.label ?? Self.faces[n].name }

    private func sees(_ out: SIMD3<Double>) -> Bool { simd_dot(out, simd_cross(compass.right, compass.up)) > 0.001 }

    // from a face's own place, 128 by 128 from its middle with y down, to the view
    private func flat(_ n: Int) -> CGAffineTransform {
        let face = Self.faces[n], k = Self.scale / 80, middle = face.out * 0.8 * Self.scale
        func on(_ v: SIMD3<Double>) -> (x: Double, y: Double) { (simd_dot(v, compass.right), -simd_dot(v, compass.up)) }
        let (x, y, at) = (on(face.along), on(-face.up), on(middle))
        return CGAffineTransform(a: x.x * k, b: x.y * k, c: y.x * k, d: y.y * k, tx: 58 + at.x, ty: 58 + at.y)
    }

    private func draw(_ n: Int, in context: GraphicsContext) {
        var context = context
        let square = Path(CGRect(x: -64, y: -64, width: 128, height: 128)), to = flat(n), on = over == n
        context.fill(square.applying(to), with: .color(on ? Theme.color(0xfef3c7, 0x4a4020) : Theme.color(0xffffff, 0x27272a, alpha: 0.92)))
        context.stroke(square.applying(to), with: .color(Theme.color(0xa1a1aa, 0x71717a)), lineWidth: 1)
        let words = label(n).split(separator: " ").map(String.init)
        let size = min(26, 230 / Double(words.map(\.count).max() ?? 1))
        context.concatenate(to)
        for (i, word) in words.enumerated() {
            context.draw(Text(word).font(.system(size: size, weight: .semibold)).foregroundColor(on ? Theme.accent : Theme.color(0x3f3f46, 0xe4e4e7)),
                         at: CGPoint(x: 0, y: (Double(i) - Double(words.count - 1) / 2) * size * 1.1))
        }
    }
}

// the whole model: the printed parts laid out for a slicer, everything where it belongs for CAD, or all the files
private struct ExportMenu: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine
    let done: () -> Void

    var body: some View {
        let blocked = workspace.exportBlocked
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Workspace.Whole.allCases, id: \.self) { kind in
                row(kind.name, kind.use) { workspace.export(kind) }.disabled(!workspace.canExport(kind)).opacity(workspace.canExport(kind) ? 1 : 0.5)
            }
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 2)
            row("All files…", "⌘E") { workspace.exportAll() }.disabled(workspace.exporting).opacity(workspace.exporting ? 0.5 : 1)
            if let note = blocked ?? (engine.report?.problems.isEmpty == false ? "Some checks failed, see the list on the left" : nil) {
                Text(note).font(Theme.small).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8).padding(.vertical, 4)
            }
        }
        .padding(6).frame(width: 200).background(Theme.bg)
    }

    private func row(_ name: String, _ use: String, _ action: @escaping () -> Void) -> some View {
        Button { done(); action() } label: {
            HStack { Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text); Spacer(); Text(use).font(Theme.small).foregroundStyle(Theme.dim) }
                .padding(.horizontal, 8).frame(height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
