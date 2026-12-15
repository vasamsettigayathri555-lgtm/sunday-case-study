/**
 * Keeps Group_Activity__c in step with Tasks and Events.
 * sync() can be repeated safely: it upserts on activity Id + holding Id,
 * then removes rows that no longer apply (venue moved, event made private, activity deleted).
 * Called by the backfill today. Task and Event triggers would call the same method.
 */
public without sharing class GroupActivityService {
    public static void sync(Set<Id> activityIds) {
        if (activityIds == null || activityIds.isEmpty()) {
            return;
        }

        List<Task> tasks = [
            SELECT Id, AccountId, Subject, TaskSubtype, ActivityDate, CreatedDate,
                OwnerId, Owner.Name, Who.Name, Activity_Owner_Name__c, Activity_Owner_Team__c
            FROM Task
            WHERE Id IN :activityIds AND AccountId != NULL
            WITH SYSTEM_MODE
        ];
        // Private events are never copied, because reports read the copy directly.
        List<Event> events = [
            SELECT Id, AccountId, Subject, ActivityDate, StartDateTime, CreatedDate,
                OwnerId, Owner.Name, Who.Name, Activity_Owner_Name__c, Activity_Owner_Team__c
            FROM Event
            WHERE Id IN :activityIds AND AccountId != NULL AND IsPrivate = FALSE
            WITH SYSTEM_MODE
        ];

        Set<Id> accountIds = new Set<Id>();
        Set<Id> ownerIds = new Set<Id>();
        for (Task t : tasks) {
            accountIds.add(t.AccountId);
            ownerIds.add(t.OwnerId);
        }
        for (Event e : events) {
            accountIds.add(e.AccountId);
            ownerIds.add(e.OwnerId);
        }
        Map<Id, List<Id>> holdings = GroupHierarchy.holdingsFor(accountIds);
        Map<Id, User> owners = new Map<Id, User>(
            [SELECT Id, Department FROM User WHERE Id IN :ownerIds WITH SYSTEM_MODE]
        );

        Map<String, Group_Activity__c> rows = new Map<String, Group_Activity__c>();
        for (Task t : tasks) {
            for (Id holdingId : holdings.get(t.AccountId)) {
                Group_Activity__c row = baseRow(t, holdingId, owners);
                row.Source__c = 'Task';
                row.Type__c = t.TaskSubtype == 'Email' || t.TaskSubtype == 'Call' ? t.TaskSubtype : 'Task';
                rows.put(row.Projection_Key__c, row);
            }
        }
        for (Event e : events) {
            for (Id holdingId : holdings.get(e.AccountId)) {
                Group_Activity__c row = baseRow(e, holdingId, owners);
                row.Source__c = 'Event';
                row.Type__c = 'Meeting';
                row.Activity_Time__c = e.StartDateTime;
                rows.put(row.Projection_Key__c, row);
            }
        }

        Database.upsert(rows.values(), Group_Activity__c.Projection_Key__c, true, AccessLevel.SYSTEM_MODE);
        removeStaleRows(activityIds, rows.keySet());
    }

    private static Group_Activity__c baseRow(SObject activity, Id holdingId, Map<Id, User> owners) {
        Id ownerId = (Id) activity.get('OwnerId');
        String demoName = (String) activity.get('Activity_Owner_Name__c');
        String demoTeam = (String) activity.get('Activity_Owner_Team__c');
        SObject owner = activity.getSObject('Owner');
        SObject who = activity.getSObject('Who');
        Date activityDate = (Date) activity.get('ActivityDate');

        return new Group_Activity__c(
            Projection_Key__c = activity.Id + '-' + holdingId,
            Activity_Id__c = activity.Id,
            Logged_Account__c = (Id) activity.get('AccountId'),
            Holding__c = holdingId,
            Activity_Date__c = activityDate != null
                ? activityDate
                : ((Datetime) activity.get('CreatedDate')).date(),
            Subject__c = (String) activity.get('Subject'),
            Owner_Id__c = ownerId,
            // The demo org has too few licenses for 40 owners, so the loader stores name and team
            // on the activity. Without those values the real User record is used.
            Owner_Name__c = String.isNotBlank(demoName)
                ? demoName
                : (owner == null ? null : (String) owner.get('Name')),
            Owner_Team__c = String.isNotBlank(demoTeam)
                ? demoTeam
                : (owners.containsKey(ownerId) ? owners.get(ownerId).Department : null),
            Contact_Name__c = who == null ? null : (String) who.get('Name')
        );
    }

    private static void removeStaleRows(Set<Id> activityIds, Set<String> validKeys) {
        Set<String> idsAsText = new Set<String>();
        for (Id activityId : activityIds) {
            idsAsText.add(activityId);
        }
        List<Group_Activity__c> stale = new List<Group_Activity__c>();
        for (Group_Activity__c row : [
            SELECT Id, Projection_Key__c
            FROM Group_Activity__c
            WHERE Activity_Id__c IN :idsAsText
            WITH SYSTEM_MODE
        ]) {
            if (!validKeys.contains(row.Projection_Key__c)) {
                stale.add(row);
            }
        }
        Database.delete(stale, true, AccessLevel.SYSTEM_MODE);
    }
}
