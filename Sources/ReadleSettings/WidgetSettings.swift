import ReadleDesign
import ReadleModel
import SwiftUI

@MainActor
struct WidgetSettings: View {
    private let model: ReadleAppModel

    init(model: ReadleAppModel) {
        self.model = model
    }

    var body: some View {
        SettingsGroup("桌面浮动窗") {
            ToggleRow("启用浮动窗", detail: "主窗口关闭时显示，重新打开主窗口时收起。", isOn: model.setting(\.widgetEnabled))
            SettingRow("显示内容", detail: "选择浮动窗中默认展示的信息。") {
                PillSegmentedControl(WidgetLayout.allCases, selection: model.setting(\.widgetLayout)) { $0.name }
            }
            .disabled(!model.settings.widgetEnabled)
            Text("浮动窗不会抢焦点，也不会发出声音。")
                .font(.caption)
                .foregroundStyle(ReadleTheme.secondary)
        }
    }
}
