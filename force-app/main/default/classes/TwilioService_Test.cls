@isTest
private class TwilioService_Test {

    // ─────────────────────────────────────────
    // MOCK HTTP RESPONSE
    // ─────────────────────────────────────────

    private class TwilioSuccessMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(201);
            res.setBody('{"sid":"SM123","status":"queued","to":"+911234567890","from":"+19876543210"}');
            return res;
        }
    }

    private class TwilioFailMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(400);
            res.setBody('{"code":21211,"message":"Invalid To phone number"}');
            return res;
        }
    }

    private class TwilioExceptionMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            throw new CalloutException('Simulated network error');
        }
    }

    // ─────────────────────────────────────────
    // HELPER — Custom Settings Setup
    // ─────────────────────────────────────────

    private static void setupSettings(Boolean includeWhatsApp, Boolean includeSMS) {
        Twilio_Settings__c settings = new Twilio_Settings__c();
        settings.Account_SID__c = 'ACtest123';
        settings.Auth_Token__c  = 'authtoken123';
        if (includeWhatsApp) settings.WhatsApp_Number__c = 'whatsapp:+14155238886';
        if (includeSMS)      settings.SMS_Number__c      = '+19876543210';
        upsert settings;
    }

    // ─────────────────────────────────────────
    // WHATSAPP SYNC — SUCCESS
    // ─────────────────────────────────────────

    @isTest
    static void testSendWhatsAppSync_Success() {
        setupSettings(true, false);
        Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

        Test.startTest();
        String result = TwilioService.sendWhatsAppSync('9876543210', 'Hello WhatsApp');
        Test.stopTest();

        System.assert(result.startsWith('Success:'), 'Expected Success, Actual: ' + result);
        String sid = result.substring(8);
        System.assert(String.isNotBlank(sid), 'SID should not be blank');
    }

    // ─────────────────────────────────────────
    // WHATSAPP SYNC — FAIL
    // ─────────────────────────────────────────

    @isTest
    static void testSendWhatsAppSync_Fail() {
        setupSettings(true, false);
        Test.setMock(HttpCalloutMock.class, new TwilioFailMock());

        Test.startTest();
        String result = TwilioService.sendWhatsAppSync('9876543210', 'Hello WhatsApp');
        Test.stopTest();

        System.assert(result.startsWith('Failed:'), 'Expected Failed, Actual: ' + result);
    }

    // ─────────────────────────────────────────
    // WHATSAPP SYNC — NO FROM NUMBER
    // ─────────────────────────────────────────

    @isTest
    static void testSendWhatsAppSync_NoFromNumber() {
        setupSettings(false, false);
        Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

        Test.startTest();
        String result = TwilioService.sendWhatsAppSync('9876543210', 'Hello');
        Test.stopTest();

        System.assert(result.contains('Error'), 'Expected Error, Actual: ' + result);
    }

    // ─────────────────────────────────────────
    // WHATSAPP ASYNC — SUCCESS
    // ─────────────────────────────────────────

    @isTest
    static void testSendWhatsApp_Async_Success() {
        setupSettings(true, false);
        Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

        Message__c msg = new Message__c();
        insert msg;

        Test.startTest();
        TwilioService.sendWhatsApp('9876543210', 'Hello Async WhatsApp', msg.Id);
        Test.stopTest();

        Message__c updated = [
            SELECT Status__c, Message_Status__c, 
                   Twilio_SID__c, External_Message_Id__c 
            FROM Message__c 
            WHERE Id = :msg.Id
        ];
        System.assertEquals('Sent', updated.Status__c);
        System.assertEquals('sent', updated.Message_Status__c);
        System.assertEquals('SM123', updated.Twilio_SID__c);
        System.assertEquals('SM123', updated.External_Message_Id__c);
    }

    // ─────────────────────────────────────────
    // WHATSAPP ASYNC — FAIL
    // ─────────────────────────────────────────

    @isTest
    static void testSendWhatsApp_Async_Fail() {
        setupSettings(true, false);
        Test.setMock(HttpCalloutMock.class, new TwilioFailMock());

        Message__c msg = new Message__c();
        insert msg;

        Test.startTest();
        TwilioService.sendWhatsApp('9876543210', 'Hello Async Fail', msg.Id);
        Test.stopTest();

        Message__c updated = [
            SELECT Status__c, Message_Status__c, Failed_Reason__c 
            FROM Message__c 
            WHERE Id = :msg.Id
        ];
        System.assertEquals('Failed', updated.Status__c);
        System.assertEquals('failed', updated.Message_Status__c);
        System.assert(String.isNotBlank(updated.Failed_Reason__c), 'Failed reason should be set');
    }

    // ─────────────────────────────────────────
    // SMS SYNC — SUCCESS
    // ─────────────────────────────────────────

    @isTest
    static void testSendSMSSync_Success() {
        setupSettings(false, true);
        Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

        Test.startTest();
        String result = TwilioService.sendSMSSync('9876543210', 'Hello SMS');
        Test.stopTest();

        System.assert(result.startsWith('Success:'), 'Expected Success, Actual: ' + result);
        String sid = result.substring(8);
        System.assert(String.isNotBlank(sid), 'SID should not be blank');
    }

    // ─────────────────────────────────────────
    // SMS SYNC — FAIL
    // ─────────────────────────────────────────

    @isTest
    static void testSendSMSSync_Fail() {
        setupSettings(false, true);
        Test.setMock(HttpCalloutMock.class, new TwilioFailMock());

        Test.startTest();
        String result = TwilioService.sendSMSSync('9876543210', 'Hello SMS Fail');
        Test.stopTest();

        System.assert(result.startsWith('Failed:'), 'Expected Failed, Actual: ' + result);
    }

    // ─────────────────────────────────────────
    // SMS SYNC — NO FROM NUMBER
    // ─────────────────────────────────────────

    @isTest
    static void testSendSMSSync_NoFromNumber() {
        setupSettings(false, false);
        Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

        Test.startTest();
        String result = TwilioService.sendSMSSync('9876543210', 'Hello');
        Test.stopTest();

        System.assert(result.contains('Error'), 'Expected Error, Actual: ' + result);
    }

    // ─────────────────────────────────────────
    // SMS ASYNC — SUCCESS
    // ─────────────────────────────────────────

    @isTest
    static void testSendSMS_Async_Success() {
        setupSettings(false, true);
        Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

        Message__c msg = new Message__c(); 
        insert msg;

        Test.startTest();
        TwilioService.sendSMS('9876543210', 'Hello Async SMS', msg.Id);
        Test.stopTest();

        Message__c updated = [
            SELECT Status__c, Message_Status__c, 
                   Twilio_SID__c, External_Message_Id__c 
            FROM Message__c 
            WHERE Id = :msg.Id
        ];
        System.assertEquals('Sent', updated.Status__c);
        System.assertEquals('sent', updated.Message_Status__c);
        System.assertEquals('SM123', updated.Twilio_SID__c);
        System.assertEquals('SM123', updated.External_Message_Id__c);
    }

    // ─────────────────────────────────────────
    // SMS ASYNC — FAIL
    // ─────────────────────────────────────────

    @isTest
    static void testSendSMS_Async_Fail() {
        setupSettings(false, true);
        Test.setMock(HttpCalloutMock.class, new TwilioFailMock());

        Message__c msg = new Message__c();
        insert msg;

        Test.startTest();
        TwilioService.sendSMS('9876543210', 'Hello Async SMS Fail', msg.Id);
        Test.stopTest();

        Message__c updated = [
            SELECT Status__c, Message_Status__c, Failed_Reason__c 
            FROM Message__c 
            WHERE Id = :msg.Id
        ];
        System.assertEquals('Failed', updated.Status__c);
        System.assertEquals('failed', updated.Message_Status__c);
        System.assert(String.isNotBlank(updated.Failed_Reason__c), 'Failed reason should be set');
    }

    // ─────────────────────────────────────────
    // SETTINGS — MISSING
    // ─────────────────────────────────────────

    @isTest
    static void testGetSettings_Missing() {
        Test.startTest();
        try {
            TwilioService.sendWhatsAppSync('9876543210', 'Test');
            System.assert(false, 'Should have thrown exception');
        } catch (TwilioService.TwilioException e) {
            System.assert(e.getMessage().contains('not configured') || e.getMessage().contains('missing'),
                'Unexpected exception message: ' + e.getMessage());
        }
        Test.stopTest();
    }

    // ─────────────────────────────────────────
    // SETTINGS — BLANK SID / TOKEN
    // ─────────────────────────────────────────

    @isTest
    static void testGetSettings_BlankCredentials() {
        Twilio_Settings__c settings = new Twilio_Settings__c();
        settings.Account_SID__c = '';
        settings.Auth_Token__c  = '';
       upsert settings;

        Test.startTest();
        try {
            TwilioService.sendWhatsAppSync('9876543210', 'Test');
            System.assert(false, 'Should have thrown exception');
        } catch (TwilioService.TwilioException e) {
            System.assert(String.isNotBlank(e.getMessage()), 'Exception message should not be blank');
        }
        Test.stopTest();
    }

    // ─────────────────────────────────────────
    // PHONE NORMALIZATION TESTS
    // ─────────────────────────────────────────

    @isTest
    static void testPhoneNormalization() {
        setupSettings(false, true);
        Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

        Test.startTest();

        String r1 = TwilioService.sendSMSSync('9876543210', 'Test');
        System.assert(r1.startsWith('Success:'), 'Expected Success, Actual: ' + r1);

        String r2 = TwilioService.sendSMSSync('09876543210', 'Test');
        System.assert(r2.startsWith('Success:'), 'Expected Success, Actual: ' + r2);

        String r3 = TwilioService.sendSMSSync('919876543210', 'Test');
        System.assert(r3.startsWith('Success:'), 'Expected Success, Actual: ' + r3);

        String r4 = TwilioService.sendSMSSync('98-7654-3210', 'Test');
        System.assert(r4.startsWith('Success:'), 'Expected Success, Actual: ' + r4);

        Test.stopTest();
    }

    // ─────────────────────────────────────────
    // WHATSAPP — PHONE NORMALIZATION
    // ─────────────────────────────────────────

    @isTest
    static void testWhatsAppPhoneNormalization() {
        setupSettings(true, false);
        Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

        Test.startTest();

        String r1 = TwilioService.sendWhatsAppSync('9876543210', 'Test');
        System.assert(r1.startsWith('Success:'), 'Expected Success, Actual: ' + r1);

        String r2 = TwilioService.sendWhatsAppSync('09876543210', 'Test');
        System.assert(r2.startsWith('Success:'), 'Expected Success, Actual: ' + r2);

        Test.stopTest();
    }

    // ─────────────────────────────────────────
    // EXCEPTION TESTS
    // ─────────────────────────────────────────

    @isTest
    static void testSendWhatsAppSync_Exception() {
        setupSettings(true, false);
        Test.setMock(HttpCalloutMock.class, new TwilioExceptionMock());

        Test.startTest();
        String result = TwilioService.sendWhatsAppSync('9876543210', 'Test');
        Test.stopTest();

        System.assert(result.startsWith('Exception:'), 'Expected Exception, Actual: ' + result);
    }

    @isTest
    static void testSendSMSSync_Exception() {
        setupSettings(false, true);
        Test.setMock(HttpCalloutMock.class, new TwilioExceptionMock());

        Test.startTest();
        String result = TwilioService.sendSMSSync('9876543210', 'Test');
        Test.stopTest();

        System.assert(result.startsWith('Exception:'), 'Expected Exception, Actual: ' + result);
    }

    // ─────────────────────────────────────────
    // SID EXTRACTION VERIFY
    // ─────────────────────────────────────────

    @isTest
    static void testSidExtraction_VerifyCorrectSID() {
        setupSettings(false, true);
        Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

        Test.startTest();
        String result = TwilioService.sendSMSSync('9876543210', 'Test SID extraction');
        Test.stopTest();

        System.assert(result.startsWith('Success:'), 'Should start with Success:');
        String extractedSid = result.substring(8);
        System.assertEquals('SM123', extractedSid, 'SID should match mock response SID');
    }
    // ─────────────────────────────────────────
// ASYNC — EXCEPTION DURING UPDATE
// ─────────────────────────────────────────

@isTest
static void testSendWhatsApp_Async_Exception() {
    setupSettings(true, false);
    Test.setMock(HttpCalloutMock.class, new TwilioExceptionMock());

    Message__c msg = new Message__c();
    insert msg;

    Test.startTest();
    TwilioService.sendWhatsApp('9876543210', 'Exception test', msg.Id);
    Test.stopTest();

    Message__c updated = [
        SELECT Status__c, Message_Status__c, Failed_Reason__c
        FROM Message__c
        WHERE Id = :msg.Id
    ];
    System.assertEquals('Failed', updated.Status__c);
    System.assertEquals('failed', updated.Message_Status__c);
    System.assert(String.isNotBlank(updated.Failed_Reason__c));
}

@isTest
static void testSendSMS_Async_Exception() {
    setupSettings(false, true);
    Test.setMock(HttpCalloutMock.class, new TwilioExceptionMock());

    Message__c msg = new Message__c();
    insert msg;

    Test.startTest();
    TwilioService.sendSMS('9876543210', 'SMS Exception test', msg.Id);
    Test.stopTest();

    Message__c updated = [
        SELECT Status__c, Message_Status__c, Failed_Reason__c
        FROM Message__c
        WHERE Id = :msg.Id
    ];
    System.assertEquals('Failed', updated.Status__c);
    System.assertEquals('failed', updated.Message_Status__c);
    System.assert(String.isNotBlank(updated.Failed_Reason__c));
}

// ─────────────────────────────────────────
// PERMISSION — STANDARD USER CANNOT SEND
// ─────────────────────────────────────────

@isTest
static void testSendWhatsAppSync_NoPermission() {
    setupSettings(true, false);
    Test.setMock(HttpCalloutMock.class, new TwilioSuccessMock());

    Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    String unique = String.valueOf(System.currentTimeMillis());
    User u = new User(
        FirstName = 'Test', LastName = 'User',
        Email = 'twilio' + unique + '@test.com',
        Username = 'twilio' + unique + '@test.salesforce.com',
        Alias = 'twu',
        TimeZoneSidKey = 'America/Los_Angeles',
        LocaleSidKey = 'en_US',
        EmailEncodingKey = 'UTF-8',
        LanguageLocaleKey = 'en_US',
        ProfileId = p.Id
    );
    insert u;

    System.runAs(u) {
        Test.startTest();
        try {
            TwilioService.sendWhatsAppSync('9876543210', 'Test');
            System.assert(false, 'Should throw');
        } catch (TwilioService.TwilioException e) {
            System.assert(e.getMessage().contains('Access Denied'));
        }
        try {
            TwilioService.sendSMSSync('9876543210', 'Test');
            System.assert(false, 'Should throw');
        } catch (TwilioService.TwilioException e) {
            System.assert(e.getMessage().contains('Access Denied'));
        }
        Test.stopTest();
    }
}
}