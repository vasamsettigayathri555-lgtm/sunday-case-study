"""Group activity projection: the logic proposed for Group_Activity__c, outside Salesforce.

One row is stored per activity per holding above the account it was logged on.
The row key is activity ID + holding ID, so running the same sync twice changes nothing.
"""
import csv
from datetime import date, timedelta
from pathlib import Path

AUTOMATED_TEAM = "Integration User"


def read(folder, name):
    with open(Path(folder) / f"{name}.csv", encoding="utf-8") as f:
        return list(csv.DictReader(f))


class GroupActivity:
    def __init__(self, folder):
        self.accounts = {a["External_Id"]: a for a in read(folder, "accounts")}
        self.users = {u["External_Id"]: u for u in read(folder, "users")}
        self.contacts = {c["External_Id"]: c for c in read(folder, "contacts")}
        self.activities = {}
        for name, source in (("tasks", "Task"), ("events", "Event")):
            for r in read(folder, name):
                self.activities[r["External_Id"]] = {
                    "id": r["External_Id"],
                    "source": source,
                    "type": "Meeting" if source == "Event" else r["Task_Subtype"],
                    "subject": r["Subject"],
                    "date": r["Activity_Date"],
                    "time": r.get("Start_DateTime") or r["Created_Date"],
                    "account": r["Account_External_Id"],
                    "contact": r["Contact_External_Id"],
                    "owner": r["Owner_External_Id"],
                    "private": False,
                }
        self.rows = {}

    # Hierarchy helper
    def holdings_above(self, account_id):
        """Every holding from this account up to the top, including itself if it is one."""
        found, seen = [], set()
        while account_id and account_id not in seen:
            seen.add(account_id)
            account = self.accounts[account_id]
            if account["Record_Type"] == "Holding":
                found.append(account_id)
            account_id = account["Parent_External_Id"]
        return found

    def is_below(self, account_id, ancestor_id):
        while account_id:
            if account_id == ancestor_id:
                return True
            account_id = self.accounts[account_id]["Parent_External_Id"]
        return False

    # Projection
    def sync(self, activity_ids=None):
        """Insert or update the rows for these activities and remove rows that no longer apply."""
        ids = set(self.activities if activity_ids is None else activity_ids)
        wanted = {}
        for i in ids:
            act = self.activities.get(i)
            if act is None or act["private"]:
                continue
            for holding in self.holdings_above(act["account"]):
                wanted[f"{i}_{holding}"] = {**act, "holding": holding}
        for key in [k for k, r in self.rows.items() if r["id"] in ids and k not in wanted]:
            del self.rows[key]
        self.rows.update(wanted)

    def move_account(self, account_id, new_parent_id):
        """Change the parent, then rebuild the rows for the account and everything below it."""
        self.accounts[account_id]["Parent_External_Id"] = new_parent_id
        self.sync([i for i, a in self.activities.items() if self.is_below(a["account"], account_id)])

    # Reading
    def timeline(self, holding_id, team=None, readable_accounts=None, group_meetings=True):
        """Newest first. readable_accounts stands in for Salesforce account sharing."""
        rows = [r for r in self.rows.values() if r["holding"] == holding_id
                and (readable_accounts is None or r["account"] in readable_accounts)]
        return self.present(rows, team, group_meetings)

    def account_page(self, account_id):
        """What a user sees today: only what was logged on this one account."""
        return self.present([a for a in self.activities.values() if a["account"] == account_id])

    def present(self, rows, team=None, group_meetings=True):
        shown = {}
        for r in sorted(rows, key=lambda r: r["id"]):  # fixed order, so attendees always list the same way
            key = r["id"]
            if group_meetings and r["source"] == "Event":
                key = (r["account"], " ".join(r["subject"].lower().split()), r["time"])
            item = shown.setdefault(key, {**r, "owners": []})
            if r["owner"] not in item["owners"]:
                item["owners"].append(r["owner"])
        result = [r for r in shown.values()
                  if team is None or team in {self.users[o]["Team"] for o in r["owners"]}]
        return sorted(result, key=lambda r: (r["date"], r["time"], r["id"]), reverse=True)

    def top_holdings(self):
        return [i for i, a in self.accounts.items()
                if a["Record_Type"] == "Holding" and not a["Parent_External_Id"]]

    def last_contact(self, as_of):
        """Last activity by a person per top-level holding. Ignores automated and future items."""
        last = {h: None for h in self.top_holdings()}
        for r in self.rows.values():
            h = r["holding"]
            if h in last and r["date"] <= as_of and self.users[r["owner"]]["Team"] != AUTOMATED_TEAM:
                last[h] = max(last[h] or "", r["date"])
        return last

    def quiet_groups(self, as_of, days):
        limit = (date.fromisoformat(as_of) - timedelta(days=days)).isoformat()
        return {h: d for h, d in self.last_contact(as_of).items() if d is None or d <= limit}
