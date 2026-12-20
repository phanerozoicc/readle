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
                toast = "今天没有要复习的词"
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

    /// 先想后看: the answer and the dictionary meaning appear, then the grade buttons.
    public func revealAnswer() {
        guard review?.current != nil else { return }
        review?.isRevealed = true
    }

    /// Hands the grade to the scheduler. A word scheduled far enough out with a passing grade is mastered.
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
            toast = "复习完成：\(session.answered) 个词"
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

    /// Every third card listens; the rest show the blanked sentence, or recall the word when it is not in it.
    func makeReviewItem(for card: ReviewCard, position: Int) async -> ReviewItem {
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
