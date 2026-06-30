public with sharing class ActivityTimelineController {

    @AuraEnabled(cacheable=true)
    public static List<ActivityTimelineWrapper> getActivityTimeline(
        Id recordId, Integer maxItems, Integer offset
    ) {
        Integer limitVal = (maxItems != null) ? maxItems : 20;
        Integer offsetVal = (offset != null) ? offset : 0;
        List<ActivityTimelineWrapper> timeline = new List<ActivityTimelineWrapper>();

        timeline.addAll(getTasks(recordId, limitVal));
        timeline.addAll(getEmails(recordId, limitVal));
        timeline.addAll(getBills(recordId, limitVal));
        timeline.addAll(getCases(recordId, limitVal));
        timeline.addAll(getInteractions(recordId, limitVal));

        timeline.sort();

        if (offsetVal >= timeline.size()) return new List<ActivityTimelineWrapper>();
        Integer endIndex = Math.min(offsetVal + limitVal, timeline.size());
        List<ActivityTimelineWrapper> page = new List<ActivityTimelineWrapper>();
        for (Integer i = offsetVal; i < endIndex; i++) {
            page.add(timeline[i]);
        }
        return page;
    }

    private static List<ActivityTimelineWrapper> getTasks(Id recordId, Integer lim) {
        List<ActivityTimelineWrapper> items = new List<ActivityTimelineWrapper>();
        for (Task t : [
            SELECT Id, Subject, Description, ActivityDate, Status, WhoId
            FROM Task
            WHERE WhoId = :recordId
            ORDER BY ActivityDate DESC
            LIMIT :lim
        ]) {
            ActivityTimelineWrapper w = new ActivityTimelineWrapper();
            w.id = t.Id;
            w.recordId = t.Id;
            w.type = 'Call';
            w.title = String.isNotBlank(t.Subject) ? t.Subject : 'Task';
            w.subtitle = t.Status;
            w.description = t.Description;
            w.activityDate = t.ActivityDate != null ? String.valueOf(t.ActivityDate) : null;
            items.add(w);
        }
        return items;
    }

    private static List<ActivityTimelineWrapper> getEmails(Id recordId, Integer lim) {
        List<ActivityTimelineWrapper> items = new List<ActivityTimelineWrapper>();
        for (EmailMessage e : [
            SELECT Id, Subject, TextBody, MessageDate, ToAddress, RelatedToId
            FROM EmailMessage
            WHERE RelatedToId = :recordId
            ORDER BY MessageDate DESC
            LIMIT :lim
        ]) {
            ActivityTimelineWrapper w = new ActivityTimelineWrapper();
            w.id = e.Id;
            w.recordId = e.Id;
            w.type = 'Email';
            w.title = String.isNotBlank(e.Subject) ? e.Subject : 'Email';
            w.subtitle = 'To: ' + (e.ToAddress != null ? e.ToAddress : '');
            w.description = e.TextBody != null ? e.TextBody.abbreviate(200) : null;
            w.activityDate = e.MessageDate != null ? String.valueOf(e.MessageDate) : null;
            items.add(w);
        }
        return items;
    }

    private static List<ActivityTimelineWrapper> getBills(Id recordId, Integer lim) {
        List<ActivityTimelineWrapper> items = new List<ActivityTimelineWrapper>();
        for (Bill__c b : [
            SELECT Id, Name, Provider__c, Care_Type__c, Date_of_Service__c, Payment_Status__c, Received_Date__c, Bill_Amount__c
            FROM Bill__c
            WHERE Member__c = :recordId
            ORDER BY Received_Date__c DESC
            LIMIT :lim
        ]) {
            ActivityTimelineWrapper w = new ActivityTimelineWrapper();
            w.id = b.Id;
            w.recordId = b.Id;
            w.type = 'Bill';
            w.title = 'Bill Received';
            w.subtitle = 'Bill sent by ' + (b.Provider__c != null ? b.Provider__c : 'Unknown Provider');
            w.billNumber = b.Name;
            w.careType = b.Care_Type__c;
            w.serviceDate = b.Date_of_Service__c != null ? String.valueOf(b.Date_of_Service__c) : null;
            w.paymentStatus = b.Payment_Status__c;
            w.activityDate = b.Received_Date__c != null ? String.valueOf(b.Received_Date__c) : null;
            items.add(w);
        }
        return items;
    }

    private static List<ActivityTimelineWrapper> getCases(Id recordId, Integer lim) {
        List<ActivityTimelineWrapper> items = new List<ActivityTimelineWrapper>();
        for (Case c : [
            SELECT Id, CaseNumber, Subject, Description, Status, CreatedDate
            FROM Case
            WHERE ContactId = :recordId
            ORDER BY CreatedDate DESC
            LIMIT :lim
        ]) {
            ActivityTimelineWrapper w = new ActivityTimelineWrapper();
            w.id = c.Id;
            w.recordId = c.Id;
            w.type = 'Case';
            w.title = 'Case ' + c.CaseNumber;
            w.subtitle = c.Subject;
            w.description = c.Description;
            w.activityDate = c.CreatedDate != null ? String.valueOf(c.CreatedDate) : null;
            items.add(w);
        }
        return items;
    }

    private static List<ActivityTimelineWrapper> getInteractions(Id recordId, Integer lim) {
        List<ActivityTimelineWrapper> items = new List<ActivityTimelineWrapper>();
        for (Interaction__c i : [
            SELECT Id, Name, Interaction_Type__c, Call_Reason__c, Interaction_Notes__c, CreatedDate
            FROM Interaction__c
            WHERE Member__c = :recordId
            ORDER BY CreatedDate DESC
            LIMIT :lim
        ]) {
            ActivityTimelineWrapper w = new ActivityTimelineWrapper();
            w.id = i.Id;
            w.recordId = i.Id;
            w.type = 'Call';
            w.title = i.Interaction_Type__c != null ? i.Interaction_Type__c : 'Interaction';
            w.subtitle = i.Call_Reason__c;
            w.description = i.Interaction_Notes__c;
            w.activityDate = i.CreatedDate != null ? String.valueOf(i.CreatedDate) : null;
            items.add(w);
        }
        return items;
    }
}
