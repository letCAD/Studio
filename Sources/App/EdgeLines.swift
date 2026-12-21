import AppKit
import SceneKit

// The lines along a part's edges, over its shaded faces, as CAD apps draw them. Metal's own lines are one pixel wide, so
// each piece of a line is a flat strip that the shader turns to the camera and makes as wide as wanted, as the browser's
// edges.js does with WebGL. The widths and colours are the same in both.
struct EdgeLines: Decodable, Sendable {
    var sharp: [[Float]] = []  // x, y, z of each point along the edge
    var smooth: [[Float]] = []  // where a fillet runs into its face, drawn fainter

    static func load(_ url: URL) async -> EdgeLines? {
        guard let (data, response) = try? await URLSession.shared.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(EdgeLines.self, from: data)
    }

    enum Kind: String, CaseIterable {
        case sharp, smooth
        var width: CGFloat { self == .sharp ? 1.3 : 0.8 }  // in points
        var strength: CGFloat { self == .sharp ? 0.96 : 0.5 }
    }

    // a node for each kind, named after it
    @MainActor
    func nodes() -> [SCNNode] {
        Kind.allCases.compactMap { kind in
            guard let geometry = Self.strips(kind == .sharp ? sharp : smooth) else { return nil }
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.isDoubleSided = true
            material.writesToDepthBuffer = false
            material.shaderModifiers = [.geometry: Self.strip, .fragment: ModelView.Coordinator.cutShader]
            material.setValue(NSValue(scnVector4: SCNVector4(0, 0, 1, 1e9)), forKey: "cutPlane")
            material.setValue(NSNumber(value: Float(kind.width * 2)), forKey: "lineWidth")
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.name = kind.rawValue
            node.renderingOrder = 1
            return node
        }
    }

    // four corners for each piece: where it is, the other end in the normal, and which side and end in the texture coordinate
    private static func strips(_ lines: [[Float]]) -> SCNGeometry? {
        var at: [SCNVector3] = [], other: [SCNVector3] = [], corner: [CGPoint] = [], indices: [Int32] = []
        for line in lines {
            for i in stride(from: 3, to: line.count - 2, by: 3) {
                let a = SCNVector3(line[i - 3], line[i - 2], line[i - 1]), b = SCNVector3(line[i], line[i + 1], line[i + 2])
                let first = Int32(at.count)
                at += [a, a, b, b]
                other += [b, b, a, a]
                corner += [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
                indices += [first, first + 1, first + 2, first, first + 2, first + 3]
            }
        }
        guard !indices.isEmpty else { return nil }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: at), SCNGeometrySource(normals: other), SCNGeometrySource(textureCoordinates: corner)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    private static let strip = """
        #pragma arguments
        float lineWidth;
        #pragma body
        float4 here = scn_node.modelViewTransform * float4(_geometry.position.xyz, 1.0);
        float4 there = scn_node.modelViewTransform * float4(_geometry.normal, 1.0);
        float near = -0.01;
        if (here.z > near && there.z < near) { here = mix(here, there, (here.z - near) / (here.z - there.z)); }
        else if (there.z > near && here.z < near) { there = mix(there, here, (there.z - near) / (there.z - here.z)); }
        float2 along = here.xy / here.z - there.xy / there.z;
        along = dot(along, along) > 0.0 ? normalize(along) : float2(1.0, 0.0);
        if (_geometry.texcoords[0].y > 0.5) { along = -along; }
        float pixel = 2.0 / (scn_frame.projectionTransform[1][1] * scn_frame.viewportSize.y);
        here.xy += float2(-along.y, along.x) * (_geometry.texcoords[0].x - 0.5) * lineWidth * pixel * -here.z;
        // a little nearer at the same place on screen, so its own faces don't cover it
        here.xyz *= 1.0 - 2.0 * lineWidth * pixel;
        _geometry.position = scn_node.inverseModelViewTransform * here;
        _geometry.normal = float3(0.0, 0.0, 1.0);
        """

    // the part's own colour, darkened, or lightened when it is too dark for that to show. Opaque, so lines that meet don't
    // darken each other. Mixed in linear light, as the browser does
    static func color(_ part: NSColor, _ strength: CGFloat) -> NSColor {
        let mixed = line(linear(part), Float(strength))
        func encoded(_ v: Float) -> CGFloat { CGFloat(v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055) }
        return NSColor(srgbRed: encoded(mixed.x), green: encoded(mixed.y), blue: encoded(mixed.z), alpha: 1)
    }

    // the same, from and to linear light
    static func line(_ c: SIMD3<Float>, _ strength: Float) -> SIMD3<Float> {
        let dim = simd_dot(c, SIMD3(0.2126, 0.7152, 0.0722)) < 0.02
        return simd_mix(c, dim ? light : dark, SIMD3(repeating: dim ? strength * 0.3 : strength))
    }
    private static let dark = linear(nsColor(0x10151d)), light = linear(nsColor(0xf4f4f5))

    private static func linear(_ color: NSColor) -> SIMD3<Float> {
        let c = color.usingColorSpace(.sRGB) ?? .gray
        func one(_ v: CGFloat) -> Float { Float(v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)) }
        return SIMD3(one(c.redComponent), one(c.greenComponent), one(c.blueComponent))
    }
}
