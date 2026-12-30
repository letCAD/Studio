import StudioCore
import Foundation
#if canImport(Network)
    import Network
#else
    import Sockets
#endif

// Serves the viewer, on this computer only unless it is behind a site, see WebAddress, and looks for saved code. What it does with a request is in Requests.swift
final class Server: @unchecked Sendable {
    private let port: UInt16
    private let address: WebAddress
    private let opens: Bool  // the browser, once listening
    private let hasProgram: Bool, isOld: Bool  // see Builder.begin
    private let queue = DispatchQueue(label: "code2cad.server")  // all state is used here only
    private let patience: Date  // the port was this process's own before: it is waited for until then, not given up
    private var listener: NWListener?
    private var timer: DispatchSourceTimer?

    private let builder: Builder, stepper: StepBuilder, finder: ChangeFinder, picker: EdgePicker, tests: TestRunner, asker: Asker
    private var opener: Opener!  // it ends this server
    private var router: Router!

    // ready: this server is the program that has every example, and this one's code. last: what this program was made from,
    // when the code has changed since. hasProgram: false until the first compile of a model that is shown from its prebuilt folder
    init(project: Project, code2cad: URL, ready: ReadyExamples.Example?, last: CompiledCode?, compiled hasProgram: Bool, open: Bool, port: UInt16, keeps: Bool)
    {
        (self.port, opens, self.hasProgram, isOld) = (port, open, hasProgram, last != nil)
        address = WebAddress(port: port)
        patience = keeps ? Date() + 10 : .distantPast
        let previews = project.root.appendingPathComponent(".build/preview-\(project.module)-\(port)")
        let code = ModelCode(project), news = News(queue), help = CodeHelp(code, code2cad: code2cad)
        let compiled = hasProgram ? last.map { SizeCode($0.texts) } ?? code.latest : nil
        let programs = Programs(code, code2cad: code2cad, ready: ready, compiled: compiled, port: port)
        builder = Builder(queue, code, programs, news: news, ready: ready, previews: previews, port: port)
        finder = ChangeFinder(queue, builder, ready: ready)
        stepper = StepBuilder(queue, builder, in: previews, copy: project.stepsFolder(on: port), code2cad: code2cad)
        picker = EdgePicker(queue, builder, stepper)
        tests = TestRunner(queue, builder)
        asker = Asker(queue, preview: AskPreview(queue, in: previews, code2cad: code2cad))
        let previewer = Previewer(queue, builder), writer = CodeWriter(builder: builder)
        (builder.finder, builder.previewer) = (finder, previewer)
        opener = Opener(queue, project, port: port) { [self] in leave() }
        let requests = Requests(
            news: news, builder: builder, stepper: stepper, previewer: previewer, finder: finder, picker: picker, writer: writer,
            shapes: ShapeEditor(builder: builder, writer: writer),
            parts: PartEditor(queue, builder, writer) { help.libraryNames.globals },
            outlines: OutlineEditor(builder: builder, writer: writer, command: EditingCommand(queue: queue, code2cad: code2cad)), help: help, tests: tests, asker: asker, opener: opener,
            viewer: code2cad.appendingPathComponent("Sources/StudioServer/viewer"))
        let routes = address.isPublic ? requests.routes : requests.routes.merging(requests.localRoutes) { first, _ in first }
        router = Router(routes, at: address, files: requests.files)
    }

    func run() throws -> Never {
        // stopped otherwise than by Ctrl+C in the terminal, which reaches them too, as by the app in the Dock: nothing goes on without it
        let stops = whenStopped(on: queue) { [self] number in
            for process in builder.running + stepper.running + finder.running + picker.running + tests.running where process.isRunning { process.terminate() }
            exit(128 + number)
        }
        try listen()
        withExtendedLifetime(stops) { dispatchMain() }
    }

    private func listen() throws {
        let options = NWParameters.tcp
        options.allowLocalEndpointReuse = true
        options.requiredLocalEndpoint = .hostPort(host: .init(address.interface), port: NWEndpoint.Port(rawValue: port)!)
        let listener = try NWListener(using: options)
        listener.newConnectionHandler = { [self] connection in
            connection.start(queue: queue)
            connection.readRequest { [self] request in router.answer(request) { connection.send($0) } }
        }
        listener.stateUpdateHandler = { [self] state in
            switch state {
            case .ready: begin()
            case .failed(.posix(.EADDRINUSE)), .waiting(.posix(.EADDRINUSE)): portIsTaken()
            case .failed(let error): fail(error)
            case .cancelled: opener.becomeNext()
            default: break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    private func begin() {
        print("Viewer: http://localhost:\(port)  (Ctrl+C to stop)")
        flushPrinted()
        openBrowser()
        builder.begin(hasProgram: hasProgram, isOld: isOld)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.25)
        timer.setEventHandler { [self] in builder.look() }
        timer.resume()
        self.timer = timer
    }

    private func portIsTaken() {
        guard Date() < patience else {
            print("Already running: http://localhost:\(port)")
            openBrowser()
            exit(0)
        }
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        queue.asyncAfter(deadline: .now() + 0.2) { [self] in
            do { try listen() } catch { fail(error) }
        }
    }

    private func fail(_ error: any Error) {
        print("FAILED: port \(port), \(error)")
        exit(1)
    }

    private func openBrowser() {
        if opens { Desktop.browse("http://localhost:\(port)") }
    }

    // gives the port away, see Opener
    private func leave() {
        builder.stop()
        stepper.stop()
        tests.stop()
        asker.stop()
        asker.stopLooking()
        listener?.cancel()
    }
}
