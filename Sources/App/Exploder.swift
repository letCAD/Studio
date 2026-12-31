import AppKit

// The key E for the parts shown apart, as in the browser's explode.js: a tap lets them glide apart or back together, and scrolling
// while it is held sets how far
@MainActor
final class Exploder {
    private weak var workspace: Workspace?
    private var far = 1.0  // how far a tap takes them, as last set
    private var goal: Double?, timer: Timer?  // where they are gliding to
    private var key: (at: TimeInterval, tap: Bool)?  // while E is down
    private var scroll = (at: -Double.infinity, ours: false)  // the last one, and whether it began with E down

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    private var spread: Double {
        get { workspace?.explode ?? 0 }
        set { workspace?.explode = newValue }
    }

    // by the slider or by scrolling
    func set(_ to: Double) {
        halt()
        spread = min(max(to, 0), 1)
        far = spread < 0.05 ? 1 : spread  // closer than that a tap would seem to do nothing
    }

    func together() {
        halt()
        if spread != 0 { spread = 0 }
    }

    // for another model
    func reset() {
        together()
        (far, key) = (1, nil)
    }

    private func halt() {
        timer?.invalidate()
        (timer, goal) = (nil, nil)
    }

    func tap() {
        let to = (goal ?? spread) > 0 ? 0 : far, from = spread, start = Date()
        halt()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { spread = to; return }
        goal = to
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let t = min(Date().timeIntervalSince(start) / 0.45, 1)
                self.spread = t < 1 ? from + (to - from) * (1 - pow(1 - t, 3)) : to
                if t == 1 { self.halt() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // free: whether keys are for the model. True when it was for this
    func pressed(_ event: NSEvent, free: Bool) -> Bool {
        switch event.type {
        case .keyDown:
            if key != nil, event.isARepeat, Self.isE(event) { return true }
            if !event.isARepeat { key?.tap = false }  // another key with it
            guard free, !event.isARepeat, Self.isE(event), let workspace, let report = workspace.engine?.report else { return false }
            guard report.parts.count + report.references.count > 1 else { workspace.say("There is only one part to take apart"); return true }
            workspace.move.stop()  // parts are moved where they are put together
            workspace.push.stop()
            key = (event.timestamp, true)
            return true
        case .keyUp:
            guard let was = key, Self.isE(event) else { return false }
            key = nil
            if was.tap, event.timestamp - was.at < 0.5 { tap() }  // held for longer isn't a tap
            return true
        case .scrollWheel:  // before the camera's zoom, which has the rest of it. A trackpad sends more for a while after the fingers left
            if event.timestamp - scroll.at > 0.1 { scroll.ours = key != nil }
            scroll.at = event.timestamp
            guard scroll.ours else { return false }
            if key != nil {
                key!.tap = false
                set(spread - event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 16) / 500)  // fingers up is apart
            }
            return true
        default:
            key?.tap = false
            return false
        }
    }

    func release() { key = nil }  // its key goes up in another window

    private static func isE(_ event: NSEvent) -> Bool { event.charactersIgnoringModifiers?.lowercased() == "e" }
}
