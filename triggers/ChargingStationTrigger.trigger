trigger ChargingStationTrigger on Charging_Station__c (before insert, before update, after insert, after update) {
    new ChargingStationTriggerHandler().run();
}
