import Foundation

public enum VoiceLocale: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case british = "en-GB"
    case american = "en-US"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .british: "英音"
        case .american: "美音"
        }
    }
}

public enum SpeechSpeed: Double, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case slow = 0.75
    case normal = 1.0
    case fast = 1.25

    public var id: Double { rawValue }

    public var name: String {
        switch self {
        case .slow: "慢速"
        case .normal: "正常"
        case .fast: "快速"
        }
    }
}

/// What the desktop floating widget shows while the main window is closed.
public enum WidgetLayout: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case progress
    case tasks
    case knowledge

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .progress: "今日进度"
        case .tasks: "今日任务"
        case .knowledge: "知识卡片"
        }
    }
}

/// The single stored settings row. Defaults follow PRD §14.1 with the requested reading aids enabled.
public struct AppSettings: Codable, Sendable, Equatable, Hashable {
    public var dailyMinutes: DailyMinutesOption
    public var newWordsPerDay: Int
    public var reviewsPerDay: Int
    public var targetRetention: Double
    public var voiceLocale: VoiceLocale
    public var speechSpeed: SpeechSpeed
    /// Speak a word once when its card opens.
    public var autoSpeakOnTap: Bool
    /// Show sentence translations unfolded instead of folded.
    public var showTranslation: Bool
    /// Resume the next learning-path article when the app starts.
    public var dailyArticleEnabled: Bool
    /// Generate a memory aid when a word card has none.
    public var autoGenerateMnemonics: Bool
    /// Rewrite a news article after the learner opens it. Other sources still ask first.
    public var autoRewriteNews: Bool
    public var widgetEnabled: Bool
    public var widgetLayout: WidgetLayout

    public init(
        dailyMinutes: DailyMinutesOption = .standard,
        newWordsPerDay: Int = 10,
        reviewsPerDay: Int = 50,
        targetRetention: Double = 0.9,
        voiceLocale: VoiceLocale = .british,
        speechSpeed: SpeechSpeed = .normal,
        autoSpeakOnTap: Bool = true,
        showTranslation: Bool = true,
        dailyArticleEnabled: Bool = true,
        autoGenerateMnemonics: Bool = true,
        autoRewriteNews: Bool = true,
        widgetEnabled: Bool = false,
        widgetLayout: WidgetLayout = .progress
    ) {
        self.dailyMinutes = dailyMinutes
        self.newWordsPerDay = newWordsPerDay
        self.reviewsPerDay = reviewsPerDay
        self.targetRetention = targetRetention
        self.voiceLocale = voiceLocale
        self.speechSpeed = speechSpeed
        self.autoSpeakOnTap = autoSpeakOnTap
        self.showTranslation = showTranslation
        self.dailyArticleEnabled = dailyArticleEnabled
        self.autoGenerateMnemonics = autoGenerateMnemonics
        self.autoRewriteNews = autoRewriteNews
        self.widgetEnabled = widgetEnabled
        self.widgetLayout = widgetLayout
    }

    public static let `default` = AppSettings()
}
