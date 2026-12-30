import Parts

// Each board on a plate, held on posts by its screw holes. The ESP32 and the XIAO have none, so they only lie on theirs.
struct CircuitBoards: Assembly {

    let spacing = 105
    let rows = 70
    let columns: Int = 3

    var body: some Assembly {
        for (i, model) in CircuitBoard.Model.allCases.enumerated() {
            let board = CircuitBoard(model)
            let height: Double = board.screw == nil ? 0 : 5

            Group {
                Box(board.length + 6, board.width + 6, 2)
                if height > 0 { board.posts(height: height).offset(z: 2 + height) }
            }
            .offset(x: i % columns * spacing, y: i / columns * rows)
            .part("\(model.rawValue) mount")
            board
                .offset(x: i % columns * spacing, y: i / columns * rows, z: 2 + height)
                .ghost("\(model.rawValue) board")
        }
    }
}
