import Code2CADCore
import Metal
import SceneKit

// The instant preview in Metal: each part a box whose fragment shader marches a ray through the signed distance
// function that Code2CADCore's PreviewShader makes of the part, the same one the browser draws with WebGL.
// The parts are measured in the model's millimetres, Z up; the box's own node puts them where SceneKit shows them.
@MainActor
final class Preview {
    let root = SCNNode()  // under the model node, so in millimetres
    private var pieces: [String: Piece] = [:]
    private var libraries: [String: MTLLibrary] = [:]  // by the part's source: a shape compiled once, sizes are numbers
    private var failed: Set<String> = []  // sources Metal refused: those parts keep their meshes
    private(set) var shown: Set<String> = []

    // what one part's shader reads, set before each frame
    final class Piece: @unchecked Sendable {  // read on SceneKit's render thread too
        let node = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
        var source = ""
        var numbers: [SIMD4<Float>] = [.zero]
        var uniforms = Uniforms()
    }

    // as `SketchUniforms` in the shader, field for field
    struct Uniforms {
        var toModel = matrix_identity_float4x4  // world to the model's millimetres
        var toWorld = matrix_identity_float4x4
        var color = SIMD4<Float>(0.5, 0.6, 0.75, 1)  // linear
        var lo = SIMD4<Float>(repeating: 0), hi = SIMD4<Float>(repeating: 0)  // the box around the part
        var clip = SIMD4<Float>(0, 0, 1, 0)  // the cut: dropped where dot(xyz, p) > w
        var flags = SIMD4<Float>(repeating: 0)  // x: the cut is on, y: how wide the lines along its edges are, in pixels
        var line = SIMD4<Float>(0, 0, 0, 1)  // their colour, linear
    }

    // the parts it draws; the rest, raw shapes and parts that can't compile, keep their meshes
    @discardableResult
    func show(_ tree: PreviewTree?, device: MTLDevice?, model: SCNNode, pixels: CGFloat, colors: [String: Int], hidden: Set<String>, cut: SIMD4<Float>?) -> Set<String> {
        var names: Set<String> = []
        for piece in pieces.values { piece.node.isHidden = true }
        guard let tree, let device else { shown = []; return [] }
        let toWorld = model.simdWorldTransform
        for part in tree.parts ?? [] {
            guard part.opaque != true, let b = part.bounds, b.count == 6 else { continue }
            let compiled = PreviewShader.compile(part.node, for: .metal)
            guard let library = library(compiled.source, device) else { continue }
            names.insert(part.name)
            let piece = self.piece(part.name)
            if piece.source != compiled.source {
                piece.source = compiled.source
                piece.node.geometry?.firstMaterial = material(library, piece)
            }
            piece.numbers = stride(from: 0, to: compiled.numbers.count, by: 4).map {
                SIMD4(compiled.numbers[$0], compiled.numbers[$0 + 1], compiled.numbers[$0 + 2], compiled.numbers[$0 + 3])
            }
            let lo = SIMD3<Float>(Float(b[0]), Float(b[1]), Float(b[2])) - 0.05, hi = SIMD3<Float>(Float(b[3]), Float(b[4]), Float(b[5])) + 0.05
            piece.node.simdPosition = (lo + hi) / 2
            piece.node.simdScale = hi - lo
            let rgb = colors[part.name] ?? part.color ?? (part.ghost == true ? 0xd9c65a : 0x5b8ec4)  // a built part's is worked out already
            piece.uniforms.color = SIMD4(linear(rgb >> 16), linear(rgb >> 8), linear(rgb), 1)
            piece.uniforms.lo = SIMD4(lo, 0)
            piece.uniforms.hi = SIMD4(hi, 0)
            piece.uniforms.toWorld = toWorld
            piece.uniforms.toModel = toWorld.inverse
            piece.uniforms.clip = cut ?? SIMD4(0, 0, 1, 0)
            piece.uniforms.flags.x = cut == nil ? 0 : 1
            piece.uniforms.flags.y = Float(EdgeLines.Kind.sharp.width * pixels)
            let own = piece.uniforms.color
            piece.uniforms.line = SIMD4(EdgeLines.line(SIMD3(own.x, own.y, own.z), Float(EdgeLines.Kind.sharp.strength)), 1)
            piece.node.isHidden = hidden.contains(part.name)
        }
        shown = names
        return names
    }

    private func linear(_ channel: Int) -> Float {
        let c = Float(channel & 0xff) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private func piece(_ name: String) -> Piece {
        if let piece = pieces[name] { return piece }
        let piece = Piece()
        piece.node.name = name
        piece.node.renderingOrder = 5
        pieces[name] = piece
        root.addChildNode(piece.node)
        return piece
    }

    private func library(_ source: String, _ device: MTLDevice) -> MTLLibrary? {
        if let library = libraries[source] { return library }
        guard !failed.contains(source) else { return nil }
        do {
            let library = try device.makeLibrary(source: Self.header + source + Self.main, options: nil)
            libraries[source] = library
            return library
        } catch {
            NSLog("code2CAD preview: %@", "\(error)")
            failed.insert(source)
            return nil
        }
    }

    // not on the main actor: SceneKit calls the bindings on its render thread
    private nonisolated static func program(_ library: MTLLibrary, _ piece: Piece) -> SCNProgram {
        let program = SCNProgram()
        program.library = library
        program.vertexFunctionName = "sketchVertex"
        program.fragmentFunctionName = "sketchFragment"
        program.handleBinding(ofBufferNamed: "U", frequency: .perShadable) { [weak piece] stream, _, _, _ in
            guard let piece else { return }
            piece.numbers.withUnsafeBytes { stream.writeBytes(UnsafeMutableRawPointer(mutating: $0.baseAddress!), count: $0.count) }
        }
        program.handleBinding(ofBufferNamed: "u", frequency: .perShadable) { [weak piece] stream, _, _, _ in
            guard let piece else { return }
            withUnsafeBytes(of: piece.uniforms) { stream.writeBytes(UnsafeMutableRawPointer(mutating: $0.baseAddress!), count: $0.count) }
        }
        return program
    }

    private func material(_ library: MTLLibrary, _ piece: Piece) -> SCNMaterial {
        let material = SCNMaterial()
        material.program = Self.program(library, piece)
        material.cullMode = .front  // the box's far side, so the ray starts even with the camera inside the box
        material.writesToDepthBuffer = true
        material.readsFromDepthBuffer = true
        return material
    }

    // MARK: - the shader

    // the distance functions, as in the browser's preview.js, with the numbers passed along as `U`
    static let header = """
        #include <metal_stdlib>
        using namespace metal;

        // from SceneKit's scn_metal, field for field: that header comes with Xcode and isn't found when an app compiles a shader
        enum { SCNVertexSemanticPosition };
        struct SCNSceneBuffer {
          float4x4 viewTransform, inverseViewTransform, projectionTransform, viewProjectionTransform, viewToCubeTransform, lastFrameViewProjectionTransform;
          float4 ambientLightingColor, fogColor;
          float3 fogParameters;
          float2 inverseResolution;
          float time, sinTime, cosTime, random01, motionBlurIntensity, environmentIntensity;
          float4x4 inverseProjectionTransform, inverseViewProjectionTransform;
          float2 nearFar;
          float4 viewportSize;
          float4x4 inverseTransposeViewTransform;
          float4 clusterScale;
        };

        static float3 xf(constant float4* U, int k, float3 p) { return float3(dot(U[k].xyz, p) + U[k].w, dot(U[k + 1].xyz, p) + U[k + 1].w, dot(U[k + 2].xyz, p) + U[k + 2].w); }
        static float dot2(float2 v) { return dot(v, v); }

        // a flat outline at height 0 to h, its top and bottom edges rounded by rt and rb
        static float extrude(float d2, float z, float h, float rt, float rb) {
          float r = z > h * 0.5 ? rt : rb;
          float2 w = float2(d2 + r, abs(z - h * 0.5) - h * 0.5 + r);
          return min(max(w.x, w.y), 0.0) + length(max(w, float2(0.0))) - r;
        }
        // size: width, depth, height; round: upright edges, top edges, bottom edges
        static float sdBox(float3 q, float3 size, float3 round) {
          float2 d = abs(q.xy) - (size.xy * 0.5 - round.x);
          float d2 = length(max(d, float2(0.0))) + min(max(d.x, d.y), 0.0) - round.x;
          return extrude(d2, q.z, size.z, round.y, round.z);
        }
        static float sdCylinder(float3 q, float r, float h, float rt, float rb) { return extrude(length(q.xy) - r, q.z, h, rt, rb); }
        static float sdSlot(float3 q, float len, float width, float h) {
          return extrude(length(float2(max(abs(q.x) - (len - width) * 0.5, 0.0), q.y)) - width * 0.5, q.z, h, 0.0, 0.0);
        }
        // sdCone and sdOutline are after Inigo Quilez, MIT: see Sources/Code2CAD/viewer/vendor/LICENSE-distance-functions
        static float sdCone(float3 p, float r1, float r2, float h) {
          float hh = h * 0.5;
          float2 q = float2(length(p.xy), p.z - hh);
          float2 k1 = float2(r2, hh), k2 = float2(r2 - r1, h);
          float2 ca = float2(q.x - min(q.x, q.y < 0.0 ? r1 : r2), abs(q.y) - hh);
          float2 cb = q - k1 + k2 * clamp(dot(k1 - q, k2) / dot2(k2), 0.0, 1.0);
          float s = (cb.x < 0.0 && ca.y < 0.0) ? -1.0 : 1.0;
          return s * sqrt(min(dot2(ca), dot2(cb)));
        }
        // outlines are two points to a float4; a loft's two nearest outlines are mixed
        static float2 corner(constant float4* U, int k, int i) { float4 v = U[k + (i >> 1)]; return (i & 1) == 0 ? v.xy : v.zw; }
        static float sdOutline(constant float4* U, float2 p, int a, int b, float t, int n) {
          float2 before = mix(corner(U, a, n - 1), corner(U, b, n - 1), t);
          float d = 1e10, s = 1.0;
          for (int i = 0; i < n; i++) {
            float2 at = mix(corner(U, a, i), corner(U, b, i), t);
            float2 e = before - at, w = p - at;
            d = min(d, dot2(w - e * clamp(dot(w, e) / max(dot2(e), 1e-12), 0.0, 1.0)));
            bool3 c = bool3(p.y >= at.y, p.y < before.y, e.x * w.y > e.y * w.x);
            if (all(c) || !any(c)) s = -s;
            before = at;
          }
          return s * sqrt(d);
        }
        static float sdOutline(constant float4* U, float2 p, int k, int n) { return sdOutline(U, p, k, k, 0.0, n); }
        static float sdLoft(constant float4* U, float3 q, int heights, int sections, int k, int n) {
          int each = (n + 1) / 2, s = 0;
          float low = U[heights].x, high = low, from = low;
          for (int i = 1; i < sections; i++) {
            high = U[heights + (i >> 2)][i & 3];
            if (i == sections - 1 || q.z < high) { s = i - 1; break; }
            from = high;
          }
          float t = clamp((q.z - from) / max(high - from, 1e-6), 0.0, 1.0);
          int last = sections - 1;
          float top = U[heights + (last >> 2)][last & 3];
          float d2 = sdOutline(U, q.xy, k + s * each, k + (s + 1) * each, t, n);
          return extrude(d2, q.z - low, top - low, 0.0, 0.0);
        }
        // a tube of radius r, round at the corners and flat at both ends
        static float sdCable(constant float4* U, float3 p, int k, int n, float r) {
          float d = 1e10;
          for (int i = 1; i < n; i++) {
            float3 a = U[k + i - 1].xyz, e = U[k + i].xyz - a, w = p - a;
            float l = length(e), t = dot(w, e) / max(l, 1e-6);
            float past = max(i == 1 ? -t : -1e10, i == n - 1 ? t - l : -1e10);
            float side = length(w - e / max(l, 1e-6) * (past > 0.0 ? t : clamp(t, 0.0, l))) - r;
            d = min(d, past > 0.0 ? length(float2(max(side, 0.0), past)) : max(side, past));
          }
          return d;
        }
        // outside the turn from +X counterclockwise to the angle whose cosine and sine are c and s
        static float wedge(float2 p, float c, float s, float wide) {
          float start = -p.y, end = p.y * c - p.x * s;
          return wide > 0.5 ? min(start, end) : max(start, end);
        }
        // at least how far outside an outline's rectangle and its heights: from there its sides needn't be measured
        static float beyond(constant float4* U, float3 q, int k, float low, float high) {
          float4 r = U[k];
          return max(max(max(r.x - q.x, q.x - r.z), max(r.y - q.y, q.y - r.w)), max(low - q.z, q.z - high));
        }

        """

    // the ray, in the model's millimetres: from the camera through the box, to the surface
    static let main = """

        struct SketchUniforms {
          float4x4 toModel, toWorld;
          float4 color, lo, hi, clip, flags, line;
        };
        struct SketchNodeBuffer { float4x4 modelTransform; };
        struct SketchIn { float3 position [[attribute(SCNVertexSemanticPosition)]]; };
        struct SketchVary { float4 position [[position]]; float3 world; };
        struct SketchOut { float4 color [[color(0)]]; float depth [[depth(any)]]; };

        vertex SketchVary sketchVertex(SketchIn in [[stage_in]], constant SCNSceneBuffer& scn_frame [[buffer(0)]],
                                       constant SketchNodeBuffer& scn_node [[buffer(1)]]) {
          SketchVary out;
          float4 world = scn_node.modelTransform * float4(in.position, 1.0);
          out.world = world.xyz;
          out.position = scn_frame.viewProjectionTransform * world;
          return out;
        }

        static float distanceTo(constant float4* U, constant SketchUniforms& u, float3 p) {
          float d = shape(p, U);
          return u.flags.x > 0.5 ? max(d, dot(u.clip.xyz, p) - u.clip.w) : d;
        }

        static float2 inBox(constant SketchUniforms& u, float3 ro, float3 rd) {
          float3 inv = 1.0 / rd;
          float3 a = (u.lo.xyz - ro) * inv, b = (u.hi.xyz - ro) * inv;
          float3 lo = min(a, b), hi = max(a, b);
          return float2(max(max(lo.x, lo.y), max(lo.z, 0.0)), min(min(hi.x, hi.y), hi.z));
        }

        // how much of the pixel an edge covers, as in the browser's preview.js: beside a corner, a step along the surface one
        // way leaves it and a step the other way doesn't
        static float edgeAt(constant float4* U, float3 p, float3 n, float w) {
          p -= n * shape(p, U);
          float here = shape(p, U), off = 0.0;
          float3 across = normalize(abs(n.z) < 0.7 ? cross(n, float3(0.0, 0.0, 1.0)) : cross(n, float3(1.0, 0.0, 0.0))), up = cross(n, across);
          for (int i = 0; i < 4; i++) {
            float a = float(i) * 0.7853982;
            float3 along = (across * cos(a) + up * sin(a)) * w;
            off = max(off, abs(0.5 * (shape(p + along, U) + shape(p - along, U)) - here));
          }
          return smoothstep(0.15, 0.3, off / w);
        }

        fragment SketchOut sketchFragment(SketchVary in [[stage_in]], constant SCNSceneBuffer& scn_frame [[buffer(0)]],
                                          constant SketchUniforms& u [[buffer(2)]], constant float4* U [[buffer(3)]]) {
          float3 camera = (scn_frame.inverseViewTransform * float4(0.0, 0.0, 0.0, 1.0)).xyz;
          float3 ro = (u.toModel * float4(camera, 1.0)).xyz;
          float3 rd = normalize((u.toModel * float4(in.world, 1.0)).xyz - ro);
          float2 span = inBox(u, ro, rd);
          float t = span.x, d = 1e5;
          bool hit = false;
          for (int i = 0; i < 256 && t < span.y; i++) {
            d = distanceTo(U, u, ro + rd * t);
            if (abs(d) < max(0.0004 * t, 0.002)) { hit = true; break; }
            t += d;
          }
          if (!hit && !(t < span.y && d < 0.004 * t)) discard_fragment();  // along a face, out of steps but on it
          float3 p = ro + rd * t;
          float h = max(0.0005 * t, 0.002);
          float3 n = float3(0.0);
          for (int i = 0; i < 4; i++) {
            float3 k = float3(i == 0 || i == 3 ? 1.0 : -1.0, i == 2 || i == 3 ? 1.0 : -1.0, i == 1 || i == 3 ? 1.0 : -1.0);
            n += k * distanceTo(U, u, p + k * h);
          }
          n = normalize(n);
          if (dot(n, rd) > 0.0) n = -n;
          // a light from the camera and a sky above, Z up, close to the meshes' lights
          float3 light = -rd;
          float sky = 0.5 * n.z + 0.5;
          float3 hemi = mix(float3(0.247, 0.275, 0.351), float3(1.0), sky) * 2.0;
          float lambert = max(dot(n, light), 0.0) * 2.2;
          float spec = pow(max(dot(n, normalize(light - rd)), 0.0), 24.0) * 0.12 * lambert;
          float3 albedo = u.color.rgb;
          bool cut = u.flags.x > 0.5 && abs(dot(u.clip.xyz, p) - u.clip.w) < max(0.001 * t, 0.004);
          if (cut) albedo *= 0.75;
          float wide = u.flags.y * t * 2.0 / (scn_frame.projectionTransform[1][1] * scn_frame.viewportSize.y);
          float line = cut ? 0.0 : edgeAt(U, p, n, wide);
          SketchOut out;
          out.color = float4(mix(albedo * (hemi + lambert) / 3.14159265 + spec, u.line.rgb, line), u.color.a);
          float4 clip = scn_frame.viewProjectionTransform * (u.toWorld * float4(p, 1.0));
          out.depth = clip.z / clip.w;
          return out;
        }
        """
}
