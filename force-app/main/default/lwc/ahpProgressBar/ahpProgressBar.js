import { LightningElement, api, track, wire } from 'lwc';
import getAhpData from '@salesforce/apex/AhpController.getAhpData';

export default class AhpProgressBar extends LightningElement {
    @api recordId;
    @api showLabels = false;

    @track ahpMet = 0;
    @track ahpRemaining = 0;
    @track ahpTotal = 0;
    @track isLoading = true;
    @track hasData = false;

    @wire(getAhpData, { recordId: '$recordId' })
    wiredAhp({ data, error }) {
        this.isLoading = false;
        if (data) {
            this.ahpMet = data.ahpMet || 0;
            this.ahpRemaining = data.ahpRemaining || 0;
            this.ahpTotal = data.ahpTotal || 0;
            this.hasData = this.ahpTotal > 0;
        } else if (error) {
            this.hasData = false;
        }
    }

    get percentage() {
        if (!this.ahpTotal || this.ahpTotal <= 0) return 0;
        const pct = (this.ahpMet / this.ahpTotal) * 100;
        return Math.min(Math.round(pct), 100);
    }

    get isOverpaid() {
        return this.ahpMet >= this.ahpTotal && this.ahpTotal > 0;
    }

    get progressBarStyle() {
        return `width: ${this.percentage}%;`;
    }

    get progressBarClass() {
        return `slds-progress-bar__value ${this.isOverpaid ? 'slds-progress-bar__value_success' : ''}`;
    }

    get progressTitle() {
        return `${this.percentage}% of AHP met ($${this.formatAmount(this.ahpMet)} of $${this.formatAmount(this.ahpTotal)})`;
    }

    get ahpMetFormatted() {
        return `$${this.formatAmount(this.ahpMet)}`;
    }

    get ahpRemainingFormatted() {
        return this.ahpRemaining < 0
            ? `$0.00 (Overpaid by $${this.formatAmount(Math.abs(this.ahpRemaining))})`
            : `$${this.formatAmount(this.ahpRemaining)}`;
    }

    formatAmount(val) {
        if (val == null) return '0.00';
        return Number(val).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    }
}
