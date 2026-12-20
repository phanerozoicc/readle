import SwiftUI
import ReadleModel
import ReadleDesign

/// Coordinate space of the laid-out text. It scrolls with the article, so item frames stay put while the page moves.
enum ReaderSpace {
    static let name = "readle.reader"
}

/// Places the reading page can scroll to: one per paragraph, or the single sentence of sentence mode.
enum ReaderAnchor: Hashable {
    case block(Int)
}

/// What the learner can ask of a word or sentence. The reading screen fills these in.
struct ReaderActions {
    /// Opens the word card of a token.
    let word: (Int) -> Void
    /// Opens the sentence card.
    let sentence: (Int) -> Void
    /// Opens the card of a dragged range of tokens.
    let phrase: (Range<Int>) -> Void
    /// Shows the word side of the explanation panel for whatever is selected.
    let lookup: () -> Void
    /// Reads a sentence aloud.
    let listen: (Int) -> Void
    /// Reads a piece of text aloud.
    let speak: (String) -> Void
    /// Copies text to the clipboard.
    let copy: (String) -> Void
    /// Scrolls a sentence into view.
    let reveal: (Int) -> Void
}

/// Which words and sentences the article text marks right now.
struct ReaderHighlights: Equatable {
    enum Band {
        /// The sentence open on the sentence side of the explanation panel.
        case active
        /// The sentence being read aloud while the article plays.
        case playing
        /// The sentence under the pointer, in a spot that opens that sentence when clicked.
        case hover
    }

    var selectedTokens: Range<Int>?
    /// Tokens under a drag that has not ended yet.
    var tentativeTokens: Range<Int>?
    var activeSentence: Int?
    var playingSentence: Int?

    func band(for item: ReaderItem) -> Band? {
        if playingSentence == item.sentenceIndex { return .playing }
        if activeSentence == item.sentenceIndex { return .active }
        return nil
    }

    func isSelected(_ item: ReaderItem) -> Bool {
        item.tokenIndex.map { selectedTokens?.contains($0) ?? false } ?? false
    }

    func isTentative(_ item: ReaderItem) -> Bool {
        item.tokenIndex.map { tentativeTokens?.contains($0) ?? false } ?? false
    }
}

/// The dragged range a floating toolbar belongs to.
struct SelectionAnchor: Equatable {
    let tokens: Range<Int>
    let sentenceIndex: Int
    /// Frame of the dragged words in the reader's coordinate space.
    let rect: CGRect
    let text: String
}

enum ReaderHitTesting {
    /// The item whose frame holds the point, else the closest item on the same line. Nil between paragraphs and beside them.
    static func item(at point: CGPoint, in items: [ReaderItem], frames: [Int: CGRect]) -> ReaderItem? {
        var best: (item: ReaderItem, distance: CGFloat)?
        for item in items {
            guard let frame = frames[item.id], point.y >= frame.minY, point.y <= frame.maxY else { continue }
            let distance = point.x < frame.minX ? frame.minX - point.x : max(0, point.x - frame.maxX)
            if let current = best, current.distance <= distance { continue }
            best = (item, distance)
        }
        return best?.item
    }
}

/// The laid-out article text: one block per paragraph, or one sentence in sentence mode.
struct ArticleBody: View {
    enum Mode {
        case article
        case sentence
    }

    private enum Key {
        case left, right, up, down, space, confirm, escape
    }

    let model: ReadleAppModel
    let document: ReaderDocument
    /// Item ranges laid out one under the other.
    let blocks: [Range<Int>]
    let mode: Mode
    let size: ReadingSize
    let actions: ReaderActions

    @State private var frames: [Int: CGRect] = [:]
    @State private var tentativeRange: Range<Int>?
    @State private var toolbar: SelectionAnchor?
    @State private var toolbarSize: CGSize = .zero
    @State private var bodyWidth: CGFloat = 0
    @FocusState private var isFocused: Bool

    private static let dragThreshold: CGFloat = 4

    init(model: ReadleAppModel, document: ReaderDocument, blocks: [Range<Int>], mode: Mode, size: ReadingSize = .standard, actions: ReaderActions) {
        self.model = model
        self.document = document
        self.blocks = blocks
        self.mode = mode
        self.size = size
        self.actions = actions
    }

    private var lineHeight: CGFloat {
        CGFloat(size.rawValue) * 1.85
    }

    private var highlights: ReaderHighlights {
        let selection = model.selection
        let listening = model.listening
        return ReaderHighlights(
            selectedTokens: model.inspectorTab == .word ? selection?.tokenRange : nil,
            tentativeTokens: tentativeRange,
            activeSentence: model.inspectorTab == .sentence ? selection?.sentenceIndex : nil,
            playingSentence: listening.scope == .article && listening.phase != .idle ? listening.sentenceIndex : nil
        )
    }

    var body: some View {
        text
            .coordinateSpace(.named(ReaderSpace.name))
            .overlay(alignment: .topLeading) { selectionToolbar }
            .simultaneousGesture(dragGesture)
            .focusable()
            .focused($isFocused)
            .onKeyPress(.leftArrow) { handle(.left) }
            .onKeyPress(.rightArrow) { handle(.right) }
            .onKeyPress(.upArrow) { handle(.up) }
            .onKeyPress(.downArrow) { handle(.down) }
            .onKeyPress(.space) { handle(.space) }
            .onKeyPress(.return) { handle(.confirm) }
            .onKeyPress(.escape) { handle(.escape) }
            .onKeyPress(characters: CharacterSet(charactersIn: "rR"), phases: [.down]) { press in
                press.modifiers.isEmpty ? reviewSelectedWord() : .ignored
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { bodyWidth = $0 }
            .onChange(of: model.selection) { _, selection in
                keepToolbar(for: selection)
            }
            .onChange(of: model.prepared) { _, _ in
                frames.removeAll()
                toolbar = nil
            }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: ReaderLayout.paragraphSpacing) {
            ForEach(blocks.indices, id: \.self) { index in
                ReaderBlock(
                    items: document.items(in: blocks[index]),
                    font: size.font,
                    lineHeight: lineHeight,
                    highlights: highlights,
                    actions: actions,
                    frames: $frames
                )
                .id(ReaderAnchor.block(index))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(blocks.flatMap { document.items(in: $0) }.map(\.text).joined())
        .accessibilityHint(hint)
        .accessibilityAction(named: Text("下一个词")) { moveWord(1) }
        .accessibilityAction(named: Text("上一个词")) { moveWord(-1) }
        .accessibilityAction(named: Text("朗读选中的内容")) { speakSelection() }
        .accessibilityAction(named: Text("拆解所在句")) { breakDownSelection() }
    }

    private var hint: String {
        switch mode {
        case .article: "按左右方向键逐词移动，上下方向键逐句移动，空格发音，回车拆句。"
        case .sentence: "按左右方向键换句，空格读这一句，回车拆句。"
        }
    }

    // MARK: - Pointer

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(ReaderSpace.name))
            .onChanged { value in
                guard moved(value) else { return }
                tentativeRange = Self.tokenRange(from: value.startLocation, to: value.location, document: document, frames: frames)
            }
            .onEnded { value in
                let range = Self.tokenRange(from: value.startLocation, to: value.location, document: document, frames: frames)
                tentativeRange = nil
                isFocused = true
                if moved(value), let range, range.count >= 2 {
                    openToolbar(for: range)
                    actions.phrase(range)
                } else if let item = ReaderHitTesting.item(at: value.startLocation, in: document.items, frames: frames) {
                    tap(item)
                }
            }
    }

    private func moved(_ value: DragGesture.Value) -> Bool {
        hypot(value.translation.width, value.translation.height) > Self.dragThreshold
    }

    /// A click on a word opens its card. A click on punctuation or on the spacing inside a sentence opens the sentence.
    private func tap(_ item: ReaderItem) {
        toolbar = nil
        if let token = item.tokenIndex, item.isWord {
            actions.word(token)
        } else {
            actions.sentence(item.sentenceIndex)
        }
    }

    private func openToolbar(for range: Range<Int>) {
        var rect: CGRect?
        var sentenceIndex = 0
        for item in document.items where item.isWord && range.contains(item.tokenIndex ?? -1) {
            sentenceIndex = item.sentenceIndex
            guard let frame = frames[item.id] else { continue }
            rect = rect.map { $0.union(frame) } ?? frame
        }
        guard let rect else { return }
        toolbar = SelectionAnchor(tokens: range, sentenceIndex: sentenceIndex, rect: rect, text: document.text(ofTokens: range))
    }

    private func keepToolbar(for selection: ReaderSelection?) {
        guard let toolbar, let shown = selection?.tokenRange,
              shown.lowerBound <= toolbar.tokens.lowerBound, shown.upperBound >= toolbar.tokens.upperBound else {
            self.toolbar = nil
            return
        }
    }

    @ViewBuilder
    private var selectionToolbar: some View {
        if let anchor = toolbar, let shown = model.selection?.tokenRange,
           shown.lowerBound <= anchor.tokens.lowerBound, shown.upperBound >= anchor.tokens.upperBound {
            let x = min(max(anchor.rect.midX - toolbarSize.width / 2, 8), max(bodyWidth - toolbarSize.width - 8, 8))
            let above = anchor.rect.minY - toolbarSize.height - 8
            SelectionToolbar(
                onLookup: actions.lookup,
                onSentence: { actions.sentence(anchor.sentenceIndex) },
                onListen: { actions.speak(anchor.text) },
                onCopy: { actions.copy(anchor.text) }
            )
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { toolbarSize = $0 }
            .offset(x: x, y: above >= 0 ? above : anchor.rect.maxY + 8)
            .transition(.opacity)
        }
    }

    // MARK: - Keyboard

    private func handle(_ key: Key) -> KeyPress.Result {
        switch mode {
        case .article: handleArticleKey(key)
        case .sentence: handleSentenceKey(key)
        }
    }

    private func handleSentenceKey(_ key: Key) -> KeyPress.Result {
        switch key {
        case .left: Task { await model.previousSentence() }
        case .right: Task { await model.nextSentence() }
        case .space: model.playSentence(model.currentSentenceIndex)
        case .confirm: actions.sentence(model.currentSentenceIndex)
        case .escape: model.exitSentenceMode()
        case .up, .down: return .ignored
        }
        return .handled
    }

    private func handleArticleKey(_ key: Key) -> KeyPress.Result {
        let selection = model.selection
        let tokens = selection?.tokenRange
        switch key {
        case .right:
            guard let next = tokens.map({ document.wordToken(after: $0.upperBound - 1) }) ?? document.wordTokens.first else { return .ignored }
            move(toWord: next)
        case .left:
            guard let previous = tokens.flatMap({ document.wordToken(before: $0.lowerBound) }) else { return .ignored }
            move(toWord: previous)
        case .down:
            let current = selection?.sentenceIndex ?? model.currentSentenceIndex
            guard current + 1 < document.sentenceCount else { return .ignored }
            move(toSentence: current + 1)
        case .up:
            let current = selection?.sentenceIndex ?? model.currentSentenceIndex
            guard current > 0 else { return .ignored }
            move(toSentence: current - 1)
        case .space:
            guard speakSelection() else { return .ignored }
        case .confirm:
            guard breakDownSelection() else { return .ignored }
        case .escape:
            model.clearSelection()
            toolbar = nil
        }
        return .handled
    }

    private func move(toWord token: Int) {
        actions.word(token)
        if let sentence = document.sentence(ofToken: token) {
            actions.reveal(sentence)
        }
    }

    private func move(toSentence index: Int) {
        actions.sentence(index)
        actions.reveal(index)
    }

    /// Moves the word cursor by one word in reading order.
    private func moveWord(_ step: Int) {
        let tokens = model.selection?.tokenRange
        let next = step > 0 ? tokens.map({ document.wordToken(after: $0.upperBound - 1) }) ?? document.wordTokens.first
            : tokens.flatMap { document.wordToken(before: $0.lowerBound) }
        guard let next else { return }
        move(toWord: next)
    }

    /// Reads the selected sentence or words aloud. False when nothing is selected.
    @discardableResult
    private func speakSelection() -> Bool {
        if case .sentence(let index)? = model.selection {
            actions.listen(index)
            return true
        }
        guard let tokens = model.selection?.tokenRange else { return false }
        actions.speak(document.text(ofTokens: tokens))
        return true
    }

    /// Opens the breakdown of the sentence holding the cursor. False when the article has no words.
    @discardableResult
    private func breakDownSelection() -> Bool {
        guard let token = model.selection?.tokenRange?.lowerBound ?? document.wordTokens.first,
              let sentence = document.sentence(ofToken: token) else { return false }
        move(toSentence: sentence)
        return true
    }

    private func reviewSelectedWord() -> KeyPress.Result {
        guard model.inspectorTab == .word, model.wordPanel != nil else { return .ignored }
        Task { await model.addToReview() }
        return .handled
    }

    private static func tokenRange(from start: CGPoint, to end: CGPoint, document: ReaderDocument, frames: [Int: CGRect]) -> Range<Int>? {
        guard let first = ReaderHitTesting.item(at: start, in: document.items, frames: frames),
              let last = ReaderHitTesting.item(at: end, in: document.items, frames: frames) else { return nil }
        return document.wordTokenRange(from: first, to: last)
    }
}

/// One block of items laid out as running text, with the hover, selection, and playback marks drawn on it.
private struct ReaderBlock: View {
    let items: [ReaderItem]
    let font: Font
    let lineHeight: CGFloat
    let highlights: ReaderHighlights
    let actions: ReaderActions
    @Binding var frames: [Int: CGRect]
    @State private var hoveredID: Int?

    /// The sentence whose punctuation or spacing is under the pointer, which a click would open.
    private var hoveredSentence: Int? {
        guard let item = items.first(where: { $0.id == hoveredID }), !item.isWord else { return nil }
        return item.sentenceIndex
    }

    var body: some View {
        TokenFlow(lineHeight: lineHeight, items: items) {
            ForEach(items) { item in
                ReaderItemView(
                    item: item,
                    font: font,
                    isSelected: highlights.isSelected(item),
                    isTentative: highlights.isTentative(item),
                    band: highlights.band(for: item) ?? (hoveredSentence == item.sentenceIndex ? .hover : nil),
                    isHovered: hoveredID == item.id,
                    actions: actions,
                    reportFrame: { frames[item.id] = $0 },
                    onHover: { hovering in hoveredID = hovering ? item.id : (hoveredID == item.id ? nil : hoveredID) }
                )
            }
        }
    }
}

private struct ReaderItemView: View {
    let item: ReaderItem
    let font: Font
    let isSelected: Bool
    let isTentative: Bool
    let band: ReaderHighlights.Band?
    let isHovered: Bool
    let actions: ReaderActions
    let reportFrame: (CGRect) -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        Text(item.text)
            .font(font)
            .foregroundStyle(ReadleTheme.ink)
            .lineLimit(1)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 2).fill(wordBackground))
            .overlay(alignment: .bottom) {
                if item.mark == .newWord, !isSelected {
                    Rectangle().fill(ReadleTheme.accent).frame(height: 1).padding(.horizontal, 1)
                }
            }
            .frame(maxHeight: .infinity)
            .background(bandBackground)
            .contentShape(Rectangle())
            .onHover(perform: onHover)
            .contextMenu { menu }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(ReaderSpace.name)) }, action: reportFrame)
            .accessibilityHidden(true)
    }

    private var wordBackground: Color {
        if isSelected { return ReadleTheme.selection }
        if isTentative { return ReadleTheme.selection.opacity(0.6) }
        if isHovered { return ReadleTheme.selection.opacity(0.5) }
        if item.mark == .learning { return ReadleTheme.highlight }
        return .clear
    }

    private var bandBackground: Color {
        switch band {
        case .active: ReadleTheme.activeSentence
        case .playing: ReadleTheme.playingSentence
        case .hover: ReadleTheme.ink.opacity(0.05)
        case nil: .clear
        }
    }

    @ViewBuilder
    private var menu: some View {
        if let token = item.tokenIndex, item.isWord {
            Button("查词") { actions.word(token) }
            Button("听") { actions.speak(item.text) }
        } else {
            Button("听这句") { actions.listen(item.sentenceIndex) }
        }
        Button("看整句") { actions.sentence(item.sentenceIndex) }
        Button("复制") { actions.copy(item.text) }
    }
}

/// The small glass toolbar above a dragged range.
struct SelectionToolbar: View {
    let onLookup: () -> Void
    let onSentence: () -> Void
    let onListen: () -> Void
    let onCopy: () -> Void

    var body: some View {
        HStack(spacing: 1) {
            tool("查词", action: onLookup)
            tool("看整句", action: onSentence)
            tool("听", action: onListen)
            tool("复制", action: onCopy)
        }
        .padding(5)
        .readleGlass()
    }

    private func tool(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .lineLimit(1)
                .foregroundStyle(ReadleTheme.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Capsule())
        }
        .buttonStyle(ReadlePressStyle(shape: AnyShape(Capsule())))
    }
}

enum ReaderLayout {
    static let columnWidth: CGFloat = 722
    static let columnPadding: CGFloat = 60
    static let paragraphSpacing: CGFloat = 22
    static let inspectorWidth: CGFloat = 320
}
