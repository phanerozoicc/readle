import ReadleDesign
import ReadleModel
import SwiftUI

@MainActor
struct ReadingSettings: View {
    private let model: ReadleAppModel

    init(model: ReadleAppModel) {
        self.model = model
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardSection("每天") {
                SettingRow("学习时长", detail: "完成八成就算达标。") {
                    PillSegmentedControl(DailyMinutesOption.allCases, selection: model.setting(\.dailyMinutes)) { "\($0.rawValue) 分钟" }
                }
                activitySplit
            }

            CardSection("数量") {
                SettingRow("每天新词上限", detail: "一天最多加入复习的新词。") {
                    ValueStepper(
                        value: model.setting(\.newWordsPerDay),
                        range: 1...30,
                        valueName: "每天新词上限",
                        valueText: { "\($0) 个" },
                        decreaseTitle: "−",
                        increaseTitle: "+",
                        decreaseLabel: "减少每天新词上限",
                        increaseLabel: "增加每天新词上限"
                    )
                }
                SettingRow("每天复习上限", detail: "到期词太多时，做完这些就顺延到明天，不欠债。") {
                    ValueStepper(
                        value: model.setting(\.reviewsPerDay),
                        range: 10...200,
                        step: 10,
                        valueName: "每天复习上限",
                        valueText: { "\($0) 个" },
                        decreaseTitle: "−",
                        increaseTitle: "+",
                        decreaseLabel: "减少每天复习上限",
                        increaseLabel: "增加每天复习上限"
                    )
                }
                SettingRow("目标保持率", detail: "希望复习过的词还记得多少。越高，复习得越勤。") {
                    PillSegmentedControl(RetentionPreset.allCases, selection: retention) { $0.title }
                }
            }
            .padding(.top, ReadleSpacing.xl)

            CardSection("文章") {
                SettingRow("字号", detail: "文章正文的大小。") {
                    ValueStepper(
                        value: model.readingSize,
                        range: ReadingSize.range,
                        valueName: "字号",
                        valueText: { ReadingSize(clamping: $0).label },
                        decreaseTitle: "A−",
                        increaseTitle: "A＋",
                        decreaseLabel: "缩小字号",
                        increaseLabel: "放大字号"
                    )
                }
                ToggleRow("默认显示翻译", detail: "句子下方直接给出中文，不用再点开。", isOn: model.setting(\.showTranslation))
            }
            .padding(.top, ReadleSpacing.xl)
        }
    }

    private var activitySplit: some View {
        let minutes = model.settings.dailyMinutes
        return VStack(alignment: .leading, spacing: 6) {
            Text("这 \(minutes.rawValue) 分钟这样分配")
                .foregroundStyle(ReadleTheme.muted)
            Grid(alignment: .leading, horizontalSpacing: 26, verticalSpacing: 4) {
                GridRow {
                    activity(.review, in: minutes)
                    activity(.reading, in: minutes)
                }
                GridRow {
                    activity(.listening, in: minutes)
                    activity(.breakdown, in: minutes)
                }
            }
        }
        .font(.callout)
    }

    private func activity(_ activity: StudyActivity, in option: DailyMinutesOption) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(activity.name).foregroundStyle(ReadleTheme.secondary)
            Text("\(option.targetMinutes(for: activity)) 分钟")
                .monospacedDigit()
                .foregroundStyle(ReadleTheme.ink)
        }
    }

    private var retention: Binding<RetentionPreset> {
        Binding(
            get: { @MainActor in RetentionPreset.nearest(to: model.settings.targetRetention) },
            set: { @MainActor preset in model.editSettings { $0.targetRetention = preset.rawValue } }
        )
    }
}

/// The target retention rates offered. FSRS, like Anki, defaults to 90%.
private enum RetentionPreset: Double, CaseIterable, Identifiable {
    case lenient = 0.8
    case standard = 0.9
    case strict = 0.95

    var id: Double { rawValue }

    var title: String {
        "\(Int((rawValue * 100).rounded()))%"
    }

    /// The preset closest to a stored rate.
    static func nearest(to rate: Double) -> RetentionPreset {
        allCases.min { abs($0.rawValue - rate) < abs($1.rawValue - rate) } ?? .standard
    }
}
