/**
 * Service class for generating and sending X12 EDI 278 prior authorization requests,
 * and parsing inbound 278 responses. Orchestrates the full round-trip with a
 * clearinghouse via Named Credential.
 */
public with sharing class EDI278Service {

    private static final String NAMED_CREDENTIAL = 'callout:EDI_Clearinghouse';
    private static final String SENDER_ID = 'MEDISHARE';
    private static final String RECEIVER_ID = 'CLEARINGHOUSE';

    public class EDI278Exception extends Exception {}

    public class AuthorizationRequest {
        public Id priorAuthId;
        public String memberLastName;
        public String memberFirstName;
        public String memberId;
        public String subscriberId;
        public Date memberDob;
        public String requestingProviderName;
        public String requestingProviderNPI;
        public String servicingProviderName;
        public String servicingProviderNPI;
        public String serviceType;
        public String certType;
        public List<String> procedureCodes;
        public List<String> diagnosisCodes;
        public Date serviceStartDate;
        public Date serviceEndDate;
        public Decimal estimatedAmount;
        public String clinicalNotes;
    }

    public class AuthorizationResponse {
        public String trackingId;
        public String actionCode;
        public String actionDescription;
        public String referenceId;
        public String status;
        public Date effectiveStartDate;
        public Date effectiveEndDate;
        public String rawResponse;
        public Boolean isSuccess;
        public String errorMessage;
    }

    /**
     * Build a complete X12 278 request transaction from an AuthorizationRequest.
     */
    public static String generate278Request(AuthorizationRequest request) {
        String controlNumber = generateControlNumber();
        List<EDI278Parser.EDISegment> segments = new List<EDI278Parser.EDISegment>();

        segments.add(EDI278Parser.buildISA(SENDER_ID, RECEIVER_ID, controlNumber));
        segments.add(EDI278Parser.buildGS(SENDER_ID, RECEIVER_ID, controlNumber));
        segments.add(EDI278Parser.buildST(controlNumber));
        segments.add(EDI278Parser.buildBHT(controlNumber, '13'));

        // HL Loop 1: Information Source (Utilization Management Organization)
        segments.add(EDI278Parser.buildHL('1', null, '20', '1'));
        segments.add(EDI278Parser.buildNM1('X3', '2', SENDER_ID, null, '46', SENDER_ID));

        // HL Loop 2: Information Receiver (Payer/Clearinghouse)
        segments.add(EDI278Parser.buildHL('2', '1', '21', '1'));
        segments.add(EDI278Parser.buildNM1('1P', '2', request.requestingProviderName, null, 'XX', request.requestingProviderNPI));

        // HL Loop 3: Subscriber
        segments.add(EDI278Parser.buildHL('3', '2', '22', '1'));
        segments.add(EDI278Parser.buildNM1('IL', '1', request.memberLastName, request.memberFirstName, 'MI', request.subscriberId));

        if (request.memberDob != null) {
            segments.add(EDI278Parser.buildDTP('096', 'D8', formatDate(request.memberDob)));
        }

        // HL Loop 4: Patient (if different from subscriber, otherwise reuse subscriber)
        segments.add(EDI278Parser.buildHL('4', '3', '23', '0'));

        // UM Segment: Health Care Services Review Information
        String certTypeCode = mapCertificationType(request.certType);
        String serviceTypeCode = mapServiceType(request.serviceType);
        segments.add(EDI278Parser.buildUM('HS', certTypeCode, serviceTypeCode));

        // Service dates
        if (request.serviceStartDate != null) {
            String dateRange = formatDate(request.serviceStartDate);
            if (request.serviceEndDate != null) {
                dateRange += '-' + formatDate(request.serviceEndDate);
                segments.add(EDI278Parser.buildDTP('472', 'RD8', dateRange));
            } else {
                segments.add(EDI278Parser.buildDTP('472', 'D8', dateRange));
            }
        }

        // Diagnosis codes
        if (request.diagnosisCodes != null && !request.diagnosisCodes.isEmpty()) {
            segments.add(EDI278Parser.buildHI(request.diagnosisCodes));
        }

        // Servicing provider
        if (String.isNotBlank(request.servicingProviderNPI)) {
            segments.add(EDI278Parser.buildNM1('SJ', '2', request.servicingProviderName, null, 'XX', request.servicingProviderNPI));
        }

        // Procedure codes
        if (request.procedureCodes != null) {
            for (String procCode : request.procedureCodes) {
                Decimal amt = request.estimatedAmount != null ? request.estimatedAmount : 0;
                segments.add(EDI278Parser.buildSV1(procCode, amt, 'UN', 1));
            }
        }

        // Trailers
        Integer segmentCount = segments.size() + 1; // +1 for SE itself
        segments.add(EDI278Parser.buildSE(segmentCount, controlNumber));
        segments.add(EDI278Parser.buildGE(controlNumber));
        segments.add(EDI278Parser.buildIEA(controlNumber));

        return EDI278Parser.serializeSegments(segments);
    }

    public class InvocableAuthResponse {
        @InvocableVariable public String trackingId;
        @InvocableVariable public Boolean isSuccess;
        @InvocableVariable public String errorMessage;
        @InvocableVariable public String status;
    }

    /**
     * Send a 278 request to the clearinghouse and process the acknowledgment.
     * Invocable from OmniStudio Integration Procedures and Flows.
     */
    @InvocableMethod(label='Send EDI 278 Request' description='Sends a prior authorization request via EDI 278 to the clearinghouse')
    public static List<InvocableAuthResponse> sendRequests(List<Id> priorAuthIds) {
        List<InvocableAuthResponse> responses = new List<InvocableAuthResponse>();

        for (Id paId : priorAuthIds) {
            AuthorizationResponse result = generateAndSend278Request(paId);
            InvocableAuthResponse ir = new InvocableAuthResponse();
            ir.trackingId = result.trackingId;
            ir.isSuccess = result.isSuccess;
            ir.errorMessage = result.errorMessage;
            ir.status = result.status;
            responses.add(ir);
        }

        return responses;
    }

    /**
     * Generate and send a 278 request for a specific PriorAuthorization__c record.
     */
    public static AuthorizationResponse generateAndSend278Request(Id priorAuthId) {
        AuthorizationResponse response = new AuthorizationResponse();
        response.isSuccess = false;

        try {
            PriorAuthorization__c pa = [
                SELECT Id, Member__c, Member__r.Name, Member__r.PersonEmail,
                       Status__c, ServiceType__c, ProcedureCodes__c, DiagnosisCodes__c,
                       RequestingProvider__c, RequestingProvider__r.Name, RequestingProvider__r.NPI__c,
                       ServicingProvider__c, ServicingProvider__r.Name, ServicingProvider__r.NPI__c,
                       CertificationType__c, EffectiveStartDate__c, EffectiveEndDate__c,
                       EstimatedAmount__c, ClinicalNotes__c
                FROM PriorAuthorization__c
                WHERE Id = :priorAuthId
                LIMIT 1
            ];

            AuthorizationRequest request = buildRequestFromRecord(pa);
            String x12Payload = generate278Request(request);

            String trackingId = generateControlNumber();
            response.trackingId = trackingId;

            HttpResponse httpResp = sendTolearinghouse(x12Payload);

            if (httpResp.getStatusCode() == 200) {
                response.isSuccess = true;
                response.rawResponse = httpResp.getBody();

                pa.Status__c = 'Submitted';
                pa.X12TrackingId__c = trackingId;
                pa.RequestDate__c = Datetime.now();
                update pa;
            } else {
                response.errorMessage = 'Clearinghouse returned HTTP ' + httpResp.getStatusCode() + ': ' + httpResp.getBody();
            }
        } catch (Exception e) {
            response.errorMessage = e.getMessage();
        }

        return response;
    }

    /**
     * Parse an inbound 278 response and update the PriorAuthorization__c record.
     */
    public static AuthorizationResponse parse278Response(String rawResponse) {
        AuthorizationResponse response = new AuthorizationResponse();
        response.rawResponse = rawResponse;

        try {
            EDI278Parser.ParsedTransaction txn = EDI278Parser.parseTransaction(rawResponse);

            String trackingId = '';
            if (txn.bht != null) {
                trackingId = txn.bht.getElement(2);
            }
            response.trackingId = trackingId;

            for (EDI278Parser.HierarchicalLoop hlLoop : txn.loops) {
                searchForHCR(hlLoop, response);
            }

            if (String.isNotBlank(response.actionCode)) {
                response.status = EDI278Parser.mapActionCodeToStatus(response.actionCode);
                response.actionDescription = EDI278Parser.getActionCodeDescription(response.actionCode);
                response.isSuccess = true;

                updatePriorAuthFromResponse(response);
            } else {
                response.isSuccess = false;
                response.errorMessage = 'No HCR segment found in 278 response';
            }
        } catch (Exception e) {
            response.isSuccess = false;
            response.errorMessage = 'Parse error: ' + e.getMessage();
        }

        return response;
    }

    /**
     * Process an inbound 278 response received via Platform Event.
     */
    public static void processInboundResponse(String rawResponse, String trackingId) {
        AuthorizationResponse response = parse278Response(rawResponse);

        if (String.isNotBlank(trackingId)) {
            response.trackingId = trackingId;
        }

        if (response.isSuccess) {
            updatePriorAuthFromResponse(response);
            publishStatusChangeEvent(response);
        }
    }

    // --- Private helpers ---

    private static AuthorizationRequest buildRequestFromRecord(PriorAuthorization__c pa) {
        AuthorizationRequest req = new AuthorizationRequest();
        req.priorAuthId = pa.Id;
        req.memberId = pa.Member__c;
        req.subscriberId = pa.Member__c;

        if (pa.Member__r != null) {
            List<String> nameParts = pa.Member__r.Name.split(' ', 2);
            req.memberFirstName = nameParts.size() > 0 ? nameParts[0] : '';
            req.memberLastName = nameParts.size() > 1 ? nameParts[1] : nameParts[0];
        }

        if (pa.RequestingProvider__r != null) {
            req.requestingProviderName = pa.RequestingProvider__r.Name;
            req.requestingProviderNPI = pa.RequestingProvider__r.NPI__c;
        }

        if (pa.ServicingProvider__r != null) {
            req.servicingProviderName = pa.ServicingProvider__r.Name;
            req.servicingProviderNPI = pa.ServicingProvider__r.NPI__c;
        }

        req.serviceType = pa.ServiceType__c;
        req.certType = pa.CertificationType__c;
        req.estimatedAmount = pa.EstimatedAmount__c;
        req.clinicalNotes = pa.ClinicalNotes__c;
        req.serviceStartDate = pa.EffectiveStartDate__c;
        req.serviceEndDate = pa.EffectiveEndDate__c;

        if (String.isNotBlank(pa.ProcedureCodes__c)) {
            req.procedureCodes = pa.ProcedureCodes__c.split(',');
            for (Integer i = 0; i < req.procedureCodes.size(); i++) {
                req.procedureCodes[i] = req.procedureCodes[i].trim();
            }
        }

        if (String.isNotBlank(pa.DiagnosisCodes__c)) {
            req.diagnosisCodes = pa.DiagnosisCodes__c.split(',');
            for (Integer i = 0; i < req.diagnosisCodes.size(); i++) {
                req.diagnosisCodes[i] = req.diagnosisCodes[i].trim();
            }
        }

        return req;
    }

    private static void searchForHCR(EDI278Parser.HierarchicalLoop hlLoop, AuthorizationResponse response) {
        EDI278Parser.EDISegment hcr = hlLoop.findSegment('HCR');
        if (hcr != null) {
            response.actionCode = hcr.getElement(0);
            response.referenceId = hcr.getElement(1);
        }

        EDI278Parser.EDISegment dtp = hlLoop.findSegment('DTP');
        if (dtp != null) {
            String dateVal = dtp.getElement(2);
            if (String.isNotBlank(dateVal) && dateVal.contains('-')) {
                List<String> dates = dateVal.split('-');
                response.effectiveStartDate = parseEdiDate(dates[0]);
                if (dates.size() > 1) {
                    response.effectiveEndDate = parseEdiDate(dates[1]);
                }
            } else if (String.isNotBlank(dateVal)) {
                response.effectiveStartDate = parseEdiDate(dateVal);
            }
        }

        for (EDI278Parser.HierarchicalLoop child : hlLoop.children) {
            if (response.actionCode == null) {
                searchForHCR(child, response);
            }
        }
    }

    private static void updatePriorAuthFromResponse(AuthorizationResponse response) {
        if (String.isBlank(response.trackingId)) return;

        List<PriorAuthorization__c> records = [
            SELECT Id, Status__c, HCRActionCode__c, X12ResponseRefId__c,
                   ResponseDate__c, EffectiveStartDate__c, EffectiveEndDate__c
            FROM PriorAuthorization__c
            WHERE X12TrackingId__c = :response.trackingId
            LIMIT 1
        ];

        if (records.isEmpty()) return;

        PriorAuthorization__c pa = records[0];
        pa.Status__c = response.status;
        pa.HCRActionCode__c = response.actionCode;
        pa.X12ResponseRefId__c = response.referenceId;
        pa.ResponseDate__c = Datetime.now();

        if (response.effectiveStartDate != null) {
            pa.EffectiveStartDate__c = response.effectiveStartDate;
        }
        if (response.effectiveEndDate != null) {
            pa.EffectiveEndDate__c = response.effectiveEndDate;
        }

        update pa;
    }

    private static void publishStatusChangeEvent(AuthorizationResponse response) {
        PriorAuthStatusChange__e evt = new PriorAuthStatusChange__e();
        evt.TrackingId__c = response.trackingId;
        evt.ActionCode__c = response.actionCode;
        evt.Status__c = response.status;
        evt.ResponseRefId__c = response.referenceId;

        EventBus.publish(evt);
    }

    private static HttpResponse sendTolearinghouse(String x12Payload) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(NAMED_CREDENTIAL + '/api/v1/transactions/278');
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/edi-x12');
        req.setHeader('Accept', 'application/edi-x12');
        req.setBody(x12Payload);
        req.setTimeout(120000);

        Http http = new Http();
        return http.send(req);
    }

    private static String generateControlNumber() {
        Long timestamp = Datetime.now().getTime();
        return String.valueOf(Math.mod(timestamp, 999999999));
    }

    private static String formatDate(Date d) {
        return String.valueOf(d.year()) +
               String.valueOf(d.month()).leftPad(2, '0') +
               String.valueOf(d.day()).leftPad(2, '0');
    }

    private static Date parseEdiDate(String ediDate) {
        if (String.isBlank(ediDate) || ediDate.length() != 8) return null;
        try {
            return Date.newInstance(
                Integer.valueOf(ediDate.substring(0, 4)),
                Integer.valueOf(ediDate.substring(4, 6)),
                Integer.valueOf(ediDate.substring(6, 8))
            );
        } catch (Exception e) {
            return null;
        }
    }

    private static String mapCertificationType(String certType) {
        Map<String, String> certMap = new Map<String, String>{
            'Initial' => 'I',
            'Renewal' => 'R',
            'Revised' => 'S',
            'Cancel' => 'C'
        };
        return certMap.containsKey(certType) ? certMap.get(certType) : 'I';
    }

    private static String mapServiceType(String serviceType) {
        Map<String, String> serviceMap = new Map<String, String>{
            'Inpatient' => '2',
            'Outpatient' => '7',
            'Imaging' => 'BN',
            'DME' => '12',
            'Specialist' => '3',
            'HomeHealth' => '42',
            'Rehabilitation' => 'BH',
            'MentalHealth' => 'MH',
            'Other' => '1'
        };
        return serviceMap.containsKey(serviceType) ? serviceMap.get(serviceType) : '1';
    }
}
