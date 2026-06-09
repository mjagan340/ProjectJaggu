@IsTest
private class EDI278ServiceTest {

    @TestSetup
    static void setupTestData() {
        Account memberAcct = new Account(Name = 'Test Household');
        insert memberAcct;

        ProviderNetwork__c provider = new ProviderNetwork__c(
            Name = 'Dr. Smith Medical',
            NPI__c = '1234567890',
            Specialty__c = 'InternalMedicine',
            NetworkTier__c = 'Preferred',
            AcceptingNewPatients__c = true,
            City__c = 'Orlando',
            State__c = 'FL',
            PostalCode__c = '32801'
        );
        insert provider;

        PriorAuthorization__c pa = new PriorAuthorization__c(
            Member__c = memberAcct.Id,
            Status__c = 'Draft',
            ServiceType__c = 'Outpatient',
            CertificationType__c = 'Initial',
            ProcedureCodes__c = '27447',
            DiagnosisCodes__c = 'M17.11',
            RequestingProvider__c = provider.Id,
            ServicingProvider__c = provider.Id,
            EffectiveStartDate__c = Date.today().addDays(7),
            EffectiveEndDate__c = Date.today().addDays(14),
            EstimatedAmount__c = 35000.00
        );
        insert pa;
    }

    @IsTest
    static void testGenerate278Request() {
        EDI278Service.AuthorizationRequest request = new EDI278Service.AuthorizationRequest();
        request.memberLastName = 'Smith';
        request.memberFirstName = 'John';
        request.subscriberId = 'MEM001';
        request.requestingProviderName = 'Dr. Jones';
        request.requestingProviderNPI = '1234567890';
        request.servicingProviderName = 'Orlando Surgery Center';
        request.servicingProviderNPI = '0987654321';
        request.serviceType = 'Outpatient';
        request.certType = 'Initial';
        request.procedureCodes = new List<String>{ '27447' };
        request.diagnosisCodes = new List<String>{ 'M17.11' };
        request.serviceStartDate = Date.today().addDays(7);
        request.serviceEndDate = Date.today().addDays(14);
        request.estimatedAmount = 35000.00;

        Test.startTest();
        String x12Payload = EDI278Service.generate278Request(request);
        Test.stopTest();

        System.assertNotEquals(null, x12Payload, 'X12 payload should not be null');
        System.assert(x12Payload.contains('ISA'), 'Should contain ISA segment');
        System.assert(x12Payload.contains('ST*278'), 'Should contain ST*278 segment');
        System.assert(x12Payload.contains('BHT'), 'Should contain BHT segment');
        System.assert(x12Payload.contains('UM'), 'Should contain UM segment');
        System.assert(x12Payload.contains('27447'), 'Should contain procedure code');
        System.assert(x12Payload.contains('M17.11'), 'Should contain diagnosis code');
        System.assert(x12Payload.contains('IEA'), 'Should contain IEA trailer');
    }

    @IsTest
    static void testParse278Response() {
        String sampleResponse =
            'ISA*00*          *00*          *ZZ*CLEARINGHOUSE  *ZZ*MEDISHARE      *260101*1200*^*00501*000000001*0*P*:~' +
            'GS*HI*CLEARINGHOUSE*MEDISHARE*20260101*1200*1*X*005010X217~' +
            'ST*278*0001*005010X217~' +
            'BHT*0007*11*TRACK123*20260101*120000*18~' +
            'HL*1**20*1~' +
            'NM1*X3*2*CLEARINGHOUSE*****46*CLR001~' +
            'HL*2*1*21*1~' +
            'NM1*1P*2*DR JONES*****XX*1234567890~' +
            'HL*3*2*22*1~' +
            'NM1*IL*1*SMITH*JOHN****MI*MEM001~' +
            'HL*4*3*23*0~' +
            'UM*HS*I*7~' +
            'HCR*A1*REF12345~' +
            'DTP*472*RD8*20260108-20260115~' +
            'SE*14*0001~' +
            'GE*1*1~' +
            'IEA*1*000000001~';

        Test.startTest();
        EDI278Service.AuthorizationResponse response = EDI278Service.parse278Response(sampleResponse);
        Test.stopTest();

        System.assertEquals('A1', response.actionCode, 'Action code should be A1');
        System.assertEquals('Approved', response.status, 'Status should be Approved');
        System.assertEquals('REF12345', response.referenceId, 'Reference ID should match');
        System.assertEquals('TRACK123', response.trackingId, 'Tracking ID should match');
        System.assertEquals(true, response.isSuccess, 'Response should be successful');
    }

    @IsTest
    static void testParse278DeniedResponse() {
        String sampleResponse =
            'ISA*00*          *00*          *ZZ*CLEARINGHOUSE  *ZZ*MEDISHARE      *260101*1200*^*00501*000000002*0*P*:~' +
            'GS*HI*CLEARINGHOUSE*MEDISHARE*20260101*1200*2*X*005010X217~' +
            'ST*278*0002*005010X217~' +
            'BHT*0007*11*TRACK456*20260101*120000*18~' +
            'HL*1**20*1~' +
            'NM1*X3*2*CLEARINGHOUSE*****46*CLR001~' +
            'HL*2*1*21*1~' +
            'HL*3*2*22*0~' +
            'UM*HS*I*7~' +
            'HCR*A3*REF99999~' +
            'SE*10*0002~' +
            'GE*1*2~' +
            'IEA*1*000000002~';

        Test.startTest();
        EDI278Service.AuthorizationResponse response = EDI278Service.parse278Response(sampleResponse);
        Test.stopTest();

        System.assertEquals('A3', response.actionCode, 'Action code should be A3');
        System.assertEquals('Denied', response.status, 'Status should be Denied');
        System.assertEquals(true, response.isSuccess, 'Parse should succeed even for denial');
    }

    @IsTest
    static void testParserSegmentBuilding() {
        EDI278Parser.EDISegment isa = EDI278Parser.buildISA('SENDER', 'RECEIVER', '1');
        System.assertEquals('ISA', isa.segmentId, 'Should be ISA segment');
        System.assert(isa.serialize().startsWith('ISA*'), 'Should serialize properly');

        EDI278Parser.EDISegment gs = EDI278Parser.buildGS('SENDER', 'RECEIVER', '1');
        System.assertEquals('GS', gs.segmentId, 'Should be GS segment');

        EDI278Parser.EDISegment st = EDI278Parser.buildST('1');
        System.assert(st.serialize().contains('278'), 'ST should contain 278');

        EDI278Parser.EDISegment um = EDI278Parser.buildUM('HS', 'I', '7');
        System.assertEquals('UM', um.segmentId, 'Should be UM segment');

        EDI278Parser.EDISegment hcr = EDI278Parser.buildHCR('A1', 'REF001');
        System.assertEquals('HCR', hcr.segmentId, 'Should be HCR segment');

        EDI278Parser.EDISegment nm1 = EDI278Parser.buildNM1('IL', '1', 'Smith', 'John', 'MI', 'MEM001');
        System.assert(nm1.serialize().contains('Smith'), 'NM1 should contain name');

        EDI278Parser.EDISegment hi = EDI278Parser.buildHI(new List<String>{ 'M17.11', 'M25.511' });
        System.assertEquals('HI', hi.segmentId, 'Should be HI segment');
    }

    @IsTest
    static void testParserActionCodeMapping() {
        System.assertEquals('Approved', EDI278Parser.mapActionCodeToStatus('A1'));
        System.assertEquals('Modified', EDI278Parser.mapActionCodeToStatus('A2'));
        System.assertEquals('Denied', EDI278Parser.mapActionCodeToStatus('A3'));
        System.assertEquals('Pending', EDI278Parser.mapActionCodeToStatus('A4'));
        System.assertEquals('Pending', EDI278Parser.mapActionCodeToStatus('XX'));

        System.assertEquals('Certified/Approved', EDI278Parser.getActionCodeDescription('A1'));
        System.assertEquals('Not Certified/Denied', EDI278Parser.getActionCodeDescription('A3'));
        System.assertEquals('Unknown', EDI278Parser.getActionCodeDescription('ZZ'));
    }

    @IsTest
    static void testSendRequestWithMock() {
        PriorAuthorization__c pa = [SELECT Id FROM PriorAuthorization__c LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new EDI278MockCallout());

        Test.startTest();
        List<EDI278Service.InvocableAuthResponse> responses =
            EDI278Service.sendRequests(new List<Id>{ pa.Id });
        Test.stopTest();

        System.assertEquals(1, responses.size(), 'Should return one response');
        System.assertEquals(true, responses[0].isSuccess, 'Mock should return success');
    }

    private class EDI278MockCallout implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody(
                'ISA*00*          *00*          *ZZ*CLEARINGHOUSE  *ZZ*MEDISHARE      *260101*1200*^*00501*000000001*0*P*:~' +
                'GS*HI*CLEARINGHOUSE*MEDISHARE*20260101*1200*1*X*005010X217~' +
                'ST*278*0001*005010X217~' +
                'BHT*0007*15*ACK001*20260101*120000~' +
                'SE*4*0001~' +
                'GE*1*1~' +
                'IEA*1*000000001~'
            );
            return res;
        }
    }
}
