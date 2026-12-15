"""Writes group_timeline.html from the CSV files. Run with: python build_page.py"""
import json
from pathlib import Path

from projection import GroupActivity

HERE = Path(__file__).parent
AS_OF = "2026-11-11"  # last day a record was created in the dataset

g = GroupActivity(HERE / "data")
g.sync()


def name(record):
    return f'{record["First_Name"]} {record["Last_Name"]}'.strip()


def slim(r):
    return {"date": r["date"], "type": r["type"], "subject": r["subject"].removeprefix("Email: "),
            "who": [[name(g.users[o]), g.users[o]["Team"]] for o in r["owners"]],
            "account": r["account"], "contact": name(g.contacts[r["contact"]]) if r["contact"] else ""}


holdings = [i for i, a in g.accounts.items() if a["Record_Type"] == "Holding"]
last = g.last_contact(AS_OF)
data = {
    "asOf": AS_OF,
    "accounts": {i: {"name": a["Name"], "holding": a["Record_Type"] == "Holding",
                     "parent": a["Parent_External_Id"]} for i, a in g.accounts.items()},
    "timelines": {h: [slim(r) for r in g.timeline(h)] for h in holdings},
    "pages": {i: [slim(r) for r in g.account_page(i)] for i in g.accounts},
    "last": last,
}
page = (HERE / "page_template.html").read_text(encoding="utf-8")
payload = json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c")
(HERE / "group_timeline.html").write_text(page.replace("/*DATA*/null", payload), encoding="utf-8")
print("group_timeline.html written")
