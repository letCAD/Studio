import Foundation

// Where the viewer's server answers: on this computer only, at localhost. STUDIO_HOST is the name of the site it is
// behind otherwise, such as studio.example.com, for a machine made for one visitor, as in the playground: whoever knows
// that name can run code there. The site speaks HTTPS and passes requests on to the port
public struct WebAddress: Sendable {
    private let site: String?
    private let port: UInt16

    public init(port: UInt16, site: String? = ProcessInfo.processInfo.environment["STUDIO_HOST"]) {
        self.port = port
        self.site = site.flatMap { $0.isEmpty ? nil : $0.lowercased() }
    }

    // Whether it is behind a site. Ask is left out there, as a visitor's own key would be on a machine whoever knows its
    // name can use, and so are the tests, whose programs aren't on it, and opening other folders
    public var isPublic: Bool { site != nil }

    // where to listen
    public var interface: String { isPublic ? "0.0.0.0" : "127.0.0.1" }

    // other websites must not be able to reach the server through the browser
    public func allows(host: String?, origin: String?) -> Bool {
        let local = ["localhost:\(port)", "127.0.0.1:\(port)"]
        guard let host = host?.lowercased(), (local + [site].compactMap { $0 }).contains(host) else { return false }
        guard let origin = origin?.lowercased() else { return true }
        return (local.map { "http://" + $0 } + [site].compactMap { $0 }.map { "https://" + $0 }).contains(origin)
    }
}
