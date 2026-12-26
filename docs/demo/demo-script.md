# 2-Minute Demo Script — App Review & Crash Digest

For a live call or screen recording. Demo data throughout — say so once,
early, and move on.

**0:00 — The problem (15s)**
"Every app owner has reviews in the store and crashes in another tool.
Nobody reads all of them, so fix priorities get guessed. This project
turns both into one daily report."

**0:15 — The digest (30s)** *(app top screen)*
"This is today's digest for PulseFit — a fictional demo app, invented
reviews, so you can see the shape safely. Headline first: login crashes
after the 4.2 update, 7 reviews and 324 crash events. Stats underneath:
12 new reviews, 489 new crash events, rating dropping 3.5 to 2.4 since
the release. Three urgent flags — the things to fix before anything else."

**0:45 — Ranked issues (30s)** *(scroll)*
"Issues are grouped and ranked by severity — review count, star ratings,
crash volume, recency, and criticality. Data loss and payments weigh
most. Each issue shows a real example quote and a concrete suggested fix,
not generic advice. Number two is sync losing user data — that's the kind
of thing that kills retention quietly."

**1:15 — How it works (25s)**
"Behind it: a custom Dart backend — shelf REST API, SQLite — ingesting
through an adapter interface. The AI summary layer is provider-agnostic;
the demo runs a rule-based summarizer free with no key, and a real model
plugs in via environment variables. The Flutter app reads the same digest
the email report uses."

**1:40 — Client version + close (20s)**
"For your app, the adapters connect to your real Play or App Store
reviews and your crash feed, delivered daily by email or Slack. I start
with a small paid trial so you judge the work before any longer
commitment. Want me to run this shape on your app's public reviews first?"

---
Assets: `demo.mp4` (63s captioned version), `report.html`,
`app_digest_*.png` screenshots, `digest.json`.
