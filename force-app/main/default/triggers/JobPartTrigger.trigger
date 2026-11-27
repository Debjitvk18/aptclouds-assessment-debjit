trigger JobPartTrigger on vm_Job_Part__c (before insert, before update, before delete,
                                          after insert, after update, after delete) {
    JobPartTriggerHandler.run(Trigger.operationType, Trigger.new, Trigger.oldMap);
}