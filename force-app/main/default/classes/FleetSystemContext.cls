public without sharing class FleetSystemContext {

    public List<vm_Maintenance_Job__c> jobsInBays(Set<Id> bayIds, DateTime windowStart,
                                                  DateTime windowEnd, Set<Id> excludeIds) {
        return [
            SELECT Id, Name, vm_Service_Bay__c, vm_Scheduled_Start__c, vm_Scheduled_End__c
            FROM vm_Maintenance_Job__c
            WHERE vm_Service_Bay__c IN :bayIds
              AND vm_Status__c != :MaintenanceJobTriggerHandler.STATUS_CANCELLED
              AND vm_Scheduled_Start__c < :windowEnd
              AND vm_Scheduled_End__c > :windowStart
              AND Id NOT IN :excludeIds
            WITH SYSTEM_MODE
            ORDER BY vm_Scheduled_Start__c
        ];
    }

    public Map<Id, vm_Maintenance_Job__c> jobStatuses(Set<Id> jobIds) {
        return new Map<Id, vm_Maintenance_Job__c>([
            SELECT Id, vm_Status__c
            FROM vm_Maintenance_Job__c
            WHERE Id IN :jobIds
            WITH SYSTEM_MODE
        ]);
    }

    // FOR UPDATE locks these rows until the transaction ends
    public List<vm_Part__c> lockParts(Set<Id> partIds) {
        return [
            SELECT Id, Name, vm_Stock_On_Hand__c, vm_Reserved__c, vm_Unit_Cost__c
            FROM vm_Part__c
            WHERE Id IN :partIds
            FOR UPDATE
        ];
    }

    public void updateRecords(List<SObject> records) {
        if (records != null && !records.isEmpty()) {
            update records;
        }
    }
}