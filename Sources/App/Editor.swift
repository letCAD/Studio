import AppKit
import StudioCore
import SwiftUI

// The model's Swift code, typed as in Xcode: colours, ⌘/ to comment, ⌘[ ⌘] to indent, Tab and Return keep the indentation,
// and completion as in Xcode: a list that opens as you type and after a dot, from SourceKit-LSP (the shared word list
// when it isn't there), Return or Tab to take one, Esc or ⌃Space to ask, and `<#placeholders#>` that Tab goes through.
struct Editor: NSViewRepresentable {
    @Binding var text: String
    @Binding var caret: Int  // UTF-16, for ⌥-click on the model
    let complete: (String, Int) async -> [Suggestion]
    var names = SwiftColors.Names()  // letCAD's and the other files', for the colours
    var editable = true
    var hunks: [GitHunk] = []  // the lines that differ from the last commit, marked in the margin as the browser's
    var reveal: (token: Int, line: Int?, find: String?, quiet: Bool)?  // a line or some text to scroll to and select
    var marked: NSRange?  // a step of the list, lit
    var follows = false  // stays at the end as it grows, unless someone scrolled up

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
        guard let view = scroll.documentView as? CodeTextView else { return }
        view.isEditable = editable
        if let ruler = scroll.verticalRulerView as? LineNumbers, ruler.hunks != hunks { ruler.hunks = hunks; ruler.needsDisplay = true }
        defer { context.coordinator.reveal(view, reveal); context.coordinator.mark(view, marked) }
        guard view.string != text else {
            if context.coordinator.painted != names { context.coordinator.highlight(view) }  // letCAD's names have come, or another file changed
            return
        }
        // another file, or the file changed on disk: keep the caret where it was when it still fits
        let caret = view.selectedRange(), atEnd = scroll.contentView.bounds.maxY > view.frame.maxY - 40
        view.string = text
        context.coordinator.typing.removeAllActions()  // what was typed before isn't where it was
        view.setSelectedRange(NSRange(location: min(caret.location, (text as NSString).length), length: 0))
        context.coordinator.highlight(view)
        if follows, atEnd { view.scrollToEndOfDocument(nil) }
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
        static let placeholder = nsColor(0x4a4f63)
        var parent: Editor
        var painted: SwiftColors.Names?  // the names the colours were worked out with
        weak var view: NSTextView?
        let popup = CompletionPopup()
        private var asking: Task<Void, Never>?
        private var shown: [Suggestion] = []  // the last answer, filtered again as the word grows
        private var took = false  // an entry was just put in: its own last letter doesn't ask again
        let typing = UndoManager()  // only of the file shown

        func undoManager(for view: NSTextView) -> UndoManager? { typing }

        init(_ parent: Editor) {
            self.parent = parent
            super.init()
            popup.accept = { [weak self] in self?.take($0) }
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            highlight(view)
            // as Xcode: a letter, a digit after one, or a dot asks; anything else closes the list
            let text = view.string as NSString
            let caret = view.selectedRange().location
            guard caret > 0, view.selectedRange().length == 0, !took else { took = false; return popup.close() }
            let last = text.substring(with: NSRange(location: caret - 1, length: 1))
            if last == "." || last.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "_" }) {
                ask(view, wait: popup.isOpen ? 0 : 0.08)
            } else {
                popup.close()
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            let selection = view.selectedRange()
            let at = selection.location
            if parent.caret != at { DispatchQueue.main.async { self.parent.caret = at } }
            if popup.isOpen, let first = shown.first, at < first.from || at > NSMaxRange(wordRange(view)) { popup.close() }
            // a click in a placeholder takes all of it, so typing replaces it
            if selection.length == 0, let token = placeholder(in: view.string, around: at), token.location != at {
                DispatchQueue.main.async { view.setSelectedRange(token) }
            }
        }

        // the keys the list takes while it is open; Tab goes to the next placeholder otherwise, Esc opens the list
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if popup.isOpen {
                switch selector {
                case #selector(NSResponder.moveUp(_:)): popup.move(-1); return true
                case #selector(NSResponder.moveDown(_:)): popup.move(1); return true
                case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): popup.choose(); return true
                case #selector(NSResponder.cancelOperation(_:)): popup.close(); return true
                default: popup.close(); return false
                }
            }
            switch selector {
            case #selector(NSResponder.insertTab(_:)):
                if (textView as? CodeTextView)?.hasLines == true { return false }  // they're indented
                guard let next = nextPlaceholder(textView.string, after: NSMaxRange(textView.selectedRange())) else { return false }
                textView.setSelectedRange(next)
                textView.scrollRangeToVisible(next)
                return true
            case #selector(NSResponder.insertBacktab(_:)):
                if (textView as? CodeTextView)?.hasLines == true { return false }
                guard let before = previousPlaceholder(textView.string, before: textView.selectedRange().location) else { return false }
                textView.setSelectedRange(before)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                ask(textView, wait: 0, always: true)
                return true
            default:
                return false
            }
        }

        // a line, or the first place some text is, scrolled to and selected, once per ask
        private var revealed = 0

        func reveal(_ view: NSTextView, _ asked: (token: Int, line: Int?, find: String?, quiet: Bool)?) {
            guard let asked, asked.token != revealed else { return }
            revealed = asked.token
            let text = view.string as NSString
            var range: NSRange?
            if let find = asked.find, !find.isEmpty {
                let found = text.range(of: find)
                if found.location != NSNotFound { range = found }
            }
            if range == nil, let line = asked.line {
                var at = 0, n = 0
                while n < line, at < text.length { at = NSMaxRange(text.lineRange(for: NSRange(location: at, length: 0))); n += 1 }
                range = text.lineRange(for: NSRange(location: min(at, text.length), length: 0))
            }
            guard let range else { return }
            DispatchQueue.main.async {
                guard !asked.quiet else { return view.scrollRangeToVisible(range) }
                view.window?.makeFirstResponder(view)
                view.setSelectedRange(range)
                view.scrollRangeToVisible(range)
                view.showFindIndicator(for: range)
            }
        }

        // behind the letters, so it isn't in the text or its undo
        private var lit: NSRange?

        func mark(_ view: NSTextView, _ range: NSRange?) {
            guard range != lit || range != nil, let layout = view.layoutManager else { return }
            let all = NSRange(location: 0, length: (view.string as NSString).length)
            layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
            lit = range
            if let range, NSMaxRange(range) <= all.length { layout.addTemporaryAttribute(.backgroundColor, value: Theme.Code.step, forCharacterRange: range) }
        }

        // the word before the caret, back to a dot or a space
        private func wordRange(_ view: NSTextView) -> NSRange {
            let text = view.string as NSString
            let caret = view.selectedRange().location
            var start = caret
            while start > 0 {
                let c = text.character(at: start - 1)
                guard let scalar = Unicode.Scalar(c), CharacterSet.alphanumerics.contains(scalar) || scalar == "_" else { break }
                start -= 1
            }
            return NSRange(location: start, length: caret - start)
        }

        // what fits at the caret: the last answer filtered at once, then the new one
        func ask(_ view: NSTextView, wait: Double, always: Bool = false) {
            self.view = view
            let word = wordRange(view)
            let typed = (view.string as NSString).substring(with: word)
            if popup.isOpen, !shown.isEmpty { show(view, shown, typed: typed) }
            asking?.cancel()
            let text = view.string, caret = view.selectedRange().location
            asking = Task { [weak self] in
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
                guard !Task.isCancelled, let self else { return }
                let items = await self.parent.complete(text, caret)
                guard !Task.isCancelled, view.string == text, view.selectedRange().location == caret else { return }
                // after a dot only members; elsewhere not for a lone digit
                if !always, typed.isEmpty, !(text as NSString).substring(to: caret).hasSuffix(".") { return }
                if !always, typed.first?.isNumber == true { return }
                self.shown = items
                self.show(view, items, typed: typed)
            }
        }

        private func show(_ view: NSTextView, _ items: [Suggestion], typed: String) {
            let from = items.first?.from ?? wordRange(view).location
            let rect = view.firstRect(forCharacterRange: NSRange(location: from, length: 0), actualRange: nil)
            popup.show(items, typed: typed, under: rect, in: view.window)
        }

        // the chosen entry in place of the word, its first placeholder selected
        private func take(_ item: Suggestion) {
            guard let view else { return }
            let caret = view.selectedRange().location
            let from = min(item.from, caret)
            let insert = item.xcodeText
            took = true
            view.insertText(insert, replacementRange: NSRange(location: from, length: caret - from))
            if let first = nextPlaceholder(view.string, after: from), first.location < from + (insert as NSString).length {
                view.setSelectedRange(first)
            }
        }

        // MARK: - placeholders, `<#name#>` as Xcode writes them

        private static let token = #/<#[^#\n]*#>/#

        private func tokens(_ text: String) -> [NSRange] {
            text.matches(of: Self.token).map { NSRange($0.range, in: text) }
        }

        private func placeholder(in text: String, around at: Int) -> NSRange? {
            tokens(text).first { $0.location < at && at < NSMaxRange($0) }
        }

        private func nextPlaceholder(_ text: String, after at: Int) -> NSRange? {
            let all = tokens(text)
            return all.first { $0.location >= at } ?? all.first
        }

        private func previousPlaceholder(_ text: String, before at: Int) -> NSRange? {
            let all = tokens(text)
            return all.last { NSMaxRange($0) <= at } ?? all.last
        }

        private static func color(_ kind: SwiftColors.Kind) -> NSColor {
            switch kind {
            case .keyword: Theme.Code.key
            case .number: Theme.Code.number
            case .string: Theme.Code.string
            case .comment: Theme.Code.comment
            case .attribute: Theme.Code.attribute
            case .directive: Theme.Code.directive
            case .declaredType: Theme.Code.declaredType
            case .declaredName: Theme.Code.declaredName
            case .project: Theme.Code.project
            case .system: Theme.Code.system
            }
        }

        // Xcode's colours, worked out in StudioCore as the browser's; the whole file each time, model files are short
        func highlight(_ view: NSTextView) {
            guard let storage = view.textStorage else { return }
            let text = storage.string
            painted = parent.names
            storage.beginEditing()
            storage.setAttributes(Self.plain, range: NSRange(location: 0, length: (text as NSString).length))
            for span in SwiftColors.spans(text, names: parent.names) {
                let range = NSRange(location: span.at, length: span.length)
                storage.addAttribute(.foregroundColor, value: Self.color(span.kind), range: range)
                if span.kind == .keyword { storage.addAttribute(.font, value: Self.bold, range: range) }
            }
            // placeholders as Xcode's tokens: the name on a rounded grey, the <# #> around it hidden
            for found in text.matches(of: Self.token) {
                let all = NSRange(found.range, in: text)
                storage.addAttributes([.backgroundColor: Self.placeholder, .foregroundColor: Theme.Code.text], range: all)
                let hidden: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.clear, .font: NSFont.systemFont(ofSize: 1)]
                storage.addAttributes(hidden, range: NSRange(location: all.location, length: 2))
                storage.addAttributes(hidden, range: NSRange(location: NSMaxRange(all) - 2, length: 2))
            }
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
        if flags == .control, event.charactersIgnoringModifiers == " ", let coordinator = delegate as? Editor.Coordinator {
            return coordinator.ask(self, wait: 0, always: true)
        }
        super.keyDown(with: event)
    }

    // more than one line is selected, at least in part
    var hasLines: Bool { (string as NSString).substring(with: selectedRange()).contains("\n") }

    override func insertTab(_ sender: Any?) { hasLines ? indent(by: 1) : insertText("    ", replacementRange: selectedRange()) }
    override func insertBacktab(_ sender: Any?) { indent(by: -1) }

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
        let changed = change(lines), new = changed.joined(separator: "\n") + (endsWithNewline ? "\n" : ""), caret = selectedRange()
        guard changed != lines, shouldChangeText(in: range, replacementString: new) else { return }
        textStorage?.replaceCharacters(in: range, with: new)
        didChangeText()
        // a caret stays at its place in the line, as in the browser
        if caret.length == 0 { return setSelectedRange(NSRange(location: max(range.location, caret.location + (new as NSString).length - range.length), length: 0)) }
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
    var hunks: [GitHunk] = []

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
        // git's marks, as the browser's: green for added lines, blue for changed, a red notch where lines were deleted
        func mark(_ number: Int, _ rect: NSRect) {
            let row = number - 1  // hunks count from 0
            for hunk in hunks {
                let y = rect.minY + view.textContainerInset.height + offset
                if hunk.count == 0, row == hunk.at {
                    NSColor.systemRed.setFill()
                    NSRect(x: ruleThickness - 4, y: y - 1, width: 4, height: 2).fill()
                } else if row >= hunk.at, row < hunk.at + hunk.count {
                    (hunk.old.isEmpty ? NSColor(srgbRed: 0.133, green: 0.773, blue: 0.369, alpha: 1) : NSColor(srgbRed: 0.231, green: 0.510, blue: 0.965, alpha: 1)).setFill()
                    NSRect(x: ruleThickness - 3, y: y, width: 3, height: rect.height).fill()
                }
            }
        }
        var at = characters.location
        while at < NSMaxRange(characters) && at < string.length {
            let glyph = layout.glyphIndexForCharacter(at: at)
            mark(line, layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil))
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
