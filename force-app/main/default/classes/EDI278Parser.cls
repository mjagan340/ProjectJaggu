/**
 * Utility class for parsing and building X12 EDI 278 segments.
 * Handles segment separation, element extraction, and data type conversions
 * for the Health Care Services Review transaction set.
 */
public with sharing class EDI278Parser {

    public static final String ELEMENT_SEPARATOR = '*';
    public static final String SEGMENT_TERMINATOR = '~';
    public static final String COMPONENT_SEPARATOR = ':';
    public static final String REPETITION_SEPARATOR = '^';

    public class EDISegment {
        public String segmentId;
        public List<String> elements;

        public EDISegment(String segmentId) {
            this.segmentId = segmentId;
            this.elements = new List<String>();
        }

        public EDISegment(String segmentId, List<String> elements) {
            this.segmentId = segmentId;
            this.elements = elements;
        }

        public String getElement(Integer index) {
            if (index >= 0 && index < elements.size()) {
                return elements[index];
            }
            return '';
        }

        public Integer getElementAsInteger(Integer index) {
            String val = getElement(index);
            return String.isNotBlank(val) ? Integer.valueOf(val) : null;
        }

        public Decimal getElementAsDecimal(Integer index) {
            String val = getElement(index);
            return String.isNotBlank(val) ? Decimal.valueOf(val) : null;
        }

        public Date getElementAsDate(Integer index) {
            String val = getElement(index);
            if (String.isBlank(val) || val.length() != 8) {
                return null;
            }
            return Date.newInstance(
                Integer.valueOf(val.substring(0, 4)),
                Integer.valueOf(val.substring(4, 6)),
                Integer.valueOf(val.substring(6, 8))
            );
        }

        public String serialize() {
            List<String> parts = new List<String>{ segmentId };
            parts.addAll(elements);
            return String.join(parts, ELEMENT_SEPARATOR) + SEGMENT_TERMINATOR;
        }
    }

    public class ParsedTransaction {
        public EDISegment isa;
        public EDISegment gs;
        public EDISegment st;
        public EDISegment bht;
        public List<HierarchicalLoop> loops;
        public EDISegment se;
        public EDISegment ge;
        public EDISegment iea;
        public List<EDISegment> allSegments;

        public ParsedTransaction() {
            this.loops = new List<HierarchicalLoop>();
            this.allSegments = new List<EDISegment>();
        }
    }

    public class HierarchicalLoop {
        public EDISegment hl;
        public String levelCode;
        public List<EDISegment> segments;
        public List<HierarchicalLoop> children;

        public HierarchicalLoop() {
            this.segments = new List<EDISegment>();
            this.children = new List<HierarchicalLoop>();
        }

        public EDISegment findSegment(String segmentId) {
            for (EDISegment seg : segments) {
                if (seg.segmentId == segmentId) {
                    return seg;
                }
            }
            return null;
        }

        public List<EDISegment> findAllSegments(String segmentId) {
            List<EDISegment> found = new List<EDISegment>();
            for (EDISegment seg : segments) {
                if (seg.segmentId == segmentId) {
                    found.add(seg);
                }
            }
            return found;
        }
    }

    /**
     * Parse a raw X12 EDI string into a structured ParsedTransaction.
     */
    public static ParsedTransaction parseTransaction(String rawEdi) {
        ParsedTransaction txn = new ParsedTransaction();

        String cleaned = rawEdi.replaceAll('\\r\\n|\\r|\\n', '');
        List<String> rawSegments = cleaned.split('\\' + SEGMENT_TERMINATOR);

        Map<String, HierarchicalLoop> hlMap = new Map<String, HierarchicalLoop>();

        for (String rawSeg : rawSegments) {
            rawSeg = rawSeg.trim();
            if (String.isBlank(rawSeg)) continue;

            List<String> parts = rawSeg.split('\\' + ELEMENT_SEPARATOR);
            if (parts.isEmpty()) continue;

            String segId = parts[0].trim();
            List<String> elements = new List<String>();
            for (Integer i = 1; i < parts.size(); i++) {
                elements.add(parts[i]);
            }

            EDISegment seg = new EDISegment(segId, elements);
            txn.allSegments.add(seg);

            if (segId == 'ISA') { txn.isa = seg; }
            else if (segId == 'GS') { txn.gs = seg; }
            else if (segId == 'ST') { txn.st = seg; }
            else if (segId == 'BHT') { txn.bht = seg; }
            else if (segId == 'SE') { txn.se = seg; }
            else if (segId == 'GE') { txn.ge = seg; }
            else if (segId == 'IEA') { txn.iea = seg; }
            else if (segId == 'HL') {
                HierarchicalLoop hlLoop = new HierarchicalLoop();
                hlLoop.hl = seg;
                hlLoop.levelCode = seg.getElement(2);

                String hlId = seg.getElement(0);
                String parentId = seg.getElement(1);

                hlMap.put(hlId, hlLoop);

                if (String.isNotBlank(parentId) && hlMap.containsKey(parentId)) {
                    hlMap.get(parentId).children.add(hlLoop);
                } else {
                    txn.loops.add(hlLoop);
                }
            } else {
                if (!hlMap.isEmpty()) {
                    List<String> keys = new List<String>(hlMap.keySet());
                    String lastKey = keys[keys.size() - 1];
                    hlMap.get(lastKey).segments.add(seg);
                }
            }
        }

        return txn;
    }

    /**
     * Build an ISA (Interchange Control Header) segment.
     */
    public static EDISegment buildISA(String senderId, String receiverId, String controlNumber) {
        EDISegment isa = new EDISegment('ISA');
        isa.elements = new List<String>{
            '00',                                       // ISA01: Auth Info Qualifier
            '          ',                               // ISA02: Auth Info (10 spaces)
            '00',                                       // ISA03: Security Info Qualifier
            '          ',                               // ISA04: Security Info (10 spaces)
            'ZZ',                                       // ISA05: Sender Qualifier
            padRight(senderId, 15),                     // ISA06: Sender ID
            'ZZ',                                       // ISA07: Receiver Qualifier
            padRight(receiverId, 15),                   // ISA08: Receiver ID
            Datetime.now().format('yyMMdd'),            // ISA09: Date
            Datetime.now().format('HHmm'),              // ISA10: Time
            REPETITION_SEPARATOR,                       // ISA11: Repetition Separator
            '00501',                                    // ISA12: Version
            padLeft(controlNumber, 9, '0'),             // ISA13: Control Number
            '0',                                        // ISA14: Ack Requested
            'P',                                        // ISA15: Usage (P=Production)
            COMPONENT_SEPARATOR                         // ISA16: Component Separator
        };
        return isa;
    }

    /**
     * Build a GS (Functional Group Header) segment.
     */
    public static EDISegment buildGS(String senderId, String receiverId, String controlNumber) {
        EDISegment gs = new EDISegment('GS');
        gs.elements = new List<String>{
            'HI',                                       // GS01: Functional ID (HI = Health Care)
            senderId,                                    // GS02: Sender Code
            receiverId,                                  // GS03: Receiver Code
            Datetime.now().format('yyyyMMdd'),           // GS04: Date
            Datetime.now().format('HHmm'),               // GS05: Time
            controlNumber,                               // GS06: Group Control Number
            'X',                                         // GS07: Responsible Agency
            '005010X217'                                  // GS08: Version (278 implementation)
        };
        return gs;
    }

    /**
     * Build an ST (Transaction Set Header) segment for 278.
     */
    public static EDISegment buildST(String controlNumber) {
        EDISegment st = new EDISegment('ST');
        st.elements = new List<String>{
            '278',                                       // ST01: Transaction Set ID
            padLeft(controlNumber, 4, '0'),              // ST02: Control Number
            '005010X217'                                  // ST03: Implementation Convention
        };
        return st;
    }

    /**
     * Build a BHT (Beginning of Hierarchical Transaction) segment.
     */
    public static EDISegment buildBHT(String referenceId, String transactionType) {
        EDISegment bht = new EDISegment('BHT');
        bht.elements = new List<String>{
            '0007',                                      // BHT01: Hierarchical Structure Code
            transactionType,                             // BHT02: Transaction Set Purpose (13=Request, 11=Response)
            referenceId,                                 // BHT03: Reference ID
            Datetime.now().format('yyyyMMdd'),            // BHT04: Date
            Datetime.now().format('HHmmss'),              // BHT05: Time
            '18'                                          // BHT06: Transaction Type Code (18=Re-admission)
        };
        return bht;
    }

    /**
     * Build an HL (Hierarchical Level) segment.
     */
    public static EDISegment buildHL(String hlId, String parentId, String levelCode, String childCode) {
        EDISegment hl = new EDISegment('HL');
        hl.elements = new List<String>{
            hlId,
            parentId != null ? parentId : '',
            levelCode,
            childCode
        };
        return hl;
    }

    /**
     * Build a UM (Health Care Services Review Information) segment.
     */
    public static EDISegment buildUM(String requestCategory, String certType, String serviceType) {
        EDISegment um = new EDISegment('UM');
        um.elements = new List<String>{
            requestCategory,     // UM01: Request Category (AR=Admission Review, HS=Health Services Review, SC=Specialty Care Review)
            certType,            // UM02: Certification Type (I=Initial, R=Renewal, S=Revised)
            serviceType          // UM03: Service Type Code
        };
        return um;
    }

    /**
     * Build an HCR (Health Care Services Review) segment - used in 278 Response.
     */
    public static EDISegment buildHCR(String actionCode, String referenceId) {
        EDISegment hcr = new EDISegment('HCR');
        hcr.elements = new List<String>{
            actionCode,          // HCR01: Action Code (A1=Certified, A2=Certified with changes, A3=Not Certified, A4=Pended, A6=Modified)
            referenceId          // HCR02: Reference Identification
        };
        return hcr;
    }

    /**
     * Build an NM1 (Individual or Organizational Name) segment.
     */
    public static EDISegment buildNM1(String entityCode, String entityType, String lastName,
                                       String firstName, String idQualifier, String id) {
        EDISegment nm1 = new EDISegment('NM1');
        nm1.elements = new List<String>{
            entityCode,          // NM101: Entity Identifier Code
            entityType,          // NM102: Entity Type (1=Person, 2=Organization)
            lastName != null ? lastName : '',
            firstName != null ? firstName : '',
            '',                  // NM105: Middle Name
            '',                  // NM106: Prefix
            '',                  // NM107: Suffix
            idQualifier != null ? idQualifier : '',
            id != null ? id : ''
        };
        return nm1;
    }

    /**
     * Build a DTP (Date/Time Period) segment.
     */
    public static EDISegment buildDTP(String qualifier, String formatQualifier, String dateValue) {
        EDISegment dtp = new EDISegment('DTP');
        dtp.elements = new List<String>{
            qualifier,           // DTP01: Date/Time Qualifier
            formatQualifier,     // DTP02: Format Qualifier (D8=Date, RD8=Range)
            dateValue
        };
        return dtp;
    }

    /**
     * Build an SV1 (Professional Service) segment.
     */
    public static EDISegment buildSV1(String procedureCode, Decimal amount, String unitCode, Decimal quantity) {
        EDISegment sv1 = new EDISegment('SV1');
        sv1.elements = new List<String>{
            'HC' + COMPONENT_SEPARATOR + procedureCode,   // SV101: Composite procedure code
            String.valueOf(amount),                        // SV102: Monetary Amount
            unitCode,                                      // SV103: Unit Code (UN=Unit)
            String.valueOf(quantity),                       // SV104: Quantity
            '',                                             // SV105: Facility Code
            '',                                             // SV106: (not used)
            ''                                              // SV107: Diagnosis Code Pointer
        };
        return sv1;
    }

    /**
     * Build a HI (Health Care Information Codes) segment for diagnosis.
     */
    public static EDISegment buildHI(List<String> diagnosisCodes) {
        EDISegment hi = new EDISegment('HI');
        for (Integer i = 0; i < diagnosisCodes.size() && i < 12; i++) {
            String qualifier = (i == 0) ? 'ABK' : 'ABF';
            hi.elements.add(qualifier + COMPONENT_SEPARATOR + diagnosisCodes[i]);
        }
        return hi;
    }

    /**
     * Build SE (Transaction Set Trailer) segment.
     */
    public static EDISegment buildSE(Integer segmentCount, String controlNumber) {
        EDISegment se = new EDISegment('SE');
        se.elements = new List<String>{
            String.valueOf(segmentCount),
            padLeft(controlNumber, 4, '0')
        };
        return se;
    }

    /**
     * Build GE (Functional Group Trailer) segment.
     */
    public static EDISegment buildGE(String controlNumber) {
        EDISegment ge = new EDISegment('GE');
        ge.elements = new List<String>{
            '1',
            controlNumber
        };
        return ge;
    }

    /**
     * Build IEA (Interchange Control Trailer) segment.
     */
    public static EDISegment buildIEA(String controlNumber) {
        EDISegment iea = new EDISegment('IEA');
        iea.elements = new List<String>{
            '1',
            padLeft(controlNumber, 9, '0')
        };
        return iea;
    }

    /**
     * Serialize a list of segments into an X12 EDI string.
     */
    public static String serializeSegments(List<EDISegment> segments) {
        List<String> lines = new List<String>();
        for (EDISegment seg : segments) {
            lines.add(seg.serialize());
        }
        return String.join(lines, '\n');
    }

    /**
     * Extract HCR action code description.
     */
    public static String getActionCodeDescription(String actionCode) {
        Map<String, String> descriptions = new Map<String, String>{
            'A1' => 'Certified/Approved',
            'A2' => 'Certified with Changes/Modified',
            'A3' => 'Not Certified/Denied',
            'A4' => 'Pended',
            'A5' => 'Partial Certification',
            'A6' => 'Modified'
        };
        return descriptions.containsKey(actionCode) ? descriptions.get(actionCode) : 'Unknown';
    }

    /**
     * Map HCR action code to PriorAuthorization__c Status__c picklist value.
     */
    public static String mapActionCodeToStatus(String actionCode) {
        Map<String, String> statusMap = new Map<String, String>{
            'A1' => 'Approved',
            'A2' => 'Modified',
            'A3' => 'Denied',
            'A4' => 'Pending',
            'A5' => 'Modified',
            'A6' => 'Modified'
        };
        return statusMap.containsKey(actionCode) ? statusMap.get(actionCode) : 'Pending';
    }

    private static String padRight(String input, Integer length) {
        if (input == null) input = '';
        while (input.length() < length) {
            input += ' ';
        }
        return input.substring(0, length);
    }

    private static String padLeft(String input, Integer length, String padChar) {
        if (input == null) input = '';
        while (input.length() < length) {
            input = padChar + input;
        }
        return input.substring(0, length);
    }
}
