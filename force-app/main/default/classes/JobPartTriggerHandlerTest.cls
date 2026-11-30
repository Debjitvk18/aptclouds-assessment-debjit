@isTest
private class JobPartTriggerHandlerTest {

    
    private static vm_Maintenance_Job__c makeJob() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        DateTime startTime = DateTime.newInstance(Date.today().addDays(7), Time.newInstance(10, 0, 0, 0));
        return TestDataFactory.createJobs(new List<vm_Vehicle__c>{ v }, bay.Id, startTime, 3, true)[0];
    }

    private static vm_Part__c reload(Id partId) {
        return [SELECT vm_Stock_On_Hand__c, vm_Reserved__c FROM vm_Part__c WHERE Id = :partId];
    }


    @isTest
    static void addingLine_reservesStock_copiesCost_andRollsUp() {
        vm_Maintenance_Job__c job = makeJob();
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0]; // unit cost 100

        Test.startTest();
        vm_Job_Part__c line = TestDataFactory.createJobPart(job.Id, part.Id, 3, true);
        Test.stopTest();

        Assert.areEqual(3, reload(part.Id).vm_Reserved__c);
        line = [SELECT vm_Unit_Cost__c FROM vm_Job_Part__c WHERE Id = :line.Id];
        Assert.areEqual(100, line.vm_Unit_Cost__c, 'Unit cost copied from Part');
        job = [SELECT vm_Total_Parts_Cost__c FROM vm_Maintenance_Job__c WHERE Id = :job.Id];
        Assert.areEqual(300, job.vm_Total_Parts_Cost__c, 'Roll-up = 3 x 100');
    }

    
    @isTest
    static void notEnoughStock_isBlocked() {
        vm_Maintenance_Job__c job = makeJob();
        vm_Part__c part = TestDataFactory.createParts(1, 5, true)[0];

        Test.startTest();
        Database.SaveResult r = Database.insert(TestDataFactory.createJobPart(job.Id, part.Id, 6, false), false);
        Test.stopTest();

        Assert.isFalse(r.isSuccess());
        Assert.isTrue(r.getErrors()[0].getMessage().contains('Not enough stock'));
        Assert.areEqual(0, reload(part.Id).vm_Reserved__c);
    }

    @isTest
    static void severalLinesSamePart_sameSave_totalExceedsStock_allBlocked() {
        vm_Maintenance_Job__c job = makeJob();
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        List<vm_Job_Part__c> lines = new List<vm_Job_Part__c>{
            TestDataFactory.createJobPart(job.Id, part.Id, 4, false),
            TestDataFactory.createJobPart(job.Id, part.Id, 7, false)  
        };

        Test.startTest();
        List<Database.SaveResult> results = Database.insert(lines, false);
        Test.stopTest();

        for (Database.SaveResult r : results) {
            Assert.isFalse(r.isSuccess(), 'Each line passes alone, but together they exceed stock');
        }
        Assert.areEqual(0, reload(part.Id).vm_Reserved__c);
    }

    
    @isTest
    static void bulkInsert200Lines_withinStock_allReserved() {
        vm_Maintenance_Job__c job = makeJob();
        vm_Part__c part = TestDataFactory.createParts(1, 200, true)[0];
        List<vm_Job_Part__c> lines = new List<vm_Job_Part__c>();
        for (Integer i = 0; i < 200; i++) {
            lines.add(TestDataFactory.createJobPart(job.Id, part.Id, 1, false));
        }

        Test.startTest();
        insert lines;
        Test.stopTest();

        Assert.areEqual(200, reload(part.Id).vm_Reserved__c);
    }

    @isTest
    static void bulkInsert200Lines_oneOverStock_allBlocked() {
        vm_Maintenance_Job__c job = makeJob();
        vm_Part__c part = TestDataFactory.createParts(1, 199, true)[0];
        List<vm_Job_Part__c> lines = new List<vm_Job_Part__c>();
        for (Integer i = 0; i < 200; i++) {
            lines.add(TestDataFactory.createJobPart(job.Id, part.Id, 1, false));
        }

        Test.startTest();
        List<Database.SaveResult> results = Database.insert(lines, false);
        Test.stopTest();

        Integer saved = 0;
        for (Database.SaveResult r : results) {
            if (r.isSuccess()) {
                saved++;
            }
        }
        Assert.areEqual(0, saved);
        Assert.areEqual(0, reload(part.Id).vm_Reserved__c);
    }

   
    @isTest
    static void changingQuantity_adjustsReservationByDelta() {
        vm_Maintenance_Job__c job = makeJob();
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        vm_Job_Part__c line = TestDataFactory.createJobPart(job.Id, part.Id, 4, true);

        Test.startTest();
        update new vm_Job_Part__c(Id = line.Id, vm_Quantity__c = 6);
        Assert.areEqual(6, reload(part.Id).vm_Reserved__c, 'Up by 2');

        update new vm_Job_Part__c(Id = line.Id, vm_Quantity__c = 2);
        Assert.areEqual(2, reload(part.Id).vm_Reserved__c, 'Down by 4');

        Database.SaveResult r = Database.update(new vm_Job_Part__c(Id = line.Id, vm_Quantity__c = 11), false);
        Test.stopTest();

        Assert.isFalse(r.isSuccess(), 'Increase beyond available must fail');
        Assert.areEqual(2, reload(part.Id).vm_Reserved__c);
    }

    @isTest
    static void changingPart_movesReservation() {
        vm_Maintenance_Job__c job = makeJob();
        List<vm_Part__c> parts = TestDataFactory.createParts(2, 10, true);
        vm_Job_Part__c line = TestDataFactory.createJobPart(job.Id, parts[0].Id, 3, true);

        Test.startTest();
        update new vm_Job_Part__c(Id = line.Id, vm_Part__c = parts[1].Id);
        Test.stopTest();

        Assert.areEqual(0, reload(parts[0].Id).vm_Reserved__c, 'Old part released');
        Assert.areEqual(3, reload(parts[1].Id).vm_Reserved__c, 'New part reserved');
    }

  
    @isTest
    static void deletingLine_releasesReservation() {
        vm_Maintenance_Job__c job = makeJob();
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        vm_Job_Part__c line = TestDataFactory.createJobPart(job.Id, part.Id, 4, true);

        Test.startTest();
        delete new vm_Job_Part__c(Id = line.Id);
        Test.stopTest();

        Assert.areEqual(0, reload(part.Id).vm_Reserved__c);
    }

   
    @isTest
    static void addingLineToCompletedJob_isBlocked() {
        vm_Maintenance_Job__c job = makeJob();
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        update new vm_Maintenance_Job__c(Id = job.Id, vm_Status__c = 'Completed');

        Test.startTest();
        Database.SaveResult r = Database.insert(TestDataFactory.createJobPart(job.Id, part.Id, 1, false), false);
        Test.stopTest();

        Assert.isFalse(r.isSuccess());
        Assert.isTrue(r.getErrors()[0].getMessage().contains('Completed or Cancelled'));
    }

    
    @isTest
    static void mechanic_canAddPartsToJobAssignedToThem() {
        User mech = TestDataFactory.createUser(TestDataFactory.PS_MECHANIC, 'mech');
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];

       
        vm_Maintenance_Job__c job = makeJob();
        update new vm_Maintenance_Job__c(Id = job.Id, OwnerId = mech.Id);

        Test.startTest();
        System.runAs(mech) {
            TestDataFactory.createJobPart(job.Id, part.Id, 2, true);
        }
        Test.stopTest();

        Assert.areEqual(2, reload(part.Id).vm_Reserved__c);
    }
}