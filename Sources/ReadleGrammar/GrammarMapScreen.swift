import ReadleDesign
import ReadleModel
import SwiftUI

/// The grammar map: six layers of knowledge points that light up only through reading, each with a two-minute micro-lesson.
public struct GrammarMapScreen: View {
    private let model: ReadleAppModel
    @State private var selectedID: String?

    public init(model: ReadleAppModel) {
        self.init(model: model, selectedID: nil)
    }

    init(model: ReadleAppModel, selectedID: String?) {
        self.model = model
        _selectedID = State(initialValue: selectedID)
    }

    public var body: some View {
        @Bindable var model = model
        ZStack {
            ReadleTheme.paper.ignoresSafeArea()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    map
                        .frame(width: 304)
                    Rectangle()
                        .fill(ReadleTheme.separator)
                        .frame(width: 1)
                    lessonPane(showsBack: false)
                        .padding(ReadleSpacing.l)
                }
                .frame(minWidth: 620)
                Group {
                    if selectedID == nil {
                        map
                            .padding(.horizontal, ReadleSpacing.xl)
                    } else {
                        lessonPane(showsBack: true)
                            .padding(ReadleSpacing.l)
                    }
                }
            }
        }
        .readleToast($model.toast)
        .task { await model.refreshProgress() }
    }

    private var map: some View {
        let progress = model.grammarProgress
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("语法地图")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(ReadleTheme.ink)
                BodyText("从读过的句子出发，不用先记住一堆术语。")
                    .padding(.top, 8)
                Text(verbatim: "已点亮 \(progress.litCount) / \(GrammarMap.nodes.count) 个知识点")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(progress.litCount > 0 ? ReadleTheme.accent : ReadleTheme.muted)
                    .padding(.top, 10)
                ForEach(GrammarLayer.allCases) { layer in
                    GrammarLayerSection(
                        layer: layer,
                        lessons: GrammarLessonCatalog.lessons(in: layer),
                        litCount: progress.litCount(in: layer),
                        state: { progress.states[$0] ?? .untouched },
                        selectedID: selectedID,
                        onSelect: { selectedID = $0 }
                    )
                    .padding(.top, 22)
                }
            }
            .padding(17)
            .frame(maxWidth: 560)
            .padding(.vertical, ReadleSpacing.xl)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    private var selectedLesson: GrammarLesson? {
        GrammarLessonCatalog.all.first { $0.id == selectedID }
    }

    @ViewBuilder private func lessonPane(showsBack: Bool) -> some View {
        if let lesson = selectedLesson {
            GrammarLessonView(
                model: model,
                lesson: lesson,
                state: model.grammarProgress.state(of: lesson.node),
                onBack: showsBack ? { selectedID = nil } : nil,
                onClose: showsBack ? nil : { selectedID = nil }
            )
            .id(lesson.id)
        } else {
            GrammarMapLegend()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct GrammarLayerSection: View {
    let layer: GrammarLayer
    let lessons: [GrammarLesson]
    let litCount: Int
    let state: (String) -> GrammarProgressState
    let selectedID: String?
    let onSelect: (String) -> Void

    private static let columns = [GridItem(.adaptive(minimum: 126), spacing: 8, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(layer.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ReadleTheme.ink)
                Spacer()
                Text(verbatim: "\(litCount) / \(lessons.count)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(litCount > 0 ? ReadleTheme.accent : ReadleTheme.muted)
            }
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 8) {
                ForEach(lessons) { lesson in
                    GrammarNodeChip(
                        lesson: lesson,
                        state: state(lesson.id),
                        isSelected: lesson.id == selectedID,
                        action: { onSelect(lesson.id) }
                    )
                }
            }
        }
    }
}

/// One knowledge point on the map, showing how far the learner has got with it.
private struct GrammarNodeChip: View {
    let lesson: GrammarLesson
    let state: GrammarProgressState
    let isSelected: Bool
    let action: () -> Void

    private var tint: Color {
        switch state {
        case .untouched: ReadleTheme.muted
        case .seen, .brokenDown: ReadleTheme.accent
        case .practiced: ReadleTheme.success
        }
    }

    private var fill: Color {
        if isSelected { return ReadleTheme.accentSoft }
        switch state {
        case .untouched, .seen: return ReadleTheme.surface
        case .brokenDown: return ReadleTheme.accentSoft
        case .practiced: return ReadleTheme.success.opacity(0.14)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ReadleRadius.small, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                Text(lesson.node.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(ReadleTheme.ink)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle()
                        .fill(tint)
                        .frame(width: 5, height: 5)
                    Text(state.name)
                        .font(.subheadline)
                        .foregroundStyle(tint)
                        .lineLimit(1)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(isSelected ? ReadleTheme.accent : ReadleTheme.separator, lineWidth: isSelected ? 1.5 : 1))
        }
        .buttonStyle(ReadlePressStyle(shape: AnyShape(shape), feedback: .fill(tint: ReadleTheme.accent, hover: 0.07, pressed: 0.14)))
        .accessibilityLabel(Text(verbatim: "\(lesson.node.name)，\(state.name)"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The lesson pane before anything is selected: how to use the map and what the four states mean.
private struct GrammarMapLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            EmptyState(systemImage: "map", message: "点一个知识点，看两分钟的微讲解。")
                .padding(.bottom, 20)
            CardSection("四种状态") {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(GrammarProgressState.allCases) { state in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(state == .untouched ? ReadleTheme.separator : (state == .practiced ? ReadleTheme.success : ReadleTheme.accent))
                                .frame(width: 7, height: 7)
                            Text(state.name)
                                .font(.callout.weight(.medium))
                                .foregroundStyle(ReadleTheme.ink)
                            Text(verbatim: Self.meaning(state))
                                .font(.callout)
                                .foregroundStyle(ReadleTheme.secondary)
                        }
                    }
                }
            }
            .padding(.bottom, 6)
            BodyText("状态只靠真实阅读点亮。")
        }
        .padding(17)
        .frame(maxWidth: 360)
        .readlePanel()
    }

    private static func meaning(_ state: GrammarProgressState) -> String {
        switch state {
        case .untouched: "还没有遇到过"
        case .seen: "读过的文章里出现过"
        case .brokenDown: "你拆解过含它的句子"
        case .practiced: "做对了它的小练习"
        }
    }
}

private struct GrammarLessonView: View {
    let model: ReadleAppModel
    let lesson: GrammarLesson
    let state: GrammarProgressState
    let onBack: (() -> Void)?
    let onClose: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Sentences from the learner's own articles that light this node.
    @State private var ownExamples: [GrammarExample] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                CardSection("是什么") {
                    BodyText(lesson.definition)
                }
                .padding(.top, 20)
                CardSection("看例句") {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(examples) { example in
                            exampleRow(example)
                        }
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: ownExamples)
                }
                .padding(.top, 20)
                CardSection("小练习", systemImage: "pencil") {
                    GrammarExerciseView(exercise: lesson.exercise) {
                        Task { await model.passGrammarExercise(lesson.node) }
                    }
                }
                .padding(.top, 20)
            }
            .padding(17)
        }
        .readlePanel()
        .task { ownExamples = await model.grammarExamples(for: lesson.node) }
    }

    /// The learner's own sentences first, then built-in ones up to three in all.
    private var examples: [LessonExampleRow] {
        let own = ownExamples.map { LessonExampleRow(sentence: $0.sentence, translation: $0.translation, articleTitle: $0.articleTitle) }
        let builtIn = lesson.examples.map { LessonExampleRow(sentence: $0.sentence, translation: $0.translation, articleTitle: nil) }
        var seen: Set<String> = []
        var rows: [LessonExampleRow] = []
        for example in own + builtIn {
            if rows.count == 3 { break }
            if seen.insert(example.sentence.lowercased()).inserted {
                rows.append(example)
            }
        }
        return rows
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let onBack {
                IconButton("chevron.left", label: "返回语法地图", action: onBack)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(lesson.node.layer.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ReadleTheme.accent)
                Text(lesson.node.name)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(ReadleTheme.ink)
            }
            Spacer(minLength: 0)
            stateBadge
            if let onClose {
                IconButton("xmark", label: "关闭讲解", action: onClose)
            }
        }
    }

    @ViewBuilder private var stateBadge: some View {
        switch state {
        case .untouched: Badge("未接触", style: .neutral)
        case .seen: Badge("在文章里见过", style: .accent)
        case .brokenDown: Badge("拆解过", systemImage: "checkmark", style: .accent)
        case .practiced: Badge("练习通过", systemImage: "checkmark", style: .success)
        }
    }

    private func exampleRow(_ example: LessonExampleRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: example.sentence)
                .font(ReadleTheme.readingFont(size: 17))
                .lineSpacing(6)
                .foregroundStyle(ReadleTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: example.translation)
                .font(.subheadline)
                .lineSpacing(5)
                .foregroundStyle(ReadleTheme.secondary)
            if let articleTitle = example.articleTitle {
                HStack(spacing: 4) {
                    Image(systemName: "book")
                        .font(.system(size: 9, weight: .semibold))
                    Text(verbatim: "来自你读过的《\(articleTitle)》")
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(ReadleTheme.accent)
            }
        }
    }
}

private struct LessonExampleRow: Identifiable {
    let sentence: String
    let translation: String
    /// The article a sentence comes from; nil for a built-in example.
    let articleTitle: String?

    var id: String { sentence }
}

/// One multiple-choice question with feedback the moment an option is chosen.
private struct GrammarExerciseView: View {
    let exercise: GrammarExercise
    let onPassed: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wrongChoices: Set<Int> = []
    @State private var isCorrect = false

    private static let letters = ["A", "B", "C"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: exercise.prompt)
                .font(.callout)
                .foregroundStyle(ReadleTheme.ink)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                ForEach(exercise.options.indices, id: \.self) { index in
                    option(index)
                }
            }
            feedback
        }
    }

    private func choose(_ index: Int) {
        guard !isCorrect, !wrongChoices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
            if index == exercise.correctIndex {
                isCorrect = true
            } else {
                wrongChoices.insert(index)
            }
        }
        if index == exercise.correctIndex {
            onPassed()
        }
    }

    private func option(_ index: Int) -> some View {
        let isRight = isCorrect && index == exercise.correctIndex
        let isWrong = wrongChoices.contains(index)
        let shape = RoundedRectangle(cornerRadius: ReadleRadius.small, style: .continuous)
        return Button {
            choose(index)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Group {
                    if isRight {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                    } else if isWrong {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    } else {
                        Text(verbatim: Self.letters[index]).font(.system(size: 11, weight: .semibold))
                    }
                }
                .foregroundStyle(isRight ? Color.white : ReadleTheme.secondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(isRight ? ReadleTheme.success : ReadleTheme.ink.opacity(0.08)))
                Text(verbatim: exercise.options[index])
                    .font(.callout)
                    .foregroundStyle(isWrong ? ReadleTheme.muted : ReadleTheme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(isRight ? ReadleTheme.success.opacity(0.14) : ReadleTheme.surface))
            .overlay(shape.strokeBorder(isRight ? ReadleTheme.success : ReadleTheme.separator, lineWidth: 1))
        }
        .buttonStyle(ReadlePressStyle(shape: AnyShape(shape), feedback: .fill(tint: ReadleTheme.accent, hover: 0.06, pressed: 0.12)))
        .allowsHitTesting(!isCorrect && !isWrong)
        .accessibilityLabel(Text(verbatim: "选项 \(Self.letters[index])：\(exercise.options[index])"))
        .accessibilityAddTraits(isRight ? [.isSelected] : [])
    }

    @ViewBuilder private var feedback: some View {
        if isCorrect {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(ReadleTheme.success)
                        .accessibilityHidden(true)
                    Text("答对了")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(ReadleTheme.success)
                }
                BodyText(exercise.explanation)
            }
            .transition(.opacity)
        } else if !wrongChoices.isEmpty {
            Text("还不太对，再选一次。")
                .font(.callout)
                .foregroundStyle(ReadleTheme.secondary)
                .transition(.opacity)
        }
    }
}
