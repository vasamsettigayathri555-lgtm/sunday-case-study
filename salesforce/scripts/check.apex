// Compare these counts with the "Expected" table printed by load_data.py.
for (AggregateResult r : [
    SELECT Holding__r.External_Id__c ext, COUNT(Id) total
    FROM Group_Activity__c
    GROUP BY Holding__r.External_Id__c
    ORDER BY Holding__r.External_Id__c
]) {
    System.debug(LoggingLevel.ERROR, 'ROWS ' + r.get('ext') + ' = ' + r.get('total'));
}
