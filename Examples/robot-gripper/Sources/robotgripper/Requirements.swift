// What the gripper must meet, whatever the sliders say. `letcad build` fails when one isn't met.

// requirement: gap(* arm / base, * arm / cover, * finger / * arm) Arms: Room above and below
let armRoom = 0.4
// requirement: gap(* finger / cover, * finger / base) Fingers: Room around the body
let fingerRoom = 1
