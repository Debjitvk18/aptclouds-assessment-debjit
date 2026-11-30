import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { publish, MessageContext } from 'lightning/messageService';
import JOB_COMPLETED from '@salesforce/messageChannel/JobCompleted__c';
import getJobDetail from '@salesforce/apex/WorkshopPlannerController.getJobDetail';
import searchParts from '@salesforce/apex/WorkshopPlannerController.searchParts';
import addPartToJob from '@salesforce/apex/WorkshopPlannerController.addPartToJob';
import completeJob from '@salesforce/apex/WorkshopPlannerController.completeJob';
import suggestEarliestSlot from '@salesforce/apex/WorkshopPlannerController.suggestEarliestSlot';
import bookJobForVehicle from '@salesforce/apex/WorkshopPlannerController.bookJobForVehicle';
import { reduceError } from 'c/plannerUtils';

const CLOSED_STATUSES = ['Completed', 'Cancelled'];
const LINE_COLUMNS = [
    { label: 'Part', fieldName: 'partName' },
    { label: 'SKU', fieldName: 'sku' },
    { label: 'Qty', fieldName: 'qty', type: 'number', initialWidth: 70 },
    { label: 'Line cost', fieldName: 'lineCost', type: 'currency' }
];

export default class JobPanel extends LightningElement {
    @api vehicleId;
    @api selectedDate;

    @wire(MessageContext) messageContext;

    columns = LINE_COLUMNS;
    detail;
    detailError;
    wiredDetail;
    parts = [];
    partsError;
    wiredParts;
    searchTerm = '';
    selectedPartId;
    quantity = 1;
    odometer;
    durationMinutes = 60;
    suggestion;
    isWorking = false;
    searchTimeout;
    _jobId;

   
    @api
    get jobId() {
        return this._jobId;
    }
    set jobId(value) {
        if (value !== this._jobId) {
            this._jobId = value;
            this.detail = undefined;
            this.detailError = undefined;
            this.odometer = undefined;
        }
    }

    
    @wire(getJobDetail, { jobId: '$jobId' })
    wiredJob(result) {
        this.wiredDetail = result;
        if (result.data) {
            this.detail = result.data;
            this.detailError = undefined;
        } else if (result.error) {
            this.detail = undefined;
            this.detailError = reduceError(result.error);
        }
    }

    @wire(searchParts, { searchTerm: '$searchTerm' })
    wiredPartList(result) {
        this.wiredParts = result;
        if (result.data) {
            this.parts = result.data;
            this.partsError = undefined;
            // console.log(data)
        } else if (result.error) {
            this.parts = [];
            this.partsError = reduceError(result.error);
        }
    }

  
    get hasJob() { return !!this.jobId; }
    get canPlan() { return !!this.vehicleId; }
    get job() { return this.detail ? this.detail.job : undefined; }
    get vehicleName() { return this.job && this.job.vm_Vehicle__r ? this.job.vm_Vehicle__r.Name : ''; }
    get bayName() { return this.job && this.job.vm_Service_Bay__r ? this.job.vm_Service_Bay__r.Name : 'Not assigned'; }
    get isClosed() { return !!this.job && CLOSED_STATUSES.includes(this.job.vm_Status__c); }

    get lines() {
        if (!this.detail) {
            return [];
        }
        return this.detail.lines.map((l) => ({
            id: l.Id,
            partName: l.vm_Part__r ? l.vm_Part__r.Name : '',
            sku: l.vm_Part__r ? l.vm_Part__r.vm_SKU__c : '',
            qty: l.vm_Quantity__c,
            lineCost: l.vm_Line_Cost__c
        }));
    }
    get hasLines() { return this.lines.length > 0; }

    get partOptions() {
        return this.parts.map((p) => ({
            label: `${p.Name} (${p.vm_SKU__c}) · Available: ${p.vm_Available__c == null ? 0 : p.vm_Available__c}`,
            value: p.Id
        }));
    }
    get selectedPart() { return this.parts.find((p) => p.Id === this.selectedPartId); }
    get selectedPartAvailable() { return this.selectedPart ? (this.selectedPart.vm_Available__c || 0) : 0; }
    get availabilityClass() {
        return this.selectedPartAvailable >= (this.quantity || 0) ? 'slds-text-color_success' : 'slds-text-color_error';
    }
    get addDisabled() {
        return this.isWorking || this.isClosed || !this.selectedPartId || !(this.quantity > 0);
    }
    get completeDisabled() { return this.isWorking || this.isClosed; }

    
    // handleSearch(event) {
    //     const value = event.target.value || '';
    //     clearTimeout(this.searchTimeout);
    //     this.searchTimeout = setTimeout(() => {
    //         this.searchTerm = value;
    //     }, 300);
    // }
    handlePartChange(event) { this.selectedPartId = event.detail.value; }
    handleQuantity(event) { this.quantity = parseInt(event.target.value, 10); }
    handleOdometer(event) { this.odometer = event.target.value ? Number(event.target.value) : undefined; }
    handleDuration(event) { this.durationMinutes = parseInt(event.target.value, 10); }


    async handleAddPart() {
        this.isWorking = true;
        try {
            await addPartToJob({ jobId: this.jobId, partId: this.selectedPartId, quantity: this.quantity });
            this.toast('Part added', 'Stock has been reserved for this job.', 'success');
            this.quantity = 1;
            await Promise.all([refreshApex(this.wiredDetail), refreshApex(this.wiredParts)]);
            this.notifyChanged();
        } catch (error) {
            this.toast('Could not add part', reduceError(error), 'error');
        } finally {
            this.isWorking = false;
        }
    }

    async handleComplete() {
        this.isWorking = true;
        try {
            const vehicleId = await completeJob({ jobId: this.jobId, odometerAtService: this.odometer });
           
            publish(this.messageContext, JOB_COMPLETED, { vehicleId, jobId: this.jobId });
            this.toast('Job completed', 'Stock consumed and the vehicle service history updated.', 'success');
            await Promise.all([refreshApex(this.wiredDetail), refreshApex(this.wiredParts)]);
            this.notifyChanged();
        } catch (error) {
            this.toast('Could not complete job', reduceError(error), 'error');
        } finally {
            this.isWorking = false;
        }
    }

   
    async handleSuggest() {
        this.isWorking = true;
        this.suggestion = undefined;
        try {
            this.suggestion = await suggestEarliestSlot({
                durationMinutes: this.durationMinutes,
                earliestStart: this.selectedDate ? new Date(this.selectedDate + 'T00:00:00').toISOString() : null
            });
        } catch (error) {
            this.toast('No slot found', reduceError(error), 'error');
        } finally {
            this.isWorking = false;
        }
    }

    async handleBook() {
        this.isWorking = true;
        try {
            const bookedId = await bookJobForVehicle({
                vehicleId: this.vehicleId,
                bayId: this.suggestion.bayId,
                startTime: this.suggestion.startTime,
                endTime: this.suggestion.endTime
            });
            this.toast('Job booked', `${this.suggestion.bayName} is reserved for this vehicle.`, 'success');
            const day = toLocalDate(this.suggestion.startTime);
            this.suggestion = undefined;
            this.notifyChanged(bookedId, day);
        } catch (error) {
            this.toast('Could not book slot', reduceError(error), 'error');
        } finally {
            this.isWorking = false;
        }
    }

    notifyChanged(jobId, day) {
        this.dispatchEvent(new CustomEvent('jobchanged', {
            detail: { jobId: jobId || this.jobId, day }
        }));
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}

function toLocalDate(isoString) {
    const d = new Date(isoString);
    const pad = (n) => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}