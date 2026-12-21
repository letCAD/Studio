import AppKit
import Code2CADCore
import Metal
import SceneKit
import SwiftUI

// A part's triangles from its STL file, with one normal per triangle like the browser viewer's flat shading
struct Mesh: Sendable {
    var positions: [SIMD3<Float>] = []  // three per triangle
    var normals: [SIMD3<Float>] = []

    static func load(_ url: URL) async -> Mesh? {
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return parse(data)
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
    var cut: Cut?
    var overlays = Overlays()
    var fitMeshes: [String: Mesh] = [:]
    var changeMeshes: [String: Mesh] = [:]
    var sketch: Sketch?  // the instant preview, drawn instead of the meshes it has
    var onClick: (_ part: String?, _ point: SIMD3<Double>, _ reach: Double, _ option: Bool, _ shift: Bool) -> Void = { _, _, _, _, _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.scene
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = .windowBackgroundColor
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.pointOfView = context.coordinator.camera
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
        view.addGestureRecognizer(click)
        context.coordinator.view = view
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onClick = onClick
        if let report, coordinator.shownId != report.id {
            coordinator.show(report, meshes)
            if !coordinator.framed { coordinator.frame(view); coordinator.framed = true }
        }
        if coordinator.resetToken != resetToken {
            coordinator.resetToken = resetToken
            coordinator.frame(view)
        }
        coordinator.setCut(cut)
        let sketched = coordinator.showSketch(sketch, view.device, colors: colors, hidden: hidden)
        for node in coordinator.parts.childNodes {
            let name = node.name ?? ""
            node.isHidden = hidden.contains(name) || sketched.contains(name)
            let material = node.geometry?.firstMaterial
            material?.diffuse.contents = nsColor(colors[name] ?? 0x8fa6bf)
            material?.emission.contents = name == selected ? NSColor.systemPink.withAlphaComponent(0.35) : NSColor.black
        }
        if coordinator.overlays != overlays || coordinator.overlayMeshes != Set(fitMeshes.keys).union(changeMeshes.keys) {
            coordinator.draw(overlays, fitMeshes, changeMeshes)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        let scene = SCNScene()
        let model = SCNNode()  // in the model's millimetres, Z up as in code2CAD
        let parts = SCNNode()
        let overlayRoot = SCNNode()
        let preview = Preview()
        let camera = SCNNode()
        weak var view: SCNView?
        var shownId: String?
        var framed = false
        var resetToken = 0
        var overlays = Overlays()
        var overlayMeshes = Set<String>()
        var cut: Cut?
        var cutPlane: SIMD4<Float>?  // in the model's millimetres, what is beyond it is dropped
        private var sketchShown: (id: Int?, colors: [String: Int], hidden: Set<String>, cut: SIMD4<Float>?)?
        var onClick: (String?, SIMD3<Double>, Double, Bool, Bool) -> Void = { _, _, _, _, _ in }

        override init() {
            super.init()
            model.eulerAngles.x = -.pi / 2  // SceneKit is Y up
            scene.rootNode.addChildNode(model)
            model.addChildNode(parts)
            model.addChildNode(overlayRoot)
            model.addChildNode(preview.root)
            camera.camera = SCNCamera()
            camera.camera?.automaticallyAdjustsZRange = true
            camera.camera?.fieldOfView = 35
            scene.rootNode.addChildNode(camera)
            // a soft light everywhere, one from above, and one that follows the camera, so no side goes black
            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 350
            scene.rootNode.addChildNode(ambient)
            let sun = SCNNode()
            sun.light = SCNLight()
            sun.light?.type = .directional
            sun.light?.intensity = 650
            sun.eulerAngles = SCNVector3(-1.0, 0.6, 0)
            scene.rootNode.addChildNode(sun)
            let head = SCNNode()
            head.light = SCNLight()
            head.light?.type = .directional
            head.light?.intensity = 450
            camera.addChildNode(head)
        }

        // a material that the section cut can cut: the shader drops what is on the far side of the plane
        static func material(_ color: NSColor, transparency: CGFloat = 1) -> SCNMaterial {
            let material = SCNMaterial()
            material.lightingModel = .blinn
            material.diffuse.contents = color
            material.specular.contents = NSColor(white: 0.25, alpha: 1)
            material.shininess = 0.3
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
            parts.childNodes.forEach { $0.removeFromParentNode() }
            for part in report.parts + report.references {
                guard let mesh = meshes[part.name] else { continue }
                let geometry = mesh.geometry()
                // bought parts are shown, not made: a little see-through, as in the browser
                geometry.materials = [Self.material(.gray, transparency: report.references.contains { $0.name == part.name } ? 0.6 : 1)]
                let node = SCNNode(geometry: geometry)
                node.name = part.name
                parts.addChildNode(node)
            }
            cut = nil  // set again for the new materials
        }

        func setCut(_ asked: Cut?) {
            guard asked != cut else { return }
            cut = asked
            var plane = SCNVector4(0, 0, 1, 1e9)
            if let asked {
                let (low, high) = parts.boundingBox
                let lo = [low.x, low.y, low.z], hi = [high.x, high.y, high.z]
                let at = lo[asked.axis] + (hi[asked.axis] - lo[asked.axis]) * asked.at
                var n: [CGFloat] = [0, 0, 0]
                n[asked.axis] = asked.flipped ? -1 : 1
                plane = SCNVector4(n[0], n[1], n[2], asked.flipped ? -at : at)
            }
            cutPlane = asked == nil ? nil : SIMD4(Float(plane.x), Float(plane.y), Float(plane.z), Float(plane.w))
            let value = NSValue(scnVector4: plane)
            for node in parts.childNodes + overlayRoot.childNodes { node.geometry?.materials.forEach { $0.setValue(value, forKey: "cutPlane") } }
        }

        // the parts the preview draws, again only when it or what it looks like changed
        func showSketch(_ sketch: Sketch?, _ device: MTLDevice?, colors: [String: Int], hidden: Set<String>) -> Set<String> {
            if let last = sketchShown, last.id == sketch?.id, last.colors == colors, last.hidden == hidden, last.cut == cutPlane { return preview.shown }
            sketchShown = (sketch?.id, colors, hidden, cutPlane)
            return preview.show(sketch?.tree, device: device, model: model, colors: colors, hidden: hidden, cut: cutPlane)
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

        @objc func clicked(_ gesture: NSClickGestureRecognizer) {
            guard let view else { return }
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            let at = gesture.location(in: view)
            let hits = view.hitTest(at, options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true])
                .filter { $0.node.parent === parts }
                .filter { hit in  // not what the cut took away
                    guard let cut else { return true }
                    let p = hit.localCoordinates
                    let v = [p.x, p.y, p.z][cut.axis]
                    let (low, high) = parts.boundingBox
                    let lo = [low.x, low.y, low.z][cut.axis], hi = [high.x, high.y, high.z][cut.axis]
                    let plane = lo + (hi - lo) * cut.at
                    return cut.flipped ? v >= plane : v <= plane
                }
            guard let hit = hits.first else { return onClick(nil, .zero, 0, flags.contains(.option), flags.contains(.shift)) }
            let p = hit.localCoordinates
            // how far from an edge a click still means it: a few pixels at the click
            let distance = simd_distance(camera.simdWorldPosition, SIMD3<Float>(hit.worldCoordinates))
            let fov = Float(camera.camera?.fieldOfView ?? 35) * .pi / 180
            let reach = max(0.05, Double(7 * 2 * distance * tan(fov / 2) / Float(max(view.bounds.height, 1))))
            onClick(hit.node.name, SIMD3(Double(p.x), Double(p.y), Double(p.z)), reach, flags.contains(.option), flags.contains(.shift))
        }

        // looks at the whole model from the front right, above, like the browser's Angle view
        func frame(_ view: SCNView) {
            let (low, high) = parts.boundingBox
            let center = SCNVector3((low.x + high.x) / 2, (low.y + high.y) / 2, (low.z + high.z) / 2)
            let world = model.convertPosition(center, to: nil)
            let size = max(high.x - low.x, high.y - low.y, high.z - low.z, 1)
            let direction = simd_normalize(SIMD3<Float>(1, 0.8, 1.3))  // Y up here: x right, y up, z towards the viewer
            let distance = Float(size) * 2.2
            camera.simdPosition = SIMD3(Float(world.x), Float(world.y), Float(world.z)) + direction * distance
            camera.simdLook(at: SIMD3(Float(world.x), Float(world.y), Float(world.z)), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
            view.pointOfView = camera
            view.defaultCameraController.target = world
        }
    }
}
