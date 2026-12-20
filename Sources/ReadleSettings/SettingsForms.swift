import Foundation
import ReadleModel
import ReadleDesign

/// Accepts only a full web address: http or https, with a host.
enum WebAddress {
    static func httpURL(_ text: String) -> URL? {
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let url = URL(string: address),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            let host = url.host,
            !host.isEmpty
        else { return nil }
        return url
    }
}

/// The backend form as typed, before it is saved.
struct BackendDraft: Equatable {
    var address: String
    var modelName: String

    /// `saved` with the typed address and model, or the reason the form cannot be saved.
    func configuration(basedOn saved: LLMBackendConfiguration) -> Result<LLMBackendConfiguration, BackendDraftProblem> {
        guard let url = WebAddress.httpURL(address) else { return .failure(.address) }
        let name = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.modelName) }
        var configuration = saved
        configuration.baseURL = url
        configuration.model = name
        return .success(configuration)
    }

    /// True when the form differs from what is saved.
    func differs(from saved: LLMBackendConfiguration) -> Bool {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        return address != saved.baseURL.absoluteString || name != saved.model
    }
}

enum BackendDraftProblem: Error {
    case address
    case modelName

    var message: String {
        let defaults = LLMBackendConfiguration.localMagpie
        return switch self {
        case .address: "接口地址需要以 http:// 或 https:// 开头，例如 \(defaults.baseURL.absoluteString)"
        case .modelName: "请填写模型名称，例如 \(defaults.model)"
        }
    }
}

/// What the add-feed field holds.
enum FeedAddress: Equatable {
    case empty
    case valid(URL)
    case invalid
    case alreadySubscribed

    static func parse(_ text: String, subscribed: [URL]) -> FeedAddress {
        guard let url = WebAddress.httpURL(text) else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .empty : .invalid
        }
        return subscribed.contains(url) ? .alreadySubscribed : .valid(url)
    }

    var canSubmit: Bool {
        if case .valid = self { return true }
        return false
    }

    /// The sentence shown under the field while it cannot be submitted.
    var problem: String? {
        switch self {
        case .empty, .valid: nil
        case .invalid: "请输入以 http:// 或 https:// 开头的完整订阅地址。"
        case .alreadySubscribed: "这个订阅已经添加过了。"
        }
    }
}

enum ImportReport {
    /// What an import added. Rows the Mac already had are not counted.
    static func text(_ summary: ImportSummary) -> String {
        let parts: [String?] = [
            summary.words > 0 ? "\(summary.words) 个单词" : nil,
            summary.mnemonics > 0 ? "\(summary.mnemonics) 条助记" : nil,
            summary.reviewCards > 0 ? "\(summary.reviewCards) 张复习卡" : nil,
            summary.grammarNodes > 0 ? "\(summary.grammarNodes) 个语法知识点" : nil,
            summary.studyDays > 0 ? "\(summary.studyDays) 条学习记录" : nil,
            summary.vocabularyEstimates > 0 ? "\(summary.vocabularyEstimates) 条词汇量记录" : nil,
        ]
        let added = parts.compactMap { $0 }
        return added.isEmpty ? "这份备份里的内容本机都已经有啦，没有新增。" : "已合并 " + added.joined(separator: "、") + "。"
    }
}
