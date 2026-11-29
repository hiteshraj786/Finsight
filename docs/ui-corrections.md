# FinSight Phase 3 UI Corrections & Traceability Specification (Phase U1)

> **Scope:** Android-first Flutter UI for **Phase 3** (and the Phase 1/2 **Manage Categories** & **Backup & Restore** screens included in `./phase_3_screens/`) aligned strictly with `finsight-design-doc.docx`.  
> **Constraint:** `ProfileScreen` (`app/lib/features/profile/profile_screens.dart`) MUST NOT be modified. Entry points use existing shell tabs (`Home`, `Activity`, `Insights`), existing `SettingsScreen` / `InsightsScreen`, and named `AppRoutes` routes.

---

## 1. Docx Traceability Matrix

| Docx Feature / Requirement | Source Docx Section | Primary Screen(s) | Existing Codebase Asset | What the PNGs Miss / Deviation Corrected |
|---|---|---|---|---|
| **Splitwise OAuth 2.0 Integration** | Phase 3 — Splitwise OAuth | `ConnectSplitwiseScreen` | None (`BLOCKED`: OAuth client / token store interface needed) | PNG shows only idle consent prompt; missing `openingBrowser`, `waitingForCallback`, `cancelledOrDenied`, `networkError`, `tokenExchangeFailed`, and `connected` states + accurate read/write permission copy. |
| **Two-way Splitwise Sync** (pull group/friend balances; push parsed bank SMS expense) | Phase 3 — Splitwise Sync | `SplitwiseHubScreen` (Groups/Friends/Matched), `SplitwiseSettingsScreen`, `SplitSmsExpenseScreen` | None (`BLOCKED`: Splitwise sync & repository interfaces needed) | Missing live sync progress, last-synced relative timestamp, partial/sync error banner, retry action, push confirmation, SplitSms exclude/exact/percent split modes, editable description/category/date. |
| **Settle-up Reminders** (notify when you owe / are owed; pre-due-date nudge) | Phase 3 — Settle-up Reminders | `SplitwiseSettingsScreen`, `SettleUpBalanceScreen` | Notification service exists; Splitwise reminder preferences missing (`BLOCKED`: pref persistence & scheduler interface) | **No screen/control existed in PNGs.** Added "Settle-up reminders" toggle + lead-time picker (`1 / 2 / 3 / 7 days before due`) + owe/owed toggles inside `SplitwiseSettingsScreen`. |
| **Wishlist Integration** | Phase 3 — Wishlist | `WishlistScreen`, `AddWishlistItemScreen` | None (`BLOCKED`: wishlist repository & readiness scorer interface) | PNG missing item edit mode, item row overflow actions (Check affordability, Edit, Archive/Remove, Mark purchased), priority badges, consistent math totals, `"Not yet"` tab label, inline error/empty states. |
| **Can I Afford This?** (YES / CAUTION / NO WITH reasoning & blocking obligations) | Phase 3 — Affordability Engine | `AffordabilityCheckScreen` | `engines.dart` has `CashflowProjector` / `RecurringDetector`; dedicated affordability engine missing (`BLOCKED`: `AffordabilityEngine` interface) | PNGs have severe cross-state layout drift, no item/price picker, non-editable Savings Reserve, missing balance `"as of"` timestamp + manual override toggle, non-expandable breakdown rows (including blocking obligations). |
| **Upcoming Transaction Forecast** | Phase 3 — Forecast | `UpcomingForecastScreen`, `AddScheduledOutflowScreen` | `CashflowProjector` in `app/lib/features/insights/domain/engines.dart` (`UpcomingForecastViewModel` wraps/extends gap safely) | PNG rows are static; missing tap-to-open outflow detail/edit sheet (Edit, Mark Paid, Skip This Cycle, Delete), empty/loading/error/stale states, real outflow amount input, separate reminder vs SMS auto-match toggles. |
| **Cross-Source Deduplication (Matched)** | Phase 3 — Dedup | `SplitwiseHubScreen` (Matched tab), `SplitwiseGroupDetailScreen` | None (`BLOCKED`: dedup match repository interface) | PNG calls tab `"Dedup"`, uses misleading `-₹600` on counted shares, hides last card behind sticky CTA, lacks manual SMS <-> Splitwise link picker. |
| **Settle Up & UPI Return Verification** | Phase 3 — Splitwise Settlement | `SettleUpBalanceScreen`, `SplitwiseGroupDetailScreen` | None (`BLOCKED`: UPI intent launcher + settlement repository interface) | PNG double-subtracts Splitwise dues from projected safe balance (`₹44,600`), marks settled without returning-from-UPI confirmation, hides `"Link Existing Bank SMS"` under sticky bar, mixes `"Selected"` pill vs `"Select"` link, claims multi-person single UPI payout. |
| **Category Management** | Phase 1/2 — Categories | `ManageCategoriesScreen` | `CategoryRegistry` + `CategoryRepository` + `ManageCategoriesScreen` exist (`app/lib/features/categories/`) | Existing screen lacks `Custom` / `Default` filter tabs, category color picker, swipe fallback overflow menu for Merge & Archive, merge target preview + confirmation, computed auto-tag stats instead of hardcoded copy. |
| **CSV Export & Local Encrypted Backup** | Phase 1/2 — Backup & Export | `BackupRestoreScreen` | `LocalBackupService` + `ProfileService.exportData` exist (Keystore AES-GCM + CSV export; no passphrase KDF or full atomic restore) | **PDF Note:** `finsight-design-doc.docx` specifies CSV export + local encrypted backup and does **not** specify PDF export, nor does PDF export exist in code. **PDF export is explicitly OUT OF SCOPE** and removed from UI copy. PNG also lacked passphrase create/enter sheets, strength indicator, merge-vs-replace restore confirmation, `FLAG_SECURE` note, progress/result states. |

---

## 2. Design System Decisions (Fixes `GB-1` through `GB-14`)

1. **AppBar (`GB-3`):**
   - Single `Phase3AppBar`: `56dp` toolbar height, `48x48dp` back button, centred title (`maxLines: 1`, ellipsis), at most **1** trailing action icon/button (`>= 48x48dp`), `elevation: 0` / `scrolledUnderElevation: 0` (no shadow over hero cards).
   - **No profile avatar** on Phase 3 / Settings sub-screens (matches FinSight's detail-screen pattern).
2. **Spacing & Sticky Bottom Bars (`GB-1`, `GB-2`):**
   - Horizontal page padding: **`20dp`** everywhere (`Phase3ThemeExtension.pagePadding`).
   - Top gap between `Phase3AppBar` and gradient hero card: **`12dp`** (`Phase3ThemeExtension.heroTopGap`).
   - `StickyBottomScaffold` measures `StickyBottomBar` height dynamically (`LayoutBuilder` / `kMinInteractiveDimension` + safe-area bottom inset + `24dp` buffer) so the last scrollable child is **never** obscured at `320dp–412dp` widths or `1.0x–2.0x` text scale.
   - No `Cancel and return to ...` ghost links stacked below primary bottom CTAs (`GB-14`). Secondary cancel action uses system Back / AppBar Back (with unsaved-changes confirmation dialog when dirty) or an explicit secondary outlined button when the screen intentionally offers two actions.
3. **Typography, Wrapping & Contrast (`GB-4`, `GB-5`):**
   - Minimum `12sp` body/label font size (`11sp` minimum only for short overlines). Zero fixed-height text containers; copy wraps naturally across 2–3 lines or truncates gracefully with full copy exposed via `Tooltip` / `Semantics`.
   - Gradient hero stop colors darkened slightly (`#702CE8` → `#5E1FD6`) so `#FFFFFF` (`>= 92%` alpha for secondary copy) achieves `>= 4.5:1` WCAG AA contrast even on the lightest stop.
   - Light/dark tinted pill/surface foreground tokens calibrated for `>= 4.5:1` contrast (e.g., light caution foreground `#9A5000` on `#FEF3C7`; light positive `#007A4D` on `#E6F7F0`; light negative `#C81E2B` on `#FFECEF`).
4. **Touch Targets & Non-Gesture Accessibility (`GB-6`, `GB-10`):**
   - Every interactive chip, row, icon button, edit link, and radio item enforces `minWidth >= 48dp` and `minHeight >= 48dp`.
   - Full list rows are tappable rather than tiny inline `"Edit →"` links.
   - Selection lists use uniform `Phase3RadioRow` controls (never mixing `"Selected"` pills with `"Select"` links).
   - Every swipe action provides an equivalent `48x48dp` overflow `PopupMenuButton` / bottom-sheet action menu.
5. **Color Semantics (`GB-7`):**
   - **Green**: money coming in, safe headroom, safe-to-buy / funded / matched.
   - **Amber**: caution verdict, needs manual review, pending attention.
   - **Red**: shortfall, overdue, debt **you owe**, blocked verdict, destructive actions.
   - **Purple**: brand accent, informational banners, selected controls.
   - **Neutral**: ordinary upcoming bills / outflows (never tinted red solely because they are Splitwise-originated). All deduction rows in Affordability Breakdown share one neutral typography style; **only** the net result row takes the verdict color. Color is always paired with an icon and text label.
6. **Unified Glossary (`GB-8`):**
   - **Savings reserve** (never *buffer*, *emergency buffer*, or *safe buffer*)
   - **Safe headroom**
   - **Left after purchase**
   - **Upcoming bills & EMIs**
   - **Splitwise dues you owe**
   - **YES - SAFE** / **CAUTION** / **NO - BLOCKED**
   - **Matched** (tab name, never *Dedup*)
   - **Auto-matched** / **Needs review** / **Manually linked**
   - **Breakdown** (never *Breakup*)
   - **Settle up**
   - **Not yet** (Wishlist tab, never *Wait*)
   - **Export** / **Restore** (never *Download* for exports)
7. **Money & Date Formatters (`GB-9`, `GB-13`):**
   - `MoneyFormatter`: accepts `int paise`, uses `en_IN` Indian digit grouping (`₹1,20,000`), Unicode minus `−` (`U+2212`) on negative values (`−₹2,100`), explicit `+` when `showPlus: true`, `FontFeature.tabularFigures()`, omits `.00` on whole rupees (`% 100 == 0`), shows two decimals otherwise. Dedup cards display `Counted: ₹600` rather than `-₹600`.
   - `RelativeDateFormatter`: computes `"Today"`, `"Tomorrow"`, `"In 5 days"`, `"2 days overdue"` from an injected `Clock` (`DateTime Function()`), with full localized absolute date exposed in semantics and tap/tooltip. Zero hardcoded calendar copy (`"15 Nov"`, `"Nov 2026"`, `"prior to the 5th"`).
8. **Shared Async / Edge States (`GB-11`, `GB-12`):**
   - Standard `LabeledProgressBar` with explicit left/right captions and `Semantics(value: ...)` percentage/ratio.
   - Standard `Phase3LoadingSkeleton`, `Phase3EmptyState`, `Phase3ErrorState` (with retry CTA), `Phase3OfflineBanner`, and `Phase3StaleBanner` (with `"as of"` timestamp).

---

## 3. Navigation, Entry Points & Notification Deep Links

Without modifying `ProfileScreen`, Phase 3 integrates cleanly into existing `AppRoutes` and screens:
- **Existing Shell Tabs (unchanged 4 tabs):** `0: Home`, `1: Activity`, `2: Insights`, `3: Profile`.
- **Entry Points:**
  - `InsightsScreen` & `CashflowScreen` -> `UpcomingForecastScreen`, `AffordabilityCheckScreen`, `WishlistScreen`, `SplitwiseHubScreen`.
  - `SettingsScreen` (existing list screen reached from Profile -> Settings) & existing `AppRoutes.categories` (`'/settings/categories'`) / `AppRoutes.exportData` (`'/export-data'`): upgrades `ManageCategoriesScreen` and wires `BackupRestoreScreen` while preserving `ProfileScreen` untouched.
  - SMS transaction review/detail sheet -> `SplitSmsExpenseScreen` (when debit SMS exceeds configurable threshold or user taps `"Split on Splitwise"`).
- **Named Routes (`AppRoutes`):**
  - `/phase3/forecast` -> `UpcomingForecastScreen`
  - `/phase3/forecast/outflow/add` -> `AddScheduledOutflowScreen`
  - `/phase3/affordability` -> `AffordabilityCheckScreen` (optional args: wishlist item ID / preset title+amount)
  - `/phase3/wishlist` -> `WishlistScreen`
  - `/phase3/wishlist/add` -> `AddWishlistItemScreen` (optional args: existing item for Edit mode)
  - `/phase3/splitwise` -> `SplitwiseHubScreen` (optional args: initial tab `groups | friends | matched`)
  - `/phase3/splitwise/connect` -> `ConnectSplitwiseScreen`
  - `/phase3/splitwise/settings` -> `SplitwiseSettingsScreen`
  - `/phase3/splitwise/group` -> `SplitwiseGroupDetailScreen` (args: `groupId`)
  - `/phase3/splitwise/split-sms` -> `SplitSmsExpenseScreen` (args: parsed SMS transaction)
  - `/phase3/splitwise/settle` -> `SettleUpBalanceScreen` (optional args: friend/group pre-selection)
  - `AppRoutes.categories` (`'/settings/categories'`) -> updated `ManageCategoriesScreen`
  - `/settings/backup-restore` (and alias/action from `AppRoutes.exportData`) -> `BackupRestoreScreen`
- **Notification Deep Links:**
  - `wishlist_ready:{itemId}` -> `AffordabilityCheckScreen(wishlistItemId: itemId)`
  - `outflow_due:{outflowId}` -> `UpcomingForecastScreen(initialOutflowId: outflowId)` (auto-opens Outflow Detail sheet)
  - `splitwise_settle:{counterpartyId}` -> `SettleUpBalanceScreen(initialCounterpartyId: counterpartyId)`

---

## 4. Complete 17-PNG Audit Registry

All 17 mocks in `phase_3_screens/` were zoomed and inspected. Mock artefacts are explicitly distinguished below.

| Screen / Mock PNG | Defect IDs | Verified Findings & Corrections |
|---|---|---|
| **All 17 PNGs** | `GB-1`..`GB-14` | Sticky bar clipping (`GB-1`), inconsistent `20dp`/`28dp` padding & header shadow (`GB-2`), left vs centre title + inconsistent avatars (`GB-3`), clipped text (`GB-4`), sub-12sp / low-contrast white gradient labels (`GB-5`), `<48dp` links/chips (`GB-6`), Splitwise-vs-bill red/neutral color mismatch & verdict drift (`GB-7`), glossary drift (`GB-8`), ASCII `-₹` & negative counted share (`GB-9`), swipe-only & mixed radio/pill selection (`GB-10`), unlabeled progress bars (`GB-11`), missing async/offline/stale states (`GB-12`), hardcoded dates (`GB-13`), bottom `"Cancel and return to..."` links (`GB-14`). |
| `Upcoming Forecast.png` | `UF-1`..`UF-5` | Splitwise dues tinted red unlike other neutral bills (`UF-1`/`GB-7`); mixed icon styles (`UF-2`); `"Safe to spend zone"` chip lacks numeric threshold (`UF-3`); `"Auto-synced with SMS & Mandates"` overclaims vs actual sync status (`UF-4`); rows not tappable to open detail/edit/mark-paid/skip/delete sheet (`UF-5`). |
| `Add Scheduled Outflow.png` | `AO-1`..`AO-6` | Extra profile avatar in header (`AO-1`); hero shows `₹14,000 / mo` with no editable amount field in form (`AO-2`); `"Billing day & frequency"` bundles 3 distinct inputs (`AO-3`); single toggle conflates reminder notification and SMS auto-match (`AO-4`); `<48dp` pencil-only edit triggers (`AO-5`); hardcoded `"prior to the 5th"` & bottom `"Cancel and return to Forecast"` (`AO-6`). |
| `Can I Afford This_.png` (CAUTION), `... - Safe to Buy.png`, `... - Blocked.png` | `CA-1`..`CA-6` | Severe cross-state drift across 3 PNGs: CAUTION lacks item icon box, `"MRP incl. taxes"`, and has a **flush edge-to-edge** bottom CTA without outer padding/corners (`CA-1`); Savings Reserve row alternates orange/purple/orange instead of uniform neutral deduction rows (`CA-2`/`GB-7`); NO tip bundles 3-month EMI + salary-day wait as one claim without seller caveat (`CA-3`); missing item/price picker, editable Savings Reserve, balance `"as of"` + manual override, expandable breakdown showing blocking obligations (`CA-4`); CAUTION CTA lacks alert date (`CA-5`); YES `"zero impact on your November cashflow"` hardcoded (`CA-6`). |
| `Wishlist.png` | `WL-1`..`WL-5` | Note on `WL-1`: card list shows 3 visible items (`Sony WH-1000XM5 ₹24,990` 85%, `Keychron K2 Pro ₹12,999` 100%, `iPad Air M2 ₹41,900` 42%) summing to `₹79,889` against hero `"Ready to buy ₹17,999 of ₹84,889 total"` & `"45% funded"` — arithmetic mismatch & offscreen/missing 4th item (`WL-1`); `"Wait (2)"` tab drift (`Not yet`) and priority hidden (`WL-2`); unlabeled `85% / 100% / 42%` bars (`WL-3`/`GB-11`); hero lacks `Safe headroom` linkage clarity (`WL-4`); no row actions (Check affordability, Edit, Remove, Mark purchased) (`WL-5`). **Check note:** item #4 being off-screen may reflect mock scroll height, while the `₹17,999` / `₹84,889` / `45%` numbers contradict the visible cards and are replaced by live repository math. |
| `Add Wishlist Item.png` | `AW-1`..`AW-6` | AppBar title reads **`"Add Expense"`** instead of `"Add Wishlist Item"` (`AW-1`); smart alert & tip cards overlap/clip with a stray `<` back-chevron on the tip (`AW-2`); no editable price field in form for hero `₹24,990` (`AW-3`); `"Emergency Buffer"` terminology drift (`AW-4`/`GB-8`); `"High Priority / Medium / Low"` inconsistent label density (`AW-5`); hardcoded `"25 Nov"` / `"Nov 2026"` & bottom `"Cancel and return to Wishlist"` (`AW-6`). |
| `Connect Splitwise.png` | `CS-1`..`CS-6` | AppBar title reads **`"Transaction Details"`** (`CS-1`); `"OAuth 2.0"` jargon badge + `"100% On-Device Privacy"` overclaim alongside 2-way push (`CS-2`); all 3 benefit descriptions truncated (`"...on a"`, `"...in upcoming"`, `"...bank SMS debit"`) with overclaim `"Auto"/"Live"/"Instant"` pills (`CS-3`); preview card says `"+₹1,600 back"` / `"Split with 3 friends"` for `₹2,400` share math (`800*2 = 1600`, meaning 2 friends + user = 3 total, ambiguous copy) (`CS-4`); footer claims read-only permission even though 2-way push needs write (`CS-5`); missing loading/cancelled/error/success OAuth states (`CS-6`). |
| `Splitwise Settings.png` | `SS-1`..`SS-6` | Title reads `"Account Settings"` instead of `"Splitwise Settings"` (`SS-1`); hardcoded `"Hitesh Kumar"` / `"hitesh@finsight.app"` & small pill `"Sync Now"` in hero (`SS-2`); `"Prompt to Split SMS > ₹500"` threshold not configurable (`SS-3`); **missing Settle-up reminders toggle + lead-time days required by docx** (`SS-4`); `"End-to-End Split Integrity"` jargon (`SS-5`); `"Disconnect Splitwise Account"` has no confirmation dialog + bottom `"Cancel and return to Splitwise"` (`SS-6`). |
| `Splitwise.png`, `Splitwise - Friends Active.png`, `Splitwise - Dedup Active.png` | `SG-1`..`SG-5`, `SF-1`..`SF-4`, `SX-1`..`SX-4` | **Groups (`SG-*`):** Hero copy clipped (`"₹0 double-counte"`) (`SG-1`); **Not a bug (`SG-2`):** `"Due in 2 days · 20 Nov"` is dynamic mock relative copy, fixed generically via `RelativeDateFormatter` + `Clock`; `"Dedup (14)"` -> `"Matched"` (`SG-3`); missing bottom padding before CTA (`SG-4`); sync/error/empty states missing (`SG-5`).<br>**Friends (`SF-*`):** Hero says `"3 friends owe you"` while list shows 2 owing (`₹3,200 + ₹1,650`) and 1 owed (`SF-1`); **Zoom verification (`SF-2`):** Rahul's *name* is dark `#212325`, while his subtitle (`"Flat 402 Rent & Electricity"`) & avatar (`RS`) are red — fixed so counterparty direction uses semantic owe/owed badge + neutral subtitle; bottom `+ Settle Up Balances` uses `+` icon and lacks empty/disabled handling (`SF-3`); tiny `"Send nudge →"` / `"Settle up →"` hit targets (`SF-4`).<br>**Matched/Dedup (`SX-*`):** Sticky CTA covers bottom of BookMyShow `"Needs Review / Confirm Match →"` row (`SX-1`/`GB-1`); cards display `-₹600` for counted share & unapplied Needs Review (`SX-2`/`GB-9`, changed to `"Counted: ₹600"`); missing manual SMS <-> Splitwise link picker (`SX-3`); **Note (`SX-4`):** `"Matched"` vs `"Dedup"` badge styling unified under `Auto-matched / Needs review / Manually linked`. |
| `Flat 402 Rent & Bills.png` | `GD-1`..`GD-5` | Unexplained filter icon in AppBar (`GD-1`); hero `"Due Date: 20 Nov"` not clearly editable (`GD-2`); `"Breakup >"` glossary drift (`Breakdown`) & hardcoded `"Nov 2026"` (`GD-3`); inconsistent amber/purple/amber/red date chips + sparkle `"SMS Matched"` icon implying AI (`GD-4`); `"Settle Up ₹2,100 via UPI"` claims single multi-person UPI payment for both Rahul (`₹1,500`) and Aman (`₹600`) (`GD-5`). |
| `Split SMS Expense.png` | `SX-SMS-1`..`SX-SMS-4` | Title casing `"Split Sms Expense"` -> `"Split SMS Expense"` (`SX-SMS-1`); tiny `"Change"` link for group selector (`SX-SMS-2`); missing member exclude toggles and Exact / Percentage per-member inputs (`SX-SMS-3`); `You (Paid ₹2,400)` is already present on row 1, so only editable description, category, date, and explicit `"Paid by"` selector were missing (`SX-SMS-4`). |
| `Settle Up Balance.png` | `SB-1`..`SB-5` | Sticky CTA covers `"Link Existing Bank SMS"` card (`SB-1`/`GB-1`); hero `"Leaves ₹44,600 safe balance"` double-subtracts the `₹2,100` already counted inside projected Splitwise dues (`₹68,400 - ₹21,700 = ₹46,700`, settling `₹2,100` does NOT drop cash balance below `₹46,700` safe headroom unless paying unrecorded amount — replaced by mathematically consistent cash vs headroom formula) (`SB-2`); mixed `"Selected"` pill vs `"Select"` text (`SB-3`/`GB-10`); `"Pay ₹2,100 & Mark Settled"` marks settled without verifying UPI return (`SB-4`); `<48dp` `"Edit amount"` + missing UPI ID validation (`SB-5`). |
| `Manage Categories.png` | `MC-1`..`MC-4` | Hero `"12 Active"`, `"98% Auto-Tagged"`, `"34 merchant rules..."` hardcoded + unlabeled progress bar (`MC-1`); `<48dp` `"Edit →"` action targets (`MC-2`/`GB-6`); swipe-only merge/archive instruction without overflow button (`MC-3`/`GB-10`); missing Custom/Default tabs, color picker, merge target preview & archive confirmation (`MC-4`). *(Binds to existing `CategoryRegistry` / `CategoryRepository`.)* |
| `Backup & Restore.png` | `BR-1`..`BR-5` | Hero `"Last Backup: Today"` lacks time/counts warning and overclaims Splitwise token backup (`Size: 2.4 MB` pill exists in mock, kept with real byte size) (`BR-1`); row 1 truncated (`"(.er"`) and duplicates bottom CTA (`BR-2`); row 3 truncated (`"Export CSV / PDF Statemer"`), uses `"Download →"`, and mentions **PDF** which is **NOT in docx or code -> Not a bug in layout alone, fixed by removing PDF as out of scope and renaming to `Export CSV Statement`** (`BR-3`); missing passphrase creation/strength, restore merge-vs-replace dialog, progress/result sheets, and `FLAG_SECURE` screen-capture notice (`BR-4`/`BR-5`). *(Binds to `LocalBackupService` + `ProfileService`.)* |

---

## 5. Missing Phase 3 Domain Interfaces (`BLOCKED` List)

Existing engines used directly:
- `CashflowProjector`, `RecurringDetector` (`app/lib/features/insights/domain/engines.dart`)
- `CategoryRegistry`, `CategoryRepository` (`app/lib/services/categories/category_registry.dart`, `app/lib/data/repositories/category_repository.dart`)
- `LocalBackupService`, `ProfileService` (`app/lib/core/services/local_backup_service.dart`, `app/lib/core/services/profile_service.dart`)

Missing Phase 3 engines/repositories represented via clean abstract ViewModel/Repository interfaces in `app/lib/features/phase3/` (production UI surfaces graceful unconfigured/empty/error states without fake data; fakes live **strictly in `test/`**):
1. **BLOCKED-P3-1:** Splitwise OAuth 2.0 PKCE client & encrypted token storage (`SplitwiseAuthController`)
2. **BLOCKED-P3-2:** Splitwise two-way sync repository & reminder preference/scheduler store (`SplitwiseRepository`)
3. **BLOCKED-P3-3:** Cross-source SMS <-> Splitwise deduplication & manual link matcher (`SplitwiseDedupRepository`)
4. **BLOCKED-P3-4:** UPI intent settlement launcher + return-confirmation verifier (`SettlementController`)
5. **BLOCKED-P3-5:** Scheduled outflows CRUD repository (edit, mark paid, skip cycle, delete) wrapping `CashflowProjector` (`ForecastRepository`)
6. **BLOCKED-P3-6:** Affordability verdict engine & Wishlist repository (`AffordabilityRepository`, `WishlistRepository`)
7. **BLOCKED-P3-7:** Passphrase PBKDF2 backup encryption/atomic DB restore & category merge/archive persistence (`BackupRestoreController`, category rule stats/merge extension)
