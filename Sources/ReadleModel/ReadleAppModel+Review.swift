import ReadleCore
import ReadleScheduler

// MARK: - Review (PRD §4.1 E)

extension ReadleAppModel {
    /// Today's due cards, then new cards, within the daily limits of the settings.
    public func startReview() async {
        do {
            let queue = try await store.reviews.queue(newLimit: settings.newWordsPerDay, dueLimit: settings.reviewsPerDay, at: now)
            let cards = queue.dueCards + queue.newCards
            guard !cards.isEmpty else {
                toast = "今天没有要复习的内容"
                await refreshDaily()
                return
            }
            var items: [ReviewItem] = []
            for (position, card) in cards.enumerated() {
                items.append(await makeReviewItem(for: card, position: position))
            }
            review = ReviewSession(items: items)
            await presentReviewItem()
        } catch {
            fail(error)
        }
    }

    /// Saves the selected source sentence as a listening-recall item for sentence review.
    public func addCurrentSentenceToReview() async {
        guard let panel = sentencePanel, let article = currentArticle else { return }
        do {
            _ = try await store.reviews.addCard(
                kind: .sentence, key: panel.sentence, sentence: panel.sentence, articleID: article.id, at: now
            )
            toast = "已加入句子复习"
            await refreshDaily()
        } catch {
            fail(error)
        }
    }

    /// 先想后看: the answer and the dictionary meaning appear, then the grade buttons.
    public func revealAnswer() {
        guard review?.current != nil else { return }
        review?.isRevealed = true
    }

    /// Schedules the current review item. Passing word cards can move their words to mastered.
    public func grade(_ grade: ReviewGrade) async {
        guard var session = review, session.isRevealed, let item = session.current else { return }
        do {
            _ = try await store.reviews.grade(grade, card: item.id, using: scheduler, at: now)
        } catch {
            fail(error)
            return
        }
        session.advance(grade: grade)
        if session.current == nil {
            let remaining = (try? await store.reviews.queue(newLimit: 0, dueLimit: settings.reviewsPerDay, at: now).dueCards.count) ?? 0
            session.finish(remainingDue: remaining)
            review = session
            toast = "复习完成：\(session.answered) 个项目"
        } else {
            review = session
            await presentReviewItem()
        }
        await refreshMarks()
        await refreshProgress()
    }

    /// Hears the current listening card again.
    public func replayReviewAudio() async {
        guard let item = review?.current else { return }
        applySpeechSettings()
        follow(speech.speak(item.key, from: 0), scope: .review, onFinish: nil)
    }

    public func closeReview() {
        stopListening()
        review = nil
    }

    private func presentReviewItem() async {
        guard let item = review?.current else { return }
        if item.form == .listening {
            await replayReviewAudio()
        }
    }

    /// Word and phrase cards use context/listening/recall prompts; sentence cards use listening recall.
    func makeReviewItem(for card: ReviewCard, position: Int) async -> ReviewItem {
        if card.kind == .sentence {
            let translation = ((try? await store.breakdowns.cached(sentence: card.sourceSentence, modelTag: modelTag)) ?? nil)?.translation
            return ReviewItem(
                id: card.id,
                kind: .sentence,
                key: card.key,
                form: .listening,
                prompt: "",
                answer: card.key,
                meaning: nil,
                sentence: card.sourceSentence,
                translation: translation,
                isNew: card.isNew
            )
        }
        let match = (try? await dictionary?.lookup(card.key)) ?? nil
        let forms = [card.key] + (dictionary?.inflectedForms(of: card.key) ?? [])
        let blanked = TextBlanking.blank(forms, in: card.contextSentence)
        let form: ReviewForm = blanked == nil ? .recall : (position % 3 == 2 ? .listening : .context)
        let translation = ((try? await store.breakdowns.cached(sentence: card.sourceSentence, modelTag: modelTag)) ?? nil)?.translation
        return ReviewItem(
            id: card.id,
            kind: card.kind,
            key: card.key,
            form: form,
            prompt: form == .context ? (blanked?.prompt ?? card.contextSentence) : (form == .recall ? card.key : ""),
            answer: blanked?.answer ?? card.key,
            meaning: match.flatMap { Self.meaning(of: $0.entry) },
            sentence: card.sourceSentence,
            translation: translation,
            isNew: card.isNew
        )
    }

    /// The first few dictionary senses with their part of speech, such as `vi. 去, 走`.
    static func meaning(of entry: WordEntry) -> String? {
        guard let first = entry.senses.first else { return nil }
        let glosses = entry.senses.prefix(3).map(\.meaning).joined(separator: ", ")
        return first.partOfSpeech.map { "\($0) \(glosses)" } ?? glosses
    }
}
