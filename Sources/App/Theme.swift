import AppKit
import SwiftUI

// The browser viewer's look (style.css): shadcn's zinc greys, a yellow tint, orange for a changed size,
// and the code panel in Xcode's Dusk. Each colour has its light and dark value, as `light-dark()` there.
enum Theme {
    static func color(_ light: Int, _ dark: Int, alpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            nsColor(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light, alpha: alpha)
        })
    }

    static let bg = color(0xffffff, 0x0f0f11)
    static let view = color(0xf4f4f5, 0x18181b)
    static let muted = color(0xf4f4f5, isGlass ? 0x37373c : 0x27272a)
    static let text = color(0x09090b, 0xfafafa)
    static let label = color(0x3f3f46, 0xd4d4d8)
    static let dim = color(0x71717a, 0xa1a1aa)
    static let line = color(0xe4e4e7, isGlass ? 0x404046 : 0x2e2e33)
    static let input = color(0xe4e4e7, 0x3f3f46)
    static let primary = color(0x18181b, 0xfafafa)
    static let onPrimary = color(0xfafafa, 0x18181b)
    static let tint = color(0xeab308, 0xfacc15)
    static let accent = color(0xa16207, 0xfacc15)
    static let accentSoft = color(0xfef9c3, 0x3a2e05)
    static let ring = color(0xeab308, 0xfacc15, alpha: 0.35)
    static let bad = color(0xdc2626, 0xf87171)
    static let badSoft = color(0xfef2f2, 0x2a1215)
    static let warn = color(0xc2410c, 0xfb923c)
    static let warnSoft = color(0xfff7ed, 0x2c1a0c)
    static let changed = color(0xd97706, 0xd97706)  // a file, since the last commit
    static let good = color(0x16a34a, 0x4ade80)
    static let footer = color(0xfafafa, 0x121214)
    static let pink = Color(nsColor: nsColor(0xe5177b))

    static let side = color(0x1d4ed8, 0x7db3ff)

    // a part's colour for lines and words: darker on white and lighter on black, by how much it would be lost there
    static func readable(_ rgb: Int, by share: Double) -> Color {
        let parts = [16, 8, 0].map { Double((rgb >> $0) & 0xff) }, light = (0.3 * parts[0] + 0.59 * parts[1] + 0.11 * parts[2]) / 255
        func mixed(_ end: Double, _ share: Double) -> Int { parts.reduce(0) { $0 << 8 | Int($1 + (end - $1) * min(max(share, 0), 1)) } }
        return color(mixed(0, share * light * 1.5), mixed(255, share * (1 - light) * 1.5))
    }

    // light, dark, or as the computer is set
    enum Look: String, CaseIterable { case auto, light, dark }
    @MainActor static func wear(_ look: Look) { NSApp.appearance = look == .auto ? nil : NSAppearance(named: look == .dark ? .darkAqua : .aqua) }

    // Apple's glass, and the left panel over the model rather than beside it
    static let isGlass = { if #available(macOS 26, *) { true } else { false } }()

    static let font = Font.system(size: 13)
    static let small = Font.system(size: 12.5)
    static let tiny = Font.system(size: 11)

    // the code panel, always dark
    enum Code {
        static let bg = nsColor(0x292b34)
        static let bar = nsColor(0x1f2129)
        static let tab = nsColor(0x3a3e4a)
        static let text = NSColor.white
        static let dim = nsColor(0x8a8f9c)
        static let step = nsColor(0x4a4632)
        static let line = nsColor(0x3a3e4a)
        // Dusk's own, in sRGB
        static let key = nsColor(0xc2349b)
        static let number = nsColor(0x8b84cf)
        static let string = nsColor(0xe44347)
        static let comment = nsColor(0x4dbf56)
        static let attribute = nsColor(0x68878f)
        static let directive = nsColor(0xd28f5a)
        static let declaredType = nsColor(0x6bdfff)
        static let declaredName = nsColor(0x4eb0cc)
        static let project = nsColor(0x93c96a)
        static let system = nsColor(0x00afca)
        static let caret = nsColor(0xfacc15)
        static let selection = nsColor(0xfacc15, alpha: 0.35)
        static let font = NSFont(name: "SFMono-Regular", size: 12.5) ?? NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    }
}

// a floating panel over the model, as the browser's layers and tools
struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .glass(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension View {
    func panel() -> some View { modifier(Panel()) }

    // what floats over the model is of Apple's glass, and of a blurred material before macOS 26. line: a colour that says something
    @ViewBuilder func glass(_ shape: some InsettableShape, line: Color? = nil, dash: [CGFloat] = [], isFlat: Bool = false) -> some View {
        if #available(macOS 26, *) {
            // a little colour on it, so that grey words can be read over any part
            background(Theme.color(0xffffff, 0x232327, alpha: 0.65), in: shape).glassEffect(.regular, in: shape)
                .overlay { if let line { shape.strokeBorder(line, style: StrokeStyle(lineWidth: 1, dash: dash)) } }
        } else {
            background(.regularMaterial, in: shape).overlay(shape.strokeBorder(line ?? Theme.line, style: StrokeStyle(lineWidth: 1, dash: dash)))
                .shadow(color: .black.opacity(isFlat ? 0 : 0.10), radius: 12, y: 6)
        }
    }
}

// the browser's buttons: bordered and white, or black for the main one
struct WebButton: ButtonStyle {
    var primary = false
    var height: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .foregroundStyle(primary ? Theme.onPrimary : Theme.text)
            .background(primary ? Theme.primary : (configuration.isPressed ? Theme.muted : Theme.bg), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(primary ? Theme.primary : Theme.input))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(Rectangle())
    }
}

// the browser's switches: yellow when on, orange for a changed size
struct WebSwitch: ToggleStyle {
    var on = Theme.tint

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                Capsule().fill(configuration.isOn ? on : Theme.input)
                    .frame(width: 32, height: 18)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 14, height: 14).shadow(color: .black.opacity(0.25), radius: 1, y: 1).padding(2)
                    }
                    .animation(.easeOut(duration: 0.15), value: configuration.isOn)
                configuration.label.font(Theme.small).foregroundStyle(Theme.label)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// a thin track filled up to the thumb, a white thumb ringed in the fill colour, and a tick where the last commit had it
struct WebSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var fill: Color = Theme.tint
    var tick: Double?
    var editing: (Bool) -> Void = { _ in }

    @State private var dragging = false

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width - 16, 1)
            let span = max(range.upperBound - range.lowerBound, 1e-9)
            let at = CGFloat((min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.muted).overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1)).frame(height: 4)
                Capsule().fill(fill).frame(width: 8 + at * width, height: 4)
                if let tick {
                    let t = CGFloat((min(max(tick, range.lowerBound), range.upperBound) - range.lowerBound) / span)
                    RoundedRectangle(cornerRadius: 1).fill(Theme.dim.opacity(0.7)).frame(width: 2, height: 16).offset(x: 7 + t * width)
                }
                Circle().fill(.white)
                    .overlay(Circle().strokeBorder(fill, lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                    .frame(width: 16, height: 16)
                    .scaleEffect(dragging ? 1.1 : 1)
                    .offset(x: at * width)
            }
            .frame(height: 16)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !dragging { dragging = true; editing(true) }
                    let share = min(max((drag.location.x - 8) / width, 0), 1)
                    value = range.lowerBound + Double(share) * span
                }
                .onEnded { _ in dragging = false; editing(false) })
        }
        .frame(height: 20)
    }
}
