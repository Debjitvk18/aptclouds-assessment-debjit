public with sharing class ServiceDueBatch implements Database.Batchable<SObject>, Database.Stateful {

    private static final String SOURCE = 'ServiceDueBatch';
    private static final Set<String> OPEN_STATUSES = new Set<String>{ 'Draft', 'Scheduled', 'In Progress' };

  
    @TestVisible private Integer vehiclesChecked   = 0;
    @TestVisible private Integer jobsCreated       = 0;
    @TestVisible private Integer skippedOpenJob    = 0;
    @TestVisible private Integer skippedNoInterval = 0;
    @TestVisible private Integer partsFlagged      = 0;
    @TestVisible private Integer errors            = 0;

    
    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Name, vm_Vehicle_Type__c, vm_Odometer__c,
                   vm_Last_Service_Km__c, vm_Last_Service_Date__c, vm_Service_Due__c
            FROM vm_Vehicle__c
            WITH USER_MODE
        ]);
    }


    public void execute(Database.BatchableContext bc, List<vm_Vehicle__c> scope) {
        Map<String, vm_Fleet_Setting__mdt> intervals = loadIntervals();

       
        Set<Id> vehicleIds = new Map<Id, vm_Vehicle__c>(scope).keySet();
        Set<Id> withOpenJob = new Set<Id>();
        for (vm_Maintenance_Job__c j : [
                SELECT vm_Vehicle__c
                FROM vm_Maintenance_Job__c
                WHERE vm_Vehicle__c IN :vehicleIds
                  AND vm_Status__c IN :OPEN_STATUSES
                WITH USER_MODE]) {
            withOpenJob.add(j.vm_Vehicle__c);
        }

        List<vm_Maintenance_Job__c> drafts = new List<vm_Maintenance_Job__c>();
        List<vm_Vehicle__c> vehicleUpdates = new List<vm_Vehicle__c>();

        for (vm_Vehicle__c v : scope) {
            vehiclesChecked++;
            vm_Fleet_Setting__mdt setting = intervals.get(v.vm_Vehicle_Type__c);
            if (setting == null) {
                skippedNoInterval++;
                continue;
            }

            Boolean due = isDue(v, setting);
            if (v.vm_Service_Due__c != due) {
                vehicleUpdates.add(new vm_Vehicle__c(Id = v.Id, vm_Service_Due__c = due));
            }
            if (!due) {
                continue;
            }
            if (withOpenJob.contains(v.Id)) {
                skippedOpenJob++;
                continue;
            }
            drafts.add(new vm_Maintenance_Job__c(
                vm_Vehicle__c = v.Id,
                vm_Status__c  = 'Draft'
            ));
        }

        List<vm_Error_Log__c> logs = new List<vm_Error_Log__c>();

        if (!drafts.isEmpty()) {
            List<Database.SaveResult> results = Database.insert(drafts, false);
            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    jobsCreated++;
                } else {
                    errors++;
                    logs.add(ErrorLogger.build(SOURCE,
                        'Draft job failed: ' + results[i].getErrors()[0].getMessage(),
                        null, drafts[i].vm_Vehicle__c, 'Batch'));
                }
            }
        }

        if (!vehicleUpdates.isEmpty()) {
            List<Database.SaveResult> results = Database.update(vehicleUpdates, false);
            for (Integer i = 0; i < results.size(); i++) {
                if (!results[i].isSuccess()) {
                    errors++;
                    logs.add(ErrorLogger.build(SOURCE,
                        'Service Due update failed: ' + results[i].getErrors()[0].getMessage(),
                        null, vehicleUpdates[i].Id, 'Batch'));
                }
            }
        }

        ErrorLogger.logAll(logs);
    }

    
    public void finish(Database.BatchableContext bc) {
        flagLowStockParts();
        String summary = buildSummary(bc);
        System.debug(LoggingLevel.INFO, summary);
        sendSummary(summary);
    }

   
    @TestVisible
    private static Boolean isDue(vm_Vehicle__c v, vm_Fleet_Setting__mdt s) {
        Boolean dueByKm = false;
        if (s.vm_Km_Interval__c != null && v.vm_Odometer__c != null) {
            Decimal lastKm = v.vm_Last_Service_Km__c == null ? 0 : v.vm_Last_Service_Km__c;
            dueByKm = (v.vm_Odometer__c - lastKm) >= s.vm_Km_Interval__c;
        }
        Boolean dueByDays = false;
        if (s.vm_Day_Interval__c != null) {
            dueByDays = v.vm_Last_Service_Date__c == null
                || v.vm_Last_Service_Date__c.daysBetween(Date.today()) >= s.vm_Day_Interval__c;
        }
        return dueByKm || dueByDays;
    }

    
    private static Map<String, vm_Fleet_Setting__mdt> loadIntervals() {
        Map<String, vm_Fleet_Setting__mdt> byType = new Map<String, vm_Fleet_Setting__mdt>();
        for (vm_Fleet_Setting__mdt s : vm_Fleet_Setting__mdt.getAll().values()) {
            if (String.isNotBlank(s.vm_Vehicle_Type__c)) {
                byType.put(s.vm_Vehicle_Type__c, s);
            }
        }
        return byType;
    }

    private void flagLowStockParts() {
        List<vm_Part__c> changes = new List<vm_Part__c>();
        for (vm_Part__c p : [
                SELECT Id, vm_Stock_On_Hand__c, vm_Reorder_Level__c, vm_Reorder_Flag__c
                FROM vm_Part__c
                WITH USER_MODE
                LIMIT 10000]) {
            Boolean low = p.vm_Stock_On_Hand__c != null
                && p.vm_Reorder_Level__c != null
                && p.vm_Stock_On_Hand__c <= p.vm_Reorder_Level__c;
            if (low) {
                partsFlagged++;
            }
            if (p.vm_Reorder_Flag__c != low) {
                changes.add(new vm_Part__c(Id = p.Id, vm_Reorder_Flag__c = low));
            }
        }
        if (changes.isEmpty()) {
            return;
        }
        List<vm_Error_Log__c> logs = new List<vm_Error_Log__c>();
        List<Database.SaveResult> results = Database.update(changes, false);
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                errors++;
                logs.add(ErrorLogger.build(SOURCE,
                    'Reorder flag update failed: ' + results[i].getErrors()[0].getMessage(),
                    null, changes[i].Id, 'Batch'));
            }
        }
        ErrorLogger.logAll(logs);
    }

    private String buildSummary(Database.BatchableContext bc) {
        AsyncApexJob job = [
            SELECT Status, JobItemsProcessed, TotalJobItems, NumberOfErrors
            FROM AsyncApexJob
            WHERE Id = :bc.getJobId()
        ];
        return 'Nightly fleet service check - ' + Date.today().format() + '\n'
            + 'Batch status: ' + job.Status + ' (' + job.JobItemsProcessed + '/' + job.TotalJobItems
            + ' chunks, ' + job.NumberOfErrors + ' failed chunks)\n'
            + 'Vehicles checked: ' + vehiclesChecked + '\n'
            + 'Draft jobs created: ' + jobsCreated + '\n'
            + 'Skipped (already has an open job): ' + skippedOpenJob + '\n'
            + 'Skipped (no interval for vehicle type): ' + skippedNoInterval + '\n'
            + 'Parts at or below reorder level: ' + partsFlagged + '\n'
            + 'Record errors (see Error Logs): ' + errors;
    }

    private void sendSummary(String summary) {
        try {
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setTargetObjectId(recipientId()); // internal user: does not count against email limits
            mail.setSaveAsActivity(false);
            mail.setSubject('Nightly fleet service check: ' + jobsCreated + ' draft job(s) created');
            mail.setPlainTextBody(summary);
            Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ mail });
        } catch (Exception e) {
           
            ErrorLogger.log(SOURCE, e, null, 'Batch');
        }
    }

  
    private static Id recipientId() {
        vm_Fleet_Setting__mdt d = vm_Fleet_Setting__mdt.getInstance('Default');
        if (d != null && String.isNotBlank(d.vm_Fleet_Manager_Username__c)) {
            List<User> users = [
                SELECT Id FROM User
                WHERE Username = :d.vm_Fleet_Manager_Username__c AND IsActive = true
                LIMIT 1
            ];
            if (!users.isEmpty()) {
                return users[0].Id;
            }
        }
        return UserInfo.getUserId();
    }
}