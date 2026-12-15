/** Read side of the group timeline. Everything the user sees is queried in user mode. */
public with sharing class GroupActivityController {
    private static final Integer MAX_ROWS = 500;

    public class Person {
        @AuraEnabled public String name;
        @AuraEnabled public String team;
    }

    public class Row {
        @AuraEnabled public String key;
        @AuraEnabled public String recordId;
        @AuraEnabled public Date activityDate;
        @AuraEnabled public String subject;
        @AuraEnabled public String type;
        @AuraEnabled public String accountId;
        @AuraEnabled public String accountName;
        @AuraEnabled public String contactName;
        @AuraEnabled public Boolean isUpcoming;
        @AuraEnabled public Integer copies;
        @AuraEnabled public List<Person> people;
    }

    public class Timeline {
        @AuraEnabled public String holdingId;
        @AuraEnabled public String holdingName;
        @AuraEnabled public Boolean isTruncated;
        @AuraEnabled public List<Row> rows;
    }

    /**
     * On a holding: that holding and everything below it.
     * On a venue: the whole group the venue belongs to.
     * days = 0 means no date limit.
     */
    @AuraEnabled(cacheable=true)
    public static Timeline getTimeline(Id accountId, Integer days) {
        Timeline result = new Timeline();
        result.rows = new List<Row>();
        result.isTruncated = false;

        List<Id> holdings = GroupHierarchy.holdingsFor(new Set<Id>{ accountId }).get(accountId);
        if (holdings.isEmpty()) {
            return result;
        }
        Id holdingId = holdings[0] == accountId ? accountId : holdings[holdings.size() - 1];
        result.holdingId = holdingId;
        for (Account a : [SELECT Name FROM Account WHERE Id = :holdingId WITH USER_MODE]) {
            result.holdingName = a.Name;
        }

        Date since = days == null || days <= 0 ? Date.newInstance(1900, 1, 1) : Date.today().addDays(-days);
        Integer queryLimit = MAX_ROWS + 1;
        List<Group_Activity__c> found = [
            SELECT Id, Activity_Id__c, Activity_Date__c, Activity_Time__c, Subject__c, Type__c, Source__c,
                Owner_Name__c, Owner_Team__c, Contact_Name__c, Logged_Account__c, Logged_Account__r.Name
            FROM Group_Activity__c
            WHERE Holding__c = :holdingId AND Activity_Date__c >= :since
            WITH USER_MODE
            ORDER BY Activity_Date__c DESC, Activity_Time__c DESC NULLS LAST, Id DESC
            LIMIT :queryLimit
        ];
        if (found.size() > MAX_ROWS) {
            result.isTruncated = true;
            found.remove(MAX_ROWS);
        }

        Set<Id> readable = readableSources(found);
        Map<String, Row> grouped = new Map<String, Row>();
        for (Group_Activity__c item : found) {
            if (!readable.contains((Id) item.Activity_Id__c)) {
                continue;
            }
            String key = groupingKey(item);
            Row row = grouped.get(key);
            if (row == null) {
                row = newRow(item);
                grouped.put(key, row);
                result.rows.add(row);
            }
            row.copies++;
            addPerson(row, item);
        }
        return result;
    }

    /** The copy inherits account sharing, but only the source knows who may read the Task or Event. */
    private static Set<Id> readableSources(List<Group_Activity__c> items) {
        Set<Id> taskIds = new Set<Id>();
        Set<Id> eventIds = new Set<Id>();
        for (Group_Activity__c item : items) {
            if (item.Source__c == 'Event') {
                eventIds.add((Id) item.Activity_Id__c);
            } else {
                taskIds.add((Id) item.Activity_Id__c);
            }
        }
        Set<Id> readable = new Set<Id>();
        readable.addAll(new Map<Id, Task>([SELECT Id FROM Task WHERE Id IN :taskIds WITH USER_MODE]).keySet());
        readable.addAll(new Map<Id, Event>([SELECT Id FROM Event WHERE Id IN :eventIds WITH USER_MODE]).keySet());
        return readable;
    }

    /** Copies of one meeting share an account, subject and start time. Everything else stands alone. */
    private static String groupingKey(Group_Activity__c item) {
        if (item.Source__c != 'Event' || item.Activity_Time__c == null) {
            return item.Activity_Id__c;
        }
        String subject = item.Subject__c == null ? '' : item.Subject__c.toLowerCase().trim();
        subject = subject.replaceAll('^((re|fw|fwd|invitation|updated invitation):\\s*)+', '');
        subject = subject.replaceAll('\\s+', ' ');
        return item.Logged_Account__c + '|' + subject + '|' + item.Activity_Time__c.getTime();
    }

    private static Row newRow(Group_Activity__c item) {
        Row row = new Row();
        row.key = item.Id;
        row.recordId = item.Activity_Id__c;
        row.activityDate = item.Activity_Date__c;
        row.subject = item.Subject__c;
        row.type = item.Type__c;
        row.accountId = item.Logged_Account__c;
        row.accountName = item.Logged_Account__r.Name;
        row.contactName = item.Contact_Name__c;
        row.isUpcoming = item.Activity_Date__c > Date.today();
        row.copies = 0;
        row.people = new List<Person>();
        return row;
    }

    private static void addPerson(Row row, Group_Activity__c item) {
        for (Person existing : row.people) {
            if (existing.name == item.Owner_Name__c && existing.team == item.Owner_Team__c) {
                return;
            }
        }
        Person person = new Person();
        person.name = item.Owner_Name__c;
        person.team = item.Owner_Team__c;
        row.people.add(person);
    }
}
