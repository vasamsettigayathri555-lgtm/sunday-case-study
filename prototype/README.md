# Group activity timeline: prototype

A small working version of the design in the case study, outside Salesforce. It uses the anonymized dataset supplied with the brief.

## Try it

Open `group_timeline.html` in any browser. Nothing to install.

1. It opens on Cinder Hospitality Group: 52 rows from 62 activities, with meeting copies shown once.
2. Click "What this page shows today": only 17 rows are left, those logged on the holding itself.
3. Set Team to Account Management: two meetings, both logged on venues.
4. Set Team back to All teams and Period to Last 30 days: the list shortens. Periods count back from 11 November 2026, the last day a record was created. Set it back to All dates.
5. Choose Bramble Restaurant Group (ACC-0285): 39 rows on the group timeline, none on the holding today.
6. Choose a venue and click "Open group timeline" to reach its group.
7. Click "Quiet groups" to see the last contact for every group.

## Run the tests

Needs Python 3.9 or later, no other packages.

    python -m unittest -v
    python build_page.py      (rebuilds the page from the CSV files)

## Files

- `projection.py`: hierarchy walk, one row per activity per holding, rebuild after a move, meeting grouping, quiet groups
- `test_projection.py`: 13 tests
- `build_page.py`, `page_template.html`: create the page
- `data/`: the CSV files from the brief

## What it does not cover

It is not Salesforce code. The Salesforce version of the same slice is in `../salesforce`, written but not yet deployed. Triggers, sharing, field-level security and standard reports still have to be built and tested in an org. The access test uses a simple list of readable accounts in place of Salesforce sharing.
