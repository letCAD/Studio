import LetCAD

struct CubeAndCube2: Assembly {
    var body: some Assembly {
        Cube()
        Cube2().offset(x: 60)
    }
}
