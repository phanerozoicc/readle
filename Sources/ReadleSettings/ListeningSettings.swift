import ReadleDesign
import ReadleModel
import SwiftUI

@MainActor
struct ListeningSettings: View {
    private let model: ReadleAppModel

    init(model: ReadleAppModel) {
        self.model = model
    }

    var body: some View {
        SettingsGroup("系统朗读") {
            SettingRow("朗读口音", detail: "使用这台 Mac 已安装的英语语音。") {
                PillSegmentedControl(VoiceLocale.allCases, selection: model.setting(\.voiceLocale)) { $0.name }
            }
            SettingRow("语速", detail: "所有朗读都按这个速度播放。") {
                PillSegmentedControl(SpeechSpeed.allCases, selection: model.setting(\.speechSpeed)) { Self.rate($0) }
            }
            ToggleRow("点词自动发音", detail: "打开单词卡时朗读一次。", isOn: model.setting(\.autoSpeakOnTap))
        }
    }

    private static func rate(_ speed: SpeechSpeed) -> String {
        switch speed {
        case .slow: "0.75×"
        case .normal: "1.0×"
        case .fast: "1.25×"
        }
    }
}
