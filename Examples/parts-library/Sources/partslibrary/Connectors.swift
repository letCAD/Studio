import Parts

// The connectors, and behind them a panel with the opening for each. The last one is for a USB-C cable's plug.
struct Connectors: Assembly {

    let spacing = 50
    let pins: Double

    var body: some Assembly {
        let ph = JST(.ph, pins: pins), xh = JST(.xh, pins: pins)

        ph.header
            .part("JST PH header")
        xh.header
            .offset(x: spacing)
            .part("JST XH header")
        USBC.receptacle()
            .offset(x: 2 * spacing)
            .part("USB-C receptacle")

        Box(4 * spacing, 14, 2)
            .cut(on: .top) {
                ph.cutout().at(x: -1.5 * spacing)
                xh.cutout().at(x: -0.5 * spacing)
                USBC.cutout().at(x: 0.5 * spacing)
                USBC.plugCutout().at(x: 1.5 * spacing)
            }
            .offset(x: 1.5 * spacing, y: 20)
            .part("connector panel")
    }
}
