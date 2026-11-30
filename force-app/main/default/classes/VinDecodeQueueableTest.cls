@isTest
private class VinDecodeQueueableTest {

    private static vm_Vehicle__c reload(Id vehicleId) {
        return [SELECT vm_Make__c, vm_Model__c, vm_Year__c, vm_VIN_Status__c
                FROM vm_Vehicle__c WHERE Id = :vehicleId];
    }

    @isTest
    static void validVin_fillsMakeModelYear_andMarksValid() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, false)[0];
        Test.setMock(HttpCalloutMock.class, new VinDecodeMock(200, VinDecodeMock.VALID_BODY));

        Test.startTest();
        insert v;
        Test.stopTest(); 

        v = reload(v.Id);
        Assert.areEqual('HONDA', v.vm_Make__c);
        Assert.areEqual('Accord', v.vm_Model__c);
        Assert.areEqual(2003, v.vm_Year__c);
        Assert.areEqual('Valid', v.vm_VIN_Status__c);
    }

    @isTest
    static void invalidVin_marksInvalid_andLogsError() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, false)[0];
        Test.setMock(HttpCalloutMock.class, new VinDecodeMock(200, VinDecodeMock.INVALID_BODY));

        Test.startTest();
        insert v;
        Test.stopTest();

        Assert.areEqual('Invalid', reload(v.Id).vm_VIN_Status__c);
        List<vm_Error_Log__c> logs = [SELECT vm_Source__c, vm_Message__c, vm_Log_Type__c
                                      FROM vm_Error_Log__c WHERE vm_Record_Id__c = :v.Id];
        Assert.areEqual(1, logs.size(), 'Invalid VIN must be logged');
        Assert.areEqual('VinDecodeQueueable', logs[0].vm_Source__c);
        Assert.isTrue(logs[0].vm_Message__c.contains('Invalid VIN'));
    }

    @isTest
    static void httpError_keepsPending_andLogsError() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, false)[0];
        Test.setMock(HttpCalloutMock.class, new VinDecodeMock(500, 'Server error'));

        Test.startTest();
        insert v;
        Test.stopTest();

        Assert.areEqual('Pending', reload(v.Id).vm_VIN_Status__c, 'Status stays Pending on failure');
        vm_Error_Log__c log = [SELECT vm_Message__c FROM vm_Error_Log__c WHERE vm_Record_Id__c = :v.Id];
        Assert.isTrue(log.vm_Message__c.contains('HTTP 500'));
    }

    @isTest
    static void vinChangeOnUpdate_setsPending_andDecodesAgain() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];

        Test.startTest();
        Test.setMock(HttpCalloutMock.class, new VinDecodeMock(200, VinDecodeMock.VALID_BODY));
        update new vm_Vehicle__c(Id = v.Id, vm_VIN__c = '1HGCM82633A004352');
        Assert.areEqual(1, Limits.getQueueableJobs(), 'VIN change must enqueue the decode');
        Test.stopTest();

        Assert.areEqual('Valid', reload(v.Id).vm_VIN_Status__c);
    }

    @isTest
    static void updateWithoutVinChange_doesNotEnqueue() {
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, true)[0];

        Test.startTest();
        update new vm_Vehicle__c(Id = v.Id, vm_Odometer__c = 60000);
        Assert.areEqual(0, Limits.getQueueableJobs(), 'No callout when VIN is unchanged');
        Test.stopTest();
    }

    @isTest
    static void bulkInsert200Vehicles_enqueuesOneJob() {
        List<vm_Vehicle__c> vehicles = TestDataFactory.createVehicles(200, false);
        Test.setMock(HttpCalloutMock.class, new VinDecodeMock(200, VinDecodeMock.VALID_BODY));

        Test.startTest();
        insert vehicles;
        Assert.areEqual(1, Limits.getQueueableJobs(), '200 vehicles -> ONE Queueable, not 200');
        Test.stopTest();

        
        Assert.areEqual(VinDecodeQueueable.MAX_CALLOUTS_PER_JOB,
            [SELECT COUNT() FROM vm_Vehicle__c WHERE vm_VIN_Status__c = 'Valid']);
        Assert.areEqual(200 - VinDecodeQueueable.MAX_CALLOUTS_PER_JOB,
            [SELECT COUNT() FROM vm_Vehicle__c WHERE vm_VIN_Status__c = 'Pending']);
    }

    @isTest
    static void fleetManager_insertVehicle_isDecoded() {
        User fm = TestDataFactory.createUser(TestDataFactory.PS_FLEET_MANAGER, 'fmgr');
        vm_Vehicle__c v = TestDataFactory.createVehicles(1, false)[0];
        Test.setMock(HttpCalloutMock.class, new VinDecodeMock(200, VinDecodeMock.VALID_BODY));

        Test.startTest();
        System.runAs(fm) {
            insert v;
        }
        Test.stopTest();

        Assert.areEqual('Valid', reload(v.Id).vm_VIN_Status__c);
    }

    @isTest
    static void wrapper_parsesOnlyNeededFields() {
        VinDecodeResponse r = VinDecodeResponse.parse(VinDecodeMock.VALID_BODY);
        Assert.isTrue(r.isValid());
        Assert.areEqual('HONDA', r.first().Make);

        VinDecodeResponse empty = VinDecodeResponse.parse('{"Count":0,"Results":[]}');
        Assert.isNull(empty.first());
        Assert.isFalse(empty.isValid());
    }
}