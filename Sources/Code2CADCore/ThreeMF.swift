#if canImport(Compression)
import Compression
#else
import Zlib
#endif
import Foundation

// 3MF files for slicers: the triangles of the STLs with what an STL can't hold, that they are millimetres, each part's
// name and its colour. Only the core specification is used (https://3mf.io/spec), which every slicer reads
public enum ThreeMF {
    public struct Item: Sendable {
        public let name: String
        public let positions: [Float]  // nine numbers a triangle, as STL.read gives them
        public let color: Int  // 0xRRGGBB

        public init(name: String, positions: [Float], color: Int) {
            (self.name, self.positions, self.color) = (name, positions, color)
        }
    }

    // Each item is an object of its own, moved next to the others and down onto the bed at z = 0: a slicer takes the
    // places in the file as they are, so parts left where they fit together would be printed inside each other or in the air
    public static func write(title: String, _ items: [Item]) -> Data {
        let types = #"<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>"#
        let links = #"<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>"#
        return packed([("[Content_Types].xml", Data(types.utf8)), ("_rels/.rels", Data(links.utf8)), ("3D/3dmodel.model", model(title: title, items))])
    }

    // the same places in one STL, which has no names or colours
    public static func stl(_ items: [Item]) -> Data {
        let meshes = items.map { Mesh($0.positions) }
        return STL.write(zip(meshes, placed(meshes)).flatMap { mesh, move in
            mesh.triangles.flatMap { [$0.x, $0.y, $0.z] }.flatMap { corner -> [Float] in
                let p = mesh.vertices[Int(corner)] &+ move
                return [Float(p.x) / 1000, Float(p.y) / 1000, Float(p.z) / 1000]
            }
        })
    }

    static func model(title: String, _ items: [Item]) -> Data {
        let meshes = items.map { Mesh($0.positions) }
        var colors: [Int] = []
        for item in items where !colors.contains(item.color) { colors.append(item.color) }
        var xml = Data()
        func put(_ s: String) { xml.append(contentsOf: s.utf8) }
        put(#"<?xml version="1.0" encoding="UTF-8"?>"# + "\n")
        put(#"<model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02">"# + "\n")
        put("<metadata name=\"Title\">\(escaped(title))</metadata>\n<metadata name=\"Application\">letCAD Studio</metadata>\n<resources>\n<basematerials id=\"1\">\n")
        for color in colors {
            let hex = "#" + String(format: "%06X", color)
            put("<base name=\"\(hex)\" displaycolor=\"\(hex)\"/>\n")
        }
        put("</basematerials>\n")
        for (n, (item, mesh)) in zip(items, meshes).enumerated() {
            put("<object id=\"\(n + 2)\" type=\"model\" name=\"\(escaped(item.name))\" pid=\"1\" pindex=\"\(colors.firstIndex(of: item.color)!)\"><mesh><vertices>\n")
            mesh.write(to: &xml)
            put("</mesh></object>\n")
        }
        put("</resources>\n<build>\n")
        for (n, move) in placed(meshes).enumerated() {
            put("<item objectid=\"\(n + 2)\" transform=\"1 0 0 0 1 0 0 0 1 \(mm(move.x)) \(mm(move.y)) \(mm(move.z))\"/>\n")
        }
        put("</build>\n</model>\n")
        return xml
    }

    // corners shared between triangles, in whole thousandths of a millimetre: an STL repeats them, and a 3MF whose triangles
    // don't share corners has open edges. `openEdges` checks each part's mesh on the same grid
    struct Mesh {
        private(set) var vertices: [SIMD3<Int32>] = []
        private(set) var triangles: [SIMD3<Int32>] = []
        private(set) var low = SIMD3<Int32>.zero, high = SIMD3<Int32>.zero

        init(_ positions: [Float]) {
            var ids: [SIMD3<Int32>: Int32] = [:]
            ids.reserveCapacity(positions.count / 18)
            triangles.reserveCapacity(positions.count / 9)
            func corner(_ i: Int) -> Int32 {
                let p = SIMD3(Int32((Double(positions[i]) * 1000).rounded()), Int32((Double(positions[i + 1]) * 1000).rounded()), Int32((Double(positions[i + 2]) * 1000).rounded()))
                if let id = ids[p] { return id }
                let id = Int32(vertices.count)
                ids[p] = id
                vertices.append(p)
                return id
            }
            for i in stride(from: 0, to: positions.count - 8, by: 9) {
                let t = SIMD3(corner(i), corner(i + 3), corner(i + 6))
                if t.x != t.y && t.y != t.z && t.x != t.z { triangles.append(t) }  // a sliver closed up, which 3MF doesn't allow
            }
            guard let first = vertices.first else { return }
            (low, high) = vertices.reduce(into: (first, first)) { $0.0 = pointwiseMin($0.0, $1); $0.1 = pointwiseMax($0.1, $1) }
        }

        func write(to xml: inout Data) {
            var out: [UInt8] = []
            out.reserveCapacity(vertices.count * 48 + triangles.count * 44)
            func put(_ s: StaticString) { s.withUTF8Buffer { out.append(contentsOf: $0) } }
            for v in vertices {
                put("<vertex x=\""); out.append(contentsOf: mm(v.x).utf8)
                put("\" y=\""); out.append(contentsOf: mm(v.y).utf8)
                put("\" z=\""); out.append(contentsOf: mm(v.z).utf8)
                put("\"/>\n")
            }
            put("</vertices><triangles>\n")
            for t in triangles {
                put("<triangle v1=\""); out.append(contentsOf: String(t.x).utf8)
                put("\" v2=\""); out.append(contentsOf: String(t.y).utf8)
                put("\" v3=\""); out.append(contentsOf: String(t.z).utf8)
                put("\"/>\n")
            }
            put("</triangles>")
            xml.append(contentsOf: out)
        }
    }

    // in rows, 5 mm apart, about as wide as deep; how far each mesh moves
    static func placed(_ meshes: [Mesh]) -> [SIMD3<Int32>] {
        let gap = 5000.0
        let sizes = meshes.map { SIMD2(Double($0.high.x) - Double($0.low.x), Double($0.high.y) - Double($0.low.y)) }
        let area = sizes.reduce(0) { $0 + ($1.x + gap) * ($1.y + gap) }
        let width = max(sizes.map(\.x).max() ?? 0, area.squareRoot())
        var x = 0.0, y = 0.0, depth = 0.0
        return zip(meshes, sizes).map { mesh, size in
            if x > 0 && x + size.x > width { (x, y, depth) = (0, y + depth + gap, 0) }
            defer { x += size.x + gap; depth = max(depth, size.y) }
            return SIMD3(Int32(x) - mesh.low.x, Int32(y) - mesh.low.y, -mesh.low.z)
        }
    }

    // thousandths as millimetres, 12345 as 12.345
    static func mm(_ v: Int32) -> String {
        let size = v.magnitude, rest = size % 1000
        let whole = (v < 0 ? "-" : "") + String(size / 1000)
        return rest == 0 ? whole : whole + (rest < 10 ? ".00" : rest < 100 ? ".0" : ".") + String(rest)
    }

    private static func escaped(_ s: String) -> String {
        var out = ""
        for c in s.unicodeScalars {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: if c.value >= 32 { out.unicodeScalars.append(c) }  // XML has no way to write the others
            }
        }
        return out
    }

    // a zip of a few files, the package a 3MF is. No dates, so the same model gives the same file
    static func packed(_ files: [(name: String, data: Data)]) -> Data {
        var out = Data(), directory = Data()
        func bytes(_ values: [(Int, Int)]) -> Data {  // value and how many bytes, little endian
            Data(values.flatMap { value, count in (0..<count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } })
        }
        for file in files {
            let small = deflated(file.data)
            let body = small ?? file.data
            // version 2.0, UTF-8 names, deflate or stored, 1 January 1980, checksum, sizes, the name's length, nothing extra
            let about = bytes([(20, 2), (0x800, 2), (small == nil ? 0 : 8, 2), (0, 2), (0x21, 2), (Int(crc32(file.data)), 4), (body.count, 4), (file.data.count, 4),
                               (file.name.utf8.count, 2), (0, 2)])
            directory += bytes([(0x02014b50, 4), (20, 2)]) + about + bytes([(0, 2), (0, 2), (0, 2), (0, 4), (out.count, 4)]) + Data(file.name.utf8)
            out += bytes([(0x04034b50, 4)]) + about + Data(file.name.utf8) + body
        }
        let start = out.count
        return out + directory + bytes([(0x06054b50, 4), (0, 2), (0, 2), (files.count, 2), (files.count, 2), (directory.count, 4), (start, 4), (0, 2)])
    }

    // nil when it doesn't get smaller
    // for the pictures too
    public static func deflated(_ data: Data) -> Data? {
        guard data.count > 64 else { return nil }
        var out = Data(count: data.count)
        #if canImport(Compression)
        let size = out.withUnsafeMutableBytes { to in
            data.withUnsafeBytes { from in
                compression_encode_buffer(to.bindMemory(to: UInt8.self).baseAddress!, to.count, from.bindMemory(to: UInt8.self).baseAddress!, from.count, nil, COMPRESSION_ZLIB)
            }
        }
        #else
        var stream = z_stream()
        // -15: deflate alone, without zlib's header, as a zip holds it
        guard deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { deflateEnd(&stream) }
        let size = out.withUnsafeMutableBytes { to in
            data.withUnsafeBytes { from in
                stream.next_in = UnsafeMutablePointer(mutating: from.bindMemory(to: UInt8.self).baseAddress!)
                stream.avail_in = UInt32(from.count)
                stream.next_out = to.bindMemory(to: UInt8.self).baseAddress!
                stream.avail_out = UInt32(to.count)
                return deflate(&stream, Z_FINISH) == Z_STREAM_END ? to.count - Int(stream.avail_out) : 0
            }
        }
        #endif
        return size == 0 ? nil : out.prefix(size)
    }

    private static let crcTable: [UInt32] = (0..<256).map { n in (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xedb88320 ^ (c >> 1) : c >> 1 } }

    static func crc32(_ data: Data) -> UInt32 {
        crcTable.withUnsafeBufferPointer { table in
            data.withUnsafeBytes { ~$0.reduce(UInt32.max) { table[Int(UInt8(truncatingIfNeeded: $0) ^ $1)] ^ ($0 >> 8) } }
        }
    }
}
