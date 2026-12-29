# OpenPride for iOS

Native SwiftUI application for https://openpride.run.

The iOS app is a first-class native client for the OpenPride product and backend. It must not be a WebView wrapper. It shares the OpenPride brand, API contracts, accounts, permissions and feature semantics with the web application.

## Design reference

Use OpenHome as the official Open Group design-system reference:
- Web: https://github.com/open-group-ai/openhome
- Native iOS: https://github.com/open-group-ai/openhome-ios
- Native design architecture: https://github.com/open-group-ai/openhome-ios/blob/develop/ios/ARCHITECTURE.md

Keep a distinct OpenPride palette and brand while following the OpenHome standards for typography, spacing, components, accessibility, light-first design and interaction quality.

## Release

- `develop` is the integration branch.
- `main` is the release branch.
- Builds and App Store submissions must follow the current Open Group iOS release workflow and authorized submission process.

## Build

```sh
cd ios
xcodegen generate            # project.yml → OpenPride.xcodeproj (Project.swift is the Tuist equivalent)
xcodebuild -scheme OpenPride -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build test
# or Tuist (Tuist.swift + Project.swift; e.g. installed per user with `mise use -g tuist@latest`):
tuist generate --no-open     # → OpenPride.xcworkspace
xcodebuild -workspace OpenPride.xcworkspace -scheme OpenPride -destination '…' build test
```

- Bundle id `run.openpride.app`, team `4W6N6K8TQ9`, iOS 18+, iPhone and iPad.
- Debug uses `https://dev.openpride.run`; Release uses `https://openpride.run` (`OP_ENVIRONMENT`).
- Strings live in `ios/App/Resources/Localizable.xcstrings` (pt-PT source, en, es).
- `ios/scripts/archive.sh` makes a signed Release archive. It needs the App Store provisioning profile for `run.openpride.app`.
- Deep links: `https://openpride.run/{events,groups,news,organizations,cities,places}/<slug>`, `/cities`, `/concierge`, `/concierge/workflows`, `/resources`, `/me/passport`, `/me/plans/<id>`, plan invites `/plan-invites/<token>` (and `/plans/join/<token>`, the path the API currently mints), link capture `/capture?url=<https link>` (also `text`/`title`) and capture resume `/capture/r/<token>`, and the `openpride://` equivalents.
- QA (Debug builds only, never production): `-OPInitialLink openpride://…` opens a screen; `-OPQASession <cookie>` signs the simulator into a dev test account. Never commit a session value.
- Screens without an account or network: `ScreensUITests` starts the app with `OP_SAMPLES` pointing at `ios/App/UITests/Samples`, and `SampleAPI` (Debug simulator builds only) answers from those files. Run with `TEST_RUNNER_SHOTS=1` to print each picture to the log.

## Status

SwiftUI app with five tabs (Home, Discover, Community, News, My Life), the Pride Concierge, sign-in and sign-up, and deep links. Guests start with **Try now** on Home: one tap asks the Concierge an example question. Tonight and Weekend ask theirs in one tap too. Sessions are stored in the Keychain only and wiped on sign-out.

OP-EVO-2026-12-05-01 adds:
- **City Graph** (Discover → Cities): city hubs (this week, free, places, organisations, resources), a data-quality score with an explanation, freshness, place detail with trust/provenance badges and evidence-backed accessibility, "Suggest a correction", and an optional MapKit map of public event/venue coordinates only. The app never requests or shows the member's location.
- **Pride Passport** (My Life): private entries, self-reported check-ins labelled as such, enable/pause/retention, export (share sheet), delete-all with confirmation, per-item share links shown once and revocable.
- **Shared plans** (My Life → Plans): items, votes, notes, owner invite links (ShareLink, revoke), joining from invite links, member visibility, leave, `.ics` export, and Add to Calendar through EventKit write-only access requested only after an explicit tap.
- **Concierge workflows** (Concierge sheet or My Life): the six verified workflows, progress, proposals awaiting confirmation (per-step), confirm/cancel/resume, verified receipts, and unavailable integrations shown truthfully.

### Navigation decision (spec §5)

The five tabs stay. Moving News into an Explore tab would save one tab, but §5 asks for task-based evidence (completion, taps, confusion) before changing navigation, and none exists yet. The new features slot into existing places instead: Cities sits at the top of Discover (which is the "Explore" surface), Passport, Plans and workflow runs live in My Life, and the Concierge stays one tap away in every tab's toolbar and the iPad sidebar. Revisit after task-based testing: if most news reading starts from Home or Discover, fold News into Discover as a feed.

OP-EVO-2026-12-07-01 adds **Save an event from a link** (Home card, My Life → Activity, and the Concierge when it suggests `save_link`): paste (the system Paste control, so the clipboard is read only on that tap and iOS shows no "Allow Paste" prompt) or open `/capture?url=…`; the guest-safe preview shows the cleaned link and the tracking parameters removed; members then get one next action per state (verified event → add to plan; draft → review fields labelled "from the page / edited by you / unknown" → add; manual → fill in; confirmed → receipt and plan link). Stale revisions refresh and say so, and a confirm retry reuses its idempotency key. Matched and draft captures can be **continued on another device**: a 30-minute, account-bound `/capture/r/<token>` link (share sheet or copy, expiry shown) that **Stop sharing** revokes immediately.

**Share Extension (simulator/Debug only).** Target `ShareExtension` (`run.openpride.app.ShareExtension`) adds "OpenPride" to the share sheet for one web URL or text with an https link and POSTs it to `/api/v1/captures` with `surface: "ios"`, then shows matched / draft / manual with a short summary. It reads the session from the Keychain access group `run.openpride.shared` (`OP_SHARED_KEYCHAIN_GROUP`, set in Debug only), which the app mirrors on sign-in and wipes on sign-out; without it the extension says "Open OpenPride to sign in" and saves nothing. Debug builds embed the extension (XcodeGen: a script phase; Tuist: an explicit target dependency whose embed Release excludes via `EXCLUDED_SOURCE_FILE_NAMES`); Release (the App Store archive) builds it unsigned and does not embed it. Owner step before shipping it: a provisioning profile for `run.openpride.app.ShareExtension`, the keychain group (team-prefixed) in both release entitlements, then embed it in Release.

UI journey: `CaptureJourneyUITests` (dev API, one synthetic account created and deleted through the app) covers Safari → Share → OpenPride, paste → check → save → handoff → stop sharing → plan → receipt, a page draft, the revoked resume link and the signed-out extension. Set `TEST_RUNNER_OP_SHOT_DIR=<dir>` to also write its screenshots as PNGs.

OP-IOS-016 adds **Before you go** on event detail: one row per practical field (step-free entry, accessible toilet, seating, quiet space, captions, sign language) with the status in words, the note, "source, checked <date>" (an https source opens in the in-app browser) and, when the event has not confirmed it, the venue's general claim with its checked date. When anything is still uncertain, the footer says so and links the next action (event source, the organiser page natively, or support). Read-only: the app never asks for, stores or sends a member's own needs. Hidden when the API omits `event.practical`. Strings match the web (`practical.*`). Tests: `PracticalTests`; UI check with screenshots: `BeforeYouGoUITests` (dev event `demo-queer-book-club`, light/dark, default and AX XL; see `docs/screenshots/before-you-go`).

**Link policy v1** (`App/Sources/Core/LinkPolicy.swift`, a port of the web repo's `packages/shared/src/linkPolicy.ts`): classifies a URL as `public_listing`, `public_registration`, `private_access`, `ambiguous` or `invalid`, and finds meeting links or passcodes in free text. Lexical only: nothing is fetched. Link capture (app and Share Extension) refuses room links, passcodes, conference/shortener links and links with credentials locally and never sends them to the API. Tests: `LinkPolicyTests` runs the shared vectors (`App/Tests/Fixtures/linkPolicy.vectors.json`, a verbatim copy; update both together).

OP-EVO-2026-12-09-03 §3 adds **Ways to attend** on event detail (`AttendOptionsSection`): the event format and one row per host option (in person / online, with an SF Symbol and text label), registration, the cutoff in the event's own zone, price ("check with the host" when unknown, never shown as free), language, access note and status (Registration closed / Full / Cancelled), plus "Online option withdrawn by the host". The host's page opens only through the in-app browser and only when it is a public https page under LinkPolicy v1 (never a meeting room link; never for a cancelled option). Signed-in members of a hybrid event get a private choice ("Only you see this"): a selection list with VoiceOver selected traits and 44 pt rows, saved with `PUT /api/v1/me/event-options/:id` (revision-guarded; a 409 `stale` shows the server copy and says so), cleared with `DELETE ?revision=N`, and any host changes since it was saved are listed. The choice is kept in memory only and reset on every session change. All API requests send `x-op-geo: optional`. Strings use the same keys as Android (`attend.*`, pt-PT/en/es); the two hints are shorter here. Tests: `AttendanceTests`.

### Linked Apple sign-in

Keep the default signing settings until the App ID and provisioning profile support Sign in with Apple and the Services ID is grouped with the same App ID. Add the Default value for com.apple.developer.applesignin to the app entitlements for the enabled configuration and include OPENPRIDE_APPLE_LOGIN in its Swift active compilation conditions. Enable the matching OpenPride native provider only after verifying the bundle ID and web registration. Link the account in web Privacy first. The button appears only with an API challenge matching this bundle. The application exchanges the identity token for its normal session and never stores it.
