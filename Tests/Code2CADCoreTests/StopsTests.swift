import Code2CADCore
import Foundation
import Testing

@Suite struct StopsTests {
    // the tests' own process has many threads, as the viewer's does
    @Test func aSignalIsTold() {
        let told = DispatchSemaphore(value: 0)
        let source = whenStopped([SIGUSR1], on: DispatchQueue(label: "stops")) { if $0 == SIGUSR1 { told.signal() } }
        for _ in 0..<3 {
            kill(getpid(), SIGUSR1)
            #expect(told.wait(timeout: .now() + 5) == .success)
        }
        source.cancel()
        signal(SIGUSR1, SIG_IGN)
    }
}
