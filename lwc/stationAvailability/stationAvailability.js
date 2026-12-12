import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getPorts from '@salesforce/apex/ChargeStationController.getPorts';
import getBookedSlots from '@salesforce/apex/ChargeStationController.getBookedSlots';
import getEstimate from '@salesforce/apex/ChargeStationController.getEstimate';
import createBooking from '@salesforce/apex/ChargeStationController.createBooking';

// Values mirror Booking__c.Vehicle_Type__c
const VEHICLE_OPTIONS = [
    { label: 'Standard', value: 'Standard' },
    { label: 'Fleet', value: 'Fleet' }
];

const COLUMNS = [
    { label: 'Booking', fieldName: 'Name' },
    { label: 'Customer', fieldName: 'Customer_Name__c' },
    { label: 'Status', fieldName: 'Status__c' },
    { label: 'Start', fieldName: 'Start_Time__c', type: 'date', typeAttributes: { month: 'short', day: '2-digit', hour: '2-digit', minute: '2-digit' } },
    { label: 'End', fieldName: 'End_Time__c', type: 'date', typeAttributes: { month: 'short', day: '2-digit', hour: '2-digit', minute: '2-digit' } }
];

export default class StationAvailability extends LightningElement {
    /** Station Id. Set automatically on a Charging Station record page, or by chargeStationBoard. */
    @api recordId;

    columns = COLUMNS;
    vehicleOptions = VEHICLE_OPTIONS;

    ports = [];
    portsError;
    portsLoaded = false;
    selectedPortId;
    selectedDay = new Date().toISOString().slice(0, 10);

    slots = [];
    slotsError;
    slotsLoading = false;

    customerName = '';
    customerEmail = '';
    startTime;
    endTime;
    vehicleType = 'Standard';
    estimatedKwh;
    estimate;
    isSaving = false;

    @wire(getPorts, { stationId: '$recordId' })
    wiredPorts({ data, error }) {
        if (data) {
            this.ports = data;
            this.portsError = undefined;
            this.portsLoaded = true;
            if (!data.some((p) => p.Id === this.selectedPortId)) {
                this.selectedPortId = data.length ? data[0].Id : undefined;
            }
            this.loadSlots();
        } else if (error) {
            this.ports = [];
            this.portsError = this.reduceError(error);
            this.portsLoaded = true;
        }
    }

    get noStation() {
        return !this.recordId;
    }
    get noPorts() {
        return this.portsLoaded && !this.portsError && this.ports.length === 0;
    }
    get noSlots() {
        return !this.slotsLoading && !this.slotsError && this.slots.length === 0;
    }
    get portOptions() {
        return this.ports.map((p) => ({
            label: `${p.Name} · ${p.Port_Type__c} · ${p.Power_kW__c} kW · ${p.Status__c}`,
            value: p.Id
        }));
    }
    get selectedPort() {
        return this.ports.find((p) => p.Id === this.selectedPortId);
    }
    get portUnavailable() {
        // Value mirrors Charging_Port__c.Status__c
        return this.selectedPort && this.selectedPort.Status__c === 'Out of Service';
    }
    get bookDisabled() {
        return this.isSaving || !this.selectedPortId || this.portUnavailable;
    }
    get hasEstimate() {
        return this.estimate !== undefined && this.estimate !== null;
    }

    handlePortChange(event) {
        this.selectedPortId = event.detail.value;
        this.loadSlots();
    }

    handleDayChange(event) {
        this.selectedDay = event.detail.value;
        this.loadSlots();
    }

    handleField(event) {
        const { name } = event.target;
        this[name] = event.detail.value;
        if (['startTime', 'vehicleType', 'estimatedKwh'].includes(name)) {
            this.refreshEstimate();
        }
    }

    async loadSlots() {
        if (!this.selectedPortId || !this.selectedDay) {
            this.slots = [];
            return;
        }
        this.slotsLoading = true;
        this.slotsError = undefined;
        try {
            this.slots = await getBookedSlots({ portId: this.selectedPortId, day: this.selectedDay });
        } catch (error) {
            this.slots = [];
            this.slotsError = this.reduceError(error);
        } finally {
            this.slotsLoading = false;
        }
    }

    async refreshEstimate() {
        if (!this.startTime || !this.estimatedKwh || Number(this.estimatedKwh) <= 0) {
            this.estimate = undefined;
            return;
        }
        try {
            this.estimate = await getEstimate({
                vehicleType: this.vehicleType,
                estimatedKwh: Number(this.estimatedKwh),
                startTime: this.startTime
            });
        } catch (error) {
            this.estimate = undefined;
        }
    }

    async handleBook() {
        const inputs = [...this.template.querySelectorAll('lightning-input, lightning-combobox')];
        const allValid = inputs.reduce((ok, input) => input.reportValidity() && ok, true);
        if (!allValid) {
            return;
        }
        this.isSaving = true;
        try {
            await createBooking({
                portId: this.selectedPortId,
                startTime: this.startTime,
                endTime: this.endTime,
                customerName: this.customerName,
                customerEmail: this.customerEmail,
                vehicleType: this.vehicleType,
                estimatedKwh: Number(this.estimatedKwh)
            });
            this.dispatchEvent(new ShowToastEvent({ title: 'Booking confirmed', message: 'The slot has been reserved.', variant: 'success' }));
            this.dispatchEvent(new CustomEvent('bookingcreated'));
            await this.loadSlots();
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({ title: 'Could not create booking', message: this.reduceError(error), variant: 'error', mode: 'sticky' }));
        } finally {
            this.isSaving = false;
        }
    }

    reduceError(error) {
        if (error && error.body && error.body.message) return error.body.message;
        if (error && error.message) return error.message;
        return 'Unknown error.';
    }
}
