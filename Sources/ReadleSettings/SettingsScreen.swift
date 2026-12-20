import ReadleDesign
import ReadleModel
import SwiftUI

/// Every Readle preference in one window: a side list of sections and the detail of the selected one.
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
            case .data: "数据"
            case .widget: "桌面浮动窗"
            }
        }

        var detail: String {
            switch self {
            case .reading: "每天学多久、学多少，以及文章怎么显示。"
            case .listening: "朗读用的口音、语速，以及点词时是否发音。"
            case .model: "大白话讲解、助记、翻译和文章改写由它生成。"
            case .dictionary: "音标、中文释义和词形变化都来自本地词典。"
            case .feeds: "订阅新闻源，标题收进收件箱，点开才抓取正文。"
            case .data: "导出或导入单词、复习进度和助记。"
            case .widget: "主窗口关闭时留在桌面上的一小块 Readle。"
            }
        }

        var systemImage: String {
            switch self {
            case .reading: "book"
            case .listening: "headphones"
            case .model: "sparkles"
            case .dictionary: "character.book.closed"
            case .feeds: "antenna.radiowaves.left.and.right"
            case .data: "externaldrive"
            case .widget: "macwindow"
            }
        }
    }

    @Bindable private var model: ReadleAppModel
    @State private var section: Section
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Opens on 阅读.
    public init(model: ReadleAppModel) {
        self.init(model: model, section: .reading)
    }

    init(model: ReadleAppModel, section: Section) {
        _model = Bindable(wrappedValue: model)
        _section = State(initialValue: section)
    }

    public var body: some View {
        HStack(spacing: 0) {
            sideList
            Rectangle().fill(ReadleTheme.separator).frame(width: 1)
            ZStack(alignment: .topLeading) {
                detail
                    .id(section)
                    .transition(reduceMotion ? .identity : .opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, ReadleSpacing.l)
            .padding(.trailing, ReadleSpacing.l)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: section)
        }
        .background(ReadleTheme.panel)
        .frame(minWidth: 720, minHeight: 500)
        .readleToast($model.toast)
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
            VStack(alignment: .leading, spacing: 0) {
                Text(section.title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(ReadleTheme.ink)
                Text(section.detail)
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
                    .padding(.top, ReadleSpacing.xs)
                content()
                    .padding(.top, ReadleSpacing.s)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 26)
            .frame(maxWidth: 600, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(ReadleTheme.paper, in: RoundedRectangle(cornerRadius: ReadleRadius.panel, style: .continuous))
    }

    private var sideList: some View {
        GlassEffectContainer {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Section.allCases) { item in
                    SidebarItem(item.title, systemImage: item.systemImage, isSelected: item == section) {
                        section = item
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, ReadleSpacing.m)
            .padding(.vertical, 14)
        }
        .frame(width: 204)
    }
}
