<p align="center">
  <img src="screenshots/banner.png" width="640" />
</p>

Kiln is a personal workout tracker for iOS designed for self-hosting and sideloading.

## Complete your entire workout from the lock screen

No more opening your workout tracker every 2 minutes just to check a box.

<p align="center">
  <img src="screenshots/lockscreen-set.png" width="225" />
  <img src="screenshots/lockscreen-timer.png" width="225" />
  <img src="screenshots/lockscreen-next-exercise.png" width="225" />
</p>

- Live Activity shows current exercise, set progress, and preview of the next set
- Adjust weight or reps directly on the lock screen
- Complete sets from the lock screen
- Get a push notification with sound when your rest timer is up (works even when app is killed)

## Create and start workouts easily

One tap to start a workout from a template.

<p align="center">
  <img src="screenshots/create-start-workout-framed.png" width="225" />
  <img src="screenshots/screenshot-in-progress-workout-framed.png" width="225" />
  <img src="screenshots/create-new-template-framed.png" width="225" />
</p>

- See your last set within each workout
- View an in-line rest timer
- Add, swap, remove, and reorder exercises and sets mid-workout
- Crash-safe workout recovery — auto-resume with zero data loss
- Easily add new workouts and exercises, or edit existing ones

## Track your progress

See your full workout history and weekly trends at a glance.

<p align="center">
  <img src="screenshots/screenshot-history-framed.png" width="225" />
  <img src="screenshots/screenshot-celebration-framed.png" width="225" />
  <img src="screenshots/screenshot-profile-framed.png" width="225" />
</p>

<p align="center">
  <img src="screenshots/screenshot-exercises-framed.png" width="225" />
  <img src="screenshots/screenshot-exercise-detail-framed.png" width="225" />
  <img src="screenshots/screenshot-graphs-framed.png" width="225" />
</p>

- Browse, edit, and delete past workouts
- Dedicated Exercises tab — browse all exercises alphabetically, tap any to see your full history with set details
- Workouts-per-week chart on your profile, plus graphs for any exercise you choose
- Celebration screen when you finish a workout

## Or just say what you want

<p align="center">
  <img src="screenshots/screenshot-chat-framed.png" width="225" />
</p>

- Describe a workout and start it, log one you already did, or change anything else in the app
- Check what it prepared, then tap to apply it

## Built for self-hosting

- Python 3.12 / FastAPI / MongoDB backend, deployable on Coolify
- Per-user API keys stored in iOS Keychain
- Offline-tolerant — cached profile allows app use without the backend (rest timer notifications may be unreliable, though)
- Workout history syncs to the server (client-authoritative)
- Optional daily Google Drive backups of the MongoDB database
- Optional chat that can do anything you can do in the app: create, log and edit workouts (including the one in progress), and manage templates, exercises and graphs. You check every change before it's applied (needs an OpenAI API key)
- Optional Glade integration — automatically push completed workouts to an external data aggregation system

## Getting Started

Kiln is designed to be self-hosted & sideloaded onto your own iPhone. 

The backend is required for rest timer notifications & live activity state updates to fire reliably. It also serves as a backup for your workouts, in case of data loss or a new device, and allows for multiple users in your household.

### Prerequisites

- Xcode 16+ with iOS 17+ SDK
- A paid [Apple Developer account](https://developer.apple.com) (required for on-device builds and push notifications)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- A server for the backend, such as Coolify
  - Something like Vercel or Railway is completely fine, but the setup is very similar & I use Coolify currently
  - A MongoDB instance within your backend

### Apple Developer setup

1. Create a **Certificate Signing Request** (CSR) via Keychain Access → Certificate Assistant → Request a Certificate From a Certificate Authority. Save the `.certSigningRequest` file.
2. In the Apple Developer portal, go to Certificates, Identifiers & Profiles → Certificates → create a new **Apple Development** certificate using your CSR.
3. Create an **App ID** with the following capabilities:
   - App Groups (e.g. `group.com.yourname.kiln` — must match the `APP_GROUP` value in `project.yml`)
   - Push Notifications
4. Create an **APNS Key** (.p8 file) in Keys. Note the **Key ID**.
5. Note your **Team ID** (visible in Membership details).

### Deploy the backend

The backend is a FastAPI service in `timer-backend/`. It handles APNS push for Live Activity updates, user auth, and workout backups.

1. Base64-encode your `.p8` APNS key:
   ```bash
   base64 -i AuthKey_XXXXXXXXXX.p8
   ```
   Copy the output — you'll use it as `APNS_KEY_BASE64` below. This step helps get the .p8 file onto the server more easily.
2. Set up a MongoDB instance in your backend
3. Configure environment variables — copy `.env.example` to `.env`:
   ```
   APNS_KEY_ID=YOUR_KEY_ID
   APNS_TEAM_ID=YOUR_TEAM_ID
   APNS_KEY_BASE64=<paste your base64-encoded .p8 key here>
   APNS_ENVIRONMENT=development       # use "production" for App Store / TestFlight builds
   MONGODB_URL=YOUR_MONGODB_URL
   SEED_USER_NAMES=Alice,Bob          # comma-separated names for your household
   ```
4. Deploy with Coolify by pointing a new service at the `timer-backend/` directory in your GitHub repo and setting the environment variables in the dashboard.
5. Verify: `curl http://your-server:8000/health` should return `{"status":"ok"}`
6. On first launch, the backend creates an account for each name in `SEED_USER_NAMES` and prints their API keys to stdout in Coolify's Logs. Save these — each user enters their key on the iOS login screen.

### Optional: chat

Set `OPENAI_API_KEY` on the backend and redeploy. Each message sends your full Kiln data to your own backend. The backend passes OpenAI your messages, exercise list with last sessions, templates, graphs, recent workout names and the workout in progress, plus any past workouts the chat looks up. Set `KILN_AGENT_MODEL` to use a different model from the default in `workout_agent.py`. Without a key, the rest of the app works as usual.

### Optional: daily Google Drive backups

The backend can gzip-dump your MongoDB database and upload it to Google Drive every night at 00:00 UTC. This is entirely optional — if the env vars below are blank, the scheduler logs "Backup skipped" once a day and does nothing else.

1. Create an OAuth 2.0 **Desktop app** client in the [Google Cloud Console](https://console.cloud.google.com/apis/credentials) and enable the Google Drive API. Note the client ID and secret.
2. Run the one-time auth script locally to obtain a refresh token:
   ```bash
   export GOOGLE_CLIENT_ID=your-client-id
   export GOOGLE_CLIENT_SECRET=your-client-secret
   uv run timer-backend/scripts/setup_google_auth.py
   ```
   This opens a browser consent flow and prints the refresh token.
3. Add to your backend env vars:
   ```
   GOOGLE_CLIENT_ID=your-client-id
   GOOGLE_CLIENT_SECRET=your-client-secret
   GOOGLE_REFRESH_TOKEN=your-refresh-token
   BACKUP_DATABASES=kiln             # optional, comma-separated
   BACKUP_DRIVE_FOLDER=kiln-backups  # optional, Drive folder name
   BACKUP_RETENTION_DAYS=30          # optional, prune older files
   ```
4. Redeploy. Trigger a test backup manually:
   ```bash
   curl -X POST https://your-server/api/backup -H "Authorization: Bearer <your-api-key>"
   ```
   You should see a new `kiln-backups` folder appear in the Drive account you authed as. Nightly runs happen automatically after that.

The `drive.file` scope only exposes files this app creates, so you can safely reuse the same OAuth client across multiple self-hosted apps — each one writes to its own folder without seeing the others.

### Build the iOS app

1. Copy `Secrets.xcconfig.example` to `Secrets.xcconfig` and set your backend URL:
   ```
   TIMER_BACKEND_URL = http://your-server:8000
   ```
2. Generate the Xcode project:
   ```bash
   xcodegen generate
   ```
3. Open `Kiln.xcodeproj` in Xcode
4. Update the bundle IDs in `project.yml` if you're using your own App ID (replace `app.izaro.kiln` with your own, e.g. `com.yourname.kiln`), then re-run `xcodegen generate`
5. Under Signing & Capabilities, select your Apple Developer team for both the `Kiln` and `KilnWidgets` targets
6. Ensure the Push Notifications and App Groups capabilities are present (XcodeGen configures these, but verify after signing)
7. Build and run on a physical device (Cmd+R) — Live Activities require a real device for full functionality
8. On first launch, enter your API key on the login screen

## Tech Stack

- **iOS**: Swift 5.9+ / SwiftUI / SwiftData / ActivityKit / WidgetKit / AppIntents / iOS 17+
- **Backend**: Python 3.12 / FastAPI / MongoDB (motor) / httpx / PyJWT
- **Infra**: Coolify / Docker

## License

MIT