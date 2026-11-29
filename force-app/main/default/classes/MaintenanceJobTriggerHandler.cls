public with sharing class MaintenanceJobTriggerHandler {

    public static final String STATUS_COMPLETED = 'Completed';
    public static final String STATUS_CANCELLED = 'Cancelled';

    
    public static void run(System.TriggerOperation op,
                           List<vm_Maintenance_Job__c> newList,
                           Map<Id, vm_Maintenance_Job__c> oldMap) {
        switch on op {
            when BEFORE_INSERT {
                checkBayOverlap(newList, null);
            }
            when BEFORE_UPDATE {
                blockReopeningCompletedJobs(newList, oldMap);
                checkBayOverlap(newList, oldMap);
            }
            when AFTER_UPDATE {
                handleStatusChanges(newList, oldMap);
            }
            when BEFORE_DELETE {
                blockDeletingJobsWithReservedParts(oldMap.values());
            }
        }
    }

 
    public static void checkBayOverlap(List<vm_Maintenance_Job__c> newJobs,
                                       Map<Id, vm_Maintenance_Job__c> oldMap) {
        List<vm_Maintenance_Job__c> toCheck = new List<vm_Maintenance_Job__c>();
        Set<Id> bayIds = new Set<Id>();
        Set<Id> ownIds = new Set<Id>();
        DateTime minStart;
        DateTime maxEnd;

        
        for (vm_Maintenance_Job__c job : newJobs) {
            if (!needsOverlapCheck(job, oldMap)) {
                continue;
            }
            toCheck.add(job);
            bayIds.add(job.vm_Service_Bay__c);
            if (job.Id != null) {
                ownIds.add(job.Id); 
            }
            if (minStart == null || job.vm_Scheduled_Start__c < minStart) {
                minStart = job.vm_Scheduled_Start__c;
            }
            if (maxEnd == null || job.vm_Scheduled_End__c > maxEnd) {
                maxEnd = job.vm_Scheduled_End__c;
            }
        }
        if (toCheck.isEmpty()) {
            return;
        }

      
        List<vm_Maintenance_Job__c> existing =
            new FleetSystemContext().jobsInBays(bayIds, minStart, maxEnd, ownIds);
        Map<Id, List<vm_Maintenance_Job__c>> existingByBay = groupByBay(existing);

      
        Map<Id, List<vm_Maintenance_Job__c>> acceptedByBay = new Map<Id, List<vm_Maintenance_Job__c>>();
        for (vm_Maintenance_Job__c job : toCheck) {
            Id bayId = job.vm_Service_Bay__c;

            vm_Maintenance_Job__c clash = findOverlap(job, existingByBay.get(bayId));
            if (clash != null) {
                job.addError('This bay is already booked from '
                    + clash.vm_Scheduled_Start__c.format('dd MMM HH:mm') + ' to '
                    + clash.vm_Scheduled_End__c.format('dd MMM HH:mm')
                    + ' (' + clash.Name + ').');
                continue;
            }

            clash = findOverlap(job, acceptedByBay.get(bayId));
            if (clash != null) {
                job.addError('This job overlaps another job for the same bay in this save.');
                continue;
            }

            if (!acceptedByBay.containsKey(bayId)) {
                acceptedByBay.put(bayId, new List<vm_Maintenance_Job__c>());
            }
            acceptedByBay.get(bayId).add(job);
        }
    }

  
    private static Boolean needsOverlapCheck(vm_Maintenance_Job__c job,
                                             Map<Id, vm_Maintenance_Job__c> oldMap) {
        if (job.vm_Service_Bay__c == null
            || job.vm_Scheduled_Start__c == null
            || job.vm_Scheduled_End__c == null
            || job.vm_Status__c == STATUS_CANCELLED) {
            return false;
        }
        if (oldMap == null) {
            return true; 
        }
        vm_Maintenance_Job__c old = oldMap.get(job.Id);
        return job.vm_Service_Bay__c     != old.vm_Service_Bay__c
            || job.vm_Scheduled_Start__c != old.vm_Scheduled_Start__c
            || job.vm_Scheduled_End__c   != old.vm_Scheduled_End__c
            || job.vm_Status__c          != old.vm_Status__c;
    }

    
    private static vm_Maintenance_Job__c findOverlap(vm_Maintenance_Job__c job,
                                                     List<vm_Maintenance_Job__c> others) {
        if (others == null) {
            return null;
        }
        for (vm_Maintenance_Job__c other : others) {
            if (job.vm_Scheduled_Start__c < other.vm_Scheduled_End__c
                && job.vm_Scheduled_End__c > other.vm_Scheduled_Start__c) {
                return other;
            }
        }
        return null;
    }

    private static Map<Id, List<vm_Maintenance_Job__c>> groupByBay(List<vm_Maintenance_Job__c> jobs) {
        Map<Id, List<vm_Maintenance_Job__c>> result = new Map<Id, List<vm_Maintenance_Job__c>>();
        for (vm_Maintenance_Job__c j : jobs) {
            if (!result.containsKey(j.vm_Service_Bay__c)) {
                result.put(j.vm_Service_Bay__c, new List<vm_Maintenance_Job__c>());
            }
            result.get(j.vm_Service_Bay__c).add(j);
        }
        return result;
    }

  
    public static void blockReopeningCompletedJobs(List<vm_Maintenance_Job__c> newJobs,
                                                   Map<Id, vm_Maintenance_Job__c> oldMap) {
        for (vm_Maintenance_Job__c job : newJobs) {
            vm_Maintenance_Job__c old = oldMap.get(job.Id);
            if (old.vm_Status__c == STATUS_COMPLETED && job.vm_Status__c != STATUS_COMPLETED) {
                job.addError('A completed job cannot be reopened or cancelled.');
            }
        }
    }

 
    public static void handleStatusChanges(List<vm_Maintenance_Job__c> newJobs,
                                           Map<Id, vm_Maintenance_Job__c> oldMap) {
        Set<Id> completedIds = new Set<Id>();
        Set<Id> cancelledIds = new Set<Id>();
        List<vm_Maintenance_Job__c> completedJobs = new List<vm_Maintenance_Job__c>();

    
        for (vm_Maintenance_Job__c job : newJobs) {
            String oldStatus = oldMap.get(job.Id).vm_Status__c;
            if (job.vm_Status__c == oldStatus) {
                continue;
            }
            if (job.vm_Status__c == STATUS_COMPLETED) {
                completedIds.add(job.Id);
                completedJobs.add(job);
            } else if (job.vm_Status__c == STATUS_CANCELLED) {
                cancelledIds.add(job.Id);
            }
        }
        if (completedIds.isEmpty() && cancelledIds.isEmpty()) {
            return;
        }

        
        Set<Id> allJobIds = new Set<Id>(completedIds);
        allJobIds.addAll(cancelledIds);

        Map<Id, Decimal> consumeByPart = new Map<Id, Decimal>();
        Map<Id, Decimal> releaseByPart = new Map<Id, Decimal>();
        for (vm_Job_Part__c line : [
                SELECT vm_Maintenance_Job__c, vm_Part__c, vm_Quantity__c
                FROM vm_Job_Part__c
                WHERE vm_Maintenance_Job__c IN :allJobIds
                WITH USER_MODE]) {
            Map<Id, Decimal> target = completedIds.contains(line.vm_Maintenance_Job__c)
                                      ? consumeByPart : releaseByPart;
            target.put(line.vm_Part__c, nz(target.get(line.vm_Part__c)) + nz(line.vm_Quantity__c));
        }

       
        Set<Id> partIds = new Set<Id>(consumeByPart.keySet());
        partIds.addAll(releaseByPart.keySet());

        FleetSystemContext ctx = new FleetSystemContext();
        List<vm_Part__c> parts = partIds.isEmpty() ? new List<vm_Part__c>() : ctx.lockParts(partIds);
        for (vm_Part__c p : parts) {
            Decimal consume = nz(consumeByPart.get(p.Id));
            Decimal release = nz(releaseByPart.get(p.Id));
            p.vm_Reserved__c      = Math.max(0, nz(p.vm_Reserved__c) - consume - release);
            p.vm_Stock_On_Hand__c = Math.max(0, nz(p.vm_Stock_On_Hand__c) - consume);
        }

      
        List<vm_Vehicle__c> vehicles = buildVehicleUpdates(completedJobs);

      
        try {
            ctx.updateRecords(parts);
            ctx.updateRecords(vehicles);
        } catch (DmlException e) {
            for (vm_Maintenance_Job__c job : newJobs) {
                if (completedIds.contains(job.Id) || cancelledIds.contains(job.Id)) {
                    job.addError('Could not update stock or vehicle: ' + e.getDmlMessage(0));
                }
            }
        }
    }

    private static List<vm_Vehicle__c> buildVehicleUpdates(List<vm_Maintenance_Job__c> completedJobs) {
        if (completedJobs.isEmpty()) {
            return new List<vm_Vehicle__c>();
        }
        Set<Id> vehicleIds = new Set<Id>();
        for (vm_Maintenance_Job__c job : completedJobs) {
            vehicleIds.add(job.vm_Vehicle__c);
        }
        Map<Id, vm_Vehicle__c> current = new Map<Id, vm_Vehicle__c>([
            SELECT Id, vm_Odometer__c
            FROM vm_Vehicle__c
            WHERE Id IN :vehicleIds
            WITH USER_MODE
        ]);

        Map<Id, vm_Vehicle__c> updates = new Map<Id, vm_Vehicle__c>(); 
        for (vm_Maintenance_Job__c job : completedJobs) {
            vm_Vehicle__c existing = current.get(job.vm_Vehicle__c);
            Decimal km = job.vm_Odometer_At_Service__c != null
                         ? job.vm_Odometer_At_Service__c
                         : (existing != null ? existing.vm_Odometer__c : null);

            vm_Vehicle__c v = new vm_Vehicle__c(
                Id                      = job.vm_Vehicle__c,
                vm_Last_Service_Date__c = Date.today(),
                vm_Service_Due__c       = false
            );
            if (km != null) {
                v.vm_Last_Service_Km__c = km;
                v.vm_Odometer__c        = km;
            }
            updates.put(v.Id, v);
        }
        return updates.values();
    }

    
    public static void blockDeletingJobsWithReservedParts(List<vm_Maintenance_Job__c> oldJobs) {
        Set<Id> openJobIds = new Set<Id>();
        for (vm_Maintenance_Job__c job : oldJobs) {
            if (job.vm_Status__c != STATUS_COMPLETED && job.vm_Status__c != STATUS_CANCELLED) {
                openJobIds.add(job.Id);
            }
        }
        if (openJobIds.isEmpty()) {
            return;
        }
        Set<Id> jobsWithParts = new Set<Id>();
        for (vm_Job_Part__c jp : [
                SELECT vm_Maintenance_Job__c
                FROM vm_Job_Part__c
                WHERE vm_Maintenance_Job__c IN :openJobIds
                WITH USER_MODE]) {
            jobsWithParts.add(jp.vm_Maintenance_Job__c);
        }
        for (vm_Maintenance_Job__c job : oldJobs) {
            if (jobsWithParts.contains(job.Id)) {
                job.addError('Cancel this job before deleting it, so its reserved parts are released.');
            }
        }
    }

   
    private static Decimal nz(Decimal value) {
        return value == null ? 0 : value;
    }
}