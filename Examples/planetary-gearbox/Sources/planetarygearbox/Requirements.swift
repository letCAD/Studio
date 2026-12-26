// What the gearbox must meet, whatever the sliders say. `letcad build` fails when one isn't met.

// requirement: gap(carrier / lid, carrier / ring, carrier-plate / ring, carrier-plate / base) Case: Room around the carrier
let carrierRoom = 0.8
// requirement: gap(carrier / planet *, carrier-plate / planet *) Gears: Room beside the planets
let planetRoom = 0.4
