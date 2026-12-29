@testable import StudioServer
import Foundation
import Testing

@Suite struct NewsTests {
    private let queue = DispatchQueue(label: "news")

    private func answered(known: Int?, seconds: Double, change: Bool = false) -> (count: Int, after: Double) {
        let news = News(queue), done = DispatchSemaphore(value: 0), start = Date()
        nonisolated(unsafe) var count = 0
        queue.async {
            news.wait(known: known, seconds: seconds) { count += 1; done.signal() }
            if change { news.changed(); news.changed() }
        }
        _ = done.wait(timeout: .now() + 5)
        return (queue.sync { count }, Date().timeIntervalSince(start))
    }

    @Test func aChangeIsToldAtOnce() {
        let told = answered(known: 0, seconds: 4, change: true)
        #expect(told.count == 1 && told.after < 2)
    }

    @Test func oneThatMissedAChangeDoesNotWait() {
        let told = answered(known: 7, seconds: 4)
        #expect(told.count == 1 && told.after < 2)
    }

    @Test func nothingNewIsAnsweredInTheEnd() {
        let told = answered(known: 0, seconds: 0.2)
        #expect(told.count == 1 && told.after >= 0.2)
    }
}
