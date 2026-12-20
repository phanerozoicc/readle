import AppKit
import ReadleDesign
import ReadleModel
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct DataSettings: View {
    private let model: ReadleAppModel
    /// What the last import added.
    @State private var importReport: String?

    init(model: ReadleAppModel) {
        self.model = model
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("本地存储") {
                Text("文章、单词、复习记录、助记和学习时长都保存在这台 Mac 的本地数据库里。只有使用语言模型功能时，相关文本才会发往你配置的服务。")
                    .foregroundStyle(ReadleTheme.secondary)
            }

            SettingsGroup("备份") {
                Text("导出的 JSON 包含单词、复习进度、助记和学习记录，换一台 Mac 时可以导入。文章正文不在备份里。")
                    .foregroundStyle(ReadleTheme.secondary)
                HStack(spacing: ReadleSpacing.s) {
                    SecondaryPillButton("导出 JSON…", systemImage: "square.and.arrow.up") {
                        Task { await export() }
                    }
                    SecondaryPillButton("导入 JSON…", systemImage: "square.and.arrow.down") {
                        Task { await importFile() }
                    }
                }
                if let importReport {
                    Label(importReport, systemImage: "checkmark.circle")
                        .foregroundStyle(ReadleTheme.ink)
                }
            }
            .padding(.top, ReadleSpacing.xl)
        }
    }

    private func export() async {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Readle 备份.json"
        panel.message = "导出单词、复习进度、助记和学习记录"
        guard await panel.begin() == .OK, let url = panel.url else { return }
        let data: Data
        do {
            data = try await model.exportBackup()
        } catch {
            model.toast = error.localizedDescription
            return
        }
        do {
            try await Self.write(data, to: url)
            model.toast = "已导出到 \(url.lastPathComponent)"
        } catch {
            model.toast = "无法写入 \(url.lastPathComponent)，换一个位置再试。"
        }
    }

    private func importFile() async {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "选择以前导出的 Readle 备份"
        guard await panel.begin() == .OK, let url = panel.url else { return }
        let data: Data
        do {
            data = try await Self.read(url)
        } catch {
            model.toast = "无法读取 \(url.lastPathComponent)。"
            return
        }
        do {
            importReport = ImportReport.text(try await model.importBackup(data))
        } catch {
            importReport = nil
            model.toast = error.localizedDescription
        }
    }

    /// File access runs off the main actor, so a large backup does not freeze the window.
    private static func read(_ url: URL) async throws -> Data {
        try await Task.detached(priority: .userInitiated) { try Data(contentsOf: url) }.value
    }

    private static func write(_ data: Data, to url: URL) async throws {
        try await Task.detached(priority: .userInitiated) { try data.write(to: url, options: .atomic) }.value
    }
}
