# CMMS Mobile — UX Audit, Screen/Sheet Inventory & Protected Test Keys

- **Branch:** `feature/mobile-ux-redesign` (cut from `feature/cmms-todo`)
- **Scope:** UI/UX redesign of `mobile/` only. Zero changes to Supabase schema/RPCs, outbox commands & payloads, Cubit public methods/states, repositories, Hive adapters/field indices, permissions, QR payloads, or attachment/push pipelines.
- **Theme direction:** Light theme by default + full dark theme built from the same `CmmsColors` tokens; single Energya brand palette (`#0C4595` brand blue, `#082957` navy, `#38BDF8` sky, `#F04E37` orange accent); 7 accent palettes removed.

---

## 1. Screen Inventory (17 screens / top-level views)

| # | Screen / View (`mobile/lib/...`) | Roles | Entry Point(s) | Main UX Problems |
|---|---|---|---|---|
| 1 | `app.dart` (`AuthGate` / initial loading) | all | App launch | Global navy status-bar scrim overlaps content; dark theme hardcoded as default |
| 2 | `core/navigation/main_navigation_shell.dart` | all | Post-login root | Floating pill bottom nav (sub-optimal hit targets, inconsistent with standard 64 dp bar); global open-forms strip shown plant-wide for every role |
| 3 | `core/onboarding/app_tour.dart` | all | First login & Settings replay | Custom dialog styling disconnected from unified sheet/dialog tokens |
| 4 | `features/auth/presentation/screens/login_screen.dart` | all | Unauthenticated root | Validation/auth errors only via SnackBar (no inline errors or banner); inline hardcoded strings |
| 5 | `features/auth/presentation/screens/technician_home_screen.dart` | `maintenanceTech` | Bottom nav tab 0 | Hero "Next work order" visually identical to regular cards; shortcut tiles duplicate bottom-nav tabs |
| 6 | `features/auth/presentation/screens/operator_home_screen.dart` | `operator` | Bottom nav tab 0 | Primary "Report breakdown" CTA buried below machine list; "+N more" indicator not tappable |
| 7 | `features/auth/presentation/screens/supervisor_home_screen.dart` | `maintenanceSupervisor`, `productionSupervisor` | Bottom nav tab 0 | Only 1 of 3 stat tiles is tappable with no visual affordance (chevron); "Verify" status pill looks like a button |
| 8 | `features/analytics/presentation/screens/plant_analytics_screen.dart` | `plantManager` (tab 0), supervisors | Bottom nav tab 0 / Analytics tab | `Transform.translate` leaves ~34 px dead space; nested horizontal scrolls; no dedicated error/empty state; Plant Manager lacks direct Support entry |
| 9 | `features/work_orders/presentation/screens/work_orders_list_screen.dart` (+ `work_order_list_card.dart`) | all | Bottom nav tab / Home shortcuts | Fixed 114 px pinned header overflows at large text scale; filtering split across 4 UI layers; 5+ text rows per card; raw `Error: ...` strings |
| 10 | `features/work_orders/presentation/screens/work_order_detail_screen.dart` | all | WO list card, Home next job, Machine detail, Notifications | 10+ cards with card-in-card nesting; up to 3 competing gradient buttons; no unified loading/error state |
| 11 | `features/work_orders/presentation/screens/create_repair_request_screen.dart` | `operator`, `maintenanceSupervisor`, `admin` | Operator home, Machine detail, WO list FAB | Step progress indicator does not match single-page form; "Track orders" exit mid-form; submit button below the fold; presets silently overwrite user title |
| 12 | `features/assets/presentation/screens/plant_overview_screen.dart` (+ `machine_card.dart`) | `operator`, supervisors, `plantManager` | Bottom nav Factory tab | **Card tap opens "create request" while tiny 30 px icon opens Machine Detail (swapped)**; fixed 150 px card height clips on large text |
| 13 | `features/assets/presentation/screens/machine_detail_screen.dart` | all | Plant overview, QR scanner, Repeat-failure alert card | ~300 px fixed header + actions block above `TabBar` leaves cramped list area; Report/Downtime buttons not permission-gated |
| 14 | `features/assets/presentation/screens/qr_machine_scanner_screen.dart` | all | Tech home, Operator home, WO list QR button | Shows fake disabled CTAs before any QR is scanned |
| 15 | `features/work_orders/presentation/screens/technician_notifications_screen.dart` | `maintenanceTech` | Bottom nav Notifications tab | Repeating gradient CTAs per row (N competing primary buttons); errors collapse into empty state |
| 16 | `features/support/presentation/screens/support_screen.dart` | all | Home header icon, Settings | Asymmetric tab layout; no structured error/retry UI |
| 17 | `features/auth/presentation/screens/settings_screen.dart` | all | Profile/gear button, Desktop sidebar | Includes 7-accent palette picker (to be removed); theme toggle does not expose System / Light / Dark cleanly |

---

## 2. Sheets & Dialogs Inventory (21 modals)

| # | Sheet / Dialog (`mobile/lib/...`) | Trigger / Entry Point | Current Mechanism | Redesign Target (`AppSheet` / Dialog) |
|---|---|---|---|---|
| 1 | `features/support/presentation/widgets/contact_admin_sheet.dart` | Login screen (`c_login_contact_admin`) | `showCSheet` | `AppSheet` (title, email + copy/mailto pinned actions) |
| 2 | `features/auth/presentation/widgets/settings/settings_logout_card.dart` (logout confirm) | Settings logout button | `showDialog` | Themed `AlertDialog` with destructive outline/button |
| 3 | `core/navigation/widgets/sidebar_footer.dart` (desktop logout confirm) | Desktop sidebar logout | `showDialog` | Shared themed logout confirmation dialog |
| 4 | `core/sync/presentation/dead_letter_inspector_dialog.dart` | Sync status / Settings dead-letter inspector | `showDialog` | `AppSheet` / themed dialog with retry/clear actions |
| 5 | `features/auth/presentation/screens/supervisor_home_screen.dart` (`_showDownMachinesSheet`) | Supervisor home "Assets in downtime" tile | `showCSheet` | `AppSheet` with tappable `RecordRow` items → `MachineDetailScreen` |
| 6 | `features/work_orders/presentation/screens/work_orders_list_screen.dart` (filter sheet) | WO list filter button | `showCSheet` | `AppSheet` (status + department filters, reset + apply pinned) |
| 7 | `features/work_orders/presentation/screens/work_order_detail_screen.dart` (`_showMissingFieldsSheet`) | Finish repair button when required fields missing | `showCSheet` | `AppSheet` listing missing items with jump/close action |
| 8 | `features/work_orders/presentation/widgets/assign_technician_dialog.dart` | WO detail Assign button (supervisor) | `showModalBottomSheet` | `AppSheet` with search/list of active technicians + pinned confirm |
| 9 | `features/work_orders/presentation/widgets/parts_picker/spare_parts_picker_sheet.dart` | WO detail Add parts button (`cwo_open_parts_picker_btn`) | `showModalBottomSheet` | `AppSheet` (BOM first, stock badges, keyboard-safe qty, pinned submit) |
| 10 | `features/work_orders/presentation/widgets/repair/failure_code_dropdown.dart` (picker sheet) | WO detail Failure code selector (`cwo_failure_code_selector`) | `showModalBottomSheet` | `AppSheet` with search + categorized failure codes |
| 11 | `features/work_orders/presentation/widgets/repair/completion_sheet.dart` | WO detail Finish repair confirmation | `showCSheet` | `AppSheet` (summary, consumed parts, downtime input, pinned confirm) |
| 12 | `features/work_orders/presentation/widgets/repair/pending_parts_sheet.dart` | WO detail Waiting for parts button (`cwo_pending_parts_btn`) | `showCSheet` | `AppSheet` (keyboard-safe note field, pinned confirm) |
| 13 | `features/work_orders/presentation/widgets/handshake/action_card_supervisor_review_section.dart` (reject reason sheet) | Supervisor Review Reject button (`review_reject_btn`) | `showCSheet` | `AppSheet` (required reason input, pinned destructive confirm) |
| 14 | `features/work_orders/presentation/widgets/comments/wo_comments_section.dart` (full thread sheet) | WO detail "View all comments" (`wo_comments_view_all_btn`) | `showModalBottomSheet` | `AppSheet` (full scrollable thread + pinned keyboard-safe composer) |
| 15 | `features/work_orders/presentation/widgets/photos/photo_picker_row.dart` (camera/gallery source sheet) | Add photo button (`wo_photo_add_btn`) | `showCSheet` | `AppSheet` (Camera / Gallery options, 48 dp targets) |
| 16 | `features/work_orders/presentation/widgets/photos/photo_picker_row.dart` (fullscreen photo lightbox) | Tap thumbnail in `WoPhotosSection` | `showDialog` | Fullscreen dark viewer dialog with close button |
| 17 | `features/assets/presentation/widgets/downtime_report_sheet.dart` | Machine detail "Log downtime" button | `showCSheet` | `AppSheet` (category, reason, maintenance flag, pinned submit) |
| 18 | `features/assets/presentation/widgets/production_update_sheet.dart` | Machine detail "Update production" button | `showCSheet` | `AppSheet` (meters/speed inputs, pinned submit) |
| 19 | `features/assets/presentation/screens/qr_machine_scanner_screen.dart` (unknown machine sheet) | QR scan of unknown code | `showCSheet` | `AppSheet` with manual code lookup |
| 20 | `features/assets/presentation/widgets/scanned_machine_sheet.dart` | Legacy (unused after Phase 6) | `showCSheet` | **Delete in UX-6** (zero callers) |
| 21 | `features/auth/presentation/widgets/switch_persona_bottom_sheet.dart` | Legacy dev persona switcher | `showCSheet` | **Delete in UX-6** (zero callers) |

---

## 3. Design-System Debt Audit (measured from `mobile/lib/`)

| Metric | Measured Value | Target in Redesign |
|---|---|---|
| Colour systems | 3 overlapping (`CPalette`, `AppColors`, `AppPalettes`) | 1 (`CmmsColors` ThemeExtension + `ColorScheme`) |
| `Theme.of(context).colorScheme` usages | 0 | Primary colour lookup across all widgets |
| Literal `fontSize:` declarations | 380 occurrences across **27** distinct sizes (many `.5`) | 6 semantic `AppText` styles (`28, 20, 16, 15, 13, 12`) |
| Literal `SizedBox(width/height: ...)` gaps | 457 | `AppSpace` tokens (`4, 8, 12, 16, 20, 24, 32`) |
| `BorderRadius.circular(...)` declarations | 149 across **20** distinct radii | `AppRadius` tokens (`8, 12, 16, 24, pill`) |
| Ad-hoc `BoxShadow(...)` declarations | 19 | `AppElevation` (`0, 1, 3`) + hairline borders |
| `Semantics(...)` usages | 1 | Every interactive component & status badge |
| Status colour maps | Contradicting copies (2 WO-status maps, 3 machine-status maps) | 1 `lib/core/design/status_styles.dart` |
| Font loading | Runtime `google_fonts` (fails on offline factory LAN) | Bundled `assets/fonts/Cairo-*.ttf` & `Inter-*.ttf` (OFL) |
| Default theme | Dark ("Cyber Electric") + 7 accent palettes | **Light** default + real Dark + single Energya palette |

---

## 4. Dead / Unused Widgets Scheduled for Removal (Phase UX-6)

Verify zero references before deleting:
- `SwitchPersonaBottomSheet` (`features/auth/presentation/widgets/switch_persona_bottom_sheet.dart`)
- `ScannedMachineSheet` (`features/assets/presentation/widgets/scanned_machine_sheet.dart`)
- `RingStatCard`, `PulseDot`, `SwipeActionButton`, `WoSwipeGradientButton`, `StrandPatternBackground`, `ShiftChronologyBadge`, `PersonaIndicatorChip`
- Legacy theme files (deleted in UX-1): `light_theme_builder.dart`, `dark_theme_builder.dart`, `accent_palette.dart`
- Legacy bridges (deleted in UX-6 after all screens migrate): `c_kit.dart`, `wo_visuals.dart`, `home_kit.dart`, `CPalette`, `AppColors`

---

## 5. Protected Test Keys (NEVER remove or rename)

### 5.1 Keys directly asserted in `mobile/test/`
- `c_login_contact_admin`
- `completion_part_row_<part.id>` (e.g. `completion_part_row_sp-1`, `completion_part_row_sp-2`)
- `cwo_hs_complete_btn`
- `machine_detail_report_btn`
- `machine_history_row_<row.id>` (e.g. `machine_history_row_a`, `machine_history_row_b`, `machine_history_row_pm`, `machine_history_row_stop1`)
- `my_work_search_field`
- `my_work_tab_overdue` (and sibling tabs `my_work_tab_all`, `my_work_tab_requests`, `my_work_tab_active`)
- `parts_picker_confirm_btn`
- `parts_picker_submit_btn`
- `pm_limit_<item.id>` (e.g. `pm_limit_i-1`)
- `repeat_failure_alert_card`
- `review_approve_btn`
- `review_reject_btn`
- `supervisor_review_section`
- `wo_comment_input`
- `wo_comment_send_btn`
- `wo_photo_add_btn`
- `wo_photo_retry_<item.id>` (e.g. `wo_photo_retry_p-0`)

### 5.2 Additional interactive keys in `mobile/lib/` to preserve
- `cwo_actions_taken_field`, `cwo_confirm_complete_btn`, `cwo_failure_code_selector`, `cwo_open_parts_picker_btn`, `cwo_pending_parts_btn`, `cwo_root_cause_field`, `cwo_toggle_audit_log_btn`
- `home_support_btn`
- `machine_breakdown_history_list`
- `my_work_machine_filter_chip`, `my_work_qr_btn`
- `pm_comment_<item.id>`, `pm_fail_<item.id>`, `pm_num_<item.id>`, `pm_pass_<item.id>`, `pm_tile_<item.id>`
- `pp_confirm_btn`, `pp_note_field`
- `review_reject_confirm_btn`, `review_reject_reason_field`
- `sup_assets_downtime_tile`
- `tech_next_wo_card`, `tech_stat_down_machines`, `tech_stat_requests`, `tech_stat_work_orders`
- `wo_comments_view_all_btn`
