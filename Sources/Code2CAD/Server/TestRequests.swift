import Code2CADCore
import Foundation

// how far a part bends
extension Requests {
    func simulation(_ request: Request) -> Answer { .json(tests.page) }

    private struct Edit: Decodable { let old, new: SimulationFile }

    func saveSimulation(_ request: Request) throws -> Answer {
        let edit = try request.json(Edit.self)
        try tests.save(edit.new, over: edit.old)
        return .done()
    }

    // answers with where the result will be, once /state has no test under way
    func simulate(_ request: Request) throws -> Answer {
        let folder = try tests.start(try request.json("id"))
        return .json(["result": Served.address(of: folder) + "result.json"])
    }

    func stopSimulating(_ request: Request) -> Answer {
        tests.stop()
        return .done()
    }

    func install(_ request: Request) throws -> Answer {
        try request.needJSON()
        try tests.installer.start()
        return .text("")
    }

    func stopInstalling(_ request: Request) -> Answer {
        tests.installer.stop()
        return .done()
    }
}
