# FinSight – Verification Checklist

Status legend:
- `[ ]` Not tested
- `[~]` Partially tested / mocked or device-only limitation noted
- `[x]` Verified with evidence (automated test name + passing run)

Last verified: `flutter analyze` → **0 issues found**, `flutter test --reporter expanded` → **89 / 89 passed** (`0` failed), `flutter build apk --debug` → **Built APK (`exit 0`)**.

---

## 1. App Launch & Routing
- [~] `SplashScreen` brand animation, OAuth callback wait & initial route resolution (`test/widget_test.dart`; physical Android OAuth browser intent delivery unverified in headless environment)
- [x] `AuthGuard` enforces BOTH valid Supabase session AND unlocked PIN state, failing closed on Keystore error (`test/e2e/auth_and_lock_e2e_test.dart`, `test/security/red_team_test.dart`)
- [x] Route generator (`FinSightApp.generateRoute`) safely handles wrong-type / null route arguments & `VerificationScreen` controller lifecycle without double-dispose crash (`test/security/red_team_test.dart`)
- [~] Notification tap respects auth & PIN lock gate (`lib/main.dart` patched; requires live Android notification tap for end-to-end OS verification)

## 2. Onboarding & Authentication Flows
- [x] `OnboardingScreen` carousel launch & render (`test/widget_test.dart`, `test/e2e/auth_and_lock_e2e_test.dart`)
- [x] Email Sign Up form validation (`+` tags, long TLDs, password >= 8, terms checkbox) + `AuthService` boundary validation & error sanitization (`test/e2e/auth_and_lock_e2e_test.dart`, `test/security/red_team_test.dart`)
- [x] `AuthService.verifySignupOtp` rejects hardcoded bypasses `'123456'` / `'000000'` (`test/unit/pin_and_auth_unit_test.dart`, `test/security/red_team_test.dart`)
- [x] Email Login validation & Reset Password 8-char minimum (`test/e2e/auth_and_lock_e2e_test.dart`)
- [x] Sign Out & local data wipe clears all tables, caches, and session PIN (`test/integration/profile_export_backup_wipe_integration_test.dart`, `test/security/red_team_test.dart`)

## 3. App Lock (PIN & Biometrics)
- [x] `PinService` 6-digit validation, PBKDF2-HMAC-SHA256 + constant-time verify + legacy v2 migration (`test/unit/pin_and_auth_unit_test.dart`)
- [x] `PinService` serialized mutex prevents 100-concurrent brute-force race; 5-attempt escalating lockout persisted in secure storage (`test/unit/pin_and_auth_unit_test.dart`, `test/security/red_team_test.dart`, `test/load/load_simulation_test.dart`)
- [x] `EnterPinScreen` blocks back-button dismiss (`PopScope`), responsive scroll layout (fixed 24px overflow), unlocks on valid PIN (`test/e2e/auth_and_lock_e2e_test.dart`)
- [~] `SetupPinScreen` & `BiometricService` (`local_auth` hardware prompt cannot run in headless Windows tests; fail-closed behavior verified)

## 4. Account Setup & Management
- [x] `FinanceDataService.saveAccount` input validation, `Random.secure()` UUIDv4, 100-concurrent cache race safety, safe `fromJson`, owner-scoped Supabase queries (`test/unit/validators_and_formatters_test.dart`, `test/security/edge_cases_adversarial_test.dart`, `test/security/red_team_test.dart`, `test/load/load_simulation_test.dart`)
- [~] `AddAccountScreen` / `AccountsScreen` / `AccountEditorScreen` / `AccountDetailScreen` (UI compiles & passes analyzer; live Supabase round-trip unverified in headless environment)

## 5. SMS Ingestion & Transaction Tracking (Phase 1)
- [x] `SmsFilter` rejects OTP, promo, reminders, failed/unreversed SMS & resists ReDoS with 4,096-char cap (`test/unit/sms_filter_and_parser_test.dart`, `test/security/red_team_test.dart`, `test/security/edge_cases_adversarial_test.dart`)
- [x] `SmsParser` extracts INR amount (with safe upper bound & `> 0` check), debit/credit, party, last4, ref, confidence (`test/unit/sms_filter_and_parser_test.dart`, `test/sms/category_and_parser_test.dart`)
- [x] `PaymentMethodDetector` detects UPI, ATM, NetBanking, Card (`test/sms/category_and_parser_test.dart`, `test/unit/sms_filter_and_parser_test.dart`)
- [x] `TransactionDeduplicator` deduplicates by reference & 10-min window in O(1) amortized (`test/sms/category_and_parser_test.dart`, `test/unit/sms_filter_and_parser_test.dart`)
- [x] `SmsPipeline` + `IncomingSmsImporter` + `TransactionRepository.insertNewFromScan` (rejects negative/zero/overflow amounts, serializes writes to block cross-midnight concurrent duplicate race, preserves `categorySource`, eliminates N+1) (`test/integration/sms_to_insights_integration_test.dart`, `test/security/red_team_test.dart`, `test/load/load_simulation_test.dart`)
- [x] `ManualAddSheet` validates amounts (`parseManualAmountToPaise`), prevents double-submit, persists confirmed `'user'` transaction (`test/unit/validators_and_formatters_test.dart`, `test/e2e/manual_add_and_insights_e2e_test.dart`)
- [x] `TransactionFilter` & `PopupQueueController` (`test/unit/validators_and_formatters_test.dart`)
- [~] `SmsReader` / `SmsSyncService` / `onBackgroundSms` / `PaymentOverlay` (Android OS telephony broadcast & `SYSTEM_ALERT_WINDOW` require physical Android device; `PaymentOverlay` tight `360x296` + `1.3x` font scale zero-overflow verified in `test/unit/real_device_fixes_test.dart`)
- [x] `PaymentNotificationParser` & cross-channel SMS ↔ UPI Notification deduplication (`Google Pay`, `PhonePe`, `Paytm`, `HDFC`, collect/OTP/promo/ReDoS rejections, ±2m dedupe in `test/unit/payment_notification_parser_test.dart`)
- [~] `PaymentNotificationListenerService` + `PaymentPopupSettingsScreen` (Kotlin service + Manifest + Method/EventChannel + background engine compile into debug APK; live GPay/PhonePe notification delivery requires Android Notification Access on device)

## 6. Categories
- [x] `CategoryRepository` built-in seed, add/edit/delete validation (`keywords <= 500`, `iconKey` format), transaction-safe duplicate race handling, rename propagation to transactions, merchant rules & budgets (`test/integration/sms_to_insights_integration_test.dart`, `test/security/edge_cases_adversarial_test.dart`, `test/load/load_simulation_test.dart`)

## 7. Spending Insights (Phase 2)
- [x] `RecurringDetector`, `AnomalyDetector` (O(N) sliding window), `BudgetEngine`, `CashflowProjector`, `SavingsGoalEngine`, `InsightGenerator` (`test/insights/engines_test.dart`, `test/unit/engines_edge_cases_test.dart`)
- [x] `DriftInsightsRepository` validation, async throws, `limit` clamp, inverted date-range guard, SQL column allowlist, safe enum/JSON decode (`test/integration/sms_to_insights_integration_test.dart`, `test/security/red_team_test.dart`, `test/security/edge_cases_adversarial_test.dart`)
- [x] `InsightJobRunner` daily/periodic/digest execution (`test/integration/sms_to_insights_integration_test.dart`)
- [x] `BudgetFormScreen` & `SavingsGoalsScreen` validation & double-tap guard (`test/e2e/manual_add_and_insights_e2e_test.dart`)

## 8. Profile, Settings, Export & Backup
- [x] `ProfileService.loadLocalTransactions` queries Drift with proper `DateTime` & returns confirmed rows; `updateName`/`updatePreferences` validate bounds (`test/integration/profile_export_backup_wipe_integration_test.dart`, `test/security/red_team_test.dart`)
- [x] CSV export neutralizes spreadsheet formula injection (`= + - @ \t \r`) & JSON encodes XSS cleanly (`test/unit/validators_and_formatters_test.dart`, `test/security/red_team_test.dart`)
- [x] `LocalBackupService` includes all 9 tables, enforces table allowlist, validates 20MB cap + IV length + types on `decryptPayload`, rejects bit-flipped GCM (`test/unit/validators_and_formatters_test.dart`, `test/integration/profile_export_backup_wipe_integration_test.dart`, `test/security/red_team_test.dart`)

## 9. Database, Backend Schema & Android Config
- [x] `AppDatabase` schemaVersion 5 creates all 9 tables + 10 SQLite performance indexes + WAL (`test/insights/database_migration_test.dart`, `test/integration/database_indexes_test.dart`)
- [x] Supabase RLS hardening migration (`backend/supabase/migrations/20261128_004_security_hardening.sql` verified live in Supabase Dashboard: `transactions: owner can insert` & `update` enforce `finance_accounts.user_id = auth.uid()`)
- [x] `AndroidManifest.xml` disables `allowBackup` and Flutter implicit deep-linking (`flutter_deeplinking_enabled="false"`)
- [x] `flutter analyze` reports **0 issues found**

## 10. Adversarial Edge-Cases, 10-Attack Red-Team & 100+ Load Simulation
- [x] Adversarial edge-case suite (`test/security/edge_cases_adversarial_test.dart`) — empty, null, 100KB+, Hindi/Unicode/emoji/RTL, wrong JSON types, negative/zero/NaN/inverted dates (**5 / 5 passed**)
- [x] 10-attack red-team suite (`test/security/red_team_test.dart`) — SQLi, XSS+CSVi, Fail-closed Keystore/AuthGuard/OTP bypass, 100-concurrent PIN brute-force race, IDOR+wipe+RLS, replay+cross-midnight race, malicious backup upload, route/service validation + controller dispose, error/log leakage, ReDoS/negative poisoning/corrupted DB (**12 / 12 passed**)
- [x] 100+ concurrency & spike scaling suite (`test/load/load_simulation_test.dart`) — 120 SMS imports, 100 account writes, 100 category races, 150 goal R/W, 100 PIN burst (`0.0%` error rate), plus 100→500→1000 scaling (**2 / 2 passed**)
