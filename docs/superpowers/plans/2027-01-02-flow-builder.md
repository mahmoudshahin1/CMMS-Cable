# Flow builder in the web admin

The admin draws what happens to a fault report and to an internal stop (and to flows of their own) by
dragging steps and joining them with arrows, tries the drawing on a trial machine, then confirms it.

## How it works

- `flows` holds the drawing being edited; `flow_versions` every drawing put on trial or confirmed;
  `flow_runs` one report going through one version; `flow_tasks` the answers asked for; `flow_log` what happened.
- A report finishes on the version it started with. The path is enforced in the database, so older phone apps keep working.
- An error inside a flow never stops a report: the people told before there were flows are told.
- Trial: one machine (`machines.is_trial`) that only the admins and the chosen testers see, in no report.
- `app_settings.order_flow`, `due_hours` and `features.technician_assign` are a copy written when a flow is confirmed.

## Checklist

- [x] A1 Engine: runs, answers, waits, late answers, flows beside a report, internal stops
- [x] A2 Today's two paths drawn from the settings; open reports and old approvals carried over
- [x] A3 Checks on a drawing, dry run on paper, trial, confirm, restore, switch, delete, log
- [x] A4 Trial machine: seen by testers only, in no report, no WhatsApp
- [x] A5 SQL tests; e2e and clean-up scripts updated
- [x] A6 Down files
- [x] B1 Web: canvas, cards, arrows, layout, minimap, zoom, undo
- [x] B2 Web: side panel for every kind of step; list view on a phone
- [x] B3 Web: flows list, new flow, problems, try on paper
- [x] B4 Web: trial, confirm, versions, restore, follow-up of reports
- [x] B5 Web: old "order path" and "flows" panels replaced; settings and log wording
- [x] C1 Web: answer (agree / refuse) on a report and a stop; "waiting for me"; the bell
- [x] D1 Phone: answer on a report; "waiting for me"; notices
- [x] E1 Requests (workshop, and later leave and overtime) on the same engine and builder
- [x] F1 Every block reviewed; web and mobile CI green
- [x] F2 Package for the server: built on it, tried before it goes in, flow check that leaves nothing
- [x] F3 The two other changes taken in (shift of an internal stop, divided report), everything checked again, the zip
- [x] F4 After the go-ahead: merge, and the package again from what was merged

## Final version 1.8.0 (build 15): the phone's update button

What was there: a card over the app that only opened the phone's browser on the file (`features/update/`),
a made-up version number in the settings. Both are changed, nothing is added beside them.

- [x] G1 `app-version.json` also tells size and fingerprint; older apps leave them out of account
- [x] G2 Phone: download inside the app, goes on after a break, checks the file, says it when there is no room
- [x] G3 Phone: permission to install the first time, Android's install screen, signed-with-another-key said before it
- [x] G4 Settings show the real version and look for an update; one card for every step, browser as the way out
- [x] G5 What waits on the phone is read by the new version (test with what the old one wrote)
- [x] G6 An app one build older, to try the button with on one phone; steps in the package's CLAUDE.md
- [x] H1 The whole app gone over on the final version: the 17 end-to-end suites on the real API layer, every role through
      every page of the built site, a shift played through the screens, an upgrade of an older database with open reports
- [x] H2 Web: a first password without web access froze the page; the app link could hand out an older kept file
- [x] H3 Phone on weak Wi-Fi: first password, role never guessed, a call without an end, a server that is away during an
      update, work that was not sent is shown and sent again, sign-out says what is left, photo and comment of a page that
      was left, no sending while a voice note is recorded, changes asked for in the server's time
- [ ] H4 For the owner to decide: stop hours of work done without a connection count from when it was sent
- [x] G7 Reviewed until approved; everything together checked again; main moves only after CI is green on the same commit
