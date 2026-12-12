/** Business logic for bookings. Bulk-safe: no SOQL/DML in loops. */
public with sharing class BookingService {

    public class BookingException extends Exception {}

    public static final String OVERLAP_MESSAGE = 'This charging port is already booked for the selected time window.';

    public static Decimal quote(String vehicleType, Decimal kWh, Datetime startTime) {
        return PricingStrategyFactory.getStrategy(vehicleType).calculate(kWh, startTime);
    }

    /** Before insert/update: price new bookings and re-price when pricing inputs change. */
    public static void applyPricing(List<Booking__c> bookings, Map<Id, Booking__c> oldMap) {
        for (Booking__c b : bookings) {
            Booking__c old = (oldMap == null || b.Id == null) ? null : oldMap.get(b.Id);
            Boolean needsPrice = old == null
                || b.Estimated_Cost__c == null
                || b.Estimated_kWh__c != old.Estimated_kWh__c
                || b.Vehicle_Type__c != old.Vehicle_Type__c
                || b.Start_Time__c != old.Start_Time__c;
            if (needsPrice) {
                b.Estimated_Cost__c = quote(b.Vehicle_Type__c, b.Estimated_kWh__c, b.Start_Time__c);
            }
        }
    }

    public static Boolean hasOverlap(Id portId, Datetime startTime, Datetime endTime, Id excludeBookingId) {
        if (portId == null || startTime == null || endTime == null) {
            return false;
        }
        List<String> inactive = ChargeGridConstants.INACTIVE_BOOKING_STATUSES;
        Integer total = [
            SELECT COUNT() FROM Booking__c
            WHERE Charging_Port__c = :portId
            AND Start_Time__c < :endTime
            AND End_Time__c > :startTime
            AND Status__c NOT IN :inactive
            AND Id != :excludeBookingId
            LIMIT 1
        ];
        return total > 0;
    }

    /** Used by the LWC controller: friendly pre-checks, then insert (the Flow is the last line of defence). */
    public static Booking__c createBooking(Booking__c booking) {
        if (booking.Start_Time__c == null || booking.End_Time__c == null || booking.End_Time__c <= booking.Start_Time__c) {
            throw new BookingException('End time must be after the start time.');
        }
        List<Charging_Port__c> ports = [
            SELECT Id, Status__c FROM Charging_Port__c WHERE Id = :booking.Charging_Port__c LIMIT 1
        ];
        if (ports.isEmpty()) {
            throw new BookingException('The selected charging port was not found.');
        }
        if (ports[0].Status__c == ChargeGridConstants.PORT_OUT_OF_SERVICE) {
            throw new BookingException('This charging port is out of service.');
        }
        if (hasOverlap(booking.Charging_Port__c, booking.Start_Time__c, booking.End_Time__c, null)) {
            throw new BookingException(OVERLAP_MESSAGE);
        }
        insert booking;
        return booking;
    }

    public static Booking__c checkIn(Id bookingId) {
        Booking__c b = loadBooking(bookingId);
        if (b.Status__c != ChargeGridConstants.BOOKING_REQUESTED && b.Status__c != ChargeGridConstants.BOOKING_CONFIRMED) {
            throw new BookingException('Only requested or confirmed bookings can be checked in.');
        }
        b.Checked_In__c = true;
        b.Status__c = ChargeGridConstants.BOOKING_IN_PROGRESS;
        update b;
        return b;
    }

    public static Booking__c cancel(Id bookingId) {
        Booking__c b = loadBooking(bookingId);
        if (b.Status__c == ChargeGridConstants.BOOKING_IN_PROGRESS || b.Status__c == ChargeGridConstants.BOOKING_COMPLETED) {
            throw new BookingException('A booking that has started or finished cannot be cancelled.');
        }
        b.Status__c = ChargeGridConstants.BOOKING_CANCELLED;
        update b;
        return b;
    }

    /** Keeps Charging_Port__c.Status__c in step with booking status changes (one query, one DML). */
    public static void syncPortStatus(Set<Id> occupyIds, Set<Id> releaseIds) {
        Set<Id> allIds = new Set<Id>(occupyIds);
        allIds.addAll(releaseIds);
        if (allIds.isEmpty()) {
            return;
        }
        List<Charging_Port__c> toUpdate = new List<Charging_Port__c>();
        for (Charging_Port__c p : [SELECT Id, Status__c FROM Charging_Port__c WHERE Id IN :allIds]) {
            String target = p.Status__c;
            if (releaseIds.contains(p.Id) && p.Status__c == ChargeGridConstants.PORT_OCCUPIED) {
                target = ChargeGridConstants.PORT_AVAILABLE;
            }
            if (occupyIds.contains(p.Id) && p.Status__c == ChargeGridConstants.PORT_AVAILABLE) {
                target = ChargeGridConstants.PORT_OCCUPIED;
            }
            if (target != p.Status__c) {
                p.Status__c = target;
                toUpdate.add(p);
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    private static Booking__c loadBooking(Id bookingId) {
        List<Booking__c> rows = [SELECT Id, Status__c, Checked_In__c FROM Booking__c WHERE Id = :bookingId LIMIT 1];
        if (rows.isEmpty()) {
            throw new BookingException('Booking not found.');
        }
        return rows[0];
    }
}
