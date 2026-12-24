# Name, search and store text

## Brand in short
- **Name:** LearnKnock. Your phone knocks, you learn
- **Tagline:** Your phone asks. You remember.
- **For:** anyone who wants to remember what they learn: students, job seekers, people learning for fun
- **Different because:** questions come to you as notifications, and you can answer most of them without opening the app
- **Logo:** an L with a notification dot. File: `docs/brand/mark.svg`
- **Colours:** petrol `#0E4656`, marigold `#F6B93B`, sky `#A9DCF2`
- **Voice:** a friendly teacher. Short sentences, everyday words

## Google Play
**Title (30 characters at most)**

LearnKnock: Daily Questions

**Short description (80 at most)**

Small questions as notifications, so you remember what you learn.

**Full description**

You learn something. A week later, it's gone. LearnKnock helps it stay.

Choose what you want to learn and when. Your phone sends you a small question. Think of the answer, then tap Forgot or Got it. Hard questions come back soon. Easy ones come back later.

LEARN ANYTHING
• English, science, history, maths, coding, or your own topic
• AI writes the questions for your level
• Short lessons you can read in a few minutes
• Quick quizzes on what you forget most

GET READY FOR AN INTERVIEW
• Practise with an AI interviewer, by voice or typing
• For any job
• Get a score and a better answer for each question

SEE YOUR PROGRESS
• See how much you still remember
• Keep a daily streak

YOUR DATA
• Your data is locked and stored on your phone
• No ads
• You need your own Gemini key from Google. What is needed for a reply is sent to Google

## Search words
Use these naturally in the listing or on a website. They are chosen by judgement, without search-volume data.

| Use | Words |
|---|---|
| Main | daily questions, learn with notifications, remember what you learn |
| Also | flashcards app, quiz notifications, study reminder, interview practice |
| Avoid leading with | plain "learn" or "knock" (too many other apps) |

## Before publishing
- Most people won't have a Gemini key. A public version needs a way to start without one.
- Check the name in trademark registers. On 24 December 2026 a web search found no app called LearnKnock, and learnknock.com and learnknock.app were unregistered. Nearby names: Knock (knock.app, notification tools for developers), Knock Knock Study (Korea) and KnockQuiz.
- The package name still has the app's old name. `com.ulearn.ulearn_app` can't change after the first Play release.
- Calendar and Tasks access needs Google's app verification before a public release.
- `USE_EXACT_ALARM` is restricted on Play and needs a justification, or removal.
- Sign with your own release key instead of the debug key, and add a privacy policy.
