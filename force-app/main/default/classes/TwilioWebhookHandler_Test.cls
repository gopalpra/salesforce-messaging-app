@isTest
private class TwilioWebhookHandler_Test {

    @TestSetup
    static void setupTestData() {
        // ✅ Insert the custom object mapping records
        insert new Twilio_Object_Mapping__c(Name = 'Contact');
        insert new Twilio_Object_Mapping__c(Name = 'Lead');
        insert new Twilio_Object_Mapping__c(Name = 'Account');

        Contact con = new Contact(
            FirstName   = 'Test',
            LastName    = 'Contact',
            MobilePhone = '9876543210',
            Phone       = '8765432109'
        );
        insert con;

        insert new Account(Name = 'Test Account', Phone = '7654321098');

        insert new Lead(
            FirstName    = 'Test',
            LastName     = 'Lead',
            Company      = 'Test Co',
            Phone        = '6543210987',
            MobilePhone  = '5432109876'
        );

        insert new Message__c(
            Phone__c               = '9876543210',
            Message_Text__c        = 'Existing message',
            Direction__c           = 'Received',
            Channel__c             = 'WhatsApp',
            Status__c              = 'Received',
            Message_Status__c      = 'delivered',
            Is_Read__c             = false,
            Related_Record_Id__c   = String.valueOf(con.Id),
            Related_Object_Type__c = 'Contact',
            Contact__c             = con.Id,
            External_Message_Id__c = 'SM_EXISTING_001',
            Twilio_SID__c          = 'SM_EXISTING_001'
        );
    }

    private static void setupRestContext(Map<String, String> params) {
        RestRequest req  = new RestRequest();
        RestResponse res = new RestResponse();
        req.requestURI   = '/services/apexrest/twilio/webhook';
        req.httpMethod   = 'POST';
        for (String key : params.keySet()) {
            req.addParameter(key, params.get(key));
        }
        RestContext.request  = req;
        RestContext.response = res;
    }

    // ═══════════════════════════════════════════
    // TEST: Incoming WhatsApp — Contact/Account/Lead
    // ═══════════════════════════════════════════

    @isTest
    static void testReceiveMessage_ContactFound() {
        setupRestContext(new Map<String, String>{
            'From'       => 'whatsapp:+919876543210',
            'Body'       => 'Hello from WhatsApp',
            'MessageSid' => 'SM_WA_CON_001'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode);
        List<Message__c> msgs = [
            SELECT Id, Direction__c, Channel__c, Message_Text__c,
                   Is_Read__c, Message_Status__c, Status__c, Delivered_At__c
            FROM Message__c
            WHERE External_Message_Id__c = 'SM_WA_CON_001'
        ];
        System.assertEquals(1,                     msgs.size(),                'Message should be saved');
        System.assertEquals('Received',            msgs[0].Direction__c,      'Direction should be Received');
        System.assertEquals('WhatsApp',            msgs[0].Channel__c,        'Channel should be WhatsApp');
        System.assertEquals('Hello from WhatsApp', msgs[0].Message_Text__c,   'Body should match');
        System.assertEquals(false,                 msgs[0].Is_Read__c,        'Should be unread');
        System.assertEquals('delivered',           msgs[0].Message_Status__c, 'Status should be delivered');
        System.assertNotEquals(null,               msgs[0].Delivered_At__c,   'Delivered_At__c should be set');
    }

    @isTest
    static void testReceiveMessage_AccountFound() {
        setupRestContext(new Map<String, String>{
            'From'       => 'whatsapp:+917654321098',
            'Body'       => 'Account message',
            'MessageSid' => 'SM_WA_ACC_001'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        List<Message__c> msgs = [
            SELECT Id, Related_Object_Type__c
            FROM Message__c
            WHERE External_Message_Id__c = 'SM_WA_ACC_001'
        ];
        System.assertEquals(1, msgs.size(), 'Message should be saved');
        System.assertEquals('Account', msgs[0].Related_Object_Type__c, 'Object type should be Account');
    }

    @isTest
    static void testReceiveMessage_LeadFound() {
        setupRestContext(new Map<String, String>{
            'From'       => 'whatsapp:+916543210987',
            'Body'       => 'Lead message',
            'MessageSid' => 'SM_WA_LEAD_001'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        List<Message__c> msgs = [
            SELECT Id, Related_Object_Type__c
            FROM Message__c
            WHERE External_Message_Id__c = 'SM_WA_LEAD_001'
        ];
        System.assertEquals(1,      msgs.size(),                     'Message should be saved');
        System.assertEquals('Lead', msgs[0].Related_Object_Type__c, 'Object type should be Lead');
    }

    // ═══════════════════════════════════════════
    // TEST: Default Contact Lead 
    // ═══════════════════════════════════════════

    @isTest
    static void testReceiveMessage_DefaultContactLead() {
        // Delete all mappings — default Contact and Lead will be applied
        delete [SELECT Id FROM Twilio_Object_Mapping__c];

        setupRestContext(new Map<String, String>{
            'From'       => 'whatsapp:+919876543210',
            'Body'       => 'Default mapping test',
            'MessageSid' => 'SM_DEFAULT_001'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        List<Message__c> msgs = [
            SELECT Id, Related_Object_Type__c
            FROM Message__c
            WHERE External_Message_Id__c = 'SM_DEFAULT_001'
        ];
        System.assertEquals(1,         msgs.size(),                     'Message should be saved');
        System.assertEquals('Contact', msgs[0].Related_Object_Type__c, 'Should default to Contact');
    }

    // ═══════════════════════════════════════════
    // TEST: SMS incoming — ignore
    // ═══════════════════════════════════════════

    @isTest
    static void testReceiveMessage_SMS_Ignored() {
        setupRestContext(new Map<String, String>{
            'From'       => '+919876543210',
            'Body'       => 'SMS message',
            'MessageSid' => 'SM_SMS_001'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode);
        System.assertEquals(0, [SELECT Id FROM Message__c
            WHERE External_Message_Id__c = 'SM_SMS_001'].size(), 'SMS should not be saved');
        System.assert(RestContext.response.responseBody.toString().contains('ignored'));
    }

    // ═══════════════════════════════════════════
    // TEST: Status update
    // ═══════════════════════════════════════════

    @isTest
    static void testReceiveMessage_StatusUpdate_Delivered() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => 'SM_EXISTING_001',
            'MessageStatus' => 'delivered'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        Message__c msg = [
            SELECT Message_Status__c, Delivered_At__c
            FROM Message__c
            WHERE External_Message_Id__c = 'SM_EXISTING_001'
        ];
        System.assertEquals('delivered', msg.Message_Status__c);
        System.assertNotEquals(null, msg.Delivered_At__c);
    }

    @isTest
    static void testReceiveMessage_StatusUpdate_Read() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => 'SM_EXISTING_001',
            'MessageStatus' => 'read'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        Message__c msg = [
            SELECT Is_Read__c, Read_At__c
            FROM Message__c
            WHERE External_Message_Id__c = 'SM_EXISTING_001'
        ];
        System.assertEquals(true, msg.Is_Read__c);
        System.assertNotEquals(null, msg.Read_At__c);
    }

    @isTest
    static void testReceiveMessage_StatusUpdate_NotFound() {
        setupRestContext(new Map<String, String>{
            'MessageSid'    => 'SM_NOTEXIST_999',
            'MessageStatus' => 'delivered'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode, 'Should handle missing message gracefully');
    }

    // ═══════════════════════════════════════════
    // TEST: Duplicate message
    // ═══════════════════════════════════════════

    @isTest
    static void testReceiveMessage_Duplicate() {
        setupRestContext(new Map<String, String>{
            'From'       => 'whatsapp:+919876543210',
            'Body'       => 'Duplicate message',
            'MessageSid' => 'SM_EXISTING_001'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        System.assertEquals(1, [SELECT Id FROM Message__c
            WHERE External_Message_Id__c = 'SM_EXISTING_001'].size(), 'Duplicate should not be inserted');
        System.assert(RestContext.response.responseBody.toString().contains('DUPLICATE'));
    }

    // ═══════════════════════════════════════════
    // TEST: No record found
    // ═══════════════════════════════════════════

  @isTest
static void testReceiveMessage_NoRecordFound() {
    setupRestContext(new Map<String, String>{
        'From'       => 'whatsapp:+911111111111',
        'Body'       => 'Unknown number',
        'MessageSid' => 'SM_UNKNOWN_001'
    });

    Test.startTest();
    TwilioWebhookHandler.receiveMessage();
    Test.stopTest();

    System.assertEquals(200, RestContext.response.statusCode);
    
    //  The message should be saved
    List<Message__c> msgs = [
        SELECT Id, Related_Record_Id__c, Related_Object_Type__c
        FROM Message__c
        WHERE External_Message_Id__c = 'SM_UNKNOWN_001'
    ];
    System.assertEquals(1, msgs.size(), 
        'Message should be saved for unknown number');
    
    //  The Related Record ID should be empty
    System.assertEquals(null, msgs[0].Related_Record_Id__c, 
        'Related Record ID should be empty');
    
    //  The object type should be ‘Unknown’.
    System.assertEquals('Unknown', msgs[0].Related_Object_Type__c,
        'Object type should be Unknown');
    
    // The response should be OK
    System.assert(
        RestContext.response.responseBody.toString().contains('ok'),
        'Response should be ok'
    );
}

    // ═══════════════════════════════════════════
    // TEST: Invalid phone
    // ═══════════════════════════════════════════

    @isTest
    static void testReceiveMessage_InvalidPhone() {
        setupRestContext(new Map<String, String>{
            'From'       => 'whatsapp:+91abc',
            'Body'       => 'Invalid phone',
            'MessageSid' => 'SM_INVALID_001'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        System.assertEquals(400, RestContext.response.statusCode, 'Should return 400 for invalid phone');
    }

    // ═══════════════════════════════════════════
    // TEST: Blank body
    // ═══════════════════════════════════════════

    @isTest
    static void testReceiveMessage_BlankBody() {
        setupRestContext(new Map<String, String>{
            'From'       => 'whatsapp:+919876543210',
            'Body'       => '',
            'MessageSid' => 'SM_BLANK_001'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        System.assertEquals(0, [SELECT Id FROM Message__c
            WHERE External_Message_Id__c = 'SM_BLANK_001'].size(), 'Blank body should not be saved');
    }

    // ═══════════════════════════════════════════
    // TEST: Reaction Added / Removed
    // ═══════════════════════════════════════════

    @isTest
    static void testReceiveMessage_ReactionAdded() {
        setupRestContext(new Map<String, String>{
            'From'               => 'whatsapp:+919876543210',
            'Body'               => 'reacted',
            'MessageSid'         => 'SM_REACTION_001',
            'EventType'          => 'onReactionAdded',
            'OriginalMessageSid' => 'SM_EXISTING_001',
            'ReactionEmoji'      => '👍'
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode);
        Message__c msg = [
            SELECT Reaction__c FROM Message__c
            WHERE External_Message_Id__c = 'SM_EXISTING_001'
        ];
        System.assertEquals('👍', msg.Reaction__c, 'Reaction should be set');
    }

    @isTest
    static void testReceiveMessage_ReactionRemoved() {
        Message__c msg = [SELECT Id FROM Message__c WHERE External_Message_Id__c = 'SM_EXISTING_001' LIMIT 1];
        msg.Reaction__c = '👍';
        update msg;

        setupRestContext(new Map<String, String>{
            'From'               => 'whatsapp:+919876543210',
            'Body'               => 'reacted',
            'MessageSid'         => 'SM_REMOVE_001',
            'EventType'          => 'onReactionRemoved',
            'OriginalMessageSid' => 'SM_EXISTING_001',
            'ReactionEmoji'      => ''
        });

        Test.startTest();
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode);
        Message__c updated = [
            SELECT Reaction__c FROM Message__c
            WHERE External_Message_Id__c = 'SM_EXISTING_001'
        ];
        System.assertEquals(null, updated.Reaction__c, 'Reaction should be removed');
    }

    // ═══════════════════════════════════════════
    // TEST: Phone normalization
    // ═══════════════════════════════════════════

    @isTest
    static void testReceiveMessage_PhoneNormalization() {
        Test.startTest();
        setupRestContext(new Map<String, String>{
            'From' => 'whatsapp:+919876543210', 'Body' => 'msg', 'MessageSid' => 'SM_NORM_91'
        });
        TwilioWebhookHandler.receiveMessage();

        setupRestContext(new Map<String, String>{
            'From' => 'whatsapp:09876543210', 'Body' => 'msg', 'MessageSid' => 'SM_NORM_0'
        });
        TwilioWebhookHandler.receiveMessage();
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode, 'Both prefix formats should be handled');
    }
    @isTest
static void testReceiveMessage_HistoryMatch() {
    // First, insert an outgoing message as if it was sent from Salesforce
    Contact con = [SELECT Id FROM Contact LIMIT 1];
    insert new Message__c(
        Phone__c               = '8824708887',
        Message_Text__c        = 'Outgoing message',
        Direction__c           = 'Sent',
        Channel__c             = 'WhatsApp',
        Status__c              = 'Sent',
        Message_Status__c      = 'delivered',
        Is_Read__c             = true,
        Related_Record_Id__c   = String.valueOf(con.Id),
        Related_Object_Type__c = 'Contact',
        Twilio_SID__c          = 'SM_OUT_001'
    );

    
    setupRestContext(new Map<String, String>{
        'From'       => 'whatsapp:+918824708887',
        'Body'       => 'Reply from user',
        'MessageSid' => 'SM_HISTORY_001'
    });

    Test.startTest();
    TwilioWebhookHandler.receiveMessage();
    Test.stopTest();

    List<Message__c> msgs = [
        SELECT Id, Related_Record_Id__c, Related_Object_Type__c
        FROM Message__c
        WHERE External_Message_Id__c = 'SM_HISTORY_001'
    ];
    System.assertEquals(1,                        msgs.size(),                     'Message should be saved');
    System.assertEquals('Contact',                msgs[0].Related_Object_Type__c, 'Should match Contact from history');
    System.assertEquals(String.valueOf(con.Id),   msgs[0].Related_Record_Id__c,   'Should match Contact Id from history');
}
@isTest
static void testReceiveMessage_OwnerIdSetCorrectly() {
    // Fetch the Contact owner
    Contact con = [SELECT Id, OwnerId FROM Contact LIMIT 1];

    setupRestContext(new Map<String, String>{
        'From'       => 'whatsapp:+919876543210',
        'Body'       => 'Owner test message',
        'MessageSid' => 'SM_OWNER_001'
    });

    Test.startTest();
    TwilioWebhookHandler.receiveMessage();
    Test.stopTest();

    Message__c msg = [
        SELECT Id, OwnerId, Related_Record_Id__c
        FROM Message__c
        WHERE External_Message_Id__c = 'SM_OWNER_001'
        LIMIT 1
    ];

    System.assertNotEquals(null, msg.OwnerId, 'OwnerId should be set');
    System.assertEquals(con.OwnerId, msg.OwnerId, 'OwnerId should match Contact owner');
}
@isTest
static void testReceiveMessage_DeletedRecord() {
    Contact con = [SELECT Id FROM Contact LIMIT 1];

    
    insert new Message__c(
        Phone__c               = '9123456789',
        Message_Text__c        = 'Old message',
        Channel__c             = 'WhatsApp',
        Direction__c           = 'Received',
        Status__c              = 'Received',
        Message_Status__c      = 'delivered',
        Related_Record_Id__c   = String.valueOf(con.Id),
        Related_Object_Type__c = 'Contact',
        External_Message_Id__c = 'SM_DEL_OLD_001',
        Twilio_SID__c          = 'SM_DEL_OLD_001'
    );

    
    delete con;

    setupRestContext(new Map<String, String>{
        'From'       => 'whatsapp:+919123456789',
        'Body'       => 'Message after delete',
        'MessageSid' => 'SM_DEL_NEW_001'
    });

    Test.startTest();
    TwilioWebhookHandler.receiveMessage();
    Test.stopTest();

    System.assertEquals(200, RestContext.response.statusCode);

    List<Message__c> saved = [
        SELECT Id, Related_Record_Id__c
        FROM Message__c
        WHERE External_Message_Id__c = 'SM_DEL_NEW_001'
    ];
    System.assertEquals(1, saved.size(), 'Message should be saved');
    System.assertNotEquals(
        String.valueOf(con.Id),
        saved[0].Related_Record_Id__c,
        'Should not go to deleted record'
    );
}
}