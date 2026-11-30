@isTest
private class PartReorderFlowTest {

    private static final String LOW_SKU = 'LOW-0001';

    @testSetup
    static void setup() {
        // A part that crosses below its reorder level in THIS (setup) transaction -> 1 task here
        vm_Part__c lowPart = new vm_Part__c(
            Name                = 'Already Low Part',
            vm_SKU__c           = LOW_SKU,
            vm_Stock_On_Hand__c = 10,
            vm_Reserved__c      = 0,
            vm_Reorder_Level__c = 5,
            vm_Unit_Cost__c     = 100
        );
        insert lowPart;
        update new vm_Part__c(Id = lowPart.Id, vm_Stock_On_Hand__c = 4);
    }

    @isTest
    static void stockCrossesReorderLevel_createsTask() {
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0]; // reorder level = 5

        Test.startTest();
        update new vm_Part__c(Id = part.Id, vm_Stock_On_Hand__c = 4);
        Test.stopTest();

        List<Task> tasks = [SELECT Subject, Priority, OwnerId FROM Task WHERE WhatId = :part.Id];
        Assert.areEqual(1, tasks.size(), 'One reorder task expected');
        Assert.isTrue(tasks[0].Subject.startsWith('Reorder part:'));
        Assert.areEqual('High', tasks[0].Priority);
    }

    @isTest
    static void alreadyBelowLevel_furtherDrop_createsNoNewTask() {
        vm_Part__c lowPart = [SELECT Id FROM vm_Part__c WHERE vm_SKU__c = :LOW_SKU];
        Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :lowPart.Id],
            'Setup should have created exactly one task');

        Test.startTest();
        update new vm_Part__c(Id = lowPart.Id, vm_Stock_On_Hand__c = 3); // 4 -> 3, new transaction
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :lowPart.Id],
            'No duplicate task when stock was already below the level');
    }

    @isTest
    static void stockAboveReorderLevel_createsNoTask() {
        vm_Part__c part = TestDataFactory.createParts(1, 10, true)[0];

        Test.startTest();
        update new vm_Part__c(Id = part.Id, vm_Stock_On_Hand__c = 8);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Task WHERE WhatId = :part.Id]);
    }

    @isTest
    static void bulk200PartsDropBelowLevel_create200Tasks() {
        List<vm_Part__c> parts = TestDataFactory.createParts(200, 10, true);
        for (vm_Part__c p : parts) {
            p.vm_Stock_On_Hand__c = 2;
        }

        Test.startTest();
        update parts;
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM Task WHERE WhatId IN :parts],
            'One task per part, flow is bulk-safe');
    }
}