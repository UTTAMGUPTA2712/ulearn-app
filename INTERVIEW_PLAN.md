# Interview practice plan

Goal: use the app to prepare for JS/TS backend interviews. A mock interview showed three gaps, and each gets one drill:

| Gap | Drill |
|---|---|
| Predicting what code prints | Code cards (Phase 1) |
| Writing code from memory | Fill-in-the-line cards (Phases 1 and 2) |
| Explaining *why* | Explain it back (Phase 3) |

Status: all four phases are built. Still to try with a real Gemini key and on a phone: explanation checks, drills and technical reports.

## Problems this fixed

1. **Technical interview cards can teach wrong answers.** In `lib/core/interview/interview_service.dart`, the report's `better_answer` may use only facts the candidate gave, with `[placeholders]` for the rest. `_addCards` saves that as the back of the card. It suits behavioral and HR questions, not technical ones.
2. **Code is hard to read.** `review_screen.dart` shows cards as large, centred text. Typed interviews are limited to 80 words of plain text.
3. **Bulk imports would flood the review queue.** New cards are due immediately and there is no daily limit.
4. **Cards can't be edited**, only deleted.

## Phase 1: Code cards and deck import

### Database (schema 3 → 4)
Add two nullable columns to `StudyCards`:
- `code`: the snippet. Null means a normal card.
- `deckKey`: a stable ID such as `js-this/bind-then-call`. Null means the card did not come from a deck.

### Features
- [x] Code shown left-aligned in monospace, scrolling sideways
- [x] Predict first: optional text box, then your answer beside the real one. Works offline
- [x] Fill-in-the-line cards: code with a `____` gap. Same card type, no extra column
- [x] Import a JSON deck with the file picker. Match on `deckKey`: update the text, keep review progress
- [x] Reject an invalid deck completely, with a clear message
- [x] Limit of 10 new cards a day, applied to the review queue, due counts, widget and card notifications
- [x] Edit a card from the review screen
- [x] Code cards opened from a notification start with the answer hidden, and their notification has no Forgot / Got it buttons
- [x] AI-written code cards labelled "not checked"
- [x] Technical and system design reports give a correct reference answer, and cards use that

### Deck format
```json
{
  "deck": "js-this",
  "topic": "JS: this, new and prototypes",
  "cards": [
    {
      "id": "bind-then-call",
      "front": "What does this print?",
      "code": "function f() { return this.name; }\nconst b = f.bind({ name: 'Ravi' });\nconsole.log(b.call({ name: 'Meera' }));",
      "back": "Ravi\n\nWhy: bind is permanent. call can't change the this of a bound function."
    }
  ]
}
```
`code` is optional. `deckKey` is stored as `deck/id`.

### Main files
- `lib/core/db/database.dart`, then run `dart run build_runner build`
- `lib/core/learning/learning_service.dart`
- `lib/features/learn/review_screen.dart` and `learn_screen.dart`
- `lib/core/scheduler/job_runner.dart` and `lib/core/notifications/today_widget.dart`
- `lib/core/interview/interview_service.dart`

### Done when
- [x] Migration test: a version 3 database keeps its cards and review history
- [x] Backup test: a version 3 backup restores into version 4
- [x] Import tests: new deck, re-import keeps progress, invalid file changes nothing
- [x] Daily limit test
- [x] Screen test: a code card hides its answer until revealed
- [x] `flutter test` and `flutter analyze` pass

## Phase 2: Starter deck (about 40 cards)

| Topic | Cards |
|---|---|
| TypeScript: generics, `keyof`, narrowing, mapped types | 10 |
| Fill-in utilities: `debounce`, `throttle`, `bind`, `Promise.all` | 8 |
| `this`, `new`, prototypes | 7 |
| Event loop and async errors | 6 |
| Closures, references, copying | 5 |
| Coercion | 4 |

- [x] Deck files in `decks/`
- [x] A script that runs every JS snippet with Node and checks every TS snippet with `tsc`, then compares the results with the cards

Later decks, with no app changes: Node.js internals, databases, system design.

Check the decks with `npm install --prefix tool && node tool/check_decks.mjs`. Each card has a `check` field that says how to test it; the app ignores that field.

## Phase 3: Explain it back

- [x] Before revealing the answer, speak or type the reasoning. Speech can be edited, because code terms are often misheard
- [x] Gemini compares it with the back of the card and returns what was missed, what was wrong and a stronger way to say it
- [x] Point out when the explanation contradicts the prediction
- [x] The user still picks the grade

## Phase 4: Drill mode

- [x] One snippet with 4-5 related questions, about 10 minutes
- [x] Score and correct answers straight after the round
- [x] Weak answers become cards with correct answers
- [x] Code blocks allowed in typed interviews

Full 10-round mocks stay on the laptop.

## Not doing

Code editor, DSA problems, photo to cards, more dashboards, or copying in the `ulearn` website.
