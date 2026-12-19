import AppKit
import ImageIO
import SwiftUI
import Testing

@testable import ReadleDesign

enum Appearance: String, CaseIterable {
    case light
    case dark

    var colorScheme: ColorScheme {
        self == .dark ? .dark : .light
    }
}

enum SnapshotError: Error {
    case renderFailed(String)
    case encodeFailed(String)
    case unreadablePNG(URL)
    case rasterFailed(URL)
}

/// One rendered PNG: its file on disk and its sRGB pixels.
struct SnapshotImage {
    let url: URL
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(url: URL, raster: (width: Int, height: Int, bytes: [UInt8])) {
        self.url = url
        width = raster.width
        height = raster.height
        bytes = raster.bytes
    }

    func color(x: Int, y: Int) -> (red: Int, green: Int, blue: Int) {
        let offset = (y * width + x) * 4
        return (Int(bytes[offset]), Int(bytes[offset + 1]), Int(bytes[offset + 2]))
    }

    /// Share of pixels that differ from the top-left corner by more than `tolerance` in any channel.
    func foregroundRatio(tolerance: Int = 12) -> Double {
        let background = color(x: 0, y: 0)
        var foreground = 0
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            if abs(Int(bytes[offset]) - background.red) > tolerance
                || abs(Int(bytes[offset + 1]) - background.green) > tolerance
                || abs(Int(bytes[offset + 2]) - background.blue) > tolerance {
                foreground += 1
            }
        }
        return Double(foreground) / Double(width * height)
    }
}

@MainActor
enum Snapshot {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Snapshots/Design", isDirectory: true)

    @discardableResult
    static func render<V: View>(_ name: String, _ appearance: Appearance, width: CGFloat = 280, @ViewBuilder content: () -> V) throws -> SnapshotImage {
        // ImageRenderer cannot capture the glass layer, so glass controls are drawn in their opaque fallback.
        let renderer = ImageRenderer(content: content()
            .frame(width: width)
            .padding(ReadleSpacing.xl)
            .background(ReadleTheme.paper)
            .environment(\.colorScheme, appearance.colorScheme)
            .environment(\.readleGlassStyle, .opaque))
        renderer.scale = 2
        renderer.isOpaque = true
        guard let rendered = renderer.cgImage else { throw SnapshotError.renderFailed(name) }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name)-\(appearance.rawValue).png")
        guard let png = NSBitmapImageRep(cgImage: rendered).representation(using: .png, properties: [:]) else {
            throw SnapshotError.encodeFailed(name)
        }
        try png.write(to: url, options: .atomic)
        return SnapshotImage(url: url, raster: try reload(url))
    }

    /// The PNG must exist, be decodable, sit on the `paper` color of its appearance, and draw something other than that background.
    static func expectVisible(_ image: SnapshotImage, appearance: Appearance, name: String) {
        let background = image.color(x: 0, y: 0)
        #expect(image.width > 0 && image.height > 0, "\(name) has pixels")
        switch appearance {
        case .light:
            #expect(background.red >= 250 && background.green >= 250 && background.blue >= 250, "\(name) sits on light paper")
        case .dark:
            #expect(background.red <= 45 && background.green <= 45 && background.blue <= 45, "\(name) sits on dark paper")
        }
        #expect(image.foregroundRatio() >= 0.005, "\(name) draws content")
    }

    private static func reload(_ url: URL) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw SnapshotError.unreadablePNG(url)
        }
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { throw SnapshotError.rasterFailed(url) }
        return (image.width, image.height, bytes)
    }
}

@Suite("Design snapshots")
struct SnapshotTests {
    static let paperWidth: CGFloat = 266

    @Test(arguments: Appearance.allCases)
    @MainActor
    func sidebarItem(_ appearance: Appearance) throws {
        let image = try Snapshot.render("SidebarItem", appearance, width: 190) {
            VStack(spacing: 2) {
                SidebarSectionLabel("资料库")
                SidebarItem("今日学习", systemImage: "calendar", isSelected: true) {}
                SidebarItem("我的文章", systemImage: "books.vertical", count: 1) {}
                SidebarItem("词汇复习", systemImage: "rectangle.stack", count: 12) {}
                SidebarItem("语法地图", systemImage: "point.3.connected.trianglepath.dotted") {}
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "SidebarItem")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func pillSegmentedControl(_ appearance: Appearance) throws {
        let image = try Snapshot.render("PillSegmentedControl", appearance, width: 300) {
            VStack(alignment: .leading, spacing: 16) {
                PillSegmentedControl(["适合我", "难一点", "原文来源"], selection: .constant("难一点"))
                PillSegmentedControl(["词汇", "句子"], selection: .constant("句子"))
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "PillSegmentedControl")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func iconButton(_ appearance: Appearance) throws {
        let image = try Snapshot.render("IconButton", appearance, width: 160) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    IconButton("sidebar.leading", label: "显示或隐藏侧栏") {}
                    IconButton("line.3.horizontal", label: "切换句子模式", isActive: true) {}
                    IconButton("sidebar.trailing", label: "显示或隐藏讲解") {}
                }
                HStack(spacing: 8) {
                    IconButton("sidebar.leading", label: "显示或隐藏侧栏", style: .circular) {}
                    IconButton("line.3.horizontal", label: "切换句子模式", style: .circular, isActive: true) {}
                    IconButton("sidebar.trailing", label: "显示或隐藏讲解", style: .circular) {}
                }
                IconButton("bookmark", label: "收藏文章", action: {}).disabled(true)
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "IconButton")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func pillButtons(_ appearance: Appearance) throws {
        let image = try Snapshot.render("PillButtons", appearance, width: 220) {
            VStack(spacing: 10) {
                PrimaryPillButton("继续阅读") {}
                PrimaryPillButton("加入复习", systemImage: "plus") {}
                PrimaryPillButton("已加入复习", systemImage: "checkmark", isEmphasized: false) {}
                SecondaryPillButton("开始复习") {}
                SecondaryPillButton("播放句子", systemImage: "speaker.wave.2") {}
                PrimaryPillButton("已停用", action: {}).disabled(true)
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "PillButtons")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func textLinkButton(_ appearance: Appearance) throws {
        let image = try Snapshot.render("TextLinkButton", appearance, width: 240) {
            VStack(alignment: .leading, spacing: 8) {
                TextLinkButton("看翻译") {}
                TextLinkButton("听这句", systemImage: "speaker.wave.2") {}
                TextLinkButton("查看整句拆解", systemImage: "arrow.right") {}
                TextLinkButton("我认识这个词", tint: ReadleTheme.secondary) {}
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "TextLinkButton")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func cardSection(_ appearance: Appearance) throws {
        let image = try Snapshot.render("CardSection", appearance, width: SnapshotTests.paperWidth) {
            VStack(alignment: .leading, spacing: 0) {
                Text("swallow").font(.system(size: 29, weight: .semibold))
                CardSection("语境") {
                    Text("A patient can swallow it like food.")
                        .font(ReadleTheme.readingFont(size: 17))
                }
                .padding(.top, 20)
                CardSection("记忆技巧", systemImage: "lightbulb") {
                    Text("想象一只燕子飞过来，一口吞下小虫。")
                }
                .padding(.top, 20)
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "CardSection")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func foldout(_ appearance: Appearance) throws {
        let image = try Snapshot.render("Foldout", appearance, width: SnapshotTests.paperWidth) {
            VStack(alignment: .leading, spacing: 18) {
                Foldout("我想看看中文意思") {
                    Text("病人可以像吃食物一样把它吞下。")
                }
                Foldout("其他常见用法", initiallyExpanded: true) {
                    Text("作名词时可表示“燕子”或“一次吞咽”。它们不是本句的意思。")
                }
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "Foldout")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func progressRing(_ appearance: Appearance) throws {
        let image = try Snapshot.render("ProgressRing", appearance, width: 160) {
            HStack(spacing: 20) {
                ProgressRing(progress: 0)
                ProgressRing(progress: 0.52)
                ProgressRing(progress: 1)
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "ProgressRing")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func badge(_ appearance: Appearance) throws {
        let image = try Snapshot.render("Badge", appearance, width: 240) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Badge("骨架期", systemImage: "leaf", style: .plain)
                    Badge("n.")
                    Badge("2 待复习")
                }
                Badge("情态动词 · can + 动词原形", style: .accent)
                Badge("已掌握", systemImage: "checkmark", style: .success)
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "Badge")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func emptyState(_ appearance: Appearance) throws {
        let image = try Snapshot.render("EmptyState", appearance, width: 300) {
            EmptyState(
                systemImage: "leaf",
                message: "目前没有待复习的词。\n读到想记住的单词时，点“加入复习”。",
                actionTitle: "继续阅读",
                action: {}
            )
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "EmptyState")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func toast(_ appearance: Appearance) throws {
        let image = try Snapshot.render("Toast", appearance, width: 320) {
            VStack(spacing: 40) {
                Toast("已加入复习")
                Color.clear.frame(height: 60).readleToast(.constant("浏览器未允许保存，本次选择仅在当前页面有效。"))
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "Toast")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func wordCard(_ appearance: Appearance) throws {
        let card = WordCardLayout(
            headword: "swallow",
            phonetic: "/ˈswɒləʊ/",
            partOfSpeech: "v.",
            meaning: "吞下，咽下",
            plainMeaning: "一个动作：让食物或别的东西经过喉咙进入身体。",
            context: "A patient can swallow it like food.",
            contextHighlight: "swallow",
            contextTranslation: "病人可以像吃食物一样把它吞下。",
            mnemonic: "swallow 也可以指“燕子”。想象一只燕子飞过来，一口吞下小虫，把两个意思连在一起记。",
            mnemonicNote: "记忆联想，不是词源解释",
            relatedForms: [
                .init(form: "swallowed", meaning: "过去式 · 吞下了"),
                .init(form: "swallowing", meaning: "现在分词 · 正在吞咽"),
            ],
            otherMeanings: "作名词时可表示“燕子”或“一次吞咽”。它们不是本句的意思。",
            isInReview: false,
            isKnown: false,
            onSpeak: {},
            onToggleReview: {},
            onMarkKnown: {},
            onShowSentence: {}
        )
        let image = try Snapshot.render("WordCardLayout", appearance, width: SnapshotTests.paperWidth) {
            VStack(spacing: 0) {
                card.padding(.horizontal, 21)
                card.actions
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "WordCardLayout")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func wordCardAfterSaving(_ appearance: Appearance) throws {
        let card = WordCardLayout(
            headword: "thin",
            partOfSpeech: "adj.",
            meaning: "细的，薄的",
            context: "The noodle is very thin, only one millimeter wide.",
            contextHighlight: "thin",
            isInReview: true,
            isKnown: true,
            onSpeak: {},
            onToggleReview: {},
            onMarkKnown: {}
        )
        let image = try Snapshot.render("WordCardLayout-saved", appearance, width: SnapshotTests.paperWidth) {
            VStack(spacing: 0) {
                card.padding(.horizontal, 21)
                card.actions
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "WordCardLayout-saved")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func sentenceCard(_ appearance: Appearance) throws {
        let image = try Snapshot.render("SentenceCardLayout", appearance, width: SnapshotTests.paperWidth) {
            SentenceCardLayout(
                sentence: "A patient can swallow it like food.",
                translation: "病人可以像吃食物一样把它吞下。",
                parts: [
                    .init(plain: "谁", term: "主语", text: "A patient"),
                    .init(plain: "能做什么", term: "谓语", text: "can swallow"),
                    .init(plain: "吞下什么", term: "宾语", text: "it"),
                    .init(plain: "怎样吞", term: "状语", text: "like food"),
                ],
                explanation: "can 表示“能、可以”，后面用动作原形 swallow。like food 是“像食物一样”，补充说明吞下的方式。",
                grammar: "情态动词 · can + 动词原形",
                actions: [
                    .init("听这句", systemImage: "speaker.wave.2", action: {}),
                    .init("跟读", systemImage: "headphones", action: {}),
                ]
            )
            .padding(.horizontal, 21)
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "SentenceCardLayout")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func sentenceCardWithoutBreakdown(_ appearance: Appearance) throws {
        let image = try Snapshot.render("SentenceCardLayout-translation-only", appearance, width: SnapshotTests.paperWidth) {
            SentenceCardLayout(
                sentence: "The team tested it in animals, but it is not ready for people yet.",
                translation: "团队已经在动物身上测试过，但它还不能用于人。",
                actions: [.init("听这句", systemImage: "speaker.wave.2", action: {})]
            )
            .padding(.horizontal, 21)
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "SentenceCardLayout-translation-only")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func playerPill(_ appearance: Appearance) throws {
        let image = try Snapshot.render("PlayerPill", appearance, width: 500) {
            VStack(spacing: 16) {
                PlayerPill(
                    isPlaying: false,
                    voiceLabel: "英音朗读",
                    detail: "系统语音 · 逐句播放",
                    rateLabel: "1.0×",
                    onTogglePlay: {},
                    onChangeRate: {},
                    actions: [
                        .init("跟读", systemImage: "headphones", action: {}),
                        .init("听写", systemImage: "pencil", action: {}),
                    ]
                )
                PlayerPill(
                    isPlaying: true,
                    voiceLabel: "美音朗读",
                    detail: "第 3 句 · 共 9 句",
                    rateLabel: "0.75×",
                    onTogglePlay: {},
                    onChangeRate: {}
                )
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "PlayerPill")
    }

    @Test(arguments: Appearance.allCases)
    @MainActor
    func surfaces(_ appearance: Appearance) throws {
        let image = try Snapshot.render("Surfaces", appearance, width: 300) {
            VStack(spacing: 16) {
                Text("适合我")
                    .font(.subheadline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .readleGlass()
                Text("适合我")
                    .font(.subheadline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .readleGlass(in: RoundedRectangle(cornerRadius: ReadleRadius.row))
                Text("阅读页")
                    .padding()
                    .frame(maxWidth: .infinity)
                    .readlePanel(ReadleTheme.paper, outline: nil)
                Text("讲解面板")
                    .padding()
                    .frame(maxWidth: .infinity)
                    .readlePanel()
            }
        }
        Snapshot.expectVisible(image, appearance: appearance, name: "Surfaces")
    }
}

@Suite("Reading size")
struct ReadingSizeTests {
    @Test
    func stepsRunFromSeventeenToTwentySeven() {
        #expect(ReadingSize.allCases.map(\.rawValue) == Array(17...27))
        #expect(ReadingSize(rawValue: 16) == nil)
        #expect(ReadingSize(rawValue: 28) == nil)
    }

    @Test
    func standardSizeIsTwentyOne() {
        #expect(ReadingSize.standard.rawValue == 21)
        #expect(ReadingSize.standard.label == "21 pt")
    }

    @Test
    func smallerAndLargerStopAtTheEnds() {
        #expect(ReadingSize.standard.smaller?.rawValue == 20)
        #expect(ReadingSize.standard.larger?.rawValue == 22)
        #expect(ReadingSize(rawValue: 27)?.larger == nil)
        #expect(ReadingSize(rawValue: 17)?.smaller == nil)
    }

    @Test
    func clampingKeepsStoredSizesInsideTheRange() {
        #expect(ReadingSize(clamping: 40) == ReadingSize(rawValue: 27))
        #expect(ReadingSize(clamping: 9) == ReadingSize(rawValue: 17))
        #expect(ReadingSize(clamping: 21) == ReadingSize.standard)
    }
}

@Suite("Adaptive theme")
struct ReadleThemeTests {
    @Test(arguments: Appearance.allCases)
    @MainActor
    func colorsFollowTheColorScheme(_ appearance: Appearance) {
        var environment = EnvironmentValues()
        environment.colorScheme = appearance.colorScheme
        let ink = ReadleTheme.ink.resolve(in: environment)
        let paper = ReadleTheme.paper.resolve(in: environment)
        let accent = ReadleTheme.accent.resolve(in: environment)
        switch appearance {
        case .light:
            #expect(ink.red < 0.2 && ink.green < 0.2 && ink.blue < 0.2)
            #expect(paper.red > 0.9 && paper.green > 0.9 && paper.blue > 0.9)
        case .dark:
            #expect(ink.red > 0.8 && ink.green > 0.8 && ink.blue > 0.8)
            #expect(paper.red < 0.3 && paper.green < 0.3 && paper.blue < 0.3)
        }
        #expect(accent.blue > accent.red && accent.blue > accent.green)
    }
}
