public with sharing class AhpController {

    public class AhpData {
        @AuraEnabled public Decimal ahpMet;
        @AuraEnabled public Decimal ahpRemaining;
        @AuraEnabled public Decimal ahpTotal;
    }

    @AuraEnabled(cacheable=true)
    public static AhpData getAhpData(Id recordId) {
        AhpData result = new AhpData();
        try {
            Account household = [
                SELECT AHP_Met__c, AHP_Remaining__c, AHP_Total__c
                FROM Account
                WHERE Id = :recordId
                LIMIT 1
            ];
            result.ahpMet = household.AHP_Met__c != null ? household.AHP_Met__c : 0;
            result.ahpRemaining = household.AHP_Remaining__c != null ? household.AHP_Remaining__c : 0;
            result.ahpTotal = household.AHP_Total__c != null ? household.AHP_Total__c : 0;
        } catch (QueryException e) {
            result.ahpMet = 0;
            result.ahpRemaining = 0;
            result.ahpTotal = 0;
        }
        return result;
    }
}
