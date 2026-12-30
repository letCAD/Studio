import Parts

struct Nuts: Assembly {

    let size: Metric
    let spacing: Double

    var body: some Assembly {
        let insert = HeatSetInsert(size)

        HexNut(size)
            .part("hex nut")
        HexNut(size, style: .thin)
            .offset(x: spacing)
            .part("thin nut")
        Washer(size)
            .offset(x: 2 * spacing)
            .part("washer")
        insert
            .offset(x: 3 * spacing, z: insert.length)
            .part("heat-set insert")
        // the wide one is only made for M3
        HeatSetInsert(.m3, style: .wide)
            .offset(x: 3 * spacing, y: spacing, z: 4)
            .part("wide heat-set insert")
    }
}
