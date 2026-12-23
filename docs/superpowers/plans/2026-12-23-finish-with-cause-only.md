# Finish a repair with the cause only: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A technician finishes a repair by writing the cause only, and can add photos and a sound (recorded or from a file) in the same sheet.

**Architecture:** The server stops asking for the actions and the failure code. The finish sheet shows cause, photos and sound; the rest is folded and optional. Files go through the existing outbox (`add_attachment`) before the finish command, because an admin may turn on "photo required", which the server checks at the finish.

**Tech Stack:** PostgreSQL, Flutter (`file_selector`), Vue 3.

**Spec:** The owner's message of 2026-12-23 with a screenshot of the sheet "شغل الميكانيكا خلص": not everything required, only the cause; and a photo and a sound file can be uploaded. Method: native, no approval step (standing instruction of the owner).

## Global Constraints

- The same rule holds for one trade, two trades, phone and web.
- Preventive and inspection orders ask no cause, so they keep asking what was done.
- The admin's switches (`order_flow`) keep working; only `require_failure_code` changes, to `false`.
- Phones still on 1.4.2 must keep working.
- Bucket limits: 10 MB a file; jpg, png, webp; m4a, mp3, aac, wav, ogg (`.opus` is sent as `audio/ogg`).
- Version 1.4.3+9.

## Review Focus

- No connection while finishing: the files wait in the queue and are not lost.
- A sound file of another type or over 10 MB: a clear message, nothing attached.
- Blank actions: stored as empty, never as an invented English sentence.
- "Photo required" is on: the photo arrives before the finish.
- Recording still running when "خلصت" is pressed: the button waits until it is stopped.

### Task 1: Server
**Files:** Create `supabase/migrations/20261225000001_finish_with_cause_only.sql` and its down file; Test `deploy/factory/tests/e2e_specialty_tracks.py`, `e2e_workflow.py`.
**Produces:** `rpc_complete_specialty_track` and `rpc_complete_work_order` accept blank actions and code; a sound attachment writes the event `VOICE_NOTE_ATTACHED`.
- [ ] Add tests: finish with the cause only → accepted, `actions_taken IS NULL`; without the cause → `root_cause_required`; a preventive order without actions → `actions_taken_required`. See them fail.
- [ ] Write the migration, apply it locally, see the tests pass, commit.

### Task 2: Phone
**Files:** Modify `track_completion_sheet.dart`, `specialty_tracks_card.dart`, `voice_note_recorder_widget.dart`, `repair_progress.dart`, `work_order_handshake_mutator.dart`, `app_config.dart`, `attachment_service.dart`, `supabase_work_order_remote_data_source.dart`, `work_order_outbox_factory.dart`, `photo_picker_row.dart`; Create `widgets/voice_notes_list.dart`; Test `test/finish_with_cause_only_test.dart`.
**Produces:** `TrackCompletion` gains `List<String> photoPaths` and `String? voicePath`; `VoiceNoteRecorderWidget` gains `ValueChanged<bool>? onBusyChanged` and a "choose a file" button.
- [ ] Tests: cause alone returns a result; empty cause shows "لازم تكتبها" once; photo and sound come back in the result; `repairProgress` of a breakdown with a cause has nothing missing; blank actions stay null; `.opus` accepted, `.txt` refused.
- [ ] Implement, tests pass, commit.

### Task 3: Web
**Files:** Modify `WorkOrderDetailView.vue`, `WoPhotos.vue`, `workOrders.ts`, `config.ts`, `locale.ts`.
**Produces:** `uploadWorkOrderSound(woId: string, picked: File): Promise<string>`.
- [ ] Cause only is required; `WoPhotos` also adds and plays sounds. Types, tests, seen in the browser, commit.

### Task 4: Ship
- [ ] All tests; updater tried on a copy at 1.4.2; zip and APK on the Desktop; emulator on the server.
