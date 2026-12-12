/** Template-method base: shared base-price and peak logic; subclasses supply the discount rule. */
public abstract with sharing class BasePricing implements PricingStrategy {

    public Decimal calculate(Decimal kWh, Datetime startTime) {
        if (kWh == null || kWh <= 0) {
            return 0;
        }
        Decimal amount = kWh * ChargeGridSettings.standardRate();
        if (isPeak(startTime)) {
            amount = amount * ChargeGridSettings.peakMultiplier();
        }
        return applyDiscount(amount).setScale(2);
    }

    public abstract String name();

    protected abstract Decimal applyDiscount(Decimal amount);

    /** Peak window is [peakStartHour, peakEndHour) in the running user's time zone. */
    @TestVisible
    protected virtual Boolean isPeak(Datetime startTime) {
        if (startTime == null) {
            return false;
        }
        Integer h = startTime.hour();
        return h >= ChargeGridSettings.peakStartHour() && h < ChargeGridSettings.peakEndHour();
    }
}
