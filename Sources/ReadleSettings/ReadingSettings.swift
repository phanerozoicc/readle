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
        VStack(alignment: .leading, spacing: ReadleSpacing.xl) {
            SettingsGroup("学习计划") {
                SettingRow("每日目标", detail: "完成目标的八成就算达标。") {
                    PillSegmentedControl(DailyMinutesOption.allCases, selection: model.setting(\.dailyMinutes)) { "\($0.rawValue) 分钟" }
                }
                SettingRow("时间分配", detail: "复习、阅读、听读和句子拆解。") {
                    activitySplit
                }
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
                SettingRow("每天复习上限", detail: "超出的到期词顺延，不累积额外任务。") {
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
                SettingRow("目标保持率", detail: "越高，复习安排得越勤。") {
                    PillSegmentedControl(RetentionPreset.allCases, selection: retention) { $0.title }
                }
            }

            SettingsGroup("阅读辅助") {
                ToggleRow("启动时打开每日文章", detail: "优先接着读学习路径中的下一篇。", isOn: model.setting(\.dailyArticleEnabled))
                SettingRow("正文字号", detail: "只影响文章正文，不改变界面文字。") {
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
                ToggleRow("默认显示翻译", detail: "阅读时在句子下方显示中文。", isOn: model.setting(\.showTranslation))
                ToggleRow("自动生成记忆法", detail: "打开单词卡时生成。自己写的内容始终保留。", isOn: model.setting(\.autoGenerateMnemonics))
            }
        }
    }

    private var activitySplit: some View {
        HStack(spacing: 14) {
            activity(.review, in: model.settings.dailyMinutes)
            activity(.reading, in: model.settings.dailyMinutes)
            activity(.listening, in: model.settings.dailyMinutes)
            activity(.breakdown, in: model.settings.dailyMinutes)
        }
    }

    private func activity(_ activity: StudyActivity, in option: DailyMinutesOption) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(activity.name)
                .font(.caption)
                .foregroundStyle(ReadleTheme.secondary)
            Text("\(option.targetMinutes(for: activity)) 分钟")
                .font(.callout.monospacedDigit())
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
