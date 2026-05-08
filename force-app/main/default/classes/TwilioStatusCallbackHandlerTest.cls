@isTest
private class TwilioStatusCallbackHandlerTest {

    @TestSetup
    static void setupTestData() {
        Contact con = new Contact(FirstName = 'Test', LastName = 'Contact', Phone = '9876543210');
        insert con;

        // Message with External_Message_Id for status update tests
        insert new Message__c(
            Phone__c               = '9876543210',
            Message_Text__c        = 'Test message',
            Direction__c           = 'Sent',
            Channel__c             = 'WhatsApp',
            Status__c              = 'Sent',
            Message_Status__c      = 'queued',
            Is_Read__c             = true,
            External_Message_Id__c = 'SM_TEST_123',
            Related_Record_Id__c   = String.valueOf(con.Id),
            Related_Object_Type__c = 'Contact'
            
        );
    }

    // ── Helper — RestContext setup ─────────────────────

    private static void setupRestContext(Map<String, String> params) {
        RestRequest req  = new RestRequest();
        RestResponse res = new RestResponse();
        req.requestURI = '/services/apexrest/twilio/status';
        req.httpMethod  = 'POST';
        for (String key : params.keySet()) {
            req.params.put(key, params.get(key));
        }
        RestContext.request  = req;
        RestContext.response = res;
    }

    // ── handleStatusCallback — delivered ──────────────

    @isTest
    static void testHandleStatusCallback_Delivered() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => 'SM_TEST_123',
            'MessageStatus' => 'delivered',
            'ErrorCode'     => '',
            'ErrorMessage'  => ''
        });

        Test.startTest();
        TwilioStatusCallbackHandler.handleStatusCallback();
        Test.stopTest();

        Message__c msg = [SELECT Message_Status__c, Delivered_At__c FROM Message__c
                          WHERE External_Message_Id__c = 'SM_TEST_123' LIMIT 1];
        System.assertEquals('delivered', msg.Message_Status__c, 'Status should be delivered');
        System.assertNotEquals(null, msg.Delivered_At__c, 'Delivered_At__c should be set');
    }

    // ── handleStatusCallback — read ────────────────────

    @isTest
    static void testHandleStatusCallback_Read() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => 'SM_TEST_123',
            'MessageStatus' => 'read',
            'ErrorCode'     => '',
            'ErrorMessage'  => ''
        });

        Test.startTest();
        TwilioStatusCallbackHandler.handleStatusCallback();
        Test.stopTest();

        Message__c msg = [SELECT Message_Status__c, Read_At__c FROM Message__c
                          WHERE External_Message_Id__c = 'SM_TEST_123' LIMIT 1];
        System.assertEquals('read', msg.Message_Status__c, 'Status should be read');
        System.assertNotEquals(null, msg.Read_At__c, 'Read_At__c should be set');
    }

    // ── handleStatusCallback — failed ─────────────────

    @isTest
    static void testHandleStatusCallback_Failed() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => 'SM_TEST_123',
            'MessageStatus' => 'failed',
            'ErrorCode'     => '30008',
            'ErrorMessage'  => 'Unknown error'
        });

        Test.startTest();
        TwilioStatusCallbackHandler.handleStatusCallback();
        Test.stopTest();

        Message__c msg = [SELECT Message_Status__c, Failed_Reason__c FROM Message__c
                          WHERE External_Message_Id__c = 'SM_TEST_123' LIMIT 1];
        System.assertEquals('failed', msg.Message_Status__c, 'Status should be failed');
        System.assert(msg.Failed_Reason__c.contains('30008'), 'Error code should be in Failed_Reason__c');
    }

    // ── handleStatusCallback — undelivered ────────────

    @isTest
    static void testHandleStatusCallback_Undelivered() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => 'SM_TEST_123',
            'MessageStatus' => 'undelivered',
            'ErrorCode'     => '30006',
            'ErrorMessage'  => 'Landline or unreachable'
        });

        Test.startTest();
        TwilioStatusCallbackHandler.handleStatusCallback();
        Test.stopTest();

        Message__c msg = [SELECT Message_Status__c, Failed_Reason__c FROM Message__c
                          WHERE External_Message_Id__c = 'SM_TEST_123' LIMIT 1];
        System.assertEquals('undelivered', msg.Message_Status__c, 'Status should be undelivered');
        System.assert(msg.Failed_Reason__c.contains('30006'), 'Error code should be in Failed_Reason__c');
    }

    // ── handleStatusCallback — blank MessageSid ───────

    @isTest
    static void testHandleStatusCallback_BlankMessageSid() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => '',
            'MessageStatus' => 'delivered',
            'ErrorCode'     => '',
            'ErrorMessage'  => ''
        });

        Test.startTest();
        TwilioStatusCallbackHandler.handleStatusCallback();
        Test.stopTest();

        // If the SID is blank, return early—no update should be performed
        Message__c msg = [SELECT Message_Status__c FROM Message__c
                          WHERE External_Message_Id__c = 'SM_TEST_123' LIMIT 1];
        System.assertEquals('queued', msg.Message_Status__c, 'Status should remain unchanged');
    }

    // ── handleStatusCallback — message not found ──────

    @isTest
    static void testHandleStatusCallback_MessageNotFound() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => 'SM_NOTEXIST_999',
            'MessageStatus' => 'delivered',
            'ErrorCode'     => '',
            'ErrorMessage'  => ''
        });

        Test.startTest();
        
        TwilioStatusCallbackHandler.handleStatusCallback();
        Test.stopTest();

        System.assert(true, 'Non-existent SID should not throw exception');
    }

    // ── handleStatusCallback — other status ───────────

    @isTest
    static void testHandleStatusCallback_OtherStatus() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => 'SM_TEST_123',
            'MessageStatus' => 'sent',
            'ErrorCode'     => '',
            'ErrorMessage'  => ''
        });

        Test.startTest();
        TwilioStatusCallbackHandler.handleStatusCallback();
        Test.stopTest();

        Message__c msg = [SELECT Message_Status__c, Delivered_At__c, Read_At__c
                          FROM Message__c WHERE External_Message_Id__c = 'SM_TEST_123' LIMIT 1];
        System.assertEquals('sent', msg.Message_Status__c, 'Status should be updated to sent');
        System.assertEquals(null, msg.Delivered_At__c, 'Delivered_At__c should not be set');
        System.assertEquals(null, msg.Read_At__c,      'Read_At__c should not be set');
    }
}