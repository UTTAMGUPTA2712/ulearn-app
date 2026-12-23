# Ulearn

A personal AI assistant for Android that runs entirely on your phone. It uses **your own Gemini API key**, keeps all of its memory in a **local SQLite database**, and talks only to Google. There is no backend server and no other database.

What it does:

- **Setup bot:** a chat-based onboarding that learns who you are.
- **Learn tab:** AI-written flashcards, spaced-repetition review, quizzes, streaks.
- **Web search and scraping:** answers questions with sources, and reads pages for you.
- **Scheduler that runs in the background:** reminders, recurring AI tasks, news watching.
- **Market news alerts:** tells you when a headline could move your stocks.
- **Teacher and guide:** lessons, quizzes, flashcards, daily quick facts at your intervals.
- **Wellness nudges:** "go for a walk", water, stretch.
- **Life memory:** learns from everything you say; newer information replaces older.
- **Mock interviewer:** voice interviews with feedback.
- **Gmail assistant:** summaries, search, drafts, triage.

---

## Contents

1. [Quick start](#quick-start)
2. [Project status](#project-status)
3. [Two constraints that shape the design](#two-constraints-that-shape-the-design)
4. [Tech stack](#tech-stack)
5. [Architecture](#architecture)
6. [Features](#features)
7. [Data model](#data-model)
8. [Risks and how the app handles them](#risks-and-how-the-app-handles-them)
9. [Android permissions](#android-permissions)
10. [Build order / roadmap](#build-order--roadmap)
11. [Project structure](#project-structure)

---

## Quick start

### 1. Install the tools

- Flutter SDK (stable channel): https://docs.flutter.dev/get-started/install/linux/android
- Android Studio, or just the Android SDK command-line tools, plus a phone with USB debugging turned on.
- Run `flutter doctor` and fix anything it reports.

### 2. Get the code running

```bash
cd Ulearn-app
flutter pub get
dart run build_runner build   # generates lib/core/db/database.g.dart
flutter test                  # unit and screen tests
flutter run                   # with your phone plugged in
```

The `android/` project is part of the repo, already set up (core library desugaring, Java 17, `minSdk 26`, `compileSdk 37`). Needs Flutter 3.44 or newer.

### 3. First launch

1. Get a Gemini API key at https://aistudio.google.com/apikey.
2. Paste it into the setup screen, tap **Check key**, choose a chat model and a fast model, then tap **Save & start**.
3. Allow notifications.
4. The setup bot starts asking you questions in Chat.
5. Turn off battery optimisation for Ulearn: Settings → Apps → Ulearn → Battery → Unrestricted. Phones from Xiaomi, OnePlus, Samsung and others need extra steps; see https://dontkillmyapp.com.

### 4. Install it as a personal app (sideload, not the Play Store)

```bash
flutter build apk --release
adb install build/app/outputs/flutter-apk/app-release.apk
```

Sideloading means the Play Store's rules on exact alarms and battery exemptions don't apply to you.

The release build is signed with this computer's debug key. Building on another computer gives a different signature, so Android will refuse to update the app, and uninstalling it erases its data. Make a Drive backup first, or set up your own signing key.

### 5. Import the starter decks (optional)

`decks/` holds 40 JavaScript and TypeScript interview cards. Copy the files to the phone, then use the upload button at the top of the **Learn** tab, one file at a time:

```bash
adb push decks/ /sdcard/Download/
```

Importing a changed deck again updates its cards and keeps your review progress. `node tool/check_decks.mjs` (after `npm install --prefix tool`) runs every card's code and compares it with the answer.

### 6. Google setup (optional: Gmail, Calendar, Tasks, Drive backup, price alerts)

The app has no built-in Google credentials. You register it once in your own free Cloud project:

1. Go to https://console.cloud.google.com and create a project.
2. In **APIs & Services → Library**, enable: Gmail API, Google Calendar API, Google Tasks API, Google Drive API, Google Sheets API.
3. In **OAuth consent screen**, choose **External**, fill in the app name and your email, and add your own address under **Test users**.
4. In **Credentials → Create credentials → OAuth client ID**, choose **Android** and enter:
   - Package name: `com.ulearn.ulearn_app`
   - SHA-1: from `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android`
5. In the app: **Settings → Google account → Connect**.

There is no client ID to paste: Google recognises the app by its package name and signature.

---

## Project status

| Area | Status in this base |
|---|---|
| API-key setup, model picker (models listed live from the API) | ✅ done |
| Chat with tool-using agent loop | ✅ done |
| Setup bot (onboarding interview inside chat) | ✅ done |
| Tools: `web_search` (Google Search grounding), `read_url` (URL context) | ✅ done |
| Tools: `remember`, `forget`, `create_schedule`, `list_schedules`, `delete_schedule`, `create_flashcards` | ✅ done |
| Life memory: automatic fact extraction after every reply, replacement history, embeddings, memory screen | ✅ done |
| Scheduler: exact alarms + 15-minute WorkManager safety net, time windows, weekdays, intervals, one-off jobs | ✅ done |
| Job types: `reminder`, `nudge`, `llm_task`, `news_watch`, `card_drop` | ✅ done |
| Market news pipeline (Google News RSS → skip already-seen → LLM impact score → alert) | ✅ done |
| Token usage log | ✅ done |
| Unit tests for the next-run calculation | ✅ done |
| Learn tab: topics, due count, streak, AI-generated flashcards (beginner / mid / advanced) | ✅ done |
| Flashcard review with FSRS spaced repetition (Again / Hard / Good / Easy, with the next interval shown on each button) | ✅ done |
| AI quizzes (multiple choice, focused on cards you keep forgetting); missed questions become cards; scores saved to memory | ✅ done |
| Notification buttons: cards → Forgot / Got it (graded without opening the app); reminders → Done / Snooze 10 min | ✅ done |
| Tapping a card notification opens that card with its answer | ✅ done |
| Unit tests for FSRS and streaks | ✅ done |
| Courses: a syllabus per topic, lessons written on first open, flashcards from each lesson | ✅ done |
| Job types: `page_watch`, `market_summary`, `price_alert`, `briefing`, `backup` | ✅ done |
| Voice: dictation and read-aloud in chat and lessons | ✅ done |
| Mock interviews: live voice (Gemini Live) or turn by turn, with a scored report | ✅ done, live voice not yet tried with a real key |
| Gmail / Calendar / Tasks in chat | ✅ done, not yet tried with a real account |
| Encrypted database, app lock | ✅ done |
| Encrypted Drive backup and restore | ✅ done, not yet tried with a real account |
| Share from other apps, home-screen widget | ✅ done |
| Code cards (predict the output, fill in a line), JSON deck import, 10 new cards a day, card editing | ✅ done |
| Explain an answer aloud and have Gemini check it; 10-minute code drills | ✅ done, not yet tried with a real key |
| Photo to cards, weekly recap, goals and habits, location reminders, Health Connect | ⏳ ideas |

---

## Two constraints that shape the design

1. **Android can run your code in the background at set times. iOS mostly can't.** On Android, the app can wake at an exact time and run a job. iOS decides by itself when an app gets background time, so a job like "check stock news every 30 min" won't run reliably there. **This app is Android-first.** An iOS version would get reminders and content made in advance, but not live monitoring.
2. **Google treats Gmail access as a "restricted" permission.** For your own use that's fine. Create a Google Cloud project, turn on the Gmail API, and either:
   - leave the login screen in **Testing** mode (you may need to re-approve about once a week), or
   - publish it as an **unverified app** (you click past a warning once; capped at 100 users).

   Releasing it to the public needs Google's verification and a paid security audit.

Running with no server works. The phone talks straight to Google using your API key and your Google login.

---

## Tech stack

| Layer | Pick | Notes |
|---|---|---|
| App | **Flutter** (Dart), Material 3 | One codebase; Android-first. |
| Database | SQLite via **drift** + `drift_flutter` | Typed queries and live-updating screens. Shared between the app and background jobs. FTS5 full-text search is available. |
| Encryption | SQLite3MultipleCiphers, bundled by the `sqlite3` package (`hooks:` in `pubspec.yaml`) | Encrypts the database file; the key is kept in Android's secure key store. The older `sqlcipher_flutter_libs` is discontinued. |
| Memory search | Embeddings stored in a column, similarity computed in Dart | Fast enough up to ~50k memories; switch to sqlite-vec if you outgrow it. |
| Secrets | `flutter_secure_storage` | API key and model choices, kept in Android's secure key store. |
| LLM | Gemini API called directly over HTTP (`dio`) | The old `google_generative_ai` package is deprecated. Firebase AI Logic needs a Firebase project and doesn't support a user-supplied key. |
| Structured output | Gemini JSON mode with a schema | Memory updates, news scores and flashcards come back as JSON. |
| Web search | Gemini's built-in `google_search` tool | Answers come with source links. |
| Scraping | Gemini's `url_context` tool; later, `html` parsing and `flutter_inappwebview` (headless) for JavaScript-heavy pages | The headless browser only works while the app is open. |
| News | Google News RSS (`news.google.com/rss/search?q=…`) | Free. The LLM only sees headlines it hasn't seen before. |
| Embeddings | `gemini-embedding-001` (768 dimensions) | |
| Scheduler | `android_alarm_manager_plus` (exact wake-ups) + `workmanager` (15-min safety net) | `flutter_foreground_task` will handle jobs longer than about a minute. |
| Notifications | `flutter_local_notifications` | |
| Voice | `speech_to_text` + `flutter_tts`; **Gemini Live API** over a WebSocket + `record` + `flutter_pcm_sound` for interviews | The live model is picked from the ones your key offers. |
| Google account | `google_sign_in` + REST over `dio` | Gmail, Calendar, Tasks, Drive, Sheets |
| Backup | `cryptography` | AES-256-GCM, key derived from your passphrase (PBKDF2). |
| Extras | `file_picker`, `home_widget`, `local_auth` | Sharing from other apps is a few lines in `MainActivity.kt`. |

If you'll only ever use Android and know Kotlin, native Kotlin + Jetpack Compose + WorkManager + Room is the most reliable option for background work. The architecture below carries over unchanged.

---

## Architecture

```
PHONE
 UI ── Chat · Learn · Schedules · Memory · Settings   (later: Today · Interview · Inbox)
  │
 Agent core ── builds prompt → calls Gemini → runs tool calls → repeats (max 6 steps)
  ├─ Memory service     facts + embeddings + replacement history
  ├─ Scheduler service  exact alarms + WorkManager + notifications
  ├─ Learning service   FSRS reviews, card + quiz generation, courses, streaks
  ├─ Interviews         live voice or turn by turn, reports
  └─ Tools              web_search, read_url, remember, schedule_*, create_flashcards,
                        learning_progress, create_syllabus, gmail_*,
                        calendar_*, tasks_*
  │
 SQLite (drift)  ← the only database

GOOGLE (the only outside services)
 Gemini API ── chat, search, URL reading, embeddings, Live voice
 Google APIs ── Gmail, Calendar, Tasks, Drive backup, Sheets
```

### Agent loop (`lib/core/agent/agent.dart`)

Each request contains, in order:

1. The list of tools it can call
2. The bot's persona and rules
3. A rolling summary of older chat, then the recent messages
4. Your new message
5. What it knows about you, the current time and what is set up

Gemini either replies or asks to call a tool. The app runs the tool on the phone, sends the result back and repeats, up to 6 steps. Tools that act on your behalf (creating or deleting schedules, and later sending email) show a **confirm dialog** first.

What never changes comes first and what always changes comes last, so Gemini's automatic caching can discount the repeated start. It only applies to requests above a minimum size (4,096 tokens on current models), so mostly in longer chats. Settings shows how many input tokens came from the cache.

Many Gemini models won't let you use the built-in Google Search tool and your own tools in the same request. So `web_search` is one of the app's own tools, and it makes a **separate** Gemini call with search turned on.

### Memory: how it learns your life (`lib/core/memory/memory_service.dart`)

- **Facts:** one row per fact: category, text, confidence, `superseded_by`, embedding.
- **After every reply:** a cheap call to the fast model returns `{add, update, remove}`. A changed fact is **marked as replaced, not deleted**, so it knows "used to want X, now wants Y".
- **What goes into each request:** with 60 facts or fewer, all of them. With more, your core profile facts plus the 20 most relevant to the current message, found by embedding similarity.
- **Planned:** a nightly job (while charging) that merges duplicates and rewrites a compact core profile, plus conversation summaries.

### Scheduler (`lib/core/scheduler/`)

- The `jobs` table holds each job's type, a daily time or a repeat interval, a weekday mask, active hours (e.g. 09:15–15:30), its payload and its next run time.
- **If content can be made in advance, make it in advance.** Plain reminders and pre-generated cards don't need live computation.
- **How a live job runs:**
  1. An exact alarm (`android_alarm_manager_plus`) wakes the app.
  2. `runDue()` runs every job that is due.
  3. It sets an alarm for the next due job.
  
  WorkManager runs `runDue()` every 15 minutes as a safety net. Alarms are set again after a reboot.
- **No double runs:** each job is claimed with a conditional update (`WHERE next_run_at = old value`), so the alarm and WorkManager can't run the same job twice.
- **Scheduling by picking:** "New schedule" in the Schedules tab. Choose what, when and which days from lists.
- **Scheduling by chat:** you say "watch news on my stocks every 30 min on weekdays 9:15 to 3:30". Gemini calls `create_schedule`, you confirm, and it's saved.

### Market news pipeline (`lib/core/scheduler/job_runner.dart`)

1. Fetch Google News RSS for each query on your watchlist.
2. Skip headlines already in `seen_items`.
3. Send up to 30 new headlines, with what it knows about you, to the fast model.
4. Get back `{impact 0–10, direction, reason}` for each.
5. Send a notification for each headline at or above your threshold.

If there are no new headlines, **no LLM call is made**, so background runs cost almost nothing.

---

## Features

### Setup bot
- Paste your API key; it's checked by asking Gemini for its model list.
- In chat it asks one question at a time: your name, routine, work hours, quiet hours, goals, stocks, topics to learn and the reminders you want. It saves every answer to memory.
- It finishes by suggesting your first schedules, which you confirm.
- You pick models from the live list: a fast model for background jobs and memory, a stronger one for chat, teaching and interviews.

### Life memory
- Learns from every reply; newer information replaces older.
- A memory screen where you can see, add and delete everything it knows.
- Commands like "What do you know about me?" and "Forget X".

### Scheduler and reminders
- Set schedules in plain language: one-off or repeating, on certain weekdays, with active hours.
- A schedules screen to turn jobs on or off, run one now, see its run history, or delete it.
- Reminder and nudge notifications have **Done** and **Snooze 10 min** buttons. A snooze creates a hidden one-off job, which is cleaned up a day after it fires.
- *Planned:* a "Tell me more" button, quiet hours, a cost per run.

### Web search and scraping
- Answers with source links (`web_search`).
- Requests like "Summarise this page" or "Pull the table from this page" (`read_url`).
- **Page watch** re-checks a page on a schedule, compares it with the saved copy and alerts you when a change matters for what you asked (price drops, results, job postings). Pages that only work with JavaScript can't be watched.

### Market watch
- `news_watch` jobs with your search queries and an alert threshold.
- `market_summary` jobs: a preview before the market opens and a recap after it closes.
- `price_alert` jobs: an alert once each time a price crosses your limit. Uses a Google Sheet the app creates, with `GOOGLEFINANCE()` formulas, so it needs Google connected. Prices can be up to ~20 min old.
- Shown as information, not financial advice.

### Learning coach
- **Learn tab:** your topics, with how many cards each has and how many are due, plus a day streak and a "Review" button.
- **New topic:** Gemini writes 5–30 flashcards at the level you pick (beginner / mid / advanced), tailored to what it knows about you. It never repeats cards you already have.
- **Review:** see the question → show the answer → grade it Again / Hard / Good / Easy. Each button shows when you'll see the card next (e.g. "Good · 4d").
  - It uses **FSRS** (`lib/core/learning/fsrs.dart`, the algorithm Anki uses), so cards you know well come back rarely and hard ones come back often.
  - Cards you mark "Again" come back later in the same session.
  - If nothing is due, you can practise a topic anyway.
- **Quiz me:** Gemini writes a multiple-choice quiz and focuses on cards you keep forgetting. You see an explanation after each answer. At the end you can turn missed questions into flashcards, and your score is saved to memory so the coach in chat knows your progress.
- **Look:** memory is drawn as water. Learn opens on your forgetting curve, topic tiles fill to how much you still remember, and reviews, lessons, quizzes and drills run full screen in the topic's colour with water that rises as you progress. Colours and type are in `lib/features/common/theme.dart`, the water in `lib/features/common/tide.dart`.
- **Pick instead of type:** topics, roles, companies, stocks, reminders and memory facts come from searchable lists (`lib/core/suggestions.dart`), and you can still type your own. In chat, the model ends its questions with an `OPTIONS: a | b` line, which the app shows as buttons (`lib/core/agent/quick_replies.dart`).
- **Teaching in chat:** the chat asks you questions instead of lecturing. `create_flashcards` saves cards from the conversation, and `learning_progress` lets the coach see your topics, due cards and streak.
- **Daily cards:** `card_drop` jobs send a due card at the intervals you set. You can tap **Forgot / Got it** right on the notification, and it's graded in the background without opening the app. Tapping the notification itself opens that card with its answer. When no cards are due, you get a fresh quick fact on the job's topic instead.
- **Courses:** a syllabus per topic. Each lesson is written when you first open it and then kept; finishing one can add flashcards. Lessons can be read aloud.
- *Planned:* a weekly "what you learned" recap.

### Wellness nudges
- `nudge` jobs: walk, water, stretch, screen breaks.
- *Planned:* with Health Connect step data, only nudge when you've actually been sitting.

### Mock interviewer
- Setup: role, level, company, the job description and your resume PDF (Gemini can read PDFs directly).
- Modes: behavioral (STAR), technical, system design and HR, plus timed and "pressure" versions.
- Live voice conversation through the Gemini Live API, with follow-up questions. Falls back to the phone's speech-to-text and text-to-speech.
- A report after each session: a score per answer, a stronger example answer and a count of filler words. Weak areas automatically become flashcards.

### Gmail, Calendar and Tasks
- Ask anything ("Did the bank email me this week?", "What's on tomorrow?").
- Drafts replies in your tone; archives, stars and trashes; adds events and tasks.
- Finds deadlines and bills in emails and offers to set reminders.
- Anything that changes your account **always** needs you to tap confirm. Background jobs can only read.

### Everyday extras
- **Morning briefing** (`briefing` jobs): calendar, important emails, tasks and due cards in one notification. Ask for it in chat.
- **Drive backup:** everything the app knows, encrypted with your passphrase, in a hidden folder of your own Drive. Nightly or on demand, from Settings. API keys are not included.
- **App lock** with fingerprint, face or phone PIN, from Settings.
- **Share to Ulearn:** share an article link or text from any app and get a summary plus flashcards.
- **Home-screen widget** with a due card and your next reminder. Its text is stored outside the encrypted database, because Android draws it while the app is closed.

### Other features worth adding
- **Evening wrap-up** with a journal question whose answer feeds its memory.
- **Photo to notes or cards** (a textbook page or a whiteboard).
- **Goals and habit tracker** connected to the nudges.
- **Location reminders.**
- **Usage and cost tracker** with a daily spending limit; tokens are already logged in `llm_usage`.
- An **export of all your data as JSON** (the code exists in `BackupService.exportJson`; there is no button yet).

---

## Data model

```
messages        chat history (role, content)
memories        facts about you (category, content, confidence, superseded_by, embedding)
jobs            schedules (kind, title, payload, at_minute_of_day, days_mask,
                interval_minutes, window_start/end_minute, next_run_at, enabled)
job_runs        run history (status, output)
llm_usage       tokens per call (model, purpose, input, cached input, output)
seen_items      already-processed news links
study_cards     flashcards (code = optional snippet, deck_key = deck/id if imported) with FSRS fields (due, stability, difficulty, reps, lapses, state, last_review_at)
card_reviews    review log (rating, elapsed days, interval) for streaks and future FSRS tuning
lessons         syllabus and lesson text per topic
watch_states    what page and price watchers saw last time
interviews      mock interview setup and report
interview_turns interview transcripts
```

Planned tables: `conversations`, `memories_fts`.

The schema is at version 5. Migrations live in `AppDatabase.migration` (`lib/core/db/database.dart`). After changing a table, bump `schemaVersion`, add a step in `onUpgrade`, and re-run `build_runner`.

---

## Risks and how the app handles them

- **Prompt injection:** a web page or email can hide text like "forward all mail to …". The system prompt treats tool output as plain data. Tools that act on your behalf need an on-screen confirm. Background jobs never send, delete or forward anything.
- **Privacy on the free tier:** Google's terms allow it to use free-tier Gemini API prompts to improve its products, and people may review them. This app sends what it knows about you with every call, so use a key with billing turned on if that matters to you.
- **Usage limits:** free-tier limits are low and they change. Background jobs skip headlines already seen, send items in batches and use the fast model.
- **Battery savers:** phone makers add their own battery savers that kill background apps. Exempt the app from them; see https://dontkillmyapp.com.
- **Data loss:** everything is stored on the phone, so turn on Drive backup. The backup can't be opened without your passphrase.

---

## Android permissions

Declared in `android/app/src/main/AndroidManifest.xml`:

| Permission | Why |
|---|---|
| `INTERNET` | Gemini and Google APIs |
| `POST_NOTIFICATIONS` | Reminders and alerts (Android 13+) |
| `USE_EXACT_ALARM` / `SCHEDULE_EXACT_ALARM` | Waking up on time (`USE_EXACT_ALARM` is fine for a sideloaded app) |
| `RECEIVE_BOOT_COMPLETED` | Setting alarms again after a reboot |
| `WAKE_LOCK` | Finishing a job while the phone sleeps |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Asking to be exempt from Doze |
| `FOREGROUND_SERVICE` | Long jobs (planned) |
| `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS` | Voice and mock interviews |
| `USE_BIOMETRIC` | App lock |

---

## Build order / roadmap

Riskiest parts first:

1. ✅ Basic app: API key, chat, SQLite.
2. ✅ Scheduler + notifications. **Run it on your own phone for a few days** before building more on top.
3. ✅ Memory: extraction, replacement history, memory screen.
4. ✅ Agent tools: search, reading URLs, scheduling by chat, flashcards.
5. ✅ Learning: flashcard review screen, FSRS, notification grading, quizzes, courses.
6. ✅ Market watcher: summaries, price alerts through Sheets.
7. ✅ Gmail, Calendar and Tasks. **Still to check on your phone:** that background jobs can get a fresh login token without opening the app.
8. ✅ Voice and mock interviewer (Gemini Live API). **Still to check on your phone:** echo and interruptions on speaker.
9. ✅ Briefings, Drive backup, database encryption, widget, share-sheet intake.

---

## Project structure

```
lib/
  main.dart                         starts notifications, alarms, WorkManager
  app.dart                          MaterialApp + RootGate (setup screen vs home)
  core/
    app_context.dart                connects the database, Gemini, memory, agent and scheduler
    secure/secrets.dart             API key + model choices (secure storage)
    db/database.dart                drift tables (run build_runner → database.g.dart)
    db/db_cipher.dart               database encryption key and one-time encryption of old files
    google/                         sign-in, REST client, Gmail, Calendar, Tasks, Drive, Sheets
    backup/                         encrypted export/restore and the Drive backup job
    interview/drill_service.dart    code drills: one snippet, a few questions, a score
    interview/interview_service.dart  interviewer prompt, transcript, report
    voice/                          speech in/out, Gemini Live session and protocol
    intake/share_intake.dart        text shared from other apps
    llm/gemini_client.dart          Gemini REST: list models, generate, embed, tools, JSON mode
    agent/agent.dart                tool-calling loop + system prompt + setup bot
    agent/tools.dart                tool definitions and handlers
    memory/memory_service.dart      fact extraction, retrieval, embeddings
    learning/fsrs.dart              FSRS spaced-repetition algorithm (pure Dart)
    learning/learning_service.dart  reviews, card + quiz generation, streaks
    learning/deck.dart              deck file format and checks
    learning/lesson_service.dart    syllabus and lessons
    notifications/today_widget.dart home-screen widget contents
    notifications/notifier.dart     local notifications, action buttons, tap stream
    notifications/notification_actions.dart  Forgot/Got it/Done/Snooze handlers (work with the app closed)
    scheduler/scheduler.dart        next-run calculation, job claiming, alarm setup
    scheduler/background.dart       alarm and WorkManager background entry points
    scheduler/job_runner.dart       reminder / llm_task / news_watch / card_drop
    scheduler/watchers.dart         page_watch / price_alert / market_summary / briefing
  features/
    setup/setup_screen.dart         API key + model picker
    home/home_shell.dart            bottom navigation
    chat/chat_screen.dart           chat UI + confirm dialogs
    learn/learn_screen.dart         topics, due count, streak, new topic
    learn/review_screen.dart        flashcard review with FSRS grading
    learn/quiz_screen.dart          AI multiple-choice quiz
    learn/course_screen.dart        syllabus and lesson reader
    interview/                      setup, session and report screens
    share/share_sheet.dart          summary and cards from shared text
    lock/app_lock.dart              fingerprint / face / PIN gate
    schedules/schedules_screen.dart jobs list, enable/disable, run now, history
    memory/memory_screen.dart       view/add/delete facts
    settings/settings_screen.dart   models, usage, reset key
test/
  scheduler_test.dart               next-run calculation tests
  fsrs_test.dart                    spaced-repetition and streak tests
  database_test.dart                encryption, migration, backup and restore
  services_test.dart                Google, prices, Live protocol, text helpers
  screens_test.dart                 every new screen, also at a large font size
```
