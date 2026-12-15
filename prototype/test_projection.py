"""Run with: python -m unittest -v"""
import copy
import unittest
from pathlib import Path

from projection import GroupActivity

DATA = Path(__file__).parent / "data"
TIDEWATER, IRONLEAF, MESA_SUB, CINDER, BRAMBLE = "ACC-0001", "ACC-0203", "ACC-0220", "ACC-0262", "ACC-0285"
NORTHGATE = "ACC-0272"  # a Cinder venue


class ProjectionTest(unittest.TestCase):
    def setUp(self):
        self.g = GroupActivity(DATA)
        self.g.sync()

    def count(self, holding, **kw):
        return len(self.g.timeline(holding, group_meetings=False, **kw))

    def test_row_total(self):
        self.assertEqual(len(self.g.activities), 936)
        self.assertEqual(len(self.g.rows), 939)

    def test_backfill_twice_changes_nothing(self):
        before = copy.deepcopy(self.g.rows)
        self.g.sync()
        self.assertEqual(self.g.rows, before)

    def test_group_timelines(self):
        self.assertEqual(self.count(TIDEWATER), 183)
        self.assertEqual(self.count(CINDER), 62)
        self.assertEqual(self.count(BRAMBLE), 39)
        self.assertEqual(self.g.account_page(BRAMBLE), [])

    def test_sub_holding(self):
        self.assertEqual(self.count(IRONLEAF), 53)
        self.assertEqual(self.count(MESA_SUB), 3)

    def test_meeting_copies_are_grouped(self):
        self.assertEqual(len(self.g.timeline(CINDER)), 52)
        meetings = [r for h in self.g.top_holdings() for r in self.g.timeline(h) if r["source"] == "Event"]
        self.assertEqual(len(meetings), 25)

    def test_team_filter(self):
        rows = self.g.timeline(CINDER, team="Account Management")
        self.assertEqual([r["date"] for r in rows], ["2026-10-06", "2026-08-13"])

    def new_task(self, **changes):
        task = {**self.g.activities["TSK-00001"], "id": "TSK-NEW", "account": NORTHGATE, "contact": "", **changes}
        self.g.activities["TSK-NEW"] = task
        self.g.sync(["TSK-NEW"])
        return task

    def test_new_task_without_contact(self):
        before = len(self.g.account_page(NORTHGATE))
        self.new_task()
        self.assertEqual(self.count(CINDER), 63)
        self.assertEqual(len(self.g.account_page(NORTHGATE)), before + 1)

    def test_delete_and_restore(self):
        on_venue = len(self.g.account_page(NORTHGATE))
        task = self.new_task()
        del self.g.activities["TSK-NEW"]
        self.g.sync(["TSK-NEW"])
        self.assertEqual(self.count(CINDER), 62)
        self.assertEqual(len(self.g.account_page(NORTHGATE)), on_venue)
        self.g.activities["TSK-NEW"] = task
        self.g.sync(["TSK-NEW"])
        self.assertEqual(self.count(CINDER), 63)
        self.assertEqual(len(self.g.account_page(NORTHGATE)), on_venue + 1)

    def test_private_event_is_not_copied(self):
        self.new_task(source="Event", private=True)
        self.assertEqual(self.count(CINDER), 62)

    def test_venue_moves_to_another_group(self):
        moved = sum(a["account"] == NORTHGATE for a in self.g.activities.values())
        self.assertGreater(moved, 0)
        originals = copy.deepcopy(self.g.activities)
        self.g.move_account(NORTHGATE, BRAMBLE)
        self.assertEqual(self.g.activities, originals)
        self.assertEqual(self.count(CINDER), 62 - moved)
        self.assertEqual(self.count(BRAMBLE), 39 + moved)
        self.assertEqual(len(self.g.rows), 939)

    def test_sub_holding_moves_to_another_group(self):
        self.g.move_account(MESA_SUB, CINDER)
        self.assertEqual((self.count(IRONLEAF), self.count(CINDER), self.count(MESA_SUB)), (50, 65, 3))

    def test_user_without_access_to_a_venue(self):
        readable = set(self.g.accounts) - {NORTHGATE}
        rows = self.g.timeline(CINDER, readable_accounts=readable, group_meetings=False)
        self.assertTrue(rows)
        self.assertNotIn(NORTHGATE, {r["account"] for r in rows})

    def test_quiet_groups(self):
        self.assertEqual(self.g.quiet_groups("2026-11-11", 14),
                         {"ACC-0042": "2026-10-23", "ACC-0178": "2026-10-28", "ACC-0310": "2026-09-23"})
        self.assertEqual(list(self.g.quiet_groups("2026-11-11", 30)), ["ACC-0310"])


if __name__ == "__main__":
    unittest.main()
