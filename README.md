# Borno Learn

An offline-first Flutter LMS app built for students who don't always have a reliable internet connection.

---

## Understanding the Problem

Reading through the assessment brief, the main takeaway was pretty clear: this app doesn't need more features — it needs to stop failing students during their normal day-to-day studying.

As the platform grew, the real issues showed up in everyday moments:
- Connections drop right in the middle of a lesson or study session.
- Students lose their progress and have to repeat work.
- Random errors break the flow and push people to contact support.
- Finding courses and materials takes more effort than it should.
- People open the app to do one simple thing and end up stuck.

So I mapped out the core pains from the brief and what a solid fix looks like for each:

| Student pain in the brief | What a strong solution looks like |
| --- | --- |
| Unstable internet, interruptions | Offline-first: local DB (SQLite/Drift or Isar), write locally first, queue mutations, sync with `/sync/push` + `/sync/pull` using cursors, retry safely with `mutationId` |
| Losing progress | Persist lesson playback position locally + `PUT /lessons/{id}/progress`, resume where they left off, surfacing progress on home |
| Unexpected errors | Central error handling mapped to the API's `code` field (401 → refresh token once, 402 → checkout, 403 → hide action, 429 → backoff, etc.), friendly states instead of crashes |
| Hard to navigate / find materials | Clear information architecture: Home (continue learning, enrollments), course detail, lessons, my notes/bookmarks — with search |
| App opened to do something and can't finish | Graceful empty/error/offline states, no dead ends, retry buttons |

---

## What I Did in This Project

### Offline-first storage and sync
I built the app around a local SQLite database using Drift ([`tables.dart`](lib/data/db/tables.dart), [`app_database.dart`](lib/data/db/app_database.dart)). Courses, lessons, enrollments, progress, notes, bookmarks, a mutation queue (`SyncQueue`), and sync metadata (`cursor`, `lastSyncedAt`, `currentUserId`) all live on the device.

Every change — enrolling in a free course, leaving it, bookmarking, updating lesson progress, or saving and deleting notes — writes to Drift first inside a transaction and queues a mutation with a UUID `mutationId`. Because the UI listens to Drift streams, changes show up right away even in airplane mode.

A few things I cared about getting right in the sync layer ([`sync_engine.dart`](lib/data/sync/sync_engine.dart), [`sync_controller.dart`](lib/data/sync/sync_controller.dart)):
- **No spammy duplicate updates.** Repeated edits to the same progress entry or note merge in the queue instead of piling up stale requests.
- **Safe retries and rollbacks.** Mutations are pushed to `POST /sync/push` in batches of 50. They're marked `sending` while in flight and reset to `pending` if the request fails. Each mutation also stores a rollback snapshot, so if the server rejects it (and there isn't a newer local edit waiting), the app restores the previous state and shows a quick message.
- **Deleting unsynced notes cleanly.** If a student creates a note offline and deletes it before it ever reaches the server, it just removes the queued upsert instead of sending a useless delete.
- **Cursor-based pulls.** After pushing, the app pulls from `GET /sync/pull` (200 items per page) until `hasMore` is false, saving each page and the new cursor in one transaction. Local records with pending edits aren't overwritten by older server data. If the server returns `INVALID_CURSOR`, the cursor resets and the app does a full re-sync.
- **Staying in sync without hammering the API.** Sync runs with a 350ms debounce, on pull-to-refresh, when connectivity returns, and when the app comes back to the foreground. Errors retry with exponential backoff (2s–32s) and respect `Retry-After` on rate limits.
- **Realtime nudges over WebSocket.** [`socket_service.dart`](lib/core/socket/socket_service.dart) connects to `wss://jobs-task-api.bornocode.com/ws`, pings every 25s, re-authenticates before the token expires, and triggers a sync when `auth.ok` or `sync.changed` arrives. Close code `4401` refreshes the token and reconnects; `4403` signs the user out.
- **Clean user switching.** Local data is wiped on logout, forced session expiry, or when a different account logs in, so one student's cursor or cached data never bleeds into another's.

### Keeping progress from getting lost
Lesson progress (`positionSeconds`, `status`, `clientUpdatedAt`, `rev`) is saved locally in Drift and synced through `/sync/push` (`progress.upsert`, coalesced per lesson). I went through the sync queue instead of firing standalone `PUT /lessons/{id}/progress` calls so updates stay safe when the connection drops mid-way.

On the UI side:
- **Home** ([`home_page.dart`](lib/features/home/home_page.dart)) puts a **Continue learning** card at the top whenever there's an in-progress lesson with a saved position (`positionSeconds > 0`), showing a progress bar and `Resume at mm:ss`. Below that are enrolled/completed counts and each enrolled course's progress.
- **Course detail** ([`course_detail_page.dart`](lib/features/courses/course_detail_page.dart)) shows completion percentage, a button to jump straight to the next unfinished lesson, and per-lesson status/resume times.
- **Lesson page** ([`lesson_page.dart`](lib/features/lessons/lesson_page.dart)) lets students mark lessons complete or back to in-progress offline without wiping any saved `positionSeconds`.

### Error handling and auth that don't kick users out unnecessarily
- **One place for API errors** ([`api_client.dart`](lib/core/network/api_client.dart), [`api_exception.dart`](lib/core/network/api_exception.dart)): responses are unwrapped into a typed `ApiException` using the server's `code`, `message`, `details`, and `Retry-After` header. Timeouts and connection drops turn into clear offline messages instead of raw stack traces.
- **Single-flight token refresh** ([`session_manager.dart`](lib/core/auth/session_manager.dart), [`auth_interceptor.dart`](lib/core/network/auth_interceptor.dart)): tokens refresh proactively 30s before expiry, and concurrent requests share a single refresh call. If a request still hits `401` with `TOKEN_EXPIRED`, it refreshes once and retries. Only true session-ending codes (`TOKEN_MISSING`, `TOKEN_INVALID`, `SESSION_REVOKED`, `REFRESH_TOKEN_INVALID`, `REFRESH_TOKEN_REUSED`, `ACCOUNT_DISABLED`) clear the session and send the user back to login.
- **Offline startup**: tokens and the user profile live in `flutter_secure_storage` ([`token_store.dart`](lib/core/auth/token_store.dart)), so once signed in, the app opens straight into cached content even with no internet.
- **Quiet, helpful feedback**: sync conflicts and rejected mutations show up as snackbars in [`app_dashboard.dart`](lib/features/dashboard/app_dashboard.dart) rather than blocking dialogs.

### Simple navigation and fewer dead ends
- **Two clear tabs** ([`app_dashboard.dart`](lib/features/dashboard/app_dashboard.dart)): **Home** (continue learning, stats, enrolled courses) and **Explore** (published courses with offline search across title, category, and instructor, plus quick bookmark toggles).
- **Course Detail & Lesson Reader**: clean course overview with tags, instructor info, ratings, description, enroll/leave for free courses, bookmarks, and an ordered lesson list. Article lessons render headings, paragraphs, and bullet lists directly from cached content.
- **Sync banner** ([`sync_status_banner.dart`](lib/shared/widgets/sync_status_banner.dart)): stays hidden when everything is fine, and otherwise tells you whether you're offline (with pending count), syncing, waiting to retry (with a **Retry** button), or holding unsynced changes (with a **Sync** button).
- **No blank screens or silent failures**: empty search results, missing offline lessons, locked lessons, paid courses, and unsupported media types all explain what's going on and give the student a way forward.
- Supports both light and dark mode based on system settings (`app_theme.dart`).

---

## Project Structure

Dependencies are wired manually in [`lib/app_dependencies.dart`](lib/app_dependencies.dart) and provided through `provider` in [`lib/app.dart`](lib/app.dart).

```text
lib/
├── main.dart                     # Entry point and background bootstrap
├── app.dart                      # MultiProvider, theme, and auth gate
├── app_dependencies.dart         # Wires DB, Dio, sync, socket, and repos
├── core/
│   ├── auth/                     # SessionManager and SecureTokenStore
│   ├── config/                   # API/WS URLs, batch sizes, timeouts, debounce
│   ├── connectivity/             # connectivity_plus wrapper + fake for testing
│   ├── network/                  # ApiClient, ApiException/codes, AuthInterceptor
│   ├── socket/                   # WebSocket client (auth, ping, re-auth, backoff)
│   ├── theme/                    # Material 3 light & dark themes
│   └── utils/                    # Formatters, iterable helpers, stream combiners
├── data/
│   ├── api/                      # AuthApi and SyncApi
│   ├── db/                       # Drift tables, AppDatabase, generated code
│   ├── models/                   # Auth, sync, and UI view models
│   ├── repositories/             # Auth, Course, Lesson, Progress, Note, Bookmark
│   └── sync/                     # SyncEngine, SyncController, SyncScheduler
├── features/
│   ├── auth/                     # AuthController and LoginPage
│   ├── dashboard/                # AppDashboard (Home/Explore, resume hook, snackbars)
│   ├── home/                     # HomePage
│   ├── courses/                  # ExplorePage and CourseDetailPage
│   └── lessons/                  # LessonPage
└── shared/
    └── widgets/                  # SyncStatusBanner and CatalogCourseCard
```

---

## What's Not Finished Yet

I wanted the core offline-first flow to be solid before adding more screens, so a few pieces are either data-layer-only or left out of this build:

- **Notes & Saved Courses screens:** `NoteRepository` (full offline CRUD, coalesced sync, and local-only delete handling) and `BookmarkRepository.watchBookmarkedCourses()` are built, and you can already bookmark courses from Explore and Course Detail — I just haven't added dedicated **My Notes** and **Saved Courses** pages yet.
- **Profile / Logout button:** `AuthController.logout()` (which also wipes local user data) is wired up, but there's no logout button in the UI yet.
- **Video & audio playback:** `video` and `audio` lessons show a placeholder card for now. Saved positions are still tracked and surfaced if they come from the server, and you can mark lessons complete.
- **Online-only features:** paid checkout (`POST /courses/{id}/checkout`), quizzes, assignments, course chat, and certificates aren't part of this build.
- **Tests:** I removed the default Flutter counter test and haven't added unit or widget tests yet.

---

## Getting Started

### Requirements
- Flutter SDK with Dart `^3.13.7`
- Android Studio, Xcode, or Chrome depending on where you're running it

### API Config
Set in [`lib/core/config/app_config.dart`](lib/core/config/app_config.dart):
- **REST API:** `https://jobs-task-api.bornocode.com/api/v1`
- **WebSocket:** `wss://jobs-task-api.bornocode.com/ws`

### Run Locally
```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

If you run on Flutter Web, Drift picks up `web/sqlite3.wasm` and `web/drift_worker.js`.

### Build Release APK
```bash
flutter build apk --release
```

### API Docs & Test Account
The OpenAPI spec is saved at [`docs/openapi.json`](docs/openapi.json) and hosted at `https://jobs-task-api.bornocode.com/docs`.

Test student account from the API docs:
- **Email:** `student@lms.test`
- **Password:** `password123`
