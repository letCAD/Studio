import StudioCore
import Foundation

// What the page and the Mac app can ask for. Each request has a function of its own, which asks the type that knows and
// makes its answer; they are in the files beside this one, by area. All of it runs on the server's queue
struct Requests {
    let news: News
    let builder: Builder
    let stepper: StepBuilder
    let previewer: Previewer
    let finder: ChangeFinder
    let picker: EdgePicker
    let writer: CodeWriter
    let shapes: ShapeEditor
    let parts: PartEditor
    let outlines: OutlineEditor
    let help: CodeHelp
    let tests: TestRunner
    let asker: Asker
    let opener: Opener
    let viewer: URL  // the page's own files

    var project: Project { builder.project }
    var code: ModelCode { builder.code }

    // a path that is here twice stops the server when it starts, and RoutesTests before that
    var routes: [String: Route] {
        [
            "GET /state": .now(state),
            "GET /changed": .later(changed),
            "GET /view": .now(view),
            "GET /fits": .now(fits),
            "POST /build": .now(build),
            "POST /check": .now(check),
            "POST /focus": .now(focus),
            "POST /nudge": .later(nudge),
            "POST /sketch": .later(sketch),

            "GET /code": .now(source),
            "GET /shapes": .now(library),
            "GET /inside": .now(inside),
            "POST /steps": .now(steps),
            "POST /steps/at": .later(stepBack),
            "POST /steps/sketch": .later(stepSketch),
            "POST /steps/off": .now(keepSteps),
            "POST /steps/remove": .now(removeStep),
            "POST /steps/move": .now(moveStep),
            "POST /complete": .now(complete),
            "POST /colors": .now(colors),
            "GET /colors/names": .now(colorNames),
            "POST /rule/call": .now(ruleCall),
            "POST /rule/edit": .now(ruleEdit),

            "POST /numbers": .now(numbers),
            "POST /text": .now(text),
            "POST /lines": .now(lines),
            "POST /edits": .now(edits),
            "POST /pick": .later(pick),
            "POST /bevel": .now(bevel),
            "POST /hole": .now(hole),
            "POST /draw": .now(draw),
            "POST /pull": .now(pull),
            "POST /name": .now(name),
            "POST /material": .now(material),
            "POST /add": .later(add),
            "POST /copy": .later(copy),
            "POST /move": .later(move),
            "POST /rename": .later(rename),
            "POST /delete": .later(delete),
            "POST /reference": .later(reference),
            "POST /outline": .later(outline),
            "POST /outline/rule": .later(outlineRule),

            "GET /folders": .now(folders),
            "GET /file": .now(file),
            "GET /thumbnail": .later(thumbnail),
        ]
    }

    // Left out behind a site, see WebAddress: what needs a person's own computer. The page then shows no Ask, Tests or Open
    var localRoutes: [String: Route] {
        [
            "GET /ask": .later(askPage),
            "POST /ask": .now(ask),
            "POST /ask/stop": .now(stopAsking),
            "POST /ask/clear": .now(clearAsking),
            "POST /ask/settings": .later(askSettings),
            "GET /ask/models": .later(askModels),

            "GET /simulation": .now(simulation),
            "POST /simulation": .now(saveSimulation),
            "POST /simulate": .now(simulate),
            "POST /simulate/stop": .now(stopSimulating),
            "POST /simulation/install": .now(install),
            "POST /simulation/install/stop": .now(stopInstalling),

            "GET /recent": .now(recent),
            "POST /open": .later(open),
            "POST /open/start": .now(openStart),
            "POST /open/choose": .later(chooseFolder),
            "POST /reveal": .now(reveal),
        ]
    }

    // the page itself, and the files of the builds
    func files(_ request: Request) throws -> Answer {
        let out = project.folder.appendingPathComponent("out")
        guard let (file, type) = Served.file(request.path, out: out, previews: builder.previews, viewer: viewer),
            let data = currentExport(file, colors: code.latest.colors) ?? (try? Data(contentsOf: file))
        else { throw Refusal(.notFound, "not found") }
        return Answer(type: type, data: data)
    }
}

extension Result where Success: Encodable {
    var answer: Answer {
        switch self {
        case .success(let content): .json(content)
        case .failure(let error): .refused(error)
        }
    }
}

extension Result<Data, Refusal> {
    // of JSON
    var answer: Answer {
        switch self {
        case .success(let data): .json(data: data)
        case .failure(let error): .refused(error)
        }
    }
}
