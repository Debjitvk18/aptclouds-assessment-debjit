import { LightningElement } from 'lwc';

export default class WorkshopPlanner extends LightningElement {
    selectedVehicleId;
    selectedJobId;
    selectedDate = todayIso();

    
    handleVehicleSelect(event) {
        this.selectedVehicleId = event.detail.vehicleId;
    }

    handleJobSelect(event) {
        this.selectedJobId = event.detail.jobId;
    }

    handleDateChange(event) {
        this.selectedDate = event.target.value;
        this.selectedJobId = undefined;
    }

    
    handleJobChanged(event) {
        const { jobId, day } = event.detail;
        if (jobId) {
            this.selectedJobId = jobId;
        }
        if (day) {
            this.selectedDate = day;
        }
        const schedule = this.template.querySelector('c-bay-schedule');
        const vehicles = this.template.querySelector('c-vehicle-list');
        if (schedule) {
            schedule.refresh();
        }
        if (vehicles) {
            vehicles.refresh();
        }
    }
}

function todayIso() {
    const d = new Date();
    const pad = (n) => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}