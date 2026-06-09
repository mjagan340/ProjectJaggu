/**
 * Controller for the googlePlace LWC. Provides address autocomplete
 * predictions and place details via the Google Places API.
 * Set the API key in GoogleAPIKey custom label or replace the placeholder below.
 */
public with sharing class AddressSearchController {

    private static final String PLACES_BASE_URL = 'https://maps.googleapis.com/maps/api/place';
    private static final String API_KEY = 'REPLACE_WITH_GOOGLE_API_KEY';

    @AuraEnabled
    public static String getAddressRecommendations(String searchText) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(PLACES_BASE_URL + '/autocomplete/json?input=' +
            EncodingUtil.urlEncode(searchText, 'UTF-8') +
            '&types=address&key=' + API_KEY);
        req.setMethod('GET');
        req.setTimeout(60000);

        Http http = new Http();
        HttpResponse res = http.send(req);

        if (res.getStatusCode() != 200) {
            throw new AuraHandledException('Google Places API error: HTTP ' + res.getStatusCode());
        }
        return res.getBody();
    }

    @AuraEnabled
    public static String getAddressDetails(String placeId) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(PLACES_BASE_URL + '/details/json?place_id=' +
            EncodingUtil.urlEncode(placeId, 'UTF-8') +
            '&fields=address_components,formatted_address,geometry&key=' + API_KEY);
        req.setMethod('GET');
        req.setTimeout(60000);

        Http http = new Http();
        HttpResponse res = http.send(req);

        if (res.getStatusCode() != 200) {
            throw new AuraHandledException('Google Places API error: HTTP ' + res.getStatusCode());
        }
        return res.getBody();
    }
}
