trigger VehicleTrigger on vm_Vehicle__c (before insert, before update, after insert, after update) {
    VehicleTriggerHandler.run(Trigger.operationType, Trigger.new, Trigger.oldMap);
}