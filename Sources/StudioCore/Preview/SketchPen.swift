import Foundation

// A sketch as it is drawn: the shapes so far and the one under the pointer, what was typed of it, and what the pointer snaps to.
// Points are on the face, in mm from its middle. The browser page has the same in sketch.js
public struct SketchPen: Sendable {
    public typealias Q = SIMD2<Double>
    public typealias Key = SketchShape.Dimension.Key
    typealias Side = SketchShape.Side
    public enum Tool: String, CaseIterable, Sendable { case select, line, arc, rectangle, circle }

    // chord: the end of an arc that isn't bent yet
    private enum Draft { case rectangle(Q), circle(Q), path([Q], [Double], chord: Q?) }
    // where the pointer is, what it snapped to, a few pixels there in mm, and the step of round numbers
    private struct Cursor { let raw, at: Q, near, step: Double }
    private struct Held { let shape: Int, handle: Int?, from: Q, was: SketchShape, all: [SketchShape] }

    public private(set) var tool = Tool.rectangle
    public private(set) var shapes: [SketchShape] = []
    public private(set) var selected: Int?
    public private(set) var guides: [(from: Q, to: Q)] = []  // what the pointer is in line with
    public private(set) var problem: String?  // of what was asked last
    public var snaps: [Q] = []  // corners and middles of the part's own edges
    private var past: [[SketchShape]] = [], draft: Draft?, cursor: Cursor?, held: Held?
    private var typed: [Key: Double] = [:]

    public init() {}

    public var isDrafting: Bool { draft != nil }
    public var isHolding: Bool { held != nil }
    public var isEmpty: Bool { shapes.isEmpty }
    public var chosen: SketchShape? { selected.map { shapes[$0] } }
    public func isTyped(_ key: Key) -> Bool { typed[key] != nil }

    // what to do next
    public var hint: String {
        switch (tool, draft) {
        case (.line, nil), (.arc, nil): "Click where the outline starts"
        case (.line, _): "Click the next point, or type the length. Back at the start it closes"
        case (.arc, .path(_, _, chord: .some)): "Move to bend it, or type the radius"
        case (.arc, _): "Click where the arc ends"
        case (.rectangle, nil): "Click a corner, or drag from one to the other"
        case (.rectangle, _): "Click the opposite corner, or type the width, Tab, the height"
        case (.circle, nil): "Click its middle, or drag out from there"
        case (.circle, _): "Click how far it goes, or type the diameter"
        case (.select, _): selected == nil ? "Click a shape to change it, or drag beside them to turn the model" : "Drag it or its corners, or type a size"
        }
    }

    // MARK: - the pointer

    public mutating func point(_ raw: Q, near: Double, freely: Bool) { cursor = snap(raw, near, freely) }
    public mutating func leave() {
        if draft == nil { cursor = nil }
        guides = []
    }

    // on a corner or a middle, in line with one, or at a round number
    private mutating func snap(_ raw: Q, _ near: Double, _ freely: Bool, but skipped: Int? = nil) -> Cursor {
        let step = freely ? 0.1 : [0.1, 0.5, 1, 5, 10].first { $0 >= near * 0.35 } ?? 50
        func round(_ v: Double) -> Double { SketchShape.tidy((v / step).rounded() * step) }
        func at(_ p: Q) -> Cursor { Cursor(raw: raw, at: p, near: near, step: step) }
        guides = []
        if freely { return at(Q(round(raw.x), round(raw.y))) }
        let own: [Q] = switch draft {
        case .rectangle(let from), .circle(let from): [from]
        case .path(let points, _, _): points
        case nil: []
        }
        if canClose, SketchShape.far(raw, own[0]) < near * 1.3 { return at(own[0]) }
        let others = [Q()] + own + snaps + shapes.enumerated().flatMap { $0 == skipped ? [] : [$1.place] + $1.handles }
        func closest(_ some: [Q]) -> Q? { some.min { SketchShape.far($0, raw) < SketchShape.far($1, raw) } }
        if let on = closest(others.filter { SketchShape.far($0, raw) < near }) { return at(on) }
        var to = Q(round(raw.x), round(raw.y)), lines: [Q] = []
        for k in 0..<2 {
            func off(_ p: Q) -> Double { abs(p[k] - raw[k]) }
            guard let least = others.map(off).min(), least < near * 0.6, let ref = closest(others.filter { off($0) == least }) else { continue }
            to[k] = ref[k]
            lines.append(ref)
        }
        guides = lines.map { ($0, to) }
        return at(to)
    }

    // MARK: - the shape under the pointer

    private struct Drafted { var shape: SketchShape?, end = Q(), bulge = 0.0, points: [Q] }

    // its points so far, and as a shape when it is whole
    private var drafted: Drafted? {
        switch draft {
        case nil: return nil
        case .rectangle(let from):
            let to = cursor?.at ?? from
            let shape = SketchShape.rectangle(from: from, to: Q(typed[.width].map { from.x + (to.x < from.x ? -$0 : $0) } ?? to.x, typed[.height].map { from.y + (to.y < from.y ? -$0 : $0) } ?? to.y))
            return Drafted(shape: shape, points: shape.points + shape.points.prefix(1))
        case .circle(let from):
            let shape = SketchShape.circle(from, width: SketchShape.tidy(typed[.width] ?? 2 * SketchShape.far(from, cursor?.at ?? from)))
            return Drafted(shape: shape, points: shape.points + shape.points.prefix(1))
        case .path(let points, let bulges, let chord):
            let from = points.last!, side = chord.map { bent(points, bulges, to: $0) } ?? Side(from, sized(from), 0)
            return Drafted(shape: nil, end: side.b, bulge: side.bulge, points: bulges.indices.flatMap { Side(points[$0], points[$0 + 1], bulges[$0]).points } + side.points + [side.b])
        }
    }

    // where the pointer is, but as far away as was typed
    private func sized(_ from: Q) -> Q {
        let to = cursor?.at ?? from
        guard typed[.length] != nil || typed[.angle] != nil else { return to }
        let angle = typed[.angle].map { $0 * .pi / 180 } ?? atan2(to.y - from.y, to.x - from.x)
        return SketchShape.tidy(from + Q(cos(angle), sin(angle)) * (typed[.length] ?? SketchShape.far(from, to)))
    }

    // the arc through the pointer: going on smoothly from the side before it, or into the first one, half a circle, or a round radius
    private func bent(_ points: [Q], _ bulges: [Double], to end: Q) -> Side {
        let from = points.last!
        guard let cursor else { return Side(from, end, 0) }
        let raw = Side(from, through: cursor.raw, end)
        guard raw.bulge != 0 else { return raw }
        if let radius = typed[.radius] { return raw.with(radius: radius) }
        var stops = [Side(from, end, 1), Side(from, end, -1)]
        if let last = bulges.last {
            stops.append(Side(from, along: Side(points[points.count - 2], from, last).heading(), end))
            if SketchShape.far(end, points[0]) < 1e-6 { stops.append(Side(from, end, -Side(end, along: -Side(points[0], points[1], bulges[0]).heading(atStart: true), from).bulge)) }
        }
        func off(_ side: Side) -> Double { SketchShape.far(side.through, raw.through) }
        if let stop = stops.filter({ $0.bulge != 0 }).min(by: { off($0) < off($1) }), off(stop) < cursor.near { return stop }
        let radius = (raw.radius / cursor.step).rounded() * cursor.step
        return radius > raw.length / 2 ? raw.with(radius: radius) : raw
    }

    public var canClose: Bool {
        guard case .path(let points, let bulges, _) = draft else { return false }
        return points.count > 2 || bulges.contains { $0 != 0 } || (points.count == 2 && tool == .arc)
    }

    // a click there
    public mutating func put() {
        problem = nil
        guard let cursor else { return }
        guard let now = drafted else {
            selected = nil
            switch tool {
            case .line, .arc: draft = .path([cursor.at], [], chord: nil)
            case .rectangle: draft = .rectangle(cursor.at)
            case .circle: draft = .circle(cursor.at)
            case .select: break
            }
            return
        }
        if let shape = now.shape { return shape.problem == nil ? keep(shape) : () }
        guard case .path(let points, let bulges, let chord) = draft else { return }
        let closes = SketchShape.far(now.end, points[0]) < 1e-6
        if SketchShape.far(points.last!, now.end) < 1e-3 || (closes && !canClose) { return }
        typed = [:]
        if tool == .arc, chord == nil { draft = .path(points, bulges, chord: now.end) }
        else if closes { close(now.bulge) }
        else { draft = .path(points + [now.end], bulges + [now.bulge], chord: nil) }
    }

    // back to where the path starts
    public mutating func close(_ bulge: Double = 0) {
        guard canClose, case .path(let points, let bulges, _) = draft else { return }
        let shape = SketchShape.outline(points, bulges: bulges + [bulge])
        problem = shape.problem
        if problem == nil { keep(shape) } else { draft = .path(points, bulges, chord: nil) }
    }

    private mutating func keep(_ shape: SketchShape) {
        past.append(shapes)
        shapes.append(shape)
        (selected, draft, typed, guides) = (shapes.count - 1, nil, [:], [])
    }

    // MARK: - changes

    public mutating func choose(_ tool: Tool) {
        switch (draft, tool) {
        case (.path(let points, let bulges, _), .line), (.path(let points, let bulges, _), .arc): draft = .path(points, bulges, chord: nil)
        case _ where tool != self.tool: draft = nil
        default: break
        }
        (self.tool, typed, guides, problem) = (tool, [:], [], nil)
        if tool != .select { selected = nil }
    }

    // the last point of a path, or the last change
    public mutating func undo() {
        switch draft {
        case .path(let points, let bulges, .some): draft = .path(points, bulges, chord: nil)
        case .path(let points, let bulges, nil) where points.count > 1: draft = .path(points.dropLast(), bulges.dropLast(), chord: nil)
        case .some: draft = nil
        case nil: if let last = past.popLast() { (shapes, selected) = (last, nil) }
        }
        (typed, problem) = ([:], nil)
    }

    // what Escape does here, false when there is nothing left
    public mutating func escape() -> Bool {
        problem = nil
        if draft != nil { (draft, typed, guides) = (nil, [:], []) }
        else if tool != .select { choose(.select) }
        else if selected != nil { selected = nil }
        else { return false }
        return true
    }

    public mutating func remove() {
        guard let selected else { return }
        past.append(shapes)
        shapes.remove(at: selected)
        (self.selected, problem) = (nil, nil)
    }

    public mutating func deselect() { (selected, problem) = (nil, nil) }

    // put exactly there
    public mutating func place(_ at: Q) {
        guard let selected, at != shapes[selected].place, at.x.isFinite, at.y.isFinite else { return }
        past.append(shapes)
        shapes[selected] = shapes[selected].moved(at - shapes[selected].place)
    }

    // MARK: - its dimensions

    public var dimensions: [SketchShape.Dimension] {
        guard draft != nil else { return chosen?.dimensions ?? [] }
        guard cursor != nil, let now = drafted else { return [] }
        if let shape = now.shape { return shape.dimensions }
        guard case .path(let points, _, let chord) = draft else { return [] }
        let side = Side(points.last!, now.end, now.bulge)
        if chord != nil { return side.bulge == 0 ? [] : [.init(key: .radius, name: "Radius", sign: "R", value: side.radius, at: side.through, away: side.middle)] }
        if side.length < 1e-6, typed[.length] == nil { return [] }
        let d = side.b - side.a
        return [.init(key: .length, name: "Length", value: side.length, at: side.middle, away: side.middle + Q(-d.y, d.x)),
                .init(key: .angle, name: "Angle", unit: "°", value: SketchShape.tidy(atan2(d.y, d.x) * 180 / .pi), at: side.a, away: side.b)]
    }

    // a number typed for one, nil when it isn't one yet: the shape under the pointer has it at once, the selected one with `size`
    public mutating func type(_ key: Key, _ value: Double?) {
        guard draft != nil else { return }
        typed[key] = value.flatMap { key == .angle || $0 > 0 ? $0 : nil }
    }

    public mutating func size(_ key: Key, _ value: Double?) {
        guard let selected, let old = dimensions.first(where: { $0.key == key })?.value else { return }
        if let value, abs(value - old) < 5e-4 { return }
        guard let value, value > 0, value < 10_000 else { return problem = "Give a size above 0 mm" }
        let next = shapes[selected].resized(key, value)
        problem = next.problem
        guard problem == nil else { return }
        past.append(shapes)
        shapes[selected] = next
    }

    // MARK: - dragging a shape or its corners

    // what of the sketch is there: a corner of the selected shape, or a shape by its line, or by what is in it
    public func touched(_ at: Q, near: Double) -> (shape: Int, handle: Int?)? {
        if let selected, let handle = shapes[selected].handles.firstIndex(where: { SketchShape.far($0, at) < near }) { return (selected, handle) }
        let all = shapes.map(\.points)
        let found = all.indices.first { SketchShape.distance(at, all[$0]) < near } ?? all.indices.filter { SketchShape.inside(at, all[$0]) }.min { shapes[$0].area < shapes[$1].area }
        return found.map { ($0, nil) }
    }

    public mutating func hold(_ at: Q, near: Double) -> Bool {
        guard let (shape, handle) = touched(at, near: near) else { return false }
        (selected, problem) = (shape, nil)
        held = Held(shape: shape, handle: handle, from: at, was: shapes[shape], all: shapes)
        return true
    }

    public mutating func pull(_ to: Q, near: Double, freely: Bool) {
        guard let held else { return }
        if let handle = held.handle { return shapes[held.shape] = held.was.dragged(handle, to: snap(to, near, freely, but: held.shape).at) }
        // the shape's own place goes to a round number, or in line with something
        shapes[held.shape] = held.was.moved(snap(held.was.place + to - held.from, near, freely, but: held.shape).at - held.was.place)
    }

    public mutating func letGo() {
        guard let held else { return }
        (self.held, guides) = (nil, [])
        problem = shapes[held.shape].problem
        if problem != nil { shapes[held.shape] = held.was } else if shapes != held.all { past.append(held.all) }
    }

    // MARK: - what is drawn

    public var line: [Q] { drafted?.points ?? [] }
    public var dots: [Q] {
        var dots: [Q] = switch draft {
        case .path(let points, _, let chord): points + (chord.map { [$0] } ?? [])
        case nil: chosen?.handles ?? []
        default: []
        }
        if tool != .select, let cursor { dots.append(cursor.at) }
        return dots
    }
}
