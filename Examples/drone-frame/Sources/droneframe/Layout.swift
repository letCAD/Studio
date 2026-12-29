import Parts

// Where everything goes, seen from above, which the plates and the arms agree on. The front is at -Y.
struct Layout {

    static let screw = Metric.m3

    let propeller: Double  // diameter
    let gap = 26.0         // between two propellers

    var side: Double { propeller + gap }             // between two motors
    var reach: Double { side / 2.0.squareRoot() }    // from the middle to a motor
    var motors: [SIMD2<Double>] { Pattern.corners(side, side) }

    // the arms' screws. The outer ones are in the holes that flight controllers have
    var stack: [SIMD2<Double>] { Pattern.circle(4, d: 2 * Arm.outer, startingAt: 45) }
    var inner: [SIMD2<Double>] { Pattern.circle(4, d: 2 * Arm.inner, startingAt: 45) }

    // the plates are as long as the propellers leave room for
    let end = 15.0  // half of the width at the front and the back
    var half: Double {
        let tip = propeller / 2 + 4, beside = side / 2 - end
        return side / 2 - (tip * tip - beside * beside).squareRoot()
    }
    var posts: [SIMD2<Double>] { Pattern.corners(2 * end - 9, 2 * half - 10) }

    // wide around the electronics, narrow between the propellers
    var plate: some Profile {
        let wide = 20.5
        return Outline([[-end, -half], [end, -half], [end, -wide - 6], [wide, -wide], [wide, wide], [end, wide + 6],
                        [end, half], [-end, half], [-end, wide + 6], [-wide, wide], [-wide, -wide], [-end, -wide - 6]])
            .fillet(3)
    }
}
