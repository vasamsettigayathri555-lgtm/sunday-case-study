/**
 * Walks the standard Parent Account hierarchy.
 * Runs without sharing on purpose: rows must be built for every holding,
 * whoever triggered the job. It only ever returns Ids.
 */
public without sharing class GroupHierarchy {
    private static final Integer MAX_LEVELS = 10;

    /** For each account: every Holding at or above it, nearest first, top-level last. */
    public static Map<Id, List<Id>> holdingsFor(Set<Id> accountIds) {
        Map<Id, Account> known = new Map<Id, Account>();
        Set<Id> toLoad = new Set<Id>(accountIds);
        toLoad.remove(null);

        // One query per level, not one per account.
        for (Integer level = 0; level < MAX_LEVELS && !toLoad.isEmpty(); level++) {
            Set<Id> next = new Set<Id>();
            for (Account a : [
                SELECT Id, ParentId, RecordType.DeveloperName
                FROM Account
                WHERE Id IN :toLoad
                WITH SYSTEM_MODE
            ]) {
                known.put(a.Id, a);
                if (a.ParentId != null && !known.containsKey(a.ParentId)) {
                    next.add(a.ParentId);
                }
            }
            next.removeAll(known.keySet());
            toLoad = next;
        }

        Map<Id, List<Id>> result = new Map<Id, List<Id>>();
        for (Id accountId : accountIds) {
            List<Id> holdings = new List<Id>();
            Set<Id> visited = new Set<Id>();
            Account current = known.get(accountId);
            while (current != null && visited.add(current.Id)) {
                if (current.RecordType.DeveloperName == 'Holding') {
                    holdings.add(current.Id);
                }
                current = current.ParentId == null ? null : known.get(current.ParentId);
            }
            result.put(accountId, holdings);
        }
        return result;
    }

    /** The account itself plus everything below it. */
    public static Set<Id> withDescendants(Id rootId) {
        Set<Id> found = new Set<Id>{ rootId };
        Set<Id> parents = new Set<Id>{ rootId };
        for (Integer level = 0; level < MAX_LEVELS && !parents.isEmpty(); level++) {
            Set<Id> children = new Set<Id>();
            for (Account a : [SELECT Id FROM Account WHERE ParentId IN :parents WITH SYSTEM_MODE]) {
                if (found.add(a.Id)) {
                    children.add(a.Id);
                }
            }
            parents = children;
        }
        return found;
    }
}
