import AppKit
import StudioCore
import Metal
import SceneKit
import SwiftUI

// A part's triangles from its STL file, with one normal per triangle like the browser viewer's flat shading
struct Mesh: Sendable {
    var positions: [SIMD3<Float>] = []  // three per triangle
    var normals: [SIMD3<Float>] = []
    var edges = EdgeLines()  // drawn over the faces, see EdgeLines

    // for a build without its edges, from an older c2c: the creases of its triangles. As three.js's EdgesGeometry, an edge shown where its two faces turn by more than the angle, or where it has one face
    mutating func findEdges(degrees: Float = 32) {
        struct Key: Hashable { let a, b: SIMD3<Int32> }
        func snap(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3(Int32((p.x * 1e4).rounded()), Int32((p.y * 1e4).rounded()), Int32((p.z * 1e4).rounded())) }
        var faces: [Key: (normal: SIMD3<Float>, from: SIMD3<Float>, to: SIMD3<Float>, count: Int, sharp: Bool)] = [:]
        let limit = cos(degrees * .pi / 180)
        for t in stride(from: 0, to: positions.count - 2, by: 3) {
            let normal = normals[t]
            for (i, j) in [(0, 1), (1, 2), (2, 0)] {
                let (p, q) = (positions[t + i], positions[t + j])
                let (sp, sq) = (snap(p), snap(q))
                guard sp != sq else { continue }
                let key = (sp.x, sp.y, sp.z) < (sq.x, sq.y, sq.z) ? Key(a: sp, b: sq) : Key(a: sq, b: sp)
                if var seen = faces[key] {
                    seen.count += 1
                    if simd_dot(seen.normal, normal) <= limit { seen.sharp = true }
                    faces[key] = seen
                } else {
                    faces[key] = (normal, p, q, 1, false)
                }
            }
        }
        edges.sharp = faces.values.filter { $0.sharp || $0.count == 1 }.map { [$0.from.x, $0.from.y, $0.from.z, $0.to.x, $0.to.y, $0.to.z] }
    }

    // edges: the file with the part's edges; without `lined` there are none, for what isn't a part
    static func load(_ url: URL, edges: URL? = nil, lined: Bool = false) async -> Mesh? {
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        guard var mesh = parse(data), lined else { return parse(data) }
        if let edges, let lines = await EdgeLines.load(edges) { mesh.edges = lines } else { mesh.findEdges() }
        return mesh
    }

    static func parse(_ data: Data) -> Mesh? {
        // binary: 80 byte header, a count, then 50 bytes a triangle; anything else is read as text
        if data.count >= 84 {
            let count = data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 80, as: UInt32.self).littleEndian) }
            if data.count == 84 + count * 50 { return binary(data, count) }
        }
        return text(String(decoding: data, as: UTF8.self))
    }

    private static func binary(_ data: Data, _ count: Int) -> Mesh {
        var mesh = Mesh()
        mesh.positions.reserveCapacity(count * 3)
        data.withUnsafeBytes { bytes in
            func vector(_ at: Int) -> SIMD3<Float> {
                SIMD3(Float(bitPattern: bytes.loadUnaligned(fromByteOffset: at, as: UInt32.self).littleEndian),
                      Float(bitPattern: bytes.loadUnaligned(fromByteOffset: at + 4, as: UInt32.self).littleEndian),
                      Float(bitPattern: bytes.loadUnaligned(fromByteOffset: at + 8, as: UInt32.self).littleEndian))
            }
            for i in 0..<count {
                let at = 84 + i * 50
                mesh.add(vector(at + 12), vector(at + 24), vector(at + 36))
            }
        }
        return mesh
    }

    private static func text(_ text: String) -> Mesh? {
        var mesh = Mesh()
        var corners: [SIMD3<Float>] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ", omittingEmptySubsequences: true)
            guard words.first == "vertex", words.count == 4 else { continue }
            corners.append(SIMD3(Float(words[1]) ?? 0, Float(words[2]) ?? 0, Float(words[3]) ?? 0))
            if corners.count == 3 { mesh.add(corners[0], corners[1], corners[2]); corners = [] }
        }
        return mesh.positions.isEmpty ? nil : mesh
    }

    private mutating func add(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        let n = simd_cross(b - a, c - a)
        let length = simd_length(n)
        let normal = length > 0 ? n / length : SIMD3(0, 0, 1)
        positions += [a, b, c]
        normals += [normal, normal, normal]
    }

    func geometry() -> SCNGeometry {
        // straight from the arrays: SIMD3<Float> takes 16 bytes, of which the first 12 are x, y and z
        func source(_ vectors: [SIMD3<Float>], _ semantic: SCNGeometrySource.Semantic) -> SCNGeometrySource {
            let data = vectors.withUnsafeBufferPointer { Data(buffer: $0) }
            return SCNGeometrySource(data: data, semantic: semantic, vectorCount: vectors.count, usesFloatComponents: true,
                                     componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
        }
        let element = SCNGeometryElement(indices: Array(0..<Int32(positions.count)), primitiveType: .triangles)
        return SCNGeometry(sources: [source(positions, .vertex), source(normals, .normal)], elements: [element])
    }
}

func nsColor(_ rgb: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((rgb >> 16) & 0xff) / 255, green: CGFloat((rgb >> 8) & 0xff) / 255, blue: CGFloat(rgb & 0xff) / 255, alpha: alpha)
}

// what is drawn over the parts
struct Overlays: Equatable {
    var fits: [(item: FitList.Item, fit: FitList.Fit)] = []  // overlaps in red, close pairs in orange, expected in grey
    var pickedFit: Int?
    var changes: [String] = []  // the changed surfaces' parts, see `changeMeshes`
    var edges: [[SIMD3<Float>]] = []  // an edge rule's edges, in orange
    static func == (a: Self, b: Self) -> Bool {
        a.fits.map(\.item) == b.fits.map(\.item) && a.pickedFit == b.pickedFit && a.changes == b.changes && a.edges == b.edges
    }
}

// the section cut: along an axis, at a share of the model's size, keeping one side or the other
struct Cut: Equatable {
    var axis: Int
    var at: Double  // 0...1
    var flipped: Bool
}

// The model in SceneKit, which draws with Metal. Drag to turn, scroll or pinch to zoom, ⌥ or two fingers to pan.
// ⌥-click an edge or a face to write its edge rule, click a part to select it.
struct ModelView: NSViewRepresentable {
    let report: Report?
    let meshes: [String: Mesh]
    let colors: [String: Int]  // by part
    let hidden: Set<String>
    let selected: String?
    let resetToken: Int  // changes to put the camera back
    var look: Workspace.Sight?  // a named view asked for
    var spread = 0.0  // how far apart the parts are, 0...1
    var offsets: [String: SIMD3<Float>] = [:]  // exploded, by part
    var clear: [String: Double] = [:]  // how see-through, by part
    var cut: Cut?
    var overlays = Overlays()
    var fitMeshes: [String: Mesh] = [:]
    var changeMeshes: [String: Mesh] = [:]
    var changed = 0  // goes up when the meshes are others for the same report, as those of a step
    var leave: (() -> Void)?  // for Escape while a part is shown at one of its steps
    var suggested: AskTool.Suggested?  // a part to look at in place of the model
    var bent: TestTool.Bent?  // a tested part, in place of the model
    var pressed: [TestTool.Mark] = []  // what holds and presses on a part in its test
    var copies: RepeatTool.Copies?  // of a part, before they are in the code
    var sketch: Sketch?  // the instant preview, drawn instead of the meshes it has
    var names: SizeNames?  // told how the camera sees the model
    var tools: [any ModelTool] = []  // the one that is on takes the clicks
    var marks: [EdgeTool.Marks] = []  // what the tool has selected, then what is under the pointer
    var aside: CGFloat = 0  // on its left and right, out of sight
    var onClick: (_ part: String?, _ point: SIMD3<Double>, _ reach: Double, _ option: Bool, _ shift: Bool) -> Void = { _, _, _, _, _ in }
    var keys: (NSEvent) -> Bool = { _ in false }  // keys no tool took, and scrolling, true when it is used
    var released: () -> Void = {}  // keys go up in another window now
    var menu: (_ part: String) -> [PartAction] = { _ in [] }  // of a right-click on it

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = ModelSceneView()
        view.partMenu = { [weak coordinator = context.coordinator] in coordinator?.menu(at: $0) }
        view.take = { [weak coordinator = context.coordinator] in coordinator?.take(at: $0, freely: $1) }
        view.moved = { [weak coordinator = context.coordinator] in coordinator?.moved(to: $0) }
        view.pressed = { [weak coordinator = context.coordinator] event in coordinator?.pressed(event) ?? false }
        view.released = { [weak coordinator = context.coordinator] in coordinator?.released() }
        context.coordinator.tools = tools
        view.scene = context.coordinator.scene
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = .clear  // the browser's soft glow is drawn behind, see Viewport
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.pointOfView = context.coordinator.camera
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
        click.delegate = context.coordinator
        view.addGestureRecognizer(click)
        context.coordinator.view = view
        context.coordinator.names = names
        names?.sees = { [weak coordinator = context.coordinator] in coordinator?.sees($0) ?? true }
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let coordinator = context.coordinator
        (view as? ModelSceneView)?.aside = aside
        (view as? ModelSceneView)?.gripped = tools.compactMap { $0 as? any Gripped } + (suggested == nil && bent == nil ? [names].compactMap { $0 } : [])  // from the front to the back, as they are drawn
        coordinator.onClick = onClick
        coordinator.partMenu = menu
        (coordinator.keys, coordinator.released) = (keys, released)
        coordinator.leave = leave
        coordinator.home = report?.views?.first?.direction
        if let look, coordinator.lookToken != look.token {
            coordinator.lookToken = look.token
            coordinator.frame(view, from: look.direction, up: look.up, box: look.box)
        }
        if let report, coordinator.shownId != report.id || coordinator.shownChange != changed {
            coordinator.shownChange = changed
            coordinator.show(report, meshes)
            if !coordinator.framed { coordinator.frame(view); coordinator.framed = true }
        }
        coordinator.suggest(suggested, view, pixels: view.window?.backingScaleFactor ?? 2)
        coordinator.bend(bent, pressed)
        coordinator.draw(copies, offset: copies.flatMap { offsets[$0.part] } ?? .zero)
        coordinator.mark(marks, pixels: view.window?.backingScaleFactor ?? 2)
        if coordinator.resetToken != resetToken {
            coordinator.resetToken = resetToken
            coordinator.frame(view)
        }
        coordinator.setCut(cut)
        let pixels = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let sketched = coordinator.showSketch(sketch, view.device, pixels: pixels, colors: colors, hidden: hidden)
        coordinator.follow(spread, offsets, view)
        for node in coordinator.parts.childNodes {
            let name = node.name ?? ""
            node.isHidden = hidden.contains(name) || sketched.contains(name) || (bent != nil && bent?.clear != name)
            node.simdPosition = offsets[name] ?? .zero
            node.opacity = CGFloat(1 - (clear[name] ?? 0) * 0.92)
            let material = node.geometry?.firstMaterial
            // as the browser: the selected part keeps its colour, the others turn grey
            var color = nsColor(colors[name] ?? 0x8fa6bf)
            if let selected, selected != name, let grey = NSColor(srgbRed: 0.706, green: 0.729, blue: 0.769, alpha: 1).usingColorSpace(.sRGB),
               let own = color.usingColorSpace(.sRGB) {
                color = own.blended(withFraction: 0.8, of: grey) ?? color
            }
            material?.diffuse.contents = color
            material?.emission.contents = NSColor.black
            for kind in EdgeLines.Kind.allCases {
                let lines = node.childNode(withName: kind.rawValue, recursively: false)
                lines?.geometry?.firstMaterial?.diffuse.contents = EdgeLines.color(color, kind.strength)
                lines?.geometry?.firstMaterial?.setValue(NSNumber(value: Float(kind.width * pixels * (selected == name ? 1.6 : 1))), forKey: "lineWidth")
                lines?.opacity = selected == nil || selected == name ? 1 : 0.45
            }
        }
        if coordinator.overlays != overlays || coordinator.overlayMeshes != Set(fitMeshes.keys).union(changeMeshes.keys) {
            coordinator.draw(overlays, fitMeshes, changeMeshes)
        }
        DispatchQueue.main.async { coordinator.look() }  // the camera may be put somewhere while nothing is drawn, as in a hidden window
    }

    @MainActor
    final class Coordinator: NSObject, SCNSceneRendererDelegate, NSGestureRecognizerDelegate {
        let scene = SCNScene()
        let model = SCNNode()  // in the model's millimetres, Z up as in code2CAD
        let parts = SCNNode()
        let overlayRoot = SCNNode()
        let suggestion = SCNNode()  // of a language model, in place of them
        let bending = SCNNode(), pressing = SCNNode()  // of a test
        let copying = SCNNode()
        let preview = Preview()
        let camera = SCNNode()
        weak var view: ModelSceneView?
        weak var names: SizeNames?
        var shownId: String?
        var shownChange = 0
        var leave: (() -> Void)?
        var framed = false
        var resetToken = 0
        var lookToken = 0
        var overlays = Overlays()
        var overlayMeshes = Set<String>()
        var tools: [any ModelTool] = []
        private var tool: (any ModelTool)? { tools.first(where: \.isOn) }
        private var marks: [EdgeTool.Marks] = []
        var cut: Cut?
        var cutPlane: SIMD4<Float>?  // in the model's millimetres, what is beyond it is dropped
        private var sketchShown: (id: Int?, pixels: CGFloat, colors: [String: Int], hidden: Set<String>, cut: SIMD4<Float>?)?
        var onClick: (String?, SIMD3<Double>, Double, Bool, Bool) -> Void = { _, _, _, _, _ in }

        var partMenu: (String) -> [PartAction] = { _ in [] }
        var keys: (NSEvent) -> Bool = { _ in false }, released: () -> Void = {}
        private var spread = 0.0, went: Went?

        override init() {
            super.init()
            model.eulerAngles.x = -.pi / 2  // SceneKit is Y up
            scene.rootNode.addChildNode(model)
            model.addChildNode(parts)
            model.addChildNode(overlayRoot)
            [suggestion, bending, pressing, copying].forEach(model.addChildNode)
            model.addChildNode(preview.root)
            camera.camera = SCNCamera()
            camera.camera?.automaticallyAdjustsZRange = true
            camera.camera?.fieldOfView = 35
            scene.rootNode.addChildNode(camera)
            // as the browser: a sky light, white above and grey-blue below, and a lamp that follows the camera
            func light(_ type: SCNLight.LightType, _ intensity: CGFloat, _ color: NSColor = .white) -> SCNNode {
                let node = SCNNode()
                node.light = SCNLight()
                node.light?.type = type
                node.light?.intensity = intensity
                node.light?.color = color
                return node
            }
            scene.rootNode.addChildNode(light(.ambient, 300, nsColor(0xc4c8d0)))
            let sky = light(.directional, 550)
            sky.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)  // from above, Y up here
            scene.rootNode.addChildNode(sky)
            let ground = light(.directional, 250, nsColor(0x8890a0))
            ground.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
            scene.rootNode.addChildNode(ground)
            let lamp = light(.directional, 750)
            lamp.position = SCNVector3(60, 80, 100)
            lamp.look(at: SCNVector3Zero)
            camera.addChildNode(lamp)
        }

        func pressed(_ event: NSEvent) -> Bool {
            guard event.type == .keyDown else { return keys(event) }
            if tools.contains(where: { $0.pressed(event) }) || keys(event) { return true }
            guard let leave, event.keyCode == 53, !(event.window?.firstResponder is NSText) else { return false }
            leave()
            return true
        }

        // a material that the section cut can cut: the shader drops what is on the far side of the plane
        static func material(_ color: NSColor, transparency: CGFloat = 1) -> SCNMaterial {
            let material = SCNMaterial()
            material.lightingModel = .physicallyBased  // as the browser's MeshStandardMaterial, rough and not metal
            material.diffuse.contents = color
            material.roughness.contents = 0.65
            material.metalness.contents = 0.0
            material.isDoubleSided = true
            material.transparency = transparency
            material.shaderModifiers = [.fragment: cutShader]
            material.setValue(NSValue(scnVector4: SCNVector4(0, 0, 1, 1e9)), forKey: "cutPlane")
            return material
        }

        // the point in the part's own space, which is the model's: drop it beyond the plane
        static let cutShader = """
            #pragma arguments
            float4 cutPlane;
            #pragma body
            float4 local = scn_node.inverseModelViewTransform * float4(_surface.position, 1.0);
            if (dot(local.xyz, cutPlane.xyz) > cutPlane.w) { discard_fragment(); }
            """

        func show(_ report: Report, _ meshes: [String: Mesh]) {
            shownId = report.id
            let boxes = meshes.values.compactMap(\.box), first = boxes.first
            if let first { size = simd_length(boxes.reduce(first.high) { simd_max($0, $1.high) } - boxes.reduce(first.low) { simd_min($0, $1.low) }) }
            parts.childNodes.forEach { $0.removeFromParentNode() }
            for part in report.parts + report.references {
                guard let mesh = meshes[part.name] else { continue }
                let geometry = mesh.geometry()
                // bought parts are shown, not made: a little see-through, as in the browser
                geometry.materials = [Self.material(.gray, transparency: report.references.contains { $0.name == part.name } ? 0.6 : 1)]
                let node = SCNNode(geometry: geometry)
                node.name = part.name
                mesh.edges.nodes().forEach(node.addChildNode)
                parts.addChildNode(node)
            }
            (cut, marks) = (nil, [])  // set again for the new materials
        }

        private var suggested: AskTool.Suggested?
        private var seen: SCNNode { suggested == nil ? parts : suggestion }

        // seen from the same side as before, near or far enough
        func suggest(_ asked: AskTool.Suggested?, _ view: SCNView, pixels: CGFloat) {
            guard asked != suggested else { return }
            suggested = asked
            suggestion.childNodes.forEach { $0.removeFromParentNode() }
            for (part, mesh) in asked?.parts ?? [] {
                let color = nsColor(part.color), geometry = mesh.geometry()
                geometry.materials = [Self.material(color, transparency: part.ghost ? 0.6 : 1)]
                let node = SCNNode(geometry: geometry)
                for lines in mesh.edges.nodes() {
                    guard let kind = EdgeLines.Kind.allCases.first(where: { $0.rawValue == lines.name }) else { continue }
                    lines.geometry?.firstMaterial?.diffuse.contents = EdgeLines.color(color, kind.strength)
                    lines.geometry?.firstMaterial?.setValue(NSNumber(value: Float(kind.width * pixels)), forKey: "lineWidth")
                    node.addChildNode(lines)
                }
                suggestion.addChildNode(node)
            }
            for node in [parts, overlayRoot, preview.root] { node.isHidden = asked != nil }
            let away = (view.pointOfView ?? camera).simdWorldPosition - SIMD3<Float>(view.defaultCameraController.target), wanted = cut
            frame(view, from: [Double(away.x), Double(-away.z), Double(away.y)])
            cut = nil
            setCut(wanted)
        }

        private var size: Float = 1  // across the whole model, also what is hidden
        private var bent: TestTool.Bent?, pressed: [TestTool.Mark] = [], pressedOn: String?

        func bend(_ asked: TestTool.Bent?, _ marks: [TestTool.Mark]) {
            if marks != pressed || pressedOn != shownId {
                (pressed, pressedOn) = (marks, shownId)
                pressing.childNodes.forEach { $0.removeFromParentNode() }
                marks.flatMap { BentPart.nodes($0, size: size) }.forEach(pressing.addChildNode)
            }
            guard asked != bent else { return }
            bent = asked
            bending.childNodes.forEach { $0.removeFromParentNode() }
            asked.map { BentPart.nodes($0, size: size) }?.forEach(bending.addChildNode)
            for node in [overlayRoot, preview.root] { node.isHidden = asked != nil || suggested != nil }
            let wanted = cut
            cut = nil
            setCut(wanted)
        }

        private var copies: RepeatTool.Copies?, copiesOf: String?

        func draw(_ asked: RepeatTool.Copies?, offset: SIMD3<Float>) {
            guard asked != copies || copiesOf != shownId else { return }
            (copies, copiesOf) = (asked, shownId)
            copying.childNodes.forEach { $0.removeFromParentNode() }
            guard let asked, let geometry = parts.childNodes.first(where: { $0.name == asked.part })?.geometry?.copy() as? SCNGeometry else { return }
            geometry.materials = [Self.material(nsColor(asked.color))]
            for place in asked.places {
                let node = SCNNode(geometry: geometry), turn = simd_quatf(angle: Float(place.turn), axis: SIMD3(0, 0, 1))
                (node.simdOrientation, node.simdPosition, node.opacity) = (turn, turn.act(offset) + SIMD3<Float>(place.shift), 0.45)
                copying.addChildNode(node)
            }
        }

        func setCut(_ asked: Cut?) {
            guard asked != cut else { return }
            cut = asked
            var plane = SCNVector4(0, 0, 1, 1e9)
            if let asked {
                let (low, high) = seen.boundingBox
                let lo = [low.x, low.y, low.z], hi = [high.x, high.y, high.z]
                let at = lo[asked.axis] + (hi[asked.axis] - lo[asked.axis]) * asked.at
                var n: [CGFloat] = [0, 0, 0]
                n[asked.axis] = asked.flipped ? -1 : 1
                plane = SCNVector4(n[0], n[1], n[2], asked.flipped ? -at : at)
            }
            cutPlane = asked == nil ? nil : SIMD4(Float(plane.x), Float(plane.y), Float(plane.z), Float(plane.w))
            let value = NSValue(scnVector4: plane)
            for node in (parts.childNodes + suggestion.childNodes + bending.childNodes).flatMap({ [$0] + $0.childNodes }) + overlayRoot.childNodes { node.geometry?.materials.forEach { $0.setValue(value, forKey: "cutPlane") } }
        }

        // the parts the preview draws, again only when it or what it looks like changed
        func showSketch(_ sketch: Sketch?, _ device: MTLDevice?, pixels: CGFloat, colors: [String: Int], hidden: Set<String>) -> Set<String> {
            if let last = sketchShown, last.id == sketch?.id, last.pixels == pixels, last.colors == colors, last.hidden == hidden, last.cut == cutPlane { return preview.shown }
            sketchShown = (sketch?.id, pixels, colors, hidden, cutPlane)
            return preview.show(sketch?.tree, device: device, model: model, pixels: pixels, colors: colors, hidden: hidden, cut: cutPlane)
        }

        func draw(_ overlays: Overlays, _ fitMeshes: [String: Mesh], _ changeMeshes: [String: Mesh]) {
            self.overlays = overlays
            overlayMeshes = Set(fitMeshes.keys).union(changeMeshes.keys)
            overlayRoot.childNodes.forEach { $0.removeFromParentNode() }
            let (low, high) = parts.boundingBox
            let size = Float(max(high.x - low.x, high.y - low.y, high.z - low.z, 1))
            let radius = CGFloat(max(size * 0.004, 0.12))
            let fitColors = ["overlap": 0xe11d1d, "close": 0xf97316, "expected": 0x9ca3af]
            for (item, fit) in overlays.fits {
                let rgb = fitColors[item.kind] ?? 0xe11d1d
                let big: CGFloat = item.index == overlays.pickedFit ? 1.8 : 1
                if let file = fit.file, let mesh = fitMeshes[file] {
                    add(mesh, color: nsColor(rgb), seeThrough: item.index == overlays.pickedFit ? 0.6 : 0.4)
                    continue
                }
                guard let points = fit.points, points.count == 2 else { continue }
                let (p, q) = (vector(points[0]), vector(points[1]))
                for at in fit.distance > 0 ? [p, q] : [p] {
                    let dot = SCNNode(geometry: SCNSphere(radius: radius * big))
                    dot.geometry?.firstMaterial = unlit(nsColor(rgb))
                    dot.simdPosition = at
                    overlayRoot.addChildNode(dot)
                }
                if fit.distance > 0 { line([p, q], nsColor(rgb)) }
            }
            for name in overlays.changes {
                if let mesh = changeMeshes[name] { add(mesh, color: NSColor(srgbRed: 0.9, green: 0.09, blue: 0.48, alpha: 1), seeThrough: 0.55) }
            }
            for edge in overlays.edges { line(edge, NSColor(srgbRed: 0.98, green: 0.45, blue: 0.09, alpha: 1)) }
            let wanted = cut
            cut = nil
            setCut(wanted)
        }

        // a model that is whole in view stays so while its parts move apart, and the view comes back with them, unless it was moved
        // meanwhile. In the scene's own space, Y up
        private struct Went { let target, center: SIMD3<Float>, distance: Float; var at: (target: SIMD3<Float>, distance: Float)? }
        func follow(_ to: Double, _ offsets: [String: SIMD3<Float>], _ view: SCNView) {
            guard to != spread, let node = view.pointOfView else { return }
            let was = spread, target = SIMD3<Float>(view.defaultCameraController.target), away = node.simdWorldPosition - target, distance = simd_length(away)
            spread = to
            guard distance > 0 else { return }
            func corners(_ offsets: [String: SIMD3<Float>]) -> [SIMD3<Float>] {
                parts.childNodes.filter { !$0.isHidden }.flatMap { part -> [SIMD3<Float>] in
                    let (low, high) = part.geometry?.boundingBox ?? part.boundingBox, by = offsets[part.name ?? ""] ?? .zero
                    return (0..<8).map { i in
                        model.simdConvertPosition(SIMD3(Float(i & 1 == 0 ? low.x : high.x), Float(i & 2 == 0 ? low.y : high.y), Float(i & 4 == 0 ? low.z : high.z)) + by, to: nil)
                    }
                }
            }
            func middle(_ all: [SIMD3<Float>]) -> SIMD3<Float> { (all.reduce(all[0], simd_min) + all.reduce(all[0], simd_max)) / 2 }
            let right = simd_normalize(node.simdWorldRight), up = simd_normalize(node.simdWorldUp), out = -simd_normalize(node.simdWorldFront)
            let half = Float(tan((camera.camera?.fieldOfView ?? 35) * .pi / 360)), wide = half * Float(shown(view).width / max(view.bounds.height, 1))
            // how far from the middle the eye sees them all
            func fit(_ all: [SIMD3<Float>], from middle: SIMD3<Float>) -> Float {
                all.map { let p = $0 - middle; return simd_dot(p, out) + max(abs(simd_dot(p, right)) / wide, abs(simd_dot(p, up)) / half) }.max() ?? 0
            }
            let now = corners(offsets)
            guard !now.isEmpty else { return }
            if was == 0 {
                let before = corners([:])
                let inView = before.allSatisfy { let p = $0 - node.simdWorldPosition, deep = -simd_dot(p, out); return deep > 0 && abs(simd_dot(p, right)) <= wide * deep && abs(simd_dot(p, up)) <= half * deep }
                went = inView ? Went(target: target, center: middle(before), distance: distance) : nil
            }
            if let at = went?.at, simd_distance(at.target, target) > distance / 1000 || abs(at.distance - distance) > distance / 1000 { went = nil }
            guard let start = went else { return }
            let center = to == 0 ? start.center : middle(now), next = center - start.center + start.target, far = to == 0 ? start.distance : max(start.distance, 1.1 * fit(now, from: next))
            went!.at = (next, far)
            view.defaultCameraController.target = SCNVector3(next)
            node.simdWorldPosition = next + away / distance * far
        }

        // what the edge tool selected, on its part: it moves with it when the model is exploded
        func mark(_ asked: [EdgeTool.Marks], pixels: CGFloat) {
            guard asked != marks else { return }
            marks = asked
            for node in parts.childNodes { node.childNodes.filter { $0.name == "mark" }.forEach { $0.removeFromParentNode() } }
            for (n, mark) in asked.enumerated() {
                guard let part = parts.childNodes.first(where: { $0.name == mark.part }) else { continue }
                let isOver = n == asked.count - 1, color = nsColor(isOver ? 0xfdba74 : 0xf97316)
                var nodes: [SCNNode] = []
                if !mark.corners.isEmpty {
                    let geometry = Mesh(positions: mark.corners, normals: mark.corners.map { _ in SIMD3(0, 0, 1) }).geometry(), material = Self.material(color, transparency: isOver ? 0.5 : 0.65)
                    material.lightingModel = .constant
                    material.writesToDepthBuffer = false
                    material.readsFromDepthBuffer = true
                    geometry.materials = [material]
                    let node = SCNNode(geometry: geometry)
                    // a little nearer, so the face it is on doesn't cover it
                    material.shaderModifiers?[.geometry] = "#pragma body\nfloat4 here = scn_node.modelViewTransform * float4(_geometry.position.xyz, 1.0);\nhere.xyz *= 0.999;\n_geometry.position = scn_node.inverseModelViewTransform * here;"
                    nodes.append(node)
                }
                for node in EdgeLines(sharp: mark.lines).nodes() {
                    node.geometry?.firstMaterial?.diffuse.contents = color
                    node.geometry?.firstMaterial?.setValue(NSNumber(value: Float(3 * pixels)), forKey: "lineWidth")
                    nodes.append(node)
                }
                for node in nodes {
                    node.name = "mark"
                    node.renderingOrder = 12 + n
                    part.addChildNode(node)
                }
            }
            let wanted = cut
            cut = nil
            setCut(wanted)
        }

        private func vector(_ p: [Double]) -> SIMD3<Float> { SIMD3(Float(p[0]), Float(p[1]), Float(p[2])) }

        private func unlit(_ color: NSColor) -> SCNMaterial {
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = color
            material.readsFromDepthBuffer = false  // seen through the parts in front
            return material
        }

        // a surface over the parts: solid where it can be seen, and faintly through what is in front
        private func add(_ mesh: Mesh, color: NSColor, seeThrough: CGFloat) {
            let geometry = mesh.geometry()
            let solid = Self.material(color)
            solid.emission.contents = color.withAlphaComponent(0.35)
            let ghost = Self.material(color, transparency: seeThrough)
            ghost.lightingModel = .constant
            ghost.readsFromDepthBuffer = false
            let front = SCNNode(geometry: geometry)
            front.geometry?.materials = [solid]
            front.renderingOrder = 10
            let behind = SCNNode(geometry: geometry.copy() as? SCNGeometry)
            behind.geometry?.materials = [ghost]
            behind.renderingOrder = 11
            overlayRoot.addChildNode(front)
            overlayRoot.addChildNode(behind)
        }

        private func line(_ points: [SIMD3<Float>], _ color: NSColor) {
            guard points.count > 1 else { return }
            let source = SCNGeometrySource(vertices: points.map { SCNVector3($0) })
            let indices = (0..<Int32(points.count - 1)).flatMap { [$0, $0 + 1] }
            let geometry = SCNGeometry(sources: [source], elements: [SCNGeometryElement(indices: indices, primitiveType: .line)])
            geometry.firstMaterial = unlit(color)
            let node = SCNNode(geometry: geometry)
            node.renderingOrder = 20
            overlayRoot.addChildNode(node)
        }

        // SceneKit moves the camera itself, and draws only when something moved
        nonisolated func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
            DispatchQueue.main.async { [weak self] in self?.look() }
        }

        // what isn't out of sight
        private func shown(_ view: SCNView) -> CGSize { CGSize(width: max(view.bounds.width - 2 * ((view as? ModelSceneView)?.aside ?? 0), 1), height: view.bounds.height) }

        func look() {
            guard let view, let names, let point = view.pointOfView?.presentation, let camera = point.camera, view.bounds.height > 0 else { return }
            let size = shown(view)
            let projection = simd_double4x4(diagonal: SIMD4(view.bounds.width / size.width, 1, 1, 1)) * simd_double4x4(camera.projectionTransform(withViewportSize: view.bounds.size))
            let place = simd_double4x4(model.worldTransform).inverse * simd_double4x4(point.worldTransform), at = place.columns.3
            let x = place.columns.0, y = place.columns.1
            names.eye = Eye(matrix: projection * place.inverse, at: SIMD3(at.x, at.y, at.z), zoom: projection.columns.1.y, size: size,
                            right: simd_normalize(SIMD3(x.x, x.y, x.z)), up: simd_normalize(SIMD3(y.x, y.y, y.z)))
        }

        // whether nothing is in front of a point of the model
        func sees(_ point: SIMD3<Double>) -> Bool {
            guard let eye = names?.eye else { return true }
            let plane = cutPlane.map(SIMD4<Double>.init)
            if let plane, simd_dot(SIMD3(plane.x, plane.y, plane.z), point) > plane.w { return false }
            let end = point + simd_normalize(eye.at - point) * 0.1
            return !parts.hitTestWithSegment(from: SCNVector3(eye.at), to: SCNVector3(end), options: [SCNHitTestOption.searchMode.rawValue: (plane == nil ? SCNHitTestSearchMode.any : .all).rawValue,
                                                                                                  SCNHitTestOption.backFaceCulling.rawValue: false])
                .contains { hit in
                    guard hit.node.parent === parts, hit.node.opacity > 0.7 else { return false }  // not an edge, nor what is seen through
                    let p = SIMD3<Double>(hit.localCoordinates)
                    return plane.map { simd_dot(SIMD3($0.x, $0.y, $0.z), p) <= $0.w } ?? true
                }
        }

        func menu(at point: CGPoint) -> NSMenu? {
            guard let name = hit(at: point)?.node.name else { return nil }
            let actions = partMenu(name)
            return actions.isEmpty ? nil : ActionMenu(actions)
        }

        // the part there, in front
        private func hit(at point: CGPoint) -> SCNHitTestResult? {
            guard let view else { return nil }
            return view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true])
                .filter { $0.node.parent === parts }
                .first { hit in  // not what the cut took away
                    guard let cut else { return true }
                    let p = hit.localCoordinates
                    let v = [p.x, p.y, p.z][cut.axis]
                    let (low, high) = parts.boundingBox
                    let lo = [low.x, low.y, low.z][cut.axis], hi = [high.x, high.y, high.z][cut.axis]
                    let plane = lo + (hi - lo) * cut.at
                    return cut.flipped ? v >= plane : v <= plane
                }
        }

        @objc func clicked(_ gesture: NSClickGestureRecognizer) {
            guard let view else { return }
            let event = NSApp.currentEvent, flags = event?.modifierFlags ?? []
            if let tool = tool as? any PointTool {
                let at = gesture.location(in: view)
                return tool.click(view.place(at), under(at), freely: flags.contains(.option))
            }
            if let tool { return tool.click(under(gesture.location(in: view)), adding: flags.contains(.shift), twice: event?.type == .leftMouseUp && event?.clickCount == 2) }
            guard let hit = hit(at: gesture.location(in: view)) else { return onClick(nil, .zero, 0, flags.contains(.option), flags.contains(.shift)) }
            let p = hit.localCoordinates
            onClick(hit.node.name, SIMD3(Double(p.x), Double(p.y), Double(p.z)), max(0.05, reach(hit, view)), flags.contains(.option), flags.contains(.shift))
        }

        // how far from an edge a click still means it: a few pixels at the click
        private func reach(_ hit: SCNHitTestResult, _ view: SCNView) -> Double {
            let distance = simd_distance((view.pointOfView ?? camera).simdWorldPosition, SIMD3<Float>(hit.worldCoordinates))
            let fov = Float(camera.camera?.fieldOfView ?? 35) * .pi / 180
            return Double(7 * 2 * distance * tan(fov / 2) / Float(max(view.bounds.height, 1)))
        }

        // what a tool needs to know of a place in the view
        func under(_ point: CGPoint) -> ModelHit? {
            // a new model may be known a moment before it is drawn: its triangles are others
            tools.forEach { $0.modelChanged() }
            guard let shownId, tools.allSatisfy({ $0.shown == "\(shownId)/\(shownChange)" }), let view, let hit = hit(at: point), let part = hit.node.name else { return nil }
            return ModelHit(part: part, point: SIMD3(hit.localCoordinates), triangle: hit.faceIndex, reach: reach(hit, view))
        }

        // a part held by the pointer, for the tool that moves it, or nothing. In the view's points from the top, as Eye has them
        func take(at point: CGPoint, freely: Bool) -> (any HoldTool)? {
            guard let view, let tool = tool as? any HoldTool, tool.take(under(point), at: view.place(point), freely: freely) else { return nil }
            return tool
        }

        func gestureRecognizer(_ gesture: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
            if event.modifierFlags.contains(.control) { return false }  // that is a right-click
            guard let view else { return true }
            let at = view.place(view.convert(event.locationInWindow, from: nil))
            return !view.gripped.contains { $0.grips(at) } && (tool as? any HoldTool)?.holds(at) != true
        }

        func moved(to point: CGPoint?) {
            guard let view, let tool else { return }
            if let tool = tool as? any HoldTool { return tool.point(point.map(view.place), freely: NSEvent.modifierFlags.contains(.option)) }
            if let tool = tool as? any PointTool { return tool.point(point.map(view.place), point.flatMap(under), freely: NSEvent.modifierFlags.contains(.option)) }
            tool.hover(point.flatMap(under))
        }

        // looks at the whole model from the front right, above, like the browser's Angle view
        // the model's own direction, Z up, as SceneKit's, Y up
        var home: [Double]?

        func frame(_ view: SCNView, from asked: [Double]? = nil, up wanted: SIMD3<Double>? = nil, box: PartStops.Box? = nil) {
            let (low, high) = box.map { (SCNVector3($0.low), SCNVector3($0.high)) } ?? seen.boundingBox
            let center = SCNVector3((low.x + high.x) / 2, (low.y + high.y) / 2, (low.z + high.z) / 2)
            let world = model.convertPosition(center, to: nil)
            let size = max(high.x - low.x, high.y - low.y, high.z - low.z, 1)
            // from the report's first view, as the browser; its x, y, z turned to SceneKit's Y up
            let d = (asked ?? home).flatMap { $0.count == 3 ? $0 : nil } ?? [1, -1.3, 0.8]
            var direction = simd_normalize(SIMD3<Float>(Float(d[0]), Float(d[2]), Float(-d[1])))
            if !direction.x.isFinite { direction = simd_normalize(SIMD3<Float>(1, 0.8, 1.3)) }
            let up: SIMD3<Float> = wanted.map { SIMD3(Float($0.x), Float($0.z), Float(-$0.y)) } ?? (abs(direction.y) > 0.99 ? SIMD3(0, 0, -1) : SIMD3(0, 1, 0))  // looking straight down, the model's +Y is up
            var distance = Float(size) * 2.2
            let box = box ?? PartStops.Box(low: SIMD3(low), high: SIMD3(high))
            if box.size != .zero, view.bounds.height > 0 {  // as near as its corners fit
                let out = SIMD3<Double>(d[0], d[1], d[2]), way = simd_normalize(out), top = wanted ?? SIMD3(0, 0, 1), aside = simd_normalize(simd_cross(top, way)), above = simd_cross(way, aside)
                let half = tan((camera.camera?.fieldOfView ?? 35) * .pi / 360), wide = half * shown(view).width / view.bounds.height, middle = box.middle
                let far = (0..<8).map { i -> Double in
                    let p = SIMD3(i & 1 == 0 ? box.low.x : box.high.x, i & 2 == 0 ? box.low.y : box.high.y, i & 4 == 0 ? box.low.z : box.high.z) - middle
                    return simd_dot(p, way) + max(abs(simd_dot(p, aside)) / wide, abs(simd_dot(p, above)) / half)
                }
                distance = Float(1.1 * far.max()!)
            }
            camera.simdPosition = SIMD3(Float(world.x), Float(world.y), Float(world.z)) + direction * distance
            camera.simdLook(at: SIMD3(Float(world.x), Float(world.y), Float(world.z)), up: up, localFront: SIMD3(0, 0, -1))
            view.pointOfView = camera
            view.defaultCameraController.target = world
        }
    }
}

// a right-click opens the part's menu; a drag with that button moves the camera
final class ModelSceneView: SCNView {
    var partMenu: (CGPoint) -> NSMenu? = { _ in nil }
    var take: (CGPoint, Bool) -> (any HoldTool)? = { _, _ in nil }  // before the camera does
    private weak var taken: (any HoldTool)?
    var gripped: [any Gripped] = []  // taken before anything else
    private var grip: (by: any Gripped, at: CGPoint, isNew: Bool)?
    private var isOverGrip = false
    var aside: CGFloat = 0
    // where a point is for the tools: from the top left of what is in sight
    func place(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - aside, y: bounds.height - p.y) }
    var moved: (CGPoint?) -> Void = { _ in }  // the pointer, nil when it is gone
    var pressed: (NSEvent) -> Bool = { _ in false }  // a key or scrolling, true when it is used
    var released: () -> Void = {}  // the window isn't in front any more
    private var left: Any?
    private var keys: Any?

    // keys work wherever the focus is in the window, but not while something is typed
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keys.map(NSEvent.removeMonitor)
        left.map(NotificationCenter.default.removeObserver)
        left = window.map { NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: $0, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.released() } } }
        keys = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .scrollWheel, .magnify]) { [weak self] event in
            MainActor.assumeIsolated { self.map { event.window === $0.window && $0.pressed(event) } == true } ? nil : event
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let at = convert(event.locationInWindow, from: nil)
        over(at.x >= aside && at.x <= bounds.width - aside ? at : nil)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        over(nil)
    }

    private func over(_ at: CGPoint?) {
        moved(at)
        let grip = at.flatMap { at in gripped.first { $0.grips(place(at)) } }
        gripped.forEach { $0.hover($0 === grip ? at.map(place) : nil) }
        if let grip { grip.cursor.set() } else if isOverGrip { NSCursor.arrow.set() }
        isOverGrip = grip != nil
    }

    // the camera moves as the browser page's: the right button slides the model along the view, as the left one does with ⌃, ⌘ or ⇧,
    // and the wheel or two fingers zoom. SceneKit only turns it, as its own sliding leaves the point it turns around behind
    private var held: (from: NSPoint, last: NSPoint)?

    override func rightMouseDown(with event: NSEvent) { held = (event.locationInWindow, event.locationInWindow) }

    override func rightMouseDragged(with event: NSEvent) {
        guard let was = held?.last else { return }
        held!.last = event.locationInWindow
        let (x, y) = (event.locationInWindow.x - was.x, event.locationInWindow.y - was.y)
        if event.type == .rightMouseDragged, !event.modifierFlags.isDisjoint(with: [.control, .command, .shift]) {
            let turn = Float(360 / max(bounds.height, 1))
            defaultCameraController.rotateBy(x: -Float(x) * turn, y: Float(y) * turn)
        } else { slide(x, y) }
    }

    override func rightMouseUp(with event: NSEvent) {
        guard let from = held?.from else { return }
        held = nil
        guard event.type == .rightMouseUp || event.modifierFlags.contains(.control), hypot(event.locationInWindow.x - from.x, event.locationInWindow.y - from.y) < 4,
              let menu = partMenu(convert(event.locationInWindow, from: nil)) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func otherMouseDragged(with event: NSEvent) { zoom(by: pow(0.95, event.deltaY / 100)) }
    // a mouse's wheel counts in lines
    override func scrollWheel(with event: NSEvent) { zoom(by: pow(0.95, -event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 40) / 100)) }
    override func magnify(with event: NSEvent) { zoom(by: max(1 + event.magnification, 0.1)) }

    // in points: what is as far as the camera's target stays under the pointer
    private func slide(_ x: Double, _ y: Double) {
        guard let camera = pointOfView else { return }
        defaultCameraController.stopInertia()
        let target = SIMD3<Float>(defaultCameraController.target), far = simd_distance(camera.simdWorldPosition, target)
        let point = 2 * far * tan(Float(camera.camera?.fieldOfView ?? 35) * .pi / 360) / Float(max(bounds.height, 1))
        let by = -(camera.simdWorldRight * Float(x) + camera.simdWorldUp * Float(y)) * point
        camera.simdWorldPosition += by
        defaultCameraController.target = SCNVector3(target + by)
    }

    // 2 is twice as near
    private func zoom(by times: Double) {
        guard let camera = pointOfView, times != 1 else { return }
        defaultCameraController.stopInertia()
        let target = SIMD3<Float>(defaultCameraController.target)
        camera.simdWorldPosition = target + (camera.simdWorldPosition - target) / Float(times)
    }

    override func mouseDown(with event: NSEvent) {
        let at = place(convert(event.locationInWindow, from: nil))
        grip = event.modifierFlags.contains(.control) ? nil : gripped.first { $0.grips(at) }.map { ($0, at, true) }
        if grip != nil { return }
        taken = event.modifierFlags.contains(.control) ? nil : take(convert(event.locationInWindow, from: nil), event.modifierFlags.contains(.option))
        if taken != nil { window?.makeFirstResponder(nil) } else if !event.modifierFlags.isDisjoint(with: [.control, .command, .shift]) { rightMouseDown(with: event) } else { super.mouseDown(with: event) }
    }

    override func mouseDragged(with event: NSEvent) {
        if let grip {
            self.grip?.isNew = false
            return grip.by.drag(from: grip.at, to: place(convert(event.locationInWindow, from: nil)), isNew: grip.isNew, event.modifierFlags)
        }
        guard let taken else { return held == nil ? super.mouseDragged(with: event) : rightMouseDragged(with: event) }
        let at = convert(event.locationInWindow, from: nil)
        taken.pull(to: place(at), freely: event.modifierFlags.contains(.option))
    }

    override func mouseUp(with event: NSEvent) {
        if let grip {
            self.grip = nil
            return grip.by.letGo()
        }
        guard let taken else { return held == nil ? super.mouseUp(with: event) : rightMouseUp(with: event) }
        self.taken = nil
        taken.letGo()
    }
}
