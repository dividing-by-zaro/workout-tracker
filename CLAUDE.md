# Kiln Development Guidelines

## Active Technologies
- Swift 5.9+ (iOS client), Python 3.12 (backend) + SwiftUI, SwiftData (iOS); FastAPI, motor, Pydantic (backend) (008-workout-history-sync)
- SwiftData (local, source of truth), MongoDB (server backup via motor async driver) (008-workout-history-sync)
- Swift 5.9+ (iOS), Python 3.12 (backend) + SwiftUI, SwiftData (iOS); FastAPI, motor (backend) (009-workout-sync-updates)
- SwiftData (local, source of truth), MongoDB (server backup via motor) (009-workout-sync-updates)
- Swift 5.9+ + SwiftUI, SwiftData (010-exercise-history)
- SwiftData (local, existing models — no new entities) (010-exercise-history)

- Swift 5.9+ / SwiftUI / iOS 17+ (iPhone 13 target)
- SwiftData (local persistence, autosave disabled, explicit save on every set)
- ActivityKit + WidgetKit + AppIntents (Live Activity on lock screen)
- App Groups (`group.app.izaro.kiln`) for shared UserDefaults (rest timer persistence + Live Activity cache)
- Security framework (iOS Keychain for API key storage)
- Python 3.12 / FastAPI / motor (async MongoDB driver) / httpx[http2] / PyJWT (backend)
- MongoDB (user profiles, document-based flexible schema)

## Architecture

- **@MainActor @Observable** `WorkoutSessionManager` injected via `.environment()` — owns active workout state, rest timer, live activity lifecycle; `static var shared` singleton for intent access. All service classes (`WorkoutSessionManager`, `RestTimerService`, `LiveActivityService`, `NotificationService`, `TimerBackendService`, `AuthService`) are `@MainActor`-isolated. Internal `WorkoutSessionPersistenceController` debounces SwiftData saves (0.8s scheduled saves via `scheduleSave()`, explicit `saveNow()` at completion/start/finish boundaries) — replaces the previous per-second elapsed-timer save. Set completion is unified: both the app path (`completeSet(_:context:)`) and the Live Activity intent path (`completeCurrentSetFromIntent()`) build a `SetCompletionTransition` and funnel through `applySetCompletion` — single canonical state transition.
- **WorkoutHistoryService**: `enum` with static helpers for historical queries — `fetchCompletedWorkouts(context:)`, `exerciseSessions(forExerciseId:in:)`, `mostRecentHistoricalMatch(...)`, `templateSummary(...)`. Replaces repeated full-history scans in PreFillService, ChartDataService, ExerciseHistoryView, and WorkoutTemplate stats. `ActiveWorkoutView` fetches the completed-workouts list once and passes it to batched prefill calls. Lives in `ChartDataService.swift`.
- **WorkoutSyncService**: `@MainActor @Observable` class handling device→server workout sync. Uploads completed workouts via `POST /api/workouts` (idempotent, deduped by `local_id`). Tracks synced workout IDs in UserDefaults (`syncedWorkoutIds`). Bulk sync on launch via `syncAllPending(context:)`, per-workout sync on finish via `WorkoutSessionManager.syncService`. Profile shows sync status (pending count vs backed up). Backend stores workouts in MongoDB `workouts` collection with embedded exercises/sets; exercises deduped in `exercises` collection. Edit sync: `markWorkoutEdited()` + `updateWorkout()` sends `PUT /api/workouts/{local_id}` on WorkoutEditView dismiss. Delete sync: `markWorkoutDeleted()` + `deleteWorkoutFromServer()` sends `DELETE /api/workouts/{local_id}` on HistoryListView delete. Pending edits/deletes tracked in UserDefaults (`pendingEditWorkoutIds`, `pendingDeleteWorkoutIds`) and retried in `syncAllPending()`. Delete supersedes edit (deduplication). On launch, `syncAllPending` reconciles with server via `GET /api/workouts/ids`: rebuilds `syncedWorkoutIds` from server truth, deletes server-side orphans (workouts on server but not on device), uploads missing workouts. Client-authoritative — device state always wins.
- **AuthService**: `@MainActor @Observable` class managing authentication state. Stores API key in iOS Keychain via `KeychainService`, caches user profile in UserDefaults. Auth gate in `KilnApp.swift` conditionally renders `LoginView` or `ContentView`. On launch, checks Keychain for stored key and silently validates with backend; falls back to cached profile if offline. Per-user API keys replace the shared build-time `TIMER_BACKEND_API_KEY`.
- **KeychainService**: `enum` with static methods (`save`/`load`/`delete`/`upgradeAccessibility`) wrapping Security framework. Service name `app.izaro.kiln`, account-based key lookup. Items use `kSecAttrAccessibleAfterFirstUnlock` so lock screen intents can read the API key for backend timer calls; `TimerBackendService.init` migrates older when-unlocked items.
- **LoginView**: Login screen with wordmark, API key text field and Connect button. Shown when no valid API key is stored.
- **SwiftData @Model** objects bound directly to views via `@Bindable` and `@Query` — no classical ViewModel layer. `@Bindable` field edits funnel through `WorkoutSessionManager.handleSetValueChange(...)` which schedules a debounced save and syncs Live Activity state when the edited set is the current one.
- **TabView** with `selection` binding and `.tag()` — 4 tabs: Workouts (0), History (1), Exercises (2), Profile (3), plus a Chat button that opens a sheet over the current tab. Supports deep link tab switching from Live Activity via `onOpenURL`.
- **Exercise History Browser**: `ExerciseListView` shows all exercises alphabetically via `@Query(sort: \Exercise.name)` with `.searchable()` filtering. `ExerciseHistoryView` queries all finished workouts and filters in-memory by `exercise.id` (UUID) to find matching `WorkoutExercise` entries — avoids SwiftData `#Predicate` limitations with relationship traversal. Sets are written by `SetChip` (`Kiln/Models/SetChip+Sets.swift`), shared with workout detail and chat; `EquipmentType.progressValue` picks what the progress graph shows (heaviest, farthest, longest, most reps). `ExerciseListView` counts usage once into `@State`, because it reads every logged set.
- **Rest timer**: inline below completed set (auto-hides when done), `Date` end-time in UserDefaults + wall-clock-derived foreground countdown; `lastCompletedSetId` on `WorkoutSessionManager` tracks placement. Display timer uses `RunLoop.common` mode so countdown updates during scroll. Local notification via `UNUserNotificationCenter` guarantees alert fires even when app is killed/backgrounded. **Skips on last set of an exercise** — both in-app (`completeSet`) and lock screen (`completeCurrentSetFromIntent`) paths check if all sets in the exercise are now completed and bypass timer/notification/backend scheduling if so.
- **NotificationService**: `@MainActor @Observable` class conforming to `UNUserNotificationCenterDelegate`. Schedules `UNTimeIntervalNotificationTrigger` with the user-selected alert sound on set completion; cancels on skip/finish/discard. Foreground delegate (`willPresent`) returns `[.sound]` so the notification plays its custom sound in foreground too (banner suppressed, user is already looking at the active workout UI). This single code path handles sound across foreground, background, and locked states — Live Activity updates on timer expiry carry no `AlertConfiguration`. Permission requested on app launch.
- **AlertSoundService**: `@MainActor @Observable` class managing alert sound preference. Persists selection in UserDefaults key `selectedAlertSound`. Bundles 5 CAF files in `Kiln/Resources/`: `alert_tone.caf` (Default), `Spark.caf`, `Ember.caf`, `Kindle.caf`, `Blaze.caf`. Exposes `preview(_:)` for tap-to-hear in ProfileView picker. `NotificationService.scheduleRestTimer()` reads the user default and builds `UNNotificationSound(named:)` with the selected filename, falling back to `alert_tone.caf` if missing.
- **Live Activity**: Lock screen widget for completing entire workout without unlocking. Three views: `SetView` (adjustable weight/reps + Complete button), `TimerView` (countdown + Skip button + next set preview), `CompleteView` (all sets done). Interactive buttons via `LiveActivityIntent` (runs in app process). TimerView shows "Next:" preview with weight/reps of upcoming set; includes exercise name when crossing exercise boundaries (detected via `setNumber == 1`).
- **LiveActivityCache**: `enum` with static methods backed by App Group UserDefaults. Lock screen intent handlers are **cache-only** — zero SwiftData access, including in-memory model reads/traversal (any SwiftData touch forces FaceID on the lock screen; see `specs/004-reliable-rest-timer/bug-report.md`). The app precomputes `la.queue`: every incomplete set in order (current first) as `QueuedSet` (setId, workoutExerciseId, restDuration, ContentState), rebuilt by `cacheCurrentState()` on every app-side change and on `willResignActive`. `completeCurrentSetFromIntent()` advances by popping the queue (`LiveActivityCache.advance(to:)`); last-set-of-exercise = next queued set has a different `workoutExerciseId`. Other keys: `la.state` (displayed ContentState), `la.setId`, `la.restDuration` (derived from queue head), `la.adjustedValues` (per-set lock screen +/- values keyed by set UUID), `la.completedSetIds`, `la.pushToken`. Only `consumePendingSync()` clears adjustments/completions — app-side caching never does. Intents call `prepareForIntent()` first: re-attaches to the running Activity + cached push token (`attachToExistingActivity()`, works after iOS killed the app), restores the rest timer from UserDefaults, and silently clears an already-expired rest period so the tap applies to the set. Push token persisted so it survives app kill since `activity.pushTokenUpdates` only emits on fresh activity creation. Foreground resume runs `syncCacheToSwiftData()` first (applies completions + per-set adjustments), then timer sync, then rebuilds.
- **Intent split pattern**: Shared struct declarations in `Kiln/Shared/`, app-target `perform()` with real logic in `Kiln/Intents/`, widget-target stubs in `KilnWidgets/`. Widget extension cannot access SwiftData.
- **Template diff & update**: `TemplateDiff` struct compares workout exercises vs template exercises by `Exercise.id` (added/removed/moved counts). End-workout overlay conditionally shows "Finish & Update Template" button when exercises differ from the source template. `finishAndUpdateTemplate(context:)` replaces all `TemplateExercise` objects on the template with the workout's current exercise list.
- **Exercise reorder**: `ExerciseReorderView` provides drag-and-drop reordering of exercises during an active workout via a sheet.
- **Celebration screen**: `CelebrationData` struct snapshots workout stats (volume, sets, reps, distance, duration, workout count ordinal) at finish time. `CelebrationView` presented as `.fullScreenCover` on `ContentView` via `sessionManager.celebrationData`. Adaptive stat display uses `EquipmentType.tracksWeight/tracksReps/tracksDistance`. The theme draws it (`finishScreen`).
- **Notes on workouts and exercises**: `Exercise.notes` is shared across every workout that uses the exercise; `Workout.notes` is per-instance. `NotesSection` (inline display + pencil button → sheet with `TextEditor`) is wired into `ActiveWorkoutView` header (workout notes), `ExerciseCardView` (exercise notes, in-active-workout), and `ExerciseHistoryView` (exercise notes, Exercises tab). On `startWorkout(from:template:)`, workout notes are carried forward from the most recent completed workout with the same `templateId` so the prior message to future-self is pre-filled. Notes flow into the sync payload (`notes` at workout level, `exercise_notes` at exercise level) and are persisted to MongoDB (`workouts.notes`, `workouts.exercises[].exercise_notes`, `exercises.notes`). Exercise-note edits outside an active workout call `WorkoutSyncService.syncExerciseMetadataChange(for:in:)`, which re-uploads the most recent synced workout that uses the exercise so the server's `exercises` collection picks up the change. Notes are intentionally NOT displayed in `WorkoutDetailView` history.
- **Chat**: `WorkoutChatView` is a sheet hosted by `ContentView`, opened from the Chat item in the tab bar or a `WorkoutChatButton`. It can do everything the user can do in the app. `POST /api/chat/workout` is stateless and never writes: each turn `WorkoutChatService` (app-level `@Observable`) sends the conversation, a `ChatSnapshot` of all local data, and whatever hasn't been applied yet. The reply holds a `WorkoutDraft` (a whole new workout or template) and/or `ChatChange`s (edits to existing things), previewed on cards and applied only on tap. `ChatChangeApplier` first validates that everything still exists, refuses stale proposals as a whole, then applies them through the same services the screens use. Changes that start or end a session run after the sheet has closed.
- **Chat refs**: the model sees short refs (e12, w3, s40) from `ChatRefTable`, never UUIDs. The backend names objects it proposes n1, n2, …; the phone maps them to the UUIDs it creates.
- **Chat test set**: `timer-backend/tests/capabilities.py` lists every user capability. When adding a user-facing action to the app, add a case there, an op in `workout_state.py` and its counterpart in `ChatChange`/`ChatChangeApplier`. `uv run python tests/test_capabilities.py` regenerates `KilnTests/capabilities.json`, which `KilnTests` replays against SwiftData; both sides must reach the same state.
- **Planned sets on templates**: `TemplateExercise.plannedSetsData`/`plannedAt` hold the target sets of chat-made templates. `startWorkout(from:template:)` uses them via `activePlan(in:)` until the exercise has been trained after `plannedAt`; then history pre-fill takes over.
- **CSV import**: `@ModelActor` background actor with batched saves

## Build

- Xcode project generated via `xcodegen` from `project.yml` at repo root
- iPhone tests: `xcodebuild -project Kiln.xcodeproj -scheme Kiln -destination 'platform=iOS Simulator,name=iPhone 17' test`
- Run `xcodegen generate` after adding/removing Swift files to regenerate `Kiln.xcodeproj`
- Open `Kiln.xcodeproj` in Xcode, build with Cmd+R
- Bundle IDs: `app.izaro.kiln` (app), `app.izaro.kiln.kilnwidgets` (widget extension)
- Development Team: `85S8MAN3A4`
- **Secrets**: `Secrets.xcconfig` (gitignored) provides `TIMER_BACKEND_URL` at build time via Info.plist. Copy `Secrets.xcconfig.example` to `Secrets.xcconfig` and fill in values. API key is no longer build-time — it's entered at runtime via login screen and stored in iOS Keychain.

## Project Structure

```text
Kiln/
├── KilnApp.swift                  # App entry, ModelContainer (autosave off), environment, auth gate, foreground resume
├── Models/                        # 10 files: ExerciseType, EquipmentType, BodyPart, Exercise,
│                                  #   WorkoutTemplate, TemplateExercise, Workout, WorkoutExercise, WorkoutSet,
│                                  #   CelebrationData
│                                  #   (Exercise and Workout both carry an optional `notes: String?`)
├── Views/
│   ├── LoginView.swift             # API key login screen (shown when unauthenticated)
│   ├── ContentView.swift          # 4-tab TabView with conditional Workout tab
│   ├── NotesSection.swift         # Reusable inline notes display + NotesEditorSheet (TextEditor sheet)
│   ├── Exercises/                 # ExerciseListView, ExerciseHistoryView
│   ├── Workout/                   # StartWorkoutView, ActiveWorkoutView, SetRowView,
│   │                              #   ExerciseCardView, RestTimerView,
│   │                              #   ExercisePickerView, ExerciseReorderView, SwipeToDelete,
│   │                              #   NumericKeyboardView, CustomInputTextField, CelebrationView
│   ├── Templates/                 # TemplateEditorView, TemplateExerciseRow
│   ├── History/                   # HistoryListView, WorkoutDetailView,
│   │                              #   WorkoutEditView
│   └── Profile/                   # ProfileView, Charts/ChartConfigEditorView
├── Services/                      # WorkoutSessionManager, RestTimerService, LiveActivityService,
│                                  #   LiveActivityCache, NotificationService, AlertSoundService,
│                                  #   TimerBackendService, CSVImportService, PreFillService,
│                                  #   AuthService, KeychainService, WorkoutSyncService
├── Shared/                        # ThemeTokens, WorkoutActivityAttributes, WorkoutLiveActivityIntents (shared with widget)
├── Intents/                       # WorkoutLiveActivityIntents+App (perform() bodies)
├── Assets.xcassets/               # App icon, body part icons, melt_* photos and grain, LaunchBackground
├── Theme/                         # AppTheme (protocol, ThemeStore, part models), Melt/ (MeltTheme, MeltShapes, GooText, one file per screen group)
└── Design/                        # DesignSystem (theme-backed colors, type, radii; spacing; shared styles)

timer-backend/
├── main.py              # FastAPI app: /api/me, /api/timer/schedule, /api/timer/cancel, /api/workouts (POST/PUT/DELETE), /api/workouts/status, /api/workouts/ids, /api/chat/workout, /api/sync-glade, /api/backup, /health
├── backup.py            # Daily Google Drive backup: async gzipped JSON dump of all MongoDB collections, uploaded to a Drive folder with configurable retention. Scheduled nightly at 00:00 UTC from main.py lifespan; manual trigger via POST /api/backup. Sync Google API client calls offloaded via asyncio.to_thread. Env: GOOGLE_CLIENT_ID/SECRET/REFRESH_TOKEN, BACKUP_DATABASES (default "kiln"), BACKUP_DRIVE_FOLDER (default "kiln-backups"), BACKUP_RETENTION_DAYS (default 30). Disabled when creds are blank. OAuth client can be shared with Glade's Drive app — drive.file scope is per-file so folders stay isolated.
├── workout_agent.py     # Chat agent (OpenAI Agents SDK): prompt, tools, wire format. Env: OPENAI_API_KEY (blank = endpoint returns 503), KILN_AGENT_MODEL (optional). Tracing is disabled.
├── workout_state.py     # In-memory copy of the app state; validates and applies every chat change. Mirrors `Kiln/Models/ChatChange.swift`.
├── evals/run.py         # Runs the capability cases against the real model (needs OPENAI_API_KEY, costs credit)
├── tests/               # `uv run pytest` — uses the SDK's ScriptedModel, no API key or MongoDB needed
├── glade_sync.py        # Glade exercise sync: backfill on startup, inline sync on create/update/delete, fire-and-forget via httpx
├── models.py            # Pydantic models for workout sync payloads (WorkoutPayload, WorkoutResponse, SyncStatusResponse)
├── db.py                # MongoDB client (motor), user seeding (names via SEED_USER_NAMES env var), ensure_indexes(), get_db() helper
├── seed_demo.py         # Script to seed a demo user + sample workouts (split approach: mongosh for user, API for workouts)
├── apns.py              # APNSClient: ES256 JWT signing, HTTP/2 push to APNS
├── Dockerfile           # Multi-stage Python 3.12 + uv build for Coolify
├── pyproject.toml       # Dependencies managed by uv
└── .env.example         # APNS_KEY_ID, APNS_TEAM_ID, APNS_KEY_PATH or APNS_KEY_BASE64, MONGODB_URL, APNS_ENVIRONMENT, SEED_USER_NAMES, GLADE_*

scripts/
├── frame_screenshots.py           # Adds iPhone device frames to PNG screenshots (Pillow)
└── generate_banner.py             # Generates README banner with app icon, grain texture, title (Pillow + numpy)

screenshots/                       # Framed screenshots + banner for README (committed, gitignore exception)

KilnWidgets/
├── KilnWidgetBundle.swift         # @main WidgetBundle + ActivityConfiguration
├── Views/                         # SetView, TimerView, CompleteView (lock screen presentations),
│                                  #   SetSummariesFlow (wrapping space-around Layout for the set row)
├── WorkoutLiveActivityIntents+Widget.swift  # Stub perform() bodies
└── Design/                        # WidgetDesign (reads the shared theme tokens)
```

## Key Decisions

- All data local-first, no server sync in MVP
- Two household users (developer + wife) — per-user API key auth, no signup, no RBAC
- **Authentication**: API keys stored in iOS Keychain (not UserDefaults). Keys are `kiln_`-prefixed random tokens generated server-side and shared out-of-band. Backend validates via MongoDB `users` collection lookup in auth middleware.
- **Auth flow**: `AuthService` checks Keychain on launch → if key found, show main app immediately + silently validate with backend → if 401, force logout → if network error, proceed with cached profile. Login screen shown only when no key stored.
- Exercises seeded from Strong CSV import + created on-the-fly
- Weight in lbs only
- Templates auto-created from import for "New Legs/full Body A" and "New Legs/full Body B" only
- Exercise identity is normalized name + resolved equipment type, so same-name variants such as Chest Press (Dumbbell) and Chest Press (Machine/Other) can coexist. Historical relationships and pre-fill match by exercise UUID, preventing data from crossing between variants. Pre-fill data is cached in `@State` dictionaries keyed by exercise UUID.
- **EquipmentType** (9 cases) with `equipmentCategory` computed property mapping to 5 display categories: weightReps, repsOnly, duration, distance, weightDistance — used by Live Activity for adaptive input fields
- **BodyPart** (9 cases) with custom PNG icons in asset catalog (template rendering mode for tint color)
- Body part + equipment type are pre-enriched in the CSV — no runtime inference needed for imported data
- **Theming** has three layers, so a new theme (e.g. "Collage") can look completely different without touching screens:
  1. **Tokens** (`Kiln/Shared/ThemeTokens.swift`): `ThemeID`, `ThemePalette`, `ThemeFonts`. Compiled into the app and the widget. The selected `ThemeID` is stored in App Group UserDefaults (`theme`).
  2. **Theme parts** (`Kiln/Theme/AppTheme.swift`): protocol `AppTheme` draws what differs in shape: background, tab bar, wordmark, set chains, set row colors and connectors, rest timer, chat bubbles and input, and the whole Workouts, History, workout detail, Exercises, exercise detail, Profile and finish screens. A screen with accent-colored content behind the tab bar says so with `.tabBarOnAccent(_:)`. Parts get plain models with closures, never services or SwiftData objects.
  3. **Screens**: own data and logic, use `DesignSystem.*` and `ThemeStore.shared.theme`, and never check which theme is active.
  To add a theme: add a `ThemeID` case and its tokens, conform a type in `Kiln/Theme/<Name>/`, return it from `ThemeID.theme`. `KilnTests/ThemeTests` checks fonts and contrast for every theme. There is no theme picker yet.
- **Melt** (the only theme): charcoal and one bone color, dark mode, Inter Tight, grainy photos (`melt_*` assets, chosen by `WorkoutKind`). `GooText` melts Young Serif / Caprasimo outlines with a Canvas blur + alpha threshold; finished sets join through `MeltNeck`; everything else that fuses (set chains, calendar days, exercise spine, chat input) uses `Path.neck` in `MeltShapes.swift`. Graphs are `MeltHill`s, scaled from zero, hold and drag to read values. `MeltGround` pairs a fill with its readable text colors. No Canvas filters in the widget. Copy is sentence case, without brick metaphors.
- **Fonts**: `Kiln/Resources/Fonts` (OFL, licences alongside), listed in `UIAppFonts` of both targets in `project.yml`.
- **Text contrast**: every text color pair must meet WCAG AA (4.5:1) on every surface it can sit on, checked by `ThemeTests`. Use solid tokens (`ink2`/`ink3`) for de-emphasis rather than `.opacity()` on text; placeholders get an explicit `ink3` color.
- Light or dark is set by the theme (`AppTheme.colorScheme`), applied in `KilnApp`. `LaunchBackground` colors the launch screen.
- **Live Activity timer display**: `Text(timerInterval:countsDown:)` shows "1:--" on Simulator (reduced fidelity mode) — works correctly on real device. `ProgressView(timerInterval:countsDown:)` for auto-updating progress bar.
- **Local notifications for rest timer**: `NotificationService` schedules a `UNTimeIntervalNotificationTrigger` with the user-selected custom sound when a set is completed. Fires reliably across foreground (via `willPresent` returning `[.sound]`), background, and killed states — single code path for the alert sound regardless of app state.
- **Timer backend**: `timer-backend/` is a FastAPI microservice deployed on Coolify. Accepts timer schedule requests, sleeps for the duration, then sends APNS push-to-update to transition the Live Activity from timer view to next set view. In-memory timers + MongoDB for user profiles. Per-user API key auth (keys stored in `users` collection). Backend URL provided via `Secrets.xcconfig` → Info.plist → `Bundle.main`. API contracts in `specs/006-hybrid-timer-backend/contracts/timer-api.md` and `specs/007-user-auth/contracts/auth-api.md`.
- **TimerBackendService**: `@MainActor` HTTP client in `Kiln/Services/TimerBackendService.swift`. Reads `TimerBackendURL` from Info.plist and API key from Keychain. Fire-and-forget `scheduleTimer()` and `cancelTimer()` calls. Called from `WorkoutSessionManager` on set completion (schedule) and skip/finish/discard (cancel).
- **Glade exercise sync**: `glade_sync.py` pushes completed workouts to Glade (external personal data aggregation system) via its REST API. Configured via env vars (`GLADE_API_URL`, `GLADE_API_KEY`, `GLADE_CF_CLIENT_ID`, `GLADE_CF_CLIENT_SECRET`, `GLADE_SYNC_USER`). Only syncs workouts for the configured user with `started_at >= 2026-03-16`. Backfills all eligible workouts on server startup (dedup-safe via `source_id`). Inline sync on `POST /api/workouts` (create), `PUT /api/workouts/{local_id}` (update with PUT-then-POST fallback), `DELETE /api/workouts/{local_id}` (delete). All Glade calls are fire-and-forget `asyncio.create_task` — failures are logged but never block Kiln operations. Manual trigger via `POST /api/sync-glade`. Disabled when env vars are blank.
- **Live Activity push token**: `LiveActivityService.startActivity()` tries `pushType: .token` first, falls back to `pushType: nil` if APNS entitlement isn't provisioned. `observePushToken(activity:onToken:)` iterates `activity.pushTokenUpdates` async sequence. Token stored in `WorkoutSessionManager.currentPushToken`, persisted to `LiveActivityCache.pushToken`, and sent to backend with each schedule request. On app restart, `reconnectLiveActivity()` restores the token from cache since `pushTokenUpdates` does not re-emit for existing activities.

## Spec Artifacts

Feature specs, plans, and tasks live in `specs/001-workout-mvp/`, `specs/002-visual-redesign/`, `specs/003-live-activity/`, `specs/004-reliable-rest-timer/`, `specs/005-celebration-screen/`, `specs/006-hybrid-timer-backend/`, `specs/007-user-auth/`, `specs/008-workout-history-sync/`, `specs/009-workout-sync-updates/`, and `specs/010-exercise-history/`.
Constitution at `.specify/memory/constitution.md`.

<!-- MANUAL ADDITIONS START -->
<!-- MANUAL ADDITIONS END -->

## Recent Changes
- 010-exercise-history: Added Swift 5.9+ + SwiftUI, SwiftData
- 009-workout-sync-updates: Added Swift 5.9+ (iOS), Python 3.12 (backend) + SwiftUI, SwiftData (iOS); FastAPI, motor (backend)
- 008-workout-history-sync: Added Swift 5.9+ (iOS client), Python 3.12 (backend) + SwiftUI, SwiftData (iOS); FastAPI, motor, Pydantic (backend)
