import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getStations from '@salesforce/apex/ChargeStationController.getStations';
import getBookingSummary from '@salesforce/apex/ChargeStationController.getBookingSummary';

const SEARCH_DELAY_MS = 300;

export default class ChargeStationBoard extends LightningElement {
    searchKey = '';
    selectedStationId;
    rawStations = [];
    rawSummary = [];
    errorMessage;
    isLoading = true;

    _wiredStations;
    _wiredSummary;
    _searchTimer;

    @wire(getStations, { searchKey: '$searchKey' })
    wiredStations(result) {
        this._wiredStations = result;
        const { data, error } = result;
        if (data) {
            this.rawStations = data;
            this.errorMessage = undefined;
            this.isLoading = false;
        } else if (error) {
            this.rawStations = [];
            this.errorMessage = this.reduceError(error);
            this.isLoading = false;
        }
    }

    @wire(getBookingSummary)
    wiredSummary(result) {
        this._wiredSummary = result;
        if (result.data) {
            this.rawSummary = result.data;
        }
    }

    get summary() {
        return this.rawSummary.map((r) => ({ status: r.status, label: `${r.status}: ${r.total}` }));
    }

    get isEmpty() {
        return !this.isLoading && !this.errorMessage && this.rawStations.length === 0;
    }

    get stations() {
        return this.rawStations.map((s) => {
            const load = s.Grid_Load_Percent__c || 0;
            const total = s.Total_Ports__c || 0;
            const available = s.Available_Ports__c || 0;
            const selected = s.Id === this.selectedStationId;
            return {
                id: s.Id,
                name: s.Name,
                city: s.City__c,
                status: s.Status__c,
                statusClass: 'slds-badge ' + this.statusTheme(s.Status__c),
                surcharge: s.Peak_Surcharge_Applied__c,
                load,
                loadLabel: `${load}%`,
                portsLabel: `${available} of ${total} ports available`,
                cardClass: selected ? 'station-card selected' : 'station-card'
            };
        });
    }

    statusTheme(status) {
        // Values mirror Charging_Station__c.Status__c
        if (status === 'Active') return 'slds-theme_success';
        if (status === 'Under Maintenance') return 'slds-theme_warning';
        return 'slds-theme_error';
    }

    handleSearch(event) {
        const value = event.target.value;
        window.clearTimeout(this._searchTimer);
        this._searchTimer = window.setTimeout(() => {
            this.isLoading = true;
            this.searchKey = value;
        }, SEARCH_DELAY_MS);
    }

    handleSelect(event) {
        this.selectedStationId = event.currentTarget.dataset.id;
    }

    async handleRefresh() {
        this.isLoading = true;
        try {
            await Promise.all([refreshApex(this._wiredStations), refreshApex(this._wiredSummary)]);
        } finally {
            this.isLoading = false;
        }
    }

    reduceError(error) {
        if (error && error.body && error.body.message) return error.body.message;
        if (error && error.message) return error.message;
        return 'Unknown error while loading stations.';
    }

    disconnectedCallback() {
        window.clearTimeout(this._searchTimer);
    }
}
