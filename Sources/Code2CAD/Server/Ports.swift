import Code2CADCore
import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// The port to show the model on: the one asked for when it's free or already shows this model (the server then
// just opens it), otherwise the next one that is, so `c2c` in another model doesn't open the one already running
func viewerPort(for project: Project, from asked: UInt16) -> UInt16 {
    let folder = project.folder.standardizedFileURL.path
    var port = asked
    while port < asked &+ 20 {
        switch portUse(port) {
        case .free: return port
        case .model(let other) where other == folder: return port
        default: port += 1
        }
    }
    return asked
}

enum PortUse: Equatable {
    case free
    case model(String)  // a code2CAD viewer, showing the model in this folder
    case other  // something else: the start page, another server
}

// asks the viewer that may be running there which model it shows
func portUse(_ port: UInt16) -> PortUse {
    guard let url = URL(string: "http://localhost:\(port)/folders") else { return .other }
    let found = Found()
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 2)) { data, _, error in
        if let error = error as? URLError, error.code == .cannotConnectToHost {
            found.use = .free
        } else if let data, let folders = try? JSONDecoder().decode(Folders.self, from: data) {
            found.use = .model(URL(fileURLWithPath: folders.current).standardizedFileURL.path)
        }
        done.signal()
    }.resume()
    done.wait()
    return found.use
}

private struct Folders: Decodable { let current: String }

// set once by the request, read after it has finished
private final class Found: @unchecked Sendable { var use = PortUse.other }
