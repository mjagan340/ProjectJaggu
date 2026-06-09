/**
 * Trigger on EDI278Response__e platform event to process inbound
 * 278 responses from the clearinghouse asynchronously.
 */
trigger EDI278ResponseTrigger on EDI278Response__e (after insert) {
    for (EDI278Response__e evt : Trigger.New) {
        EDI278Service.processInboundResponse(evt.RawPayload__c, evt.TrackingId__c);
    }
}
