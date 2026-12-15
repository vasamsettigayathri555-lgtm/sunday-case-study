@IsTest
private class GroupActivityTest {
    @TestSetup
    static void setup() {
        grantTimelineAccess();

        Account top = account('Top Group', 'Holding', null);
        Account other = account('Other Group', 'Holding', null);
        insert new List<Account>{ top, other };
        Account sub = account('Sub Brand', 'Holding', top.Id);
        insert sub;
        insert new List<Account>{
            account('Venue A', 'Restaurant', top.Id),
            account('Venue Under Sub', 'Restaurant', sub.Id),
            account('No Group', 'Restaurant', null)
        };
    }

    @IsTest
    static void venueTaskWithoutContactReachesHolding() {
        Task t = task('Check-in', byName('Venue A'));
        insert t;
        sync(new List<SObject>{ t });

        GroupActivityController.Timeline result = timeline('Top Group');
        Assert.areEqual(1, result.rows.size());
        Assert.areEqual('Venue A', result.rows[0].accountName);
        Assert.isNull(result.rows[0].contactName);
    }

    @IsTest
    static void subHoldingActivityShowsOnBothHoldings() {
        Task t = task('Brand review', byName('Venue Under Sub'));
        insert t;
        sync(new List<SObject>{ t });

        Assert.areEqual(2, [SELECT COUNT() FROM Group_Activity__c]);
        Assert.areEqual(1, timeline('Top Group').rows.size());
        Assert.areEqual(1, timeline('Sub Brand').rows.size());
    }

    @IsTest
    static void venuePageShowsTheWholeGroup() {
        Task onHolding = task('Pricing with COO', byName('Top Group'));
        insert onHolding;
        sync(new List<SObject>{ onHolding });

        GroupActivityController.Timeline result = timeline('Venue Under Sub');
        Assert.areEqual('Top Group', result.holdingName);
        Assert.areEqual('Pricing with COO', result.rows[0].subject);
    }

    @IsTest
    static void accountWithoutHoldingReturnsEmptyTimeline() {
        Task t = task('Standalone', byName('No Group'));
        insert t;
        sync(new List<SObject>{ t });

        Assert.areEqual(0, [SELECT COUNT() FROM Group_Activity__c]);
        Assert.isNull(timeline('No Group').holdingId);
    }

    @IsTest
    static void syncTwiceKeepsTheSameRows() {
        Task t = task('Check-in', byName('Venue Under Sub'));
        insert t;
        sync(new List<SObject>{ t });
        Set<Id> firstRun = new Map<Id, Group_Activity__c>([SELECT Id FROM Group_Activity__c]).keySet();
        sync(new List<SObject>{ t });
        Set<Id> secondRun = new Map<Id, Group_Activity__c>([SELECT Id FROM Group_Activity__c]).keySet();
        Assert.areEqual(firstRun, secondRun);
    }

    @IsTest
    static void venueMoveRebuildsUnderNewGroup() {
        Task t = task('Check-in', byName('Venue A'));
        insert t;
        sync(new List<SObject>{ t });

        update new Account(Id = byName('Venue A'), ParentId = byName('Other Group'));
        sync(new List<SObject>{ t });

        Assert.areEqual(0, timeline('Top Group').rows.size());
        Assert.areEqual(1, timeline('Other Group').rows.size());
    }

    @IsTest
    static void meetingCopiesBecomeOneRow() {
        Datetime start = Datetime.now().addDays(-2);
        List<Event> copies = new List<Event>{
            meeting('Demo recap', byName('Venue A'), start, 'Ana'),
            meeting('demo recap ', byName('Venue A'), start, 'Ben'),
            meeting('Demo recap', byName('Venue A'), start, 'Ben'),
            meeting('Demo recap', byName('Venue A'), start.addHours(3), 'Ana')
        };
        insert copies;
        sync(copies);

        List<GroupActivityController.Row> rows = timeline('Top Group').rows;
        Assert.areEqual(2, rows.size(), 'A different start time is a different meeting');
        // Newest first, so the three copies are the second row.
        Assert.areEqual(3, rows[1].copies);
        Assert.areEqual(2, rows[1].people.size());
    }

    @IsTest
    static void privateEventIsNeverCopied() {
        Event e = meeting('Confidential', byName('Venue A'), Datetime.now().addDays(-1), 'Ana');
        insert e;
        sync(new List<SObject>{ e });
        Assert.areEqual(1, [SELECT COUNT() FROM Group_Activity__c]);

        update new Event(Id = e.Id, IsPrivate = true);
        sync(new List<SObject>{ e });
        Assert.areEqual(0, [SELECT COUNT() FROM Group_Activity__c]);
    }

    @IsTest
    static void deletedTaskIsHiddenBeforeTheNextSync() {
        Task t = task('Check-in', byName('Venue A'));
        insert t;
        sync(new List<SObject>{ t });
        delete t;

        Assert.areEqual(1, [SELECT COUNT() FROM Group_Activity__c], 'The copy still exists');
        Assert.areEqual(0, timeline('Top Group').rows.size(), 'The source check hides it');
        sync(new List<SObject>{ t });
        Assert.areEqual(0, [SELECT COUNT() FROM Group_Activity__c]);
    }

    @IsTest
    static void backfillHandlesTwoHundredTasks() {
        Id venueId = byName('Venue A');
        Id holdingId = byName('Top Group');
        List<Task> tasks = new List<Task>();
        for (Integer i = 0; i < 200; i++) {
            tasks.add(task('Email ' + i, venueId));
        }
        insert tasks;

        Test.startTest();
        Database.executeBatch(new GroupActivityBackfill(holdingId, 6), 200);
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM Group_Activity__c]);
        Assert.areEqual(200, timeline('Top Group').rows.size());
    }

    // ---------- helpers ----------

    private static void sync(List<SObject> activities) {
        Set<Id> ids = new Set<Id>();
        for (SObject activity : activities) {
            ids.add(activity.Id);
        }
        GroupActivityService.sync(ids);
    }

    private static GroupActivityController.Timeline timeline(String accountName) {
        return GroupActivityController.getTimeline(byName(accountName), 90);
    }

    private static Id byName(String name) {
        return [SELECT Id FROM Account WHERE Name = :name LIMIT 1].Id;
    }

    private static Account account(String name, String recordType, Id parentId) {
        return new Account(
            Name = name,
            ParentId = parentId,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get(recordType)
                .getRecordTypeId()
        );
    }

    private static Task task(String subject, Id accountId) {
        return new Task(
            Subject = subject,
            WhatId = accountId,
            ActivityDate = Date.today().addDays(-1),
            Status = 'Completed'
        );
    }

    private static Event meeting(String subject, Id accountId, Datetime start, String owner) {
        return new Event(
            Subject = subject,
            WhatId = accountId,
            StartDateTime = start,
            DurationInMinutes = 30,
            Activity_Owner_Name__c = owner,
            Activity_Owner_Team__c = 'Account Management'
        );
    }

    // The controller reads in user mode, so the running user needs the permission set.
    private static void grantTimelineAccess() {
        User me = new User(Id = UserInfo.getUserId());
        System.runAs(me) {
            PermissionSet access = [SELECT Id FROM PermissionSet WHERE Name = 'Group_Activity_User'];
            Integer assigned = [
                SELECT COUNT()
                FROM PermissionSetAssignment
                WHERE PermissionSetId = :access.Id AND AssigneeId = :me.Id
            ];
            if (assigned == 0) {
                insert new PermissionSetAssignment(PermissionSetId = access.Id, AssigneeId = me.Id);
            }
        }
    }
}
