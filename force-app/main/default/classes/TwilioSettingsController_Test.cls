@isTest
private class TwilioSettingsController_Test {

    @TestSetup
    static void setup() {
        insert new Twilio_Settings__c(
            SetupOwnerId       = UserInfo.getOrganizationId(),
            Account_SID__c     = 'ACtest123',
            Auth_Token__c      = 'test_token',
            WhatsApp_Number__c = 'whatsapp:+14155238886',
            SMS_Number__c      = '+18303546388'
        );

        insert new Twilio_Object_Mapping__c(Name = 'Contact');
        insert new Twilio_Object_Mapping__c(Name = 'Lead');
    }

    // ── getSettings ────────────────────────────────────────

    @isTest
    static void testGetSettings() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            Map<String, String> result = TwilioSettingsController.getSettings();
            Test.stopTest();

            System.assertNotEquals(null, result, 'Result should not be null');
            System.assertEquals('ACtest123',             result.get('accountSid'),     'Account SID should match');
            System.assertEquals('test_token',            result.get('authToken'),      'Auth token should match');
            System.assertEquals('whatsapp:+14155238886', result.get('whatsAppNumber'), 'WhatsApp number should match');
            System.assertEquals('+18303546388',          result.get('smsNumber'),      'SMS number should match');
            System.assert(result.get('defaultObjects').contains('Contact'), 'Should contain Contact');
            System.assert(result.get('defaultObjects').contains('Lead'),    'Should contain Lead');
        }
    }

    @isTest
    static void testGetSettings_NoMappings() {
        delete [SELECT Id FROM Twilio_Object_Mapping__c];
        System.runAs(getAdminUser()) {
            Test.startTest();
            Map<String, String> result = TwilioSettingsController.getSettings();
            Test.stopTest();
            System.assertNotEquals(null, result, 'Result should not be null');
            System.assertEquals('', result.get('defaultObjects'), 'Should be empty when no mappings');
        }
    }

    @isTest
    static void testGetSettingsEmpty() {
        delete [SELECT Id FROM Twilio_Settings__c];
        System.runAs(getAdminUser()) {
            Test.startTest();
            Map<String, String> result = TwilioSettingsController.getSettings();
            Test.stopTest();
            System.assertNotEquals(null, result, 'Result should not be null');
            System.assert(
                result.get('accountSid') == null || result.get('accountSid') == '',
                'Account SID should be null or empty when no settings exist'
            );
        }
    }

    // ── saveSettings ───────────────────────────────────────

    @isTest
    static void testSaveSettings_Update() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            TwilioSettingsController.saveSettings(
                'ACnew123', 'new_token', 'whatsapp:+14155238886', '+18303546388'
            );
            Test.stopTest();
            Twilio_Settings__c saved = Twilio_Settings__c.getOrgDefaults();
            System.assertEquals('ACnew123',  saved.Account_SID__c, 'Account SID should be updated');
            System.assertEquals('new_token', saved.Auth_Token__c,  'Auth token should be updated');
        }
    }

    @isTest
    static void testSaveSettings_Insert() {
        delete [SELECT Id FROM Twilio_Settings__c];
        System.runAs(getAdminUser()) {
            Test.startTest();
            TwilioSettingsController.saveSettings(
                'ACinsert123', 'insert_token', 'whatsapp:+14155238886', '+18303546388'
            );
            Test.stopTest();
            Twilio_Settings__c saved = Twilio_Settings__c.getOrgDefaults();
            System.assertEquals('ACinsert123', saved.Account_SID__c, 'New settings should be inserted');
        }
    }

    @isTest
    static void testSaveSettings_MissingAccountSid() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            Boolean exceptionCaught = false;
            try {
                TwilioSettingsController.saveSettings(
                    null, 'token', 'whatsapp:+14155238886', '+18303546388'
                );
                System.assert(false, 'Should throw for missing Account SID');
            } catch (Exception e) {
                exceptionCaught = true;
                // Just verify an exception was thrown
                System.assertNotEquals(null, e.getMessage(), 'Exception should have a message');
            }
            Test.stopTest();
            System.assert(exceptionCaught, 'Exception should have been thrown');
        }
    }

    @isTest
    static void testSaveSettings_MissingAuthToken() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            Boolean exceptionCaught = false;
            try {
                TwilioSettingsController.saveSettings(
                    'ACtest123', null, 'whatsapp:+14155238886', '+18303546388'
                );
                System.assert(false, 'Should throw for missing Auth Token');
            } catch (Exception e) {
                exceptionCaught = true;
                // Just verify an exception was thrown
                System.assertNotEquals(null, e.getMessage(), 'Exception should have a message');
            }
            Test.stopTest();
            System.assert(exceptionCaught, 'Exception should have been thrown');
        }
    }

    // ── saveSettingsWithObjects ─────────────────────────────

    @isTest
    static void testSaveSettingsWithObjects_NewObjects() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            TwilioSettingsController.saveSettingsWithObjects(
                '', '', '', '',
                new List<String>{'Contact', 'Lead', 'Account'}
            );
            Test.stopTest();
            List<Twilio_Object_Mapping__c> recs = [
                SELECT Name FROM Twilio_Object_Mapping__c ORDER BY Name
            ];
            System.assertEquals(3, recs.size(), 'Should have 3 records');
        }
    }

    @isTest
    static void testSaveSettingsWithObjects_RemoveObject() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            TwilioSettingsController.saveSettingsWithObjects(
                '', '', '', '',
                new List<String>{'Contact'}
            );
            Test.stopTest();
            List<Twilio_Object_Mapping__c> recs = [
                SELECT Name FROM Twilio_Object_Mapping__c
            ];
            System.assertEquals(1,         recs.size(), 'Should have only 1 record');
            System.assertEquals('Contact', recs[0].Name, 'Should be Contact');
        }
    }

    @isTest
    static void testSaveSettingsWithObjects_EmptyDefault() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            TwilioSettingsController.saveSettingsWithObjects(
                '', '', '', '',
                new List<String>()
            );
            Test.stopTest();
            List<Twilio_Object_Mapping__c> recs = [
                SELECT Name FROM Twilio_Object_Mapping__c ORDER BY Name
            ];
            System.assertEquals(2, recs.size(), 'Should default to Contact and Lead');
        }
    }

    @isTest
    static void testSaveSettingsWithObjects_NullList() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            TwilioSettingsController.saveSettingsWithObjects(
                '', '', '', '',
                null
            );
            Test.stopTest();
            List<Twilio_Object_Mapping__c> recs = [
                SELECT Name FROM Twilio_Object_Mapping__c ORDER BY Name
            ];
            System.assertEquals(2, recs.size(), 'Should default to Contact and Lead when null');
        }
    }

    @isTest
    static void testSaveSettingsWithObjects_DuplicateHandling() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            TwilioSettingsController.saveSettingsWithObjects(
                '', '', '', '',
                new List<String>{'Contact', 'contact', 'CONTACT'}
            );
            Test.stopTest();
            List<Twilio_Object_Mapping__c> recs = [
                SELECT Name FROM Twilio_Object_Mapping__c 
                WHERE Name = 'Contact'
            ];
            System.assertEquals(1, recs.size(), 
                'Should handle case-insensitive duplicates');
        }
    }

    @isTest
    static void testSaveSettingsWithObjects_WithBlankEntries() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            TwilioSettingsController.saveSettingsWithObjects(
                '', '', '', '',
                new List<String>{'Contact', '', '  ', 'Account'}
            );
            Test.stopTest();
            List<Twilio_Object_Mapping__c> recs = [
                SELECT Name FROM Twilio_Object_Mapping__c ORDER BY Name
            ];
            System.assertEquals(2, recs.size(), 
                'Should ignore blank entries');
        }
    }

    // ── testConnection ──────────────────────────────────────

    @isTest
    static void testTestConnection_Success() {
        Test.setMock(HttpCalloutMock.class, new MockTwilioHttpResponse());
        System.runAs(getAdminUser()) {
            Test.startTest();
            String result = TwilioSettingsController.testConnection('ACtest123', 'test_token');
            Test.stopTest();
            System.assertEquals('Success', result, 'Should return Success on 200 response');
        }
    }

    @isTest
    static void testTestConnection_Failed() {
        Test.setMock(HttpCalloutMock.class, new MockTwilioHttpError());
        System.runAs(getAdminUser()) {
            Test.startTest();
            String result = TwilioSettingsController.testConnection('ACwrong', 'wrong_token');
            Test.stopTest();
            System.assert(result.contains('Failed'), 'Should return Failed on error response');
        }
    }

    @isTest
    static void testTestConnection_BlankCredentials() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            String result = TwilioSettingsController.testConnection('', '');
            Test.stopTest();
            System.assert(result.contains('Error'), 'Should return Error for blank credentials');
        }
    }

    // ── getConfiguredObjects ────────────────────────────────

    @isTest
    static void testGetConfiguredObjects_Success() {
        System.runAs(getAdminUser()) {
            Test.startTest();
            List<Map<String, String>> result = TwilioSettingsController.getConfiguredObjects();
            Test.stopTest();
            System.assertNotEquals(null, result, 'Result should not be null');
            System.assert(result.size() > 0, 'Should return some objects');
            
            // Verify structure of returned maps
            if (result.size() > 0) {
                System.assert(result[0].containsKey('value'), 'Should contain value key');
                System.assert(result[0].containsKey('label'), 'Should contain label key');
            }
        }
    }

    // ── Standard User Blocked Tests ─────────────────────────

    @isTest
    static void testStandardUser_CannotGetSettings() {
        User stdUser = createStandardUser();
        System.runAs(stdUser) {
            Test.startTest();
            try {
                TwilioSettingsController.getSettings();
                System.assert(false, 'Should throw for standard user');
            } catch (Exception e) {
                System.assert(true, 'Correctly blocked');
            }
            Test.stopTest();
        }
    }

    @isTest
    static void testStandardUser_CannotSaveSettings() {
        User stdUser = createStandardUser();
        System.runAs(stdUser) {
            Test.startTest();
            try {
                TwilioSettingsController.saveSettings(
                    'ACtest', 'token', '', ''
                );
                System.assert(false, 'Should throw for standard user');
            } catch (Exception e) {
                System.assert(true, 'Correctly blocked');
            }
            Test.stopTest();
        }
    }

    @isTest
    static void testStandardUser_CannotSaveObjects() {
        User stdUser = createStandardUser();
        System.runAs(stdUser) {
            Test.startTest();
            try {
                TwilioSettingsController.saveSettingsWithObjects(
                    '', '', '', '', new List<String>{'Contact'}
                );
                System.assert(false, 'Should throw for standard user');
            } catch (Exception e) {
                System.assert(true, 'Correctly blocked');
            }
            Test.stopTest();
        }
    }

    @isTest
    static void testStandardUser_CannotTestConnection() {
        User stdUser = createStandardUser();
        System.runAs(stdUser) {
            Test.startTest();
            try {
                TwilioSettingsController.testConnection('ACtest', 'token');
                System.assert(false, 'Should throw for standard user');
            } catch (Exception e) {
                System.assert(true, 'Correctly blocked');
            }
            Test.stopTest();
        }
    }

    @isTest
    static void testStandardUser_CannotGetConfiguredObjects() {
        User stdUser = createStandardUser();
        System.runAs(stdUser) {
            Test.startTest();
            try {
                TwilioSettingsController.getConfiguredObjects();
                System.assert(false, 'Should throw for standard user');
            } catch (Exception e) {
                System.assert(true, 'Correctly blocked');
            }
            Test.stopTest();
        }
    }

    // ── Helpers ─────────────────────────────────────────────

    private static User getAdminUser() {
        return [
            SELECT Id FROM User
            WHERE Profile.Name = 'System Administrator'
            AND IsActive = true
            LIMIT 1
        ];
    }

    private static User createStandardUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String unique = String.valueOf(System.currentTimeMillis());
        User u = new User(
            FirstName         = 'Std',
            LastName          = 'User',
            Email             = 'stduser' + unique + '@test.com',
            Username          = 'stduser' + unique + '@test.salesforce.com',
            Alias             = 'stdu',
            TimeZoneSidKey    = 'America/Los_Angeles',
            LocaleSidKey      = 'en_US',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId         = p.Id
        );
        insert u;
        return u;
    }

    // ── Mock Classes ────────────────────────────────────────

    class MockTwilioHttpResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"sid":"ACtest123","status":"active"}');
            return res;
        }
    }

    class MockTwilioHttpError implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(401);
            res.setBody('{"code":20003,"message":"Authenticate","status":401}');
            return res;
        }
    }
}