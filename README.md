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

## Setting Up Live SMS & UPI Payment Popups

FinSight detects transactions from both bank SMS messages and live UPI app notifications (GPay, PhonePe, Paytm, BHIM, CRED, and bank alerts) and shows a floating quick-categorization popup card over other apps. Follow both parts below so message detection and popups work reliably on your Android phone.

### 1. Settings Inside the FinSight App

1. **Enable SMS Scanning:**
   - Open the **Activity** tab in the bottom navigation bar and tap **Allow SMS access** when prompted so FinSight can read and listen for incoming bank SMS messages (`READ_SMS`, `RECEIVE_SMS`).
2. **Configure Payment Popups & Notification Detection:**
   - Go to **Profile -> Settings -> Payment popups**.
   - Turn ON **Show popup over other apps** (tap **Open Display-over-apps settings** if Android asks you to grant overlay permission).
   - Turn ON **Detect UPI & bank app notifications** (tap **Grant Notification Access** to let `FinSight Payment Detection` listen for payment notifications even when your bank does not send an SMS).
   - Verify in the diagnostics card on that screen that the listener shows as connected.
   - Tap **Test popup over other apps (5s)** and switch to another app (e.g., GPay or PhonePe) to confirm the floating popup card appears after 5 seconds.
3. **Enable App Notifications:**
   - Go to **Profile -> Settings -> Notification** and keep local alerts enabled.

### 2. Settings on Your Android Phone

1. **Grant App Permissions:**
   - Open `Phone Settings -> Apps -> FinSight -> Permissions` and set **SMS** and **Notifications** to **Allow**.
2. **Allow Display Over Other Apps (Floating Popup):**
   - Open `Phone Settings -> Apps -> FinSight -> Display over other apps` (or *Appear on top*) and toggle **Allow display over other apps** ON.
3. **Android 13+ Restricted Settings Fix (if Notification Access is greyed out):**
   Android 13+ restricts notification access for sideloaded or USB-installed APKs by default. If the **FinSight Payment Detection** toggle is greyed out:
   1. Open `Phone Settings -> Apps -> FinSight` (**App info** screen — or tap **Open FinSight App Info** inside **Settings -> Payment popups**).
   2. Tap the **three-dot menu (`⋮`)** in the top-right corner and select **Allow restricted settings**, then confirm with your device PIN/fingerprint.
   3. Return to `Phone Settings -> Notifications -> Notification access` (or *Device & app notifications*) and toggle **FinSight Payment Detection** ON.
4. **Allow Background Execution & Battery Unrestricted Mode (for popups when FinSight is closed):**
   - Open `Phone Settings -> Apps -> FinSight -> Battery` and select **Unrestricted** (disable *Optimize battery usage*).
   - If you use an OEM skin with aggressive background killers, also enable these phone-specific settings:
     - **Xiaomi / Redmi / POCO (MIUI / HyperOS):** `App info -> Autostart` (**ON**) + `App info -> Other permissions -> Display pop-up windows while running in the background` (**Allow**).
     - **Oppo / Realme / OnePlus (ColorOS / OxygenOS):** `App info -> Battery usage -> Allow background activity / Allow auto-launch` (**ON**).
     - **Vivo / iQOO (Funtouch OS):** `App info -> Battery -> Allow high background power consumption` (**ON**) + enable **Autostart**.
     - **Samsung (One UI):** `App info -> Battery -> Unrestricted` and remove FinSight from **Sleeping apps** / **Deep sleeping apps**.

---

## On-Device Insight Jobs

Spending aggregation, recurring-payment detection, anomaly checks, budgets, and notifications run only against the local Drift database and locally cached account balances. Android's scheduler is best effort: aggressive battery managers on Xiaomi, Oppo, and Vivo devices can delay periodic WorkManager jobs. When timely alerts matter, allow FinSight to run without battery optimization in that device's battery settings. Verify periodic jobs and notification permission behavior on a real device before a release; emulators do not reliably reproduce OEM battery restrictions.
