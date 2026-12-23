#!/usr/bin/env python3
"""Clear every report, and optionally fill the system with sample ones to show how it looks.

  python3 deploy/factory/demo_data.py                    # shows what is there now, changes nothing
  python3 deploy/factory/demo_data.py --samples --yes    # clears the reports, then adds the samples
  python3 deploy/factory/demo_data.py --clear --yes      # clears the reports and the samples (before going live)

A full pg_dump is written to deploy/backups/ before anything is deleted.
Users, machines, spare parts and PM templates stay. Machines go back to "running",
because the reports that stopped them are gone.
The samples belong to three sample people who cannot sign in; --clear removes them too.
"""
import datetime as dt, json, os, pathlib, re, subprocess, sys, uuid

ROOT = pathlib.Path(__file__).resolve().parents[2]
ENV = (ROOT / "deploy" / ".env").read_text(encoding="utf8")
def env(k, default=""):
    m = re.search(rf"^{k}=(.*)$", ENV, re.M)
    return m.group(1).strip().strip('"') if m else default
DB = os.environ.get("DB_CONTAINER", "supabase-db")
DBNAME = env("POSTGRES_DB", "postgres") or "postgres"
PGENV = ["-e", "PGPASSWORD=" + env("POSTGRES_PASSWORD")]
if re.search(r"supabase\.(co|com)", env("SUPABASE_PUBLIC_URL")):
    sys.exit("This script is for the factory server only, not a cloud project.")

def psql(sql):
    r = subprocess.run(["docker", "exec", "-i"] + PGENV + [DB, "psql", "-U", "postgres", "-d", DBNAME, "-v", "ON_ERROR_STOP=1", "-X", "-q", "-tA"],
                       input=sql.encode(), capture_output=True)
    if r.returncode: sys.exit("SQL error, nothing was changed: " + r.stderr.decode())
    return r.stdout.decode().strip()
def q(v): return "NULL" if v is None else "'" + str(v).replace("'", "''") + "'"

NOTE = "عينة للعرض، مش عطل حقيقي."
REPORTER, MECH, ELEC = (f"5a3b1e00-0000-4000-8000-00000000000{n}" for n in (1, 2, 3))
PEOPLE = [(REPORTER, "مشرف صيانة (عينة)", "MAINTENANCE_SUPERVISOR", None), (MECH, "فني ميكانيكا (عينة)", "MAINTENANCE_TECH", "mechanical"), (ELEC, "فني كهرباء (عينة)", "MAINTENANCE_TECH", "electrical")]

M, E, B = "mechanical", "electrical", "mechanical_electrical"
# machine, title, type, priority, status, hours since it was reported, hours it took, cause, work done, failure code
SAMPLES = [
    ("CS01", "صوت عالي من الجيربوكس", M, "high", "verifiedClosed", 27 * 24, 6, "تآكل في تروس الجيربوكس", "تغيير الترس وتغيير الزيت", "MECH-GEAR"),
    ("EX03", "حرارة المنطقة 3 مش ثابتة", E, "high", "verifiedClosed", 24 * 24, 3.5, "حساس الحرارة تالف", "تغيير الحساس ومعايرته", "ELEC-SENSOR"),
    ("DR01", "قطع سلك متكرر", M, "medium", "verifiedClosed", 21 * 24, 4, "بكرة الجر متآكلة", "تغيير البكرة", "PROC-WIREBRK"),
    ("T-BN03", "الماكينة بتفصل لوحدها", E, "high", "verifiedClosed", 18 * 24, 2, "حمل زائد على الإنفرتر", "ضبط الحماية وتنظيف المروحة", "ELEC-DRIVE"),
    ("T-BN04", "سير الجر مرتخي", M, "medium", "verifiedClosed", 15 * 24, 1.5, "ارتخاء السير", "شد السير", "MECH-BELT"),
    ("CS01", "الموتور الرئيسي سخن وفصل", B, "critical", "verifiedClosed", 12 * 24, 9, "رولمان بلي تالف مع حمل زائد", "تغيير الرولمان وفحص عزل الموتور", "ELEC-MOTOR"),
    ("CCV02", "تسريب زيت هيدروليك", M, "high", "verifiedClosed", 9 * 24, 5, "جوان تالف", "تغيير الجوان", "HYD-LEAK"),
    ("T-EX12", "شاشة التحكم مش بترد", E, "medium", "verifiedClosed", 6 * 24, 2.5, "عطل في كارت الاتصال", "تغيير الكارت", "ELEC-PLC"),
    ("RW02", "اهتزاز عالي في اللف", M, "medium", "verifiedClosed", 4 * 24, 3, "عدم استقامة", "ضبط المحاذاة", "MECH-ALIGN"),
    ("T-BN06", "ضغط الهواء واطي", M, "medium", "completed", 30, 2, "خرطوم هواء مقطوع", "تغيير الخرطوم", "PNEU-AIR"),
    ("EX07", "موتور الجر مش بيقوم", E, "high", "verified", 26, 4, "كونتاكتور محروق", "تغيير الكونتاكتور", "ELEC-MOTOR"),
    ("QD01", "ذراع الشد واصل للآخر", M, "high", "pendingParts", 50, None, None, None, None),
    ("CS02", "صوت احتكاك وفصل كهرباء", B, "critical", "inProgress", 5, None, None, None, None),
    ("T-DT2000", "مروحة التبريد واقفة", E, "medium", "inProgress", 3, None, None, None, None),
    ("DR05", "انزلاق سير الكابستان", M, "high", "assigned", 2, None, None, None, None),
    ("ST02", "فرملة البكرة مش ماسكة", M, "medium", "open", 1.5, None, None, None, None),
    ("EX05", "إنذار حرارة على السخان", E, "high", "open", 0.7, None, None, None, None),
    ("T-BN05", "الماكينة واقفة ومش بتستجيب", B, "critical", "open", 0.2, None, None, None, None),
]
# internal stops: machine, days ago, start hour (UTC), hours, category, reason
STOPS = [("CS01", 10, 8, 2, "internal", "تغيير طلبية"), ("EX03", 7, 6, 1.5, "internal", "انتظار خامة"),
         ("DR01", 5, 9, 1, "mechanical", "تنظيف وتشحيم"), ("T-BN03", 3, 7, 0.5, "internal", "تغيير وردية"), ("RW02", 2, 10, 1, "electrical", "ضبط إعدادات")]

IMMUTABLE = [("work_order_attachments", "trg_wo_attachments_immutable"), ("work_order_comments", "trg_wo_comments_immutable"), ("work_order_commands", "trg_wo_commands_immutable"),
             ("work_order_events", "trg_wo_events_immutable"), ("work_order_parts", "trg_wo_parts_immutable")]

def clear_sql():
    switch = lambda word: "".join(f"ALTER TABLE public.{t} {word} TRIGGER {g};\n" for t, g in IMMUTABLE)
    people = ",".join(q(p[0]) for p in PEOPLE)
    return switch("DISABLE") + "SET LOCAL storage.allow_delete_query = 'true';\n" + f"""
DELETE FROM public.pm_readings WHERE work_order_id IS NOT NULL;
DELETE FROM public.work_order_attachments; DELETE FROM public.work_order_comments; DELETE FROM public.work_order_parts;
DELETE FROM public.work_order_events; DELETE FROM public.work_order_commands; DELETE FROM public.work_order_specialty_tracks;
DELETE FROM public.downtime_logs; DELETE FROM public.machine_internal_stops; DELETE FROM public.work_orders;
DELETE FROM private.work_order_counters;
DELETE FROM storage.objects WHERE bucket_id = 'work-order-attachments';
DELETE FROM auth.users WHERE id IN ({people});
UPDATE public.machines SET status = 'running' WHERE status IN ('downtimeMaintenance', 'underRepair');
""" + switch("ENABLE")

def samples_sql(now):
    have = set(psql("select code from public.machines").split("\n"))
    ago = lambda h: (now - dt.timedelta(hours=h)).isoformat()
    out = []
    for uid, name, role, specialty in PEOPLE:
        mail = f"sample.{uid[-1]}@samples.invalid"
        # No password and banned: these people exist only to put a name on the samples.
        out.append(f"INSERT INTO auth.users (instance_id,id,aud,role,email,encrypted_password,banned_until,created_at,updated_at,raw_app_meta_data,raw_user_meta_data,confirmation_token,recovery_token,email_change,email_change_token_new) "
                   f"VALUES ('00000000-0000-0000-0000-000000000000','{uid}','authenticated','authenticated','{mail}','','2999-01-01',now(),now(),'{{}}','{{}}','','','','');")
        out.append(f"INSERT INTO public.user_profiles (id,email,full_name,role,specialty,is_active) VALUES ('{uid}','{mail}',{q(name)},'{role}',{q(specialty)},true) "
                   f"ON CONFLICT (id) DO UPDATE SET full_name=EXCLUDED.full_name, role=EXCLUDED.role, specialty=EXCLUDED.specialty;")
    made = 0
    for code, title, kind, priority, status, since, took, cause, done, failure in SAMPLES:
        if code not in have: continue
        made += 1
        wid = str(uuid.uuid4()); tech = ELEC if kind == E else MECH
        step = {"open": 0, "assigned": 1, "inProgress": 2, "pendingParts": 3, "completed": 4, "verified": 5, "verifiedClosed": 6}[status]
        seen, given, started = ago(since - min(0.1, since / 4)), ago(since - min(0.2, since / 3)), ago(since - min(0.5, since / 2))
        fixed = ago(since - took) if took else None
        closed = ago(since - took - 0.5) if status == "verifiedClosed" else None
        cats = {M: "{mechanical}", E: "{electrical}", B: "{mechanical,electrical}"}[kind]
        out.append(f"""INSERT INTO public.work_orders (id,title,description,machine_id,type,breakdown_type,failure_categories,status,priority,reported_by,created_at,updated_at,version,
 acknowledged_at,acknowledged_by,assigned_to_technician_id,assigned_by_supervisor_id,started_at,completed_at,closed_at,closed_by,root_cause,actions_taken,failure_code,downtime_minutes)
SELECT '{wid}',{q(title)},{q(NOTE)},id,'breakdown','{kind}','{cats}','open','{priority}','{REPORTER}','{ago(since)}','{ago(since)}',{step + 1},
 {q(seen if step else None)},{q(REPORTER if step else None)},{q(tech if step else None)},{q(REPORTER if step else None)},{q(started if step > 1 else None)},{q(fixed)},{q(closed)},{q(REPORTER if closed else None)},
 {q(cause)},{q(done)},(SELECT code FROM public.failure_codes WHERE code={q(failure)}),{int(took * 60) if took else 'NULL'} FROM public.machines WHERE code='{code}';
SELECT private.sync_wo_specialty_tracks('{wid}','{kind}');""")
        track = {0: "open", 1: "assigned", 2: "inProgress", 3: "pendingParts"}.get(step, "completed")
        out.append(f"UPDATE public.work_order_specialty_tracks SET status='{track}', assigned_to=CASE specialty WHEN 'electrical' THEN {q(ELEC)} ELSE {q(MECH)} END::uuid, "
                   f"started_at={q(started if step > 1 else None)}, completed_at={q(fixed)}, completed_by=CASE WHEN {q(fixed)} IS NULL THEN NULL WHEN specialty='electrical' THEN '{ELEC}'::uuid ELSE '{MECH}'::uuid END, "
                   f"duration_minutes={int(took * 60) if took else 'NULL'} WHERE work_order_id='{wid}' AND {step}>0;")
        # Through "in progress" first: that is what moves the machine to stopped, then under repair, then running.
        for s in (["inProgress"] if step > 1 else []) + ([status] if status not in ("open", "inProgress") else []):
            out.append(f"UPDATE public.work_orders SET status='{s}' WHERE id='{wid}';")
        history = [("REPORTED", None, "open", ago(since), REPORTER, {"title": title, "type": "breakdown", "priority": priority, "breakdown_type": kind}),
                   ("ACKNOWLEDGED", "open", "open", seen, REPORTER, {}), ("ASSIGNED", "open", "assigned", given, REPORTER, {"technician_id": tech}),
                   ("REPAIR_STARTED", "assigned", "inProgress", started, tech, {})]
        rows = history[:1] if step == 0 else history[:3] if step == 1 else list(history)
        if step == 3: rows.append(("WAITING_FOR_PARTS", "inProgress", "pendingParts", ago(since - 2), tech, {"note": "في انتظار قطعة من المخزن"}))
        if step > 3: rows.append(("REPAIR_COMPLETED", "inProgress", "completed", fixed, tech, {"root_cause": cause, "actions_taken": done}))
        if step == 5: rows.append(("TEST_RUN_PASSED", "completed", "verified", ago(since - took - 0.2), REPORTER, {}))
        if step == 6: rows.append(("CLOSED", "completed", "verifiedClosed", closed, REPORTER, {}))
        for event, old, new, at, who, payload in rows:
            out.append(f"INSERT INTO public.work_order_events (id,work_order_id,event_type,actor_id,occurred_at,received_at,old_status,new_status,payload) "
                       f"VALUES (gen_random_uuid(),'{wid}','{event}','{who}','{at}','{at}',{q(old)},{q(new)},{q(json.dumps(payload, ensure_ascii=False))});")
    for code, days, hour, hours, category, reason in STOPS:
        if code not in have: continue
        start = (now - dt.timedelta(days=days)).replace(hour=hour, minute=0, second=0, microsecond=0)
        out.append(f"INSERT INTO public.machine_internal_stops (id,command_id,machine_id,started_at,ended_at,category,reason,created_by) SELECT gen_random_uuid(),gen_random_uuid(),id,'{start.isoformat()}','{(start + dt.timedelta(hours=hours)).isoformat()}','{category}',{q(reason + ' (عينة)')},'{REPORTER}' FROM public.machines WHERE code='{code}';")
    return "\n".join(out), made

COUNTS = {"work_orders": "maintenance orders", "work_order_attachments": "photos / files", "machine_internal_stops": "internal stops", "downtime_logs": "old downtime logs"}
for table, label in COUNTS.items(): print(f"{label:20}: {psql(f'select count(*) from public.{table}')}")
samples, clear = "--samples" in sys.argv, "--clear" in sys.argv
if "--yes" not in sys.argv or samples == clear:
    print("\nNothing was changed. To go on: --samples --yes  (clear, then add samples)   or   --clear --yes  (clear only)"); sys.exit(0)

backups = ROOT / "deploy" / "backups"; backups.mkdir(parents=True, exist_ok=True)
now = dt.datetime.now(dt.timezone.utc)
dump = backups / f"pre-demo-data-{now:%Y%m%d-%H%M%S}.dump"
with open(dump, "wb") as f: subprocess.run(["docker", "exec"] + PGENV + [DB, "pg_dump", "-U", "postgres", "-d", DBNAME, "-Fc"], stdout=f, check=True)
if dump.stat().st_size < 10_000: sys.exit("The backup looks empty, so nothing was deleted.")
print("backup written      :", dump)
body, made = samples_sql(now) if samples else ("", 0)
psql("BEGIN;\n" + clear_sql() + body + "\nCOMMIT;")
print(f"done                : reports cleared, {made} sample orders added")
