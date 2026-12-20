import ReadleDesign
import ReadleModel
import SwiftUI

/// The first-run vocabulary check: about thirty words one at a time, then the estimate and where to start reading.
public struct PlacementScreen: View {
    private let model: ReadleAppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set the moment an answer is tapped, so a second click cannot also answer the next word.
    @State private var isAnswering = false

    public init(model: ReadleAppModel) {
        self.model = model
    }

    public var body: some View {
        @Bindable var model = model
        ZStack {
            ReadleTheme.paper.ignoresSafeArea()
            stepContent
                .frame(maxWidth: 560)
                .padding(.horizontal, ReadleSpacing.xl)
                .padding(.vertical, ReadleSpacing.xl)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: step)
        .readleToast($model.toast)
    }

    private enum Step: Equatable {
        case intro
        case asking(PlacementSession)
        case result(VocabularyEstimate, ReaderLevel?)
    }

    /// A session that never got a first word (no dictionary installed) stays on the intro, where the toast explains and the start button retries.
    private var step: Step {
        guard let session = model.placement, session.word != nil || session.test.askedCount > 0 else { return .intro }
        if session.isFinished, let result = session.result {
            return .result(result, session.recommendedLevel)
        }
        return .asking(session)
    }

    @ViewBuilder private var stepContent: some View {
        switch step {
        case .intro:
            PlacementIntro(onStart: { Task { await model.startPlacement() } }, onSkip: skipWhenOnboarding)
                .transition(.opacity)
        case .asking(let session):
            PlacementQuestion(session: session, isAnswering: isAnswering, onSkip: skipWhenOnboarding) { known in
                answer(known)
            }
            .transition(.opacity)
        case .result(let result, let level):
            PlacementResult(
                result: result,
                stage: level?.pathStage ?? LearningPathCatalog.stage(forKnownWords: result.estimate),
                articleTitle: model.recommendedArticle?.title,
                onStart: startReadingAfterRecording
            )
            .transition(.opacity)
        }
    }

    /// Nil once onboarding is over: skipping then would record the lowest band over a real result.
    private var skipWhenOnboarding: (() -> Void)? {
        guard model.needsOnboarding else { return nil }
        return {
            Task {
                await model.skipPlacement()
                await model.openRecommendedArticle()
            }
        }
    }

    private func answer(_ known: Bool) {
        isAnswering = true
        Task {
            await model.answerPlacement(known: known)
            isAnswering = false
        }
    }

    /// Both steps run in one task because the app leaves this screen as soon as the result is recorded.
    private func startReadingAfterRecording() {
        Task {
            _ = await model.completePlacement()
            await model.openRecommendedArticle()
        }
    }
}

extension ReaderLevel {
    /// The path stage with the same number. `LearningPathCatalog.stages` lists the stages in that order.
    var pathStage: LearningStage {
        LearningPathCatalog.stages[rawValue - 1]
    }
}

/// Said before the first question and under every question, so nobody guesses to look good.
private let honestLine = "不知道就选不认识，不用猜。这只用来挑难度合适的文章，没有分数。"

private struct PlacementIntro: View {
    let onStart: () -> Void
    let onSkip: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("先做个小摸底")
                .font(.system(size: 27, weight: .semibold))
                .foregroundStyle(ReadleTheme.ink)
            VStack(alignment: .leading, spacing: 10) {
                BodyText("大约 3 分钟，\(PlacementTest.questionCount) 个词，一次出现一个。认识就点“认识”，不认识就点“不认识”。")
                BodyText(honestLine)
            }
            .padding(.top, 14)
            HStack(spacing: 14) {
                PrimaryPillButton("开始", systemImage: "arrow.right", action: onStart)
                if let onSkip {
                    TextLinkButton("先跳过，从最简单的文章开始", tint: ReadleTheme.secondary, action: onSkip)
                }
            }
            .padding(.top, 28)
        }
    }
}

private struct PlacementQuestion: View {
    let session: PlacementSession
    let isAnswering: Bool
    let onSkip: (() -> Void)?
    let answer: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    Text("词汇摸底")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ReadleTheme.secondary)
                    Spacer()
                    Text(verbatim: "第 \(session.test.askedCount + 1) / \(PlacementTest.questionCount) 个词")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(ReadleTheme.secondary)
                }
                ProgressLine(fraction: session.progress)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "摸底进度：已答 \(session.test.askedCount) 个词"))
            }

            Spacer(minLength: ReadleSpacing.xl)

            ZStack {
                if let word = session.word {
                    Text(word)
                        .font(ReadleTheme.readingFont(size: 46))
                        .foregroundStyle(ReadleTheme.ink)
                        .transition(.opacity)
                        .id(word)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 64)

            BodyText(honestLine)
                .multilineTextAlignment(.center)
                .padding(.top, 18)

            Spacer(minLength: ReadleSpacing.xl)

            HStack(spacing: ReadleSpacing.l) {
                PrimaryPillButton("不认识", isEmphasized: false, fillsWidth: true) { answer(false) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                PrimaryPillButton("认识", isEmphasized: false, fillsWidth: true) { answer(true) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
            }
            .disabled(session.word == nil || isAnswering)

            Text("键盘：← 不认识　→ 认识")
                .font(.caption)
                .foregroundStyle(ReadleTheme.muted)
                .padding(.top, ReadleSpacing.l)

            if let onSkip {
                TextLinkButton("先跳过，从最简单的文章开始", tint: ReadleTheme.muted, action: onSkip)
                    .padding(.top, 14)
            }
        }
    }
}

private struct PlacementResult: View {
    let result: VocabularyEstimate
    let stage: LearningStage
    let articleTitle: String?
    let onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("摸底结果")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ReadleTheme.secondary)
            (Text("约 ") + Text(result.lowerBound, format: .number) + Text("–") + Text(result.upperBound, format: .number) + Text(" 个词"))
                .font(.system(size: 27, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ReadleTheme.ink)
                .padding(.top, 12)
            Text(verbatim: "\(result.testedCount) 个词里认识 \(result.knownCount) 个")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(ReadleTheme.muted)
                .padding(.top, 8)

            CardSection("这意味着") {
                BodyText(Self.meaning(stage.id))
            }
            .padding(.top, 24)

            CardSection("推荐难度") {
                VStack(alignment: .leading, spacing: 6) {
                    BodyText("\(stage.name) · 阶段 \(stage.id.rawValue) / \(LearningPathCatalog.stages.count)")
                    BodyText(stage.readingMaterial)
                }
            }
            .padding(.top, 20)

            CardSection("练熟这一阶段，你就能") {
                BodyText(stage.goal)
            }
            .padding(.top, 20)

            HStack(spacing: ReadleSpacing.l) {
                PrimaryPillButton("开始读第一篇文章", systemImage: "book", action: onStart)
                if let articleTitle {
                    Text(articleTitle)
                        .font(ReadleTheme.readingFont(size: 15))
                        .lineLimit(1)
                        .foregroundStyle(ReadleTheme.secondary)
                }
            }
            .padding(.top, 28)
        }
    }

    /// What the learner can read now, in the words of the stage they start from.
    private static func meaning(_ stage: LearningStageID) -> String {
        switch stage {
        case .skeleton: "现在读几句话一篇的短文最合适。重点不是词多，而是先学会在一句话里找出谁、做了什么。"
        case .dailyLife: "日常话题的短文，查少量词就能读懂大意；讲过去和将来的句子，你也能看明白。"
        case .story: "篇幅长一点的故事你能读下来；遇到长句，可以先找骨架，再看修饰。"
        case .independent: "你能独立读完简单真实文章的改写版，原文也能看懂主干。"
        case .authentic: "真实的技术和新闻文章，你可以直接读；想查词的时候再查。"
        }
    }
}
