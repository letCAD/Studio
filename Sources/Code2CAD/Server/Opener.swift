import Code2CADCore
import Foundation

// Opens another model in the place of this one, or the start page: the server ends, and c2c takes its port and shows
// that. All of it is used on the server's queue
final class Opener: @unchecked Sendable {
    // the answer to the page
    struct Opened: Encodable {
        let name: String
        let same: Bool  // it is the model shown already
    }
    private enum Next {
        case model(URL, top: URL?)  // where its folder tree starts, nil for its package
        case startPage
    }

    private let queue: DispatchQueue, project: Project, port: UInt16
    private let leave: () -> Void  // ends what the server does, and gives the port away
    private var next: Next?
    private var given = ProcessInfo.processInfo.environment["CODE2CAD_TOP"].map { URL(fileURLWithPath: $0).standardizedFileURL }

    init(_ queue: DispatchQueue, _ project: Project, port: UInt16, leave: @escaping () -> Void) {
        (self.queue, self.project, self.port, self.leave) = (queue, project, port, leave)
    }

    // MARK: - the folder tree

    // where it starts: where c2c was opened, if this model is under it, else the package
    var top: URL { given.flatMap { isInside(project.folder, $0) ? $0 : nil } ?? project.root }

    // the file or folder there, nil when it is hidden or outside the tree
    func inTree(_ path: String) -> URL? {
        let file = URL(fileURLWithPath: path).standardizedFileURL
        return !file.path.contains("/.") && file.path.hasPrefix(top.standardizedFileURL.path + "/") ? file : nil
    }

    func top(at path: String) -> URL? {
        let file = URL(fileURLWithPath: path).standardizedFileURL
        return !file.path.contains("/.") && file.path == top.standardizedFileURL.path ? file : nil
    }

    // MARK: - another model

    private static var command: String? { ProcessInfo.processInfo.environment["CODE2CAD_COMMAND"] }
    static var canOpen: Bool { command != nil }

    // A model of the tree, or any folder: its models are looked for beside the server's queue, as a large folder takes a while
    func open(_ folder: URL, _ done: @escaping @Sendable (Result<Opened, Refusal>) -> Void) {
        DispatchQueue.global().async { [self] in
            let found = Result { try modelToOpen(folder) }
            queue.async { [self] in
                switch found {
                case .failure(let error): done(.failure(Refusal(.impossible, "\(error)")))
                case .success(nil): done(.failure(Refusal(.impossible, "there is no Swift package with a model in it")))
                case .success(let found?): done(open(found.project.folder, found.top))
                }
            }
        }
    }

    private func open(_ model: URL, _ newTop: URL?) -> Result<Opened, Refusal> {
        guard next == nil else { return .failure(Self.isOpening) }
        let newTop = newTop ?? (isInside(model, top) ? top : nil)  // the tree stays when the model is in it
        let same = model.standardizedFileURL.path == project.folder.standardizedFileURL.path
        if same { given = newTop } else { end(.model(model, top: newTop)) }  // the same one only changes the tree
        return .success(Opened(name: model.lastPathComponent, same: same))
    }

    func openStartPage() throws {
        if case .model = next { throw Self.isOpening }
        end(.startPage)
    }

    private static let isOpening = Refusal(.notNow, "another model is being opened")

    // once the page has its answer
    private func end(_ next: Next) {
        self.next = next
        queue.asyncAfter(deadline: .now() + 0.2) { [self] in leave() }
    }

    // once the port is free. c2c takes it, compiles the model and becomes its viewer
    func becomeNext() {
        guard let next, let command = Self.command else { return }
        switch next {
        case .startPage: become(command, ["view", "--choose", "\(port)", "--no-open", keepPort])
        case .model(let model, let top):
            let from = top.map { ["--from", $0.path] } ?? []
            become(command, ["view", "--choose"] + from + ["--open", model.path, "\(port)", "--no-open", keepPort])
        }
        print("FAILED: could not start \(command)")
        exit(1)
    }
}
