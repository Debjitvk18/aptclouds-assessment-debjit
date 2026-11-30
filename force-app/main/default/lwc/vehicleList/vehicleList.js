import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getVehicles from '@salesforce/apex/WorkshopPlannerController.getVehicles';
import { reduceError } from 'c/plannerUtils';

export default class VehicleList extends LightningElement {
    @api selectedVehicleId;         

    vehicles = [];
    error;
    isLoading = true;
    filter = '';
    wiredResult;

    @wire(getVehicles)
    wiredVehicles(result) {
        this.wiredResult = result;   
        const { data, error } = result;
        if (data) {
            this.vehicles = data;
            this.error = undefined;
            this.isLoading = false;
        } else if (error) {
            this.vehicles = [];
            this.error = reduceError(error);
            this.isLoading = false;
        }
    }

    get rows() {
        const term = this.filter.toLowerCase();
        return this.vehicles
            .filter((v) => !term
                || (v.Name || '').toLowerCase().includes(term)
                || (v.vm_VIN__c || '').toLowerCase().includes(term))
            .map((v) => ({
                id: v.Id,
                name: v.Name,
                subtitle: [v.vm_Make__c, v.vm_Model__c, v.vm_Year__c].filter(Boolean).join(' ') || v.vm_VIN__c,
                odometer: v.vm_Odometer__c != null ? v.vm_Odometer__c + ' km' : 'Not recorded',
                badgeLabel: v.vm_Service_Due__c ? 'Service due' : 'OK',
                badgeClass: v.vm_Service_Due__c ? 'slds-badge slds-theme_error' : 'slds-badge slds-theme_success',
                itemClass: 'vehicle-item' + (v.Id === this.selectedVehicleId ? ' selected' : '')
            }));
    }

    get dueCount() {
        return this.vehicles.filter((v) => v.vm_Service_Due__c).length;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && this.rows.length === 0;
    }

    handleFilter(event) {
        this.filter = event.target.value || '';
    }

  
    handleSelect(event) {
        const vehicleId = event.currentTarget.dataset.id;
        this.dispatchEvent(new CustomEvent('vehicleselect', { detail: { vehicleId } }));
    }

   
    @api
    refresh() {
        return refreshApex(this.wiredResult);
    }
}