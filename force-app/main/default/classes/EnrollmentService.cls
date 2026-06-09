/**
 * Service class for managing member enrollments in the MediShare platform.
 * Handles enrollment creation, status management, household setup,
 * and enrollment verification for the OmniStudio enrollment flow.
 */
public with sharing class EnrollmentService {

    public class EnrollmentResult {
        @AuraEnabled public Boolean isSuccess;
        @AuraEnabled public String enrollmentId;
        @AuraEnabled public String memberId;
        @AuraEnabled public String errorMessage;
        @AuraEnabled public Decimal monthlyShareAmount;
    }

    public class MemberInfo {
        @AuraEnabled public String firstName;
        @AuraEnabled public String lastName;
        @AuraEnabled public Date dateOfBirth;
        @AuraEnabled public String email;
        @AuraEnabled public String phone;
        @AuraEnabled public String streetAddress;
        @AuraEnabled public String city;
        @AuraEnabled public String state;
        @AuraEnabled public String postalCode;
    }

    /**
     * Create a new member enrollment with household account.
     * Called from the MemberEnrollment OmniScript submit step.
     */
    @AuraEnabled
    public static EnrollmentResult createEnrollment(
        MemberInfo primaryMember,
        Integer householdSize,
        String ahpTier,
        Boolean faithStatementAccepted,
        String preExistingConditions
    ) {
        EnrollmentResult result = new EnrollmentResult();
        Savepoint sp = Database.setSavepoint();

        try {
            Account household = new Account(
                Name = primaryMember.lastName + ' Household',
                BillingStreet = primaryMember.streetAddress,
                BillingCity = primaryMember.city,
                BillingState = primaryMember.state,
                BillingPostalCode = primaryMember.postalCode,
                BillingCountry = 'US',
                Phone = primaryMember.phone
            );
            insert household;

            Contact primaryContact = new Contact(
                AccountId = household.Id,
                FirstName = primaryMember.firstName,
                LastName = primaryMember.lastName,
                Birthdate = primaryMember.dateOfBirth,
                Email = primaryMember.email,
                Phone = primaryMember.phone,
                MailingStreet = primaryMember.streetAddress,
                MailingCity = primaryMember.city,
                MailingState = primaryMember.state,
                MailingPostalCode = primaryMember.postalCode
            );
            insert primaryContact;

            PricingCalculator.PricingEstimate pricing =
                PricingCalculator.calculateEstimate(householdSize, calculateAge(primaryMember.dateOfBirth), ahpTier);

            MemberEnrollment__c enrollment = new MemberEnrollment__c(
                Member__c = household.Id,
                Status__c = 'Pending',
                AHPTier__c = ahpTier,
                MonthlyShareAmount__c = pricing.monthlyShare,
                HouseholdSize__c = householdSize,
                FaithStatementAccepted__c = faithStatementAccepted,
                PrimaryContactEmail__c = primaryMember.email,
                PrimaryContactPhone__c = primaryMember.phone,
                PreExistingConditions__c = preExistingConditions,
                EnrollmentDate__c = Date.today()
            );
            insert enrollment;

            result.isSuccess = true;
            result.enrollmentId = enrollment.Id;
            result.memberId = household.Id;
            result.monthlyShareAmount = pricing.monthlyShare;

        } catch (Exception e) {
            Database.rollback(sp);
            result.isSuccess = false;
            result.errorMessage = e.getMessage();
        }

        return result;
    }

    /**
     * Verify that a member has active enrollment. Used by bill submission flow.
     */
    @AuraEnabled(cacheable=true)
    public static Map<String, Object> verifyMemberEnrollment(Id memberId) {
        Map<String, Object> verification = new Map<String, Object>();

        List<MemberEnrollment__c> enrollments = [
            SELECT Id, Status__c, AHPTier__c, MonthlyShareAmount__c,
                   HouseholdSize__c, EnrollmentDate__c
            FROM MemberEnrollment__c
            WHERE Member__c = :memberId AND Status__c = 'Active'
            ORDER BY EnrollmentDate__c DESC
            LIMIT 1
        ];

        if (enrollments.isEmpty()) {
            verification.put('IsActive', false);
            verification.put('Message', 'No active enrollment found');
            return verification;
        }

        MemberEnrollment__c enrollment = enrollments[0];
        verification.put('IsActive', true);
        verification.put('EnrollmentId', enrollment.Id);
        verification.put('AHPTier', enrollment.AHPTier__c);
        verification.put('MonthlyShare', enrollment.MonthlyShareAmount__c);
        verification.put('HouseholdSize', enrollment.HouseholdSize__c);
        verification.put('AHPRemaining', SharingEngine.getAHPRemaining(memberId));

        return verification;
    }

    /**
     * Activate a pending enrollment (admin action).
     */
    @AuraEnabled
    public static EnrollmentResult activateEnrollment(Id enrollmentId) {
        EnrollmentResult result = new EnrollmentResult();

        try {
            MemberEnrollment__c enrollment = [
                SELECT Id, Status__c, Member__c
                FROM MemberEnrollment__c
                WHERE Id = :enrollmentId
                LIMIT 1
            ];

            if (enrollment.Status__c != 'Pending') {
                result.isSuccess = false;
                result.errorMessage = 'Only pending enrollments can be activated';
                return result;
            }

            enrollment.Status__c = 'Active';
            enrollment.EnrollmentDate__c = Date.today();
            update enrollment;

            result.isSuccess = true;
            result.enrollmentId = enrollment.Id;
            result.memberId = enrollment.Member__c;

        } catch (Exception e) {
            result.isSuccess = false;
            result.errorMessage = e.getMessage();
        }

        return result;
    }

    /**
     * Get enrollment summary for member dashboard.
     */
    @AuraEnabled(cacheable=true)
    public static Map<String, Object> getMemberDashboardData(Id memberId) {
        Map<String, Object> dashboard = new Map<String, Object>();

        List<MemberEnrollment__c> enrollments = [
            SELECT Id, Status__c, AHPTier__c, MonthlyShareAmount__c,
                   HouseholdSize__c, EnrollmentDate__c, Member__r.Name
            FROM MemberEnrollment__c
            WHERE Member__c = :memberId AND Status__c = 'Active'
            ORDER BY EnrollmentDate__c DESC
            LIMIT 1
        ];

        if (!enrollments.isEmpty()) {
            MemberEnrollment__c e = enrollments[0];
            dashboard.put('MemberName', e.Member__r.Name);
            dashboard.put('EnrollmentStatus', e.Status__c);
            dashboard.put('AHPTier', e.AHPTier__c);
            dashboard.put('MonthlyShareAmount', e.MonthlyShareAmount__c);
            dashboard.put('EnrollmentDate', e.EnrollmentDate__c);
            dashboard.put('AHPRemaining', SharingEngine.getAHPRemaining(memberId));
        }

        Date yearStart = Date.newInstance(Date.today().year(), 1, 1);
        List<MedicalBill__c> recentBills = [
            SELECT Id, Name, DateOfService__c, BilledAmount__c, SharedAmount__c,
                   SharingStatus__c, Provider__r.Name
            FROM MedicalBill__c
            WHERE Member__c = :memberId
            ORDER BY DateOfService__c DESC
            LIMIT 5
        ];
        dashboard.put('RecentBills', recentBills);

        AggregateResult[] totals = [
            SELECT COUNT(Id) billCount,
                   SUM(BilledAmount__c) totalBilled,
                   SUM(SharedAmount__c) totalShared,
                   SUM(DiscountAmount__c) totalDiscount
            FROM MedicalBill__c
            WHERE Member__c = :memberId AND DateOfService__c >= :yearStart
        ];

        if (!totals.isEmpty()) {
            dashboard.put('TotalBillCount', totals[0].get('billCount'));
            dashboard.put('TotalBilledAmount', totals[0].get('totalBilled'));
            dashboard.put('TotalSharedAmount', totals[0].get('totalShared'));
            dashboard.put('TotalDiscountAmount', totals[0].get('totalDiscount'));
        }

        return dashboard;
    }

    private static Integer calculateAge(Date birthDate) {
        if (birthDate == null) return 30;
        Date today = Date.today();
        Integer age = today.year() - birthDate.year();
        if (today.month() < birthDate.month() ||
            (today.month() == birthDate.month() && today.day() < birthDate.day())) {
            age--;
        }
        return age;
    }
}
