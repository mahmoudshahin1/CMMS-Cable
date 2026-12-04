# CMMS-Cable — To-Do delivery report

Branch: `feature/cmms-todo` (local only, not pushed, not merged to `main`).
Plan: `docs/superpowers/plans/2026-12-04-cmms-todo.md` · Spec: `docs/superpowers/specs/CMMS-todo.md`.
Executed by Antigravity (Phases 0–8) and by Claude Code (Phases 9–12, while Antigravity was idle), every phase reviewed and its tests re-run independently.

## Status per item

| # | Item (PDF) | Done | Where |
|---|---|---|---|
| U1 | "Contact admin" shows the admin email + opens mail | ✅ | mobile login sheet, web login dialog; email in `app_settings.admin_contact_email` |
| U2/U3 | Messages + complaints for every user, admin inbox | ✅ | mobile "الدعم والشكاوى", web `/support`, admin `/admin/inbox` (live badge) |
| U4 | Repair screen redesign | ✅ | numbered sections, single sticky finish button, completion summary sheet |
| U5 | Parts from catalog, multi-select with quantity, stock deducted | ✅ | picker sheet (BOM parts first, stock badge, over-stock warning); stock deducted server-side, never below 0, shortfall recorded |
| 1 | QR per machine + scan | ✅ | `CMMS:MACHINE:<code>`; mobile machine page (breakdown history, WOs, report button, MTBF/MTTR); web A4 label printing; QR button in "شغلي" |
| 2 | Photos + comments on reports | ✅ | up to 5 photos (compressed, offline-queued), comment threads on mobile + web, 📷/💬 counts in lists |
| 3 | Failure code, downtime, root cause on close + supervisor review | ✅ | required for breakdown/corrective; "waiting for parts"; approve/reject with reason; reviewer ≠ technician (enforced in the database); "Assets in downtime" counter |
| 4 | PM checklist with numeric limits | ✅ | numeric (unit, min/max) or pass/fail items; out-of-limit = exception + required comment; progress 3/9 + filters; templates page + "generate due PM" |
| 5 | Web dashboard first | ✅ | 4 KPIs (open, overdue, PM this week Sat–Fri Cairo, completed this month), status strip, open WOs, upcoming PM |
| 6 | TV screen per line | ✅ | `/tv`: row per line, red/grey/green/black cards, self-refreshing, full screen, 24-h clock |
| 7 | MTBF / MTTR + repeat-failure alert | ✅ | 90-day per machine and per line; alert when same failure code ≥ 3 times in 30 days on the same machine (web + mobile) |
| 8 | Board + Calendar views | ✅ | List / Table / Board / Calendar; board moves limited to what the role may do ("Move to…" menu as alternative to drag); Map deferred (allowed by PDF) |
| 9 | Mobile home + "شغلي" | ✅ | counters, "next work order", tabs All / Requests / Active / Overdue, search, pinned QR button; due dates by priority |
| 10 | Web guided tour | ✅ | 6 steps per role, Arabic/English, once on first login, replay button |

## Bugs found and fixed along the way
- Finishing a repair from the phone failed on the local server (app sent fields the local schema lacked) — fixed first (Phase 0).
- "Waiting for parts" and "reject" from the phone were never sent to the server — fixed, plus a test that every phone action is routed.
- Queued "finish repair" from an older app version now shows a clear message instead of a misleading one.
- Mixed Arabic/English text direction (part codes, units, comments) fixed across mobile and web.
- Department `tapeArmour` showed as a raw code on the web.
- Assign dialog listed deactivated technicians.

## Verification (final run)
- Backend e2e: admin/RBAC 34/34 · workflow 29/29 · support 9/9 · photos & comments 15/15 · PM 10/10 (all re-runnable).
- Mobile: `flutter test` 234/234, `flutter analyze` 0 errors / 0 warnings.
- Web: vitest 53/53, `check:i18n` 731 keys in both languages, `vue-tsc` + build OK.
- Browser-checked: board/calendar (incl. a real assignment), TV at 1920×1080 ar/en, guided tour end-to-end, Arabic RTL at 375 px.
- `factory/verify.sh`: all OK except "BACKUP_REMOTE_DIR not set" (offsite backup folder — configure on the real server).

## Known limits / not done
- Physical camera scan of a printed QR label not yet tried on a real phone (logic and payload are tested).
- No email server on the factory LAN: the admin is notified in-app (inbox badge), not by email.
- Map view of work orders deferred (optional in the PDF).
- Spare-part stock levels changed by the automated tests are not restored by the cleanup.
- Local database still contains e2e test data: run `deploy/factory/cleanup-e2e.sh` (dry run) then `--apply` before demos / the training video.
