import Foundation

// Gives what a program writes, as it arrives, until it ends. On a thread of its own, not with a readabilityHandler: when
// the program ends, Swift 6.4 on Linux can use memory that it freed, which stops the server, and can lose the last lines
public func reading(_ output: Pipe, _ each: @escaping @Sendable (Data) -> Void) {
    let end = output.fileHandleForReading
    Thread.detachNewThread {
        while case let data = end.availableData, !data.isEmpty { each(data) }
    }
}
