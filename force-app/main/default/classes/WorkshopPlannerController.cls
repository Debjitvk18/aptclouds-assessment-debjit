public with sharing class WorkshopPlannerController {

    private static final String STATUS_COMPLETED  = MaintenanceJobTriggerHandler.STATUS_COMPLETED;
    private static final String STATUS_CANCELLED  = MaintenanceJobTriggerHandler.STATUS_CANCELLED;
    private static final String STATUS_SCHEDULED  = 'Scheduled';
    private static final Integer DEFAULT_OPEN_HOUR  = 9;
    private static final Integer DEFAULT_CLOSE_HOUR = 18;
    private static final Integer SLOT_STEP_MINUTES  = 15;
    @TestVisible private static final Integer SEARCH_DAYS = 14;

    public class BayScheduleData {
        @AuraEnabled public Integer openHour;
        @AuraEnabled public Integer closeHour;
        @AuraEnabled public List<BayRow> bays = new List<BayRow>();
    }

    public class BayRow {
        @AuraEnabled public Id bayId;
        @AuraEnabled public String bayName;
        @AuraEnabled public List<JobSlot> jobs = new List<JobSlot>();
    }

    public class JobSlot {
        @AuraEnabled public Id jobId;
        @AuraEnabled public String jobName;
        @AuraEnabled public Id vehicleId;
        @AuraEnabled public String vehicleName;
        @AuraEnabled public String status;
        @AuraEnabled public DateTime startTime;
        @AuraEnabled public DateTime endTime;
        @AuraEnabled public Decimal startHour; 
        @AuraEnabled public Decimal endHour;
    }

    public class JobDetail {
        @AuraEnabled public vm_Maintenance_Job__c job;
        @AuraEnabled public List<vm_Job_Part__c> lines;
    }

    public class SlotSuggestion {
        @AuraEnabled public Id bayId;
        @AuraEnabled public String bayName;
        @AuraEnabled public DateTime startTime;
        @AuraEnabled public DateTime endTime;
    }

    
    @AuraEnabled(cacheable=true)
    public static List<vm_Vehicle__c> getVehicles() {
        return [
            SELECT Id, Name, vm_VIN__c, vm_Make__c, vm_Model__c, vm_Year__c, vm_Vehicle_Type__c,
                   vm_Odometer__c, vm_Last_Service_Date__c, vm_Last_Service_Km__c,
                   vm_Service_Due__c, vm_VIN_Status__c
            FROM vm_Vehicle__c
            WITH USER_MODE
            ORDER BY vm_Service_Due__c DESC, Name
            LIMIT 500
        ];
    }

    
    @AuraEnabled(cacheable=true)
    public static BayScheduleData getBaySchedule(Date day) {
        if (day == null) {
            day = Date.today(); // if no date then today's date
        }
        Integer[] hours = workshopHours();
        BayScheduleData data = new BayScheduleData();
        data.openHour  = hours[0];
        data.closeHour = hours[1];

        DateTime dayStart = DateTime.newInstance(day, Time.newInstance(0, 0, 0, 0)); 
        DateTime dayEnd   = dayStart.addDays(1);

        Map<Id, BayRow> rowsByBay = new Map<Id, BayRow>();
        for (vm_Service_Bay__c bay : [
                SELECT Id, Name FROM vm_Service_Bay__c
                WHERE vm_Active__c = true
                WITH USER_MODE
                ORDER BY Name]) {
            BayRow row = new BayRow();
            row.bayId   = bay.Id;
            row.bayName = bay.Name;
            rowsByBay.put(bay.Id, row);
            data.bays.add(row);
        }
        if (rowsByBay.isEmpty()) {
            return data;
        }

        for (vm_Maintenance_Job__c j : [
                SELECT Id, Name, vm_Status__c, vm_Service_Bay__c, vm_Vehicle__c, vm_Vehicle__r.Name,
                       vm_Scheduled_Start__c, vm_Scheduled_End__c
                FROM vm_Maintenance_Job__c
                WHERE vm_Service_Bay__c IN :rowsByBay.keySet()
                  AND vm_Status__c != :STATUS_CANCELLED
                  AND vm_Scheduled_Start__c < :dayEnd
                  AND vm_Scheduled_End__c > :dayStart
                WITH USER_MODE
                ORDER BY vm_Scheduled_Start__c]) {
            JobSlot slot = new JobSlot();
            slot.jobId       = j.Id;
            slot.jobName     = j.Name;
            slot.vehicleId   = j.vm_Vehicle__c;
            slot.vehicleName = j.vm_Vehicle__r.Name;
            slot.status      = j.vm_Status__c;
            slot.startTime   = j.vm_Scheduled_Start__c;
            slot.endTime     = j.vm_Scheduled_End__c;
            slot.startHour = hoursSince(dayStart, j.vm_Scheduled_Start__c < dayStart ? dayStart : j.vm_Scheduled_Start__c);
            slot.endHour   = hoursSince(dayStart, j.vm_Scheduled_End__c > dayEnd ? dayEnd : j.vm_Scheduled_End__c);
            rowsByBay.get(j.vm_Service_Bay__c).jobs.add(slot);
        }
        return data;
    }

   
    @AuraEnabled(cacheable=true)
    public static JobDetail getJobDetail(Id jobId) {
        List<vm_Maintenance_Job__c> jobs = [
            SELECT Id, Name, vm_Status__c, vm_Vehicle__c, vm_Vehicle__r.Name,
                   vm_Service_Bay__c, vm_Service_Bay__r.Name,
                   vm_Scheduled_Start__c, vm_Scheduled_End__c,
                   vm_Total_Parts_Cost__c, vm_Odometer_At_Service__c
            FROM vm_Maintenance_Job__c
            WHERE Id = :jobId
            WITH USER_MODE
        ];
        if (jobs.isEmpty()) {
            throw auraError('Job not found, or you do not have access to it.');
        }
        JobDetail detail = new JobDetail();
        detail.job = jobs[0];
        detail.lines = [
            SELECT Id, vm_Part__c, vm_Part__r.Name, vm_Part__r.vm_SKU__c,
                   vm_Quantity__c, vm_Unit_Cost__c, vm_Line_Cost__c
            FROM vm_Job_Part__c
            WHERE vm_Maintenance_Job__c = :jobId
            WITH USER_MODE
            ORDER BY CreatedDate
        ];
        return detail;
    }

    @AuraEnabled(cacheable=true)
    public static List<vm_Part__c> searchParts(String searchTerm) {
        String term = '%' + (searchTerm == null ? '' : searchTerm.trim()) + '%';
        return [
            SELECT Id, Name, vm_SKU__c, vm_Stock_On_Hand__c, vm_Reserved__c, vm_Available__c,
                   vm_Reorder_Level__c, vm_Unit_Cost__c
            FROM vm_Part__c
            WHERE Name LIKE :term OR vm_SKU__c LIKE :term
            WITH USER_MODE
            ORDER BY Name
            LIMIT 50
        ];
    }

    @AuraEnabled
    public static void addPartToJob(Id jobId, Id partId, Integer quantity) {
        if (jobId == null || partId == null) {
            throw auraError('Select a job and a part first.');
        }
        if (quantity == null || quantity <= 0) {
            throw auraError('Quantity must be greater than 0.');
        }
        try {
          
            Database.insert(new vm_Job_Part__c(
                vm_Maintenance_Job__c = jobId,
                vm_Part__c            = partId,
                vm_Quantity__c        = quantity
            ), AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw auraError(messageOf(e));
        }
    }

   
    @AuraEnabled
    public static Id completeJob(Id jobId, Decimal odometerAtService) {
        if (jobId == null) {
            throw auraError('Select a job first.');
        }
        vm_Maintenance_Job__c job = new vm_Maintenance_Job__c(Id = jobId, vm_Status__c = STATUS_COMPLETED);
        if (odometerAtService != null) {
            job.vm_Odometer_At_Service__c = odometerAtService;
        }
        try {
          
            
            Database.update(job, AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw auraError(messageOf(e));
        }
        return [SELECT vm_Vehicle__c FROM vm_Maintenance_Job__c WHERE Id = :jobId WITH USER_MODE].vm_Vehicle__c;
    }

    @AuraEnabled
    public static void scheduleJob(Id jobId, Id bayId, DateTime startTime, DateTime endTime) {
        if (jobId == null || bayId == null || startTime == null || endTime == null) {
            throw auraError('Job, bay, start and end are all required.');
        }
        try {
            
            Database.update(new vm_Maintenance_Job__c(
                Id                    = jobId,
                vm_Service_Bay__c     = bayId,
                vm_Scheduled_Start__c = startTime,
                vm_Scheduled_End__c   = endTime,
                vm_Status__c          = STATUS_SCHEDULED
            ), AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw auraError(messageOf(e));
        }
    }
        
    @AuraEnabled
    public static Id bookJobForVehicle(Id vehicleId, Id bayId, DateTime startTime, DateTime endTime) {
        if (vehicleId == null) {
            throw auraError('Select a vehicle first.');
        }
        List<vm_Maintenance_Job__c> drafts = [
            SELECT Id FROM vm_Maintenance_Job__c
            WHERE vm_Vehicle__c = :vehicleId AND vm_Status__c = 'Draft'
            WITH USER_MODE
            ORDER BY CreatedDate
            LIMIT 1
        ];
        if (!drafts.isEmpty()) {
            scheduleJob(drafts[0].Id, bayId, startTime, endTime);
            return drafts[0].Id;
        }
        vm_Maintenance_Job__c job = new vm_Maintenance_Job__c(
            vm_Vehicle__c         = vehicleId,
            vm_Service_Bay__c     = bayId,
            vm_Scheduled_Start__c = startTime,
            vm_Scheduled_End__c   = endTime,
            vm_Status__c          = STATUS_SCHEDULED
        );
        try {
            Database.insert(job, AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw auraError(messageOf(e));
        }
        return job.Id;
    }

    
    @AuraEnabled(cacheable=true)
    public static List<vm_Maintenance_Job__c> getServiceHistory(Id vehicleId) {
        return [
            SELECT Id, Name, vm_Status__c, vm_Scheduled_Start__c, vm_Scheduled_End__c,
                   vm_Odometer_At_Service__c, vm_Total_Parts_Cost__c,
                   vm_Service_Bay__r.Name, LastModifiedDate
            FROM vm_Maintenance_Job__c
            WHERE vm_Vehicle__c = :vehicleId
              AND vm_Status__c = :STATUS_COMPLETED
            WITH USER_MODE
            ORDER BY LastModifiedDate DESC
            LIMIT 50
        ];
    }

    
    @AuraEnabled
    public static SlotSuggestion suggestEarliestSlot(Integer durationMinutes, DateTime earliestStart) {
        Integer[] hours = workshopHours();
        Integer minutesPerDay = (hours[1] - hours[0]) * 60;
        if (durationMinutes == null || durationMinutes <= 0 || durationMinutes > minutesPerDay) {
            throw auraError('Duration must be between 1 and ' + minutesPerDay + ' minutes.');
        }

        DateTime fromTime = (earliestStart == null || earliestStart < DateTime.now())
                            ? DateTime.now() : earliestStart;
        fromTime = roundUpToStep(fromTime);

        List<vm_Service_Bay__c> bays = [
            SELECT Id, Name FROM vm_Service_Bay__c
            WHERE vm_Active__c = true
            WITH USER_MODE
            ORDER BY Name
        ];
        if (bays.isEmpty()) {
            throw auraError('There are no active service bays.');
        }

       
        Map<Id, List<vm_Maintenance_Job__c>> busyByBay = new Map<Id, List<vm_Maintenance_Job__c>>();
        for (vm_Service_Bay__c bay : bays) {
            busyByBay.put(bay.Id, new List<vm_Maintenance_Job__c>());
        }
        DateTime horizonEnd = fromTime.addDays(SEARCH_DAYS + 1);
        for (vm_Maintenance_Job__c j : new FleetSystemContext().jobsInBays(
                busyByBay.keySet(), fromTime, horizonEnd, new Set<Id>())) {
            busyByBay.get(j.vm_Service_Bay__c).add(j); // already sorted by start time
        }

       
        for (Integer d = 0; d < SEARCH_DAYS; d++) {
            Date current     = fromTime.date().addDays(d);
            DateTime opening = DateTime.newInstance(current, Time.newInstance(hours[0], 0, 0, 0));
            DateTime closing = DateTime.newInstance(current, Time.newInstance(hours[1], 0, 0, 0));
            DateTime dayFrom = fromTime > opening ? fromTime : opening;

            SlotSuggestion best;
            for (vm_Service_Bay__c bay : bays) {
                DateTime candidate = firstFreeStart(busyByBay.get(bay.Id), dayFrom, durationMinutes);
                Boolean fitsInDay = candidate.addMinutes(durationMinutes) <= closing;
                if (fitsInDay && (best == null || candidate < best.startTime)) {
                    best = new SlotSuggestion();
                    best.bayId     = bay.Id;
                    best.bayName   = bay.Name;
                    best.startTime = candidate;
                    best.endTime   = candidate.addMinutes(durationMinutes);
                }
            }
            if (best != null) {
                return best;
            }
        }
        throw auraError('No free slot found in the next ' + SEARCH_DAYS + ' days.');
    }


    @TestVisible
    private static DateTime firstFreeStart(List<vm_Maintenance_Job__c> jobs, DateTime candidate,
                                           Integer durationMinutes) { // [10-10:30 , 11-12] , 11 , 60
        for (vm_Maintenance_Job__c j : jobs) {  
            if (j.vm_Scheduled_End__c <= candidate) { //10:30 <= 11 , back to loop , 12<=11 ->no
                continue;                               
            }
            if (j.vm_Scheduled_Start__c >= candidate.addMinutes(durationMinutes)) { // 11>= 11+1=12 , break no execute
                break;                                  
            }
            candidate = j.vm_Scheduled_End__c;// 12          
        }
        return candidate;
    }

    //done
    private static Integer[] workshopHours() {
        vm_Fleet_Setting__mdt d = vm_Fleet_Setting__mdt.getInstance('Default');
        Integer open  = (d != null && d.vm_Workshop_Open_Hour__c != null)
                        ? d.vm_Workshop_Open_Hour__c.intValue() : DEFAULT_OPEN_HOUR;
        Integer close = (d != null && d.vm_Workshop_Close_Hour__c != null)
                        ? d.vm_Workshop_Close_Hour__c.intValue() : DEFAULT_CLOSE_HOUR;
        return new Integer[]{ open, close };
    }

    private static Decimal hoursSince(DateTime dayStart, DateTime value) {
        return Decimal.valueOf(value.getTime() - dayStart.getTime()).divide(3600000, 2);
    }

    //10:22:15
    private static DateTime roundUpToStep(DateTime dt) {
        DateTime trimmed = DateTime.newInstance(dt.date(), Time.newInstance(dt.hour(), dt.minute(), 0, 0));//10:22:00
        if (trimmed < dt) { // 10:22:00 < 10:22:15
            trimmed = trimmed.addMinutes(1); // 10:23:00
        }
        Integer remainder = Math.mod(trimmed.minute(), SLOT_STEP_MINUTES); //mod(23,15) =7
        return remainder == 0 ? trimmed : trimmed.addMinutes(SLOT_STEP_MINUTES - remainder); // 15-7=8
    }

    private static String messageOf(Exception e) {
        return (e instanceof DmlException) ? ((DmlException) e).getDmlMessage(0) : e.getMessage();
    }

   //error
    private static AuraHandledException auraError(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}