import Code2CADCore
import Testing

struct WebAddressTests {
    @Test func answersOnThisComputerOnly() {
        for site in [nil, ""] {
            let address = WebAddress(port: 8787, site: site)
            #expect(address.interface == "127.0.0.1")
            #expect(!address.isPublic)
            #expect(address.allows(host: "localhost:8787", origin: nil))
            #expect(address.allows(host: "127.0.0.1:8787", origin: "http://localhost:8787"))
            #expect(!address.allows(host: "localhost:8788", origin: nil))
            #expect(!address.allows(host: "example.com", origin: nil))
            #expect(!address.allows(host: "", origin: nil))
            #expect(!address.allows(host: nil, origin: nil))
            #expect(!address.allows(host: "localhost:8787", origin: "https://example.com"))
        }
    }

    @Test func answersForItsSite() {
        let address = WebAddress(port: 8787, site: "Cube.example.com")
        #expect(address.interface == "0.0.0.0")
        #expect(address.isPublic)
        #expect(address.allows(host: "cube.example.com", origin: nil))
        #expect(address.allows(host: "cube.example.com", origin: "https://cube.example.com"))
        #expect(address.allows(host: "localhost:8787", origin: nil))  // whoever started it asks whether it's ready
        #expect(!address.allows(host: "cube.example.com", origin: "http://cube.example.com"))
        #expect(!address.allows(host: "cube.example.com", origin: "https://example.com"))
        #expect(!address.allows(host: "other.example.com", origin: nil))
    }
}
