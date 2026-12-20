import SwiftUI
import AppKit
import ReadleModel
import ReadleDesign

/// A small always-available desktop window that keeps showing progress after the main window closes.
@MainActor
final class WidgetPanelController {
    private var panel: NSPanel?
    private var model: ReadleAppModel?
    private weak var mainWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var enabled = false

    func attach(to window: NSWindow?, model: ReadleAppModel) {
        guard self.model == nil else { return }
        self.model = model
        self.mainWindow = window
        enabled = model.settings.widgetEnabled
        guard let window else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.show() }
        })
        observers.append(center.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        })
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.show() }
        })
        observers.append(center.addObserver(forName: NSApplication.didHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.show() }
        })
        observers.append(center.addObserver(forName: NSApplication.didUnhideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        })
        if enabled { showIfMainWindowHidden() }
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        if value { showIfMainWindowHidden() } else { hide() }
    }

    func forceShow() { show() }

    func refresh() {
        guard let panel, let model else { return }
        panel.contentView = NSHostingView(rootView: DesktopWidgetView(model: model, onOpen: { [weak self] in self?.openMainWindow() }, onClose: { [weak self] in self?.dismiss() }))
    }

    private func showIfMainWindowHidden() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.mainWindow else { return }
            if !window.isVisible || window.isMiniaturized { self.show() }
        }
    }

    private func show() {
        guard enabled, let model else { return }
        let panel = self.panel ?? makePanel(model: model)
        self.panel = panel
        panel.contentView = NSHostingView(rootView: DesktopWidgetView(model: model, onOpen: { [weak self] in self?.openMainWindow() }, onClose: { [weak self] in self?.dismiss() }))
        positionIfNeeded(panel)
        panel.orderFrontRegardless()
    }

    private func hide() {
        panel?.orderOut(nil)
    }

    private func dismiss() {
        enabled = false
        hide()
        model?.updateSettings(model?.settings ?? .default)
    }

    private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
        hide()
    }

    private func makePanel(model: ReadleAppModel) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 320),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        return panel
    }

    private func positionIfNeeded(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let origin = NSPoint(x: visible.maxX - size.width - 28, y: visible.minY + 28)
        panel.setFrameOrigin(origin)
    }
}

/// What the floating window shows: today's progress, the task list, or a rotating knowledge card.
struct DesktopWidgetView: View {
    let model: ReadleAppModel
    let onOpen: () -> Void
    let onClose: () -> Void

    @State private var showsAnswer = false

    private var snapshot: WidgetSnapshot? { model.widgetSnapshot }
    private var layout: WidgetLayout { model.settings.widgetLayout }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
                .padding(.horizontal, 15)
                .padding(.bottom, 14)
            layoutSwitch
        }
        .frame(width: 300)
        .background(ReadleTheme.surface.opacity(0.98))
        .clipShape(RoundedRectangle(cornerRadius: ReadleRadius.window, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: ReadleRadius.window, style: .continuous)
                .strokeBorder(ReadleTheme.ink.opacity(0.08), lineWidth: 1)
        )
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "book.closed")
                .font(.caption)
                .foregroundStyle(ReadleTheme.secondary)
            Text("Readle")
                .font(.caption.weight(.medium))
                .foregroundStyle(ReadleTheme.secondary)
            Spacer()
            Button(action: onOpen) {
                Image(systemName: "arrow.up.right")
            }
            .buttonStyle(.plain)
            .foregroundStyle(ReadleTheme.secondary)
            .help("打开 Readle")
            Button(action: onClose) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(ReadleTheme.secondary)
            .help("关闭浮动窗")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot {
            switch layout {
            case .progress: progressView(snapshot)
            case .tasks: tasksView(snapshot)
            case .knowledge: knowledgeView(snapshot)
            }
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(height: 120)
        }
    }

    private func progressView(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ProgressRing(progress: snapshot.progress, size: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text("今天，已学 \(snapshot.minutesDone) 分钟")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(ReadleTheme.ink)
                    Text("目标 \(snapshot.minutesGoal) 分钟 · \(snapshot.stageName)")
                        .font(.caption)
                        .foregroundStyle(ReadleTheme.muted)
                }
                Spacer()
                if snapshot.dueCount > 0 {
                    VStack(spacing: 1) {
                        Text("\(snapshot.dueCount)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ReadleTheme.accent)
                        Text("待复习")
                            .font(.system(size: 9))
                            .foregroundStyle(ReadleTheme.muted)
                    }
                }
            }
            HStack(spacing: 8) {
                PrimaryPillButton("继续阅读") { open(.today) }
                SecondaryPillButton("开始复习") { open(.review) }
            }
        }
    }

    private func tasksView(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(snapshot.tasks) { task in
                HStack(spacing: 8) {
                    Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.caption)
                        .foregroundStyle(task.isDone ? ReadleTheme.success : ReadleTheme.muted)
                    Text(task.activity.name)
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.secondary)
                    Spacer()
                    Text("\(task.doneMinutes) / \(task.targetMinutes) 分")
                        .font(.caption)
                        .foregroundStyle(ReadleTheme.muted)
                        .monospacedDigit()
                }
            }
            PrimaryPillButton("继续今天的学习") { onOpen() }
                .padding(.top, 4)
        }
    }

    private func knowledgeView(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let card = snapshot.card {
                Text("复习 \(snapshot.cardIndex + 1) / \(snapshot.cardCount)")
                    .font(.caption)
                    .foregroundStyle(ReadleTheme.secondary)
                Text(card.word)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(ReadleTheme.ink)
                Text(card.prompt)
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(4)
                if showsAnswer, let meaning = card.meaning {
                    Text(meaning)
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.success)
                }
                HStack {
                    Button(showsAnswer ? "已显示" : "看答案") {
                        showsAnswer.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(ReadleTheme.accent)
                    Spacer()
                    Button { Task { await model.previousWidgetCard(); showsAnswer = false } } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ReadleTheme.secondary)
                    Button { Task { await model.nextWidgetCard(); showsAnswer = false } } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ReadleTheme.secondary)
                }
            } else {
                Text("今天没有待复习的卡片。")
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
                SecondaryPillButton("去读一篇") { open(.today) }
            }
        }
    }

    private var layoutSwitch: some View {
        HStack(spacing: 2) {
            ForEach(WidgetLayout.allCases) { option in
                Button(option.name) {
                    var settings = model.settings
                    settings.widgetLayout = option
                    model.updateSettings(settings)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    layout == option ? ReadleTheme.surface : .clear,
                    in: RoundedRectangle(cornerRadius: ReadleRadius.chip, style: .continuous)
                )
                .foregroundStyle(layout == option ? ReadleTheme.ink : ReadleTheme.secondary)
            }
        }
        .padding(3)
        .background(ReadleTheme.panel, in: RoundedRectangle(cornerRadius: ReadleRadius.small, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private func open(_ section: RootView.Section) {
        onOpen()
    }
}

extension WidgetLayout {
    var name: String {
        switch self {
        case .progress: "进度"
        case .tasks: "任务"
        case .knowledge: "知识"
        }
    }
}
