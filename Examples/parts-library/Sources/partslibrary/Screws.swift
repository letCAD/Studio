import Parts

// Standing on their tips. The threads are left smooth, which builds fast.
struct Screws: Assembly {

    let size: Metric
    let length: Double
    let spacing: Double

    var body: some Assembly {
        SocketHeadScrew(size, length: length)
            .offset(z: length)
            .part("socket head screw")
        ButtonHeadScrew(size, length: length)
            .offset(x: spacing, z: length)
            .part("button head screw")
        CountersunkScrew(size, length: length)
            .offset(x: 2 * spacing, z: length)
            .part("countersunk screw")
    }
}
