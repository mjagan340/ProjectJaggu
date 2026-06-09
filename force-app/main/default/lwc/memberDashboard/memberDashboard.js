import { LightningElement, api, wire, track } from 'lwc';
import getMemberDashboardData from '@salesforce/apex/EnrollmentService.getMemberDashboardData';
import { NavigationMixin } from 'lightning/navigation';

export default class MemberDashboard extends NavigationMixin(LightningElement) {
    @api memberId;
    @track dashboardData = {};

    billColumns = [
        { label: 'Bill #', fieldName: 'Name', type: 'text' },
        { label: 'Date of Service', fieldName: 'DateOfService__c', type: 'date' },
        { label: 'Billed', fieldName: 'BilledAmount__c', type: 'currency' },
        { label: 'Shared', fieldName: 'SharedAmount__c', type: 'currency' },
        { label: 'Status', fieldName: 'SharingStatus__c', type: 'text' }
    ];

    @wire(getMemberDashboardData, { memberId: '$memberId' })
    wiredDashboard({ error, data }) {
        if (data) {
            this.dashboardData = data;
        } else if (error) {
            console.error('Dashboard load error:', error);
        }
    }

    get formattedEnrollmentDate() {
        if (this.dashboardData && this.dashboardData.EnrollmentDate) {
            return new Date(this.dashboardData.EnrollmentDate).toLocaleDateString();
        }
        return '';
    }

    get hasRecentBills() {
        return this.dashboardData &&
               this.dashboardData.RecentBills &&
               this.dashboardData.RecentBills.length > 0;
    }

    handleSubmitBill() {
        this[NavigationMixin.Navigate]({
            type: 'standard__namedPage',
            attributes: { pageName: 'submit-bill' }
        });
    }

    handleRequestAuth() {
        this[NavigationMixin.Navigate]({
            type: 'standard__namedPage',
            attributes: { pageName: 'prior-authorization' }
        });
    }

    handleFindProvider() {
        this[NavigationMixin.Navigate]({
            type: 'standard__namedPage',
            attributes: { pageName: 'provider-search' }
        });
    }
}
