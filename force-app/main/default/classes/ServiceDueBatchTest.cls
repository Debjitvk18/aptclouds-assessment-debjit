@isTest
private class ServiceDueBatchTest {

    @isTest
    static void bulk200Vehicles_halfDueByKm_create100DraftJobs() {
        List<vm_Vehicle__c> vehicles = TestDataFactory.createVehicles(200, false);
        for (Integer i = 0; i < 200; i++) {
            if (Math.mod(i, 2) == 0) {
                vehicles[i].vm_Odometer__c = 60000; // 15,000 km since last service >= 10,000
            }
        }
        insert vehicles;

        Test.startTest();
        Database.executeBatch(new ServiceDueBatch(), 200);
        Test.stopTest();

        Assert.areEqual(100, [SELECT COUNT() FROM vm_Maintenance_Job__c WHERE vm_Status__c = 'Draft']);
        Assert.areEqual(100, [SELECT COUNT() FROM vm_Vehicle__c WHERE vm_Service_Due__c = true]);
    }

    @isTest
    static void dueByDays_createsDraftJob() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, false)[0];
        v.vm_Last_Service_Date__c = Date.today().addDays(-200); // >= 180 days
        insert v;

        Test.startTest();
        Database.executeBatch(new ServiceDueBatch(), 200);
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM vm_Maintenance_Job__c
                            WHERE vm_Vehicle__c = :v.Id AND vm_Status__c = 'Draft']);
    }

    @isTest
    static void notDue_createsNoJob() {
        TestDataFactory.createVehicles(5, true); // defaults are not due

        Test.startTest();
        Database.executeBatch(new ServiceDueBatch(), 200);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM vm_Maintenance_Job__c]);
    }

   
    @isTest
    static void vehicleWithOpenJob_isSkipped() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, false)[0];
        v.vm_Odometer__c = 60000; // due
        insert v;
        insert new vm_Maintenance_Job__c(vm_Vehicle__c = v.Id, vm_Status__c = 'Draft');

        Test.startTest();
        Database.executeBatch(new ServiceDueBatch(), 200);
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM vm_Maintenance_Job__c WHERE vm_Vehicle__c = :v.Id],
            'Must not create a second open job');
    }

    @isTest
    static void finish_flagsLowParts_andUnflagsRestocked() {
        List<vm_Part__c> parts = TestDataFactory.createParts(2, 10, false); 
        parts[0].vm_Stock_On_Hand__c = 3;     
        parts[1].vm_Reorder_Flag__c = true;   
        insert parts;

        Test.startTest();
        Database.executeBatch(new ServiceDueBatch(), 200);
        Test.stopTest();

        Map<Id, vm_Part__c> result = new Map<Id, vm_Part__c>(
            [SELECT Id, vm_Reorder_Flag__c FROM vm_Part__c]);
        Assert.isTrue(result.get(parts[0].Id).vm_Reorder_Flag__c, 'Low part flagged');
        Assert.isFalse(result.get(parts[1].Id).vm_Reorder_Flag__c, 'Restocked part unflagged');
    }

  
    @isTest
    static void isDue_neverServiced_isDue() {
        vm_Fleet_Setting__mdt van = new vm_Fleet_Setting__mdt(
            vm_Vehicle_Type__c = 'Van', vm_Km_Interval__c = 10000, vm_Day_Interval__c = 180);
        vm_Vehicle__c neverServiced = new vm_Vehicle__c(vm_Odometer__c = 100);
        Assert.isTrue(ServiceDueBatch.isDue(neverServiced, van));
    }

   
    @isTest
    static void scheduler_schedulesNightlyAt2am() {
        Test.startTest();
        Id jobId = ServiceDueScheduler.scheduleNightly('Test Fleet Nightly');
        Test.stopTest();

        CronTrigger ct = [SELECT CronExpression FROM CronTrigger WHERE Id = :jobId];
        Assert.areEqual(ServiceDueScheduler.CRON_2AM, ct.CronExpression);
    }

    @isTest
    static void scheduler_execute_runsTheBatch() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, false)[0];
        v.vm_Odometer__c = 60000; // due
        insert v;

        Test.startTest();
        new ServiceDueScheduler().execute(null);
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM vm_Maintenance_Job__c WHERE vm_Vehicle__c = :v.Id]);
    }

    
    @isTest
    static void fleetManager_canRunBatch() {
        User fm = TestDataFactory.createUser(TestDataFactory.PS_FLEET_MANAGER, 'fmgr');
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, false)[0];
        v.vm_Odometer__c = 60000;
        insert v;

        Test.startTest();
        System.runAs(fm) {
            Database.executeBatch(new ServiceDueBatch(), 200);
        }
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM vm_Maintenance_Job__c WHERE vm_Vehicle__c = :v.Id]);
    }
}