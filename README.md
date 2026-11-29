# FinSight

Android-first Flutter personal finance app with Supabase authentication, a local 6-digit PIN + biometric app lock, on-device SMS & UPI notification transaction capture, spending insights, upcoming cashflow forecast, affordability checks, wishlist tracking, Splitwise-style shared expense splitting, category management, encrypted local backup & restore, and full Light & Dark mode support.

---

## Features

- **Authentication & App Lock:** Email/password sign-up with 6-digit email OTP verification, login with session persistence, password recovery, Google OAuth, and a local 6-digit PIN + biometric lock guarding all protected routes (`AuthGuard`). See [docs/setup/AUTH_SETUP.md](docs/setup/AUTH_SETUP.md).
- **On-Device Transaction Capture:** Reads banking/UPI SMS messages and Android UPI payment notifications locally (Drift SQLite), supports manual entry, filtering, category editing, and floating payment overlay popups.
- **Insights & Analytics:** Budgets, recurring payment detection, unusual spend / duplicate charge flags, savings goals, category breakdowns, top merchants, and 30-day cashflow trajectory.
- **Forecast, Affordability, Wishlist & Splitwise:** Scheduled outflows & headroom forecast, "Can I Afford This?" verdict engine, wishlist tracking, group/friend bill splitting, cross-source SMS/Splitwise deduplication, category management, and passphrase-encrypted local backup/restore + CSV export.
- **Light & Dark Theme:** Complete Light and Dark themes (`ThemeMode.light`, `ThemeMode.dark`, and `ThemeMode.system`) selectable in Settings.

---

## Prerequisites

- **Flutter SDK:** `3.38.x` or later (Dart SDK `^3.11.0`)
- **Android SDK / Android Studio** with USB debugging enabled on your Android phone (or an Android emulator)
- **Supabase Project** configured per [docs/setup/AUTH_SETUP.md](docs/setup/AUTH_SETUP.md)

---

## Environment Configuration

1. Copy the template environment file into `app/env.json`:

   ```bash
   cp app/env.example.json app/env.json
   ```

   On Windows PowerShell:

   ```powershell
   Copy-Item app\env.example.json app\env.json
   ```

2. Open `app/env.json` and fill in your **Project URL** and **Publishable (anon) key** from your Supabase Dashboard (**Project Settings -> API Keys**):

   ```json
   {
     "SUPABASE_URL": "https://your-project-ref.supabase.co",
     "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_your_key_here",
     "AUTH_REDIRECT_URL": "com.finsight.finsight://login-callback/"
   }
   ```

   > **Security note:** `app/env.json` is gitignored. Never put your Supabase `service_role` / secret key or SMTP secrets into `env.json` or commit them to Git.

---

## How to Run the App

### Option A — macOS / Linux / Non-OneDrive Windows Folder

From the repository root:

```bash
cd app
flutter pub get
flutter run --dart-define-from-file=env.json
```

### Option B — Windows inside OneDrive (Recommended if OneDrive locks Gradle files)

If the repository lives inside `OneDrive`, Gradle's `build/` directory can hit file-lock errors during Android compilation. Mirror the repo to a local folder outside OneDrive (`C:\src\finsight`) first, copy your `env.json`, and run from there:

```powershell
robocopy "C:\Users\<your-user>\OneDrive\Desktop\finsight" "C:\src\finsight" /E /XD build .dart_tool .git
Copy-Item "C:\Users\<your-user>\OneDrive\Desktop\finsight\app\env.json" "C:\src\finsight\app\env.json"
cd C:\src\finsight\app
flutter pub get
flutter devices
flutter run -d <your-android-device-id> --dart-define-from-file=env.json
```

---

## Build Release APK (Android)

```bash
cd app
flutter pub get
flutter build apk --release --dart-define-from-file=env.json
```

The generated APK will be at `app/build/app/outputs/flutter-apk/app-release.apk`.

---

## Run Static Analysis & Tests

```bash
cd app
flutter pub get
dart analyze
flutter test --reporter expanded
```

---

## Android Permissions & On-Device Insight Jobs

- **SMS, Notification Listener & Overlay Permissions:** Automatic bank SMS reading, live UPI app notification detection, and the floating quick-categorization popup require Android permissions (SMS, Notification Access, Display over other apps), which you can enable in **Settings -> Payment popups** or Android App Settings.
- **On-device insight jobs:** Spending aggregation, recurring-payment detection, anomaly checks, budgets, and notifications run only against the local Drift database and locally cached account balances. Android's scheduler is best effort: aggressive battery managers on Xiaomi, Oppo, and Vivo devices can delay periodic WorkManager jobs. When timely alerts matter, allow FinSight to run without battery optimization in that device's battery settings. Verify periodic jobs and notification permission behavior on a real device before a release; emulators do not reliably reproduce OEM battery restrictions.
