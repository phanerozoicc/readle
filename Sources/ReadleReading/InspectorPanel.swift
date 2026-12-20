import SwiftUI
import ReadleModel
import ReadleDesign

/// The explanation panel beside the article. It is open exactly while a word or sentence is selected.
@MainActor
struct InspectorPanel: View {
    let model: ReadleAppModel
    let onShadowing: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                PillSegmentedControl(InspectorTab.allCases, selection: tabBinding, label: \.name)
                IconButton("xmark", label: "关闭讲解", style: .circular) { model.clearSelection() }
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 10)

            ScrollView {
                panel
                    .padding(.horizontal, 21)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }

            footer
        }
        .frame(maxHeight: .infinity)
        .readlePanel()
    }

    private var tabBinding: Binding<InspectorTab> {
        Binding(
            get: { model.inspectorTab },
            set: { tab in Task { await model.setInspectorTab(tab) } }
        )
    }

    @ViewBuilder
    private var panel: some View {
        switch model.inspectorTab {
        case .word:
            if let wordPanel = model.wordPanel {
                if wordPanel.showsPhrase, let phrase = wordPanel.phrase {
                    PhraseCardView(model: model, card: phrase)
                } else {
                    WordCardView(model: model, card: wordPanel.word)
                }
            } else {
                ProgressView("正在查词…")
            }
        case .sentence:
            if let sentencePanel = model.sentencePanel {
                SentenceCardView(model: model, panel: sentencePanel, onShadowing: onShadowing)
            } else {
                ProgressView("正在拆解这句话…")
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch model.inspectorTab {
        case .word:
            if let wordPanel = model.wordPanel {
                if wordPanel.showsPhrase, let phrase = wordPanel.phrase {
                    PhraseCardView(model: model, card: phrase).actions
                } else {
                    WordCardView(model: model, card: wordPanel.word).actions
                }
            }
        case .sentence:
            PrimaryPillButton(model.isSentenceMode ? "回到整篇阅读" : "进入句子模式", systemImage: "list.bullet", fillsWidth: true) {
                toggleSentenceMode()
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 12)
            .overlay(alignment: .top) {
                Rectangle().fill(ReadleTheme.separator).frame(height: 1)
            }
        }
    }

    private func toggleSentenceMode() {
        if model.isSentenceMode {
            model.exitSentenceMode()
        } else {
            let index = model.selection?.sentenceIndex ?? model.currentSentenceIndex
            Task { await model.enterSentenceMode(at: index) }
        }
    }
}
