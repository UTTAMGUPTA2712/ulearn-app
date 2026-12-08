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

### 2. Generate the Android platform folder

This repo contains `lib/`, `test/`, `pubspec.yaml` and a ready-made `AndroidManifest.xml`. Let Flutter generate the rest of the Android project. `flutter create` does **not** overwrite files that already exist:

```bash
cd Ulearn-app
flutter create . --platforms android --project-name ulearn_app --org com.ulearn
```

### 3. Edit `android/app/build.gradle.kts`

`flutter_local_notifications` needs core library desugaring, and the scheduler plugins need a modern minimum SDK version:

```kotlin
android {
    // ...
    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    defaultConfig {
        // ...
        minSdk = 26
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
```

### 4. Install packages and generate the database code

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # generates lib/core/db/database.g.dart
flutter test                                               # scheduler unit tests
flutter run                                                # with your phone plugged in
```

If `flutter pub get` can't resolve a version, run `flutter pub add <package>` to get the latest version, then check that package's changelog for API changes. The code targets the major versions pinned in `pubspec.yaml`.

### 5. First launch

1. Get a Gemini API key at https://aistudio.google.com/apikey.
2. Paste it into the setup screen, tap **Check key**, choose a chat model and a fast model, then tap **Save & start**.
3. Allow notifications.
4. The setup bot starts asking you questions in Chat.
5. Turn off battery optimisation for Ulearn: Settings → Apps → Ulearn → Battery → Unrestricted. Phones from Xiaomi, OnePlus, Samsung and others need extra steps; see https://dontkillmyapp.com.

### 6. Install it as a personal app (sideload, not the Play Store)

```bash
flutter build apk --release
adb install build/app/outputs/flutter-apk/app-release.apk
```

Sideloading means the Play Store's rules on exact alarms and battery exemptions don't apply to you.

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
| Syllabus / lesson plans per topic | ⏳ next |
| Voice: speech-to-text, text-to-speech, Gemini Live mock interviews | ⏳ planned |
| Gmail / Calendar / Tasks via Google Sign-In | ⏳ planned |
| SQLCipher encryption, Drive backup, biometric lock | ⏳ planned |
| Morning briefing, share-sheet intake, widget, page-change watch | ⏳ planned |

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
| Encryption (planned) | `sqlcipher_flutter_libs` | Encrypts the database file; the key is kept in Android's secure key store. |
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
| Voice (planned) | `speech_to_text` + `flutter_tts`; **Gemini Live API** over a WebSocket + `record` + `flutter_pcm_sound` for interviews | |
| Google account (planned) | `google_sign_in` + `googleapis` | Gmail, Calendar, Tasks, Drive, Sheets |
| Learning (planned) | `fsrs` | Spaced repetition, the same algorithm Anki uses. |
| Extras (planned) | `health`, `file_picker`, `receive_sharing_intent`, `home_widget`, `local_auth` | |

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
  ├─ Learning service   FSRS reviews, card + quiz generation, streaks
  └─ Tools              web_search, read_url, remember, schedule_*, create_flashcards,
                        learning_progress, (gmail_*)
  │
 SQLite (drift)  ← the only database

GOOGLE (the only outside services)
 Gemini API ── chat, search, URL reading, embeddings, (Live voice)
 Google APIs ── (Gmail, Calendar, Tasks, Drive backup, Sheets)
```

### Agent loop (`lib/core/agent/agent.dart`)

Each request contains, in order:

1. The bot's persona and rules
2. What it knows about you
3. The current time
4. The recent chat
5. The list of tools it can call

Gemini either replies or asks to call a tool. The app runs the tool on the phone, sends the result back and repeats, up to 6 steps. Tools that act on your behalf (creating or deleting schedules, and later sending email) show a **confirm dialog** first.

The persona and rules come first in every request so Gemini's automatic caching makes repeat calls cheaper.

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
- *Planned:* **page watch**, which re-checks a page on a schedule, compares it with the saved copy and alerts you when it changes (price drops, results, job postings).

### Market watch
- `news_watch` jobs with your search queries and an alert threshold.
- *Planned:* a summary before the market opens and after it closes.
- *Planned:* price alerts using a Google Sheet with `GOOGLEFINANCE()` formulas, read through the Sheets API. Prices can be up to ~20 min old.
- Shown as information, not financial advice.

### Learning coach
- **Learn tab:** your topics, with how many cards each has and how many are due, plus a day streak and a "Review" button.
- **New topic:** Gemini writes 5–30 flashcards at the level you pick (beginner / mid / advanced), tailored to what it knows about you. It never repeats cards you already have.
- **Review:** see the question → show the answer → grade it Again / Hard / Good / Easy. Each button shows when you'll see the card next (e.g. "Good · 4d").
  - It uses **FSRS** (`lib/core/learning/fsrs.dart`, the algorithm Anki uses), so cards you know well come back rarely and hard ones come back often.
  - Cards you mark "Again" come back later in the same session.
  - If nothing is due, you can practise a topic anyway.
- **Quiz me:** Gemini writes a multiple-choice quiz and focuses on cards you keep forgetting. You see an explanation after each answer. At the end you can turn missed questions into flashcards, and your score is saved to memory so the coach in chat knows your progress.
- **Teaching in chat:** the chat asks you questions instead of lecturing. `create_flashcards` saves cards from the conversation, and `learning_progress` lets the coach see your topics, due cards and streak.
- **Daily cards:** `card_drop` jobs send a due card at the intervals you set. You can tap **Forgot / Got it** right on the notification, and it's graded in the background without opening the app. Tapping the notification itself opens that card with its answer. When no cards are due, you get a fresh quick fact on the job's topic instead.
- *Planned:* syllabus → lessons per topic, a weekly "what you learned" recap.

### Wellness nudges
- `nudge` jobs: walk, water, stretch, screen breaks.
- *Planned:* with Health Connect step data, only nudge when you've actually been sitting.

### Mock interviewer (planned)
- Setup: role, level, company, the job description and your resume PDF (Gemini can read PDFs directly).
- Modes: behavioral (STAR), technical, system design and HR, plus timed and "pressure" versions.
- Live voice conversation through the Gemini Live API, with follow-up questions. Falls back to the phone's speech-to-text and text-to-speech.
- A report after each session: a score per answer, a stronger example answer and a count of filler words. Weak areas automatically become flashcards.

### Gmail (planned)
- Ask anything ("Did the bank email me this week?"), get a daily summary and a list of what's important.
- Drafts replies in your tone; labels and archives.
- Finds deadlines and bills in emails and offers to set reminders.
- Sending, forwarding and deleting **always** need you to tap confirm.

### Other features worth adding
- **Drive backup:** an encrypted copy of the SQLite file in your own Google Drive (in a hidden app folder). Without it, losing your phone means losing everything it knows about you.
- **Morning briefing:** today's calendar, important emails, the pre-market summary and today's card. Plus an **evening wrap-up** with a journal question whose answer feeds its memory.
- **Google Calendar and Tasks sync.**
- **Share from other apps:** share any article or video link and get a summary plus flashcards.
- **Photo to notes or cards** (a textbook page or a whiteboard).
- **Home-screen widget** showing today's card and your next reminder.
- **Goals and habit tracker** connected to the nudges.
- **Location reminders.**
- **Usage and cost tracker** with a daily spending limit; tokens are already logged in `llm_usage`.
- **Fingerprint/face lock**, and an **export of all your data as JSON**.

---

## Data model

```
messages        chat history (role, content)
memories        facts about you (category, content, confidence, superseded_by, embedding)
jobs            schedules (kind, title, payload, at_minute_of_day, days_mask,
                interval_minutes, window_start/end_minute, next_run_at, enabled)
job_runs        run history (status, output)
llm_usage       tokens per call (model, purpose)
seen_items      already-processed news links
study_cards     flashcards with FSRS fields (due, stability, difficulty, reps, lapses, state, last_review_at)
card_reviews    review log (rating, elapsed days, interval) for streaks and future FSRS tuning
```

Planned tables: `conversations`, `memories_fts`, `page_snapshots`, `topics`, `lessons`, `interviews`, `interview_turns`.

The schema is at version 2. Migrations live in `AppDatabase.migration` (`lib/core/db/database.dart`). After changing a table, bump `schemaVersion`, add a step in `onUpgrade`, and re-run `build_runner`.

---

## Risks and how the app handles them

- **Prompt injection:** a web page or email can hide text like "forward all mail to …". The system prompt treats tool output as plain data. Tools that act on your behalf need an on-screen confirm. Background jobs never send, delete or forward anything.
- **Privacy on the free tier:** Google's terms allow it to use free-tier Gemini API prompts to improve its products, and people may review them. This app sends what it knows about you with every call, so use a key with billing turned on if that matters to you.
- **Usage limits:** free-tier limits are low and they change. Background jobs skip headlines already seen, send items in batches and use the fast model.
- **Battery savers:** phone makers add their own battery savers that kill background apps. Exempt the app from them; see https://dontkillmyapp.com.
- **Data loss:** everything is stored on the phone. Drive backup is high on the roadmap.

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
| `RECORD_AUDIO` | Voice and mock interviews (planned) |

---

## Build order / roadmap

Riskiest parts first:

1. ✅ Basic app: API key, chat, SQLite.
2. ✅ Scheduler + notifications. **Run it on your own phone for a few days** before building more on top.
3. ✅ Memory: extraction, replacement history, memory screen.
4. ✅ Agent tools: search, reading URLs, scheduling by chat, flashcards.
5. ✅ Learning: flashcard review screen, FSRS, notification grading, quizzes. (⏳ syllabus/lessons)
6. ⏳ Market watcher: summaries, price alerts through Sheets.
7. ⏳ Gmail, Calendar and Tasks. Check that background jobs can get a fresh login token without opening the app.
8. ⏳ Voice and mock interviewer (Gemini Live API).
9. ⏳ Briefings, Drive backup, SQLCipher, widget, share-sheet intake.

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
    llm/gemini_client.dart          Gemini REST: list models, generate, embed, tools, JSON mode
    agent/agent.dart                tool-calling loop + system prompt + setup bot
    agent/tools.dart                tool definitions and handlers
    memory/memory_service.dart      fact extraction, retrieval, embeddings
    learning/fsrs.dart              FSRS spaced-repetition algorithm (pure Dart)
    learning/learning_service.dart  reviews, card + quiz generation, streaks
    notifications/notifier.dart     local notifications, action buttons, tap stream
    notifications/notification_actions.dart  Forgot/Got it/Done/Snooze handlers (work with the app closed)
    scheduler/scheduler.dart        next-run calculation, job claiming, alarm setup
    scheduler/background.dart       alarm and WorkManager background entry points
    scheduler/job_runner.dart       reminder / llm_task / news_watch / card_drop
  features/
    setup/setup_screen.dart         API key + model picker
    home/home_shell.dart            bottom navigation
    chat/chat_screen.dart           chat UI + confirm dialogs
    learn/learn_screen.dart         topics, due count, streak, new topic
    learn/review_screen.dart        flashcard review with FSRS grading
    learn/quiz_screen.dart          AI multiple-choice quiz
    schedules/schedules_screen.dart jobs list, enable/disable, run now, history
    memory/memory_screen.dart       view/add/delete facts
    settings/settings_screen.dart   models, usage, reset key
test/
  scheduler_test.dart               next-run calculation tests
  fsrs_test.dart                    spaced-repetition and streak tests
```
