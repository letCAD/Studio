import AppKit
import Code2CADCore
import SwiftUI

// The model's Swift code, typed as in Xcode: colours, ⌘/ to comment, ⌘[ ⌘] to indent, Tab and Return keep the indentation,
// and completion with Esc or ⌃Space: what fits at the caret, from Code2CADCore's Completion, as in the browser.
struct Editor: NSViewRepresentable {
    @Binding var text: String
    @Binding var caret: Int  // UTF-16, for ⌥-click on the model
    let complete: (String, Int) -> Completion.Answer?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        let view = CodeTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        view.minSize = NSSize(width: 0, height: 0)
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        scroll.documentView = view
        view.delegate = context.coordinator
        view.font = Coordinator.font
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.smartInsertDeleteEnabled = false
        view.textContainerInset = NSSize(width: 6, height: 8)
        // Xcode's Dusk, as the browser's code panel
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.Code.bg
        view.backgroundColor = Theme.Code.bg
        view.insertionPointColor = Theme.Code.caret
        view.selectedTextAttributes = [.backgroundColor: Theme.Code.selection]
        view.typingAttributes = Coordinator.plain
        view.defaultParagraphStyle = Coordinator.paragraph
        scroll.verticalRulerView = LineNumbers(view: view, scroll: scroll)
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        view.string = text
        context.coordinator.highlight(view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? CodeTextView, view.string != text else { return }
        // another file, or the file changed on disk: keep the caret where it was when it still fits
        let caret = view.selectedRange()
        view.string = text
        view.setSelectedRange(NSRange(location: min(caret.location, (text as NSString).length), length: 0))
        context.coordinator.highlight(view)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        static let font = Theme.Code.font
        static let bold = NSFontManager.shared.convert(Theme.Code.font, toHaveTrait: .boldFontMask)
        static let paragraph: NSParagraphStyle = {
            let style = NSMutableParagraphStyle()
            style.lineHeightMultiple = 1.35  // the browser's 1.7 line height
            return style
        }()
        static let plain: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.Code.text, .paragraphStyle: paragraph]
        var parent: Editor

        init(_ parent: Editor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            highlight(view)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            let at = view.selectedRange().location
            if parent.caret != at { DispatchQueue.main.async { self.parent.caret = at } }
        }

        // the entries for the word being typed, inserted with their placeholders' names, as the browser inserts them
        func textView(_ textView: NSTextView, completions words: [String], forPartialWordRange range: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
            let caret = range.location + range.length
            guard let answer = parent.complete(textView.string, caret), answer.from == range.location else { return [] }
            var seen = Set<String>()
            return answer.entries.map { $0.insert.replacing(#/\$\{([^}]*)\}/#) { String($0.1) }.replacingOccurrences(of: "\t", with: "    ") }
                .filter { seen.insert($0).inserted }
        }

        // Xcode's default colours, enough to read the code; the whole file each time, model files are short
        func highlight(_ view: NSTextView) {
            guard let storage = view.textStorage else { return }
            let text = storage.string
            let all = NSRange(location: 0, length: (text as NSString).length)
            storage.beginEditing()
            storage.setAttributes(Self.plain, range: all)
            func paint(_ pattern: Regex<Substring>, _ color: NSColor) {
                for found in text.matches(of: pattern) { storage.addAttribute(.foregroundColor, value: color, range: NSRange(found.range, in: text)) }
            }
            func paintGroup(_ pattern: Regex<(Substring, Substring)>, _ color: NSColor) {
                for found in text.matches(of: pattern) { storage.addAttribute(.foregroundColor, value: color, range: NSRange(found.1.startIndex..<found.1.endIndex, in: text)) }
            }
            paint(#/\b[A-Z]\w*/#, Theme.Code.typeName)
            paintGroup(#/\b(struct|var|let|func|return|some|if|else|for|in|guard|switch|case|default|extension|enum|true|false|nil|self|static|import|private|throws|try|while|where|init)\b/#, Theme.Code.key)
            for found in text.matches(of: #/\b(struct|var|let|func|return|some|if|else|for|in|guard|switch|case|default|extension|enum|true|false|nil|self|static|import|private|throws|try|while|where|init)\b/#) {
                storage.addAttribute(.font, value: Self.bold, range: NSRange(found.1.startIndex..<found.1.endIndex, in: text))
            }
            paintGroup(#/\b(\d+(?:\.\d+)?)/#, Theme.Code.number)
            paint(#/"(?:[^"\\\n]|\\.)*"/#, Theme.Code.string)
            paint(#/\/\/[^\n]*/#, Theme.Code.comment)  // last, so a number or a string in a comment is a comment
            storage.endEditing()
        }
    }
}

final class CodeTextView: NSTextView {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "/": toggleComment(); return true
        case "]": indent(by: 1); return true
        case "[": indent(by: -1); return true
        default: return super.performKeyEquivalent(with: event)
        }
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .control, event.charactersIgnoringModifiers == " " { return complete(nil) }
        super.keyDown(with: event)
    }

    override func insertTab(_ sender: Any?) { insertText("    ", replacementRange: selectedRange()) }

    // a new line starts where the one above did, one step further after a {
    override func insertNewline(_ sender: Any?) {
        let text = string as NSString
        let line = text.substring(with: text.lineRange(for: NSRange(location: selectedRange().location, length: 0)))
        var indent = String(line.prefix { $0 == " " || $0 == "\t" })
        let before = text.substring(to: selectedRange().location).trimmingCharacters(in: .whitespaces)
        if before.hasSuffix("{") || before.hasSuffix("(") || before.hasSuffix("[") { indent += "    " }
        insertText("\n" + indent, replacementRange: selectedRange())
    }

    // the selected lines, whole, and what replaces them
    private func replaceLines(_ change: ([String]) -> [String]) {
        let text = string as NSString
        let range = text.lineRange(for: selectedRange())
        var lines = text.substring(with: range).components(separatedBy: "\n")
        let endsWithNewline = lines.last == ""
        if endsWithNewline { lines.removeLast() }
        let new = change(lines).joined(separator: "\n") + (endsWithNewline ? "\n" : "")
        guard shouldChangeText(in: range, replacementString: new) else { return }
        textStorage?.replaceCharacters(in: range, with: new)
        didChangeText()
        setSelectedRange(NSRange(location: range.location, length: (new as NSString).length - (endsWithNewline ? 1 : 0)))
    }

    // ⌘/: comments the lines out, or back in when they all are, with the // at the lines' shared indentation like Xcode
    func toggleComment() {
        replaceLines { lines in
            let filled = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let commented = !filled.isEmpty && filled.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            if commented {
                return lines.map { line in
                    guard let at = line.range(of: "//") else { return line }
                    let after = line[at.upperBound...]
                    return String(line[..<at.lowerBound]) + (after.hasPrefix(" ") ? after.dropFirst() : after)
                }
            }
            let indent = filled.map { $0.prefix { $0 == " " }.count }.min() ?? 0
            return lines.map { $0.trimmingCharacters(in: .whitespaces).isEmpty ? $0 : String($0.prefix(indent)) + "// " + $0.dropFirst(indent) }
        }
    }

    func indent(by steps: Int) {
        replaceLines { lines in
            lines.map { line in
                if steps > 0 { return line.isEmpty ? line : "    " + line }
                return String(line.dropFirst(min(4, line.prefix { $0 == " " }.count)))
            }
        }
    }
}

// the line numbers in the margin, dim as in the browser
final class LineNumbers: NSRulerView {
    private weak var text: NSTextView?

    init(view: NSTextView, scroll: NSScrollView) {
        text = view
        super.init(scrollView: scroll, orientation: .verticalRuler)
        ruleThickness = 44
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: NSText.didChangeNotification, object: view)
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        scroll.contentView.postsBoundsChangedNotifications = true
    }

    required init(coder: NSCoder) { fatalError("not from a nib") }

    @objc private func changed() { needsDisplay = true }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        Theme.Code.bg.setFill()
        bounds.fill()
        guard let view = text, let layout = view.layoutManager, let container = view.textContainer else { return }
        let string = view.string as NSString
        let visible = view.visibleRect
        let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var line = string.substring(to: characters.location).reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: Theme.Code.dim.withAlphaComponent(0.6)]
        let offset = convert(NSPoint.zero, from: view).y
        func draw(_ number: Int, _ rect: NSRect) {
            let label = "\(number)" as NSString
            let size = label.size(withAttributes: attributes)
            let y = rect.minY + view.textContainerInset.height + offset + (rect.height - size.height) / 2
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: y), withAttributes: attributes)
        }
        var at = characters.location
        while at < NSMaxRange(characters) && at < string.length {
            let glyph = layout.glyphIndexForCharacter(at: at)
            draw(line, layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil))
            line += 1
            at = NSMaxRange(string.lineRange(for: NSRange(location: at, length: 0)))
        }
        // the empty line after the last newline
        if at >= string.length && (string.length == 0 || string.hasSuffix("\n")) && !layout.extraLineFragmentRect.isEmpty {
            draw(line, layout.extraLineFragmentRect)
        }
    }
}
