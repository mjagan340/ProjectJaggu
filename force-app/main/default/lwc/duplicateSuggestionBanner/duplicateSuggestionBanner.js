import { LightningElement, api, track, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import checkDuplicates from '@salesforce/apex/DuplicateSuggestionController.checkDuplicates';
import dismissSuggestion from '@salesforce/apex/DuplicateSuggestionController.dismissSuggestion';

export default class DuplicateSuggestionBanner extends NavigationMixin(LightningElement) {
    @api recordId;

    @track suggestions = [];
    @track isLoading = true;
    @track isDismissed = false;

    connectedCallback() {
        this.loadDuplicates();
    }

    loadDuplicates() {
        this.isLoading = true;
        checkDuplicates({ recordId: this.recordId })
            .then(data => {
                this.suggestions = (data || []).map(match => ({
                    ...match,
                    displayName: match.Name || match.displayName,
                    matchReason: match.matchedFields ? `Matched: ${match.matchedFields}` : 'Possible match'
                }));
            })
            .catch(() => {
                this.suggestions = [];
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    get noDuplicates() {
        return !this.isDismissed && (!this.suggestions || this.suggestions.length === 0);
    }

    get hasSuggestions() {
        return !this.isDismissed && this.suggestions && this.suggestions.length > 0;
    }

    get showCompare() {
        return this.suggestions && this.suggestions.length === 1;
    }

    get bannerMessage() {
        if (!this.suggestions || this.suggestions.length === 0) return '';
        const first = this.suggestions[0];
        if (first.matchType === 'household') {
            return 'This record is possibly related to';
        }
        if (this.suggestions.length === 1) {
            return 'This record may be a duplicate of';
        }
        return `${this.suggestions.length} possible duplicates found:`;
    }

    handleOpenRecord(event) {
        const id = event.currentTarget.dataset.id;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: id, actionName: 'view' }
        });
    }

    handleCompare(event) {
        if (!this.suggestions || this.suggestions.length === 0) return;
        const matchId = this.suggestions[0].Id;
        this[NavigationMixin.Navigate]({
            type: 'standard__webPage',
            attributes: {
                url: `/lightning/o/Contact/home?duplicateOf=${this.recordId}&compareWith=${matchId}`
            }
        });
    }

    handleDismiss() {
        dismissSuggestion({ recordId: this.recordId, matchIds: this.suggestions.map(s => s.Id) })
            .then(() => {
                this.isDismissed = true;
            })
            .catch(function() {
                this.dispatchEvent(new ShowToastEvent({
                    title: 'Error',
                    message: 'Could not dismiss suggestion.',
                    variant: 'error'
                }));
            }.bind(this));
    }
}
