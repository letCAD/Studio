import Foundation

// c2c and a model's viewer take turns in one process, so the terminal, Ctrl+C and the port stay the same

// becomes another program; only comes back if it couldn't. What this one had open is closed: a preview left running
// waits for its next line for as long as that pipe is open somewhere
public func become(_ program: String, _ arguments: [String]) {
    for name in (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd")) ?? [] {
        if let file = Int32(name), file > 2 { _ = fcntl(file, F_SETFD, FD_CLOEXEC) }
    }
    execv(program, ([program] + arguments).map { strdup($0) } + [nil])
}

// said to the next program: the port is this process's own, so take it, however busy it still looks
public let keepPort = "--keep-port"
