import Foundation
import StudioCore

// Asks c2c to work out a change of the code: only that has the Swift parser, see StudioEditing. Used on the server's queue,
// where the answer comes back too
struct EditingCommand: Sendable {
    typealias Done<Answer> = @Sendable (Result<Answer, any Error>) -> Void

    let queue: DispatchQueue
    let code2cad: URL

    // known: what a c2c that has this word tells the server. to: what it is needed for
    // write: makes the changes of the answer, or throws what is wrong
    func ask<Answer: Codable & Sendable>(
        _ word: String, known: String, to purpose: String? = nil, _ request: some Encodable, _ done: @escaping Done<Answer>,
        write: @escaping @Sendable (Answer) throws -> Void
    ) throws {
        let command = try command(known, purpose ?? "\(word) parts")
        guard let asked = try? JSONEncoder().encode(request) else { throw Refusal(.notNow, "That can't be worked out") }
        DispatchQueue.global(qos: .userInitiated).async { [queue] in
            let answer = Self.run(command, word, asked).flatMap { try? JSONDecoder().decode(Answer.self, from: $0) }
            queue.async {
                done(
                    Result {
                        guard let answer else { throw Refusal(.notNow, "That couldn't be worked out") }
                        try write(answer)
                        return answer
                    })
            }
        }
    }

    private func command(_ known: String, _ purpose: String) throws -> String {
        let environment = ProcessInfo.processInfo.environment
        guard let command = environment["CODE2CAD_COMMAND"] else { throw Refusal(.notNow, "Start the viewer with letcad to \(purpose)") }
        guard environment[known] != nil else {
            throw Refusal(.notNow, "The letcad command is older than Studio. Run make install in \(code2cad.path), then start Studio again")
        }
        return command
    }

    private static func run(_ command: String, _ word: String, _ asked: Data) -> Data? {
        signal(SIGPIPE, SIG_IGN)
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = [word]
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, FileHandle.nullDevice)
        guard (try? process.run()) != nil else { return nil }
        try? input.fileHandleForWriting.write(contentsOf: asked)  // it reads all of it before it answers
        try? input.fileHandleForWriting.close()
        let answer = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return answer
    }
}
