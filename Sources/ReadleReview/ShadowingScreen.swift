import ReadleDesign
import ReadleModel
import SwiftUI

/// Read a sentence aloud and see it word by word: which words came out right and which did not (PRD §15).
public struct ShadowingScreen: View {
    @Bindable private var model: ReadleAppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sentence: String

    public init(model: ReadleAppModel, sentence: String) {
        self.model = model
        self.sentence = sentence
    }

    public var body: some View {
        PracticeSheet(title: "跟读练习", guidance: "不用急着读快，先把每一个词说清楚。", onClose: { dismiss() }) {
            ShadowingCard(
                sentence: sentence,
                status: model.shadowing?.status ?? .ready,
                reduceMotion: reduceMotion,
                onReplay: { model.replayShadowing() },
                onRecord: { Task { await model.recordShadowing() } },
                onStop: { model.stopShadowing() }
            )
        }
        .readleToast($model.toast)
        .onAppear { model.startShadowing(sentence: sentence) }
        .onDisappear { model.stopShadowing() }
    }
}

/// The exercise for one sentence, in every state it goes through.
struct ShadowingCard: View {
    let sentence: String
    let status: ShadowingStatus
    let reduceMotion: Bool
    let onReplay: () -> Void
    let onRecord: () -> Void
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SentenceLine(pieces: pieces, fontSize: 25) { _ in
                EmptyView()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sentence)
            .padding(.top, 6)
            Text("先听原句，再跟着读。读完可以再听一遍，对照自己的停顿和节奏。")
                .font(.callout)
                .foregroundStyle(ReadleTheme.secondary)
                .lineSpacing(6)
                .multilineTextAlignment(.center)
                .padding(.top, 24)
            HStack(spacing: 12) {
                SecondaryPillButton(
                    status == .playing ? "正在播放" : "听原句",
                    systemImage: "speaker.wave.2",
                    action: onReplay
                )
                recordButton
            }
            .padding(.top, 28)
            outcome
                .padding(.top, 22)
        }
        .readleAnnounce(announcement)
    }

    private var pieces: [SentencePiece] {
        guard case .compared(let result) = status else { return SentencePieces.plain(sentence) }
        return SentencePieces.shadowing(sentence, result: result)
    }

    private var liveState: ShadowingLiveState? {
        guard case .recording(let isStopping, let heard) = status else { return nil }
        return ShadowingLiveState(isStopping: isStopping, heard: heard)
    }

    private var compared: SpeechComparisonResult? {
        guard case .compared(let result) = status else { return nil }
        return result
    }

    private var recordButton: some View {
        let isOpen = liveState != nil
        return PrimaryPillButton(
            isOpen ? "读完了" : "开始跟读",
            systemImage: isOpen ? "stop.fill" : "mic.fill",
            action: isOpen ? onStop : onRecord
        )
        .keyboardShortcut(.space, modifiers: [])
        .disabled(status == .playing)
    }

    @ViewBuilder private var outcome: some View {
        if let result = compared {
            ShadowingComparison(result: result, onRetry: onRecord)
        } else if case .failed(let message) = status {
            VStack(spacing: 18) {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.ink)
                    .lineSpacing(6)
                PrimaryPillButton("再试一次", systemImage: "arrow.counterclockwise", action: onRecord)
                    .keyboardShortcut(.defaultAction)
            }
            .multilineTextAlignment(.center)
        } else if let liveState {
            RecordingLiveView(state: liveState, reduceMotion: reduceMotion)
        } else {
            Text(status == .playing ? "正在播放原句，听完再跟着读。" : "准备好了就点“开始跟读”。说完停一下，录音会自己结束。")
                .font(.callout)
                .foregroundStyle(ReadleTheme.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var announcement: String? {
        switch status {
        case .recording(false, nil): "正在录音"
        case .compared(let result): "\(result.totalWords) 个词里，读对了 \(result.matchedWords) 个。"
        case .failed(let message): message
        default: nil
        }
    }
}

/// What the learner sees while the microphone is open.
enum ShadowingLiveState: Equatable {
    case listening
    case heard(String)
    case stopping

    init(isStopping: Bool, heard: String?) {
        if isStopping {
            self = .stopping
        } else if let heard {
            self = .heard(heard)
        } else {
            self = .listening
        }
    }

    var message: String {
        switch self {
        case .listening: "正在听，请照着这句话读出来。"
        case .heard: "听到了："
        case .stopping: "正在整理你读的内容…"
        }
    }

    var transcript: String? {
        if case .heard(let text) = self { return text }
        return nil
    }

    /// Whether the microphone is still open.
    var isOpen: Bool { self != .stopping }
}

/// The status line while recording: a live dot, and the words heard so far.
private struct RecordingLiveView: View {
    let state: ShadowingLiveState
    let reduceMotion: Bool
    @State private var pulse = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if state.isOpen {
                Circle()
                    .fill(ReadleTheme.accent)
                    .frame(width: 7, height: 7)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    .opacity(pulse ? 0.25 : 1)
                    .accessibilityHidden(true)
            }
            if let transcript = state.transcript {
                Text("\(state.message) ") + Text(transcript).font(ReadleTheme.readingFont(size: 17))
            } else {
                Text(state.message)
            }
        }
        .font(.callout)
        .foregroundStyle(ReadleTheme.secondary)
        .lineSpacing(5)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.message + (state.transcript ?? ""))
        .accessibilityAddTraits(.updatesFrequently)
        .onAppear(perform: startPulse)
    }

    private func startPulse() {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
            pulse = true
        }
    }
}

/// The word-by-word result of one read-aloud.
struct ShadowingComparison: View {
    let result: SpeechComparisonResult
    let onRetry: () -> Void

    private var isPerfect: Bool {
        result.missing.isEmpty && result.extra.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(result.percent, format: .number)
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ReadleTheme.ink)
                Text("%")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ReadleTheme.secondary)
                Text("\(result.totalWords) 个词里，读对了 \(result.matchedWords) 个")
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
                    .padding(.leading, 6)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("读对了百分之\(result.percent)，\(result.totalWords) 个词里读对了 \(result.matchedWords) 个")
            if isPerfect {
                Text("每个词都读对了。")
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.success)
                    .padding(.top, 14)
            } else {
                VStack(spacing: 12) {
                    if !result.missing.isEmpty {
                        wordList("漏读或读错", result.missing)
                    }
                    if !result.extra.isEmpty {
                        wordList("多读的词", result.extra)
                    }
                    Text("绿色是读对的词，蓝色是漏读或读错的词。")
                        .font(.caption)
                        .foregroundStyle(ReadleTheme.muted)
                }
                .padding(.top, 16)
            }
            PrimaryPillButton("再来一次", systemImage: "arrow.counterclockwise", action: onRetry)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 22)
        }
    }

    private func wordList(_ title: String, _ words: [String]) -> some View {
        FlowLayout(spacing: 6, lineSpacing: 8) {
            Text("\(title)：")
                .font(.callout)
                .foregroundStyle(ReadleTheme.secondary)
            ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                Badge(word, style: .accent)
            }
        }
    }
}
