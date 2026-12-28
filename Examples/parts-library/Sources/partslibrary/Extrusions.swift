import Parts

struct Extrusions: Assembly {

    let length: Double

    var body: some Assembly {
        for (i, size) in Extrusion.Size.allCases.enumerated() {
            Extrusion(size, length: length)
                .offset(x: Double(i) * 40)
                .part("extrusion 20\(20 * size.units)")
        }
    }
}
