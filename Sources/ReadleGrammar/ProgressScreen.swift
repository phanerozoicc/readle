import ReadleDesign
import ReadleModel
import SwiftUI

/// Where the learner is on the path and what they can read now. Achievements only: no missed days, no debt.
public struct ProgressScreen: View {
    private let model: ReadleAppModel

    public init(model: ReadleAppModel) {
        self.model = model
    }

    public var body: some View {
        @Bindable var model = model
        ZStack {
            ReadleTheme.paper.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: ReadleSpacing.l) {
                    Text("学习进度")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(ReadleTheme.ink)
                    if let path = model.learningPath {
                        ProgressCard("学习路径") {
                            PathStageView(path: path)
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: ReadleSpacing.l, alignment: .top)], alignment: .leading, spacing: ReadleSpacing.l) {
                        if let plan = model.dailyPlan {
                            ProgressCard("今天") {
                                TodayProgressView(plan: plan)
                            }
                        }
                        ProgressCard("这一周") {
                            WeekProgressView(
                                readingLine: model.weekly.map {
                                    WeeklyReadingLine.make(
                                        masteredWords: $0.masteredWords,
                                        articlesRead: $0.articlesRead,
                                        newsRead: $0.newsRead,
                                        grammarNodeNames: $0.grammarNodes.map(\.name)
                                    )
                                },
                                weekly: model.weekly
                            )
                        }
                        ProgressCard("词汇量估算") {
                            VocabularyCurveView(curve: model.vocabularyCurve)
                        }
                        ProgressCard("成绩") {
                            AchievementsView(
                                masteredWords: model.wordCounts[.mastered] ?? 0,
                                articlesRead: model.articles.filter { $0.readAt != nil }.count,
                                grammar: model.grammarProgress,
                                totalMinutes: model.totalMinutes
                            )
                        }
                    }
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, ReadleSpacing.xl)
                .padding(.vertical, ReadleSpacing.xl)
                .frame(maxWidth: .infinity)
            }
        }
        .readleToast($model.toast)
        .task { await model.refreshProgress() }
    }
}

private struct PathStageView: View {
    let path: LearningPathProgress

    /// The last stage is open-ended, so it has no word target to count toward.
    private var mastered: Text {
        if path.nextStage == nil {
            return Text(path.masteredWords, format: .number) + Text(" 个词已掌握")
        }
        return Text("已掌握 ") + Text(path.masteredWords, format: .number) + Text(" / ") + Text(path.targetWords, format: .number) + Text(" 个词")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PathStageStrip(path: path)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(path.stage.name)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(ReadleTheme.ink)
                Text(verbatim: "阶段 \(path.stage.id.rawValue) / \(LearningPathCatalog.stages.count)")
                    .font(.subheadline)
                    .foregroundStyle(ReadleTheme.muted)
                Spacer()
                mastered
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(ReadleTheme.secondary)
            }
            .padding(.top, 14)
            CardSection("现在读的是") {
                BodyText(path.stage.readingMaterial)
            }
            .padding(.top, 20)
            CardSection("练熟这一阶段，你就能") {
                BodyText(path.stage.goal)
            }
            .padding(.top, 18)
        }
    }
}

/// The five stages of the path as five stops: the stages behind are full, the current one fills as words are mastered.
private struct PathStageStrip: View {
    let path: LearningPathProgress

    private var current: Int { path.level.rawValue }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(LearningPathCatalog.stages) { stage in
                let number = stage.id.rawValue
                VStack(alignment: .leading, spacing: 7) {
                    ProgressLine(fraction: number < current ? 1 : (number == current ? path.progress : 0))
                    Text(stage.name)
                        .font(.subheadline.weight(number == current ? .medium : .regular))
                        .foregroundStyle(number == current ? ReadleTheme.ink : ReadleTheme.muted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "学习路径：\(LearningPathCatalog.stages.map(\.name).joined(separator: "、"))。现在在\(path.stage.name)，第 \(current) 阶段"))
    }
}

private struct TodayProgressView: View {
    let plan: DailyPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                ProgressRing(progress: Double(plan.doneMinutes) / Double(max(plan.targetMinutes, 1)), size: 52, lineWidth: 5)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "已学 \(plan.doneMinutes) / \(plan.targetMinutes) 分钟")
                        .font(.system(size: 15, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(ReadleTheme.ink)
                    Text(plan.isComplete ? "今天的目标已完成" : "每天 \(plan.targetMinutes) 分钟")
                        .font(.caption)
                        .foregroundStyle(plan.isComplete ? ReadleTheme.success : ReadleTheme.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(plan.tasks) { task in
                    ActivityRow(task: task)
                }
            }
            .padding(.top, 18)
        }
    }
}

private struct ActivityRow: View {
    let task: DailyTask

    var body: some View {
        let fraction = task.targetMinutes > 0 ? Double(task.doneMinutes) / Double(task.targetMinutes) : 1
        HStack(spacing: 10) {
            Text(task.activity.name)
                .font(.callout)
                .foregroundStyle(ReadleTheme.ink)
            Spacer(minLength: 0)
            ProgressLine(fraction: fraction)
                .frame(width: 72)
            Text(verbatim: "\(task.doneMinutes) / \(task.targetMinutes) 分钟")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(task.isDone ? ReadleTheme.success : ReadleTheme.secondary)
                .frame(minWidth: 76, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(task.activity.name)，已学 \(task.doneMinutes) 分钟，目标 \(task.targetMinutes) 分钟\(task.isDone ? "，已完成" : "")"))
    }
}

/// One sentence on what the learner can read now that they could not a week ago (PRD §14.4). Empty when nothing changed.
enum WeeklyReadingLine {
    static func make(masteredWords: Int, articlesRead: Int, newsRead: Int, grammarNodeNames: [String]) -> String {
        var readable: [String] = []
        if !grammarNodeNames.isEmpty {
            let shown = grammarNodeNames.prefix(3).map { "“\($0)”" }.joined()
            readable.append("带\(shown)\(grammarNodeNames.count > 3 ? "等 \(grammarNodeNames.count) 个知识点" : "")的句子")
        }
        if newsRead > 0 {
            readable.append("\(newsRead) 条真新闻")
        } else if articlesRead > 0 {
            readable.append("\(articlesRead) 篇文章")
        }
        if readable.isEmpty && masteredWords <= 0 { return "" }
        var sentence = readable.isEmpty ? "这周" : "这周你能多读懂" + readable.joined(separator: "，")
        if masteredWords > 0 {
            sentence += readable.isEmpty ? "多认识了 \(masteredWords) 个词" : "，多认识了 \(masteredWords) 个词"
        }
        return sentence + "。"
    }
}

private struct WeekProgressView: View {
    /// What the learner can read now; empty when nothing changed this week, and then the model's own summary speaks.
    let readingLine: String?
    let weekly: WeeklyStatistics?

    private var line: String {
        if let readingLine, !readingLine.isEmpty { return readingLine }
        return weekly?.summary ?? "读第一篇文章，这里会告诉你这一周能多读懂什么。"
    }

    /// Only what happened; a week without news articles does not say "0 条".
    private var items: [(text: String, systemImage: String)] {
        guard let weekly else { return [] }
        var items: [(text: String, systemImage: String)] = []
        if weekly.daysStudied > 0 { items.append(("读了 \(weekly.daysStudied) 天", "calendar")) }
        if weekly.minutes > 0 { items.append(("学了 \(weekly.minutes) 分钟", "clock")) }
        if weekly.masteredWords > 0 { items.append(("新掌握 \(weekly.masteredWords) 词", "checkmark")) }
        if weekly.articlesRead > 0 { items.append(("读完 \(weekly.articlesRead) 篇", "book")) }
        if weekly.newsRead > 0 { items.append(("读懂 \(weekly.newsRead) 条新闻", "newspaper")) }
        if weekly.grammarNodesLit > 0 { items.append(("语法点亮 \(weekly.grammarNodesLit) 项", "map")) }
        return items
    }

    var body: some View {
        let items = items
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: line)
                .font(.system(size: 15))
                .lineSpacing(7)
                .foregroundStyle(ReadleTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !items.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(items, id: \.text) { item in
                        Badge(item.text, systemImage: item.systemImage, style: .neutral)
                    }
                }
            }
        }
    }
}

private struct VocabularyCurveView: View {
    let curve: [VocabularyEstimate]
    @Environment(\.calendar) private var calendar

    var body: some View {
        if let latest = curve.last {
            VStack(alignment: .leading, spacing: 14) {
                vocabularyRange(latest)
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ReadleTheme.ink)
                VocabularyCurve(estimates: curve)
                    .frame(height: 110)
                HStack {
                    Text(verbatim: monthDay(curve[0].date))
                    Spacer()
                    if curve.count > 1 {
                        Text(verbatim: monthDay(latest.date))
                    }
                }
                .font(.caption)
                .foregroundStyle(ReadleTheme.muted)
            }
        } else {
            BodyText("做完词汇摸底后，这里会画出你的词汇量变化。")
        }
    }

    private func monthDay(_ date: Date) -> String {
        "\(calendar.component(.month, from: date)) 月 \(calendar.component(.day, from: date)) 日"
    }
}

/// The estimate over time: a line through the midpoints, inside the soft band of each estimate's range.
private struct VocabularyCurve: View {
    let estimates: [VocabularyEstimate]

    var body: some View {
        GeometryReader { proxy in
            let scale = CurveScale(estimates: estimates, size: proxy.size)
            ZStack(alignment: .topLeading) {
                if estimates.count > 1 {
                    scale.band.fill(ReadleTheme.accentSoft)
                }
                scale.line.stroke(ReadleTheme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                ForEach(Array(estimates.enumerated()), id: \.element.id) { index, estimate in
                    Circle()
                        .fill(ReadleTheme.accent)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().strokeBorder(ReadleTheme.paper, lineWidth: 2))
                        .position(scale.point(estimate, at: index))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Self.label(estimates)))
    }

    private static func label(_ estimates: [VocabularyEstimate]) -> String {
        let first = estimates[0]
        let last = estimates[estimates.count - 1]
        if estimates.count == 1 {
            return "词汇量估算：约 \(first.lowerBound) 到 \(first.upperBound) 个词"
        }
        return "词汇量估算曲线：从约 \(first.lowerBound) 到 \(first.upperBound) 个词，到现在约 \(last.lowerBound) 到 \(last.upperBound) 个词"
    }
}

/// Maps estimates into the curve's frame.
private struct CurveScale {
    let estimates: [VocabularyEstimate]
    let size: CGSize
    /// The highest upper bound rounded up to the next 500, so no point touches the top.
    private let top: Double
    private let inset: CGFloat = 4

    init(estimates: [VocabularyEstimate], size: CGSize) {
        self.estimates = estimates
        self.size = size
        top = max(500, ceil(Double(estimates.map(\.upperBound).max() ?? 500) / 500) * 500)
    }

    private func x(_ index: Int) -> CGFloat {
        let width = size.width - inset * 2
        return inset + (estimates.count > 1 ? width * CGFloat(index) / CGFloat(estimates.count - 1) : 0)
    }

    private func y(_ value: Int) -> CGFloat {
        size.height * (1 - CGFloat(value) / CGFloat(top))
    }

    func point(_ estimate: VocabularyEstimate, at index: Int) -> CGPoint {
        CGPoint(x: x(index), y: y(estimate.estimate))
    }

    var line: Path {
        Path { path in
            for (index, estimate) in estimates.enumerated() {
                let point = point(estimate, at: index)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }

    var band: Path {
        Path { path in
            for (index, estimate) in estimates.enumerated() {
                let point = CGPoint(x: x(index), y: y(estimate.upperBound))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            for (index, estimate) in estimates.enumerated().reversed() {
                path.addLine(to: CGPoint(x: x(index), y: y(estimate.lowerBound)))
            }
            path.closeSubpath()
        }
    }
}

private struct AchievementsView: View {
    let masteredWords: Int
    let articlesRead: Int
    let grammar: GrammarMapProgress
    let totalMinutes: Int
    /// One badge per this many mastered words.
    private static let badgeStride = 100
    private static let columns = [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)]

    private var duration: Text {
        if totalMinutes < 60 {
            return Text(totalMinutes, format: .number) + Text(" 分钟")
        }
        let minutes = totalMinutes % 60
        return Text(totalMinutes / 60, format: .number) + Text(" 小时") + (minutes > 0 ? Text(" \(minutes) 分钟") : Text(""))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 18) {
                stat(Text(masteredWords, format: .number) + Text(" 个词"), label: "已掌握")
                stat(Text(articlesRead, format: .number) + Text(" 篇文章"), label: "读过")
                stat(Text(verbatim: "\(grammar.litCount) / \(GrammarMap.nodes.count)"), label: "语法地图已点亮")
                stat(duration, label: "累计学习")
            }
            Text("每掌握 \(Self.badgeStride) 个词，点亮一枚徽章。")
                .font(.caption)
                .foregroundStyle(ReadleTheme.muted)
                .padding(.top, 18)
            if masteredWords >= Self.badgeStride {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(1...(masteredWords / Self.badgeStride), id: \.self) { number in
                        MilestoneBadge(words: number * Self.badgeStride)
                    }
                }
                .padding(.top, 14)
            }
        }
    }

    private func stat(_ value: Text, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            value
                .font(.system(size: 22, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ReadleTheme.ink)
            Text(label)
                .font(.caption)
                .foregroundStyle(ReadleTheme.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MilestoneBadge: View {
    let words: Int

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "award.fill")
                .font(.system(size: 22))
                .foregroundStyle(ReadleTheme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(ReadleTheme.accentSoft))
            (Text(words, format: .number) + Text(" 词"))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(ReadleTheme.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "徽章：已掌握 \(words) 个词"))
    }
}
