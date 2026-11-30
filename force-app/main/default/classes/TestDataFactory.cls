@isTest
public class TestDataFactory {

    
    public static final String PS_FLEET_MANAGER = 'vm_Fleet_Manager';
    public static final String PS_MECHANIC      = 'vm_Mechanic';

   
    public static List<vm_Vehicle__c> createVehicles(Integer count, Boolean doInsert) {
        Test.setMock(HttpCalloutMock.class, new VinDecodeMock(200, VinDecodeMock.VALID_BODY));
        List<vm_Vehicle__c> vehicles = new List<vm_Vehicle__c>();
        for (Integer i = 0; i < count; i++) {
            vehicles.add(new vm_Vehicle__c(
                Name                    = 'Test Van ' + i,
                vm_VIN__c               = 'TESTVIN' + String.valueOf(i).leftPad(10, '0'), // 17 chars
                vm_Vehicle_Type__c      = 'Van',
                vm_Odometer__c          = 50000,
                vm_Last_Service_Km__c   = 45000,
                vm_Last_Service_Date__c = Date.today().addDays(-30),
                vm_VIN_Status__c        = 'Pending'
            ));
        }
        if (doInsert) {
            insert vehicles;
        }
        return vehicles;
    }

    
    public static List<vm_Part__c> createParts(Integer count, Integer stockOnHand, Boolean doInsert) {
        List<vm_Part__c> parts = new List<vm_Part__c>();
        for (Integer i = 0; i < count; i++) {
            parts.add(new vm_Part__c(
                Name                = 'Test Part ' + i,
                vm_SKU__c           = 'SKU-' + String.valueOf(i).leftPad(5, '0'),
                vm_Stock_On_Hand__c = stockOnHand,
                vm_Reserved__c      = 0,
                vm_Reorder_Level__c = 5,
                vm_Unit_Cost__c     = 100
            ));
        }
        if (doInsert) {
            insert parts;
        }
        return parts;
    }

    
    public static List<vm_Service_Bay__c> createBays(Integer count, Boolean doInsert) {
        List<vm_Service_Bay__c> bays = new List<vm_Service_Bay__c>();
        for (Integer i = 0; i < count; i++) {
            bays.add(new vm_Service_Bay__c(
                Name         = 'Bay ' + (i + 1),
                vm_Active__c = true
            ));
        }
        if (doInsert) {
            insert bays;
        }
        return bays;
    }

    
    public static List<vm_Maintenance_Job__c> createJobs(List<vm_Vehicle__c> vehicles, Id bayId,
                                                         DateTime firstStart, Integer gapHours,
                                                         Boolean doInsert) {
        List<vm_Maintenance_Job__c> jobs = new List<vm_Maintenance_Job__c>();
        for (Integer i = 0; i < vehicles.size(); i++) {
            DateTime startTime = firstStart.addHours(i * gapHours);
            jobs.add(new vm_Maintenance_Job__c(
                vm_Vehicle__c         = vehicles[i].Id,
                vm_Service_Bay__c     = bayId,
                vm_Scheduled_Start__c = startTime,
                vm_Scheduled_End__c   = startTime.addHours(2),
                vm_Status__c          = 'Scheduled'
            ));
        }
        if (doInsert) {
            insert jobs;
        }
        return jobs;
    }

    
    public static vm_Job_Part__c createJobPart(Id jobId, Id partId, Integer qty, Boolean doInsert) {
        vm_Job_Part__c jp = new vm_Job_Part__c(
            vm_Maintenance_Job__c = jobId,
            vm_Part__c            = partId,
            vm_Quantity__c        = qty
        );
        if (doInsert) {
            insert jp;
        }
        return jp;
    }

   
    public static User createUser(String permSetApiName, String alias) {
        List<Profile> profiles = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        if (profiles.isEmpty()) {
            throw new FleetException('Profile "Standard User" not found in this org.');
        }
        String uniqueKey = alias + DateTime.now().getTime();

        User u = new User(
            Alias             = alias,
            Email             = uniqueKey + '@fleettest.com',
            Username          = uniqueKey + '@fleettest.com',
            LastName          = 'Test ' + alias,
            ProfileId         = profiles[0].Id,
            TimeZoneSidKey    = 'Asia/Kolkata',
            LocaleSidKey      = 'en_IN',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );

        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            List<PermissionSet> ps = [SELECT Id FROM PermissionSet WHERE Name = :permSetApiName LIMIT 1];
            if (ps.isEmpty()) {
                throw new FleetException('Permission set "' + permSetApiName
                    + '" not found. Check its API Name in Setup -> Permission Sets.');
            }
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps[0].Id);
        }
        return u;
    }
}