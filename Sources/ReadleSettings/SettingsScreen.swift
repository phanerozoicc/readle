import ReadleDesign
import ReadleModel
import SwiftUI

/// Every Readle preference in one place, with a fixed section list and a scrolling detail pane.
@MainActor
public struct SettingsScreen: View {
    public enum Section: String, CaseIterable, Identifiable, Hashable {
        case reading, listening, model, dictionary, feeds, data, widget

        public var id: String { rawValue }

        var title: String {
            switch self {
            case .reading: "阅读"
            case .listening: "听读"
            case .model: "语言模型"
            case .dictionary: "词典"
            case .feeds: "RSS 订阅"
            case .data: "数据与备份"
            case .widget: "浮动窗"
            }
        }

        var detail: String {
            switch self {
            case .reading: "安排每天的学习，选择需要的阅读辅助。"
            case .listening: "调整系统朗读的声音和播放方式。"
            case .model: "配置讲解、助记、翻译和改写使用的模型。"
            case .dictionary: "安装本地词典，离线查询释义和词形。"
            case .feeds: "管理订阅，从收件箱选择感兴趣的新闻。"
            case .data: "本地保存学习记录，随时导出或恢复备份。"
            case .widget: "主窗口关闭后，在桌面保留学习进度。"
            }
        }

        var systemImage: String {
            switch self {
            case .reading: "book"
            case .listening: "headphones"
            case .model: "sparkles"
            case .dictionary: "character.book.closed"
            case .feeds: "dot.radiowaves.left.and.right"
            case .data: "externaldrive"
            case .widget: "macwindow"
            }
        }
    }

    private let model: ReadleAppModel
    @State private var section: Section
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: ReadleAppModel, section: Section = .reading) {
        self.model = model
        _section = State(initialValue: section)
    }

    public var body: some View {
        HStack(spacing: 0) {
            sideList
            Divider().overlay(ReadleTheme.separator)
            detail
                .id(section)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ReadleTheme.panel)
                .transition(reduceMotion ? .identity : .opacity)
        }
        .background(ReadleTheme.panel)
        .frame(minWidth: 780, minHeight: 540)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: section)
        .readleToast(Binding(
            get: { model.toast },
            set: { model.toast = $0 }
        ))
    }

    @ViewBuilder
    private var detail: some View {
        switch section {
        case .reading: pane(section) { ReadingSettings(model: model) }
        case .listening: pane(section) { ListeningSettings(model: model) }
        case .model: pane(section) { ModelSettings(model: model) }
        case .dictionary: pane(section) { DictionarySettings(model: model) }
        case .feeds: pane(section) { FeedSettings(model: model) }
        case .data: pane(section) { DataSettings(model: model) }
        case .widget: pane(section) { WidgetSettings(model: model) }
        }
    }

    private func pane<Content: View>(_ section: Section, @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(ReadleTheme.ink)
                    Text(section.detail)
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.secondary)
                }
                content()
            }
            .padding(.horizontal, 32)
            .padding(.top, 34)
            .padding(.bottom, 40)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var sideList: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("设置")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(ReadleTheme.ink)
                .padding(.horizontal, 18)

            VStack(spacing: 3) {
                ForEach(Section.allCases) { item in
                    Button {
                        section = item
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.systemImage)
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 20)
                            Text(item.title)
                                .font(.body.weight(item == section ? .medium : .regular))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(item == section ? ReadleTheme.accent : ReadleTheme.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background {
                            if item == section {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(ReadleTheme.accentSoft)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item == section ? .isSelected : [])
                }
            }
            .padding(.horizontal, 10)

            Spacer(minLength: 0)
        }
        .padding(.top, 38)
        .padding(.bottom, 20)
        .frame(width: 194)
        .frame(maxHeight: .infinity)
    }
}
