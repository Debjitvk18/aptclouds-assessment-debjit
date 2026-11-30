@isTest
private class MaintenanceJobTriggerHandlerTest {

   
    private static DateTime at(Integer dayOffset, Integer hour) {
        return DateTime.newInstance(Date.today().addDays(dayOffset), Time.newInstance(hour, 0, 0, 0));
    }

    private static vm_Maintenance_Job__c newJob(Id vehicleId, Id bayId, DateTime startTime, DateTime endTime) {
        return new vm_Maintenance_Job__c(
            vm_Vehicle__c         = vehicleId,
            vm_Service_Bay__c     = bayId,
            vm_Scheduled_Start__c = startTime,
            vm_Scheduled_End__c   = endTime,
            vm_Status__c          = 'Scheduled'
        );
    }


    @isTest
    static void bulkInsert200NonOverlappingJobs_allSucceed() {
        List<vm_Vehicle__c> vehicles = TestDataFactory.createVehicles(200, true);
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        List<vm_Maintenance_Job__c> jobs = TestDataFactory.createJobs(vehicles, bay.Id, at(7, 0), 3, false);

        Test.startTest();
        insert jobs;
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM vm_Maintenance_Job__c], 'All 200 jobs should save');
    }

    @isTest
    static void bulkInsert200OverlappingJobs_onlyFirstSucceeds() {
        List<vm_Vehicle__c> vehicles = TestDataFactory.createVehicles(200, true);
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        // gapHours = 0 -> all 200 jobs at the same time in the same bay
        List<vm_Maintenance_Job__c> jobs = TestDataFactory.createJobs(vehicles, bay.Id, at(7, 9), 0, false);

        Test.startTest();
        List<Database.SaveResult> results = Database.insert(jobs, false);
        Test.stopTest();

        Integer saved = 0;
        for (Database.SaveResult r : results) {
            if (r.isSuccess()) {
                saved++;
            } else {
                Assert.isTrue(r.getErrors()[0].getMessage().contains('overlaps another job'),
                    'Unexpected error: ' + r.getErrors()[0].getMessage());
            }
        }
        Assert.areEqual(1, saved, 'Only one job can hold the slot');
    }

    @isTest
    static void bulkComplete200Jobs_consumesStockAndUpdatesVehicles() {
        List<vm_Vehicle__c> vehicles = TestDataFactory.createVehicles(200, true);
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Part__c part = TestDataFactory.createParts(1, 1000, true)[0];
        List<vm_Maintenance_Job__c> jobs = TestDataFactory.createJobs(vehicles, bay.Id, at(7, 0), 3, true);

        List<vm_Job_Part__c> lines = new List<vm_Job_Part__c>();
        for (vm_Maintenance_Job__c job : jobs) {
            lines.add(TestDataFactory.createJobPart(job.Id, part.Id, 1, false));
        }
        insert lines;

        for (vm_Maintenance_Job__c job : jobs) {
            job.vm_Status__c = 'Completed';
        }

        Test.startTest();
        update jobs;
        Test.stopTest();

        part = [SELECT vm_Stock_On_Hand__c, vm_Reserved__c FROM vm_Part__c WHERE Id = :part.Id];
        Assert.areEqual(800, part.vm_Stock_On_Hand__c, '200 units should be consumed');
        Assert.areEqual(0, part.vm_Reserved__c, 'Reservation should be cleared');
        Assert.areEqual(200,
            [SELECT COUNT() FROM vm_Vehicle__c WHERE vm_Last_Service_Date__c = TODAY],
            'Every vehicle should have today as last service date');
    }

  
    @isTest
    static void overlapWithSavedJob_isBlocked() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        insert newJob(v.Id, bay.Id, at(7, 10), at(7, 12));

        Test.startTest();
        try {
            insert newJob(v.Id, bay.Id, at(7, 11), at(7, 13));
            Assert.fail('Expected an overlap error');
        } catch (DmlException e) {
            Assert.isTrue(e.getMessage().contains('already booked'), e.getMessage());
        }
        Test.stopTest();
    }

    @isTest
    static void backToBackJobs_andOtherBay_areAllowed() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        List<vm_Service_Bay__c> bays = TestDataFactory.createBays(2, true);
        insert newJob(v.Id, bays[0].Id, at(7, 10), at(7, 12));

        Test.startTest();
        insert newJob(v.Id, bays[0].Id, at(7, 12), at(7, 14)); // starts exactly when the first ends
        insert newJob(v.Id, bays[1].Id, at(7, 10), at(7, 12)); // same time, different bay
        Test.stopTest();

        Assert.areEqual(3, [SELECT COUNT() FROM vm_Maintenance_Job__c]);
    }

    @isTest
    static void cancelledJob_doesNotBlockTheSlot() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Maintenance_Job__c first = newJob(v.Id, bay.Id, at(7, 10), at(7, 12));
        insert first;
        update new vm_Maintenance_Job__c(Id = first.Id, vm_Status__c = 'Cancelled');

        Test.startTest();
        insert newJob(v.Id, bay.Id, at(7, 10), at(7, 12));
        Test.stopTest();

        Assert.areEqual(2, [SELECT COUNT() FROM vm_Maintenance_Job__c]);
    }

    @isTest
    static void reschedulingIntoBookedSlot_isBlocked() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        insert newJob(v.Id, bay.Id, at(7, 10), at(7, 12));
        vm_Maintenance_Job__c second = newJob(v.Id, bay.Id, at(7, 14), at(7, 16));
        insert second;

        Test.startTest();
        Database.SaveResult r = Database.update(new vm_Maintenance_Job__c(
            Id                    = second.Id,
            vm_Scheduled_Start__c = at(7, 11),
            vm_Scheduled_End__c   = at(7, 13)
        ), false);
        Test.stopTest();

        Assert.isFalse(r.isSuccess(), 'Moving into a booked slot must fail');
    }

    @isTest
    static void completingJob_consumesStock_andUpdatesVehicle() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        vm_Maintenance_Job__c job = newJob(v.Id, bay.Id, at(7, 10), at(7, 12));
        insert job;
        TestDataFactory.createJobPart(job.Id, part.Id, 3, true);

        Test.startTest();
        update new vm_Maintenance_Job__c(
            Id                        = job.Id,
            vm_Status__c              = 'Completed',
            vm_Odometer_At_Service__c = 52000
        );
        Test.stopTest();

        part = [SELECT vm_Stock_On_Hand__c, vm_Reserved__c FROM vm_Part__c WHERE Id = :part.Id];
        Assert.areEqual(7, part.vm_Stock_On_Hand__c);
        Assert.areEqual(0, part.vm_Reserved__c);

        v = [SELECT vm_Last_Service_Date__c, vm_Last_Service_Km__c, vm_Service_Due__c
             FROM vm_Vehicle__c WHERE Id = :v.Id];
        Assert.areEqual(Date.today(), v.vm_Last_Service_Date__c);
        Assert.areEqual(52000, v.vm_Last_Service_Km__c);
        Assert.isFalse(v.vm_Service_Due__c);
    }

    @isTest
    static void cancellingJob_releasesReservation() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        vm_Maintenance_Job__c job = newJob(v.Id, bay.Id, at(7, 10), at(7, 12));
        insert job;
        TestDataFactory.createJobPart(job.Id, part.Id, 4, true);

        Test.startTest();
        update new vm_Maintenance_Job__c(Id = job.Id, vm_Status__c = 'Cancelled');
        Test.stopTest();

        part = [SELECT vm_Stock_On_Hand__c, vm_Reserved__c FROM vm_Part__c WHERE Id = :part.Id];
        Assert.areEqual(10, part.vm_Stock_On_Hand__c, 'Stock on hand must not change');
        Assert.areEqual(0, part.vm_Reserved__c, 'Reservation must be released');
    }

    
    @isTest
    static void reopeningCompletedJob_isBlocked() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Maintenance_Job__c job = newJob(v.Id, bay.Id, at(7, 10), at(7, 12));
        insert job;
        update new vm_Maintenance_Job__c(Id = job.Id, vm_Status__c = 'Completed');

        Test.startTest();
        Database.SaveResult r = Database.update(
            new vm_Maintenance_Job__c(Id = job.Id, vm_Status__c = 'Scheduled'), false);
        Test.stopTest();

        Assert.isFalse(r.isSuccess());
        Assert.isTrue(r.getErrors()[0].getMessage().contains('cannot be reopened'));
    }

    @isTest
    static void deletingJobWithReservedParts_isBlocked_untilCancelled() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        vm_Maintenance_Job__c job = newJob(v.Id, bay.Id, at(7, 10), at(7, 12));
        insert job;
        TestDataFactory.createJobPart(job.Id, part.Id, 2, true);

        Test.startTest();
        Database.DeleteResult blocked = Database.delete(job.Id, false);
        Assert.isFalse(blocked.isSuccess(), 'Open job with parts must not be deletable');

        update new vm_Maintenance_Job__c(Id = job.Id, vm_Status__c = 'Cancelled');
        Database.DeleteResult allowed = Database.delete(job.Id, false);
        Test.stopTest();

        Assert.isTrue(allowed.isSuccess(), 'Cancelled job can be deleted');
    }

    
    @isTest
    static void fleetManager_canScheduleAndCompleteJob() {
        User fm = TestDataFactory.createUser(TestDataFactory.PS_FLEET_MANAGER, 'fmgr');
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];

        Test.startTest();
        System.runAs(fm) {
            vm_Maintenance_Job__c job = newJob(v.Id, bay.Id, at(7, 10), at(7, 12));
            insert job;
            TestDataFactory.createJobPart(job.Id, part.Id, 2, true);
            update new vm_Maintenance_Job__c(Id = job.Id, vm_Status__c = 'Completed');
        }
        Test.stopTest();

        part = [SELECT vm_Stock_On_Hand__c FROM vm_Part__c WHERE Id = :part.Id];
        Assert.areEqual(8, part.vm_Stock_On_Hand__c);
    }

    @isTest
    static void mechanic_cannotDoubleBookAgainstJobTheyCannotSee() {
        User mech = TestDataFactory.createUser(TestDataFactory.PS_MECHANIC, 'mech');
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];

        // Job A: owned by admin -> hidden from the mechanic (OWD Private, mechanic not in group)
        vm_Maintenance_Job__c adminJob = newJob(v.Id, bay.Id, at(7, 10), at(7, 12));
        insert adminJob;

        // Job B: created by admin in a free slot and assigned to the mechanic
        vm_Maintenance_Job__c mechJob = newJob(v.Id, bay.Id, at(7, 14), at(7, 16));
        mechJob.OwnerId = mech.Id;
        insert mechJob;

        Test.startTest();
        System.runAs(mech) {
            Assert.areEqual(0,
                [SELECT COUNT() FROM vm_Maintenance_Job__c WHERE Id = :adminJob.Id WITH USER_MODE],
                'Mechanic should not see the admin job (OWD Private)');

            
            Database.SaveResult r = Database.update(new vm_Maintenance_Job__c(
                Id                    = mechJob.Id,
                vm_Scheduled_Start__c = at(7, 11),
                vm_Scheduled_End__c   = at(7, 13)
            ), false);

            Assert.isFalse(r.isSuccess(), 'Overlap must be caught even for a job the user cannot see');
            Assert.isTrue(r.getErrors()[0].getMessage().contains('already booked'));
        }
        Test.stopTest();
    }
}