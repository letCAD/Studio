import AppKit
import SwiftUI

// One entry of the completion list: what SourceKit-LSP or the shared word list suggests at the caret
struct Suggestion: Identifiable, Equatable {
    let id: Int
    let label: String  // "Cylinder(d: Double, h: Double)"
    let insert: String  // with placeholders as `${1:name}` or `${name}`, written as Xcode's `<#name#>` when taken
    let detail: String?  // the type, or what it returns
    let kind: Kind
    let from: Int  // where the word it replaces starts, UTF-16
    let filter: String  // matched against what is typed
    let documentation: String?

    // Xcode's letters in coloured squares
    enum Kind {
        case type, function, property, enumCase, keyword, other
        var letter: String {
            switch self {
            case .type: "S"
            case .function: "M"
            case .property: "V"
            case .enumCase: "E"
            case .keyword: "K"
            case .other: "•"
            }
        }
        var color: Color {
            switch self {
            case .type: Color(nsColor: nsColor(0xa06cd5))
            case .function: Color(nsColor: nsColor(0x3e8ed0))
            case .property: Color(nsColor: nsColor(0x4caf7d))
            case .enumCase: Color(nsColor: nsColor(0xd0a33e))
            case .keyword: Color(nsColor: nsColor(0x8a8f9c))
            case .other: Color(nsColor: nsColor(0x6b7080))
            }
        }
        // LSP's CompletionItemKind
        init(lsp: Int?) {
            switch lsp {
            case 7, 8, 22, 25, 13: self = .type  // class, interface, struct, type parameter, enum
            case 2, 3, 4: self = .function  // method, function, constructor
            case 5, 6, 10, 21: self = .property  // field, variable, property, constant
            case 20: self = .enumCase
            case 14: self = .keyword
            default: self = .other
            }
        }
        // the shared word list's kinds
        init(shared: String) {
            switch shared {
            case "struct", "class", "enum", "protocol": self = .type
            case "init", "method", "static": self = .function
            case "property": self = .property
            case "case": self = .enumCase
            case "keyword": self = .keyword
            default: self = .other
            }
        }
    }

    // the text it puts in, with Xcode's placeholders: `${1:radius}` and `${radius}` become `<#radius#>`
    var xcodeText: String {
        var text = insert.replacing(#/\$\{(?:\d+:)?([^}]*)\}/#) { "<#\($0.1)#>" }
        text = text.replacing(#/\$\d+/#, with: "")
        return text.replacingOccurrences(of: "\\}", with: "}").replacingOccurrences(of: "\\$", with: "$").replacingOccurrences(of: "\t", with: "    ")
    }

    // how well it fits the word typed, nil when it doesn't: the start of the name first, as Xcode ranks
    func score(_ typed: String) -> Int? {
        if typed.isEmpty { return 0 }
        if filter.hasPrefix(typed) { return 0 }
        if filter.lowercased().hasPrefix(typed.lowercased()) { return 1 }
        var rest = Substring(filter.lowercased())
        for c in typed.lowercased() {
            guard let at = rest.firstIndex(of: c) else { return nil }
            rest = rest[rest.index(after: at)...]
        }
        return 2
    }
}

// the list under the caret, as Xcode's: a letter for the kind, the name, what it gives, and its documentation below
@MainActor
final class CompletionPopup {
    final class Model: ObservableObject {
        @Published var items: [Suggestion] = []
        @Published var selected = 0
        @Published var typed = ""
    }

    let model = Model()
    private var panel: NSPanel?
    var isOpen: Bool { panel?.isVisible == true }
    var accept: (Suggestion) -> Void = { _ in }

    func show(_ items: [Suggestion], typed: String, under rect: NSRect, in window: NSWindow?) {
        let ranked = items.compactMap { item in item.score(typed).map { (item, $0) } }
            .enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
        guard !ranked.isEmpty, let window else { return close() }
        let keep = isOpen ? model.items[safe: model.selected]?.label : nil
        model.items = Array(ranked.prefix(200))
        model.selected = keep.flatMap { label in model.items.firstIndex { $0.label == label } } ?? 0
        model.typed = typed
        let panel = self.panel ?? makePanel()
        let height = CGFloat(min(model.items.count, 9)) * 22 + 8 + (model.items.contains { $0.documentation != nil } ? 54 : 0)
        panel.setFrame(NSRect(x: rect.minX - 30, y: rect.minY - height - 4, width: 520, height: height), display: true)
        if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
        panel.orderFront(nil)
    }

    func move(_ by: Int) {
        guard !model.items.isEmpty else { return }
        model.selected = (model.selected + by + model.items.count) % model.items.count
    }

    func choose() {
        guard let item = model.items[safe: model.selected] else { return close() }
        close()
        accept(item)
    }

    func close() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hidesOnDeactivate = true
        panel.contentView = NSHostingView(rootView: PopupList(model: model) { [weak self] index in
            self?.model.selected = index
            self?.choose()
        })
        self.panel = panel
        return panel
    }
}

private struct PopupList: View {
    @ObservedObject var model: CompletionPopup.Model
    let picked: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.items.enumerated()), id: \.offset) { index, item in
                            row(item, on: index == model.selected).id(index)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { picked(index) }
                                .onTapGesture { model.selected = index }
                        }
                    }
                    .padding(4)
                }
                .onChange(of: model.selected) { scroll.scrollTo($0) }
            }
            if let doc = model.items[safe: model.selected]?.documentation {
                Text(doc).font(.system(size: 11.5)).foregroundStyle(Color(nsColor: Theme.Code.dim)).lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .overlay(alignment: .top) { Rectangle().fill(Color(nsColor: Theme.Code.line)).frame(height: 1) }
            }
        }
        .background(Color(nsColor: nsColor(0x23252d)), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: Theme.Code.line)))
        .environment(\.colorScheme, .dark)
    }

    private func row(_ item: Suggestion, on: Bool) -> some View {
        HStack(spacing: 8) {
            Text(item.kind.letter).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 16, height: 16).background(item.kind.color, in: RoundedRectangle(cornerRadius: 4))
            Text(highlighted(item.label)).font(.custom("SF Mono", size: 12)).lineLimit(1)
            Spacer(minLength: 8)
            if let detail = item.detail, detail != item.label {
                Text(detail).font(.system(size: 11)).foregroundStyle(on ? .white.opacity(0.75) : Color(nsColor: Theme.Code.dim)).lineLimit(1)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .background(on ? Color(nsColor: nsColor(0x2f63d6)) : .clear, in: RoundedRectangle(cornerRadius: 4))
    }

    // the part typed in bold, as Xcode shows it
    private func highlighted(_ label: String) -> AttributedString {
        var text = AttributedString(label)
        text.foregroundColor = .white
        if !model.typed.isEmpty, label.lowercased().hasPrefix(model.typed.lowercased()),
           let end = text.index(text.startIndex, offsetByCharacters: model.typed.count, limitedBy: text.endIndex) {
            text[text.startIndex..<end].font = .custom("SF Mono", size: 12).bold()
        }
        return text
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

private extension AttributedString {
    func index(_ i: AttributedString.Index, offsetByCharacters n: Int, limitedBy limit: AttributedString.Index) -> AttributedString.Index? {
        var at = i
        for _ in 0..<n {
            guard at < limit else { return nil }
            at = characters.index(after: at)
        }
        return at
    }
}
