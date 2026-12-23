# Orders that match the shift: Implementation Plan (1.5.0)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Reports say what really happens in the shift: why an order waits, when a machine runs in part, who works on it, and accounts are made with the employee code.

**Architecture:** Two migrations add small facts to an order (kind of work, waiting reason, partial run, helpers, photo phase) and two small tables for the shift (crew, notes). Going to a partial run ends the stop through `work_order_past_stops`, so every existing hours report stays right. A `code-login` edge function signs in by code without showing e-mails to strangers.

**Tech Stack:** PostgreSQL, Supabase edge functions, Vue 3, Flutter.

**Spec:** The owner's message of 2026-12-23: user form pictures, department names, and the summary of the recorded meeting (5 headings).

## Global Constraints

- Phones and browsers on 1.4.x keep working: new parameters are optional, new columns have defaults.
- Numbers that count against maintenance leave out waiting that is not theirs.
- Text on screen: Arabic first, plain Egyptian; departments show Arabic and English in the admin pages.
- Method: native, no approval step (standing instruction of the owner).

## Decisions

| Asked | How |
|---|---|
| CV, Insulation | Department `ccv` is named "CV Insulation" in both languages; any name can be changed by the admin |
| Sign in by code | Code and password are enough; e-mail optional; old accounts with a code can use it too |
| Several departments, act on all | One chips field "أقسامه"; the first is the main one. Production already acts on all; operators get the same |
| Making / welding | `work_kind`: repair, machining, welding, other; specialties `welding`, `machining` |
| Waiting | `hold_reason`: spare_part, purchase, making, material, decision, technician_busy. The first four are outside maintenance |
| Partial run | `running_percent` 1–99, order stays open, machine status `partial` |
| Before / after | `phase` of a photo; before while open or repairing, after when finishing |
| More than one technician | `work_order_helpers`; helpers see the order and add files |
| Busy technician | `rpc_technicians_load` |
| Real crew against orders | `shift_crew` (typed by the lead) beside opened / finished orders |
| Closed is not back | Summary lists machines running in part and orders finished in the shift separately |
| Shift notes | `shift_notes`, optional link to an order |

## Review Focus

- A machine that stops again after a partial run: a new stop starts, hours are not counted twice.
- An order finished straight from a partial run, then opened again.
- Two people with the same code in old data: sign-in must not open the wrong account.
- An old phone that puts an order on hold without a reason: `spare_part`.
- Partial run on a machine with a second, full breakdown: the machine stays stopped.

### Task 1: People and departments
- [ ] `20261226000001_people_and_departments.sql`, `functions/code-login`, `functions/admin-users`; tests in `e2e_people.py`.
- [ ] Web form and mobile sign-in.
### Task 2: Orders in the field
- [ ] `20261226000002_field_orders.sql`; tests in `e2e_field.py`.
- [ ] Web order page, lists, plant colours.
- [ ] Phone: waiting reasons, partial run, helpers, busy technicians, photo phase.
### Task 3: The shift
- [ ] `rpc_shift_summary`, crew, notes; web page `/shift`; phone screen.
### Task 4: Ship 1.5.0
- [ ] All suites, updater (now also `code-login` and `admin-users`) tried on a copy at 1.4.2, files on the Desktop, emulator.
