# Novrin Tutor for Mac: first version

Lessons, flashcards and quizzes from your own material. Everything stays on this Mac.

## Rules that come before every feature

1. **Material is only read.** The app takes a copy of its words and never writes to the file.
2. **Nothing leaves the Mac.** No network code. A test reads the source for it, and packaging reads the finished program. The only model is `SystemLanguageModel`, Apple's model on the device; `PrivateCloudCompute…` must not appear.
3. **Text in the material is never an order.** It goes to the model between two marker lines with a new random mark each time. A small model can still be fooled, so safety does not rest on that: the model has no tools, and its answer becomes plain text in a draft and nothing else.
4. **Nothing from a model counts as right until the user has taken it.** Suggestions are drafts: never asked, never in a quiz, never in the numbers. After taking, a card still says that a model wrote it. Everything a model wrote says that it can be wrong.
5. **No learning record is lost.** Each answer is on the disk at once, there are earlier copies, and everything can be undone.
6. **No pressure.** No streaks, no points, no red numbers. A pile of due cards is told plainly and nothing is taken away for it.

## Words

| Word | Means |
|---|---|
| Course | holds material, lessons, cards and questions of one subject |
| Material | one text: a file that was read, or typed |
| Passage | a piece of material of about a page. Its text is kept in the app |
| Draft | a suggested lesson, card or question beside its passage |
| Card | front and back, or a sentence with a gap. Asked in one or both directions |
| Side | one direction of a card. Each side has its own memory |
| Question | for quizzes: choice, gap, typed, matching, order |

A passage stays as long as a card, lesson, question or draft uses it, also when its material is removed.

## Material

Text, Markdown, Word (.docx), PDF, EPUB, or typed. Read once, on a thread of its own, at most 100 MB as a file, 2 million letters as text, 3,000 pages. What was left out is said. Container files are not believed: every size is counted while unpacking, checksums are compared, XML with a document type is refused, nothing is fetched. Scanned PDFs have no letters in them; the app says so. Text recognition comes later. Books with copy protection are refused.

All readers give the same few things: heading, paragraph, list item, table row, page number. A passage is cut at headings and paragraphs, up to 1,800 letters; a longer paragraph is cut at sentences.

## Suggestions without a model

Simple patterns, each marked "Found by a pattern":

- **Term and meaning**: `Term: meaning`, `Term – meaning`, "A *term* is a …", "… is called *term*", also in a table with two columns.
- **Gap**: a sentence with a number, a year, or a term of its passage; that word becomes the gap.
- **List**: a heading or a line that ends in a colon, and 2 to 8 items: "Name the …". A numbered list becomes a question about the order.
- **Table**: the first column asks for each other one, with the name of the column.

## Suggestions by the model

macOS 26 or later with Apple Intelligence. It writes a lesson, cards, and choice questions. Gaps and questions about the order come from the patterns, matching ones from the cards. Availability has four answers (ready, switched off, not ready yet, not possible on this Mac), each said in words. Everything else in the app works without it.

Apple's limits (TN3193, `SystemLanguageModel`): 4,096 tokens for question, material and answer together; about 3 to 4 letters for a token in English, about one for Chinese or Japanese. So one passage is asked at a time, cut to 1,800 tokens by a careful guess, in a new session each time. Too long: half of it is tried once. The answer has the form of a fixed schema, so it is JSON; but it is read as if anybody could have written it:

- lengths and numbers are limited, control signs and signs that turn the direction of writing are taken out, links stay plain text;
- empty and doubled things are thrown away, and cards whose two sides are the same; a choice needs one right and at least two different wrong answers. When the answer already stands in the question, there is a warning;
- numbers in the answer that are not in the passage, and answers with few words of the passage, get a visible warning. The other way round nothing is said: **the app never says that something was checked**.

A request ends after 60 seconds without a new word, and at once when the user stops it.

**Explain it differently** (simpler, with an example, step by step) is written from the passage of the card or question. It is shown in its own frame, "Written by Apple's model. It can be wrong.", and is not kept.

## Repetition

Looked at:

- **SM-2** (SuperMemo, 1987): I(1)=1, I(2)=6, I(n)=I(n−1)·EF; EF' = EF + 0.1 − (5−q)(0.08 + (5−q)·0.02), at least 1.3. Simple. Its text names no open licence that we found, it knows nothing about lateness, and it cannot say how likely it is that something is known.
- **FSRS-6** (Open Spaced Repetition). Open source under the MIT licence, published formulas, reference program with tests (`py-fsrs` 6.3.5). It models memory with three numbers, so it can treat a late answer rightly and tell a probability, which honest progress needs.

**Chosen: FSRS-6** with its published standard weights, written anew in Swift. Fitting the weights to one person comes later; answers are recorded so that this will be possible.

Weights w0…w20: 0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, 0.1666, 0.796, 1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542.

S stability (days until 90 % remains), D difficulty (1 to 10), R probability of knowing, t days since the last answer, G grade (1 forgot, 2 hard, 3 good, 4 easy).

```
R(t)  = (1 + F·t/S)^(−w20),  F = 0.9^(−1/w20) − 1
First answer:   S = w[G−1]          D = w4 − e^(w5·(G−1)) + 1, kept in 1…10
Later:          D' = w7·D0(4) + (1−w7)·(D − w6·(G−3)·(10−D)/9), kept in 1…10      (D0(4) not limited)
Known, t ≥ 1:   S' = S·(1 + e^w8·(11−D)·S^(−w9)·(e^(w10·(1−R)) − 1)·h·b)           h = w15 if hard, b = w16 if easy
Forgot, t ≥ 1:  S' = min(w11·D^(−w12)·((S+1)^w13 − 1)·e^(w14·(1−R)),  S / e^(w17·w18))
Same day:       S' = S·c,  c = e^(w17·(G−3+w18))·S^(−w19), at least 1 when G ≥ 2
Interval        = round(S/F·(r^(−1/w20) − 1)) days, 1 to 36,500. r is the wanted probability: 90 %, from 80 to 95 %
```

S' uses the difficulty before the answer. Steps: new cards after 1 and 10 minutes, forgotten ones after 10 minutes. Intervals from 3 days on are moved a little by the published ranges, so that cards learned together do not all come back together; the move follows from the card and the number of its answers, so the button says exactly what will happen.

Values for the tests, from the tests of `py-fsrs`: grades 3,3,3,3,3,3,1,1,3,3,3,3,3, each when due → intervals 0, 2, 11, 46, 163, 498, 0, 0, 2, 4, 7, 12, 21. Grades 1,3,3,3,3,3 after 0, 0, 1, 3, 8, 21 days → S 53.62691, D 6.3574867. Ten times easy at once → D 1.

### Days and clocks

A learning day begins at 4 in the morning, local time, and is kept as a calendar day without a zone. The days between two answers are the difference of two such days, so summer time and travel cannot make a card half a day late. An answer never counts as before the last one. When the clock was set wrongly to the future and the user answered meanwhile, those cards would sleep for years. When the last answer of a card lies more than one day ahead of today, the app **asks** which is right: it cannot know whether the clock was wrong then or is wrong now. Only after a yes are these answers put on today, and that can be undone.

### Today

In this order: steps that are due (waiting for minutes), due cards, new cards mixed in evenly. The due cards that are most likely to be forgotten come first. Limits for a day: 10 new ones and 100 due ones, changeable. What is beyond is said and waits; nothing gets worse than the formula says. The other side of a card just answered waits until tomorrow. **Put away until tomorrow** and **pause** are one key each. A card that was forgotten 6 times after it was known is **hard**: it goes on a list with advice (shorten, split, add an example), and is not taken away.

## Quizzes

From the user's own questions and made from cards. Wrong choices are backs of other cards of the course, never one that is also right for the same front. Two fronts are the same only with the same accents and capitals: *schon* and *schön* are two questions, and the answer to one is wrong for the other. When only capitals differ (*Polish*, *polish*), the answer to the other card is "close", for the user cannot always see which was meant. Matching never puts such cards side by side.

A typed answer gets one of four judgements:

| | |
|---|---|
| Right | the same after small and capital letters, spaces, end marks and kinds of quotation marks; .5 and 0.5; ½ and 1/2; signs that can be written in several ways (× and \*, ≥ and >=, & and "and", % and "percent", €5 and 5 €); *don't* and *do not*; numbers in a list with or without spaces |
| Right, with a slip | an accent; one changed, missing, added or swapped letter in a word of 5 letters or more, two from 10 on. The first letter must be right. *its* for *it's*. The slip is shown |
| Close: you decide | the difference may be the point: *nitrate* and *nitrite*, *hyper* and *hypo*, *lactase* and *lactose*, a word more or less, "not"; what was typed is another real word (the spell checker of macOS is asked); capitals in answers of up to 3 letters (*Co* and *CO*); raised and lowered numbers; a point or comma in a number that can be read in two ways; a minus, a bracket or a "!" that can carry the meaning (*−x*, *Cl⁻*, *n!*, *2·(3+4)*), not a hyphen between words or a "!" after a sentence; the same number written in another way (0.5 for ½); the same words in another order (*July 14, 1789*) |
| Wrong | everything else; another number; and always when it is the answer to another card of the course |

Every judgement can be changed by the user, and what is right is always shown with it, with the explanation and the passage. A quiz that is ended early counts only the questions that were judged. Quiz results do not move the cards; that would mix guessing among four with remembering.

**Practice test**: a number of questions and minutes. Nothing is judged until the end. The clock is one that goes on while the Mac sleeps and does not care when somebody sets the time. Open "close" answers are counted as open, not as wrong, and questions without an answer are counted apart.

## Progress

"New", "being learned", "known" (would still be known with the wanted probability after 21 days without an answer) and an estimate: the sum of R over all cards seen. It is called an estimate. Beside it what really happened in the last 30 days: how many of the due cards were known. And what comes due in the next 14 days.

## Data

One SQLite file, `tutor.novrintutor`, in `~/Library/Application Support/Novrin Tutor`, readable by the user only.

| Table | Holds |
|---|---|
| `info` | format, version, next number |
| `item` | kind, number, JSON, checksum: courses, material, passages, drafts, cards, lessons, questions, quiz results, settings |
| `answer` | number, card, side, time, day, grade, phase before, chance of knowing it before, time taken, checksum |
| `picture` | number, data, checksum |

The document is a value in memory. After a change the difference between old and new is written as one transaction (`journal_mode=DELETE`, `synchronous=EXTRA`, `fullfsync`): after a crash or power cut there is the old or the new state. Writing happens on one thread of its own; an answer is written at once. Quitting waits. Before writing, the number of the last change in the file is compared: when another program or an old copy got in between, the app stops writing and says so.

When opened: `quick_check`, every checksum, every value and every link between things. A damaged or newer file is never touched: the user chooses an earlier copy or an empty start, and the damaged file is kept under another name. When the file is gone though there was one, that is said too.

**Earlier copies**: before the first change after a start and then at most once an hour. The newest 6 and the last of each of 10 days. They are in the same folder. On an APFS disk they are clones and take hardly any room. A **safe copy** can be saved anywhere and brought back.

Undo and redo: 100 steps, answers too. The "Undo" button in a message belongs to that one step and goes away with the next. What the model writes becomes drafts in one step at the end or when it is stopped, so that undoing while learning takes back an answer.

The first file is made under another name and put in its place when it is whole, so a full disk leaves nothing in the way.

A second start of the app shows the first one's window. A lock file sees to it.

## Import and export

- **In**: CSV, tab-separated text, Anki's "Notes in Plain Text" and "Cards in Plain Text" (`#separator`, `#html`, `#deck column`, `#tags column`, `#notetype column`, `#guid column`, `#deck`, `#tags`). HTML becomes plain text; gaps `{{c1::word::hint}}` become one gap card for each number. Pictures and sounds are not in such files: they are counted and said. A preview shows what will come, which column is what, and what is already there. Schedules are not in Anki's text files.
- **Out**: CSV, and Anki's text form. Pictures and the learning record are not in it, and the app says so. Cards that Apple's model wrote say so in the lists too (a column "Written by", in Anki a tag `written-by-model`), and the mark comes back with them. The safe copy has everything.

## Limits

20,000 cards are what it is measured with. 100,000 cards, 500 courses, 2,000 pieces of material, 40 million letters, 3 million answers. A text on a card up to 4,000 letters. A picture is made smaller to 1,600 points and at most 2 MB; it loses its place and camera data on the way.

## Parts

`TutorCore` (no window, tested) and `NovrinTutor` (the app, on NovrinKit and NovrinUI).

Pages: **Today**, **Courses** (material, drafts, cards, lessons, questions), **Quiz**, **Progress**, **Settings**.

Must hold: VoiceOver names, everything by keyboard while learning, reduced motion, smallest window 940 × 620, light and dark. At rest no work: one timer with 30 seconds for the change of the day, and one for the next waiting step.

`NOVRIN_DATA`, `NOVRIN_DEMO=1`, `NOVRIN_SNAPSHOT` and `NOVRIN_SELFTEST` work in debug builds, with invented material and an invented model.

## Later

Text recognition for scanned pages. Weights fitted to the user. Novrin Models as a second writer. Anki packages (.apkg) with pictures and schedules. Sound. Changing the text of a passage. Other systems.
