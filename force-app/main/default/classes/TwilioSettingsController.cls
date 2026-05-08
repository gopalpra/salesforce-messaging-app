global with sharing class TwilioSettingsController {

    private static final String TWILIO_BASE_URL = 
        System.Label.Twilio_API_Base_URL;

    // ─── Admin Check Helper ──────────────────
    private static void enforceAdminOnly() {
        String profileName = [
            SELECT Profile.Name FROM User
            WHERE Id = :UserInfo.getUserId()
            WITH USER_MODE LIMIT 1
        ].Profile.Name;
        
        if (profileName != 'System Administrator') {
            throw new AuraHandledException(
                'Access Denied: Only administrators can access Twilio settings'
            );
        }
    }

    // ─── Get Settings ────────────────────────
    @AuraEnabled
    global static Map<String, String> getSettings() {
        try {
            enforceAdminOnly();

            Twilio_Settings__c settings = Twilio_Settings__c.getOrgDefaults();

            List<Twilio_Object_Mapping__c> mappings = [
                SELECT Name 
                FROM Twilio_Object_Mapping__c
                WITH USER_MODE
                ORDER BY Name
            ];

            List<String> savedObjects = new List<String>();
            for (Twilio_Object_Mapping__c m : mappings) {
                savedObjects.add(m.Name);
            }

            return new Map<String, String>{
                'accountSid'     => settings.Account_SID__c     != null ? settings.Account_SID__c     : '',
                'authToken'      => settings.Auth_Token__c      != null ? settings.Auth_Token__c      : '',
                'whatsAppNumber' => settings.WhatsApp_Number__c != null ? settings.WhatsApp_Number__c : '',
                'smsNumber'      => settings.SMS_Number__c      != null ? settings.SMS_Number__c      : '',
                'defaultObjects' => String.join(savedObjects, ',')
            };

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Error loading settings: ' + e.getMessage());
        }
    }

    // ─── Save Settings ───────────────────────
    @AuraEnabled
    global static void saveSettings(
        String accountSid,
        String authToken,
        String whatsAppNumber,
        String smsNumber
    ) {
        try {
            enforceAdminOnly();

            if (String.isBlank(accountSid)) {
                throw new AuraHandledException('Account SID is required');
            }
            if (String.isBlank(authToken)) {
                throw new AuraHandledException('Auth Token is required');
            }

            Twilio_Settings__c settings = Twilio_Settings__c.getOrgDefaults();
            if (settings.Id == null) {
                settings.SetupOwnerId = UserInfo.getOrganizationId();
            }
            settings.Account_SID__c     = accountSid;
            settings.Auth_Token__c      = authToken;
            settings.WhatsApp_Number__c = whatsAppNumber;
            settings.SMS_Number__c      = smsNumber;
            upsert settings;

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Error saving settings: ' + e.getMessage());
        }
    }

    // ─── Save Settings With Objects ──────────
    @AuraEnabled
    global static void saveSettingsWithObjects(
        String accountSid,
        String authToken,
        String whatsAppNumber,
        String smsNumber,
        List<String> selectedObjects
    ) {
        try {
            enforceAdminOnly();

            if (selectedObjects == null || selectedObjects.isEmpty()) {
                selectedObjects = new List<String>{'Contact', 'Lead'};
            }

            List<Twilio_Object_Mapping__c> existingRecords = [
                SELECT Id, Name 
                FROM Twilio_Object_Mapping__c
                WITH USER_MODE
            ];

            Map<String, Twilio_Object_Mapping__c> existingMap = 
                new Map<String, Twilio_Object_Mapping__c>();
            for (Twilio_Object_Mapping__c m : existingRecords) {
                existingMap.put(m.Name.toLowerCase(), m);
            }

            Set<String> newSelectedSet = new Set<String>();
            for (String obj : selectedObjects) {
                if (String.isNotBlank(obj)) {
                    newSelectedSet.add(obj.trim().toLowerCase());
                }
            }

            List<Twilio_Object_Mapping__c> toDelete = 
                new List<Twilio_Object_Mapping__c>();
            for (String existingObj : existingMap.keySet()) {
                if (!newSelectedSet.contains(existingObj)) {
                    toDelete.add(existingMap.get(existingObj));
                }
            }
            if (!toDelete.isEmpty()) {
                Database.delete(toDelete, AccessLevel.USER_MODE);
            }

            List<Twilio_Object_Mapping__c> toInsert = 
                new List<Twilio_Object_Mapping__c>();
            for (String obj : selectedObjects) {
                if (String.isNotBlank(obj) && 
                    !existingMap.containsKey(obj.trim().toLowerCase())) {
                    toInsert.add(new Twilio_Object_Mapping__c(
                        Name = obj.trim()
                    ));
                }
            }
            if (!toInsert.isEmpty()) {
                Database.insert(toInsert, AccessLevel.USER_MODE);
            }

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Error saving configuration: ' + e.getMessage());
        }
    }

    // ─── Test Connection ─────────────────────
    @AuraEnabled
    global static String testConnection(String accountSid, String authToken) {
        try {
            enforceAdminOnly();

            if (String.isBlank(accountSid) || String.isBlank(authToken)) {
                return 'Error: Credentials cannot be empty';
            }

            String endpoint = TWILIO_BASE_URL + '/' + accountSid + '.json';

            HttpRequest req = new HttpRequest();
            req.setEndpoint(endpoint);
            req.setMethod('GET');
            req.setTimeout(15000);

            String auth = accountSid + ':' + authToken;
            req.setHeader('Authorization',
                'Basic ' + EncodingUtil.base64Encode(Blob.valueOf(auth)));

            HttpResponse res = new Http().send(req);

            return res.getStatusCode() == 200
                ? 'Success'
                : 'Failed: Invalid credentials (Status: ' + res.getStatusCode() + ')';

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            return 'Error: ' + e.getMessage();
        }
    }

    // ─── Get Configured Objects ──────────────
    @AuraEnabled(cacheable=true)
    global static List<Map<String, String>> getConfiguredObjects() {
        try {
            enforceAdminOnly();

            List<Map<String, String>> objectList = new List<Map<String, String>>();

            Set<String> excludedObjects = new Set<String>();
            for (Template_Excluded_Object__mdt exc : [
                SELECT Object_API_Name__c
                FROM Template_Excluded_Object__mdt
                WHERE Object_API_Name__c != null
            ]) {
                excludedObjects.add(exc.Object_API_Name__c.toLowerCase());
            }

            List<EntityDefinition> entityList = [
                SELECT QualifiedApiName, Label
                FROM EntityDefinition
                WHERE IsCustomizable = true
                AND IsCustomSetting = false
                AND KeyPrefix != null
                AND IsEverCreatable = true
                AND IsEverUpdatable = true
                AND IsDeprecatedAndHidden = false
                ORDER BY Label
                LIMIT 1000
            ];

            Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();

            for (EntityDefinition ed : entityList) {
                String objName = ed.QualifiedApiName;

                if (objName.endsWith('Share'))       continue;
                if (objName.endsWith('History'))     continue;
                if (objName.endsWith('Feed'))        continue;
                if (objName.endsWith('Tag'))         continue;
                if (objName.endsWith('ChangeEvent')) continue;

                if (excludedObjects.contains(objName.toLowerCase())) continue;

                Schema.SObjectType objType = globalDescribe.get(objName.toLowerCase());
                if (objType == null) continue;

                Schema.DescribeSObjectResult objDescribe = objType.getDescribe();
                if (!objDescribe.isCreateable() || !objDescribe.isQueryable()) continue;

                objectList.add(new Map<String, String>{
                    'value' => objName,
                    'label' => ed.Label + ' (' + objName + ')'
                });
            }

            return objectList;

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Error loading objects: ' + e.getMessage());
        }
    }
}