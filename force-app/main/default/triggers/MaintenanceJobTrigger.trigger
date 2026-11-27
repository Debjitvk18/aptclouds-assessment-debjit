trigger MaintenanceJobTrigger on vm_Maintenance_Job__c (before insert, before update, before delete, after update) {
    MaintenanceJobTriggerHandler.run(Trigger.operationType, Trigger.new, Trigger.oldMap);
}