# CMMS Mobile — Complete UI/UX Redesign Report

**Branch**: `feature/mobile-ux-redesign` (branched from `feature/cmms-todo`)  
**Scope**: `mobile/` and `docs/mobile-ux/` only (plus the untracked release APK copy at `deploy/web-dist/downloads/cmms-mobile.apk`). Zero changes to `web/`, `supabase/`, migrations, RPCs, outbox payloads, Hive adapters/indices, or cubit public APIs.

---

## 1. Scope & Inventory

- **17 screens redesigned**: Login, Onboarding Tour, Shell/Bottom Navigation, Settings, Operator Home, Technician Home, Maintenance Supervisor Home, Production Supervisor Home, Plant Manager Analytics (OEE), Work Orders List, Work Order Detail, Create Repair Request, Factory Overview (Plant Floor), Machine Detail, QR Machine Scanner, Technician Inbox (Notifications), Support & Complaints.
- **21 sheets & dialogs standardized onto `AppSheet`**: Assign Technician, Parts Picker, Failure Codes Picker, Repair Completion / Validation, Pending Parts, Reject Reason, Comments, Photo Source, Work Order Filters, Open Forms Pill Sheet, Unknown Machine QR, Downtime Report, Production Update, Contact Admin, Preset Replace Guard, and confirmation/helper sheets.

---

## 2. UX Problems Found & Fixed

### Architectural & Visual Debt (UX-0 → UX-6)
1. **Fragmented styling**: Multiple incompatible palettes (`CPalette`, `AppColors`, accent palettes), runtime `google_fonts` HTTP fetches, and 7 separate stat-tile implementations. Replaced with `CmmsColors` (`ThemeExtension`), bundled offline `Cairo`/`Inter` fonts, unified `AppTheme.build`, and 13 core components (`docs/mobile-ux/design-system.md`).
2. **Navigation & chrome**: Replaced floating pill bar and navy status-bar scrim with a 64 dp Material 3 `NavigationBar` and `AnnotatedRegion<SystemUiOverlayStyle>`. Scoped the open-forms pill to match the user's WO list and moved it inline into headers.
3. **Machine card tap bug & permission gating**: Tapping a machine card on Factory Overview previously opened breakdown reporting instead of `MachineDetailScreen`, and non-reporters saw report buttons on Machine Detail. Fixed card tap to open `MachineDetailScreen` and gated all report/downtime/production actions via shared `canReportMachineBreakdown` / `canRecordProduction` rules.
4. **QR scanner fake disabled buttons**: Removed the pre-scan `Opacity(0.5, IgnorePointer(...))` buttons; last-scanned summary and actions now appear only after a scan.
5. **Sheet consistency & keyboard safety**: Migrated all WO and asset sheets onto `AppSheet` with drag handle, close button, scrollable body, keyboard `viewInsets`, and pinned footer actions. Converted the competing secondary button on `DowntimeReportSheet` (`"أمر شغل مفصّل"`) into a quiet `AppButton.text` link.
6. **Automatic back button & route awareness**: Fixed `ScreenHeader` to render a 48 dp direction-aware back button automatically whenever the screen's own route can pop (`ModalRoute.of(ctx)?.impliesAppBarDismissal`), while omitting it on tab roots (including under the onboarding tour).
7. **Empty KPIs & error states**: Added `"لا توجد بيانات كافية"` / `"Not enough data"` captions under empty MTBF/MTTR dashes; separated loading, error (with Retry), and empty states on Technician Inbox and Support screens.
8. **Dead widgets removed**: Deleted unused widgets with zero callers (`ScannedMachineSheet`, persona switcher, `RingStatCard`, `PulseDot`, `SwipeActionButton`, `WoSwipeGradientButton`, `StrandPatternBackground`, `ShiftChronologyBadge`, `PersonaIndicatorChip`).

### Visual QA Bugs Caught on Real Emulator (UX-7)
1. **Launcher/splash icon & machine status copy (`9e53fe7`)**: Restored Energya brand launcher/splash icon, unified machine under-repair label (`"قيد الإصلاح"`), and tightened onboarding tour card height.
2. **Technician WO list/detail layout (`fdc4957`)**: Wrapped WO list meta line so assignees are never clipped next to overdue/downtime chips; split WO detail header into 2 balanced lines; removed card-in-card nesting in repair steps; bridged `CGradientButton` to `AppButton`; fixed inbox header gaps.
3. **Pending Parts sheet confirm button truncation (`7f1daf5`)**: `"تأكيد انتظار قطع غيار"` truncated to `"تأكيد انتظار قط..."` at 360 dp Arabic. Fixed with concise label (`"تأكيد الانتظار"` / `"Confirm Waiting"`) + `fitLabel: true`, verified by `test/pending_parts_sheet_label_test.dart` (real Cairo fonts, 360 dp).
4. **Support screen segmented tab truncation (`c0746cf`)**: `"رسالة جديدة / شكوى جديدة"` truncated to `"رسالة جديدة / شكوى ج..."` at 360 dp Arabic. Fixed with symmetrical concise label (`"طلب جديد"` / `"New Request"`), verified by `test/support_tabs_label_test.dart` (real Cairo fonts, 360 dp).

---

## 3. Core Components Added

Located in `mobile/lib/core/design/components/`:
- `AppButton`, `AppCard`, `StatTile`, `StatusChip`, `PriorityChip`, `SectionHeader`, `ScreenHeader`, `RecordRow`, `KeyValueRow`, `StickyActionBar`, `AppSheet` / `showAppSheet`, `LoadingView` / `EmptyView` / `ErrorView`, `AppSearchField`, `SegmentedTabs`.
- Full specification and do/don't guide: [`docs/mobile-ux/design-system.md`](design-system.md).

---

## 4. Verification Summary

| Check | Before Redesign | After Redesign |
|---|---|---|
| `flutter analyze --no-fatal-infos` | — | **0 errors, 0 warnings** (exit 0) |
| `flutter test` | 234 tests | **294 / 294 passed** (+60 unit, widget, accessibility, golden, and 360 dp visual-QA regression tests) |
| `git diff --shortstat feature/cmms-todo...HEAD -- mobile` | — | **171 files changed, +12,422 / -8,498 lines** |
| `git diff --stat feature/cmms-todo...HEAD -- web supabase deploy` | — | **Empty** (0 tracked files changed) |
| Release APK (`flutter build apk --release`) | — | **Built in 189.2 s** (`app-release.apk`, **82.66 MB / 86,672,432 bytes**), copied to `deploy/web-dist/downloads/cmms-mobile.apk` (untracked) |

---

## 5. Emulator Visual QA Screenshots (`docs/mobile-ux/screens/`, 74 PNGs)

Captured on `emulator-5554` (Arabic RTL) against the local Supabase stack (`http://10.0.2.2:8000`) with fresh `pm clear` per role.

| # | Screen / Sheet | Role | Light | Dark |
|---|---|---|---|---|
| 01 | Login + inline error + Contact Admin sheet | Unauthenticated | `01-login-light.png`, `01b-login-error-light.png`, `01c-contact-admin-sheet-light.png` | — |
| 02 | Onboarding tour | Operator | `02-tour-operator-light.png` | — |
| 03 | Home | Operator | `03-home-operator-light.png` | `03-home-operator-dark.png` |
| 04 | Factory Overview | Operator | `04-factory-operator-light.png` | `04-factory-operator-dark.png` |
| 05 | Work Orders List | Operator | `05-wo-list-operator-light.png` | `05-wo-list-operator-dark.png` |
| 06 | Create Repair Request | Operator | `06-create-request-light.png` | `06-create-request-dark.png` |
| 07 | Settings | Operator | `07-settings-light.png` | `07-settings-dark.png` |
| 08 | Machine Detail (with report/downtime/production) | Operator | `08-machine-detail-operator-light.png` | `08-machine-detail-operator-dark.png` |
| 09 | Onboarding tour | Technician | `09-tour-technician-light.png` | — |
| 10 | Home | Technician | `10-home-technician-light.png` | `10-home-technician-dark.png` |
| 11 | My Work List | Technician | `11-my-work-technician-light.png` | `11-my-work-technician-dark.png` |
| 12 | Inbox (Notifications) | Technician | `12-inbox-technician-light.png` | `12-inbox-technician-dark.png` |
| 13 | WO Detail In Progress (top + scrolled) | Technician | `13-wo-detail-inprogress-technician-light.png`, `13b-wo-detail-scrolled-technician-light.png` | `13-wo-detail-inprogress-technician-dark.png`, `13b-wo-detail-scrolled-technician-dark.png` |
| 14 | Parts Picker `AppSheet` | Technician | `14-parts-picker-sheet-light.png` | `14-parts-picker-sheet-dark.png` |
| 15 | Failure Code `AppSheet` | Technician | `15-failure-code-sheet-light.png` | `15-failure-code-sheet-dark.png` |
| 16 | Completion / Validation `AppSheet` | Technician | `16-completion-sheet-light.png` | `16-completion-sheet-dark.png` |
| 17 | Pending Parts `AppSheet` (retaken after fix) | Technician | `17-pending-parts-sheet-light.png` | `17-pending-parts-sheet-dark.png` |
| 18 | Home | Maint. Supervisor | `18-home-supervisor-light.png` | `18-home-supervisor-dark.png` |
| 19 | Work Orders List | Maint. Supervisor | `19-wo-list-supervisor-light.png` | `19-wo-list-supervisor-dark.png` |
| 20 | WO Detail (Open) | Maint. Supervisor | `20-wo-detail-open-supervisor-light.png` | `20-wo-detail-open-supervisor-dark.png` |
| 21 | Assign Technician `AppSheet` | Maint. Supervisor | `21-assign-sheet-light.png` | `21-assign-sheet-dark.png` |
| 22 | WO Detail (Completed / Review) | Maint. Supervisor | `22-wo-detail-completed-supervisor-light.png` | `22-wo-detail-completed-supervisor-dark.png` |
| 23 | Reject Reason `AppSheet` | Maint. Supervisor | `23-reject-sheet-light.png` | `23-reject-sheet-dark.png` |
| 24 | Home | Prod. Engineer | `24-home-prod-eng-light.png` | `24-home-prod-eng-dark.png` |
| 25 | OEE Analytics | Prod. Engineer | `25-analytics-prod-eng-light.png` | `25-analytics-prod-eng-dark.png` |
| 26 | Machine Detail (production update only) | Prod. Engineer | `26-machine-detail-prod-eng-light.png` | `26-machine-detail-prod-eng-dark.png` |
| 27 | Downtime Report `AppSheet` | Operator | `27-downtime-sheet-light.png` | `27-downtime-sheet-dark.png` |
| 28 | Production Update `AppSheet` | Prod. Engineer | `28-production-sheet-light.png` | `28-production-sheet-dark.png` |
| 29 | OEE Analytics | Plant Manager | `29-analytics-manager-light.png` | `29-analytics-manager-dark.png` |
| 30 | Support — New Request (retaken after fix) | Operator / Manager | `30-support-new-light.png` | `30-support-new-dark.png` |
| 31 | Support — My Requests (retaken after fix) | Operator / Manager | `31-support-tickets-light.png` | `31-support-tickets-dark.png` |
| 32 | Settings | Plant Manager | `32-settings-manager-light.png` | `32-settings-manager-dark.png` |
| 33 | WO Detail | Operator | `33-wo-detail-operator-light.png` | — |
| 34 | QR Machine Scanner | Operator | `34-qr-scanner-light.png` | `34-qr-scanner-dark.png` |
| 35 | Unknown Machine `AppSheet` (`XX99`) | Operator | `35-unknown-machine-sheet-light.png` | `35-unknown-machine-sheet-dark.png` |
| 36–39 | Text Scale 1.3 Accessibility (`font_scale 1.3`) | Operator | `36-textscale13-wo-list-light.png`, `37-textscale13-wo-detail-light.png`, `38-textscale13-machine-detail-light.png`, `39-textscale13-create-request-light.png` | — |

---

## 6. Commit History (`feature/cmms-todo..HEAD`)

- **UX-0**: `3a50733` UX audit & inventory
- **UX-1**: `ce280e3` tokens/CmmsColors, `b002e84` bundled Cairo/Inter + AppTypography, `2a904a6` unified status styles, `972c2b8` AppTheme + light default, `d2c4031` core components + goldens, `65ccd7a` legacy bridges + gallery, `1674085` remove `google_fonts`, `aa1f7d6` RTL golden
- **UX-2**: `f0b6a70` 64 dp NavigationBar + AnnotatedRegion, `0709fb5` scoped open-forms pill, `252d414` Settings, `4f39d48` Login, `74b917f` explicit RTL goldens, `749e286` inline open-forms pill
- **UX-3**: `b0d98ff` Technician Home, `df59957` Operator Home, `48ddf9e` Supervisor Home, `56286dd` Plant Manager Analytics, `3cf287c` Phase 3 review fixes
- **UX-4**: `bf90627` Work Orders List, `d22cda9` Work Order Detail, `f0f05be` WO sheets on `AppSheet`, `e871763` Phase 4 review fixes (round 1), `1d52eb7` Phase 4 review fixes (KeyValueRow wrapping + LTR names)
- **UX-5**: `6354451` Create Repair Request, `352b4e3` Factory Overview + Machine Detail + tap fix + permission gating, `29f6031` QR Scanner + asset sheets, `5ee4c4e` MachineDetail pinned compact header, `b70126b` Phase 5 review fixes (automatic back button + empty KPI caption)
- **UX-6**: `ce30dc0` delete unused widgets, `dd47480` Technician Inbox, `8ec7f24` Support screen, `4e580ff` Inbox title, `d03bd0a` route-aware back button
- **UX-7**: `9e53fe7` Energya icon + status label + tour height, `fdc4957` technician screens visual QA, `7f1daf5` pending parts confirm button fix + 360 dp test, `c0746cf` support tab label fix + 360 dp test, `3eee533` 74 emulator QA screenshots, plus this docs commit.

---

## 7. Honest Limitations & Known Gaps

1. **Legacy colour bridges still referenced**: `CPalette` / `AppColors` (which now delegate to `CmmsColors`) are still imported in **60 files** under `mobile/lib/`. Removing the bridge files completely requires migrating those remaining secondary files in a follow-up refactor.
2. **Stale local Hive cache on server-side deletes**: When work orders or machines are deleted directly on the Supabase backend, the mobile Hive cache retains old rows until cleared (`pm clear`) or overwritten by a full sync. This is pre-existing repository behaviour (repositories were out of scope for the UX redesign).
3. **MTBF/MTTR empty for technicians**: Technician accounts see `"—"` with `"لا توجد بيانات كافية"` / `"Not enough data"` on Machine Detail because backend RLS policies restrict reliability view access for technician roles. Backend/RLS rules were intentionally left untouched.
4. **Physical QR camera scanning**: Tested on the Android emulator virtual camera and via manual code entry (`DR01`, `XX99`). Scanning a printed physical QR code on a factory machine plate requires a physical Android device.
5. **Accent palettes removed**: User-selectable accent colour palettes were intentionally removed from Settings in favour of one consistent Energya brand palette with System / Light / Dark modes.
6. **Unscreenshotted dark/edge states**: Login/error/contact-admin dark variants (`01*`), operator WO detail dark (`33`), and an operator test-run WO in `completed` state were not separately screenshotted on the emulator (the local seed data had `WO-28400D` already in `testRun` state, so supervisor review was captured live while operator test-run UI is verified by existing widget tests).
