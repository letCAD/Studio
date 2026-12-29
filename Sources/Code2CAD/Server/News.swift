import Foundation

// Tells the page and the Mac app that there is something new to show the moment there is, so that a finished build isn't
// waited for until they ask for the state again. All of it happens on the queue.
final class News: @unchecked Sendable {
    private(set) var version = 0
    private let queue: DispatchQueue
    private var waiting: [Int: () -> Void] = [:], asked = 0, isTelling = false

    init(_ queue: DispatchQueue) { self.queue = queue }

    var isWaitedFor: Bool { !waiting.isEmpty }

    // several things that change together are told once, after the last
    func changed() {
        version += 1
        guard !isTelling else { return }
        isTelling = true
        queue.async { [self] in
            isTelling = false
            let answers = waiting
            waiting = [:]
            for (_, answer) in answers.sorted(by: { $0.key < $1.key }) { answer() }
        }
    }

    // answers at once when the version known isn't the last, else when there is another, or after the seconds
    func wait(known: Int?, seconds: Double, _ answer: @escaping () -> Void) {
        guard known == version else { return answer() }
        asked += 1
        waiting[asked] = answer
        queue.asyncAfter(deadline: .now() + seconds) { [self, asked] in waiting.removeValue(forKey: asked)?() }
    }
}
