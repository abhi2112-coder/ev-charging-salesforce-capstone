# Import order (parents before children)

| # | File | sObject | Upsert key | Depends on |
|---|------|---------|-----------|------------|
| 1 | 01_Charging_Station__c.csv | Charging_Station__c | External_Id__c | none |
| 2 | 02_Charging_Port__c.csv | Charging_Port__c | External_Id__c | stations (master-detail) |
| 3 | 03_Booking__c.csv | Booking__c | External_Id__c | ports (lookup) |
| 4 | 04_Maintenance_Ticket__c.csv | Maintenance_Ticket__c | External_Id__c | stations, ports |

Relationship columns use external IDs (`Charging_Station__r.External_Id__c`), so no Salesforce Ids are needed.

## Salesforce CLI (Bulk API 2.0) - files in data/

```
sf data upsert bulk --sobject Charging_Station__c   --file data/01_Charging_Station__c.csv   --external-id External_Id__c --wait 10
sf data upsert bulk --sobject Charging_Port__c      --file data/02_Charging_Port__c.csv      --external-id External_Id__c --wait 10
sf data upsert bulk --sobject Booking__c            --file data/03_Booking__c.csv            --external-id External_Id__c --wait 10
sf data upsert bulk --sobject Maintenance_Ticket__c --file data/04_Maintenance_Ticket__c.csv --external-id External_Id__c --wait 10
```

## Data Loader (desktop) - files in data/dataloader/
Same data; headers use the Data Loader colon syntax (`Charging_Station__r:External_Id__c`). Choose **Upsert**, external ID `External_Id__c`.

## Re-run check
Run each command a second time: every row should be an *update* with 0 failures and no duplicates (External_Id__c is unique).

## Notes
- Booking times are in UTC (`Z`) and sit in Jan 2027, none overlap, so the overlap Flow accepts all rows.
- `Estimated_Cost__c` is blank in the CSV on purpose: BookingTriggerHandler prices each row.
- STN-002 loads at 90% (above the 85 threshold), so GridLoadQueueable will set Peak_Surcharge_Applied__c.
- MTX-001 (2500) and MTX-003 (1200) meet the approval entry criteria (>= 1000) for the approval demo.
