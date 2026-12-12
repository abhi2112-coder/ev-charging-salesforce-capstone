# ChargeGrid 360 - Salesforce DX project

EV Charging Station Management & Booking. API version 62.0.

## Contents
- `force-app/main/default/objects` - 5 custom objects (Charging_Station__c, Charging_Port__c, Booking__c, Invoice__c, Maintenance_Ticket__c), fields, validation rules, list views, plus `ChargeGrid_Switch__c` (hierarchy custom setting) and `ChargeGrid_Setting__mdt` (custom metadata type)
- `layouts`, `queues`, `workflows` (field updates), `approvalProcesses`, `flows`, `customMetadata`, `remoteSiteSettings`
- `classes` / `triggers` - handlers, services, pricing strategy, queueable, batch, sharing, controller, tests
- `lwc` - `chargeStationBoard`, `stationAvailability`
- `data` - CSVs + `IMPORT_ORDER.md`

## Deploy to a FRESH Developer Edition org (recommended)
If your existing org already has objects with these API names, deploys can fail on field-type conflicts.

```
sf org login web --alias chargegrid --set-default

# 1. data model + config (objects include fields, rules, layouts via sibling folders)
sf project deploy start --source-dir force-app/main/default/objects --source-dir force-app/main/default/layouts --source-dir force-app/main/default/customMetadata --source-dir force-app/main/default/queues --source-dir force-app/main/default/workflows --source-dir force-app/main/default/remoteSiteSettings --wait 30

# 2. declarative automation
sf project deploy start --source-dir force-app/main/default/flows --source-dir force-app/main/default/approvalProcesses --wait 30

# 3. Apex classes (includes tests)
sf project deploy start --source-dir force-app/main/default/classes --wait 30

# 4. triggers
sf project deploy start --source-dir force-app/main/default/triggers --wait 30

# 5. Lightning Web Components
sf project deploy start --source-dir force-app/main/default/lwc --wait 30
```

One-shot alternative (Metadata API resolves order): `sf project deploy start --manifest manifest/package.xml --wait 60`

## Post-deploy steps
1. Setup > Queues > Maintenance Managers > add yourself as a member (approval requests route here).
2. Import data: see `data/IMPORT_ORDER.md`.
3. Add `chargeStationBoard` to a Lightning App Page / Home page, and `stationAvailability` to the Charging Station record page.
4. Optional kill switch: Setup > Custom Settings > ChargeGrid Switch > Manage > New (untick Triggers Enabled).
5. Give non-admin users access: assign object/field permissions and Apex class access (ChargeStationController) via a permission set.

## Verify
```
sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 20
```
Expected: all tests pass, org-wide coverage 85%+. Do the import AFTER the test run if you want a clean count, or before - tests use their own isolated data.

## Key design notes (interview talking points)
- Flow vs Apex: overlap blocking is a before-save Flow with a Custom Error (declarative, no DML). Pricing, invoices, sharing and async work are Apex.
- Trigger framework: one trigger per object, logic-less; handler extends `TriggerHandler` (kill switch via custom setting, per-handler bypass, recursion guard on invoicing).
- Nothing hard-coded: rates, peak window, tax, thresholds, batch size live in `ChargeGrid_Setting__mdt` (record `Default`). Picklist strings live in `ChargeGridConstants`.
- Sharing: Charging_Station__c OWD is Private; `StationSharingService` grants the Operator Edit via the `Operator_Access` Apex sharing reason.
- Strategy pattern: `PricingStrategy` interface > `BasePricing` abstract > `StandardPricing` / `FleetPricing`, chosen by `PricingStrategyFactory`.
