/**
 * Service for searching and filtering providers in the MediShare network.
 * Supports geolocation-based proximity search, specialty filtering, 
 * network tier filtering, and accepting-new-patients filtering.
 */
public with sharing class ProviderSearchService {

    private static final Integer DEFAULT_RADIUS_MILES = 25;
    private static final Integer MAX_RESULTS = 100;

    public class SearchCriteria {
        @AuraEnabled public String specialty { get; set; }
        @AuraEnabled public String networkTier { get; set; }
        @AuraEnabled public String providerType { get; set; }
        @AuraEnabled public Boolean acceptingNewPatients { get; set; }
        @AuraEnabled public String city { get; set; }
        @AuraEnabled public String state { get; set; }
        @AuraEnabled public String postalCode { get; set; }
        @AuraEnabled public Decimal latitude { get; set; }
        @AuraEnabled public Decimal longitude { get; set; }
        @AuraEnabled public Integer radiusMiles { get; set; }
        @AuraEnabled public String searchText { get; set; }
    }

    public class ProviderResult {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String npi;
        @AuraEnabled public String specialty;
        @AuraEnabled public String providerType;
        @AuraEnabled public String networkTier;
        @AuraEnabled public Boolean acceptingNewPatients;
        @AuraEnabled public String streetAddress;
        @AuraEnabled public String city;
        @AuraEnabled public String state;
        @AuraEnabled public String postalCode;
        @AuraEnabled public String phone;
        @AuraEnabled public Decimal latitude;
        @AuraEnabled public Decimal longitude;
        @AuraEnabled public Decimal distanceMiles;
    }

    public class SearchResults {
        @AuraEnabled public List<ProviderResult> providers;
        @AuraEnabled public Integer totalCount;
        @AuraEnabled public String searchDescription;
    }

    /**
     * Search providers with flexible criteria. Callable from LWC and OmniStudio.
     */
    @AuraEnabled(cacheable=true)
    public static SearchResults searchProviders(SearchCriteria criteria) {
        if (criteria == null) {
            criteria = new SearchCriteria();
        }

        String query = 'SELECT Id, Name, NPI__c, Specialty__c, ProviderType__c, ' +
                       'NetworkTier__c, AcceptingNewPatients__c, StreetAddress__c, ' +
                       'City__c, State__c, PostalCode__c, Phone__c, Latitude__c, Longitude__c ' +
                       'FROM ProviderNetwork__c WHERE Id != null';

        List<Object> binds = new List<Object>();

        if (String.isNotBlank(criteria.specialty)) {
            query += ' AND Specialty__c = :specialty';
        }
        if (String.isNotBlank(criteria.networkTier)) {
            query += ' AND NetworkTier__c = :networkTier';
        }
        if (String.isNotBlank(criteria.providerType)) {
            query += ' AND ProviderType__c = :providerType';
        }
        if (criteria.acceptingNewPatients == true) {
            query += ' AND AcceptingNewPatients__c = true';
        }
        if (String.isNotBlank(criteria.city)) {
            query += ' AND City__c = :city';
        }
        if (String.isNotBlank(criteria.state)) {
            query += ' AND State__c = :state';
        }
        if (String.isNotBlank(criteria.postalCode)) {
            query += ' AND PostalCode__c = :postalCode';
        }
        if (String.isNotBlank(criteria.searchText)) {
            query += ' AND Name LIKE :searchPattern';
        }

        query += ' ORDER BY Name ASC LIMIT :maxResults';

        String specialty = criteria.specialty;
        String networkTier = criteria.networkTier;
        String providerType = criteria.providerType;
        String city = criteria.city;
        String state = criteria.state;
        String postalCode = criteria.postalCode;
        String searchPattern = String.isNotBlank(criteria.searchText)
            ? '%' + criteria.searchText + '%' : '';
        Integer maxResults = MAX_RESULTS;

        List<ProviderNetwork__c> providers = Database.query(query);

        SearchResults results = new SearchResults();
        results.providers = new List<ProviderResult>();
        results.totalCount = providers.size();
        results.searchDescription = buildSearchDescription(criteria);

        Boolean hasGeoLocation = (criteria.latitude != null && criteria.longitude != null);
        Integer radiusMiles = criteria.radiusMiles != null ? criteria.radiusMiles : DEFAULT_RADIUS_MILES;

        for (ProviderNetwork__c p : providers) {
            ProviderResult pr = mapToResult(p);

            if (hasGeoLocation && p.Latitude__c != null && p.Longitude__c != null) {
                pr.distanceMiles = calculateDistanceMiles(
                    criteria.latitude, criteria.longitude,
                    p.Latitude__c, p.Longitude__c
                );

                if (pr.distanceMiles > radiusMiles) {
                    continue;
                }
            }

            results.providers.add(pr);
        }

        if (hasGeoLocation) {
            results.providers.sort();
            results.totalCount = results.providers.size();
        }

        return results;
    }

    /**
     * Get provider details by ID. Callable from LWC.
     */
    @AuraEnabled(cacheable=true)
    public static ProviderResult getProviderDetails(Id providerId) {
        ProviderNetwork__c p = [
            SELECT Id, Name, NPI__c, Specialty__c, ProviderType__c,
                   NetworkTier__c, AcceptingNewPatients__c, StreetAddress__c,
                   City__c, State__c, PostalCode__c, Phone__c, Latitude__c, Longitude__c
            FROM ProviderNetwork__c
            WHERE Id = :providerId
            LIMIT 1
        ];
        return mapToResult(p);
    }

    /**
     * Get list of all available specialties for filter dropdowns.
     */
    @AuraEnabled(cacheable=true)
    public static List<String> getAvailableSpecialties() {
        List<String> specialties = new List<String>();
        for (AggregateResult ar : [
            SELECT Specialty__c
            FROM ProviderNetwork__c
            WHERE Specialty__c != null
            GROUP BY Specialty__c
            ORDER BY Specialty__c
        ]) {
            specialties.add((String) ar.get('Specialty__c'));
        }
        return specialties;
    }

    /**
     * Search providers near a specific location for the provider search map LWC.
     */
    @AuraEnabled
    public static SearchResults searchNearLocation(
        Decimal lat, Decimal lng, Integer radiusMiles, String specialty
    ) {
        SearchCriteria criteria = new SearchCriteria();
        criteria.latitude = lat;
        criteria.longitude = lng;
        criteria.radiusMiles = radiusMiles;
        criteria.specialty = specialty;
        return searchProviders(criteria);
    }

    // --- Private helpers ---

    private static ProviderResult mapToResult(ProviderNetwork__c p) {
        ProviderResult pr = new ProviderResult();
        pr.id = p.Id;
        pr.name = p.Name;
        pr.npi = p.NPI__c;
        pr.specialty = p.Specialty__c;
        pr.providerType = p.ProviderType__c;
        pr.networkTier = p.NetworkTier__c;
        pr.acceptingNewPatients = p.AcceptingNewPatients__c;
        pr.streetAddress = p.StreetAddress__c;
        pr.city = p.City__c;
        pr.state = p.State__c;
        pr.postalCode = p.PostalCode__c;
        pr.phone = p.Phone__c;
        pr.latitude = p.Latitude__c;
        pr.longitude = p.Longitude__c;
        return pr;
    }

    /**
     * Haversine formula for distance calculation between two lat/lng points.
     */
    private static Decimal calculateDistanceMiles(
        Decimal lat1, Decimal lon1, Decimal lat2, Decimal lon2
    ) {
        Decimal earthRadiusMiles = 3958.8;

        Decimal dLat = toRadians(lat2 - lat1);
        Decimal dLon = toRadians(lon2 - lon1);

        Decimal a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
                    Math.cos(toRadians(lat1)) * Math.cos(toRadians(lat2)) *
                    Math.sin(dLon / 2) * Math.sin(dLon / 2);

        Decimal c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));

        return (earthRadiusMiles * c).setScale(1);
    }

    private static Decimal toRadians(Decimal degrees) {
        return degrees * Math.PI / 180;
    }

    private static String buildSearchDescription(SearchCriteria criteria) {
        List<String> parts = new List<String>{ 'Providers' };

        if (String.isNotBlank(criteria.specialty)) {
            parts.add('specializing in ' + criteria.specialty);
        }
        if (String.isNotBlank(criteria.city)) {
            parts.add('in ' + criteria.city);
        }
        if (String.isNotBlank(criteria.state)) {
            parts.add(criteria.state);
        }
        if (String.isNotBlank(criteria.networkTier)) {
            parts.add('(' + criteria.networkTier + ' network)');
        }

        return String.join(parts, ' ');
    }
}
