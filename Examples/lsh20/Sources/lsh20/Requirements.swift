// What the case must meet, whatever the sliders say. The viewer lists them above the sliders and checks the walls and
// gaps after each exact build; `c2c build` fails when one isn't met, so CI does too. They are changed here, on purpose.

// code2cad: requirement wall(cup, cap) Print: Thinnest wall
let thinnestWall = 1.0
// code2cad: requirement gap(battery / cap) Battery: Room around the cell
let batteryRoom = 0.4
// code2cad: requirement Print: Label depth
let labelDepth = 0.6
