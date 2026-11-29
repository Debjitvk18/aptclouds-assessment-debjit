public with sharing class ErrorLogger {

    //method overloading    
    public static void log(String source, Exception e, Id recordId, String logType) {
        logAll(new List<vm_Error_Log__c>{
            build(source, e.getMessage(), e.getStackTraceString(), recordId, logType)
        });
    }

   
    public static void log(String source, String message, Id recordId, String logType) {
        logAll(new List<vm_Error_Log__c>{
            build(source, message, null, recordId, logType)
        });
    }

    public static vm_Error_Log__c build(String source, String message, String stackTrace,
                                        Id recordId, String logType) {
        return new vm_Error_Log__c(
            vm_Source__c      = source,
            vm_Message__c     = message,
            vm_Stack_Trace__c = stackTrace,
            vm_Record_Id__c   = recordId,
            vm_Log_Type__c    = logType
        );
    }

    // insert the log in DB
    public static void logAll(List<vm_Error_Log__c> logs) {
        if (logs == null || logs.isEmpty()) {
            return;
        }
        
        Database.insert(logs, false);
    }
}