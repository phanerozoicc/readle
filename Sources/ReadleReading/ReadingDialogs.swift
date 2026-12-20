import SwiftUI
import ReadleModel
import ReadleDesign

/// Asks before sending the article out, then shows progress, the result, or the failure.
struct RewriteDialog: View {
    let model: ReadleAppModel
    let onFinished: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(ReadleTheme.separator)
            content
                .padding(24)
            if let flow = model.rewrite {
                footer(flow)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
            }
        }
        .frame(width: 468)
        .background(ReadleTheme.surface)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(ReadleTheme.accent)
                .accessibilityHidden(true)
            Text("改写这篇")
                .font(.title3.weight(.semibold))
                .foregroundStyle(ReadleTheme.ink)
            Spacer()
        }
        .padding(24)
    }

    @ViewBuilder
    private var content: some View {
        if let flow = model.rewrite {
            switch flow.phase {
            case .awaitingConfirmation:
                awaiting(flow)
            case .generating(let attempt):
                generating(flow, attempt: attempt)
            case .done:
                done
            case .failed(let message):
                failed(message)
            }
        }
    }

    private func awaiting(_ flow: RewriteFlow) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("这篇对你现在有点难。改写会换一批更常用的词，保留原来的事实和意思。")
                .font(.body)
                .foregroundStyle(ReadleTheme.secondary)
                .lineSpacing(6)
            CardSection("这次会做什么", systemImage: "info.circle") {
                VStack(alignment: .leading, spacing: 9) {
                    row("目标阶段", flow.targetLevel.name)
                    row("词表上限", "\(flow.vocabularyCeiling) 词")
                    row("发送字数", "\(flow.wordCount) 词")
                }
            }
            Text("开始改写会把这篇的原文发送到你设置的语言模型服务。发送一次；如果生词仍偏多，只会再试一次。")
                .font(.callout)
                .foregroundStyle(ReadleTheme.muted)
                .lineSpacing(5)
        }
    }

    private func generating(_ flow: RewriteFlow, attempt: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ProgressView()
                .controlSize(.small)
            Text(attempt <= 1 ? "正在改写，先等一会儿。" : "生词还是偏多，再试一次。")
                .font(.body)
                .foregroundStyle(ReadleTheme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("改写好了", systemImage: "checkmark.circle.fill")
                .font(.body.weight(.medium))
                .foregroundStyle(ReadleTheme.success)
            Text("生词已经控制在可以直接读的范围。原来那篇原文还在，随时可以切回去。")
                .font(.callout)
                .foregroundStyle(ReadleTheme.secondary)
                .lineSpacing(5)
        }
    }

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("这次没改写成功", systemImage: "exclamationmark.triangle")
                .font(.body.weight(.medium))
                .foregroundStyle(ReadleTheme.secondary)
            Text(message)
                .font(.callout)
                .foregroundStyle(ReadleTheme.muted)
                .lineSpacing(5)
        }
    }

    @ViewBuilder
    private func footer(_ flow: RewriteFlow) -> some View {
        switch flow.phase {
        case .awaitingConfirmation:
            HStack(spacing: 10) {
                Spacer()
                SecondaryPillButton("先不改", action: { model.cancelRewrite() })
                PrimaryPillButton("开始改写", systemImage: "wand.and.stars") {
                    Task { await model.confirmRewrite() }
                }
            }
        case .generating:
            HStack {
                Spacer()
                SecondaryPillButton("取消", action: { model.cancelRewrite() })
            }
        case .done:
            HStack(spacing: 10) {
                Spacer()
                SecondaryPillButton("留在原文", action: { model.cancelRewrite() })
                PrimaryPillButton("看改写版", systemImage: "arrow.right") {
                    onFinished()
                }
            }
        case .failed:
            HStack(spacing: 10) {
                Spacer()
                SecondaryPillButton("关掉", action: { model.cancelRewrite() })
                PrimaryPillButton("重试", systemImage: "arrow.clockwise") {
                    model.requestRewrite()
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(ReadleTheme.secondary)
            Spacer()
            Text(value)
                .foregroundStyle(ReadleTheme.ink)
                .monospacedDigit()
        }
        .font(.callout)
    }
}

/// The curtain after finishing an article: what stuck, then an optional retell with feedback.
struct FinishSummaryView: View {
    let model: ReadleAppModel
    let summary: ReadingSummary

    @State private var retelling = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("读完了")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(ReadleTheme.ink)
                Text(summary.title)
                    .font(.title3)
                    .foregroundStyle(ReadleTheme.secondary)
                    .padding(.top, 6)

                HStack(spacing: 12) {
                    stat("\(summary.newWords.count)", "个新词进了复习")
                    stat("\(summary.breakdownCount)", "句拆解过")
                    stat("\(summary.grammarNodes.count)", "个语法点点亮")
                }
                .padding(.top, 24)

                if !summary.newWords.isEmpty {
                    CardSection("这几次会再见到的词", systemImage: "text.book.closed") {
                        FlowText(summary.newWords.joined(separator: " · "))
                    }
                    .padding(.top, 22)
                }

                CardSection("用自己的话讲一遍（可选）", systemImage: "text.bubble") {
                    VStack(alignment: .leading, spacing: 12) {
                        TextEditor(text: $retelling)
                            .frame(minHeight: 96)
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .background(ReadleTheme.paper, in: RoundedRectangle(cornerRadius: ReadleRadius.small, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: ReadleRadius.small, style: .continuous)
                                    .strokeBorder(ReadleTheme.separator, lineWidth: 1)
                            )
                        if let feedback = model.outputFeedback {
                            feedbackView(feedback)
                        } else {
                            SecondaryPillButton("请模型点评", systemImage: "sparkles") {
                                Task { await model.submitOutput(retelling: retelling, sentences: []) }
                            }
                            .disabled(retelling.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
                .padding(.top, 16)

                HStack {
                    Spacer()
                    PrimaryPillButton("完成", systemImage: "checkmark", action: { model.closeSummary() })
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.top, 24)
            }
            .padding(30)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(ReadleTheme.accent)
                .monospacedDigit()
            Text(label)
                .font(.callout)
                .foregroundStyle(ReadleTheme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(ReadleTheme.panel, in: RoundedRectangle(cornerRadius: ReadleRadius.small, style: .continuous))
    }

    private func feedbackView(_ feedback: FeedbackOutput) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(feedback.summary)
                .font(.body)
                .foregroundStyle(ReadleTheme.ink)
                .lineSpacing(5)
            ForEach(Array(feedback.corrections.enumerated()), id: \.offset) { _, correction in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(correction.original) → \(correction.corrected)")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(ReadleTheme.ink)
                    Text(correction.explanation)
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.secondary)
                }
            }
            Text(feedback.encouragement)
                .font(.callout)
                .foregroundStyle(ReadleTheme.success)
        }
        .padding(12)
        .background(ReadleTheme.panel, in: RoundedRectangle(cornerRadius: ReadleRadius.small, style: .continuous))
    }
}

/// A simple wrapping text line for the summary's word list.
private struct FlowText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(ReadleTheme.ink)
            .lineSpacing(6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
