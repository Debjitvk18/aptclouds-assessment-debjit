public with sharing class JobPartTriggerHandler {

    private static final Set<String> CLOSED_STATUSES = new Set<String>{
        MaintenanceJobTriggerHandler.STATUS_COMPLETED,
        MaintenanceJobTriggerHandler.STATUS_CANCELLED
    };

   
    public static void run(System.TriggerOperation op,
                           List<vm_Job_Part__c> newList,
                           Map<Id, vm_Job_Part__c> oldMap) {
        switch on op {
            when BEFORE_INSERT {
                blockClosedJobs(newList);
                copyUnitCost(newList, null);
                validateStock(newList, null);
            }
            when BEFORE_UPDATE {
                blockClosedJobs(newList);
                copyUnitCost(newList, oldMap);
                validateStock(newList, oldMap);
            }
            when AFTER_INSERT, AFTER_UPDATE {
                applyToReserved(stockChangeByPart(newList, oldMap));
            }
            when BEFORE_DELETE {
                blockClosedJobs(oldMap.values());
            }
            when AFTER_DELETE {
                applyToReserved(releaseByPart(oldMap.values()));
            }
        }
    }

    
    private static void blockClosedJobs(List<vm_Job_Part__c> lines) {
        Set<Id> jobIds = new Set<Id>();
        for (vm_Job_Part__c line : lines) {
            jobIds.add(line.vm_Maintenance_Job__c);
        }
        Map<Id, vm_Maintenance_Job__c> jobs = new FleetSystemContext().jobStatuses(jobIds);
        for (vm_Job_Part__c line : lines) {
            vm_Maintenance_Job__c job = jobs.get(line.vm_Maintenance_Job__c);
            if (job != null && CLOSED_STATUSES.contains(job.vm_Status__c)) {
                line.addError('Parts cannot be changed on a Completed or Cancelled job.');
            }
        }
    }

    //via look up reationship get the unit cost from the PART AND GET THAT INTO THE JOB PART
    private static void copyUnitCost(List<vm_Job_Part__c> lines, Map<Id, vm_Job_Part__c> oldMap) {
        Set<Id> partIds = new Set<Id>();
        for (vm_Job_Part__c line : lines) {
            Boolean partChanged = oldMap == null || oldMap.get(line.Id).vm_Part__c != line.vm_Part__c;
            if (line.vm_Part__c != null && partChanged) {
                partIds.add(line.vm_Part__c);
            }
        }
        if (partIds.isEmpty()) {
            return;
        }
        Map<Id, vm_Part__c> parts = new Map<Id, vm_Part__c>(new FleetSystemContext().lockParts(partIds));
        for (vm_Job_Part__c line : lines) {
            vm_Part__c p = parts.get(line.vm_Part__c);
            if (p != null && partIds.contains(p.Id)) {
                line.vm_Unit_Cost__c = p.vm_Unit_Cost__c;
            }
        }
    }

    private static void validateStock(List<vm_Job_Part__c> lines, Map<Id, vm_Job_Part__c> oldMap) {
        Map<Id, Decimal> changeByPart = stockChangeByPart(lines, oldMap);

        // Only parts whose reservation is going UP need checking
        Set<Id> increasing = new Set<Id>();
        for (Id partId : changeByPart.keySet()) {
            if (changeByPart.get(partId) > 0) {
                increasing.add(partId);
            }
        }
        if (increasing.isEmpty()) {
            return;
        }

        Map<Id, vm_Part__c> parts = new Map<Id, vm_Part__c>(new FleetSystemContext().lockParts(increasing));
        Map<Id, Decimal> shortParts = new Map<Id, Decimal>(); // partId -> available
        for (Id partId : increasing) {
            vm_Part__c p = parts.get(partId);
            if (p == null) {
                continue;
            }
            Decimal available = nz(p.vm_Stock_On_Hand__c) - nz(p.vm_Reserved__c);
            if (changeByPart.get(partId) > available) {
                shortParts.put(partId, available);
            }
        }

        for (vm_Job_Part__c line : lines) {
            if (!line.hasErrors() && shortParts.containsKey(line.vm_Part__c)) {
                line.addError('Not enough stock for ' + parts.get(line.vm_Part__c).Name
                    + ': requested ' + changeByPart.get(line.vm_Part__c)
                    + ', available ' + shortParts.get(line.vm_Part__c) + '.');
            }
        }
    }

    private static void applyToReserved(Map<Id, Decimal> changeByPart) {
        if (changeByPart.isEmpty()) {
            return;
        }
        FleetSystemContext ctx = new FleetSystemContext();
        List<vm_Part__c> parts = ctx.lockParts(changeByPart.keySet());
        for (vm_Part__c p : parts) {
            p.vm_Reserved__c = Math.max(0, nz(p.vm_Reserved__c) + changeByPart.get(p.Id));
        }
        ctx.updateRecords(parts);
    }

    private static Map<Id, Decimal> stockChangeByPart(List<vm_Job_Part__c> lines,
                                                      Map<Id, vm_Job_Part__c> oldMap) {
        Map<Id, Decimal> change = new Map<Id, Decimal>();
        for (vm_Job_Part__c line : lines) {
            if (line.hasErrors()) {
                continue;
            }
            Decimal newQty = nz(line.vm_Quantity__c);
            if (oldMap == null) {
                addTo(change, line.vm_Part__c, newQty);
                continue;
            }
            vm_Job_Part__c old = oldMap.get(line.Id);
            if (old.vm_Part__c == line.vm_Part__c) {
                addTo(change, line.vm_Part__c, newQty - nz(old.vm_Quantity__c));
            } else {
                addTo(change, line.vm_Part__c, newQty);
                addTo(change, old.vm_Part__c, -nz(old.vm_Quantity__c));
            }
        }
        return change;
    }

    private static Map<Id, Decimal> releaseByPart(List<vm_Job_Part__c> deletedLines) {
        Map<Id, Decimal> change = new Map<Id, Decimal>();
        for (vm_Job_Part__c line : deletedLines) {
            addTo(change, line.vm_Part__c, -nz(line.vm_Quantity__c));
        }
        return change;
    }

    private static void addTo(Map<Id, Decimal> m, Id partId, Decimal qty) {
        if (partId == null || qty == 0) {
            return;
        }
        m.put(partId, nz(m.get(partId)) + qty);
    }

    private static Decimal nz(Decimal value) {
        return value == null ? 0 : value;
    }
}