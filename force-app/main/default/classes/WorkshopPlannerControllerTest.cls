@isTest
private class WorkshopPlannerControllerTest {

   
    private static Integer openHour() {
        vm_Fleet_Setting__mdt d = vm_Fleet_Setting__mdt.getInstance('Default');
        return (d != null && d.vm_Workshop_Open_Hour__c != null) ? d.vm_Workshop_Open_Hour__c.intValue() : 9;
    }

    private static Integer closeHour() {
        vm_Fleet_Setting__mdt d = vm_Fleet_Setting__mdt.getInstance('Default');
        return (d != null && d.vm_Workshop_Close_Hour__c != null) ? d.vm_Workshop_Close_Hour__c.intValue() : 18;
    }

    private static DateTime at(Integer dayOffset, Integer hour) {
        return DateTime.newInstance(Date.today().addDays(dayOffset), Time.newInstance(hour, 0, 0, 0));
    }

    private static vm_Maintenance_Job__c scheduled(Id vehicleId, Id bayId, DateTime s, DateTime e) {
        return new vm_Maintenance_Job__c(
            vm_Vehicle__c = vehicleId, vm_Service_Bay__c = bayId,
            vm_Scheduled_Start__c = s, vm_Scheduled_End__c = e, vm_Status__c = 'Scheduled');
    }

   
        @isTest
    static void bookJobForVehicle_reusesDraft_orCreatesNew() {
        List<vm_Vehicle__c> vehicles = TestDataFactory.createVehicles(2, true);
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Maintenance_Job__c draft = new vm_Maintenance_Job__c(vm_Vehicle__c = vehicles[0].Id, vm_Status__c = 'Draft');
        insert draft;

        Test.startTest();
        Id bookedDraft = WorkshopPlannerController.bookJobForVehicle(vehicles[0].Id, bay.Id, at(1, 10), at(1, 11));
        Id created     = WorkshopPlannerController.bookJobForVehicle(vehicles[1].Id, bay.Id, at(1, 11), at(1, 12));
        Test.stopTest();

        Assert.areEqual(draft.Id, bookedDraft, 'Existing draft is reused');
        Assert.areNotEqual(draft.Id, created, 'New job created when no draft exists');
        Assert.areEqual(2, [SELECT COUNT() FROM vm_Maintenance_Job__c WHERE vm_Status__c = 'Scheduled']);
    }

    @isTest
    static void bookJobForVehicle_noVehicle_throws() {
        try {
            WorkshopPlannerController.bookJobForVehicle(null, null, null, null);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Select a vehicle'));
        }
    }
    @isTest
    static void getVehicles_returnsServiceDueFirst() {
        List<vm_Vehicle__c> vehicles = TestDataFactory.createVehicles(2, false);
        vehicles[1].vm_Service_Due__c = true;
        insert vehicles;

        Test.startTest();
        List<vm_Vehicle__c> result = WorkshopPlannerController.getVehicles();
        Test.stopTest();

        Assert.areEqual(2, result.size());
        Assert.areEqual(vehicles[1].Id, result[0].Id, 'Service-due vehicle comes first');
    }

   
    @isTest
    static void getBaySchedule_returnsBaysAndJobHours() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        List<vm_Service_Bay__c> bays = TestDataFactory.createBays(2, true);
        insert scheduled(v.Id, bays[0].Id, at(1, 10), at(1, 12));

        Test.startTest();
        WorkshopPlannerController.BayScheduleData data =
            WorkshopPlannerController.getBaySchedule(Date.today().addDays(1));
        Test.stopTest();

        Assert.areEqual(2, data.bays.size());
        Assert.areEqual(1, data.bays[0].jobs.size());
        Assert.isTrue(data.bays[0].jobs[0].startHour == 10, 'Start hour should be 10');
        Assert.isTrue(data.bays[0].jobs[0].endHour == 12, 'End hour should be 12');
        Assert.areEqual(0, data.bays[1].jobs.size());
        Assert.areEqual(openHour(), data.openHour);
    }

    
    @isTest
    static void getJobDetail_returnsJobAndLines() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        vm_Maintenance_Job__c job = scheduled(v.Id, bay.Id, at(1, 10), at(1, 12));
        insert job;
        TestDataFactory.createJobPart(job.Id, part.Id, 2, true);

        Test.startTest();
        WorkshopPlannerController.JobDetail detail = WorkshopPlannerController.getJobDetail(job.Id);
        Test.stopTest();

        Assert.areEqual(job.Id, detail.job.Id);
        Assert.areEqual(1, detail.lines.size());
        Assert.areEqual(200, detail.job.vm_Total_Parts_Cost__c);
    }

    @isTest
    static void getJobDetail_missingJob_throws() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Maintenance_Job__c job = new vm_Maintenance_Job__c(vm_Vehicle__c = v.Id, vm_Status__c = 'Draft');
        insert job;
        delete job;

        try {
            WorkshopPlannerController.getJobDetail(job.Id);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('not found'));
        }
    }

    @isTest
    static void searchParts_findsBySku() {
        TestDataFactory.createParts(3, 10, true);

        Test.startTest();
        List<vm_Part__c> result = WorkshopPlannerController.searchParts('SKU-00001');
        Test.stopTest();

        Assert.areEqual(1, result.size());
    }

    @isTest
    static void addPartToJob_reservesStock_andRejectsBadInput() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Part__c part = TestDataFactory.createParts(1, 5, true)[0];
        vm_Maintenance_Job__c job = scheduled(v.Id, bay.Id, at(1, 10), at(1, 12));
        insert job;

        Test.startTest();
        WorkshopPlannerController.addPartToJob(job.Id, part.Id, 3);

        try {
            WorkshopPlannerController.addPartToJob(job.Id, part.Id, 3); // only 2 left
            Assert.fail('Expected stock error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Not enough stock'), e.getMessage());
        }

        try {
            WorkshopPlannerController.addPartToJob(job.Id, part.Id, 0);
            Assert.fail('Expected quantity error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('greater than 0'));
        }
        Test.stopTest();

        Assert.areEqual(3, [SELECT vm_Reserved__c FROM vm_Part__c WHERE Id = :part.Id].vm_Reserved__c);
    }

    @isTest
    static void completeJob_returnsVehicle_andConsumesStock() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        vm_Maintenance_Job__c job = scheduled(v.Id, bay.Id, at(1, 10), at(1, 12));
        insert job;
        TestDataFactory.createJobPart(job.Id, part.Id, 4, true);

        Test.startTest();
        Id vehicleId = WorkshopPlannerController.completeJob(job.Id, 55000);
        Test.stopTest();

        Assert.areEqual(v.Id, vehicleId);
        Assert.areEqual(6, [SELECT vm_Stock_On_Hand__c FROM vm_Part__c WHERE Id = :part.Id].vm_Stock_On_Hand__c);
        Assert.areEqual(1, WorkshopPlannerController.getServiceHistory(v.Id).size());
    }

    @isTest
    static void scheduleJob_setsBay_andBlocksDoubleBooking() {
        List<vm_Vehicle__c> vehicles = TestDataFactory.createVehicles(2, true);
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        insert scheduled(vehicles[0].Id, bay.Id, at(1, 10), at(1, 12));
        vm_Maintenance_Job__c draft = new vm_Maintenance_Job__c(vm_Vehicle__c = vehicles[1].Id, vm_Status__c = 'Draft');
        insert draft;

        Test.startTest();
        try {
            WorkshopPlannerController.scheduleJob(draft.Id, bay.Id, at(1, 11), at(1, 13));
            Assert.fail('Expected overlap error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('already booked'), e.getMessage());
        }
        WorkshopPlannerController.scheduleJob(draft.Id, bay.Id, at(1, 12), at(1, 14));
        Test.stopTest();

        Assert.areEqual('Scheduled', [SELECT vm_Status__c FROM vm_Maintenance_Job__c WHERE Id = :draft.Id].vm_Status__c);
    }

   
    @isTest
    static void suggest_emptyBay_returnsOpeningTime() {
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];

        Test.startTest();
        WorkshopPlannerController.SlotSuggestion s =
            WorkshopPlannerController.suggestEarliestSlot(60, at(1, openHour()));
        Test.stopTest();

        Assert.areEqual(bay.Id, s.bayId);
        Assert.areEqual(at(1, openHour()), s.startTime);
        Assert.areEqual(at(1, openHour()).addMinutes(60), s.endTime);
    }

    @isTest
    static void suggest_busyMorning_returnsRightAfterJob() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        insert scheduled(v.Id, bay.Id, at(1, openHour()), at(1, openHour() + 2));

        Test.startTest();
        WorkshopPlannerController.SlotSuggestion s =
            WorkshopPlannerController.suggestEarliestSlot(60, at(1, openHour()));
        Test.stopTest();

        Assert.areEqual(at(1, openHour() + 2), s.startTime);
    }

    @isTest
    static void suggest_fullDay_movesToNextDay() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        insert scheduled(v.Id, bay.Id, at(1, openHour()), at(1, closeHour()));

        Test.startTest();
        WorkshopPlannerController.SlotSuggestion s =
            WorkshopPlannerController.suggestEarliestSlot(60, at(1, openHour()));
        Test.stopTest();

        Assert.areEqual(at(2, openHour()), s.startTime);
    }

    @isTest
    static void suggest_secondBayFree_picksEarliestAcrossBays() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        List<vm_Service_Bay__c> bays = TestDataFactory.createBays(2, true);
        insert scheduled(v.Id, bays[0].Id, at(1, openHour()), at(1, openHour() + 2));

        Test.startTest();
        WorkshopPlannerController.SlotSuggestion s =
            WorkshopPlannerController.suggestEarliestSlot(60, at(1, openHour()));
        Test.stopTest();

        Assert.areEqual(bays[1].Id, s.bayId, 'Bay 2 is free at opening time');
        Assert.areEqual(at(1, openHour()), s.startTime);
    }

    @isTest
    static void suggest_invalidInput_throws() {
        TestDataFactory.createBays(1, true);
        try {
            WorkshopPlannerController.suggestEarliestSlot(0, at(1, openHour()));
            Assert.fail('Expected duration error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('Duration'));
        }
    }

    @isTest
    static void suggest_noBays_throws() {
        try {
            WorkshopPlannerController.suggestEarliestSlot(60, at(1, openHour()));
            Assert.fail('Expected no-bay error');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('no active service bays'));
        }
    }

    
    @isTest
    static void mechanic_canAddPartsToAssignedJob_andSeeIt() {
        User mech = TestDataFactory.createUser(TestDataFactory.PS_MECHANIC, 'mech');
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];
        vm_Service_Bay__c bay = TestDataFactory.createBays(1, true)[0];
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];
        vm_Maintenance_Job__c job = scheduled(v.Id, bay.Id, at(1, 10), at(1, 12));
        job.OwnerId = mech.Id;
        insert job;

        Test.startTest();
        System.runAs(mech) {
            WorkshopPlannerController.addPartToJob(job.Id, part.Id, 2);
            Assert.areEqual(1, WorkshopPlannerController.getJobDetail(job.Id).lines.size());
        }
        Test.stopTest();
    }
}