# FinSight – Project Rules

These rules apply to **every** change in this repository. A change that breaks a
rule must either be fixed or the rule must be explicitly amended in a PR.

## 1. Architecture & folder structure

```
app/                      Flutter application (the only runnable target)
  lib/
    core/                 cross-feature code: services, theme, widgets, constants
      services/           AuthService, PinService, AppLock, ProfileService, ...
      widgets/            AuthGuard and other shared widgets
    data/                 catalogs, shared models, shared repositories
    features/<feature>/   one folder per feature
      data/               repositories, Drift tables, background jobs
      domain/             pure Dart business logic (no Flutter imports)
      presentation/       screens, widgets, controllers
      services/           platform-facing services (SMS reader, popups)
  test/                   mirrors lib/ (unit, integration) + test/e2e/ (widget flows)
backend/supabase/migrations/   SQL migrations – the ONLY way to change the cloud schema
docs/                     design docs, setup docs, screenshots
```

* Business logic goes in `domain/` (pure Dart) so it is unit-testable without a device.
* UI never talks to Supabase or Drift directly – it goes through a service/repository.

## 2. Coding standards

* Dart style: `flutter analyze` must report **0 errors**. New code must not add warnings.
* Names: `UpperCamelCase` types, `lowerCamelCase` members, `snake_case.dart` files.
* Money is always stored as **integer paise** (`amountPaise`). Never use `double` for stored money.
* Dates are stored in UTC and converted to local time only for display.
* Keep changes minimal and focused; do not rewrite working code without a reason.

## 3. Error handling

* Services return a result object (e.g. `AuthResponseResult`) or throw a typed
  exception (`ProfileException`, `FinanceDataException`). UI shows `message` only.
* Never surface raw exception text, stack traces, SQL, or Supabase error bodies to users.
* A failure in an auth / security path must **fail closed** (stay locked / signed out).
* Catch-all `catch (_) {}` is only allowed when the fallback is documented in a comment.

## 4. Logging

* Use `debugPrint` only. Never log: SMS bodies, OTPs, PINs, passwords, tokens,
  account numbers, full sender addresses, or amounts tied to a person.
* Log identifiers (row ids) and error *types*, not payloads.

## 5. Security rules

* **No hardcoded secrets or test backdoors.** Config comes from `--dart-define-from-file=env.json`
  (git-ignored). Only the Supabase *publishable/anon* key may ship in the app.
  Service-role keys and AA secrets must never be referenced from `app/`.
* **No auth shortcuts**: an OTP/password is only valid if Supabase says so.
* **Every protected route** is wrapped in `AuthGuard`, which requires BOTH a valid
  Supabase session AND an unlocked app lock (PIN/biometric) for this process.
* **Deep links** may only be used for the Supabase auth callback; Flutter route
  deep-linking is disabled.
* **Supabase RLS** is enabled on every table; every policy checks `auth.uid()`.
  Foreign keys that point to user-owned rows must also be ownership-checked.
* **Safe DB queries**: Drift query builder or `customSelect` with `Variable` bindings.
  String interpolation into SQL is allowed only for compile-time constant identifiers.
* **Input validation** at the service boundary: lengths, formats (6-digit PIN,
  email), numeric ranges (amount > 0), and trimming.
* **Rate limiting**: auth endpoints are rate limited by Supabase; local PIN entry has
  lockout with escalating delay.
* **Exports**: CSV cells beginning with `= + - @ \t \r` are neutralised (formula injection).
* **Local data** is scoped to the signed-in user; logging out wipes local financial data.

## 6. Testing rules

Every feature needs:

| Layer | What | Where |
|---|---|---|
| Unit | pure functions / domain engines / parsers incl. edge cases (empty, null, huge, unicode, special chars) | `test/<feature>/` |
| Integration | repository ↔ in-memory Drift DB, services with mocked Supabase/platform channels | `test/<feature>/*_integration_test.dart` |
| E2E | real user flow driven through widgets (`WidgetTester`) | `test/e2e/` |

* Every bug fix adds a regression test that fails before the fix.
* Never delete or weaken a test to make it pass.
* Run before every commit: `flutter analyze` and `flutter test`.
* A checklist item is `[x]` only with evidence (test name + passing run).

## 7. Definition of done

1. `flutter analyze` → 0 errors.
2. `flutter test` → all green.
3. `CHECKLIST.md` updated with evidence.
4. No secrets in `git diff`.
