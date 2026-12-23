"""The people file for the launch: who gets an account and with which code. Made-up people only.

  python factory/tests/test_build_people.py
"""
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import build_people as bp


def row(factory, dept, name, job, code=None, email=None):
    return {"factory": factory, "department": dept, "name": name, "job": job, "code": code, "email": email}


def account(name, role, specialty=None, code=None, email=None):
    return {"full_name": name, "role": role, "specialty": specialty, "employee_code": code, "email": email}


USERS = [
    *[row("Power", "Drawing", f"Drawer {n}", "مشرف وردية", email=f"drawer{n}@energya.local") for n in range(1, 5)],
    row("Power", "Extrusion", "Boss A", "مشرف عام", email="boss.a@energya.local"),
    row("Power", "Extrusion", "Boss B", "مشرف عام"),
    row("Telecom", "Bunching", "Tel Boss", "مشرف عام", code="57", email="57@energya.local"),
    row("Telecom", "Bunching", "Tel One", "مشرف وردية", code="1001"),
    row("Telecom", "Bunching", "Tel Two", "مشرف وردية", code="57"),
    row("Telecom", "Nowhere", "Lost", "مشرف وردية"),
]
ACCOUNTS = [
    *[account(f"Mech {n}", "MAINTENANCE_SUPERVISOR", "mechanical", email=f"mech{n}@energya.local") for n in range(1, 4)],
    account("Elec 1", "MAINTENANCE_SUPERVISOR", "electrical", code="93"),
    account("Elec 2", "MAINTENANCE_SUPERVISOR", "electrical"),
    account("Root", "ADMIN"),
    account("Mech Eng", "MAINTENANCE_ENGINEER"),
    account("Drawer 1", "PRODUCTION_SUPERVISOR"),
]


class People(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.people, cls.surplus = bp.build(USERS, ACCOUNTS)

    def of(self, department):
        return [p for p in self.people if p["department"] == department]

    def named(self, name):
        return next(p for p in self.people if p["name"] == name)

    def test_every_department_gets_a_general_supervisor_three_shifts_and_an_engineer(self):
        for d in bp.DEPARTMENTS:
            got = sorted((p["role"], p["shift"] or 0) for p in self.of(d.code))
            self.assertEqual(got, [("GENERAL_SUPERVISOR", 0), ("PRODUCTION_ENGINEER", 0), ("PRODUCTION_SUPERVISOR", 1), ("PRODUCTION_SUPERVISOR", 2), ("PRODUCTION_SUPERVISOR", 3)], d.code)

    def test_maintenance_is_three_mechanical_and_three_electrical(self):
        lead = [p for p in self.people if p["role"] == "MAINTENANCE_SUPERVISOR"]
        self.assertEqual(sorted((p["specialty"], p["shift"]) for p in lead), [("electrical", 1), ("electrical", 2), ("electrical", 3), ("mechanical", 1), ("mechanical", 2), ("mechanical", 3)])
        self.assertEqual(len(self.people), 5 * len(bp.DEPARTMENTS) + 6)

    def test_codes_are_four_digits_one_each_and_old_ones_are_kept(self):
        codes = [p["code"] for p in self.people]
        self.assertTrue(all(len(c) == 4 and c.isdigit() for c in codes), codes)
        self.assertEqual(len(codes), len(set(codes)))
        self.assertEqual((self.named("Tel Boss")["code"], self.named("Tel One")["code"], self.named("Elec 1")["code"]), ("0057", "1001", "0093"))
        # The second holder of a code gets a new one, and no new code repeats a kept one.
        self.assertNotIn(self.named("Tel Two")["code"], ("0057", "1001"))
        self.assertTrue(all(int(c) >= 1001 for c in codes if c not in ("0057", "1001", "0093")))

    def test_missing_people_are_named_by_their_job(self):
        names = [p["name"] for p in self.of("tapeArmour")]
        self.assertIn("مشرف عام - التسليح", names)
        self.assertIn("مشرف وردية 2 - التسليح", names)
        self.assertIn("مهندس - التسليح", names)
        self.assertIn("مشرف صيانة كهرباء 3", [p["name"] for p in self.people])

    def test_the_sign_in_address_stays_unless_it_was_made_from_an_old_code(self):
        self.assertEqual(self.named("Drawer 1")["email"], "drawer1@energya.local")
        self.assertEqual(self.named("Tel Boss")["email"], "0057@energya.local")
        placeholder = self.named("مهندس - السحب")
        self.assertEqual(placeholder["email"], f"{placeholder['code']}@energya.local")

    def test_the_rest_are_listed_and_not_created(self):
        left = {s["name"]: s["reason"] for s in self.surplus}
        self.assertEqual(set(left), {"Drawer 4", "Boss B", "Lost", "Root", "Mech Eng"})
        self.assertNotIn("Drawer 4", [p["name"] for p in self.people])

    def test_the_file_has_no_password_and_reads_back(self):
        import openpyxl
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / "people.xlsx"
            bp.write(path, self.people, self.surplus)
            book = openpyxl.load_workbook(path, read_only=True)
            sheet = book["الأشخاص"]
            head = next(sheet.iter_rows(values_only=True))
            self.assertEqual(head, tuple(bp.COLUMNS.values()))
            self.assertFalse(any("سر" in str(h) for h in head))
            self.assertEqual(sheet.max_row, len(self.people) + 1)
            self.assertEqual(book["زيادة"].max_row, len(self.surplus) + 1)
            book.close()
            tel = next(r for r in bp.read_people(path) if r["code"] == "0057")
            self.assertEqual((tel["role"], tel["department"], tel["name"]), ("GENERAL_SUPERVISOR", "tel_bunching", "Tel Boss"))


if __name__ == "__main__":
    unittest.main()
