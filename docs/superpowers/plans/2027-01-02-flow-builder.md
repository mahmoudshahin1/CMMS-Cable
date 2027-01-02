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
- [ ] F4 After the go-ahead: merge
