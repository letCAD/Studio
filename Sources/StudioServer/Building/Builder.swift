import StudioCore
import Foundation

// Builds the model with the sizes asked for: a draft first, to look at, then the exact model with its checks. It starts
// again when the code changes, after compiling that when it has to. All of it is used on the server's queue
final class Builder: @unchecked Sendable {
    let project: Project
    let code: ModelCode, programs: Programs, compiler: Compiler
    let previews: URL  // a folder for each build. One per viewer, as several can be open
    private let queue: DispatchQueue, news: News, last: LastBuild
    private let ready: ReadyExamples.Example?

    // told when the model or its programs change
    var previewer: Previewer?
    var finder: ChangeFinder?

    // what is asked for
    private(set) var values: [String: Double] = [:]  // sizes of the latest build
    private(set) var focus: Set<String>?  // build only these parts, while the page isolates them
    private var checkAsked = false  // Check was pressed while the model was being built

    // what is shown
    private(set) var shown: Shown? { didSet { news.changed() } }
    private(set) var shownCurrent = true  // built from the code as it is now
    private var shownSizes: [String: Double]?  // every size of it, nil when unknown

    // what is under way
    private(set) var stage: BuildStage? { didSet { if stage != oldValue { news.changed() } } }
    private var generation = 0  // of the build, so that what an earlier one still says is ignored
    private var builder: Process?
    private var draft: Draft?  // the one being built, whose program goes on to the exact model
    private var isWatchingDraft = false
    private var waiting = false  // the next build needs the code that is being compiled
    private var building = true  // whether what is being built is of the code as it is now
    private var builtSizes: [String: Double] = [:]  // every size of it
    private var builtFocus: Set<String>?  // the focus of the builds under way and shown, fixed when they start
    private var buildFolder: URL?, buildLog: URL?  // where the builder writes its files, and its steps
    private var timings: [BuildStage: [String: Double]] = [:]  // the last build's steps
    private(set) var codeError: String?
    private var failure: String?

    private struct Draft {
        let turn: Int
        let folder: URL
        let exact: URL
        let made: LiveCode?  // the code of the live program, when that builds it
    }

    init(_ queue: DispatchQueue, _ code: ModelCode, _ programs: Programs, news: News, ready: ReadyExamples.Example?, previews: URL, port: UInt16) {
        (self.queue, self.code, self.programs, self.news, self.ready, self.previews) = (queue, code, programs, news, ready, previews)
        project = code.project
        compiler = Compiler(queue, code, programs)
        last = LastBuild(project: project, port: port, previews: previews)
    }

    var problem: String? { codeError ?? failure }
    var running: [Process] { compiler.running + [builder].compactMap { $0 } }

    var steps: [BuildStep]? {
        stage.map { BuildStep.list($0, compile: compiler.progress, log: buildLog, timings: timings, requirements: code.latest.checksRequirements) }
    }

    // MARK: - starting and ending

    // hasProgram: false until the first compile of a model that is shown from its prebuilt folder. isOld: the code has
    // changed since that was compiled
    func begin(hasProgram: Bool, isOld: Bool) {
        _ = code.look()
        code.read()
        waiting = programs.needCompile || ready == nil && (isOld || !hasProgram)
        if ready == nil, hasProgram { programs.keep() }
        showLast()
        takeExport()
        if isOld || !hasProgram { shownCurrent = false }
        if shown == nil || !shownCurrent || code.dates.values.contains(where: { $0 > shown!.date }) {
            shownCurrent = false
            build(values)
        }
        // so a change of the code finds everything but itself compiled
        if ready == nil, !waiting { compileLive() } else { compile(ahead: !waiting) }
        last.removeOthers()
    }

    func stop() {
        compiler.stop()
        builder?.terminate()
    }

    // when nothing changed since, it isn't built again
    private func showLast() {
        guard let (shown, report) = last.take(ready: waiting ? nil : ready?.shapes) else { return }
        self.shown = shown
        // built whole, of the sizes in the code, after everything it's made from: the program and what the model reads, such as a STEP file
        shownCurrent =
            !report.draft && report.values.allSatisfy { $0.value == code.latest.defaults[$0.key] ?? $0.standard }
            && modified(Bundle.main.executableURL!) ?? .distantPast < shown.date && !last.isOlderThanFiles(shown.date)
        if shownCurrent { shownSizes = code.latest.defaults }
    }

    // picks up a finished `make build`
    func takeExport() {
        let folder = project.folder.appendingPathComponent("out")
        guard let date = modified(folder.appendingPathComponent("report.json")), shown == nil || date > shown!.date else { return }
        shown = Shown(folder: folder, date: date, isExport: true)
        (shownCurrent, shownSizes) = (true, nil)
        builtFocus = nil
        failure = nil
        values = [:]
        finder?.forget()
    }

    // MARK: - what the page asks for

    func build(_ values: [String: Double]) {
        self.values = values
        generation += 1
        checkAsked = false
        finder?.forget()
        stopBuilder()
        failure = nil
        builtFocus = focus
        if !waiting { start(.draft) }  // else it starts once the code is compiled
    }

    // Rebuild, or a slider. The last good program builds the sizes at once, and code that didn't compile is tried again
    // meanwhile: what was wrong may not have been in it
    func buildAgain(_ values: [String: Double]) {
        build(values)
        if codeError != nil, !compiler.isCompiling { compile() }
    }

    // the parts the next builds make, nil for all; the whole model is built again only if a focused build replaced it
    func show(only parts: Set<String>?) {
        let before = focus
        focus = parts
        if focus != before { finder?.forget() }
        if focus == nil, builtFocus != nil { build(values) }
    }

    // some parts have another name
    func rename(_ parts: [String: String]) {
        focus = focus.map { Set($0.map { parts[$0] ?? $0 }) }
    }

    // The exact check of the model shown, which can take minutes: builds only look for clashes and measure the requirements on the meshes.
    // Asked while it's being built, it comes after that
    func check() {
        checkAsked = stage != nil && stage != .check
        guard stage == nil, builtFocus == nil else { return }
        start(.check)
    }

    // MARK: - the code changed

    func look() {
        draftBuilt()
        if code.look() { codeChanged() }
    }

    // after a file was written here
    func codeWritten() {
        _ = code.look()
        codeChanged()
    }

    private func codeChanged() {
        let before = code.latest
        code.read()
        let now = code.latest
        // the page picks colours up with the state
        guard now != before, !now.differsOnlyInColors(from: before) else { return }
        for key in now.changes(from: before).keys { values[key] = nil }  // the code was changed last, so it wins over the slider
        values = values.filter { now.defaults[$0.key] != nil }  // a size that is gone, or whose struct has another name
        if now.differsOnlyInSizes(from: before), isBuilt(with: now.defaults.merging(values) { $1 }) {
            finder?.codeCaughtUp()
            return compile()
        }
        generation += 1
        shownCurrent = false
        finder?.forget()
        stopBuilder()
        stage = nil
        codeError = nil
        // new sizes are given to the program we have, other numbers to the live one, and compiled meanwhile
        waiting = programs.needCompile
        compile()
        if !waiting { build(values) }
    }

    // the sizes a slider was let go at, written into the code a moment later: the model has them already, or is being built with them
    private func isBuilt(with sizes: [String: Double]) -> Bool {
        guard codeError == nil, !waiting, focus == builtFocus else { return false }
        let isShown = shownCurrent && shownSizes == sizes
        guard builder != nil ? building && builtSizes == sizes : stage == nil && failure == nil && isShown else { return false }
        shownCurrent = isShown
        return true
    }

    // ahead: of any change, so nobody has to know when it fails: the change compiles again
    private func compile(ahead: Bool = false) {
        do {
            try compiler.compile(urgent: waiting) { [self] in compiled($0, ahead: ahead) }
            if waiting { stage = .code }
        } catch {
            if ahead { return }
            codeError = "\(error)"
            waiting = false
        }
    }

    private func compiled(_ problem: String?, ahead: Bool) {
        if waiting { stage = nil }
        defer { compileLive() }
        if let problem {
            if ahead, !waiting { return }
            codeError = problem
            waiting = false  // sizes can still be changed, with the last good program
            return
        }
        previewer?.stop(live: false)  // the next preview asks the new program
        let failedBefore = codeError != nil
        codeError = nil
        guard waiting || failedBefore else { return }
        waiting = false
        build(values)
    }

    private func compileLive() {
        guard codeError == nil else { return }
        compiler.compileLive { [self] in
            previewer?.stop(live: true)
            if programs.live != nil { previewer?.start(live: true) }  // the first number typed doesn't wait for it to start
        }
    }

    // a build with the live program found a number it can't be told, so it waits for the compile after all
    private func waitForCompile() -> Bool {
        if compiler.isCompiling {
            waiting = true
            stage = .code
        } else if code.latest.differsOnlyInSizes(from: programs.compiled) {  // done meanwhile
            build(values)
        } else {
            return false
        }
        return true
    }

    // MARK: - one build

    // a draft's program goes on to the exact model, with the shapes it has
    private func start(_ step: BuildStage) {
        let turn = generation, folder = previews.appendingPathComponent("\(turn)-\(step.rawValue)"), log = folder.appendingPathComponent("log.txt")
        let exact = step == .draft ? exactFolder(turn) : nil
        let numbers = programs.toldNumbers(), made = numbers == nil ? nil : programs.live?.code
        let process = Process()
        do {
            exact.map { try? FileManager.default.removeItem(at: $0) }  // one there says that the draft is done
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: log.path, contents: nil)
            let output = try FileHandle(forWritingTo: log)
            try programs.setProgram(of: process, .init(values: values, folder: folder, numbers: numbers, only: builtFocus, options: options(step, exact)))
            process.standardOutput = output
            process.standardError = output
            process.terminationHandler = { [self] _ in
                queue.async { self.finished(step, turn, folder, log, made) }
            }
            try process.run()
            builder = process
            draft = exact.map { Draft(turn: turn, folder: folder, exact: $0, made: made) }
            building = codeError == nil  // else it's the last good program, of older code
            builtSizes = code.latest.defaults.merging(values) { $1 }
            (buildFolder, buildLog) = (folder, log)
            stage = step
        } catch {
            stage = nil
            failure = "\(error)"
        }
    }

    private func options(_ step: BuildStage, _ exact: URL?) -> [String] {
        guard let exact else { return step == .exact ? ["--quick"] : [] }
        // the parts that are the same in the model shown don't have to be built for the draft
        return ["--draft", "--then", exact.path] + (shown.map { ["--beside", $0.folder.path] } ?? [])
    }

    private func exactFolder(_ turn: Int) -> URL { previews.appendingPathComponent("\(turn)-exact") }

    private func stopBuilder() {
        builder?.terminate()
        builder = nil
    }

    // the draft is shown as soon as its program is at the exact model, which it makes that model's folder for
    func draftBuilt() {
        guard let draft, draft.turn == generation, FileManager.default.fileExists(atPath: draft.exact.path), let report = Report.read(in: draft.folder) else {
            return
        }
        self.draft = nil
        show(draft.folder, draft.made)
        timings[.draft] = report.steps
        if focus == builtFocus { finder?.compare(with: draft.folder) }
        buildFolder = draft.exact
        stage = .exact
    }

    // its program says nothing when the draft is done, so it is looked for often while the page waits
    func watchDraft() {
        guard !isWatchingDraft, draft != nil, news.isWaitedFor else { return }
        isWatchingDraft = true
        queue.asyncAfter(deadline: .now() + 0.02) { [self] in
            isWatchingDraft = false
            draftBuilt()
            watchDraft()
        }
    }

    private func finished(_ started: BuildStage, _ turn: Int, _ folder: URL, _ log: URL, _ made: LiveCode?) {
        guard turn == generation else {
            try? FileManager.default.removeItem(at: folder)
            if started == .draft { try? FileManager.default.removeItem(at: exactFolder(turn)) }
            return
        }
        draftBuilt()
        let (step, folder) = started == .draft && stage == .exact ? (.exact, exactFolder(turn)) : (started, folder)
        builder = nil
        stage = nil
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        let said = text.split(separator: "\n").last { $0.hasPrefix("FAILED: ") }.map { String($0.dropFirst(8)) }
        guard let report = Report.read(in: folder) else {
            if made != nil, said == "\(BuildError(cantBeTold))", waitForCompile() { return }
            failure = said ?? "The build crashed"
            return
        }
        show(folder, made)
        timings[step] = report.steps
        if step == .draft { start(.exact) } else if checkAsked { check() }
    }

    private func show(_ folder: URL, _ made: LiveCode?) {
        if let made { Report.placeCalls(in: folder, from: made, to: LiveCode(code.texts())) }
        let old = shown?.folder
        shown = Shown(folder: folder, date: Date())
        (shownCurrent, shownSizes) = (building, builtSizes)
        if let old, old != folder, finder?.uses(old) != true, old.path.hasPrefix(previews.path) { removeLater(old) }
    }

    // pages may still be loading it
    func removeLater(_ folder: URL) {
        queue.asyncAfter(deadline: .now() + 20) { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: - the model shown

    var report: Report? {
        guard let shown, var report = Report.read(in: shown.folder) else { return nil }
        if shownCurrent {  // built with a slider's sizes, which the code has by now
            for i in report.values.indices { report.values[i].standard = code.latest.defaults[report.values[i].key] ?? report.values[i].standard }
        }
        return report
    }

    // the same, or why the code can't be changed from the model now
    func currentReport() throws -> Report {
        try needCurrent()
        guard let report else { throw Refusal(.notNow, Self.notBuilt) }
        return report
    }

    func needCurrent() throws {
        guard codeError == nil else { throw Refusal(.notNow, "The code has a mistake, fix that first") }
        guard shownCurrent else { throw Refusal(.notNow, Self.notBuilt) }
    }

    private static let notBuilt = "Wait until the model is built, then try again"

    // Where the shown model's exact parts are. An exact build writes them before it checks the parts against each
    // other, which can take minutes and which a test doesn't need, so one that has got that far will do
    var exactFiles: URL? {
        guard shownCurrent, codeError == nil, let shown, let report else { return nil }
        if !report.draft { return stage == nil || stage == .check ? shown.folder : nil }
        guard stage == .exact, let buildLog, let text = try? String(contentsOf: buildLog, encoding: .utf8) else { return nil }
        let written = text.split(separator: "\n").contains { $0.hasPrefix("PROGRESS\tchecks\t") || $0.hasPrefix("PROGRESS\trequirements\t") }
        return written ? buildFolder : nil
    }
}
