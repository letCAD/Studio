import Code2CADCore
import Foundation

// the viewer of a model whose code isn't compiled yet: every build is made by the model's own program, once there is one
private struct Uncompiled: Design {
    static var parameters: [Parameter<Uncompiled>] { [] }
    func assemble(draft: Bool, only: Set<String>?) throws -> Assembly { throw BuildError("the model isn't compiled yet") }
}

// the program in Sources/Viewer, told where the model is, see Prebuilt.arguments, then as any runner
public func viewPrebuilt() -> Never {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard arguments.count > 5, arguments[5] == "view" else {
        print("usage: <package> <model's folder> <its Swift files> <module> <Studio's folder> view [port] [--no-open]")
        exit(2)
    }
    let place = Project(root: URL(fileURLWithPath: arguments[0]), folder: URL(fileURLWithPath: arguments[1]), sources: URL(fileURLWithPath: arguments[2]), module: arguments[3])
    run(Uncompiled.self, place, code2cad: URL(fileURLWithPath: arguments[4]), arguments: Array(arguments.dropFirst(5)), ready: nil, compiled: false)
}

extension Report {
    // The files the page shows, without those only other programs use: STEP, 3MF
    var shownFiles: [String] {
        (parts + references).flatMap { [$0.file, $0.edges].compactMap { $0 } } + (clearance?.fits.compactMap(\.file) ?? [])
    }

    // what is kept of it in git: the same for the same model, so without the times
    func prebuilt() throws -> Data {
        guard var fields = try JSONSerialization.jsonObject(with: JSONEncoder().encode(self)) as? [String: Any] else { throw BuildError("the report can't be written") }
        for name in ["started", "steps", "shapes"] { fields[name] = nil }
        (fields["id"], fields["seconds"]) = (Prebuilt.name, 0)
        return try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
    }
}
