import Code2CADCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import OCCTSwift

// The generated runner: `build <folder> [--params file] [--draft [--then folder] [--beside folder]] [--quick] [--defaults file] [--numbers file]`, `view [port]` or `sketch`, in the project folder
public func run<D: Design>(_ design: D.Type, project: String, folder: String, sources: String, module: String, code2cad: String, numbers: ToldNumbers? = nil) -> Never {
    let place = Project(root: URL(fileURLWithPath: project), folder: URL(fileURLWithPath: folder), sources: URL(fileURLWithPath: sources), module: module)
    run(design, place, code2cad: URL(fileURLWithPath: code2cad), arguments: Array(CommandLine.arguments.dropFirst()), ready: nil, numbers)
}

func run<D: Design>(_ design: D.Type, _ place: Project, code2cad: URL, arguments given: [String], ready: ReadyExamples.Example?, _ numbers: ToldNumbers? = nil, compiled: Bool = true) -> Never {
    let launched = Date()
    var arguments = given
    func take(_ flag: String) -> Bool {
        guard let i = arguments.firstIndex(of: flag) else { return false }
        arguments.remove(at: i)
        return true
    }
    func value(_ flag: String) -> URL? {
        guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
        defer { arguments.removeSubrange(i...i + 1) }
        return URL(fileURLWithPath: arguments[i + 1])
    }

    do {
        let draft = take("--draft"), quick = take("--quick")
        let later = value("--then")  // where a draft goes on to the exact model, for the viewers
        let beside = value("--beside")  // of the model before: only the parts that differ from it are built, and without --then only those are wanted
        let file = value("--params")
        let defaults = value("--defaults")  // sizes in newer code than this program
        let only = try value("--only").map { Set(try JSONDecoder().decode([String].self, from: Data(contentsOf: $0))) }
        // told to a program made of LiveCode: numbers in the code that are others
        if let told = try value("--numbers").map({ try JSONDecoder().decode([String: String].self, from: Data(contentsOf: $0)) }) {
            guard let numbers else { throw BuildError("this program can't be told numbers") }
            numbers.tell(Dictionary(told.map { (Int($0.key) ?? -1, $0.value) }, uniquingKeysWith: { a, _ in a }))
        }
        let prebuilt = take(Prebuilt.flag)
        let open = !take("--no-open")
        let keeps = take(keepPort)
        let last = take(CompiledCode.changedFlag) ? CompiledCode.last(of: place) : nil
        switch arguments.first {
        case "view":
            let asked = arguments.dropFirst().first.flatMap(UInt16.init) ?? 8787
            let port = keeps ? asked : viewerPort(for: place, from: asked)
            if port != asked { print("Port \(asked) shows another model, this one is on \(port)") }
            try Server<D>(project: place, code2cad: code2cad, ready: ready, last: last, compiled: compiled, open: open, port: port, keeps: keeps).run()
        case "build":
            Messenger.setDefaultTraceLevel(.warning)
            let out = URL(fileURLWithPath: arguments.dropFirst().first ?? "out")
            let standard = try defaults.map { try D(overrides: $0, checked: false) } ?? D()
            let model = try file.map { try D(overrides: $0, on: standard) } ?? standard
            let whole = !draft && only == nil && file == nil && defaults == nil  // the model as its code has it
            if prebuilt, !whole { throw BuildError("\(Prebuilt.flag) keeps the exact model with the sizes in its code, so without --draft or --params") }
            let texts = place.texts(), scan = scanSizes(texts)
            let config = try Config.load(place.folder), shapes = later == nil ? nil : KeptShapes()
            var reused: ReusedParts?
            func made(into out: URL, draft: Bool, quick: Bool, only: Set<String>?, launched: Date) throws -> Report {
                let report = try build(model, standard: standard, config: config, requirements: scan.requirements, constants: scan.constants, colors: scan.colors, structs: ModelRoot.files(of: texts), into: out, draft: draft, quick: quick, only: only, shapes: shapes, reused: reused, launched: launched)
                if numbers?.missed() == true {
                    try? FileManager.default.removeItem(at: out.appendingPathComponent("report.json"))  // it says a build is done
                    throw BuildError(cantBeTold)
                }
                return report
            }
            let asked = Date()
            if let beside, !D.hasOwnDraft, let earlier = EarlierDraft(beside), let after = model.preview(only: only), case let drawing = Date().timeIntervalSince(asked), var touched = TouchedParts.between(earlier.preview, after) {
                if let only { touched = touched.of(only) }
                if numbers?.missed() == true { throw BuildError(cantBeTold) }
                // when nothing seems to differ, something the preview doesn't show may
                if later != nil {
                    if !touched.names.isEmpty { reused = ReusedParts(earlier, touched, drawing: drawing) }
                } else if !touched.names.isEmpty, let report = try earlier.changed(touched, into: out, build: { try made(into: out, draft: true, quick: false, only: $0, launched: launched) }) {
                    print("built \(touched.others.count) parts, moved \(touched.moved.count)")
                    exit(report.problems.isEmpty ? 0 : 1)
                }
            }
            var report = try made(into: out, draft: draft, quick: quick, only: only, launched: launched)
            if draft, let later {
                try FileManager.default.createDirectory(at: later, withIntermediateDirectories: true)  // tells the server the draft is done
                report = try made(into: later, draft: false, quick: true, only: only, launched: Date())
            }
            // kept up to date once it's there, by what is run anyway before a commit
            if prebuilt || (whole && !quick && Prebuilt.exists(for: place) && out.standardizedFileURL.path == place.folder.appendingPathComponent("out").path) {
                try Prebuilt.write(report.shownFiles, report: report.prebuilt(), from: out, to: Prebuilt.folder(of: place))
                print("prebuilt: \(Prebuilt.folder(of: place).path)")
            }
            for part in report.parts { print("\(part.name): \(mm(part.volume)) cm3") }
            for line in report.info { print(line) }
            for note in report.notes { print("note: \(note)") }
            if let c = report.clearance {  // overlaps are in the problems; what sits closer than the gap, as a warning
                for f in c.fits where f.kind != "overlap" && !f.expected && f.distance < c.gap {
                    print(f.kind == "touch" ? "close: \(f.a) touches \(f.b)" : "close: \(f.a) / \(f.b) \(mm(f.distance)) mm apart, below \(mm(c.gap)) mm")
                }
            }
            for r in report.requirements ?? [] {  // failures are in the problems too
                let found = r.measured.map { r.check == "wall" ? ", thinnest \(mm($0)) mm" : ", nearest \(mm($0)) mm" } ?? ""
                let mark = ["met": "ok", "failed": "FAILED", "drives": "drives the design"][r.status] ?? r.status
                print("requirement \(r.group): \(r.label) \(mm(r.value)) mm\(found): \(mark)")
            }
            print(report.problems.isEmpty ? (report.draft ? "draft built, not checked" : "all checks passed") : "PROBLEMS: " + report.problems.joined(separator: "; "))
            exit(report.problems.isEmpty ? 0 : 1)
        case "changes":
            guard let ready else { throw BuildError("only an example that is ready to open has them") }
            try ReadyChanges.make(ready, place, code2cad: code2cad, to: ready.changes)
            exit(0)
        case "sketch":
            sketch(design, numbers)
        case "pick":
            pick(design)
        default:
            print("usage: build <folder> [--params file] [--draft] [--quick] | view [port] [--no-open] | sketch | pick")
            exit(2)
        }
    } catch {
        print("FAILED: \(error)")
        exit(1)
    }
}

// an example of the program that has them all, and where it is on this computer
public struct Example {
    let project: Project
    let code2cad: URL
    let arguments: [String]
}

public func run<D: Design>(_ design: D.Type, example: Example, numbers: ToldNumbers? = nil) -> Never {
    run(design, example.project, code2cad: example.code2cad, arguments: example.arguments, ready: ReadyExamples.running(example.project), numbers)
}

// that program: the example, its project's folder, Studio's folder, then as any runner
public func runExample(_ examples: [String: (Example) -> Never]) -> Never {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard arguments.count > 3, let run = examples[arguments[0]] else {
        print("usage: \(ReadyExamples.program) <example> <project> <Studio's folder> build | view | sketch | pick\n" + examples.keys.sorted().joined(separator: "\n"))
        exit(2)
    }
    let module = arguments[0].hasSuffix(ReadyExamples.live) ? String(arguments[0].dropLast(ReadyExamples.live.count)) : arguments[0]
    let root = URL(fileURLWithPath: arguments[1])
    let project = Project(root: root, folder: root, sources: root.appendingPathComponent("Sources/\(module)"), module: module)
    run(Example(project: project, code2cad: URL(fileURLWithPath: arguments[2]), arguments: Array(arguments.dropFirst(3))))
}

// The instant preview, kept running by the viewer's server: a line of sizes in, a line of preview out.
// It only describes the model, OpenCascade makes nothing, so an answer takes a millisecond.
// Answers start with SKETCH and a tab, anything else the model prints is not one.
private struct SketchRequest: Decodable {
    let values: [String: Double]
    let defaults: [String: Double]?  // sizes in newer code than this program
    let only: [String]?  // the parts focused in the viewer, nil for all
    let numbers: [String: String]?  // told to a program made of LiveCode: the numbers that are others in newer code, by their place
}

// a program made of LiveCode says so of a number that only a compile can change
let cantBeTold = "a whole number in the code can't be tried as a decimal one"

// how a program made of LiveCode is told the numbers in newer code
public struct ToldNumbers {
    let tell: ([Int: String]) -> Void
    let missed: () -> Bool  // one couldn't be told since: 3.5 where the code counts

    public init(tell: @escaping ([Int: String]) -> Void, missed: @escaping () -> Bool) { (self.tell, self.missed) = (tell, missed) }
}

private func sketch<D: Design>(_ design: D.Type, _ numbers: ToldNumbers?) -> Never {
    Messenger.setDefaultTraceLevel(.warning)
    func answer(_ json: String) {
        print("SKETCH\t" + json)
        fflush(nil)
    }
    while let line = readLine() {
        do {
            let request = try JSONDecoder().decode(SketchRequest.self, from: Data(line.utf8))
            let told = (request.numbers ?? [:]).map { (Int($0.key) ?? -1, $0.value) }
            numbers?.tell(Dictionary(told, uniquingKeysWith: { a, _ in a }))
            let standard = try D(values: request.defaults ?? [:], checked: false)
            let model = try D(values: request.values, on: standard)
            let preview = model.preview(only: request.only.map(Set.init)) ?? #"{"none":true}"#
            if numbers?.missed() == true { throw BuildError(cantBeTold) }
            answer(preview)
        } catch {
            let text = String(decoding: (try? JSONEncoder().encode(["error": "\(error)"])) ?? Data(), as: UTF8.self)
            answer(text)
        }
    }
    exit(0)
}

// A click on the model, asked by the viewer's server: a line of sizes and a line of what was clicked in, a line
// starting with PICK and a tab out, with the edge rule it means. OpenCascade builds the clicked part up to the
// edge step asked about, so it takes a moment.
private func pick<D: Design>(_ design: D.Type) -> Never {
    Messenger.setDefaultTraceLevel(.warning)
    func answer(_ json: String) {
        print("PICK\t" + json)
        fflush(nil)
        exit(0)
    }
    func fail(_ message: String) -> Never {
        answer(String(decoding: (try? JSONEncoder().encode(["error": message])) ?? Data(), as: UTF8.self))
        exit(0)
    }
    guard let sizes = readLine(), let clicked = readLine() else { fail("Nothing was asked") }
    do {
        let request = try JSONDecoder().decode(SketchRequest.self, from: Data(sizes.utf8))
        let standard = try D(values: request.defaults ?? [:], checked: false)
        let model = try D(values: request.values, on: standard)
        guard let json = model.pick(clicked, only: request.only.map(Set.init)) else { fail("Picking edges needs a model whose body is written with LetCAD") }
        answer(json)
    } catch {
        fail("\(error)")
    }
    exit(0)
}

// The port to show the model on: the one asked for when it's free or already shows this model (the server then
// just opens it), otherwise the next one that is, so `c2c` in another model doesn't open the one already running
func viewerPort(for project: Project, from asked: UInt16) -> UInt16 {
    let folder = project.folder.standardizedFileURL.path
    var port = asked
    while port < asked &+ 20 {
        switch portUse(port) {
        case .free: return port
        case .model(let other) where other == folder: return port
        default: port += 1
        }
    }
    return asked
}

enum PortUse: Equatable {
    case free
    case model(String)  // a code2CAD viewer, showing the model in this folder
    case other  // something else: the start page, another server
}

// asks the viewer that may be running there which model it shows
func portUse(_ port: UInt16) -> PortUse {
    guard let url = URL(string: "http://localhost:\(port)/folders") else { return .other }
    let answer = Answer()
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 2)) { data, _, error in
        if let error = error as? URLError, error.code == .cannotConnectToHost {
            answer.use = .free
        } else if let data, let folders = try? JSONDecoder().decode(Shown.self, from: data) {
            answer.use = .model(URL(fileURLWithPath: folders.current).standardizedFileURL.path)
        }
        done.signal()
    }.resume()
    done.wait()
    return answer.use
}

private struct Shown: Decodable { let current: String }

// set once by the request, read after it has finished
private final class Answer: @unchecked Sendable { var use = PortUse.other }
