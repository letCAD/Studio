import StudioCore
import SwiftUI

// how long each step of a build took, when the settings ask for it: see BuildTiming
struct TimingPanel: View {
    @ObservedObject var engine: Engine
    @AppStorage("code2cad.timing") private var on = false
    private static let colors: [String: Int] = ["compile": 0x8b5cf6, "shapes": 0x3b82f6, "mesh": 0x14b8a6, "references": 0xa8a29e, "checks": 0xf97316, "other": 0x71717a, "load": 0x22c55e, "live": 0xeab308]

    var body: some View {
        if on, let timing = engine.timing {
            TimelineView(.animation(minimumInterval: 0.1, paused: timing.done != nil)) { _ in panel(timing, at: timing.done ?? Date().timeIntervalSince1970) }
        }
    }

    private func panel(_ timing: BuildTiming, at now: Double) -> some View {
        let segments = timing.segments(at: now), total = max(segments.reduce(0) { $0 + $1.seconds }, 0.001), all = now - timing.start
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Build timing").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Text(timing.hasFailed ? "failed" : timing.done == nil ? seconds(all) + "…" : seconds(all))
                Button { on = false } label: { Text("×").font(.system(size: 15)).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).padding(.vertical, -4).padding(.trailing, -6).accessibilityLabel("Close")
            }
            bar(timing, segments, total, all).padding(.bottom, 6)
            ForEach([BuildTiming.Phase.draft, .exact], id: \.self) { phase in
                let mine = segments.filter { $0.phase == phase }
                if !mine.isEmpty {
                    HStack { Text(phase.rawValue.uppercased()).fontWeight(.semibold).foregroundStyle(Theme.text); Spacer(); Text(seconds(mine.reduce(0) { $0 + $1.seconds })) }
                        .font(.system(size: 11)).padding(.top, phase == .exact ? 4 : 0)
                    ForEach(Array(mine.enumerated()), id: \.offset) { _, one in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 3).fill(color(one)).frame(width: 10, height: 10)
                            Text(one.label)
                            Spacer()
                            Text(seconds(one.seconds)).fontWeight(.medium).foregroundStyle(Theme.text)
                            Text("\(Int((one.seconds / total * 100).rounded()))%").frame(width: 34, alignment: .trailing)
                        }
                    }
                }
            }
        }
        .font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.dim).lineLimit(1)
        .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 12)
        .frame(maxWidth: 300)
        .panel()
    }

    // the steps side by side, and a mark where the draft was on screen
    private func bar(_ timing: BuildTiming, _ segments: [BuildTiming.Segment], _ total: Double, _ all: Double) -> some View {
        GeometryReader { space in
            HStack(spacing: 0) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, one in
                    color(one).frame(width: space.size.width * one.seconds / total).help("\(one.label): \(seconds(one.seconds))")
                }
            }
            .frame(height: 12).clipShape(RoundedRectangle(cornerRadius: 4)).offset(y: 16)
            if let shown = timing.draftShown {
                let at = min((shown - timing.start) / max(all, 0.001), 1), x = space.size.width * at
                Rectangle().fill(Theme.text).frame(width: 1.5, height: 31).offset(x: x)
                Text("draft on screen \(seconds(shown - timing.start))").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.text).fixedSize()
                    .frame(width: 0, alignment: at > 0.75 ? .trailing : at < 0.25 ? .leading : .center)
                    .offset(x: x + (at > 0.75 ? -3 : at < 0.25 ? 4 : 0), y: -1)
            }
        }
        .frame(height: 31)
    }

    private func color(_ one: BuildTiming.Segment) -> Color { Color(nsColor: nsColor(Self.colors[one.key] ?? 0x71717a)).opacity(one.phase == .draft ? 0.6 : 1) }
    private func seconds(_ time: Double) -> String { String(format: time < 10 ? "%.2f s" : "%.1f s", max(time, 0)) }
}
