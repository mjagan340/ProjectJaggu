/**
 * Pricing calculator for MediShare enrollment. Estimates monthly share amounts
 * based on household size, primary member age, and AHP tier selection.
 * Powers the "See My Savings" FlexCard and enrollment OmniScript pricing step.
 */
public with sharing class PricingCalculator {

    private static final Decimal AVG_INSURANCE_MONTHLY = 1437;

    public class PricingEstimate {
        @AuraEnabled public Decimal monthlyShare;
        @AuraEnabled public Decimal annualShare;
        @AuraEnabled public Decimal annualSavings;
        @AuraEnabled public Decimal savingsVsInsurance;
        @AuraEnabled public String ahpTier;
        @AuraEnabled public String ahpTierDisplay;
        @AuraEnabled public Integer householdSize;
        @AuraEnabled public Integer primaryAge;
    }

    public class TierComparison {
        @AuraEnabled public String tier;
        @AuraEnabled public String tierDisplay;
        @AuraEnabled public Decimal monthlyAmount;
        @AuraEnabled public Decimal annualAmount;
        @AuraEnabled public Decimal annualSavings;
        @AuraEnabled public Boolean isRecommended;
    }

    /**
     * Calculate pricing estimate for a specific configuration.
     * Called by the FC_PricingCalculator FlexCard.
     */
    @AuraEnabled(cacheable=true)
    public static PricingEstimate calculateEstimate(
        Integer householdSize, Integer primaryAge, String ahpTier
    ) {
        PricingEstimate estimate = new PricingEstimate();
        estimate.householdSize = householdSize != null ? householdSize : 1;
        estimate.primaryAge = primaryAge != null ? primaryAge : 30;
        estimate.ahpTier = ahpTier != null ? ahpTier : '6000';
        estimate.ahpTierDisplay = formatTierDisplay(estimate.ahpTier);

        Decimal baseRate = getBaseMonthlyRate(estimate.ahpTier);
        Decimal ageFactor = getAgeFactor(estimate.primaryAge);
        Decimal householdFactor = getHouseholdFactor(estimate.householdSize);

        estimate.monthlyShare = (baseRate * ageFactor * householdFactor).setScale(0);
        estimate.annualShare = estimate.monthlyShare * 12;

        Decimal insuranceAnnual = AVG_INSURANCE_MONTHLY * 12 * householdFactor;
        estimate.annualSavings = (insuranceAnnual - estimate.annualShare).setScale(0);
        estimate.savingsVsInsurance = estimate.annualSavings;

        return estimate;
    }

    /**
     * Get pricing comparison across all AHP tiers for a given household.
     */
    @AuraEnabled(cacheable=true)
    public static List<TierComparison> getAllTierPricing(Integer householdSize, Integer primaryAge) {
        List<TierComparison> tiers = new List<TierComparison>();
        List<String> tierValues = new List<String>{ '3000', '6000', '9000', '12000' };

        for (String tier : tierValues) {
            PricingEstimate est = calculateEstimate(householdSize, primaryAge, tier);

            TierComparison tc = new TierComparison();
            tc.tier = tier;
            tc.tierDisplay = formatTierDisplay(tier);
            tc.monthlyAmount = est.monthlyShare;
            tc.annualAmount = est.annualShare;
            tc.annualSavings = est.annualSavings;
            tc.isRecommended = (tier == '6000');
            tiers.add(tc);
        }

        return tiers;
    }

    /**
     * Quick estimate for a family of 4 at age 30 (used for marketing/landing page).
     */
    @AuraEnabled(cacheable=true)
    public static PricingEstimate getQuickEstimate() {
        return calculateEstimate(4, 30, '6000');
    }

    public class PricingOutput {
        @InvocableVariable public Decimal monthlyShare;
        @InvocableVariable public Decimal annualShare;
        @InvocableVariable public Decimal annualSavings;
        @InvocableVariable public String ahpTier;
    }

    /**
     * Callable from OmniStudio Integration Procedures and Flows.
     * Input: HouseholdSize, PrimaryAge, AHPTier
     * Output: MonthlyShare, AnnualShare, AnnualSavings
     */
    @InvocableMethod(label='Calculate Pricing' description='Calculate monthly share pricing for enrollment')
    public static List<PricingOutput> calculatePricingInvocable(List<PricingInput> inputs) {
        List<PricingOutput> results = new List<PricingOutput>();
        for (PricingInput input : inputs) {
            PricingEstimate est = calculateEstimate(input.householdSize, input.primaryAge, input.ahpTier);
            PricingOutput po = new PricingOutput();
            po.monthlyShare = est.monthlyShare;
            po.annualShare = est.annualShare;
            po.annualSavings = est.annualSavings;
            po.ahpTier = est.ahpTier;
            results.add(po);
        }
        return results;
    }

    public class PricingInput {
        @InvocableVariable(required=true) public Integer householdSize;
        @InvocableVariable(required=true) public Integer primaryAge;
        @InvocableVariable(required=true) public String ahpTier;
    }

    // --- Private helpers ---

    private static Decimal getBaseMonthlyRate(String ahpTier) {
        Map<String, Decimal> rates = new Map<String, Decimal>{
            '3000' => 399,
            '6000' => 299,
            '9000' => 229,
            '12000' => 179
        };
        return rates.containsKey(ahpTier) ? rates.get(ahpTier) : 299;
    }

    private static Decimal getAgeFactor(Integer age) {
        if (age < 18) return 1.0;
        if (age <= 29) return 0.85;
        if (age <= 39) return 1.0;
        if (age <= 49) return 1.2;
        if (age <= 59) return 1.5;
        return 1.8;
    }

    private static Decimal getHouseholdFactor(Integer size) {
        if (size <= 1) return 1.0;
        if (size == 2) return 1.7;
        if (size == 3) return 2.1;
        if (size == 4) return 2.4;
        if (size == 5) return 2.6;
        return 2.6 + ((size - 5) * 0.15);
    }

    private static String formatTierDisplay(String tier) {
        Map<String, String> displays = new Map<String, String>{
            '3000' => '$3,000',
            '6000' => '$6,000',
            '9000' => '$9,000',
            '12000' => '$12,000'
        };
        return displays.containsKey(tier) ? displays.get(tier) : '$' + tier;
    }
}
