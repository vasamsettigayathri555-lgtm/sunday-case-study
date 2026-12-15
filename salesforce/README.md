# Group activity timeline

Shows every task and event across a holding and its venues on one Account page component.

**Status:** not yet deployed to an org. The Apex has been checked for syntax only; it has not been compiled or run. The Lightning component's 6 Jest tests pass. Update this line after you deploy.

## What is in this slice

| Part | File |
|---|---|
| Copy of each activity, one row per holding | `Group_Activity__c` |
| Finds the holdings above an account | `GroupHierarchy` |
| Creates, updates and removes the rows | `GroupActivityService` |
| Backfill, and rebuild of one group | `GroupActivityBackfill` |
| Reads the timeline as the current user | `GroupActivityController` |
| Page component with period, team and type filters | `groupActivityTimeline` |
| Apex tests | `GroupActivityTest` |

Not included: Task and Event triggers, automatic rebuild when Parent Account changes, the quiet-groups report. Until the triggers exist, new activities appear after the backfill is run again.

## Set it up

You need a Developer Edition org, the [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli) and Python 3.9+. Run everything from this folder.

1. Log in and deploy.

   ```
   sf org login web --alias sunday-case
   sf config set target-org sunday-case
   sf project deploy start --source-dir force-app
   sf org assign permset --name Group_Activity_User --name Group_Activity_Data_Loader
   ```

2. Run the Apex tests.

   ```
   sf apex run test --class-names GroupActivityTest --result-format human --code-coverage --wait 10
   ```

3. Load three groups. The case files are in `../prototype/data`.

   ```
   python scripts/load_data.py --data ../prototype/data --prepare-only
   python scripts/load_data.py --data ../prototype/data --org sunday-case
   ```

   If the load reports `DUPLICATES_DETECTED`, turn off the standard duplicate rules in Setup and run it again. Accounts and contacts are matched on their external ID, so repeating those steps is safe.

4. Run the backfill. When both batch jobs show Completed in Setup > Apex Jobs, check the counts.

   ```
   sf apex run --file scripts/backfill.apex
   sf apex run --file scripts/check.apex
   ```

5. Open a holding, choose Setup > Edit Page, drag **Group Activity Timeline** onto the page, save and activate it as the org default.

## Try it

Set Period to **All time** for these counts.

| Open | Expected |
|---|---|
| Cinder Hospitality Group (ACC-0262) | 62 records shown as 52 rows, because 12 event records are 2 meetings |
| Bramble Restaurant Group (ACC-0285) | 39 rows, none of them logged on the holding |
| Ironleaf Restaurants LLC (ACC-0203) | 53 records shown as 50 rows |
| Mesa Restaurant Group (ACC-0220), Ironleaf's sub-holding | 3 rows |
| Any Cinder venue | The same 52 rows as the holding |

Then move a Cinder venue to Bramble by changing its Parent Account, and run the backfill again. Its rows move to Bramble.

## Choices to know about

- **Owners:** the org has too few licenses for 40 users. The loader stores each owner's name and team on the activity, and you own the records.
- **Original created dates are not loaded.** The timeline uses the activity date.
- **Access:** rows inherit sharing from the account the activity was logged on. The controller then checks that the user can read the original task or event. The tests do not cover a user with restricted account access, because that depends on the org's sharing settings.
- **Keep the repository private.** It contains the case data.
