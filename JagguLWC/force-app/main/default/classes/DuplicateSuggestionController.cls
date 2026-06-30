public with sharing class DuplicateSuggestionController {

    public class MatchResult {
        @AuraEnabled public String Id;
        @AuraEnabled public String Name;
        @AuraEnabled public String matchType;
        @AuraEnabled public String matchedFields;
        @AuraEnabled public Decimal matchScore;
    }

    @AuraEnabled(cacheable=false)
    public static List<MatchResult> checkDuplicates(Id recordId) {
        List<MatchResult> results = new List<MatchResult>();
        try {
            Contact current = [
                SELECT Id, FirstName, LastName, Email, Phone, Birthdate,
                       MailingPostalCode, Member_ID__c, AccountId
                FROM Contact
                WHERE Id = :recordId
                LIMIT 1
            ];

            Set<Id> excludeIds = new Set<Id>{ recordId };

            // Check dismissed suggestions stored on record
            List<Dismissed_Suggestion__c> dismissed = [
                SELECT Dismissed_Record_Id__c
                FROM Dismissed_Suggestion__c
                WHERE Source_Record_Id__c = :recordId
            ];
            for (Dismissed_Suggestion__c d : dismissed) {
                excludeIds.add(d.Dismissed_Record_Id__c);
            }

            List<Contact> candidates = [
                SELECT Id, Name, Email, Phone, Birthdate, MailingPostalCode, AccountId
                FROM Contact
                WHERE Id NOT IN :excludeIds
                AND (
                    Email = :current.Email
                    OR Phone = :current.Phone
                    OR (FirstName = :current.FirstName AND LastName = :current.LastName AND Birthdate = :current.Birthdate)
                    OR (MailingPostalCode = :current.MailingPostalCode AND LastName = :current.LastName)
                )
                LIMIT 5
            ];

            for (Contact c : candidates) {
                MatchResult m = new MatchResult();
                m.Id = c.Id;
                m.Name = c.Name;
                m.matchScore = 0;
                List<String> matchedFields = new List<String>();

                if (current.Email != null && current.Email == c.Email) {
                    matchedFields.add('Email');
                    m.matchScore += 40;
                }
                if (current.Phone != null && current.Phone == c.Phone) {
                    matchedFields.add('Phone');
                    m.matchScore += 30;
                }
                if (current.Birthdate != null && current.Birthdate == c.Birthdate) {
                    matchedFields.add('Date of Birth');
                    m.matchScore += 20;
                }
                if (current.MailingPostalCode != null && current.MailingPostalCode == c.MailingPostalCode) {
                    matchedFields.add('ZIP Code');
                    m.matchScore += 10;
                }

                m.matchedFields = String.join(matchedFields, ', ');
                m.matchType = (current.AccountId != null && current.AccountId == c.AccountId)
                    ? 'household' : 'duplicate';

                if (m.matchScore >= 30) {
                    results.add(m);
                }
            }
        } catch (Exception e) {
            // Return empty list on error — caller handles no-match state
        }
        return results;
    }

    @AuraEnabled
    public static void dismissSuggestion(Id recordId, List<Id> matchIds) {
        List<Dismissed_Suggestion__c> toInsert = new List<Dismissed_Suggestion__c>();
        for (Id matchId : matchIds) {
            toInsert.add(new Dismissed_Suggestion__c(
                Source_Record_Id__c = recordId,
                Dismissed_Record_Id__c = matchId
            ));
        }
        if (!toInsert.isEmpty()) {
            insert toInsert;
        }
    }
}
