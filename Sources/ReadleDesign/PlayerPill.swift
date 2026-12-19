import SwiftUI

/// The glass playback pill that floats at the bottom of the reading page: play, voice, speed, and follow-up actions.
public struct PlayerPill: View {
    private let isPlaying: Bool
    private let voiceLabel: String
    private let detail: String
    private let rateLabel: String
    private let onTogglePlay: () -> Void
    private let onChangeRate: () -> Void
    private let actions: [ReadleAction]

    /// - Parameters:
    ///   - voiceLabel: Short accent or voice name, such as 英音朗读.
    ///   - detail: The smaller line under the voice, such as 系统语音 · 逐句播放.
    ///   - rateLabel: The current speed as shown on the button, such as 1.0×.
    ///   - actions: Text links after the speed, such as 跟读 and 听写.
    public init(isPlaying: Bool, voiceLabel: String, detail: String, rateLabel: String, onTogglePlay: @escaping () -> Void, onChangeRate: @escaping () -> Void, actions: [ReadleAction] = []) {
        self.isPlaying = isPlaying
        self.voiceLabel = voiceLabel
        self.detail = detail
        self.rateLabel = rateLabel
        self.onTogglePlay = onTogglePlay
        self.onChangeRate = onChangeRate
        self.actions = actions
    }

    public var body: some View {
        HStack(spacing: 12) {
            Button(action: onTogglePlay) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.leading, 1)
                    .frame(width: 37, height: 37)
                    .background(Circle().fill(ReadleTheme.accent))
            }
            .buttonStyle(ReadlePressStyle(shape: AnyShape(Circle()), feedback: .fill(tint: .black, hover: 0.06, pressed: 0.12)))
            .accessibilityLabel(isPlaying ? "暂停朗读" : "开始朗读")

            VStack(alignment: .leading, spacing: 4) {
                Text(voiceLabel)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(ReadleTheme.ink)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    AudioBars()
                    Text(detail)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(ReadleTheme.muted)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 14) {
                Button(action: onChangeRate) {
                    Text(rateLabel)
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(ReadleTheme.secondary)
                        .lineLimit(1)
                        .frame(minWidth: 36)
                        .padding(.vertical, 5)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(ReadlePressStyle(shape: AnyShape(RoundedRectangle(cornerRadius: ReadleRadius.small))))
                .accessibilityLabel("语速 \(rateLabel)，点击切换")

                if !actions.isEmpty {
                    Rectangle().fill(ReadleTheme.separator).frame(width: 1, height: 18)
                    ForEach(actions.indices, id: \.self) { index in
                        TextLinkButton(actions[index].title, systemImage: actions[index].systemImage, tint: ReadleTheme.secondary, action: actions[index].action)
                    }
                }
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 18)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .readleGlass()
    }
}

private struct AudioBars: View {
    private let heights: [CGFloat] = [3, 7, 5, 7, 3]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(heights, id: \.self) { height in
                RoundedRectangle(cornerRadius: 1)
                    .fill(ReadleTheme.accent)
                    .frame(width: 2, height: height)
            }
        }
        .frame(height: 8)
    }
}
