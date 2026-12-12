@IsTest
private class AsyncAndIntegrationTest {

    private class GridApiMock implements HttpCalloutMock {
        private Integer status;
        private String body;
        private Boolean fail;
        GridApiMock(Integer status, String body, Boolean fail) {
            this.status = status;
            this.body = body;
            this.fail = fail;
        }
        public HttpResponse respond(HttpRequest req) {
            if (fail) {
                throw new CalloutException('Simulated network failure');
            }
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            res.setHeader('Content-Type', 'application/json');
            res.setBody(body);
            return res;
        }
    }

    private static Boolean surcharge(Id stationId) {
        return [SELECT Peak_Surcharge_Applied__c FROM Charging_Station__c WHERE Id = :stationId].Peak_Surcharge_Applied__c;
    }

    @IsTest
    static void highLoadStationGetsSurchargeThenClears() {
        Charging_Station__c s = TestDataFactory.createStation('Peak Station', false);
        s.Grid_Load_Percent__c = 95;
        Test.startTest();
        insert s;
        Test.stopTest();
        Assert.isTrue(surcharge(s.Id), 'Queueable should set the surcharge flag');

        s.Grid_Load_Percent__c = 10;
        Test.startTest();
        update s;
        Test.stopTest();
        Assert.isFalse(surcharge(s.Id), 'Queueable should clear the surcharge flag');
    }

    @IsTest
    static void remoteGridLoadCanRaiseSurcharge() {
        Charging_Station__c s = TestDataFactory.createStation('Remote Station', true);
        GridLoadQueueable.calloutOverride = true;
        Test.setMock(HttpCalloutMock.class, new GridApiMock(200, '{"gridLoad": 99.5}', false));
        Test.startTest();
        System.enqueueJob(new GridLoadQueueable(new Set<Id>{ s.Id }));
        Test.stopTest();
        Assert.isTrue(surcharge(s.Id));
    }

    @IsTest
    static void calloutFailureIsHandled() {
        Charging_Station__c s = TestDataFactory.createStation('Failing API Station', true);
        GridLoadQueueable.calloutOverride = true;
        Test.setMock(HttpCalloutMock.class, new GridApiMock(200, '', true));
        Test.startTest();
        System.enqueueJob(new GridLoadQueueable(new Set<Id>{ s.Id }));
        Test.stopTest();
        Assert.isFalse(surcharge(s.Id), 'Local load is low and the API failed, so no surcharge');
    }

    @IsTest
    static void non200AndMissingFieldAreIgnored() {
        Charging_Station__c s = TestDataFactory.createStation('Odd API Station', true);
        GridLoadQueueable.calloutOverride = true;
        Test.setMock(HttpCalloutMock.class, new GridApiMock(500, '{}', false));
        Test.startTest();
        System.enqueueJob(new GridLoadQueueable(new Set<Id>{ s.Id }));
        Test.stopTest();
        Assert.isFalse(surcharge(s.Id));
    }

    @IsTest
    static void noShowBatchMarksOnlyUncheckedPastBookings() {
        Charging_Station__c st = TestDataFactory.createStation('Batch Station', true);
        List<Charging_Port__c> ports = TestDataFactory.createPorts(st.Id, 3);
        Datetime twoHoursAgo = Datetime.now().addHours(-2);
        Booking__c missed = TestDataFactory.createBooking(ports[0].Id, twoHoursAgo, 60, ChargeGridConstants.VEHICLE_STANDARD);
        Booking__c arrived = TestDataFactory.buildBooking(ports[1].Id, twoHoursAgo, 60, ChargeGridConstants.VEHICLE_STANDARD);
        arrived.Checked_In__c = true;
        insert arrived;
        Booking__c future = TestDataFactory.createBooking(ports[2].Id, Datetime.now().addDays(2), 60, ChargeGridConstants.VEHICLE_STANDARD);

        Test.startTest();
        Database.executeBatch(new NoShowCancellationBatch(), 200);
        Test.stopTest();

        Assert.areEqual(ChargeGridConstants.BOOKING_NO_SHOW, [SELECT Status__c FROM Booking__c WHERE Id = :missed.Id].Status__c);
        Assert.areEqual(ChargeGridConstants.BOOKING_CONFIRMED, [SELECT Status__c FROM Booking__c WHERE Id = :arrived.Id].Status__c);
        Assert.areEqual(ChargeGridConstants.BOOKING_CONFIRMED, [SELECT Status__c FROM Booking__c WHERE Id = :future.Id].Status__c);
    }

    @IsTest
    static void batchCanBeScheduled() {
        Test.startTest();
        Id jobId = System.schedule('Test NoShow ' + String.valueOf(Crypto.getRandomInteger()), '0 0 2 * * ?', new NoShowCancellationBatch());
        Test.stopTest();
        Assert.isNotNull(jobId);
        Assert.areEqual(1, [SELECT COUNT() FROM CronTrigger WHERE Id = :jobId]);
    }

    @IsTest
    static void schedulerExecuteRunsBatch() {
        Charging_Station__c st = TestDataFactory.createStation('Sched Station', true);
        Charging_Port__c p = TestDataFactory.createPort(st.Id, 'P1', true);
        Booking__c missed = TestDataFactory.createBooking(p.Id, Datetime.now().addHours(-3), 60, ChargeGridConstants.VEHICLE_STANDARD);
        Test.startTest();
        new NoShowCancellationBatch().execute((SchedulableContext) null);
        Test.stopTest();
        Assert.areEqual(ChargeGridConstants.BOOKING_NO_SHOW, [SELECT Status__c FROM Booking__c WHERE Id = :missed.Id].Status__c);
    }

    @IsTest
    static void invocableChecksSlots() {
        Charging_Station__c st = TestDataFactory.createStation('Invocable Station', true);
        Charging_Port__c p = TestDataFactory.createPort(st.Id, 'P1', true);
        Booking__c existing = TestDataFactory.createBooking(p.Id, TestDataFactory.slot(30, 10, 0), 60, ChargeGridConstants.VEHICLE_STANDARD);

        CheckSlotAvailability.Request busy = new CheckSlotAvailability.Request();
        busy.portId = p.Id;
        busy.startTime = TestDataFactory.slot(30, 10, 30);
        busy.endTime = TestDataFactory.slot(30, 11, 30);

        CheckSlotAvailability.Request free = new CheckSlotAvailability.Request();
        free.portId = p.Id;
        free.startTime = TestDataFactory.slot(30, 12, 0);
        free.endTime = TestDataFactory.slot(30, 13, 0);

        CheckSlotAvailability.Request self = new CheckSlotAvailability.Request();
        self.portId = p.Id;
        self.startTime = TestDataFactory.slot(30, 10, 0);
        self.endTime = TestDataFactory.slot(30, 11, 0);
        self.excludeBookingId = existing.Id;

        CheckSlotAvailability.Request incomplete = new CheckSlotAvailability.Request();

        List<CheckSlotAvailability.Result> results = CheckSlotAvailability.check(new List<CheckSlotAvailability.Request>{ busy, free, self, incomplete });
        Assert.areEqual(4, results.size());
        Assert.isFalse(results[0].isAvailable);
        Assert.isTrue(results[1].isAvailable);
        Assert.isTrue(results[2].isAvailable);
        Assert.isFalse(results[3].isAvailable);
        Assert.areEqual(0, CheckSlotAvailability.check(null).size());
    }
}
