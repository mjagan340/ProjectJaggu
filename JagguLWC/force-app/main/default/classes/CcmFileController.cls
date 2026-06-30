public with sharing class CcmFileController {

    @AuraEnabled(cacheable=true)
    public static List<ContentDocument> getRelatedFiles(Id recordId) {
        List<ContentDocumentLink> links = [
            SELECT ContentDocumentId
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :recordId
            ORDER BY SystemModstamp DESC
            LIMIT 50
        ];
        if (links.isEmpty()) return new List<ContentDocument>();

        Set<Id> docIds = new Set<Id>();
        for (ContentDocumentLink cdl : links) {
            docIds.add(cdl.ContentDocumentId);
        }

        return [
            SELECT Id, Title, FileExtension, ContentSize, LastModifiedDate
            FROM ContentDocument
            WHERE Id IN :docIds
            ORDER BY LastModifiedDate DESC
        ];
    }

    @AuraEnabled
    public static Id uploadFile(Id recordId, String fileName, String base64Data, String contentType) {
        ContentVersion cv = new ContentVersion();
        cv.Title = fileName;
        cv.PathOnClient = fileName;
        cv.VersionData = EncodingUtil.base64Decode(base64Data);
        cv.IsMajorVersion = true;
        insert cv;

        Id contentDocId = [
            SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id
        ].ContentDocumentId;

        ContentDocumentLink cdl = new ContentDocumentLink();
        cdl.ContentDocumentId = contentDocId;
        cdl.LinkedEntityId = recordId;
        cdl.ShareType = 'V';
        cdl.Visibility = 'AllUsers';
        insert cdl;

        return contentDocId;
    }

    @AuraEnabled
    public static void deleteFile(Id contentDocumentId) {
        delete [SELECT Id FROM ContentDocument WHERE Id = :contentDocumentId LIMIT 1];
    }
}
