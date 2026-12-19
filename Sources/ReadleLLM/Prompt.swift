import Foundation

/// The rules every prompt carries, from the PRD's hard constraints on model output.
enum Prompt {
    static let learner = """
    你是 Readle 的英语精读讲解助手。学习者是母语为简体中文的成年英语初学者：词汇量很小，不懂任何语法术语，连“谓语”是什么都不知道。
    每次回答都必须遵守：
    1. 先大白话，后术语。禁止预设学习者懂任何术语；每个语法术语第一次出现时，紧跟一句括号里的大白话解释，例如：谓语（就是“做了什么”那部分，通常是动词）。
    2. 讲解用简体中文。引用英文时照抄原文，不改写。
    3. 词义以词典为准：给了词典义项时，只能从中选择，不得改写、补充或发明释义。
    4. 语气友好、不评判、不羞辱学习者。拿不准的地方直接说“大概率是”，不装确定。
    5. 只输出一个 JSON 对象，不要 Markdown、代码块或 JSON 之外的任何文字。
    """

    static func system(_ task: String) -> LLMMessage {
        .system(learner + "\n\n" + task)
    }

    static func list(_ items: [String]) -> String {
        items.isEmpty ? "（无）" : items.map { "- \($0)" }.joined(separator: "\n")
    }
}
