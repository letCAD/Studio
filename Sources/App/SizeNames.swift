import AppKit
import Combine
import StudioCore
import simd
import SwiftUI

// How the camera sees the model: where a point of it, in millimetres, is in the view, in points from its top left
struct Eye: Equatable {
    let matrix: simd_double4x4  // from the model's millimetres to the screen's -1...1
    let at: SIMD3<Double>
    let zoom: Double  // of the projection: 1 / tan(half the angle seen)
    let size: CGSize
    let right, up: SIMD3<Double>  // of the screen, in the model

    func screen(_ p: SIMD3<Double>) -> CGPoint {
        let v = matrix * SIMD4(p, 1)
        guard v.w > 1e-9 else { return CGPoint(x: -1e5, y: -1e5) }  // behind the camera
        return CGPoint(x: (v.x / v.w + 1) / 2 * size.width, y: (1 - v.y / v.w) / 2 * size.height)
    }

    // the way from the camera through a point of the view
    func ray(_ p: CGPoint) -> SIMD3<Double> {
        let v = matrix.inverse * SIMD4(p.x / size.width * 2 - 1, 1 - p.y / size.height * 2, 0.5, 1)
        return simd_normalize(SIMD3(v.x, v.y, v.z) / v.w - at)
    }

    // one point of the view there, in mm
    func pixel(_ p: SIMD3<Double>) -> Double { 2 * simd_distance(at, p) / zoom / max(size.height, 1) }
}

// The model's sizes on the model, `side = 80`, each beside the surfaces it changes with a line to one of them, as in the
// browser's size-labels.js. The server finds those one by one, building a draft with each a little larger, so the names come
// in as they are found. An arrow runs along the whole size, and is pulled to change it
@MainActor
final class SizeNames: ObservableObject, Gripped {
    typealias P = SIMD3<Double>

    enum Kind { case variable, constant, need }  // need: a requirement that drives the shape

    // what is drawn, in the view's points
    struct Drawn: Equatable, Identifiable {
        let key, name, value: String
        let kind: Kind
        let tint: Int?
        let behind: Bool  // the surface is out of sight
        let frame: CGRect
        let from, to: CGPoint  // its line, to a dot on the surface
        let arrow: Arrow?
        var id: String { key }
    }
    struct Arrow: Equatable {
        var from, to: CGPoint  // pulled anywhere between them
        var lines: [[CGPoint]], heads: [[CGPoint]] = [], ends: [[CGPoint]] = []
    }

    @Published private(set) var drawn: [Drawn] = []
    @Published private(set) var note: String?
    @Published private(set) var finding: Set<Kind> = []
    @Published private(set) var pointed: String?
    @Published private(set) var pulling: String?
    @Published var variables = UserDefaults.standard.bool(forKey: "names.variables") { didSet { switched("names.variables", variables) } }
    @Published var constants = UserDefaults.standard.bool(forKey: "names.constants") { didSet { switched("names.constants", constants) } }
    @Published var advanced = UserDefaults.standard.bool(forKey: "names.advanced") { didSet { switched("names.advanced", advanced) } }
    @Published private(set) var hasAdvanced = false

    let compass = Compass()
    var eye: Eye? { didSet { if eye != oldValue { place(); compass.turn(eye); workspace?.hole.looked(); workspace?.push.looked(); workspace?.move.looked(); workspace?.draw.looked(); workspace?.measure.looked() } } }
    var sees: (P) -> Bool = { _ in true }
    var panels: [CGRect] = [] { didSet { if panels != oldValue { place() } } }  // in front of the model, the names stay clear of them

    private struct Spot { let spot: SizeSpots.Spot; let from: Double?; var span: SizeSpots.Span?; var measured = false }
    private struct Best { let id: String; let spot: Spot; let span: SizeSpots.Span; let foot: SizeSpots.Span.Foot; var score: Double; var row = 0 }
    private struct Whole { let tip, start, corner, back, side: P; let off, pixel: Double }
    private struct Put { let left: Bool; let x, y: Double }
    private struct Shown { let item: Item; let at: CGPoint; let whole: Whole? }
    private final class Item {
        let key: String
        var name = "", value = "", kind = Kind.variable, tint: Int?, advanced = false
        var number: Double?, built: Double?  // now, and in the model shown; none for what isn't a number to pull
        var width = 0.0
        var found = false, shapes: [SizeSpots.Shape]?, from: Double?  // the surfaces it changes, found with the size as it was then
        var spots: [Spot] = [], spot: Spot?, best: Best?, behind = false, put: Put?
        init(_ key: String) { self.key = key }
    }

    private weak var workspace: Workspace?
    private var changed: AnyCancellable?
    private var waiting = false, stopped = false, looking = false
    private var items: [Item] = []
    private var state: String?  // the model that the surfaces were found on
    private var part: String?  // the one selected: only what changes it is named
    private var offsets: [String: P] = [:], seen: Set<String> = []
    private var box: (low: P, high: P)?, boxFor: String?
    private var seeing: Task<Void, Never>?, laid: Eye?

    var on: Bool { variables || constants }

    // which way the camera looks, for the view cube
    final class Compass: ObservableObject {
        @Published private(set) var right = SIMD3<Double>(1, 0, 0)
        @Published private(set) var up = SIMD3<Double>(0, 0, 1)
        func turn(_ eye: Eye?) { if let eye, eye.right != right || eye.up != up { (right, up) = (eye.right, eye.up) } }
    }

    func follow(_ workspace: Workspace) {
        self.workspace = workspace
        // it says so before it changes, and often several times in a row
        changed = workspace.objectWillChange.sink { [weak self] in
            guard let self, !waiting else { return }
            waiting = true
            Task { self.waiting = false; self.update() }
        }
    }

    func stop() {
        stopped = true
        seeing?.cancel()
        changed = nil
    }

    private func switched(_ setting: String, _ to: Bool) {
        UserDefaults.standard.set(to, forKey: setting)
        if !on { point(nil) }
        update()
        choose()
    }

    // MARK: - the sizes

    func update() {
        guard on, !stopped, let workspace, let report = workspace.engine?.report else { return tell() }
        take(workspace, report)
        let all = report.parts + report.references, shown = Set(all.filter(workspace.seen).map(\.name))
        let selected = workspace.selected.flatMap { shown.contains($0) ? $0 : nil }
        let moved = workspace.offsets.mapValues { P($0) }
        let again = selected != part || shown != seen || moved != offsets
        (part, seen, offsets) = (selected, shown, moved)
        if boxFor != report.id || again {
            let boxes = all.filter { shown.contains($0.name) }.compactMap { part in
                workspace.engine?.meshes[part.name]?.box.map { (P($0.low) + offset(part.name), P($0.high) + offset(part.name)) }
            }
            box = boxes.first.map { boxes.reduce($0) { (simd_min($0.0, $1.0), simd_max($0.1, $1.1)) } }
            boxFor = report.id
        }
        if again { choose() } else { place() }
        look()
    }

    // as they are now, each keeping what was found for it until something newer is
    private func take(_ workspace: Workspace, _ report: Report) {
        let old = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        var fields: [String: Int] = [:]
        func item(_ key: String, _ field: String, _ group: String, _ kind: Kind) -> (Item, () -> Void) {
            let item = old[key] ?? Item(key)
            item.kind = kind
            fields[field, default: 0] += 1
            return (item, { item.name = fields[field]! > 1 && !group.isEmpty ? "\(group).\(field)" : field })
        }
        var all: [(Item, () -> Void)] = []
        for value in report.values {
            let entry = item(value.key, value.field, value.group, .variable), now = workspace.values[value.key] ?? value.value
            entry.0.value = Self.text(value, now)
            let isNumber = !value.toggle && value.choices == nil
            (entry.0.number, entry.0.built) = (isNumber ? now : nil, value.toggle || value.names != nil ? nil : value.value)
            (entry.0.tint, entry.0.advanced) = (workspace.color(ofSize: value.key), value.advanced == true)
            all.append(entry)
        }
        for constant in report.constants ?? [] {
            let mark = workspace.lets[constant.key], entry = item(constant.key, mark?.field ?? constant.label, constant.group, .constant)
            let now = pull?.key == constant.key ? pull!.value : mark?.value ?? constant.value
            (entry.0.value, entry.0.number, entry.0.built) = (numberText(now), now, constant.value)
            all.append(entry)
        }
        for need in report.requirements ?? [] where need.check == nil {
            let entry = item("need:\(need.key)", need.label, need.group, .need)
            (entry.0.value, entry.0.number, entry.0.built) = ("\(numberText(need.value)) mm", nil, need.value)
            all.append(entry)
        }
        all.forEach { $0.1() }
        items = all.map(\.0)
        for item in items { item.width = Self.width(item.name, item.value) }
        hasAdvanced = items.contains { $0.advanced }
    }

    static func text(_ value: Report.Value, _ now: Double) -> String {
        if value.toggle { return now != 0 ? "on" : "off" }
        if let names = value.names, let place = Int(exactly: now), names.indices.contains(place) { return names[place] }
        return numberText((now * 1000).rounded() / 1000)
    }

    static let bold = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), plain = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private static func width(_ name: String, _ value: String) -> Double {
        ((name as NSString).size(withAttributes: [.font: bold]).width + (" = \(value)" as NSString).size(withAttributes: [.font: plain]).width).rounded(.up) + 18
    }

    private func asked(_ item: Item) -> Bool { (item.kind == .variable ? variables : constants) && (advanced || !item.advanced) }
    private func pulls(_ item: Item) -> Bool { item.kind != .need && item.number != nil }

    // MARK: - what each changes

    // the model shown, nil while another one is built
    var shownModel: String? {
        guard let state = workspace?.engine?.state, let report = workspace?.engine?.report, state.building == nil || state.changes == true else { return nil }
        return "\(state.code) \(report.values.map(\.value))"
    }

    // one after the other, the server builds the next ones meanwhile
    private func look() {
        guard !looking else { return }
        looking = true
        Task { [weak self] in
            var refused = 0
            while let self, on, !stopped {
                let now = shownModel
                if let now, now != state {
                    (state, refused) = (now, 0)
                    items.forEach { $0.found = false }
                }
                let left = items.filter { !$0.found && self.asked($0) }
                tell()
                guard let next = left.first, let now, let engine = workspace?.engine else { break }
                let result = await engine.nudge(next.key, next: left.dropFirst().prefix(8).map(\.key))
                guard shownModel == now else { continue }
                switch result {
                case .changes(let parts):
                    next.shapes = parts.map { SizeSpots.Shape(part: $0.name, corners: $0.mesh.positions, rates: $0.rates) }
                    next.from = next.built
                case .restart, .failed: next.shapes = []
                case .notNow:
                    // something is being built. Not for ever, a code it can't try stays so
                    refused += 1
                    if refused > 40 { (next.found, refused) = (true, 0) }
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    continue
                }
                (next.found, refused) = (true, 0)
                if asked(next) { choose() }
            }
            self?.looking = false
        }
    }

    private func tell() {
        let all = items.filter(asked), left = all.filter { !$0.found }
        let finding = on ? Set(left.map { $0.kind == .need ? .constant : $0.kind }) : []
        let kinds = [variables ? "variables" : nil, constants ? "constants" : nil].compactMap { $0 }
        var note: String?
        if on, workspace?.engine?.report != nil {
            if all.isEmpty {
                note = "This model has no \(kinds.joined(separator: " or "))"
            } else if let part, left.isEmpty, !all.contains(where: { $0.shapes?.contains { $0.part == part } == true }) {
                note = "None of the \(kinds.joined(separator: " and ")) changes \(part.replacingOccurrences(of: "_", with: " "))"
            }
        }
        if finding != self.finding { self.finding = finding }
        if note != self.note { self.note = note }
        if !on, !drawn.isEmpty { drawn = [] }
    }

    private func choose() {
        guard on else { return }
        let known = items.filter { $0.shapes != nil && asked($0) }
        let all = SizeSpots.find(known.map { $0.shapes!.filter { part == nil || $0.part == part } })
        for (item, spots) in zip(known, all) {
            item.spots = spots.map { Spot(spot: $0, from: item.from) }  // it stays where it is until a better one is seen
        }
        see()
        place()
    }

    // MARK: - where each is seen best

    private func offset(_ part: String) -> P { offsets[part] ?? P() }
    // how far the surface has gone since it was found there, with the size as it is now
    private func gone(_ item: Item, _ spot: Spot) -> Double {
        guard let rate = spot.spot.rate, let from = spot.from, let number = item.number else { return 0 }
        return (number - from) * rate
    }

    // once the camera is still: this looks through the whole model, a few milliseconds at a time
    private func see() {
        seeing?.cancel()
        seeing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard let self, !Task.isCancelled, let eye, on, pulling == nil else { return }
            var since = Date(), chosen: [(item: Item, best: Best?, spot: Spot?, behind: Bool)] = []
            @MainActor func breathe() async -> Bool {
                guard Date().timeIntervalSince(since) > 0.005 else { return true }
                try? await Task.sleep(nanoseconds: 1_000_000)
                since = Date()
                return !Task.isCancelled && self.pulling == nil
            }
            for item in items.filter(asked) {
                // clear of the edges, where the names go when the model fills the view, sooner than anywhere in it
                @MainActor func inView(_ i: Int, _ edge: Double) -> Bool {
                    let s = item.spots[i].spot
                    guard self.seen.contains(s.part) else { return false }
                    let p = eye.screen(s.at + self.offset(s.part))
                    return p.x > edge && p.x < eye.size.width - edge && p.y > 0 && p.y < eye.size.height
                }
                let middle = item.spots.indices.filter { inView($0, 110) }, edges = item.spots.indices.filter { !middle.contains($0) && inView($0, 0) }
                // the one it has first: a name stays where it is while it can
                let order = middle.filter { item.spots[$0].spot == item.spot?.spot } + middle.filter { item.spots[$0].spot != item.spot?.spot } + edges
                var found: Int?
                for i in order {
                    guard await breathe() else { return }
                    let s = item.spots[i].spot
                    if sees(s.at + offset(s.part) + s.out * 0.05) { found = i; break }
                }
                let best = pulls(item) ? await measure(item, eye, breathe) : nil
                if Task.isCancelled { return }
                let spot = found ?? order.first ?? item.spots.firstIndex { self.seen.contains($0.spot.part) }
                chosen.append((item, best, best?.spot ?? spot.map { item.spots[$0] }, best == nil && found == nil))
            }
            // sizes along the same line go beside each other
            var lines: [(CGPoint, CGPoint)] = []
            for i in chosen.indices where chosen[i].best != nil {
                while true {
                    let best = chosen[i].best!, whole = lay(chosen[i].item, best, eye), a = eye.screen(whole.tip), b = eye.screen(whole.start)
                    let long = max(far(a, b), 1e-9), way = CGPoint(x: (b.x - a.x) / long, y: (b.y - a.y) / long)
                    func along(_ p: CGPoint) -> Double { (p.x - a.x) * way.x + (p.y - a.y) * way.y }
                    func beside(_ p: CGPoint) -> Double { abs((p.x - a.x) * way.y - (p.y - a.y) * way.x) }
                    let taken = lines.contains { p, q in beside(p) < 12 && beside(q) < 12 && max(along(p), along(q)) > 4 && min(along(p), along(q)) < long - 4 }
                    if taken, best.row < 4, best.foot.side != P() { chosen[i].best!.row += 1; continue }
                    lines.append((a, b))
                    break
                }
            }
            for c in chosen { (c.item.best, c.item.spot, c.item.behind) = (c.best, c.spot, c.behind) }
            place()
        }
    }

    private static let shortest = 44.0  // points: a size smaller than that in the view has the short arrow
    private func far(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

    // where the whole size is seen best: long in the view, not behind the shape, and beside it sooner than over it
    private func measure(_ item: Item, _ eye: Eye, _ breathe: @MainActor () async -> Bool) async -> Best? {
        guard let box else { return nil }
        let middle = eye.screen((box.low + box.high) / 2), (width, height) = (eye.size.width, eye.size.height)
        var all: [(best: Best, whole: Whole)] = [], had: Set<String> = []
        for i in item.spots.indices where item.spots[i].spot.rate != nil && seen.contains(item.spots[i].spot.part) {
            if !item.spots[i].measured {
                guard await breathe(), item.spots.indices.contains(i) else { return nil }
                item.spots[i].span = SizeSpots.span(item.shapes ?? [], item.spots[i].spot, value: item.spots[i].from ?? 0)
                item.spots[i].measured = true
            }
            guard let span = item.spots[i].span else { continue }
            let spot = item.spots[i].spot
            for foot in span.feet {
                func text(_ p: P) -> String { String(format: "%.1f,%.1f,%.1f", p.x, p.y, p.z) }
                let id = "\(spot.part) \(foot.clear > 0) \(text(foot.side)) \(text(spot.out))"
                guard had.insert("\(id) \(text(foot.at))").inserted else { continue }
                var best = Best(id: id, spot: item.spots[i], span: span, foot: foot, score: 0)
                let whole = lay(item, best, eye), a = eye.screen(whole.tip), b = eye.screen(whole.start), long = far(a, b)
                guard long >= Self.shortest, [a, b].allSatisfy({ $0.x >= 8 && $0.x <= width - 8 && $0.y >= 8 && $0.y <= height - 8 }) else { continue }
                let beside = min(1, far(CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), middle) / (height / 2))
                // the one it has stays while it is about as good
                best.score = long * (1 + 0.6 * beside) * (whole.off == 0 ? 0.4 : foot.clear > 0 ? 0.7 : 1) * (item.best?.id == id ? 1.5 : 1)
                all.append((best, whole))
            }
        }
        var best: Best?
        for (one, whole) in all.sorted(by: { $0.best.score > $1.best.score }).prefix(24) {
            if let best, best.score >= one.score { break }
            var times = 0
            for t in [0.03, 0.35, 0.65, 0.97] {
                guard await breathe() else { return nil }
                if sees(whole.tip + (whole.start - whole.tip) * t) { times += 1 }
            }
            let score = one.score * (0.1 + 0.9 * Double(times) / 4)
            if times > 1, score > best?.score ?? -1 { best = one; best!.score = score }
        }
        return best
    }

    // the whole size from `start` to `tip`, a little beside the shape: further off for one that has another in its place
    private func lay(_ item: Item, _ best: Best, _ eye: Eye) -> Whole {
        let spot = best.spot, rate = spot.spot.rate ?? 1, shift = gone(item, spot)
        let back = best.span.out * (rate < 0 ? 1 : -1) * (best.span.long + shift / rate)
        let corner = best.foot.at + offset(spot.spot.part) + best.span.out * shift, pixel = eye.pixel(corner)
        let off = best.foot.side == P() ? 0 : best.foot.clear + Double(18 + 20 * best.row) * pixel, tip = corner + best.foot.side * off
        return Whole(tip: tip, start: tip + back, corner: corner, back: back, side: best.foot.side, off: off, pixel: pixel)
    }

    // MARK: - the drawing

    private func place() {
        guard on, let eye, eye.size.width > 0, let box, !items.isEmpty else { if !drawn.isEmpty { drawn = [] }; return }
        if eye != laid { see() }
        let (width, height) = (eye.size.width, eye.size.height)
        let corners = (0..<8).map { i in eye.screen(P(i & 1 > 0 ? box.high.x : box.low.x, i & 2 > 0 ? box.high.y : box.low.y, i & 4 > 0 ? box.high.z : box.low.z)).x }
        var (left, right) = (corners.min()!, corners.max()!), shown: [Shown] = []
        for item in items {
            guard asked(item), let spot = item.spot, seen.contains(spot.spot.part) else { continue }
            // where the surface has gone, until it is built with the size as it is now
            var at = eye.screen(spot.spot.at + offset(spot.spot.part) + spot.spot.out * gone(item, spot))
            // the whole size, with its name's line to the middle of it
            var whole = item.best.map { lay(item, $0, eye) }
            if let w = whole {
                let a = eye.screen(w.tip), b = eye.screen(w.start), middle = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                if (far(a, b) < Self.shortest && pulling != item.key) || middle.x < 0 || middle.x > width || middle.y < 0 || middle.y > height {
                    whole = nil
                } else {
                    at = middle
                    (left, right) = (min(left, a.x + 16, b.x + 16), max(right, a.x - 16, b.x - 16))  // the names go beside the arrows too
                }
            }
            if at.x > -20, at.x < width + 20, at.y > -20, at.y < height + 20 { shown.append(Shown(item: item, at: at, whole: whole)) }
        }
        // while one is pointed at they all stay where they are, or it could go from under the pointer: sizes are still being found
        if pointed == nil || eye != laid {
            laid = eye
            items.forEach { $0.put = nil }
            putNames(shown, eye, left, right)
        }
        let drawn = shown.compactMap { s -> Drawn? in
            guard let put = s.item.put else { return nil }
            let frame = CGRect(x: (put.left ? put.x - s.item.width : put.x).rounded(), y: put.y.rounded(), width: s.item.width, height: 24)
            return Drawn(key: s.item.key, name: s.item.name, value: s.item.value, kind: s.item.kind, tint: s.item.tint, behind: s.item.behind,
                         frame: frame, from: CGPoint(x: put.x, y: put.y + 12), to: s.at, arrow: arrow(s, eye))
        }
        if drawn != self.drawn { self.drawn = drawn }
    }

    // in a column on each side of the model, by where they point
    private func putNames(_ all: [Shown], _ eye: Eye, _ left: Double, _ right: Double) {
        let (width, height) = (eye.size.width, eye.size.height), step = 28.0
        func column(_ isLeft: Bool, _ widest: Double) -> (x: Double, top: Double, bottom: Double, holds: Int) {
            let x = isLeft ? max(left - 34, widest + 12) : min(right + 34, width - widest - 12)  // the edge towards the model
            let (from, to) = isLeft ? (x - widest, x) : (x, x + widest)
            var top = 14.0, bottom = height - 14
            for p in panels where p.minX <= to && p.maxX >= from {
                if p.midY < height / 2 { top = max(top, p.maxY + 8) } else { bottom = min(bottom, p.minY - 8) }
            }
            return (x, top, bottom, max(0, Int((bottom - top) / step)))
        }
        // no more than there is room for: those of a surface out of sight go first
        let widest = all.map(\.item.width).max() ?? 0, holds = (left: column(true, widest).holds, right: column(false, widest).holds)
        let kept = Array((all.filter { !$0.item.behind } + all.filter { $0.item.behind }).prefix(holds.left + holds.right)).sorted { $0.at.x < $1.at.x }
        // half of them on each side, or more where there is more room
        let half = min(holds.left, max((kept.count + 1) / 2, kept.count - holds.right))
        for (isLeft, side) in [(true, kept.prefix(half)), (false, kept.dropFirst(half))] where !side.isEmpty {
            let list = side.sorted { $0.at.y < $1.at.y }, c = column(isLeft, list.map(\.item.width).max()!)
            for (s, y) in zip(list, SizeSpots.spread(list.map { $0.at.y - 12 }, height: step, top: c.top, bottom: c.bottom - 24)) { s.item.put = Put(left: isLeft, x: c.x, y: y) }
        }
    }

    private func arrow(_ s: Shown, _ eye: Eye) -> Arrow? {
        guard pulls(s.item) else { return nil }
        if let w = s.whole {
            // the heads are cones seen from the camera: shorter as they turn towards it
            let way = simd_normalize(w.back), wide = simd_normalize(simd_cross(way, w.tip - eye.at)) * 4.5 * w.pixel
            func line(_ a: P, _ b: P) -> [CGPoint] { [eye.screen(a), eye.screen(b)] }
            func head(_ end: P, _ way: P) -> [CGPoint] { [end, end + way * 13 * w.pixel + wide, end + way * 13 * w.pixel - wide].map(eye.screen) }
            let inward = way * 10 * w.pixel  // the line stops within the heads, or its end would be blunt
            return Arrow(from: eye.screen(w.tip), to: eye.screen(w.start), lines: [line(w.tip + inward, w.start - inward)], heads: [head(w.tip, way), head(w.start, -way)],
                         ends: w.off == 0 ? [] : [w.corner, w.corner + w.back].map { line($0 + w.side * 3 * w.pixel, $0 + w.side * (w.off + 6 * w.pixel)) })
        }
        // a short one at the dot where the whole size can't be drawn, the way the surface goes
        guard let spot = s.item.spot?.spot, spot.rate != nil else { return nil }
        let (way, sideways) = across(spot, eye)
        guard !s.item.behind && sideways > 0.2 || pulling == s.item.key else { return nil }
        func at(_ along: Double, _ aside: Double) -> CGPoint { CGPoint(x: s.at.x + along * way.x - aside * way.y, y: s.at.y + along * way.y + aside * way.x) }
        return Arrow(from: at(-24, 0), to: at(24, 0), lines: [[at(-20, 0), at(20, 0)], [at(-14, -5), at(-20, 0), at(-14, 5)], [at(14, -5), at(20, 0), at(14, 5)]])
    }

    // the way of a surface in the view, a point long, and how much of it the eye sees: 0 when it comes straight at it
    private func across(_ spot: SizeSpots.Spot, _ eye: Eye) -> (way: CGPoint, sideways: Double) {
        let at = spot.at + offset(spot.part), a = eye.screen(at), b = eye.screen(at + spot.out), long = max(far(a, b), 1e-9)
        return (CGPoint(x: (b.x - a.x) / long, y: (b.y - a.y) / long), simd_length(simd_cross(spot.out, simd_normalize(at - eye.at))))
    }

    // MARK: - changing them

    // all it changes, in pink
    func point(_ key: String?) {
        guard pulling == nil, key != pointed else { return }
        pointed = key
        workspace?.hover(key)
        if key == nil { place() }
    }

    private struct Pull { let key: String; let kind: Kind; let start, out: P; let rate, first, from, min, max, step: Double; let isWhole: Bool; var value: Double }
    private var pull: Pull?
    private var escape: Any?

    // how far along the surface's way the pointer is
    static func along(_ p: CGPoint, _ start: P, _ out: P, _ eye: Eye) -> Double {
        let d = eye.ray(p), w = start - eye.at, b = simd_dot(out, d)
        return (b * simd_dot(w, d) - simd_dot(w, out)) / max(1e-6, 1 - b * b)
    }

    // the arrow nearest to a point, at most 10 points from it
    func arrow(at p: CGPoint) -> String? {
        guard !panels.contains(where: { $0.contains(p) }), !drawn.contains(where: { $0.frame.contains(p) }) else { return nil }
        return drawn.compactMap { name in name.arrow.map { arrow -> (key: String, far: Double) in
            let x = arrow.to.x - arrow.from.x, y = arrow.to.y - arrow.from.y
            let t = min(max(((p.x - arrow.from.x) * x + (p.y - arrow.from.y) * y) / max(x * x + y * y, 1e-9), 0), 1)
            return (name.key, far(p, CGPoint(x: arrow.from.x + x * t, y: arrow.from.y + y * t)))
        } }.filter { $0.far <= 10 }.min { $0.far < $1.far }?.key
    }

    func grips(_ at: CGPoint) -> Bool { arrow(at: at) != nil }

    func hover(_ at: CGPoint?) {
        let key = at.flatMap(arrow)
        if let key { point(key) } else if let over, pointed == over { point(nil) }
        over = key
    }
    private var over: String?  // the arrow under the pointer

    func drag(from: CGPoint, to: CGPoint, isNew: Bool, _ keys: NSEvent.ModifierFlags) {
        if isNew, let key = arrow(at: from) { _ = take(key, at: from) }  // not again after Escape
        pull(to: to, fine: keys.contains(.shift))
    }

    func letGo() { letGo(keep: true) }

    // the arrow is taken there; false when it can't be now
    func take(_ key: String, at p: CGPoint) -> Bool {
        guard pull == nil, let workspace, let eye, let item = items.first(where: { $0.key == key }), let from = item.number, let spot = item.spot?.spot,
              var rate = spot.rate, workspace.savedForNames() else { return false }
        var start = spot.at + offset(spot.part), limits = (low: 0.01, high: Double.infinity, isWhole: false)
        if let best = item.best, drawn.first(where: { $0.key == key })?.arrow?.heads.isEmpty == false {
            // by the end that was taken: with both moving, the other one goes the other way
            let whole = lay(item, best, eye)
            start = whole.tip
            if best.span.both, far(p, eye.screen(whole.start)) < far(p, eye.screen(whole.tip)) { (start, rate) = (whole.start, -rate) }
        }
        if item.kind == .constant {
            guard from > 0, workspace.constant(key, from) != nil else { return false }
        } else {
            guard let value = workspace.engine?.report?.values.first(where: { $0.key == key }) else { return false }
            limits = (value.min, value.max, value.whole == true)
            workspace.slide(true)
        }
        // steps that suit how near the model is: about a point or two each, a whole one from afar
        let first = Self.along(p, start, spot.out, eye), way = across(spot, eye).way, a = eye.screen(start)
        let pixel = abs(Self.along(CGPoint(x: a.x + way.x, y: a.y + way.y), start, spot.out, eye) / rate)
        let step = limits.isWhole ? 1 : [0.1, 0.5, 1, 5].first { $0 >= pixel * 0.7 } ?? 5
        point(nil)  // the shape itself shows it now
        pull = Pull(key: key, kind: item.kind, start: start, out: spot.out, rate: rate, first: first, from: from, min: limits.low, max: limits.high, step: step, isWhole: limits.isWhole, value: from)
        pulling = key
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.letGo(keep: false) }
            return nil
        }
        return true
    }

    func pull(to p: CGPoint, fine: Bool) {
        guard let pull, let eye else { return }
        let step = fine && !pull.isWhole ? 0.1 : pull.step, wanted = pull.from + (Self.along(p, pull.start, pull.out, eye) - pull.first) / pull.rate
        set(Swift.min(pull.max, Swift.max(pull.min, ((wanted / step).rounded() * step * 1e6).rounded() / 1e6)))
    }

    private func set(_ value: Double) {
        guard let pull, value != pull.value else { return }
        self.pull!.value = value
        if pull.kind == .constant { workspace?.tryConstant(pull.key, value) } else { workspace?.set(pull.key, value, done: false) }
        update()
    }

    func letGo(keep: Bool) {
        guard let was = pull else { return }
        if !keep { set(was.from) }
        escape.map(NSEvent.removeMonitor)
        (escape, pull, pulling) = (nil, nil, nil)
        if was.kind == .variable {
            workspace?.slide(false)
        } else if keep, was.value != was.from {
            workspace?.writeConstant(was.key, was.value)
        } else {
            workspace?.tryConstant(was.key, nil)
        }
        update()
        see()
    }

    // typed or picked beside its name
    func change(_ key: String, to value: Double) {
        guard let workspace, workspace.savedForNames() else { return }
        if let size = workspace.engine?.report?.values.first(where: { $0.key == key }) {
            workspace.set(key, min(max(size.whole == true ? value.rounded() : value, size.min), size.max), done: true)
        } else {
            workspace.writeConstant(key, value)
        }
    }

    // the slider beside its name, for a variable, as the one in the left panel
    func slider(_ key: String) -> Report.Value? { workspace?.engine?.report?.values.first { $0.key == key } }
    func tint(_ key: String) -> Color { workspace?.color(ofSize: key).map { Color(nsColor: nsColor($0)) } ?? Theme.tint }
    func slide(_ key: String, to value: Double) { workspace?.set(key, value, done: false) }

    // false when it can't be slid now
    func hold(_ held: Bool) -> Bool {
        guard let workspace, !held || workspace.savedForNames() else { return false }
        workspace.slide(held)
        return true
    }

    // shows its line, where the code is open, and gives what it can be: nothing for a requirement, which is changed in the code on purpose
    enum Choice { case number(Double), list([(name: String, value: Double)], now: Double) }

    func open(_ key: String) -> Choice? {
        guard let workspace, let report = workspace.engine?.report else { return nil }
        if let need = report.requirements?.first(where: { "need:\($0.key)" == key }) { if workspace.showCode { workspace.revealCode(need.file, line: need.line) }; return nil }
        if let constant = workspace.lets[key] { if workspace.showCode { workspace.revealCode(constant.file, line: constant.line) }; return .number(constant.value) }
        guard let size = report.values.first(where: { $0.key == key }) else { return nil }
        if workspace.showCode { workspace.revealCode(ofSize: key) }
        let now = workspace.values[key] ?? size.value
        guard let choices = size.toggle ? [1, 0] : size.choices else { return .number(now) }
        return .list(choices.map { (Self.text(size, $0), $0) }, now: now)
    }
}
