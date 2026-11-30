public with sharing class VehicleTriggerHandler {

    
    public static Boolean bypassVinDecode = false;

    public static void run(System.TriggerOperation op,
                           List<vm_Vehicle__c> newList,
                           Map<Id, vm_Vehicle__c> oldMap) {
        if (bypassVinDecode) {
            return;
        }
        switch on op {
            when BEFORE_INSERT, BEFORE_UPDATE {
                markPendingWhenVinChanges(newList, oldMap);
            }
            when AFTER_INSERT, AFTER_UPDATE {
                enqueueVinDecode(newList, oldMap);
            }
        }
    }

    private static Boolean vinChanged(vm_Vehicle__c v, Map<Id, vm_Vehicle__c> oldMap) {
        if (String.isBlank(v.vm_VIN__c)) {
            return false;
        }
        return oldMap == null || v.vm_VIN__c != oldMap.get(v.Id).vm_VIN__c;
    }

    private static void markPendingWhenVinChanges(List<vm_Vehicle__c> vehicles,
                                                  Map<Id, vm_Vehicle__c> oldMap) {
        for (vm_Vehicle__c v : vehicles) {
            if (vinChanged(v, oldMap)) {
                v.vm_VIN_Status__c = 'Pending';
            }
        }
    }

    private static void enqueueVinDecode(List<vm_Vehicle__c> vehicles,
                                         Map<Id, vm_Vehicle__c> oldMap) {
        List<Id> ids = new List<Id>();
        for (vm_Vehicle__c v : vehicles) {
            if (vinChanged(v, oldMap)) {
                ids.add(v.Id);
            }
        }
        if (ids.isEmpty()) {
            return;
        }
        if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
            ErrorLogger.log('VehicleTriggerHandler',
                'Queueable limit reached; VIN decode skipped for ' + ids.size() + ' vehicle(s).',
                null, 'Trigger');
            return;
        }
        System.enqueueJob(new VinDecodeQueueable(ids));
    }
}