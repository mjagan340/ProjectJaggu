import { LightningElement, track } from 'lwc';
import searchProviders from '@salesforce/apex/ProviderSearchService.searchProviders';

export default class ProviderSearchMap extends LightningElement {
    searchText = '';
    selectedSpecialty = '';
    locationFilter = '';
    selectedTier = '';
    @track providers = [];
    @track searchDescription = '';
    hasSearched = false;

    specialtyOptions = [
        { label: 'All Specialties', value: '' },
        { label: 'Family Medicine', value: 'FamilyMedicine' },
        { label: 'Internal Medicine', value: 'InternalMedicine' },
        { label: 'Cardiology', value: 'Cardiology' },
        { label: 'Dermatology', value: 'Dermatology' },
        { label: 'Emergency Medicine', value: 'EmergencyMedicine' },
        { label: 'General Surgery', value: 'GeneralSurgery' },
        { label: 'Neurology', value: 'Neurology' },
        { label: 'OB/GYN', value: 'OBGYN' },
        { label: 'Oncology', value: 'Oncology' },
        { label: 'Orthopedics', value: 'Orthopedics' },
        { label: 'Pediatrics', value: 'Pediatrics' },
        { label: 'Psychiatry', value: 'Psychiatry' },
        { label: 'Radiology', value: 'Radiology' },
        { label: 'Urgent Care', value: 'UrgentCare' }
    ];

    tierOptions = [
        { label: 'All Tiers', value: '' },
        { label: 'Preferred', value: 'Preferred' },
        { label: 'Standard', value: 'Standard' },
        { label: 'Out of Network', value: 'OutOfNetwork' }
    ];

    handleSearchTextChange(event) { this.searchText = event.detail.value; }
    handleSpecialtyChange(event) { this.selectedSpecialty = event.detail.value; }
    handleLocationChange(event) { this.locationFilter = event.detail.value; }
    handleTierChange(event) { this.selectedTier = event.detail.value; }

    async handleSearch() {
        try {
            const criteria = {
                searchText: this.searchText || null,
                specialty: this.selectedSpecialty || null,
                networkTier: this.selectedTier || null,
                city: this.isZipCode(this.locationFilter) ? null : this.locationFilter || null,
                postalCode: this.isZipCode(this.locationFilter) ? this.locationFilter : null
            };

            const results = await searchProviders({ criteria });
            this.providers = results.providers || [];
            this.searchDescription = results.totalCount + ' providers found';
            this.hasSearched = true;
        } catch (error) {
            console.error('Provider search error:', error);
            this.providers = [];
            this.hasSearched = true;
        }
    }

    handleClear() {
        this.searchText = '';
        this.selectedSpecialty = '';
        this.locationFilter = '';
        this.selectedTier = '';
        this.providers = [];
        this.searchDescription = '';
        this.hasSearched = false;
    }

    get hasResults() {
        return this.providers && this.providers.length > 0;
    }

    isZipCode(value) {
        return value && /^\d{5}(-\d{4})?$/.test(value.trim());
    }
}
