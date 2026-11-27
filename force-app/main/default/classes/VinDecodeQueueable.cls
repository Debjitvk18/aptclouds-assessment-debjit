public with sharing class VinDecodeQueueable implements Queueable, Database.AllowsCallouts {

    public static final Integer MAX_CALLOUTS_PER_JOB = 50; 
    private static final String SOURCE = 'VinDecodeQueueable';
    private static final String ENDPOINT = 'callout:NHTSA_VPIC/api/vehicles/DecodeVinValues/';

    private final List<Id> vehicleIds;

    public VinDecodeQueueable(List<Id> vehicleIds) {
        this.vehicleIds = vehicleIds;
    }

    public void execute(QueueableContext context) {
       
        List<Id> currentIds = new List<Id>();
        List<Id> remainingIds = new List<Id>();
        for (Integer i = 0; i < vehicleIds.size(); i++) {
            if (i < MAX_CALLOUTS_PER_JOB) {
                currentIds.add(vehicleIds[i]);
            } else {
                remainingIds.add(vehicleIds[i]);
            }
        }

        List<vm_Vehicle__c> vehicles = [
            SELECT Id, vm_VIN__c
            FROM vm_Vehicle__c
            WHERE Id IN :currentIds
            WITH USER_MODE
        ];

        List<vm_Vehicle__c> updates = new List<vm_Vehicle__c>();
        List<vm_Error_Log__c> logs = new List<vm_Error_Log__c>();

       
        for (vm_Vehicle__c v : vehicles) {
            try {
                VinDecodeResponse parsed = callApi(v.vm_VIN__c);
                VinDecodeResponse.Result r = parsed.first();

                if (parsed.isValid()) {
                    updates.add(new vm_Vehicle__c(
                        Id               = v.Id,
                        vm_Make__c       = trimTo(r.Make, 80),
                        vm_Model__c      = trimTo(r.Model, 80),
                        vm_Year__c       = toYear(r.ModelYear),
                        vm_VIN_Status__c = 'Valid'
                    ));
                } else {
                    updates.add(new vm_Vehicle__c(Id = v.Id, vm_VIN_Status__c = 'Invalid'));
                    logs.add(ErrorLogger.build(SOURCE,
                        'Invalid VIN ' + v.vm_VIN__c + ': ' + (r == null ? 'No result returned' : r.ErrorText),
                        null, v.Id, 'Callout'));
                }
            } catch (Exception e) {
                
                logs.add(ErrorLogger.build(SOURCE, e.getMessage(), e.getStackTraceString(), v.Id, 'Callout'));
            }
        }

        
        if (!updates.isEmpty()) {
            List<Database.SaveResult> results = Database.update(updates, false);
            for (Integer i = 0; i < results.size(); i++) {
                if (!results[i].isSuccess()) {
                    logs.add(ErrorLogger.build(SOURCE,
                        'Vehicle update failed: ' + results[i].getErrors()[0].getMessage(),
                        null, updates[i].Id, 'Callout'));
                }
            }
        }

       
        ErrorLogger.logAll(logs);

      
        if (!remainingIds.isEmpty() && !Test.isRunningTest()) {
            System.enqueueJob(new VinDecodeQueueable(remainingIds));
        }
    }

    private static VinDecodeResponse callApi(String vin) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(ENDPOINT + EncodingUtil.urlEncode(vin, 'UTF-8') + '?format=json');
        req.setMethod('GET');
        req.setTimeout(20000); 

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new FleetException('NHTSA returned HTTP ' + res.getStatusCode() + ' for VIN ' + vin);
        }
        return VinDecodeResponse.parse(res.getBody());
    }

    private static Integer toYear(String value) {
        return (String.isBlank(value) || !value.isNumeric()) ? null : Integer.valueOf(value);
    }

    private static String trimTo(String value, Integer maxLength) {
        return value == null ? null : value.left(maxLength);
    }
}