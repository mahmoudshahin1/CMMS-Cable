"""The people file for the 1.6.0 launch.

Every department gets one general supervisor, three shift supervisors and an engineer; maintenance gets three
mechanical and three electrical supervisors. People with a code keep it (zeros put in front to make 4 digits);
the others get the next free code from 1001. A missing person is named by the job, to be renamed later.
The file is reviewed by the owner, and the accounts are made from it. It holds no password.

  python factory/build_people.py --users <users.xlsx> --accounts <accounts.json> [--out People-1.6.0.xlsx]

It reads names, so its input and output stay out of git.
"""
import argparse
import json
import pathlib
import re
from collections import namedtuple

Department = namedtuple("Department", "code factory sheet_name ar en")

DEPARTMENTS = [
    Department("drawing", "Power", "Drawing", "السحب", "Drawing"),
    Department("ccv", "Power", "CCV Insulation", "CV Insulation", "CV Insulation"),
    Department("stranding", "Power", "Stranding", "الجدل", "Stranding"),
    Department("screening", "Power", "Screening", "التجهيز", "Screening"),
    Department("extrusion", "Power", "Extrusion", "الغلاف الخارجي", "Extrusion"),
    Department("assembly", "Power", "Assembly & Rewinding", "إعادة لف", "Assembly & Rewinding"),
    Department("tapeArmour", "Power", "Tape Armouring", "التسليح", "Tape Armouring"),
    Department("tel_bunching", "Telecom", "Bunching", "البنشر", "Bunching"),
    Department("tel_extrusion", "Telecom", "Extrusion", "البثق", "Extrusion"),
    Department("tel_twisting", "Telecom", "Twisting & Stranding", "الجدل والتضفير", "Twisting & Stranding"),
    Department("tel_coiling", "Telecom", "Coiling & Packing", "اللف والتعبئة", "Coiling & Packing"),
    Department("tel_rewinding", "Telecom", "Rewinding", "إعادة اللف", "Rewinding"),
    Department("tel_mica", "Telecom", "Mica Taping", "شريط الميكا", "Mica Taping"),
]
GENERAL, SHIFT, ENGINEER = "مشرف عام", "مشرف وردية", "مهندس"
TRADES = (("mechanical", "ميكانيكا"), ("electrical", "كهرباء"))
DOMAIN = "energya.local"
COLUMNS = {"factory": "المصنع", "department_name": "القسم", "job": "الوظيفة", "shift": "الوردية", "name": "الاسم",
           "code": "الكود", "email": "إيميل الدخول", "contact_email": "إيميل التقرير", "phone": "الموبايل",
           "role": "role", "department": "department", "specialty": "specialty"}
SURPLUS = {"name": "الاسم", "job": "الوظيفة", "department_name": "القسم", "code": "الكود", "reason": "السبب"}
NOTES = [
    "راجع الأسماء، واكتب الموبايل (للواتساب) وإيميل التقرير للمهندسين والمشرفين.",
    "الكود 4 أرقام، ومفيش اتنين بنفس الكود.",
    "اللي في ورقة (زيادة) مش هيتعمل لهم حساب. لو عاوز حد منهم، انقله لورقة (الأشخاص) مكان اسم مؤقت.",
    "متغيّرش أسماء الأعمدة ولا أعمدة role و department و specialty.",
]


def _digits(value):
    text = str(value if value is not None else "").strip()
    text = text.translate(str.maketrans("٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹", "01234567890123456789"))
    return text if re.fullmatch(r"[0-9]{1,4}", text) else ""


def _old_code(person):
    code = _digits(person.get("code", person.get("employee_code")))
    return code.zfill(4) if code else ""


def build(users, accounts):
    """(people to create, people left out) from the production sheet and the old accounts."""
    people, surplus = [], []

    def add(job, role, name, source=None, department=None, shift=None, specialty=None):
        source = source or {}
        people.append({"factory": department.factory if department else "الصيانة",
                       "department_name": f"{department.ar} · {department.en}" if department and department.ar != department.en else (department.en if department else ""),
                       "job": job, "shift": shift, "name": name, "code": _old_code(source), "email": (source.get("email") or "").strip().lower(),
                       "contact_email": "", "phone": "", "role": role, "department": department.code if department else "", "specialty": specialty or ""})

    def leave(source, reason, department_name=""):
        surplus.append({"name": (source.get("name") or source.get("full_name") or "").strip(), "job": source.get("job") or source.get("role") or "",
                        "department_name": department_name or source.get("department") or "", "code": _old_code(source), "reason": reason})

    known = {(d.factory, d.sheet_name): d for d in DEPARTMENTS}
    for u in users:
        if (str(u.get("factory")).strip(), str(u.get("department")).strip()) not in known:
            leave(u, "قسم مش معروف")

    for d in DEPARTMENTS:
        here = [u for u in users if (str(u.get("factory")).strip(), str(u.get("department")).strip()) == (d.factory, d.sheet_name)]
        generals = [u for u in here if str(u.get("job")).strip() == GENERAL]
        shifts = [u for u in here if str(u.get("job")).strip() != GENERAL]
        add(GENERAL, "GENERAL_SUPERVISOR", generals[0]["name"].strip() if generals else f"{GENERAL} - {d.ar}", generals[0] if generals else None, d)
        for extra in generals[1:]:
            leave(extra, "زيادة عن مشرف عام واحد", d.ar)
        for n in (1, 2, 3):
            one = shifts[n - 1] if len(shifts) >= n else None
            add(SHIFT, "PRODUCTION_SUPERVISOR", one["name"].strip() if one else f"{SHIFT} {n} - {d.ar}", one, d, shift=n)
        for extra in shifts[3:]:
            leave(extra, "زيادة عن 3 مشرفين وردية", d.ar)
        add(ENGINEER, "PRODUCTION_ENGINEER", f"{ENGINEER} - {d.ar}", None, d)

    leads = [a for a in accounts if a.get("role") == "MAINTENANCE_SUPERVISOR"]
    for specialty, arabic in TRADES:
        same = [a for a in leads if a.get("specialty") == specialty]
        for n in (1, 2, 3):
            one = same[n - 1] if len(same) >= n else None
            add(f"مشرف صيانة {arabic}", "MAINTENANCE_SUPERVISOR", one["full_name"].strip() if one else f"مشرف صيانة {arabic} {n}", one, shift=n, specialty=specialty)
        for extra in same[3:]:
            leave(extra, "زيادة عن 3 مشرفين صيانة")

    sheet_names = {str(u.get("name")).strip() for u in users}
    for a in accounts:
        role = a.get("role")
        if role == "PRODUCTION_SUPERVISOR":
            if str(a.get("full_name")).strip() not in sheet_names:
                leave(a, "مش في ملف الإنتاج")
        elif role != "MAINTENANCE_SUPERVISOR" or a.get("specialty") not in dict(TRADES):
            leave(a, "مش في الهيكل الجديد")

    _give_codes(people, {s["code"] for s in surplus if s["code"]})
    _give_emails(people)
    return people, surplus


def _give_codes(people, reserved):
    """A code already held stays with its first holder; the rest get the next free one from 1001."""
    taken = set()
    for p in people:
        if p["code"] and p["code"] not in taken:
            taken.add(p["code"])
        else:
            p["code"] = ""
    free = (str(n) for n in range(1001, 10000) if str(n) not in taken | reserved)
    for p in people:
        if not p["code"]:
            p["code"] = next(free)


def _give_emails(people):
    """The old sign-in address stays, unless it was made from an old code or somebody else has it."""
    seen = set()
    for p in people:
        email = p["email"]
        if not email or re.fullmatch(rf"[0-9]+@{re.escape(DOMAIN)}", email) or email in seen:
            p["email"] = f"{p['code']}@{DOMAIN}"
        seen.add(p["email"])


def read_users(path):
    import openpyxl
    rows = openpyxl.load_workbook(path, read_only=True).worksheets[0].iter_rows(values_only=True)
    head = [str(h).strip() for h in next(rows)]
    names = {"المصنع": "factory", "القسم": "department", "الاسم": "name", "الوظيفة": "job", "كود الموظف": "code", "اسم الدخول (Email)": "email"}
    users = []
    for values in rows:
        item = {names[h]: (str(int(v)) if isinstance(v, float) and v.is_integer() else v) for h, v in zip(head, values) if h in names}
        if str(item.get("name") or "").strip():
            item["name"] = str(item["name"])
            item["email"] = str(item.get("email") or "")
            users.append(item)
    return users


def read_accounts(path):
    data = json.loads(pathlib.Path(path).read_text(encoding="utf-8-sig"))
    return data if isinstance(data, list) else data.get("users", data.get("accounts", []))


def write(path, people, surplus):
    import openpyxl
    from openpyxl.styles import Font

    book = openpyxl.Workbook()

    def sheet(name, columns, rows, widths):
        ws = book.create_sheet(name)
        ws.sheet_view.rightToLeft = True
        ws.append(list(columns.values()))
        for cell in ws[1]:
            cell.font = Font(bold=True)
        for row in rows:
            ws.append([row.get(k) if row.get(k) not in (None, "") else None for k in columns])
        for key in ("code", "phone"):
            if key not in columns:
                continue
            column = list(columns).index(key) + 1
            for line in range(2, ws.max_row + 1):
                ws.cell(line, column).number_format = "@"  # keeps the zeros in front
        for letter, width in zip("ABCDEFGHIJKL", widths):
            ws.column_dimensions[letter].width = width
        ws.freeze_panes = "A2"

    book.remove(book.active)
    sheet("الأشخاص", COLUMNS, people, (10, 30, 20, 8, 30, 8, 28, 28, 16, 24, 14, 12))
    sheet("زيادة", SURPLUS, surplus, (30, 26, 24, 8, 30))
    notes = book.create_sheet("اقرا الأول")
    notes.sheet_view.rightToLeft = True
    for line in NOTES:
        notes.append([line])
    notes.column_dimensions["A"].width = 100
    book.save(path)


def read_people(path):
    """The reviewed file back, as the rows that accounts are made from."""
    import openpyxl
    book = openpyxl.load_workbook(path, read_only=True)
    rows = book["الأشخاص"].iter_rows(values_only=True)
    keys = {title: key for key, title in COLUMNS.items()}
    head = [keys.get(str(h).strip(), "") for h in next(rows)]
    people = []
    for values in rows:
        item = {k: ("" if v is None else str(v).strip()) for k, v in zip(head, values) if k}
        if item.get("name"):
            item["code"] = item.get("code", "").zfill(4) if item.get("code") else ""
            people.append(item)
    book.close()
    return people


def main(argv=None):
    ap = argparse.ArgumentParser(description="Write the people file for review")
    ap.add_argument("--users", required=True, help="the production supervisors sheet (.xlsx)")
    ap.add_argument("--accounts", required=True, help="the old accounts (.json)")
    ap.add_argument("--out", default=str(pathlib.Path.home() / "Desktop" / "People-1.6.0.xlsx"))
    args = ap.parse_args(argv)
    people, surplus = build(read_users(args.users), read_accounts(args.accounts))
    write(args.out, people, surplus)
    print(f"{len(people)} people and {len(surplus)} left out -> {args.out}")


if __name__ == "__main__":
    main()
