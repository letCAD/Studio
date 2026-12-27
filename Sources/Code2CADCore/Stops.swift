import Dispatch
import Foundation

nonisolated(unsafe) private var stopWriter: Int32 = -1

// Told on the queue when the process is asked to stop, with the signal: Ctrl+C is SIGINT. The signal's own handler may do
// next to nothing, so it writes to a pipe that the queue reads. A DispatchSource for signals would do, but on Linux it
// can lose them once a program has several threads. Keep what this gives, it ends with it. For one at a time
public func whenStopped(_ signals: [Int32] = [SIGINT, SIGTERM], on queue: DispatchQueue, _ stop: @escaping @Sendable (Int32) -> Void) -> any DispatchSourceRead {
    var ends: [Int32] = [-1, -1]
    precondition(pipe(&ends) == 0, "no pipe for the signals")
    for end in ends { _ = fcntl(end, F_SETFD, FD_CLOEXEC) }  // not for what it starts
    let reader = ends[0]
    stopWriter = ends[1]
    let source = DispatchSource.makeReadSource(fileDescriptor: reader, queue: queue)
    source.setEventHandler {
        var number: UInt8 = 0
        if read(reader, &number, 1) == 1 { stop(Int32(number)) }
    }
    source.resume()
    for number in signals {
        signal(number) { number in  // not ignored, which what it starts would inherit
            let before = errno
            var byte = UInt8(truncatingIfNeeded: number)
            _ = write(stopWriter, &byte, 1)
            errno = before
        }
    }
    return source
}
