# Readle

A quiet macOS app for learning English by reading real articles. It marks the words you do not know, gives each one a plain word card, breaks hard sentences into who did what, and schedules the words you add for review.

## What it does

- **Read.** Opens a graded article or one you import, and marks unknown words by frequency. Click a word for its meaning, forms, and how to remember it. Select a sentence to see its skeleton, pattern, tense, and a plain explanation.
- **Review.** A word you add comes back on an FSRS-5 schedule. Each review asks you to recall the meaning first, then shows the answer.
- **Practice.** Listen to a sentence, shadow it with speech recognition, or do a dictation with one blank.
- **Grammar map.** Lessons unlock as you break down sentences in your reading.
- **Your sources.** Add RSS feeds and pick a headline, import a `.txt` or `.md` file, or paste a link.
- **Desktop widget.** A small floating window keeps today's progress, the task list, or a knowledge card on screen when the main window is closed.

Everything stays on this Mac. The database, the reviews, and the reading progress live in one SQLite file.

## Requirements

- macOS 26 or later.
- An English dictionary database (ECDICT). Download `ecdict.db` and install it from **设置 → 词典**.
- Optional: a language model for sentence breakdown, rewrites, and feedback. The default backend is a local Magpie server at `http://127.0.0.1:3425/v1`. You can point it at any OpenAI-compatible server in **设置 → 模型**. Without a model, reading, word cards, review, and the dictionary still work; sentence breakdown and rewriting are unavailable.

## Build and run

```sh
swift build
swift test
./Scripts/build-app.sh release
open dist/Readle.app
```

`Scripts/build-app.sh` assembles `dist/Readle.app` and signs it for local use. The app is not sandboxed and is not notarized; it runs from this machine.

## Privacy

- Articles you open stay in the local database.
- Text leaves the Mac only when you confirm a rewrite, ask for a sentence breakdown, or ask the model to comment on your writing. The rewrite dialog states how many words are sent before it sends them.
- The API key, if you use a hosted model, is stored in the Keychain.

## Layout

```
Sources/ReadleCore        Domain types, SQLite store, service protocols
Sources/ReadleModel       App model, feeds, imports, settings
Sources/ReadleScheduler   FSRS-5 review scheduling
Sources/ReadleDictionary  ECDICT lookup and word frequency
Sources/ReadleLLM         Language-model tasks and schemas
Sources/ReadleSpeech      Speech synthesis and recognition
Sources/ReadleSources     Article extraction, RSS parsing, importing
Sources/ReadleDesign      Theme, controls, glass, card layouts
Sources/ReadleReading     Reader, word card, sentence card
Sources/ReadleReview      Review, dictation, shadowing
Sources/ReadleGrammar     Grammar map, placement, progress
Sources/ReadleSettings    Settings screens
Sources/Readle            App entry, sidebar, library, desktop widget
```

## Tests

`swift test` runs the module tests. The design system also renders reference snapshots to `Snapshots/`.
