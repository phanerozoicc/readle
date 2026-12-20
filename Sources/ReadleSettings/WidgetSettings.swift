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
        VStack(alignment: .leading, spacing: 0) {
            ToggleRow("启用桌面浮动窗", detail: "主窗口关闭时，浮动窗留在桌面上。", isOn: model.setting(\.widgetEnabled))
            SettingRow("悬浮窗内容", detail: "浮动窗里显示什么。") {
                PillSegmentedControl(WidgetLayout.allCases, selection: model.setting(\.widgetLayout)) { $0.name }
            }
            .disabled(!model.settings.widgetEnabled)
            .padding(.top, ReadleSpacing.l)

            Text("打开主窗口后浮动窗自动收起。它不弹窗抢焦点，也不发出声音。")
                .font(.callout)
                .foregroundStyle(ReadleTheme.muted)
                .padding(.top, ReadleSpacing.xl)
        }
    }
}
