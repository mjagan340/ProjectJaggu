import { LightningElement, track } from 'lwc';
import calculateEstimate from '@salesforce/apex/PricingCalculator.calculateEstimate';

export default class PricingCalculator extends LightningElement {
    householdSize = 4;
    primaryAge = 30;
    ahpTier = '6000';
    @track estimate;

    tierOptions = [
        { label: '$3,000', value: '3000' },
        { label: '$6,000', value: '6000' },
        { label: '$9,000', value: '9000' },
        { label: '$12,000', value: '12000' }
    ];

    handleHouseholdChange(event) {
        this.householdSize = parseInt(event.detail.value, 10);
    }

    handleAgeChange(event) {
        this.primaryAge = parseInt(event.detail.value, 10);
    }

    handleTierChange(event) {
        this.ahpTier = event.detail.value;
    }

    async handleCalculate() {
        try {
            this.estimate = await calculateEstimate({
                householdSize: this.householdSize,
                primaryAge: this.primaryAge,
                ahpTier: this.ahpTier
            });
        } catch (error) {
            console.error('Pricing calculation error:', error);
        }
    }
}
