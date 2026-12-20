import SwiftUI
import AppKit
import ReadleModel
import ReadleDesign
import ReadleReading
import ReadleReview
import ReadleGrammar
import ReadleSettings

@main
struct ReadleApp: App {
    @State private var model: ReadleAppModel
    @State private var failure: String?

    init() {
        do {
            _model = State(initialValue: try ReadleAppModel.live())
        } catch {
            _failure = State(initialValue: "无法打开 Readle 的数据库：\(error.localizedDescription)")
            _model = State(initialValue: try! ReadleAppModel.live())
        }
    }

    var body: some Scene {
        WindowGroup {
            if let failure {
                Text(failure)
                    .font(.body)
                    .foregroundStyle(.red)
                    .padding(40)
                    .frame(minWidth: 520, minHeight: 360)
            } else {
                RootView(model: model)
                    .frame(minWidth: 900, minHeight: 620)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

// MARK: - Root

struct RootView: View {
    let model: ReadleAppModel

    @State private var section: Section = .today
    @State private var settingsSection: SettingsScreen.Section
    @State private var showsDictation = false
    @State private var shadowingSentence: String?
    @State private var widget = WidgetPanelController()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: ReadleAppModel) {
        self.model = model
        let arguments = ProcessInfo.processInfo.arguments
        let requested = arguments.first { $0.hasPrefix("--settings-section=") }?
            .split(separator: "=", maxSplits: 1).last.map(String.init)
        _settingsSection = State(initialValue: requested.flatMap(SettingsScreen.Section.init(rawValue:)) ?? .reading)
    }

    enum Section: String, CaseIterable, Identifiable {
        case today, library, review, grammar, settings
        var id: String { rawValue }
        var title: String {
            switch self {
            case .today: "今日学习"
            case .library: "我的文章"
            case .review: "词汇复习"
            case .grammar: "语法地图"
            case .settings: "设置"
            }
        }
        var icon: String {
            switch self {
            case .today: "sun.max"
            case .library: "books.vertical"
            case .review: "rectangle.stack"
            case .grammar: "point.3.connected.trianglepath.dotted"
            case .settings: "gearshape"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model, section: $section)
            Rectangle()
                .fill(ReadleTheme.separator)
                .frame(width: 1)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(ReadleTheme.paper)
        .environment(\.readleGlassStyle, ProcessInfo.processInfo.arguments.contains("--settings-preview") ? .opaque : .automatic)
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Toast(toast)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.toast)
        .task {
            await model.start()
            let args = ProcessInfo.processInfo.arguments
            if model.currentArticle == nil, model.settings.dailyArticleEnabled, !model.needsOnboarding,
               !args.contains("--settings-preview"), !args.contains("--widget-open") {
                await model.openRecommendedArticle()
            }
            if args.contains("--skip-onboarding") {
                await model.skipPlacement()
                if model.currentArticle == nil {
                    await model.openRecommendedArticle()
                }
            }
            if args.contains("--settings-preview") {
                await model.skipPlacement()
                section = .settings
                if let screen = NSScreen.screens.first(where: { $0.frame.minX < 0 }) ?? NSScreen.screens.last,
                   let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                    let compact = args.contains("--settings-compact")
                    window.setFrame(NSRect(
                        x: screen.frame.minX + 80,
                        y: screen.frame.minY + 180,
                        width: compact ? 1000 : 1180,
                        height: compact ? 700 : 780
                    ), display: true)
                }
            }
            if let path = args.first(where: { $0.hasPrefix("--settings-snapshot=") })?
                .split(separator: "=", maxSplits: 1).last {
                model.toast = nil
                captureWindow(to: String(path))
            }
            if args.contains("--widget-open") {
                var settings = model.settings
                settings.widgetEnabled = true
                model.updateSettings(settings)
                widget.setEnabled(true)
                widget.forceShow()
                NSApp.windows.first?.orderOut(nil)
            }
            if args.contains("--snapshot-widget") {
                var settings = model.settings
                settings.widgetLayout = .knowledge
                model.updateSettings(settings)
                let renderer = ImageRenderer(content:
                    DesktopWidgetView(model: model, onOpen: {}, onClose: {})
                        .environment(\.colorScheme, .light)
                        .padding(20)
                        .background(ReadleTheme.panel)
                )
                renderer.scale = 2
                if let cg = renderer.cgImage,
                   let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: "/tmp/readle-widget.png"))
                }
                if args.contains("--exit-after-snapshot") { NSApp.terminate(nil) }
            }
        }
        .background(WindowAccessor { window in
            widget.attach(to: window, model: model)
        })
        .onChange(of: model.settings.widgetEnabled) { _, enabled in
            widget.setEnabled(enabled)
        }
        .onChange(of: model.settings.widgetLayout) { _, _ in
            widget.refresh()
        }
        .sheet(isPresented: $showsDictation) {
            DictationScreen(model: model)
                .frame(minWidth: 560, minHeight: 520)
        }
        .sheet(item: Binding(
            get: { shadowingSentence.map(ShadowingTarget.init) },
            set: { shadowingSentence = $0?.sentence }
        )) { target in
            ShadowingScreen(model: model, sentence: target.sentence)
                .frame(minWidth: 560, minHeight: 460)
        }
        .overlay {
            if model.needsOnboarding {
                PlacementScreen(model: model)
                    .background(ReadleTheme.paper)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch section {
        case .today:
            ReadingScreen(
                model: model,
                onDictation: { showsDictation = true },
                onShadowing: { shadowingSentence = $0 }
            )
        case .library:
            LibraryScreen(model: model) { id in
                Task {
                    await model.openArticle(id)
                    section = .today
                }
            }
        case .review:
            ReviewScreen(model: model)
        case .grammar:
            GrammarMapScreen(model: model)
        case .settings:
            SettingsScreen(model: model, section: settingsSection)
        }
    }
}

/// Captures Readle's own content view. No screen recording permission or other display is involved.
@MainActor
private func captureWindow(to path: String) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain }),
              let view = window.contentView,
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        guard let png = image.representation(using: .png, properties: [:]) else { return }
        do {
            try png.write(to: URL(fileURLWithPath: path), options: .atomic)
            print("Captured Readle settings to \(path)")
            NSApp.terminate(nil)
        } catch {
            print("Could not capture Readle settings: \(error.localizedDescription)")
        }
    }
}

private struct ShadowingTarget: Identifiable {
    let sentence: String
    var id: String { sentence }
}

// MARK: - Sidebar

private struct Sidebar: View {
    let model: ReadleAppModel
    @Binding var section: RootView.Section

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Readle")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(ReadleTheme.ink)
                .padding(.horizontal, 18)
                .padding(.top, 40)
                .padding(.bottom, 18)

            SidebarSectionLabel("资料库")
            VStack(spacing: 2) {
                ForEach(RootView.Section.allCases.filter { $0 != .settings }) { item in
                    SidebarItem(
                        item.title,
                        systemImage: item.icon,
                        count: item == .review ? model.dueCount : nil,
                        isSelected: section == item
                    ) {
                        section = item
                    }
                }
            }
            .padding(.horizontal, 8)

            if let path = model.learningPath {
                Spacer().frame(height: 26)
                SidebarSectionLabel("学习路径")
                    .padding(.horizontal, 18)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(path.stage.name)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(ReadleTheme.ink)
                        Spacer()
                        Text("阶段 \(String(path.stage.id.rawValue)) / 5")
                            .font(.caption)
                            .foregroundStyle(ReadleTheme.muted)
                    }
                    ProgressView(value: path.progress)
                        .tint(ReadleTheme.accent)
                    HStack {
                        Text("\(path.masteredWords) / \(path.targetWords) 词")
                        Spacer()
                        Text("已掌握")
                    }
                    .font(.caption)
                    .foregroundStyle(ReadleTheme.muted)
                }
                .padding(.horizontal, 18)
            }

            Spacer(minLength: 20)

            Divider().overlay(ReadleTheme.separator)

            Button {
                section = .settings
            } label: {
                Label("设置", systemImage: "gearshape")
                    .font(.callout)
                    .foregroundStyle(section == .settings ? ReadleTheme.ink : ReadleTheme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 216)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(ReadleTheme.panel)
    }
}

// MARK: - Library

private struct LibraryScreen: View {
    let model: ReadleAppModel
    let open: (Int64) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("我的文章")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(ReadleTheme.ink)
                ForEach(ArticleSourceKind.allCases) { kind in
                    let items = model.articles(in: kind)
                    if !items.isEmpty {
                        CardSection(kind.name, systemImage: icon(kind)) {
                            VStack(spacing: 0) {
                                ForEach(items) { article in
                                    Button {
                                        open(article.id)
                                    } label: {
                                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                                            VStack(alignment: .leading, spacing: 5) {
                                                Text(article.title)
                                                    .font(.body.weight(.medium))
                                                    .foregroundStyle(ReadleTheme.ink)
                                                    .multilineTextAlignment(.leading)
                                                Text(subtitle(article))
                                                    .font(.caption)
                                                    .foregroundStyle(ReadleTheme.muted)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption)
                                                .foregroundStyle(ReadleTheme.muted)
                                        }
                                        .padding(.vertical, 11)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    if article.id != items.last?.id {
                                        Rectangle().fill(ReadleTheme.separator).frame(height: 1)
                                    }
                                }
                            }
                        }
                    }
                }
                if ArticleSourceKind.allCases.allSatisfy({ model.articles(in: $0).isEmpty }) {
                    EmptyState(systemImage: "books.vertical", message: "还没有文章。到设置里添加 RSS，或导入一段文字。")
                }
            }
            .padding(30)
            .frame(maxWidth: 820, alignment: .leading)
        }
        .background(ReadleTheme.paper)
    }

    private func icon(_ kind: ArticleSourceKind) -> String {
        switch kind {
        case .path: "book.closed"
        case .news: "newspaper"
        case .imported: "square.and.arrow.down"
        }
    }

    private func subtitle(_ article: Article) -> String {
        let band = article.difficulty.band.name
        let minutes = article.difficulty.estimatedMinutes
        let state = article.readAt != nil ? "已读" : "未读"
        return "\(band) · 约 \(minutes) 分钟 · \(state)"
    }
}

// MARK: - Main window visibility

/// Hands the hosting NSWindow to the widget controller so it can follow the window.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            configure(view.window)
            onWindow(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            configure(nsView.window)
            onWindow(nsView.window)
        }
    }

    private static var placed = false

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(ReadleTheme.paper)
        // Keep the running app off the primary display while the operator uses it.
        guard !Self.placed, NSScreen.screens.count > 1 else { return }
        Self.placed = true
        let target = NSScreen.screens[1]
        let visible = target.visibleFrame
        let size = window.frame.size
        let origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        window.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}
