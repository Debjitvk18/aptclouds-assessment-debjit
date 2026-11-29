public with sharing class ServiceDueScheduler implements Schedulable {

    public static final String JOB_NAME   = 'Fleet Service Due - Nightly';
    public static final String CRON_2AM   = '0 0 2 * * ?';   
    public static final Integer BATCH_SIZE = 200;
   

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new ServiceDueBatch(), BATCH_SIZE);
    }

    public static Id scheduleNightly() {
        return scheduleNightly(JOB_NAME);
    }

    public static Id scheduleNightly(String jobName) {
        return System.schedule(jobName, CRON_2AM, new ServiceDueScheduler());
    }
}