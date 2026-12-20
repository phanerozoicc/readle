import ReadleDesign
import ReadleModel
import SwiftUI

@MainActor
struct FeedSettings: View {
    private let model: ReadleAppModel
    @State private var address = ""
    @State private var isAdding = false
    /// The headline being fetched, so only one article opens at a time.
    @State private var openingHeadlineID: Int64?

    init(model: ReadleAppModel) {
        self.model = model
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("订阅源") {
                if model.feeds.isEmpty {
                    Text("还没有订阅。把新闻源的 RSS 地址粘贴到下面。")
                        .foregroundStyle(ReadleTheme.secondary)
                }
                ForEach(model.feeds) { feed in
                    feedRow(feed)
                }
                addField
                refreshRow
            }

            SettingsGroup("文章处理") {
                ToggleRow("自动改写新闻", detail: "打开新闻时改写到当前水平。学习路径和导入的文章仍需手动确认。", isOn: model.setting(\.autoRewriteNews))
            }
            .padding(.top, ReadleSpacing.xl)

            SettingsGroup("新闻收件箱") {
                Text("只保存标题和链接。点开一条，才会抓取这篇文章的正文并加入资料库。")
                    .foregroundStyle(ReadleTheme.secondary)
                if model.newsInbox.isEmpty {
                    Text(inboxHint)
                        .foregroundStyle(ReadleTheme.secondary)
                }
                ForEach(model.newsInbox) { headline in
                    HeadlineRow(
                        headline: headline,
                        isSaved: model.savedHeadlineURLs.contains(headline.url.absoluteString),
                        isOpening: openingHeadlineID == headline.id,
                        action: { Task { await open(headline) } }
                    )
                    .disabled(openingHeadlineID != nil)
                }
            }
            .padding(.top, ReadleSpacing.xl)
        }
    }

    private var inboxHint: String {
        model.feeds.isEmpty ? "订阅后点「立即刷新」，标题会出现在这里。" : "还没有标题。点「立即刷新」拉取最新标题。"
    }

    private func feedRow(_ feed: Feed) -> some View {
        SettingRow {
            VStack(alignment: .leading, spacing: 3) {
                Text(feed.title)
                    .foregroundStyle(ReadleTheme.ink)
                    .lineLimit(1)
                Text(feed.url.host() ?? feed.url.absoluteString)
                    .font(.caption)
                    .foregroundStyle(ReadleTheme.muted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
        } control: {
            HStack(spacing: ReadleSpacing.s) {
                Toggle("启用订阅 \(feed.title)", isOn: isEnabled(feed))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                IconButton("trash", label: "移除订阅 \(feed.title)") {
                    Task { await model.removeFeed(feed) }
                }
            }
        }
    }

    /// Reads the live list, so the switch follows the model once the change is stored.
    private func isEnabled(_ feed: Feed) -> Binding<Bool> {
        Binding(
            get: { @MainActor in model.feeds.first { $0.id == feed.id }?.isEnabled ?? feed.isEnabled },
            set: { @MainActor on in Task { await model.setFeed(feed, isEnabled: on) } }
        )
    }

    private var addField: some View {
        let parsed = FeedAddress.parse(address, subscribed: model.feeds.map(\.url))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: ReadleSpacing.s) {
                TextField("RSS 地址", text: $address, prompt: Text("粘贴新闻源的 RSS 地址"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await add() } }
                PrimaryPillButton("添加", systemImage: "plus") { Task { await add() } }
                    .disabled(!parsed.canSubmit || isAdding)
                if isAdding {
                    ProgressView().controlSize(.small)
                }
            }
            if let problem = parsed.problem {
                Label(problem, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
            }
        }
    }

    private var refreshRow: some View {
        HStack(spacing: ReadleSpacing.s) {
            SecondaryPillButton("立即刷新", systemImage: "arrow.clockwise") {
                Task { await model.refreshFeeds() }
            }
            .disabled(model.feeds.isEmpty || model.isRefreshingFeeds)
            if model.isRefreshingFeeds {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在刷新…")
                }
            } else if let result = model.lastFeedRefresh {
                Text("\(result.date.formatted(date: .omitted, time: .shortened))刷新了 \(result.feeds) 个订阅，新增 \(result.newHeadlines) 条标题。")
            }
        }
        .font(.callout)
        .foregroundStyle(ReadleTheme.secondary)
        .padding(.top, ReadleSpacing.xs)
    }

    private func add() async {
        guard case .valid(let url) = FeedAddress.parse(address, subscribed: model.feeds.map(\.url)) else { return }
        isAdding = true
        await model.addFeed(url: url)
        isAdding = false
        if model.feeds.contains(where: { $0.url == url }) {
            address = ""
        }
    }

    private func open(_ headline: FeedHeadline) async {
        openingHeadlineID = headline.id
        await model.openHeadline(headline)
        openingHeadlineID = nil
    }
}

/// One inbox headline. The whole row opens the article.
private struct HeadlineRow: View {
    let headline: FeedHeadline
    let isSaved: Bool
    let isOpening: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: ReadleSpacing.s) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline.title)
                        .foregroundStyle(ReadleTheme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(ReadleTheme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if isOpening {
                    ProgressView().controlSize(.small)
                } else if isSaved {
                    Badge("已在资料库", systemImage: "checkmark", style: .success)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ReadleTheme.muted)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: ReadleRadius.row))
        }
        .buttonStyle(ReadlePressStyle(shape: AnyShape(RoundedRectangle(cornerRadius: ReadleRadius.row))))
        .pointerStyle(.link)
        .accessibilityHint("打开这篇文章")
    }

    private var subtitle: String {
        [headline.url.host(), headline.publishedAt.map { $0.formatted(.dateTime.month().day()) }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}
