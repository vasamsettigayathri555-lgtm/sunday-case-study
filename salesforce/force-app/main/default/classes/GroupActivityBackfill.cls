/**
 * Backfill, and manual rebuild after a venue changes group.
 * Everything:  Database.executeBatch(new GroupActivityBackfill(null, 6), 200);
 * One group:   Database.executeBatch(new GroupActivityBackfill(holdingId, 6), 200);
 * Runs Tasks first, then starts itself again for Events.
 */
public without sharing class GroupActivityBackfill implements Database.Batchable<SObject> {
    private final Id holdingId;
    private final Integer months;
    private final Boolean isEventPass;

    public GroupActivityBackfill(Id holdingId, Integer months) {
        this(holdingId, months, false);
    }

    private GroupActivityBackfill(Id holdingId, Integer months, Boolean isEventPass) {
        this.holdingId = holdingId;
        this.months = months;
        this.isEventPass = isEventPass;
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        Date cutoff = Date.today().addMonths(-months);
        // Sorted by account, so rows that share a parent are written together (fewer lock conflicts).
        String soql = 'SELECT Id FROM ' + (isEventPass ? 'Event' : 'Task')
            + ' WHERE AccountId != NULL AND (ActivityDate >= :cutoff OR ActivityDate = NULL)';
        Set<Id> accountIds = new Set<Id>();
        if (holdingId != null) {
            accountIds = GroupHierarchy.withDescendants(holdingId);
            soql += ' AND AccountId IN :accountIds';
        }
        return Database.getQueryLocator(soql + ' ORDER BY AccountId');
    }

    public void execute(Database.BatchableContext context, List<SObject> scope) {
        GroupActivityService.sync(new Map<Id, SObject>(scope).keySet());
    }

    public void finish(Database.BatchableContext context) {
        // A test can run only one batch, so the second pass is skipped there.
        if (!isEventPass && !Test.isRunningTest()) {
            Database.executeBatch(new GroupActivityBackfill(holdingId, months, true), 200);
        }
    }
}
