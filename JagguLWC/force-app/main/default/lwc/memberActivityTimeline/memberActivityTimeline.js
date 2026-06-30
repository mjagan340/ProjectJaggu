import { LightningElement, api, track, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getActivityTimeline from '@salesforce/apex/ActivityTimelineController.getActivityTimeline';

const ICON_MAP = {
    Call: 'standard:log_a_call',
    Email: 'standard:email',
    Bill: 'standard:bill',
    Case: 'standard:case',
    Task: 'standard:task',
    Event: 'standard:event',
    Interaction: 'standard:activity'
};

const ICON_CLASS_MAP = {
    Call: 'timeline-icon-call',
    Email: 'timeline-icon-email',
    Bill: 'timeline-icon-bill',
    Case: 'timeline-icon-case'
};

export default class MemberActivityTimeline extends NavigationMixin(LightningElement) {
    @api recordId;
    @api maxItems = 20;

    @track allItems = [];
    @track filteredItems = [];
    @track isLoading = true;
    @track activeFilter = 'All';
    @track offset = 0;
    @track hasMore = false;

    connectedCallback() {
        this.loadTimeline();
    }

    loadTimeline() {
        this.isLoading = true;
        getActivityTimeline({ recordId: this.recordId, maxItems: this.maxItems, offset: this.offset })
            .then(data => {
                const mapped = data.map(item => ({
                    ...item,
                    icon: ICON_MAP[item.type] || 'standard:activity',
                    iconClass: ICON_CLASS_MAP[item.type] || '',
                    formattedDate: this.formatDate(item.activityDate),
                    isExpanded: false
                }));
                this.allItems = [...this.allItems, ...mapped];
                this.hasMore = data.length === this.maxItems;
                this.applyFilter();
            })
            .catch(() => {
                this.allItems = [];
                this.filteredItems = [];
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    applyFilter() {
        if (this.activeFilter === 'All') {
            this.filteredItems = [...this.allItems];
        } else {
            this.filteredItems = this.allItems.filter(i => i.type === this.activeFilter);
        }
    }

    filterAll() { this.activeFilter = 'All'; this.applyFilter(); }
    filterCalls() { this.activeFilter = 'Call'; this.applyFilter(); }
    filterEmails() { this.activeFilter = 'Email'; this.applyFilter(); }
    filterBills() { this.activeFilter = 'Bill'; this.applyFilter(); }
    filterCases() { this.activeFilter = 'Case'; this.applyFilter(); }

    get allVariant() { return this.activeFilter === 'All' ? 'brand' : 'neutral'; }
    get callsVariant() { return this.activeFilter === 'Call' ? 'brand' : 'neutral'; }
    get emailsVariant() { return this.activeFilter === 'Email' ? 'brand' : 'neutral'; }
    get billsVariant() { return this.activeFilter === 'Bill' ? 'brand' : 'neutral'; }
    get casesVariant() { return this.activeFilter === 'Case' ? 'brand' : 'neutral'; }
    get hasItems() { return this.filteredItems && this.filteredItems.length > 0; }

    toggleExpand(event) {
        const id = event.currentTarget.dataset.id;
        this.filteredItems = this.filteredItems.map(item =>
            item.id === id ? { ...item, isExpanded: !item.isExpanded } : item
        );
        this.allItems = this.allItems.map(item =>
            item.id === id ? { ...item, isExpanded: !item.isExpanded } : item
        );
    }

    handleItemClick(event) {
        event.stopPropagation();
        const id = event.currentTarget.dataset.id;
        const item = this.allItems.find(i => i.id === id);
        if (item && item.recordId) {
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: { recordId: item.recordId, actionName: 'view' }
            });
        }
    }

    loadMore() {
        this.offset += this.maxItems;
        this.loadTimeline();
    }

    formatDate(dateString) {
        if (!dateString) return '';
        const date = new Date(dateString);
        return date.toLocaleString('en-US', {
            month: 'numeric', day: 'numeric', year: 'numeric',
            hour: 'numeric', minute: '2-digit', hour12: true
        });
    }
}
