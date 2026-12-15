#!/usr/bin/env python3
"""Load part of the case-study data into a Developer Edition org with the sf CLI.

  python scripts/load_data.py --data data --prepare-only
  python scripts/load_data.py --data data --org sunday-case

Only a few groups are loaded by default: the full set plus the copies would nearly fill 5 MB.
"""
import argparse, csv, json, shutil, subprocess, sys
from collections import Counter
from pathlib import Path

DEFAULT_GROUPS = ["ACC-0262", "ACC-0285", "ACC-0203"]  # Cinder, Bramble, Ironleaf


def read(folder, name):
    with open(folder / f"{name}.csv", newline="", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))


def write(path, rows):
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]), lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    return path


def select(data, groups):
    """Keep the chosen top-level holdings and everything under them."""
    accounts = read(data, "accounts")
    parent = {a["External_Id"]: a["Parent_External_Id"] for a in accounts}
    holding = {a["External_Id"] for a in accounts if a["Record_Type"] == "Holding"}

    def path(acc):
        out = [acc]
        while parent.get(out[-1]):
            out.append(parent[out[-1]])
        return out

    missing = [g for g in groups if g not in parent]
    if missing:
        sys.exit(f"Not in accounts.csv: {', '.join(missing)}")
    keep = {a for a in parent if path(a)[-1] in groups}
    contacts = [c for c in read(data, "contacts") if c["Account_External_Id"] in keep]
    tasks = [t for t in read(data, "tasks") if t["Account_External_Id"] in keep]
    events = [e for e in read(data, "events") if e["Account_External_Id"] in keep]
    expected = Counter(h for x in tasks + events for h in path(x["Account_External_Id"]) if h in holding)
    depth = {a: len(path(a)) for a in keep}
    return [a for a in accounts if a["External_Id"] in keep], contacts, tasks, events, expected, depth


class Org:
    def __init__(self, alias):
        self.alias = alias
        self.sf = shutil.which("sf") or sys.exit("The sf CLI is not installed or not on PATH.")

    def run(self, *args):
        p = subprocess.run([self.sf, *args, "--target-org", self.alias, "--json"], capture_output=True, text=True)
        try:
            out = json.loads(p.stdout)
        except json.JSONDecodeError:
            sys.exit(f"sf {' '.join(args)}\n{p.stdout}\n{p.stderr}")
        if p.returncode or out.get("status"):
            sys.exit(f"sf {' '.join(args)}\n{json.dumps(out, indent=2)[:3000]}")
        return out["result"]

    def query(self, soql):
        return self.run("data", "query", "--query", soql)["records"]

    def ids(self, sobject):
        return {r["External_Id__c"]: r["Id"] for r in self.query(
            f"SELECT Id, External_Id__c FROM {sobject} WHERE External_Id__c != null")}

    def upsert(self, sobject, path):
        self.run("data", "upsert", "bulk", "--sobject", sobject, "--file", str(path),
                 "--external-id", "External_Id__c", "--line-ending", "LF", "--wait", "15")

    def insert(self, sobject, path):
        self.run("data", "import", "bulk", "--sobject", sobject, "--file", str(path),
                 "--line-ending", "LF", "--wait", "15")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", type=Path, required=True, help="folder with the case-study CSV files")
    ap.add_argument("--org", help="sf CLI alias of the Developer Edition org")
    ap.add_argument("--groups", nargs="+", default=DEFAULT_GROUPS, help="top-level holding IDs")
    ap.add_argument("--prepare-only", action="store_true", help="show what would load, then stop")
    a = ap.parse_args()

    accounts, contacts, tasks, events, expected, depth = select(a.data, a.groups)
    copies = sum(expected.values())
    records = len(accounts) + len(contacts) + len(tasks) + len(events) + copies
    print(f"{len(accounts)} accounts, {len(contacts)} contacts, {len(tasks)} tasks, {len(events)} events")
    print(f"Storage with {copies} group activity rows: about {records * 2} KB of 5120 KB")
    print("Expected group activity rows per holding after the backfill:")
    for h, n in sorted(expected.items()):
        print(f"  {h} = {n}")
    if a.prepare_only:
        return
    if not a.org:
        sys.exit("Add --org <alias> to load.")

    org = Org(a.org)
    for sobject in ("Task", "Event"):
        if org.query(f"SELECT Id FROM {sobject} WHERE Source_External_Id__c != null LIMIT 1"):
            sys.exit(f"{sobject} records from this data set are already in the org. Delete them before loading again.")

    out = Path("data/upload")
    out.mkdir(parents=True, exist_ok=True)
    rt = {r["DeveloperName"]: r["Id"] for r in org.query(
        "SELECT Id, DeveloperName FROM RecordType WHERE SobjectType = 'Account'")}

    # Parents first: one upload per level of the hierarchy.
    for level in sorted(set(depth.values())):
        rows = []
        for x in (x for x in accounts if depth[x["External_Id"]] == level):
            r = {"External_Id__c": x["External_Id"], "Name": x["Name"], "RecordTypeId": rt[x["Record_Type"]]}
            if level > 1:
                r["Parent.External_Id__c"] = x["Parent_External_Id"]
            rows.append(r)
        org.upsert("Account", write(out / f"accounts_{level}.csv", rows))
        print(f"Accounts, level {level}: {len(rows)}")

    org.upsert("Contact", write(out / "contacts.csv", [{
        "External_Id__c": c["External_Id"], "FirstName": c["First_Name"], "LastName": c["Last_Name"],
        "Title": c["Title"], "Email": c["Email"], "Account.External_Id__c": c["Account_External_Id"],
    } for c in contacts]))
    print(f"Contacts: {len(contacts)}")

    acc, con = org.ids("Account"), org.ids("Contact")
    users = {u["External_Id"]: u for u in read(a.data, "users")}

    def common(x):
        u = users[x["Owner_External_Id"]]
        return {"Source_External_Id__c": x["External_Id"], "Subject": x["Subject"],
                "WhatId": acc[x["Account_External_Id"]], "WhoId": con.get(x["Contact_External_Id"], ""),
                "Activity_Owner_Name__c": f"{u['First_Name']} {u['Last_Name']}", "Activity_Owner_Team__c": u["Team"]}

    status = {"Open": "Not Started"}  # "Open" is not a standard Task status
    org.insert("Task", write(out / "tasks.csv", [{
        **common(t), "TaskSubtype": t["Task_Subtype"], "ActivityDate": t["Activity_Date"],
        "Status": status.get(t["Status"], t["Status"]), "CallDurationInSeconds": t["Call_Duration_Seconds"],
    } for t in tasks]))
    print(f"Tasks: {len(tasks)}")
    if events:
        org.insert("Event", write(out / "events.csv", [{
            **common(e), "StartDateTime": e["Start_DateTime"], "DurationInMinutes": e["Duration_Minutes"],
        } for e in events]))
        print(f"Events: {len(events)}")
    print("Loaded. Next: sf apex run --file scripts/backfill.apex")


if __name__ == "__main__":
    main()
