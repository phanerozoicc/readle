import ReadleDesign
import ReadleModel
import SwiftUI

@MainActor
struct ModelSettings: View {
    private static let fieldWidth: CGFloat = 280

    private let model: ReadleAppModel
    @State private var draft: BackendDraft
    /// Typed but unsaved. The saved key is never shown.
    @State private var apiKey: String
    @State private var showsProblem = false

    init(model: ReadleAppModel) {
        self.model = model
        _draft = State(initialValue: BackendDraft(address: model.backend.baseURL.absoluteString, modelName: model.backend.model))
        _apiKey = State(initialValue: "")
    }

    var body: some View {
        let backend = model.backend
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("语言模型") {
                ToggleRow("启用语言模型", detail: "生成大白话讲解、助记、翻译和文章改写。", isOn: isEnabled)
                if !backend.isEnabled {
                    Text("已关闭：点词只有词典释义，句子没有翻译和拆解，也不会发送任何内容。")
                        .foregroundStyle(ReadleTheme.muted)
                }
            }

            SettingsGroup("连接") {
                field("接口地址", text: $draft.address, prompt: Self.defaults.baseURL.absoluteString)
                field("模型名称", text: $draft.modelName, prompt: Self.defaults.model)
                keyRow
                if showsProblem, case .failure(let problem) = draft.configuration(basedOn: backend) {
                    Label(problem.message, systemImage: "exclamationmark.circle")
                        .foregroundStyle(ReadleTheme.secondary)
                }
                HStack(spacing: ReadleSpacing.s) {
                    PrimaryPillButton("保存") { save() }
                        .disabled(!isDirty)
                    SecondaryPillButton("测试连接", action: test)
                        .disabled(!backend.isEnabled || model.backendCheck == .checking)
                    Spacer(minLength: 0)
                    TextLinkButton("恢复默认", tint: ReadleTheme.secondary, action: restoreDefaults)
                }
                checkResult
            }
            .disabled(!backend.isEnabled)
            .padding(.top, ReadleSpacing.xl)

            SettingsGroup("什么时候发送内容", systemImage: "lock") {
                Text("讲解、助记和翻译只发送当前这个词或这句话，复述点评发送你写下的句子。整篇文章只在你确认改写，或打开已启用自动改写的新闻时才发送。")
                    .foregroundStyle(ReadleTheme.secondary)
            }
            .padding(.top, ReadleSpacing.xl)
        }
    }

    private static var defaults: LLMBackendConfiguration { .localMagpie }

    private var isEnabled: Binding<Bool> {
        Binding(
            get: { @MainActor in model.backend.isEnabled },
            set: { @MainActor enabled in
                var backend = model.backend
                backend.isEnabled = enabled
                do {
                    try model.updateBackend(backend, apiKey: nil)
                } catch {
                    model.toast = error.localizedDescription
                }
            }
        )
    }

    private var isDirty: Bool {
        draft.differs(from: model.backend) || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func field(_ title: String, text: Binding<String>, prompt: String) -> some View {
        SettingRow(title) {
            TextField(title, text: text, prompt: Text(prompt))
                .textFieldStyle(.roundedBorder)
                .frame(width: Self.fieldWidth)
                .onSubmit { save() }
        }
    }

    private var keyRow: some View {
        SettingRow("API 密钥", detail: "保存在 macOS 钥匙串，不进数据库和配置文件。") {
            HStack(spacing: ReadleSpacing.s) {
                SecureField(
                    "API 密钥",
                    text: $apiKey,
                    prompt: Text(model.hasAPIKey ? "已保存，留空则不修改" : "不需要密钥时留空")
                )
                .textFieldStyle(.roundedBorder)
                .frame(width: Self.fieldWidth - (model.hasAPIKey ? 62 : 0))
                if model.hasAPIKey {
                    TextLinkButton("删除", tint: ReadleTheme.secondary, action: deleteKey)
                }
            }
        }
    }

    @ViewBuilder
    private var checkResult: some View {
        switch model.backendCheck {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: ReadleSpacing.s) {
                ProgressView().controlSize(.small)
                Text("正在连接…")
            }
            .font(.callout)
            .foregroundStyle(ReadleTheme.secondary)
        case .ok(let modelTag):
            Label("连接成功，模型 \(modelTag)", systemImage: "checkmark.circle")
                .font(.callout)
                .foregroundStyle(ReadleTheme.success)
        case .failed(let message):
            HStack(spacing: ReadleSpacing.s) {
                Label(message, systemImage: "exclamationmark.triangle")
                TextLinkButton("重试", action: test)
            }
            .font(.callout)
            .foregroundStyle(ReadleTheme.secondary)
        }
    }

    /// Saves the form. Returns false while it cannot be saved.
    @discardableResult
    private func save() -> Bool {
        switch draft.configuration(basedOn: model.backend) {
        case .failure:
            showsProblem = true
            return false
        case .success(let configuration):
            let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                try model.updateBackend(configuration, apiKey: key.isEmpty ? nil : key)
                apiKey = ""
                showsProblem = false
                model.toast = "已保存语言模型设置"
                return true
            } catch {
                model.toast = error.localizedDescription
                return false
            }
        }
    }

    /// Tests what is on screen, so unsaved edits are saved first.
    private func test() {
        guard !isDirty || save() else { return }
        Task { await model.testBackend() }
    }

    private func deleteKey() {
        do {
            try model.deleteAPIKey()
            model.toast = "已删除 API 密钥"
        } catch {
            model.toast = error.localizedDescription
        }
    }

    private func restoreDefaults() {
        draft.address = Self.defaults.baseURL.absoluteString
        draft.modelName = Self.defaults.model
    }
}
