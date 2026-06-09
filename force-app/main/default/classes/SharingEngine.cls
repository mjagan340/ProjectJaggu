/**
 * Core business logic for the MediShare health care sharing model.
 * Calculates member monthly share amounts, determines bill eligibility,
 * applies network discounts, and distributes shared amounts across the member pool.
 */
public with sharing class SharingEngine {

    private static final Map<String, Decimal> NETWORK_DISCOUNT_RATES = new Map<String, Decimal>{
        'Preferred' => 0.40,
        'Standard' => 0.25,
        'OutOfNetwork' => 0.00
    };

    private static final Map<String, Decimal> AHP_TIERS = new Map<String, Decimal>{
        '3000' => 3000,
        '6000' => 6000,
        '9000' => 9000,
        '12000' => 12000
    };

    public class SharingResult {
        @AuraEnabled public Decimal billedAmount;
        @AuraEnabled public Decimal discountAmount;
        @AuraEnabled public Decimal eligibleAmount;
        @AuraEnabled public Decimal memberResponsibility;
        @AuraEnabled public Decimal sharedAmount;
        @AuraEnabled public Boolean isEligible;
        @AuraEnabled public String ineligibilityReason;
    }

    public class MonthlyShareCalculation {
        @AuraEnabled public Decimal monthlyAmount;
        @AuraEnabled public String ahpTier;
        @AuraEnabled public Integer householdSize;
        @AuraEnabled public Decimal annualEstimate;
    }

    /**
     * Calculate sharing breakdown for a medical bill.
     */
    @AuraEnabled(cacheable=false)
    public static SharingResult calculateBillSharing(Id medicalBillId) {
        MedicalBill__c bill = [
            SELECT Id, BilledAmount__c, Provider__r.NetworkTier__c,
                   Member__c, PriorAuthorization__c, PriorAuthorization__r.Status__c,
                   DateOfService__c, ProcedureCodes__c
            FROM MedicalBill__c
            WHERE Id = :medicalBillId
            LIMIT 1
        ];

        return calculateSharing(bill);
    }

    /**
     * Process a batch of bills for sharing eligibility and amount calculation.
     */
    public static List<SharingResult> processBillBatch(List<Id> billIds) {
        List<MedicalBill__c> bills = [
            SELECT Id, BilledAmount__c, Provider__r.NetworkTier__c,
                   Member__c, PriorAuthorization__c, PriorAuthorization__r.Status__c,
                   DateOfService__c, ProcedureCodes__c
            FROM MedicalBill__c
            WHERE Id IN :billIds
        ];

        List<SharingResult> results = new List<SharingResult>();
        for (MedicalBill__c bill : bills) {
            results.add(calculateSharing(bill));
        }
        return results;
    }

    /**
     * Apply sharing calculation results to bill records and update them.
     */
    public static void applyAndSaveSharingResults(List<Id> billIds) {
        List<MedicalBill__c> bills = [
            SELECT Id, BilledAmount__c, Provider__r.NetworkTier__c,
                   Member__c, PriorAuthorization__c, PriorAuthorization__r.Status__c,
                   DateOfService__c, ProcedureCodes__c
            FROM MedicalBill__c
            WHERE Id IN :billIds
        ];

        Map<Id, MemberEnrollment__c> enrollmentMap = getActiveEnrollments(bills);
        List<MedicalBill__c> toUpdate = new List<MedicalBill__c>();

        for (MedicalBill__c bill : bills) {
            SharingResult result = calculateSharing(bill);
            MemberEnrollment__c enrollment = enrollmentMap.get(bill.Member__c);

            bill.DiscountAmount__c = result.discountAmount;
            bill.EligibleAmount__c = result.eligibleAmount;
            bill.MemberResponsibility__c = result.memberResponsibility;
            bill.SharedAmount__c = result.sharedAmount;

            if (result.isEligible) {
                bill.SharingStatus__c = 'Eligible';
            } else {
                bill.SharingStatus__c = 'Denied';
                bill.Notes__c = result.ineligibilityReason;
            }

            toUpdate.add(bill);
        }

        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    /**
     * Calculate the monthly share amount for a given household configuration.
     */
    @AuraEnabled(cacheable=true)
    public static MonthlyShareCalculation calculateMonthlyShare(
        Integer householdSize, Integer primaryAge, String ahpTier
    ) {
        MonthlyShareCalculation calc = new MonthlyShareCalculation();
        calc.householdSize = householdSize;
        calc.ahpTier = ahpTier;

        Decimal baseRate = getBaseRate(ahpTier);
        Decimal ageFactor = getAgeFactor(primaryAge);
        Decimal householdFactor = getHouseholdFactor(householdSize);

        calc.monthlyAmount = (baseRate * ageFactor * householdFactor).setScale(2);
        calc.annualEstimate = calc.monthlyAmount * 12;

        return calc;
    }

    /**
     * Get year-to-date AHP usage for a member.
     */
    public static Decimal getYTDAHPUsage(Id memberId) {
        Date yearStart = Date.newInstance(Date.today().year(), 1, 1);

        AggregateResult[] results = [
            SELECT SUM(MemberResponsibility__c) totalAhp
            FROM MedicalBill__c
            WHERE Member__c = :memberId
              AND DateOfService__c >= :yearStart
              AND SharingStatus__c IN ('Eligible', 'Shared', 'PartiallyShared')
        ];

        if (!results.isEmpty() && results[0].get('totalAhp') != null) {
            return (Decimal)results[0].get('totalAhp');
        }
        return 0;
    }

    /**
     * Get remaining AHP balance for a member.
     */
    @AuraEnabled(cacheable=true)
    public static Decimal getAHPRemaining(Id memberId) {
        MemberEnrollment__c enrollment = getActiveEnrollment(memberId);
        if (enrollment == null) return 0;

        Decimal ahpTotal = AHP_TIERS.containsKey(enrollment.AHPTier__c)
            ? AHP_TIERS.get(enrollment.AHPTier__c) : 0;
        Decimal used = getYTDAHPUsage(memberId);

        return Math.max(0, ahpTotal - used);
    }

    // --- Private methods ---

    private static SharingResult calculateSharing(MedicalBill__c bill) {
        SharingResult result = new SharingResult();
        result.billedAmount = bill.BilledAmount__c != null ? bill.BilledAmount__c : 0;
        result.isEligible = true;

        if (!isServiceEligible(bill)) {
            result.isEligible = false;
            result.ineligibilityReason = 'Service is not eligible for sharing per MediShare guidelines';
            result.discountAmount = 0;
            result.eligibleAmount = 0;
            result.memberResponsibility = result.billedAmount;
            result.sharedAmount = 0;
            return result;
        }

        String networkTier = bill.Provider__r != null ? bill.Provider__r.NetworkTier__c : 'OutOfNetwork';
        Decimal discountRate = NETWORK_DISCOUNT_RATES.containsKey(networkTier)
            ? NETWORK_DISCOUNT_RATES.get(networkTier) : 0;

        result.discountAmount = (result.billedAmount * discountRate).setScale(2);
        result.eligibleAmount = result.billedAmount - result.discountAmount;

        MemberEnrollment__c enrollment = getActiveEnrollment(bill.Member__c);
        if (enrollment == null) {
            result.isEligible = false;
            result.ineligibilityReason = 'No active enrollment found for this member';
            result.memberResponsibility = result.billedAmount;
            result.sharedAmount = 0;
            return result;
        }

        Decimal ahpTotal = AHP_TIERS.containsKey(enrollment.AHPTier__c)
            ? AHP_TIERS.get(enrollment.AHPTier__c) : 0;
        Decimal ahpUsed = getYTDAHPUsage(bill.Member__c);
        Decimal ahpRemaining = Math.max(0, ahpTotal - ahpUsed);

        if (ahpRemaining >= result.eligibleAmount) {
            result.memberResponsibility = result.eligibleAmount;
            result.sharedAmount = 0;
        } else {
            result.memberResponsibility = ahpRemaining;
            result.sharedAmount = result.eligibleAmount - ahpRemaining;
        }

        return result;
    }

    private static Boolean isServiceEligible(MedicalBill__c bill) {
        if (bill.DateOfService__c == null) return false;
        if (bill.BilledAmount__c == null || bill.BilledAmount__c <= 0) return false;
        if (bill.DateOfService__c > Date.today()) return false;
        return true;
    }

    private static MemberEnrollment__c getActiveEnrollment(Id memberId) {
        List<MemberEnrollment__c> enrollments = [
            SELECT Id, AHPTier__c, MonthlyShareAmount__c, HouseholdSize__c, Status__c
            FROM MemberEnrollment__c
            WHERE Member__c = :memberId AND Status__c = 'Active'
            ORDER BY EnrollmentDate__c DESC
            LIMIT 1
        ];
        return enrollments.isEmpty() ? null : enrollments[0];
    }

    private static Map<Id, MemberEnrollment__c> getActiveEnrollments(List<MedicalBill__c> bills) {
        Set<Id> memberIds = new Set<Id>();
        for (MedicalBill__c bill : bills) {
            memberIds.add(bill.Member__c);
        }

        Map<Id, MemberEnrollment__c> enrollmentMap = new Map<Id, MemberEnrollment__c>();
        for (MemberEnrollment__c e : [
            SELECT Id, Member__c, AHPTier__c, MonthlyShareAmount__c, HouseholdSize__c
            FROM MemberEnrollment__c
            WHERE Member__c IN :memberIds AND Status__c = 'Active'
            ORDER BY EnrollmentDate__c DESC
        ]) {
            if (!enrollmentMap.containsKey(e.Member__c)) {
                enrollmentMap.put(e.Member__c, e);
            }
        }
        return enrollmentMap;
    }

    private static Decimal getBaseRate(String ahpTier) {
        Map<String, Decimal> rates = new Map<String, Decimal>{
            '3000' => 399,
            '6000' => 299,
            '9000' => 229,
            '12000' => 179
        };
        return rates.containsKey(ahpTier) ? rates.get(ahpTier) : 299;
    }

    private static Decimal getAgeFactor(Integer age) {
        if (age == null || age < 18) return 1.0;
        if (age <= 29) return 0.85;
        if (age <= 39) return 1.0;
        if (age <= 49) return 1.2;
        if (age <= 59) return 1.5;
        return 1.8;
    }

    private static Decimal getHouseholdFactor(Integer size) {
        if (size == null || size <= 1) return 1.0;
        if (size == 2) return 1.7;
        if (size == 3) return 2.1;
        if (size == 4) return 2.4;
        if (size == 5) return 2.6;
        return 2.6 + ((size - 5) * 0.15);
    }
}
