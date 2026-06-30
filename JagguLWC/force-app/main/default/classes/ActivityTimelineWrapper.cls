public class ActivityTimelineWrapper implements Comparable {
    @AuraEnabled public String id;
    @AuraEnabled public String recordId;
    @AuraEnabled public String type;
    @AuraEnabled public String title;
    @AuraEnabled public String subtitle;
    @AuraEnabled public String description;
    @AuraEnabled public String activityDate;
    @AuraEnabled public String billNumber;
    @AuraEnabled public String careType;
    @AuraEnabled public String serviceDate;
    @AuraEnabled public String paymentStatus;

    public Integer compareTo(Object other) {
        ActivityTimelineWrapper o = (ActivityTimelineWrapper) other;
        if (this.activityDate == null && o.activityDate == null) return 0;
        if (this.activityDate == null) return 1;
        if (o.activityDate == null) return -1;
        return o.activityDate.compareTo(this.activityDate);
    }
}
