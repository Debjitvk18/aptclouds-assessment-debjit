import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getBaySchedule from '@salesforce/apex/WorkshopPlannerController.getBaySchedule';
import { reduceError } from 'c/plannerUtils';

export default class BaySchedule extends LightningElement {
    @api selectedJobId;
    @api highlightVehicleId;

    schedule;
    error;
    isLoading = true;
    wiredResult;
    _selectedDate; // private variable

    
    @api
    get selectedDate() {
        return this._selectedDate;
    }
    set selectedDate(value) {
        if (value !== this._selectedDate) {
            this._selectedDate = value;
            this.isLoading = true;
        }
    }

    @wire(getBaySchedule, { day: '$selectedDate' })
    wiredSchedule(result) {
        this.wiredResult = result;
        const { data, error } = result;
        if (data) {
            this.schedule = data;
            this.error = undefined;
            this.isLoading = false;
        } else if (error) {
            this.schedule = undefined;
            this.error = reduceError(error);
            this.isLoading = false;
        }
    }

    get hours() {
        if (!this.schedule) {
            return [];
        }
        const list = [];
        for (let h = this.schedule.openHour; h < this.schedule.closeHour; h++) {
            list.push({ key: 'h' + h, label: String(h).padStart(2, '0') + ':00' });
        }
        return list;
    }

    
    get rows() {
        if (!this.schedule) {
            return [];
        }
        const open = this.schedule.openHour;
        const close = this.schedule.closeHour;
        const span = close - open;
        return this.schedule.bays.map((bay) => ({
            bayId: bay.bayId,
            bayName: bay.bayName,
            jobs: bay.jobs
                .filter((j) => j.endHour > open && j.startHour < close)
                .map((j) => {
                    const start = Math.max(j.startHour, open);
                    const end = Math.min(j.endHour, close);
                    const classes = ['job-block', 'status-' + (j.status || '').toLowerCase().replace(/\s+/g, '-')];
                    if (j.jobId === this.selectedJobId) {
                        classes.push('is-selected');
                    }
                    if (this.highlightVehicleId && j.vehicleId === this.highlightVehicleId) {
                        classes.push('is-highlighted');
                    }
                    return {
                        ...j,
                        cssClass: classes.join(' '),
                        style: `left:${((start - open) / span) * 100}%;width:${((end - start) / span) * 100}%;`,
                        title: `${j.jobName} · ${j.vehicleName} · ${j.status}`
                    };
                })
        }));
    }

    get jobCount() {
        return this.schedule ? this.schedule.bays.reduce((n, b) => n + b.jobs.length, 0) : 0;
    }

    get noBays() {
        return !this.isLoading && !this.error && (!this.schedule || this.schedule.bays.length === 0);
    }

    get noJobs() {
        return this.jobCount === 0;
    }

    
    handleJobClick(event) {
        const jobId = event.currentTarget.dataset.id;
        this.dispatchEvent(new CustomEvent('jobselect', { detail: { jobId } }));
    }

    @api
    refresh() {
        return refreshApex(this.wiredResult);
    }
}