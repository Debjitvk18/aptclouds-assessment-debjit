String run = DateTime.now().format('HHmm');
VehicleTriggerHandler.bypassVinDecode = true;


List<vm_Service_Bay__c> bays = new List<vm_Service_Bay__c>();
for (Integer i = 1; i <= 5; i++) {
    bays.add(new vm_Service_Bay__c(Name = 'Seed Bay ' + i + ' (' + run + ')', vm_Active__c = true));
}
insert bays;

List<String> partNames = new List<String>{
    'Engine Oil 5W-30 (1L)', 'Oil Filter', 'Air Filter', 'Cabin Filter', 'Brake Pad Set (Front)',
    'Brake Pad Set (Rear)', 'Brake Disc', 'Spark Plug', 'Wiper Blade', 'Coolant (1L)',
    'Brake Fluid (500ml)', 'Fuel Filter', 'Timing Belt', 'V-Belt', 'Headlight Bulb',
    'Tail Light Bulb', 'Battery 12V', 'Tyre 195/65 R15', 'Tyre 225/75 R16', 'Clutch Plate',
    'Wheel Bearing', 'Shock Absorber', 'Chain Kit (Motorbike)', 'Bike Brake Shoe', 'Transmission Oil (1L)'
};
List<String> lowStockNames = new List<String>{
    'Radiator Hose', 'Fan Belt Tensioner', 'Fuse Kit', 'Horn', 'Mirror Glass'
};

List<vm_Part__c> parts = new List<vm_Part__c>();
for (Integer i = 0; i < partNames.size(); i++) {
    parts.add(new vm_Part__c(
        Name                = partNames[i],
        vm_SKU__c           = 'SD' + run + '-' + String.valueOf(i + 1).leftPad(3, '0'),
        vm_Stock_On_Hand__c = 300,
        vm_Reserved__c      = 0,
        vm_Reorder_Level__c = 20,
        vm_Unit_Cost__c     = 150 + Math.mod(i * 37, 900)
    ));
}
for (Integer i = 0; i < lowStockNames.size(); i++) {
    
    parts.add(new vm_Part__c(
        Name                = lowStockNames[i],
        vm_SKU__c           = 'SD' + run + '-L' + String.valueOf(i + 1).leftPad(2, '0'),
        vm_Stock_On_Hand__c = 12,
        vm_Reserved__c      = 0,
        vm_Reorder_Level__c = 10,
        vm_Unit_Cost__c     = 250
    ));
}
insert parts;


List<String> types  = new List<String>{ 'Van', 'Truck', 'Motorbike' };
List<String> makes  = new List<String>{ 'Ford', 'Tata', 'Honda' };
List<String> models = new List<String>{ 'Transit', 'Ultra T.7', 'Shine 125' };

List<vm_Vehicle__c> vehicles = new List<vm_Vehicle__c>();
for (Integer i = 0; i < 60; i++) {
    Integer t = Math.mod(i, 3);
    Boolean leaveDue = i >= 45;              // 20,000 km and 200 days since service: due for every type
    Integer odometer = 20000 + i * 1500;
    vehicles.add(new vm_Vehicle__c(
        Name                    = types[t] + ' ' + String.valueOf(i + 1).leftPad(2, '0') + ' (' + run + ')',
        vm_VIN__c               = 'SD' + run + String.valueOf(i + 1).leftPad(11, '0'),   // 2 + 4 + 11 = 17 chars
        vm_Vehicle_Type__c      = types[t],
        vm_Make__c              = makes[t],
        vm_Model__c             = models[t],
        vm_Year__c              = 2019 + Math.mod(i, 6),
        vm_VIN_Status__c        = 'Valid',
        vm_Odometer__c          = odometer,
        vm_Last_Service_Km__c   = leaveDue ? odometer - 20000 : odometer - 1000,
        vm_Last_Service_Date__c = leaveDue ? Date.today().addDays(-200) : Date.today().addDays(-20)
    ));
}
insert vehicles;


List<Integer> slotStartHours = new List<Integer>{ 9, 11, 13, 15 };
List<vm_Maintenance_Job__c> jobs = new List<vm_Maintenance_Job__c>();
Integer k = 0;
for (Integer d = -5; d <= 5; d++) {
    Date day = Date.today().addDays(d);
    for (vm_Service_Bay__c bay : bays) {
        for (Integer h : slotStartHours) {
            DateTime startTime = DateTime.newInstance(day, Time.newInstance(h, 0, 0, 0));
            jobs.add(new vm_Maintenance_Job__c(
                vm_Vehicle__c         = vehicles[Math.mod(k, 45)].Id,
                vm_Service_Bay__c     = bay.Id,
                vm_Scheduled_Start__c = startTime,
                vm_Scheduled_End__c   = startTime.addHours(2),
                vm_Status__c          = 'Scheduled'
            ));
            k++;
        }
    }
}
insert jobs;


List<vm_Job_Part__c> lines = new List<vm_Job_Part__c>();
for (Integer i = 0; i < jobs.size(); i++) {
    lines.add(new vm_Job_Part__c(
        vm_Maintenance_Job__c = jobs[i].Id,
        vm_Part__c            = parts[Math.mod(i, 25)].Id,
        vm_Quantity__c        = Math.mod(i, 3) + 1
    ));
    if (Math.mod(i, 3) == 0) {
        lines.add(new vm_Job_Part__c(
            vm_Maintenance_Job__c = jobs[i].Id,
            vm_Part__c            = parts[Math.mod(i + 7, 25)].Id,
            vm_Quantity__c        = 1
        ));
    }
}

for (Integer i = 0; i < 5; i++) {
    lines.add(new vm_Job_Part__c(
        vm_Maintenance_Job__c = jobs[i].Id,
        vm_Part__c            = parts[25 + i].Id,
        vm_Quantity__c        = 3
    ));
}
insert lines;


List<vm_Maintenance_Job__c> toComplete = new List<vm_Maintenance_Job__c>();
for (Integer i = 0; i < 100; i++) {
    toComplete.add(new vm_Maintenance_Job__c(Id = jobs[i].Id, vm_Status__c = 'Completed'));
}
update toComplete;


List<vm_Maintenance_Job__c> toCancel = new List<vm_Maintenance_Job__c>();
for (Integer i = 210; i < 220; i++) {
    toCancel.add(new vm_Maintenance_Job__c(Id = jobs[i].Id, vm_Status__c = 'Cancelled'));
}
update toCancel;

VehicleTriggerHandler.bypassVinDecode = false;

System.debug(LoggingLevel.ERROR, 'SEED DONE (run ' + run + '): '
    + bays.size() + ' bays, ' + parts.size() + ' parts, ' + vehicles.size() + ' vehicles, '
    + jobs.size() + ' jobs (' + toComplete.size() + ' completed, ' + toCancel.size() + ' cancelled), '
    + lines.size() + ' job parts');