import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { subscribe, unsubscribe, MessageContext, APPLICATION_SCOPE } from 'lightning/messageService';
import JOB_COMPLETED from '@salesforce/messageChannel/JobCompleted__c';
import getServiceHistory from '@salesforce/apex/WorkshopPlannerController.getServiceHistory';
import { reduceError } from 'c/plannerUtils';

const COLUMNS = [
    { label: 'Job', fieldName: 'name' },
    { label: 'Completed', fieldName: 'completedOn', type: 'date',
      typeAttributes: { day: '2-digit', month: 'short', year: 'numeric' } },
    { label: 'Bay', fieldName: 'bay' },
    { label: 'Odometer (km)', fieldName: 'odometer', type: 'number' },
    { label: 'Parts cost', fieldName: 'cost', type: 'currency' }
];

export default class VehicleServiceHistory extends LightningElement {
    @api recordId;                    // the Vehicle on this record page

    @wire(MessageContext) messageContext;

    columns = COLUMNS;
    rows = [];
    error;
    isLoading = true;
    wiredResult;
    subscription = null;

    @wire(getServiceHistory, { vehicleId: '$recordId' })
    wiredHistory(result) {
        this.wiredResult = result;
        const { data, error } = result;
        if (data) {
            this.rows = data.map((j) => ({
                id: j.Id,
                name: j.Name,
                completedOn: j.LastModifiedDate,
                bay: j.vm_Service_Bay__r ? j.vm_Service_Bay__r.Name : '',
                odometer: j.vm_Odometer_At_Service__c,
                cost: j.vm_Total_Parts_Cost__c
            }));
            this.error = undefined;
            this.isLoading = false;
        } else if (error) {
            this.rows = [];
            this.error = reduceError(error);
            this.isLoading = false;
        }
    }

    get hasRows() {
        return this.rows.length > 0;
    }

   
    connectedCallback() {
        if (!this.subscription) {
            this.subscription = subscribe(
                this.messageContext,
                JOB_COMPLETED,
                (message) => this.handleJobCompleted(message),
                { scope: APPLICATION_SCOPE }   
            );
        }
    }

    disconnectedCallback() {
        unsubscribe(this.subscription);
        this.subscription = null;
    }

    handleJobCompleted(message) {
        if (message && message.vehicleId === this.recordId) {
            this.isLoading = true;
            refreshApex(this.wiredResult).finally(() => {
                this.isLoading = false;
            });
        }
    }
}