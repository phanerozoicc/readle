import AppKit
import SwiftUI
import ReadleModel
import ReadleDesign

/// The three ways the reading page can show the article.
enum ReadingVariant: Hashable {
    case fitted
    case harder
    case source

    var title: String {
        switch self {
        case .fitted: "适合我"
        case .harder: "难一点"
        case .source: "原文来源"
        }
    }
}

extension ReaderLevel {
    /// The learning-path stage whose readers this level is written for.
    var stage: LearningStage {
        LearningPathCatalog.stages[stageID.rawValue - 1]
    }

    private var stageID: LearningStageID {
        switch self {
        case .skeleton: .skeleton
        case .dailyLife: .dailyLife
        case .story: .story
        case .independent: .independent
        case .authentic: .authentic
        }
    }
}

/// The reading page: the article in calm serif type, the explanation panel beside it, the player under it.
///
/// The panel opens when the learner selects a word or sentence and closes with its close button or Escape.
@MainActor
public struct ReadingScreen: View {
    private let model: ReadleAppModel
    private let onDictation: () -> Void
    private let onShadowing: (String) -> Void
    @State private var showsSource = false
    @State private var document: ReaderDocument
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: ReadleAppModel, onDictation: @escaping () -> Void, onShadowing: @escaping (String) -> Void) {
        self.model = model
        self.onDictation = onDictation
        self.onShadowing = onShadowing
        _document = State(initialValue: model.prepared.map { ReaderDocument($0) } ?? .empty)
    }

    public var body: some View {
        ZStack {
            columns
            if let summary = model.readingSummary {
                summaryCurtain(summary)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.readingSummary != nil)
        .sheet(isPresented: rewriteBinding) {
            RewriteDialog(model: model, onFinished: {
                Task { await model.showVariant(.rewritten) }
            })
        }
        .onChange(of: model.currentArticle?.id) { _, _ in
            showsSource = false
        }
        .onChange(of: model.prepared) { _, prepared in
            document = prepared.map { ReaderDocument($0) } ?? .empty
        }
    }

    // MARK: - Layout

    private var columns: some View {
        VStack(spacing: 0) {
            topBar
            HStack(alignment: .top, spacing: ReadleSpacing.m) {
                readingPage
                if model.selection != nil {
                    InspectorPanel(model: model, onShadowing: onShadowing)
                        .frame(width: ReaderLayout.inspectorWidth)
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(.trailing, ReadleSpacing.m)
            .padding(.bottom, ReadleSpacing.m)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.selection != nil)
        }
    }

    private var topBar: some View {
        HStack(spacing: ReadleSpacing.m) {
            Text(modeLabel)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ReadleTheme.secondary)
            Spacer(minLength: ReadleSpacing.m)
            if model.prepared != nil {
                GlassEffectContainer(spacing: ReadleSpacing.m) {
                    HStack(spacing: ReadleSpacing.s) {
                        PillSegmentedControl(variants, selection: variantBinding, label: \.title)
                        IconButton(
                            "list.bullet",
                            label: model.isSentenceMode ? "退出句子模式" : "进入句子模式",
                            isActive: model.isSentenceMode,
                            action: toggleSentenceMode
                        )
                        IconButton(
                            "sidebar.trailing",
                            label: model.selection == nil ? "显示讲解" : "隐藏讲解",
                            isActive: model.selection != nil,
                            action: toggleInspector
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
    }

    private var modeLabel: String {
        let source = model.currentArticle?.source.name ?? ""
        if showsSource {
            return "原文来源 · \(source)"
        }
        return "\(model.isSentenceMode ? "句子模式" : "阅读模式") · \(source)"
    }

    private var readingPage: some View {
        ZStack(alignment: .bottom) {
            ScrollViewReader { proxy in
                ScrollView {
            if let article = model.currentArticle, let prepared = model.prepared {
                readerContent(article, prepared) { sentence in
                    guard document.paragraphOfSentence.indices.contains(sentence) else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        proxy.scrollTo(ReaderAnchor.block(document.paragraphOfSentence[sentence]), anchor: .center)
                    }
                }
            } else {
                openingState
                    .padding(60)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
                }
            }
            if !showsSource, model.prepared != nil {
                PlayerPill(
                    isPlaying: model.listening.isPlaying,
                    voiceLabel: "\(model.settings.voiceLocale.name)朗读",
                    detail: playbackDetail,
                    rateLabel: rateLabel,
                    onTogglePlay: togglePlayback,
                    onChangeRate: cycleRate,
                    actions: [
                        ReadleAction("跟读", systemImage: "headphones") { onShadowing(currentSentence) },
                        ReadleAction("听写", systemImage: "pencil", action: onDictation),
                    ]
                )
                .padding(.bottom, 18)
            }
        }
    }

    @ViewBuilder
    private var openingState: some View {
        if model.isLoadingArticle {
            ProgressView("正在打开文章…")
        } else if model.recommendedArticle == nil {
            EmptyState(systemImage: "book", message: "资料库里还没有可以读的文章。\n先导入一篇，或等今天的文章送到。")
        } else {
            EmptyState(systemImage: "book", message: "还没有打开文章。", actionTitle: "打开今天的文章") {
                Task { await model.openRecommendedArticle() }
            }
        }
    }

    private func readerContent(_ article: Article, _ prepared: PreparedText, reveal: @escaping (Int) -> Void) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            header(article, prepared)
            if showsSource {
                SourcePanel(article: article, needsRewrite: needsRewrite) { model.requestRewrite() }
                    .padding(.top, 23)
            } else if model.isSentenceMode, document.sentenceItems.indices.contains(model.currentSentenceIndex) {
                SentenceStage(model: model, document: document, actions: actions(reveal))
                    .padding(.top, 23)
            } else {
                ArticleBody(
                    model: model,
                    document: document,
                    blocks: document.paragraphs.map(\.itemRange),
                    mode: .article,
                    actions: actions(reveal)
                )
                .padding(.top, 23)
                endOfArticle(article)
            }
        }
        .padding(.horizontal, ReaderLayout.columnPadding)
        .padding(.top, 44)
        .padding(.bottom, 110)
        .frame(maxWidth: ReaderLayout.columnWidth)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Header

    private func header(_ article: Article, _ prepared: PreparedText) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(article.title)
                .font(ReadleTheme.readingFont(size: 30).weight(.semibold))
                .tracking(-0.75)
                .lineSpacing(7)
                .foregroundStyle(ReadleTheme.ink)
                .padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            if let subtitle = article.subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(6)
                    .padding(.bottom, 15)
            }
            HStack(spacing: 9) {
                if let level = model.learningPath?.level {
                    Badge(level.stage.name, systemImage: "leaf", style: .plain)
                    dot
                }
                Text("\(prepared.difficulty.wordCount) 词")
                dot
                Text(sourceName(article))
                if let date = article.publishedAt {
                    dot
                    Text(date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN"))))
                }
                if model.variant == .rewritten, !showsSource {
                    Spacer(minLength: 0)
                    Badge("改写版", style: .accent)
                }
            }
            .font(.subheadline)
            .foregroundStyle(ReadleTheme.muted)
            .padding(.bottom, 18)
            .overlay(alignment: .bottom) {
                Rectangle().fill(ReadleTheme.separator).frame(height: 1)
            }
            if needsRewrite, !showsSource {
                rewriteOffer.padding(.top, 16)
            }
            if !showsSource {
                readingHint.padding(.top, 14)
            }
        }
    }

    private var dot: some View {
        Circle().fill(ReadleTheme.muted).frame(width: 2, height: 2).accessibilityHidden(true)
    }

    private var rewriteOffer: some View {
        HStack(spacing: 10) {
            Text(model.prepared?.difficulty.band == .tooHard
                ? "这篇文章生词偏多，直接读会比较吃力。"
                : "这篇文章对你来说有点难，可以改写后再读。")
                .font(.subheadline)
                .foregroundStyle(ReadleTheme.secondary)
                .lineSpacing(4)
            Spacer(minLength: 0)
            TextLinkButton("改写成适合我的版本", systemImage: "wand.and.stars") { model.requestRewrite() }
        }
    }

    private var readingHint: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "lightbulb")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ReadleTheme.muted)
            Text("点单词看词卡，点标点或句子的空隙看整句，拖选几个词可以查词组、听、复制。")
                .lineSpacing(4)
        }
        .font(.caption)
        .foregroundStyle(ReadleTheme.muted)
    }

    private func endOfArticle(_ article: Article) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("本篇学习记录")
                    .font(.body.weight(.medium))
                    .foregroundStyle(ReadleTheme.ink)
                Text(article.readAt == nil ? "读完点这里，看看这篇文章新学了什么。" : "已经读完，可以再看一次小结。")
                    .font(.subheadline)
                    .foregroundStyle(ReadleTheme.muted)
            }
            Spacer(minLength: 0)
            TextLinkButton(article.readAt == nil ? "完成阅读" : "再看小结", systemImage: "checkmark") {
                Task { await model.finishReading() }
            }
        }
        .padding(.top, 17)
        .overlay(alignment: .top) {
            Rectangle().fill(ReadleTheme.separator).frame(height: 1)
        }
        .padding(.top, 25)
    }

    private func sourceName(_ article: Article) -> String {
        article.feedTitle ?? article.author ?? article.source.name
    }

    private var needsRewrite: Bool {
        guard let article = model.currentArticle, let prepared = model.prepared else { return false }
        return article.rewrite == nil && prepared.difficulty.band != .readable
    }

    // MARK: - Summary

    private func summaryCurtain(_ summary: ReadingSummary) -> some View {
        FinishSummaryView(model: model, summary: summary)
            .frame(maxWidth: 680, maxHeight: 760)
            .background(ReadleTheme.surface, in: RoundedRectangle(cornerRadius: ReadleRadius.window, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: ReadleRadius.window, style: .continuous)
                    .strokeBorder(ReadleTheme.ink.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.2), radius: 28, y: 10)
            .padding(36)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ReadleTheme.ink.opacity(0.18))
            .transition(.opacity)
    }

    // MARK: - Controls

    private var hasRewrite: Bool {
        model.currentArticle?.rewrite != nil
    }

    private var variants: [ReadingVariant] {
        hasRewrite ? [.fitted, .harder, .source] : [.fitted, .source]
    }

    private var variantBinding: Binding<ReadingVariant> {
        Binding(
            get: {
                if showsSource { return .source }
                return model.variant == .rewritten || !hasRewrite ? .fitted : .harder
            },
            set: { choice in
                switch choice {
                case .fitted:
                    showsSource = false
                    Task { await model.showVariant(hasRewrite ? .rewritten : .original) }
                case .harder:
                    showsSource = false
                    Task { await model.showVariant(.original) }
                case .source:
                    showsSource = true
                }
            }
        )
    }

    private func toggleSentenceMode() {
        if model.isSentenceMode {
            model.exitSentenceMode()
        } else {
            let index = model.selection?.sentenceIndex ?? model.currentSentenceIndex
            Task { await model.enterSentenceMode(at: index) }
        }
    }

    /// The same toggle the shell's 讲解面板 command runs: no selection opens the current sentence, any selection closes the panel.
    private func toggleInspector() {
        if model.selection == nil {
            Task { await model.selectSentence(model.currentSentenceIndex) }
        } else {
            model.clearSelection()
        }
    }

    private func actions(_ reveal: @escaping (Int) -> Void) -> ReaderActions {
        ReaderActions(
            word: { token in
                Task { await model.selectToken(token) }
            },
            sentence: { index in
                Task { await model.selectSentence(index) }
            },
            phrase: { range in
                Task { await model.selectPhrase(range) }
            },
            lookup: {
                Task { await model.setInspectorTab(.word) }
            },
            listen: { index in model.playSentence(index) },
            speak: { text in Task { await model.speakWord(text) } },
            copy: { text in
                NSPasteboard.general.setString(text, forType: .string)
                model.toast = "已复制选中的文字。"
            },
            reveal: reveal
        )
    }

    private var rewriteBinding: Binding<Bool> {
        Binding(
            get: { model.rewrite != nil },
            set: { shown in
                if !shown {
                    model.cancelRewrite()
                }
            }
        )
    }

    // MARK: - Player

    private var rateLabel: String {
        switch model.settings.speechSpeed {
        case .slow: "0.75×"
        case .normal: "1.0×"
        case .fast: "1.25×"
        }
    }

    private var playbackDetail: String {
        let listening = model.listening
        let prefix = listening.phase == .paused ? "已暂停 · " : ""
        let count = model.prepared?.sentences.count ?? 0
        switch listening.scope {
        case .article:
            guard let index = listening.sentenceIndex else { return "系统语音 · 逐句播放" }
            return "\(prefix)第 \(index + 1) / \(count) 句"
        case .sentence(let index):
            return "\(prefix)正在读第 \(index + 1) 句"
        case .word:
            return "\(prefix)正在读这个词"
        case .dictation, .review:
            return "系统语音 · 逐句播放"
        }
    }

    private func togglePlayback() {
        switch model.listening.phase {
        case .speaking: model.pauseListening()
        case .paused: model.resumeListening()
        case .idle: model.playArticle()
        }
    }

    private func cycleRate() {
        let speeds = SpeechSpeed.allCases
        let current = speeds.firstIndex(of: model.settings.speechSpeed) ?? 0
        var settings = model.settings
        settings.speechSpeed = speeds[(current + 1) % speeds.count]
        model.updateSettings(settings)
    }

    private var currentSentence: String {
        let index = model.listening.sentenceIndex ?? model.selection?.sentenceIndex ?? model.currentSentenceIndex
        guard let sentences = model.prepared?.sentences, sentences.indices.contains(index) else { return "" }
        return sentences[index].text
    }
}

/// Where the article came from and whether what is on screen is the original or a rewrite.
private struct SourcePanel: View {
    let article: Article
    let needsRewrite: Bool
    let onRewrite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("来源与改写说明")
                .font(.title3.weight(.semibold))
                .foregroundStyle(ReadleTheme.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 6) {
                Text("来源记录").font(.subheadline.weight(.semibold)).foregroundStyle(ReadleTheme.secondary)
                if article.feedTitle == nil, article.author == nil {
                    Text(article.source.name)
                }
                if let feed = article.feedTitle {
                    Text(feed)
                }
                if let author = article.author {
                    Text(author)
                }
                if let date = article.publishedAt {
                    Text(date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN"))))
                }
                if let url = article.url {
                    Link(destination: url) {
                        HStack(spacing: 4) {
                            Text("查看原文来源")
                            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                        }
                    }
                    .accessibilityLabel("查看原文来源，\(url.host ?? "")")
                } else {
                    Text("这篇文章没有记录原文链接。")
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("改写说明").font(.subheadline.weight(.semibold)).foregroundStyle(ReadleTheme.secondary)
                if let rewrite = article.rewrite {
                    Text("「适合我」是改写版，由语言模型（\(rewrite.modelTag)）把原文改写到\(rewrite.targetLevel.stage.name)能读的难度。只降低难度，不改事实，人名、数字和因果都保留。")
                } else {
                    Text("这篇文章还没有改写版，你读到的就是原文。")
                }
                if needsRewrite {
                    TextLinkButton("改写成适合我的版本", systemImage: "wand.and.stars", action: onRewrite)
                }
            }
        }
        .font(.callout)
        .foregroundStyle(ReadleTheme.secondary)
        .lineSpacing(6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Sentence mode: one sentence at a time, large, with its translation, breakdown, and playback under it.
private struct SentenceStage: View {
    let model: ReadleAppModel
    let document: ReaderDocument
    let actions: ReaderActions
    @State private var isTranslationShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: ReadleAppModel, document: ReaderDocument, actions: ReaderActions) {
        self.model = model
        self.document = document
        self.actions = actions
        _isTranslationShown = State(initialValue: model.settings.showTranslation)
    }

    private var index: Int { model.currentSentenceIndex }

    var body: some View {
        let size = ReadingSize(rawValue: ReadingSize.standard.rawValue + 4) ?? .standard
        VStack(alignment: .leading, spacing: 0) {
            Text("一句一句读    \(String(format: "%02d", index + 1)) / \(String(format: "%02d", document.sentenceCount))")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(ReadleTheme.muted)
                .padding(.bottom, 22)
                .accessibilityLabel("第 \(index + 1) 句，共 \(document.sentenceCount) 句")
            ArticleBody(
                model: model,
                document: document,
                blocks: [document.sentenceItems[index]],
                mode: .sentence,
                size: size,
                actions: actions
            )
            HStack(spacing: 15) {
                TextLinkButton(translation != nil && isTranslationShown ? "收起翻译" : "看翻译", action: toggleTranslation)
                TextLinkButton("拆开看", systemImage: "arrow.right") { actions.sentence(index) }
                TextLinkButton("听这句", systemImage: "speaker.wave.2") { actions.listen(index) }
            }
            .padding(.top, 14)
            translationView
                .padding(.top, 14)
            navigation
                .padding(.top, 25)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: isTranslationShown)
        .onChange(of: model.currentSentenceIndex) { _, _ in
            isTranslationShown = model.settings.showTranslation
        }
    }

    private var navigation: some View {
        HStack {
            SecondaryPillButton("上一句", systemImage: "chevron.left") {
                Task { await model.previousSentence() }
            }
            .disabled(index == 0)
            Spacer()
            SecondaryPillButton("下一句", systemImage: "chevron.right") {
                Task { await model.nextSentence() }
            }
            .disabled(index >= document.sentenceCount - 1)
        }
        .padding(.top, 15)
        .overlay(alignment: .top) {
            Rectangle().fill(ReadleTheme.separator).frame(height: 1)
        }
    }

    private func toggleTranslation() {
        if translation != nil {
            isTranslationShown.toggle()
        } else {
            isTranslationShown = true
            Task { await model.selectSentence(index) }
        }
    }

    private var translation: String? {
        guard let panel = model.sentencePanel, panel.sentenceIndex == index else { return nil }
        return panel.breakdown?.translation
    }

    @ViewBuilder
    private var translationView: some View {
        if isTranslationShown {
            VStack(alignment: .leading, spacing: 10) {
                if let translation {
                    Text(translation)
                        .font(ReadleTheme.readingFont(size: 18))
                        .foregroundStyle(ReadleTheme.secondary)
                        .lineSpacing(8)
                } else if let panel = model.sentencePanel, panel.sentenceIndex == index {
                    switch panel.status {
                    case .failed(let message):
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(ReadleTheme.secondary)
                        TextLinkButton("重试", systemImage: "arrow.clockwise") {
                            Task { await model.retryBreakdown() }
                        }
                    case .unavailable:
                        Text("现在没有可用的语言模型，暂时拿不到这句话的翻译。")
                            .font(.callout)
                            .foregroundStyle(ReadleTheme.secondary)
                    case .loading, .ready, .translationOnly:
                        ProgressView("正在翻译这句话…")
                    }
                } else {
                    ProgressView("正在翻译这句话…")
                }
            }
        }
    }
}
