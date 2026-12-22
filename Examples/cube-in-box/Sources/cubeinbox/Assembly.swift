import LetCAD

struct CubeInBox: Assembly {
    var body: some Assembly {
        Container {
            Cube()
        }
    }
}
