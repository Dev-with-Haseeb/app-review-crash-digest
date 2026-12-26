# App Review & Crash Digest

**Your app's store reviews and crash reports, turned into one clean daily
report: what broke, how many users said so, how bad it is, and what to fix
first.**

Built by **Haseeb Ahmed** (Flutter developer, Rawalpindi, Pakistan — UTC+5)
with AI assistance. This is a portfolio proof project: it shows a Flutter
front end, a **custom Dart backend** (not Firebase), and a small automation
layer around an app — the exact combination offered to small teams and
founders with a live Flutter app.

> **Two modes, honestly labelled everywhere.**
> - **Demo mode** — "PulseFit" is a fictional app; its 52 reviews and 20
>   crash groups (`backend/data/seed.json`) are invented for demonstration.
> - **Real mode** — live **public** reviews fetched from Apple's public
>   App Store customer-reviews feed (no key, no login, no scraping behind
>   a wall). Default target: **Google Ads** (Flutter-built, app id
>   `1037457231`, US store) — verified 2026-12-20: 50 real reviews,
>   2026-03-01 → 2026-12-13. App id/country are configurable; e.g.
>   Wonderous (`1612491897`, try `--country gb`) works too but has almost
>   no reviews, which is why it is not the default.
>
> Crash data is **not public** for any app, so real mode is reviews-only
> and says so on every screen/report ("connect Crashlytics/Play Console
> in a client version"). Demo crashes are never mixed into a real digest.

![Digest screen](docs/demo/app_digest_top.png)

## What it does

1. **Ingest** reviews + crash reports through a source adapter.
2. **Group** them into issue clusters (login crashes, sync data loss,
   subscription problems, battery drain, …), score severity from review
   count, star ratings, crash-event volume, recency and criticality
   (data loss / payments / lockout weigh most).
3. **Summarize** into a structured digest: headline, stats, urgent flags,
   ranked issues with a real example quote each, suggested fix order.
4. **Deliver** as an email-ready HTML report and a Flutter app screen
   reading the same digest from the backend.

On the demo dataset the digest correctly surfaces: *login crashes after the
4.2 update* (7 reviews, 324 crash events), *sync losing user data*, and
*premium subscription not recognised* as the three critical issues — with
the rating trend dropping 3.5 → 2.4 since the release.

On **real Google Ads reviews** (fetched 2026-12-20) it surfaces *billing,
charges and refunds* (18 reviews, critical), *usability/complexity* (10,
critical) and *crashes & errors* (6, critical), average 2.2/5 across the
50 most recent US reviews. That output doubles as a free mini-audit in
outreach: run it on a prospect's public reviews, send the report.

## Architecture

```
backend/   Custom Dart backend (shelf) + SQLite
  bin/server.dart            entry point (--port, --seed, --db, --seed-now)
  lib/src/adapters.dart      ReviewSourceAdapter interface + demo seed adapter
                             + Apple App Store public-reviews adapter (real mode,
                             cached) + documented Google Play adapter stub
  lib/src/store.dart         SQLite storage (reviews / crashes / digests)
  lib/src/summarizer.dart    provider-agnostic AI layer (see below)
  lib/src/report.dart        email-ready HTML report, inline CSS, no scripts
  lib/src/server.dart        REST API + CORS
  data/seed.json             demo dataset (labelled demo data)
  test/run_tests.dart        103-check test runner (no test package needed)

app/       Flutter front end (web + mobile from one codebase)
  lib/features/digest/
    domain/digest.dart                 models mirroring the API JSON
    data/digest_repository.dart        HTTP client + bundled-sample fallback
    presentation/digest_controller.dart  modern Riverpod AsyncNotifier
    presentation/digest_screen.dart      digest screen: filters, trend charts
    presentation/issue_detail_screen.dart  per-issue reviews (named route /issue)
    presentation/history_screen.dart     past digests (named route /history)
  test/    unit + widget + golden tests (goldens double as screenshots)

docs/demo/ screenshots, demo.mp4 (70s), report.html, digest.json, demo script
```

### API

| Endpoint | What it does |
|---|---|
| `POST /ingest` | Load reviews+crashes (empty body = configured adapter; or JSON payload) |
| `GET /reviews?limit=N` | Stored reviews, newest first |
| `GET /crashes` | Stored crash groups + total events |
| `POST /digest/generate` | Build, store and return a digest |
| `GET /digest/latest` | Latest digest (auto-seeds on first run) |
| `GET /digest/history?limit=N` | Past digests, newest first |
| `GET /report` | The daily report as HTML |
| `GET /health` | Status, adapter, summarizer, stored counts |

### AI summary layer — honest version

**No API key is needed to run this.** The default summarizer is
deterministic and rule-based: keyword issue-clustering + severity scoring,
$0, runs anywhere, same structured output. Every digest, report and app
screen labels which summarizer produced it: **"Rule-based summary"** or
**"AI summary ({model})"** — never an unlabelled claim.

A real LLM is optional. Any OpenAI-compatible API plugs in via environment
variables only (keys are never committed; `.env` files are not read):

```bash
# OpenAI
AI_API_KEY=sk-... AI_BASE_URL=https://api.openai.com/v1 AI_MODEL=gpt-4o-mini \
  dart run bin/server.dart --mode real --fetch-now

# Google Gemini (free tier, OpenAI-compatible endpoint)
AI_API_KEY=... \
AI_BASE_URL=https://generativelanguage.googleapis.com/v1beta/openai \
AI_MODEL=gemini-2.0-flash \
  dart run bin/server.dart --mode real --fetch-now
```

The LLM only rewrites headline/summary prose; counts, clusters and
severity stay deterministic — numbers you can trust, prose that reads
better. If the provider call fails, it falls back to the rule-based
digest and the label says so. The daily report never breaks because an
AI API is down. (Provider path is covered by a local mock-server test;
no real key is used in this repo.)

## Run it (fresh clone)

Requirements: Dart SDK 3.5+ (backend) and Flutter 3.38+ (app). No accounts,
no keys, no paid services.

Dependencies come from pub.dev (`shelf`, `shelf_router`, `sqlite3`,
`flutter_riverpod`, `http`), so the first `pub get` needs a normal network
connection.

```bash
# 1a. Backend — DEMO mode (fictional PulseFit, offline)
cd backend
dart pub get
dart run bin/server.dart --seed-now        # http://localhost:8080
#    open http://localhost:8080/report

# 1b. Backend — REAL mode (public App Store reviews, one cached fetch)
dart run bin/server.dart --mode real --fetch-now
#    defaults: Google Ads (1037457231), US store, separate digest-real.db
#    other app:  --app-id 1612491897 --country gb   (Wonderous)
#    env equivalents: DIGEST_MODE / APPSTORE_APP_ID / APPSTORE_COUNTRY
#    feed is cached 6h in data/cache/; --refresh forces a new fetch
#    optional write protection: DIGEST_API_KEY=secret (x-api-key header
#    required on POST /ingest and /digest/generate; app: build with
#    --dart-define=DIGEST_API_KEY=secret)

# 2. Tests (backend: 103 checks, fully offline)
dart run test/run_tests.dart

# 3. Flutter app (new terminal)
cd ../app
flutter pub get
flutter test --no-pub                      # unit + widget + golden
flutter run -d chrome                      # reads backend at localhost:8080
#    backend elsewhere? --dart-define=API_BASE=http://host:port
```

If the backend is not running, the app shows a bundled sample digest
(generated from the same demo seed) and labels it as such — never a dead
screen, never a fake "live" claim.

## What a client version connects to

- **Crashlytics / Play Console** crash data + **Google Play** Developer API
  reviews or **App Store Connect** — via adapters behind
  `ReviewSourceAdapter`, using the client's own credentials. (Public App
  Store reviews already work today via the real-mode adapter; crashes and
  Play reviews are the credentialed parts.)
- Daily delivery by email or Slack on a schedule.
- Optional real AI provider for summary prose (client's key).
- Issue clusters tuned to the client's app; severity thresholds agreed with
  the team.

## Riverpod notes (old style → new style)

The app uses **modern Riverpod, manual providers, no code generation** —
deliberately, so every line is explainable:

| Old (StateNotifier era) | New (used here) |
|---|---|
| `StateNotifier<AsyncValue<T>>` | `AsyncNotifier<T>` |
| `StateNotifierProvider` | `AsyncNotifierProvider` |
| Constructor sets initial state | `build()` returns initial state |
| `FutureProvider` + manual refresh logic | `AsyncNotifier` with a `regenerate()` method |
| `ref.watch / ref.read / ref.listen` | unchanged |

See `app/lib/features/digest/presentation/digest_controller.dart`.

## Honest boundaries

- Demo mode is invented data; real mode is real **public** reviews only —
  no crash data, no private store data, no payments, no user accounts.
  Review text/authors are shown as published on the store listing.
- Custom-backend experience claimed is exactly this project — portfolio
  proof, not past job experience. Job work (Firebase-based) is described
  separately on the owner's profile.
- Built with AI assistance, reviewed and owned by Haseeb Ahmed; the paid
  trial is where clients judge hands-on work directly.

## Demo assets

- `docs/demo/demo.mp4` — 70-second captioned walkthrough
- `docs/demo/app_digest_top.png` / `app_digest_issues.png` /
  `app_digest_mobile.png` / `app_digest_dark.png` / `app_issue_detail.png`
  — app screenshots (golden renders, real UI)
- `docs/demo/report.html` + `digest.json` — demo-mode report/digest
- `docs/demo/report-real.html` + `digest-real.json` — real-mode report/
  digest from live Google Ads public reviews (fetched 2026-12-20)
- `docs/demo/demo-script.md` — 2-minute live demo script
