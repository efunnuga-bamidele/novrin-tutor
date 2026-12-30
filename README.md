# Novrin Tutor

Lessons, flashcards and quizzes from your own material. On your Mac, and only there.

- **Courses from what you already have**: text, Markdown, Word, PDF, EPUB, or typed. The files are only read.
- **Suggestions that wait for you.** From a passage, the model that Apple has built into macOS can write a short lesson, cards and questions. Simple patterns also find cards, without any model: terms and meanings, gaps, lists and tables. All of it is a draft beside its passage until you take it, change it or throw it away.
- **Flashcards that come back when you are about to forget them**, with FSRS-6, an open and published method. Both directions, gaps, pictures, limits for a day, and advice for cards that do not stick.
- **Quizzes**: choice, gaps, typed answers with small mistakes forgiven, matching, right order. After each answer you see what is right, why, and where it stands. Or a practice test with a time limit.
- **Explain it differently**: simpler, with an example, or step by step.
- **Honest progress.** What you know, what is due, what an estimate is and what really happened. No points, and nothing is lost by a day off.
- **Lists in and out**: CSV, and Anki's text form.

## A model can be wrong

What the model writes can be wrong, also when it sounds right. **The app does not check it.** It warns when a number or most words are not in the passage; no warning does not mean that it is right. A card that a model wrote says so for as long as it exists. Compare it with the passage beside it.

Suggestions need macOS 26 or later with Apple Intelligence switched on. Everything else works without it.

When you think a typed answer was judged wrongly, you can change the judgement.

## Your data is safe

- Everything stays in one file on this Mac. The app has no internet connection and sends nothing.
- Every answer is saved at once, and up to 100 steps can be undone until you quit.
- A damaged file, or one from a newer version, is never overwritten. The app says what is wrong.
- Earlier versions are kept by themselves. A safe copy of everything, with pictures and what you have learned, is one file.
- The file is **not encrypted**: whoever can use your account on this Mac can read it.

All rules, the method and the file format are in [docs/design.md](docs/design.md).

## Keys

| Key | Does |
|---|---|
| ⌘D | learn today's cards |
| Space | show the answer, then "Good" |
| 1, 2, 3, 4 | forgot, hard, good, easy; in a quiz: the choices |
| B, P, E | put away until tomorrow, pause, change |
| Return | check an answer, next question |
| ⌘N, ⇧⌘N | new card, new course |
| ⌘O, ⌘T | add material from files, type it |
| ⌘L, ⌘E, ⇧⌘E | read a list, save as CSV, save for Anki |
| ⌘S | save a safe copy |
| ⌘1 to ⌘4, ⌘, | the pages, Settings |
| ⌘Z and ⇧⌘Z | undo, redo |

## Limits

- Scanned PDFs have no letters in them and cannot be read yet. Books with copy protection cannot be read.
- Anki's text files hold neither pictures nor what you have learned.
- English only for now, with material in any language. How well the model writes in other languages was not tried.
- It has been tried with invented material only, **not yet by a real learner over weeks**.
- It has been tried on one Mac with Apple silicon, and the app is for Apple silicon only.

## Privacy

Your data stays in `~/Library/Application Support/Novrin Tutor` on this Mac.

## Install

Needs macOS 14 or later and Apple silicon. The app is not signed with a paid Apple account, so macOS blocks it the first time. Try to open it once, then choose **Open Anyway** in System Settings, Privacy & Security.

## Build

- `macos/Sources/TutorCore`: material, patterns, the method, judging, quizzes, lists and the file, without the window.
- `macos/Sources/NovrinTutor`: the app. It uses `novrin-kit`, which must be in the folder next to this one.
- `cd macos && swift test` runs the tests, `NOVRIN_REAL_MODEL=1 swift test --filter RealModel` asks Apple's model about invented material, `NOVRIN_SELFTEST=<empty folder> .build/debug/NovrinTutor` drives the real window (`NOVRIN_PART` 1 to 4 are its parts), and `./package.sh` makes the app and the disk image.
- A debug build refuses to start without `NOVRIN_DEMO=1` or another folder of its own, so it never opens your real data.

MIT licence.
