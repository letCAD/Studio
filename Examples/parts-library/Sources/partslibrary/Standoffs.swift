import Parts

struct Standoffs: Assembly {

    let spacing = 20

    var body: some Assembly {
        let sizes: [Metric] = [.m2, .m2_5, .m3, .m4, .m5]

        for (i, size) in sizes.enumerated() {
            Standoff(size, height: 20)
                .offset(x: i * spacing)
                .part("standoff \(size)")
            // with a stud, upside down to stand on its flat end
            Standoff(size, height: 10, stud: 6)
                .rotated(180, around: .x)
                .offset(x: i * spacing, y: spacing, z: 10)
                .part("standoff \(size) with stud")
        }
    }
}
