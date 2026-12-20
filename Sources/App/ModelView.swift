import AppKit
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

// the colour of a part: its own, else its layer's, else the browser viewer's grey blue
func partColor(_ part: Report.Part, _ report: Report) -> NSColor {
    let rgb = part.color ?? report.layers.first { $0.label == part.layer }?.color ?? 0x8fa6bf
    return NSColor(srgbRed: CGFloat((rgb >> 16) & 0xff) / 255, green: CGFloat((rgb >> 8) & 0xff) / 255, blue: CGFloat(rgb & 0xff) / 255, alpha: 1)
}

// The model in SceneKit, which draws with Metal. Drag to turn, scroll or pinch to zoom, ⌥ or two fingers to pan.
struct ModelView: NSViewRepresentable {
    let report: Report?
    let meshes: [String: Mesh]
    let hidden: Set<String>
    let selected: String?
    let resetToken: Int  // changes to put the camera back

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
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let coordinator = context.coordinator
        if let report, coordinator.shownId != report.id {
            coordinator.show(report, meshes)
            if !coordinator.framed { coordinator.frame(view); coordinator.framed = true }
        }
        if coordinator.resetToken != resetToken {
            coordinator.resetToken = resetToken
            coordinator.frame(view)
        }
        for node in coordinator.model.childNodes {
            node.isHidden = hidden.contains(node.name ?? "")
            let material = node.geometry?.firstMaterial
            material?.emission.contents = node.name == selected ? NSColor.systemPink.withAlphaComponent(0.35) : NSColor.black
        }
    }

    @MainActor
    final class Coordinator {
        let scene = SCNScene()
        let model = SCNNode()  // in the model's millimetres, Z up as in code2CAD
        let camera = SCNNode()
        var shownId: String?
        var framed = false
        var resetToken = 0

        init() {
            model.eulerAngles.x = -.pi / 2  // SceneKit is Y up
            scene.rootNode.addChildNode(model)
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

        func show(_ report: Report, _ meshes: [String: Mesh]) {
            shownId = report.id
            model.childNodes.forEach { $0.removeFromParentNode() }
            for part in report.parts + report.references {
                guard let mesh = meshes[part.name] else { continue }
                let geometry = mesh.geometry()
                let material = SCNMaterial()
                material.lightingModel = .blinn
                material.diffuse.contents = partColor(part, report)
                material.specular.contents = NSColor(white: 0.25, alpha: 1)
                material.shininess = 0.3
                material.isDoubleSided = true
                // bought parts are shown, not made: a little see-through, as in the browser
                if report.references.contains(where: { $0.name == part.name }) { material.transparency = 0.6 }
                geometry.materials = [material]
                let node = SCNNode(geometry: geometry)
                node.name = part.name
                model.addChildNode(node)
            }
        }

        // looks at the whole model from the front right, above, like the browser's Angle view
        func frame(_ view: SCNView) {
            let (low, high) = model.boundingBox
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
