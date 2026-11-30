# Vechicle Maintenance 

# About the Project : 

A delivery company has a fleet of vans, trucks and motorbikes, and every vehicle needs servicing regularly. The workshop has a few service bays and a store of spare parts.

Before this app, the workshop had three everyday problems:
- nobody could easily tell which vehicles were due for service,
- two vehicles could get booked into the same bay at the same time,
- parts were promised to a job and then turned out to be out of stock.

This Salesforce app fixes those three problems. It tracks every vehicle, plans services, books bays without clashes, reserves parts for each job, and warns the manager when a part is running low.

All my objects, fields and settings start with 'vm_', so they are easy to tell apart from standard Salesforce items.

## How the project works 

1. A vehicle is added. Someone types in the vehicle's VIN (the 17-character number every vehicle has). Salesforce looks the VIN up on the free NHTSA website and fills in the make, model and year by itself. If the VIN is wrong, the vehicle is marked Invalid and the problem is saved in the error log.

2. Every night at 2 AM, the system checks which vehicles are due. Each vehicle type has its own rule. A van, for example, is due every 10,000 km or every 180 days, whichever comes first. For every vehicle that is due, the system creates a Draft maintenance job and ticks Service Due. The Fleet Manager gets a summary email.

3. The Fleet Manager books the job. On the Workshop Planner screen, they pick the vehicle and the system suggests the earliest free bay and time. They book it, and the job becomes Scheduled. If someone tries to put a job into a bay that is already busy at that time, Salesforce blocks it.

4. The mechanic adds parts. Each part added to the job is reserved from stock. If there isn't enough left, Salesforce refuses and shows a message.

5. The job is completed. The reserved parts are taken out of stock for good, and the vehicle's last service date and km are updated. The vehicle's service history refreshes automatically.

6. Stock runs low. When a part's stock drops to or below its reorder level, the Fleet Manager gets a bell notification and areorder Task.

7. A job is cancelled. Any parts it had reserved go back into stock.



## Objects I created

Vehicle (vm_Vehicle__c):

One record per vehicle in the fleet.

| Field | Type | What it's for |
|---|---|---|
| VIN | Text (17), unique | The vehicle's identification number |
| Make, Model | Text | Filled in automatically from the VIN |
| Year | Number | Filled in automatically from the VIN |
| Vehicle Type | Picklist: Van, Truck, Motorbike | Decides how often it needs a service |
| Odometer | Number | Current km reading |
| Last Service Date | Date | When it was last serviced |
| Last Service Km | Number | Km reading at the last service |
| VIN Status | Picklist: Pending, Valid, Invalid | Result of the VIN lookup |
| Service Due | Checkbox | Ticked by the nightly check |

Part (vm_Part__c):

One record per item in the parts store.

| Field | Type | What it's for |
|---|---|---|
| SKU | Text, unique | Part code |
| Stock On Hand | Number | How many are physically in the store |
| Reserved | Number | How many are promised to open jobs |
| Available | Formula | Stock On Hand − Reserved |
| Reorder Level | Number | Below this we need to reorder |
| Unit Cost | Currency | Price of one unit |
| Reorder Flag | Checkbox | Ticked by the nightly check when stock is low |

Service Bay (vm_Service_Bay__c)
One record per bay in the workshop, with an Active checkbox.

Maintenance Job (vm_Maintenance_Job__c) :

The main record: one service visit for one vehicle.

| Field | Type | What it's for |
|---|---|---|
| Job Number | Auto number (JOB-0001) | Name of the job |
| Vehicle | Lookup to Vehicle | Which vehicle is being serviced |
| Service Bay | Lookup to Service Bay | Which bay it's booked in (empty for drafts) |
| Scheduled Start / End | Date/Time | Booking time |
| Type | Picklist: Routine Service, Repair, Inspection | Kind of job |
| Status | Picklist: Draft, Scheduled, In Progress, Completed, Cancelled | Where the job is |
| Odometer at Service | Number | Km reading when the job is done |
| Total Parts Cost | Roll-up summary | Adds up the cost of all parts on the job |

Job Part (vm_Job_Part__c):
Links a job to a part, with a quantity. One job can use many parts, and one part can be used on many jobs, so this is the junction object.

| Field | Type | What it's for |
|---|---|---|
| Maintenance Job | Master-detail | The job (deleting the job deletes its lines) |
| Part | Lookup to Part | Which part is used |
| Quantity | Number | How many |
| Unit Cost | Currency | Copied from the part when the line is added |
| Line Cost | Formula | Quantity × Unit Cost |

Error Log (vm_Error_Log__c):

Anything that fails (the VIN lookup, the nightly check, the reorder flow) writes a record here: where it happened, the error message and the record involved. This way, nothing fails silently.


## Other things I set up:

Custom Metadata: Fleet Setting (vm_Fleet_Setting__mdt) :
The business numbers live here, so they can be changed without touching code.

| Record | Km interval | Day interval | Other |
|---|---|---|---|
| Van | 10,000 | 180 | |
| Truck | 15,000 | 120 | |
| Motorbike | 5,000 | 90 | |
| Default | | | Workshop open 9:00, close 18:00; Fleet Manager's username |


## Validation rules :
- A job's end time must be after its start time.
- A job needs a bay, start and end time unless it is still a Draft.
- A Job Part quantity must be more than 0.
- A VIN must be exactly 17 characters.

## Who can see and do what :
- Maintenance Jobs are Private: by default, people only see their own jobs.
- A sharing rule shares every job that is not a Draft with the Mechanics public group, with Read/Write access. Drafts stay with the Fleet Manager while they are being planned.
- Permission set Fleet Manager: full access to everything.
- Permission set Mechanic: can view vehicles, parts and bays; can edit jobs; can add parts to jobs. Mechanics can't create jobs or change stock levels themselves.

## Assumptions I made :

1. Low stock means Stock On Hand. The reorder alert compares the physical stock with the reorder level. Reserved parts are still in the store, so they still count.
2. Back-to-back bookings are fine. A job ending at 12:00 and the next one starting at 12:00 in the same bay is not a clash.
3. Cancelled jobs free the bay. A cancelled job doesn't block anyone.
4. A completed job is final. It can't be reopened or cancelled, and its parts can't be changed. Otherwise stock could be taken out twice.
5. A job holding parts can't be deleted. It has to be cancelled first, so the reserved parts go back to stock.
6. Last service details come from the job. The last service date is the day the job is completed. The last service km is the "Odometer at Service" on the job, or the vehicle's current odometer if that was left empty.
7. Never serviced means due. A vehicle with no last service date is treated as due.
8. The batch doesn't create duplicates. If a vehicle already has a Draft, Scheduled or In Progress job, the nightly check skips it.
9. Fleet Managers plan, mechanics do the work. Only Fleet Managers create and schedule jobs. Mechanics add parts and complete jobs they have access to.
10. The Fleet Manager comes from Custom Metadata. They are found by the username saved there. If that user can't be found, the reorder Task goes to the Part's owner instead.
11. A VIN is valid only when NHTSA says "0". Any error code from NHTSA means Invalid. If the website itself can't be reached, the vehicle stays Pending, and changing the VIN tries again.
12. The workshop keeps the same hours every day (9:00–18:00), weekends included. Holidays are not considered.
13. Slot suggestions look 14 days ahead and start on the next quarter hour, e.g. 10:15 or 10:30.
14. Workshop Planner LWC Interface

The Workshop Planner will be implemented as a custom Lightning Web Component (LWC) with the following functionality:

- Display a list of available vehicles.
- Display an interactive workshop bay map showing all service bays.
- Show the availability and booking status of each bay and its time slots.
- Allow Fleet Managers to view available slots and select a suitable bay and time.
- Provide slot booking functionality directly within the LWC.
- The component will suggest the earliest available bay and time based on existing bookings and workshop operating hours.
- The booking functionality will respect the existing bay clash detection logic to prevent overlapping reservations.

## Which  Automation Fire when :

1. Saving or editing a vehicle:
The vehicle VIN is labelled as Pending. A background process then searches for the VIN on the NHTSA website. A number of seconds later the system will insert details of the vehicle’s manufacturer, model and year. The VIN is then updated to Valid. Should the VIN be incorrect, it will be labelled as Invalid and an error will be added to the error log.

2. Creating or re-booking a maintenance job :
Salesforce will check to see if the relevant bay is free at the chosen time. Where it is not, the saving of the job is prevented and details of the conflicting job are provided.

3. Adding a part to a job:
The price of the part is added to the line. The system then checks if sufficient stock is available (stock in hand less stock on order). Provided there is, stock is put on order. Should there not be, addition of the part is prevented. Editing the number of parts affects the amount that is on order. Removal of a part line releases stock.

4. Designating a job as Completed :
Stock held on order for the job is permanently removed. Today is recorded as the most recent date the vehicle was serviced. The latest service km figure is also updated. And the Service Due box is deselected. Once a job is completed it cannot then be edited or re-opened.

5. Canceling a job :
Stock on order for that job is released back into stock.

6. Attempting to remove a job which still has stock on order for it:
This is prevented. Before a job can be deleted it must first be cancelled. This ensures stock on order is not indefinitely retained.

7. Where stock of a part reaches, or falls under, its re-order point:
An automated workflow generates a re-order task for the Fleet Manager and notifies them with a bell icon. Again, this is only activated once stock passes the re-order point – not on each subsequent save. Should issues occur, these are added to the error log.

8. At 2am each night :
A batch process analyses all vehicles. For those which should be serviced (either based on km or days elapsed since their last service, depending on the vehicle type), a Draft maintenance job is produced and the Service Due box is selected. However, if an active job already exists for the vehicle, neither of these actions will happen. In addition, items of stock which are at, or below, their re-order point are highlighted. The Fleet Manager is then emailed with a brief report concerning these.



Gaps : 
1. Vechical can book twice though it is already schedule.
2. Planner always picks maintainace job's  date time by itself.
3. Planner pick the bay itself.

## Demo Video Link : 
  https://drive.google.com/file/d/1e0V1OOEM2dbNong2X3VbxjN_ueHfmrLD/view?usp=drive_link