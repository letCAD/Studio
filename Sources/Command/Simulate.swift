import Code2CADCore
import Foundation

// runs the test in the folder's job.json and leaves result.json there, with a line for each step
func simulate(_ folder: URL) -> Never {
    do {
        let run = try SimulationRun(folder, tools: .find()) { step in
            print("PROGRESS\t\(step)")
            fflush(stdout)
        } tell: { answer in
            // the page shows it while a closer one is worked out
            guard (try? JSONEncoder().encode(answer).write(to: folder.appendingPathComponent("result.json"), options: .atomic)) != nil else { return }
            print("ANSWER\t\(answer.step)")
            fflush(stdout)
        }
        // stopped by the server: Gmsh or CalculiX is stopped too
        signal(SIGTERM, SIG_IGN)
        let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        stop.setEventHandler { run.stop() }
        stop.resume()
        let result = run.run()
        try JSONEncoder().encode(result).write(to: folder.appendingPathComponent("result.json"), options: .atomic)
        withExtendedLifetime(stop) {}
        exit(result.error == nil ? 0 : 1)
    } catch {
        print("FAILED: \(error)")
        exit(1)
    }
}
