import AppKit
import ReadleDesign
import ReadleModel
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct DictionarySettings: View {
    private let model: ReadleAppModel

    init(model: ReadleAppModel) {
        self.model = model
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("状态") {
                status
            }

            SettingsGroup("安装") {
                Text("选一个 ecdict.csv 或 stardict.db 文件。导入要一两分钟，装好后立刻可以离线查词。")
                    .foregroundStyle(ReadleTheme.secondary)
                HStack(spacing: ReadleSpacing.m) {
                    SecondaryPillButton("从文件安装…", systemImage: "square.and.arrow.down") {
                        Task { await install() }
                    }
                    .disabled(model.isInstallingDictionary)
                    TextLinkButton("下载 \(DictionarySource.title) 词典文件", systemImage: "arrow.up.forward.app") {
                        NSWorkspace.shared.open(DictionarySource.csvURL)
                    }
                }
                if model.isInstallingDictionary {
                    progress
                }
            }
            .padding(.top, ReadleSpacing.xl)

            Text(DictionarySource.attribution)
                .font(.callout)
                .foregroundStyle(ReadleTheme.muted)
                .padding(.top, ReadleSpacing.l)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch model.dictionaryStatus {
        case .ready(let entryCount, let path):
            Label("已安装", systemImage: "checkmark.circle")
                .foregroundStyle(ReadleTheme.success)
            Text("\(entryCount, format: .number) 条词条")
                .foregroundStyle(ReadleTheme.ink)
            Text(path)
                .font(.caption)
                .foregroundStyle(ReadleTheme.muted)
                .textSelection(.enabled)
        case .notInstalled:
            Text("还没有安装词典。安装后才能离线查词：音标、中文释义和词形变化都来自 \(DictionarySource.title)。")
                .foregroundStyle(ReadleTheme.secondary)
        case .failed(let reason):
            Text("词典无法使用：\(reason)。请重新安装一次。")
                .foregroundStyle(ReadleTheme.secondary)
        }
    }

    private var progress: some View {
        HStack(spacing: ReadleSpacing.s) {
            if let fraction = model.dictionaryInstallProgress {
                ProgressView(value: fraction)
                Text("正在导入词典… \(Int((fraction * 100).rounded()))%")
            } else {
                ProgressView()
                Text("正在导入词典…")
            }
        }
        .controlSize(.small)
        .font(.callout)
        .foregroundStyle(ReadleTheme.secondary)
    }

    private func install() async {
        let panel = NSOpenPanel()
        panel.message = "选择 ecdict.csv 或 stardict.db"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.commaSeparatedText, .database, UTType(filenameExtension: "db") ?? .data]
        guard await panel.begin() == .OK, let url = panel.url else { return }
        await model.installDictionary(from: url)
    }
}
