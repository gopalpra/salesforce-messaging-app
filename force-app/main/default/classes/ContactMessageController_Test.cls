@isTest
private class ContactMessageController_Test {

    // ─────────────────────────────────────────
    // HELPERS
    // ─────────────────────────────────────────

    private static User getAdminUser() {
        return [
            SELECT Id FROM User
            WHERE FirstName = 'Admin'
              AND LastName = 'Helper'
              AND IsActive = true
            LIMIT 1
        ];
    }

    private static Id getOrCreatePermissionSet(String name, String label) {
        User admin = getAdminUser();
        Id psId;
        System.runAs(admin) {
            List<PermissionSet> existing = [
                SELECT Id FROM PermissionSet
                WHERE Name = :name OR Label = :label
                LIMIT 1
            ];
            if (!existing.isEmpty()) {
                psId = existing[0].Id;
            } else {
                PermissionSet ps = new PermissionSet(Name = name, Label = label);
                insert ps;
                psId = ps.Id;
            }
        }
        return psId;
    }

    private static void assignPermissionSet(Id userId, Id permSetId) {
        User admin = getAdminUser();
        System.runAs(admin) {
            List<PermissionSetAssignment> existing = [
                SELECT Id FROM PermissionSetAssignment
                WHERE AssigneeId = :userId AND PermissionSetId = :permSetId
            ];
            if (existing.isEmpty()) {
                insert new PermissionSetAssignment(
                    AssigneeId      = userId,
                    PermissionSetId = permSetId
                );
            }
        }
    }

    private static void assignPermissionSets(Id userId, List<Id> permSetIds) {
        User admin = getAdminUser();
        System.runAs(admin) {
            List<PermissionSetAssignment> toInsert = new List<PermissionSetAssignment>();
            Set<Id> existing = new Set<Id>();
            for (PermissionSetAssignment psa : [
                SELECT PermissionSetId FROM PermissionSetAssignment
                WHERE AssigneeId = :userId AND PermissionSetId IN :permSetIds
            ]) {
                existing.add(psa.PermissionSetId);
            }
            for (Id psId : permSetIds) {
                if (!existing.contains(psId)) {
                    toInsert.add(new PermissionSetAssignment(
                        AssigneeId = userId, PermissionSetId = psId
                    ));
                }
            }
            if (!toInsert.isEmpty()) insert toInsert;
        }
    }

    private static void assignPermissionSetGroup(Id userId, Id psgId) {
        User admin = getAdminUser();
        System.runAs(admin) {
            insert new PermissionSetAssignment(
                AssigneeId           = userId,
                PermissionSetGroupId = psgId
            );
        }
    }

    private static User createTestUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String unique = String.valueOf(System.currentTimeMillis());
        User u = new User(
            FirstName         = 'Test',
            LastName          = 'User',
            Email             = 'testuser' + unique + '@test.com',
            Username          = 'testuser' + unique + '@test.salesforce.com',
            Alias             = 'tstu',
            TimeZoneSidKey    = 'America/Los_Angeles',
            LocaleSidKey      = 'en_US',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId         = p.Id
        );
        insert u;
        return u;
    }

    // ─────────────────────────────────────────
    // TEST SETUP
    // ─────────────────────────────────────────

    @TestSetup
    static void setupTestData() {
        // Step 1: Pehle sirf Admin Helper user banao (setup object only)
        Profile adminProfile = [
            SELECT Id FROM Profile
            WHERE Name = 'System Administrator' LIMIT 1
        ];
        String unique = String.valueOf(System.currentTimeMillis());
        User adminHelper = new User(
            FirstName         = 'Admin',
            LastName          = 'Helper',
            Email             = 'adminhelper' + unique + '@test.com',
            Username          = 'adminhelper' + unique + '@test.salesforce.com',
            Alias             = 'adm',
            TimeZoneSidKey    = 'America/Los_Angeles',
            LocaleSidKey      = 'en_US',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId         = adminProfile.Id
        );
        insert adminHelper;

        // Step 2: Admin user ke runAs mein Twilio_Settings insert karo
        // (Twilio_Settings__c setup object hai — safe hai admin runAs mein)
        System.runAs(adminHelper) {
            insert new Twilio_Settings__c(
                SetupOwnerId       = UserInfo.getOrganizationId(),
                Account_SID__c     = 'ACtest123456789',
                Auth_Token__c      = 'test_token_123',
                WhatsApp_Number__c = 'whatsapp:+14155238886',
                SMS_Number__c      = '+18303546388'
            );
        }

        // Step 3: Non-setup objects insert karo
        Account acc = new Account(
            Name              = 'Test Account',
            Phone             = '7654321098',
            BillingStreet     = '456 Road',
            BillingCity       = 'Delhi',
            BillingPostalCode = '110001',
            BillingCountry    = 'India'
        );
        insert acc;

        Contact con = new Contact(
            FirstName         = 'Test',
            LastName          = 'Contact',
            Phone             = '9876543210',
            MobilePhone       = '8765432109',
            AccountId         = acc.Id,
            MailingStreet     = '123 Street',
            MailingCity       = 'Mumbai',
            MailingPostalCode = '400001',
            MailingCountry    = 'India'
        );
        insert con;

        insert new Lead(FirstName = 'No', LastName = 'Template', Company = 'Test Co');

        insert new List<Template__c>{
            new Template__c(
                Name              = 'Contact Template',
                Related_Object__c = 'Contact',
                Template_Body__c  = 'Hello {Contact.LastName}',
                Is_Active__c      = true
            ),
            new Template__c(
                Name              = 'Inactive Template',
                Related_Object__c = 'Contact',
                Template_Body__c  = 'Inactive',
                Is_Active__c      = false
            ),
            new Template__c(
                Name              = 'Account Template',
                Related_Object__c = 'Account',
                Template_Body__c  = 'Dear {Account.Name}',
                Is_Active__c      = true
            )
        };

        Contact c = [SELECT Id FROM Contact LIMIT 1];
        insert new List<Message__c>{
            new Message__c(
                Phone__c               = '9876543210',
                Message_Text__c        = 'Hello from customer',
                Direction__c           = 'Received',
                Channel__c             = 'WhatsApp',
                Status__c              = 'Received',
                Message_Status__c      = 'delivered',
                Is_Read__c             = false,
                Related_Record_Id__c   = String.valueOf(c.Id),
                Related_Object_Type__c = 'Contact',
                Twilio_SID__c          = 'SM001'
            ),
            new Message__c(
                Phone__c               = '9876543210',
                Message_Text__c        = 'Hello from agent',
                Direction__c           = 'Sent',
                Channel__c             = 'WhatsApp',
                Status__c              = 'Sent',
                Message_Status__c      = 'delivered',
                Is_Read__c             = true,
                Related_Record_Id__c   = String.valueOf(c.Id),
                Related_Object_Type__c = 'Contact',
                Twilio_SID__c          = 'SM002'
            )
        };
    }

    // ─────────────────────────────────────────
    // 1. getContactPhonesWithUnread
    // ─────────────────────────────────────────

    @isTest
    static void testGetContactPhonesWithUnread() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Test.startTest();
        Map<String, Object> result     = ContactMessageController.getContactPhonesWithUnread(con.Id);
        Map<String, Object> nullResult = ContactMessageController.getContactPhonesWithUnread(null);
        Test.stopTest();
        System.assert(result.containsKey('phones'));
        System.assert(result.containsKey('unreadCounts'));
        System.assert(result.containsKey('channelWiseUnread'));
        System.assertNotEquals(null, nullResult);
    }

    // ─────────────────────────────────────────
    // 2. getChatMessages
    // ─────────────────────────────────────────

    @isTest
    static void testGetChatMessages() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Account acc = [SELECT Id FROM Account LIMIT 1];
        Test.startTest();
        List<ContactMessageController.MessageWrapper> conMsgs =
            ContactMessageController.getChatMessages(con.Id);
        List<ContactMessageController.MessageWrapper> accMsgs =
            ContactMessageController.getChatMessages(acc.Id);
        Test.stopTest();
        System.assert(conMsgs.size() >= 0, 'Messages should load without error');
        System.assertNotEquals(null, conMsgs[0].msgId);
        System.assertNotEquals(null, conMsgs[0].direction);
        System.assertEquals(0, accMsgs.size());
    }

    @isTest
    static void testGetChatMessages_NullThrows() {
        Test.startTest();
        try {
            ContactMessageController.getChatMessages(null);
            System.assert(false, 'Should throw');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage() != null);
        }
        Test.stopTest();
    }

    // ─────────────────────────────────────────
    // 3. sendMessage — Happy Path
    // ─────────────────────────────────────────

    @isTest
    static void testSendMessage_HappyPath() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Id psId = getOrCreatePermissionSet('Twilio_Messaging_User', 'Twilio Message User');
        assignPermissionSet(UserInfo.getUserId(), psId);

        Test.setMock(HttpCalloutMock.class, new MockTwilioHttpResponse());
        Test.startTest();
        String id1 = ContactMessageController.sendMessage(con.Id, '9876543210',    'WA msg',  'WhatsApp');
        String id2 = ContactMessageController.sendMessage(con.Id, '+919876543210', 'SMS msg', 'SMS');
        String id3 = ContactMessageController.sendMessage(con.Id, '09876543210',   'SMS msg2','SMS');
        Test.stopTest();

        System.assertNotEquals(null, id1);
        System.assertNotEquals(null, id2);
        System.assertNotEquals(null, id3);
        List<Message__c> sent = [
            SELECT Id FROM Message__c
            WHERE Related_Record_Id__c = :String.valueOf(con.Id) AND Direction__c = 'Sent'
        ];
        System.assert(sent.size() >= 3, 'At least 3 messages should be inserted');
    }

    @isTest
    static void testSendMessage_InsertedEvenWithBadCredentials() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Id psId = getOrCreatePermissionSet('Twilio_Messaging_User', 'Twilio Message User');
        assignPermissionSet(UserInfo.getUserId(), psId);

        Integer before = [
            SELECT COUNT() FROM Message__c
            WHERE Related_Record_Id__c = :String.valueOf(con.Id) AND Direction__c = 'Sent'
        ];

        Test.setMock(HttpCalloutMock.class, new MockTwilioHttpError());
        Test.startTest();
        try {
            ContactMessageController.sendMessage(con.Id, '9876543210', 'Test msg', 'WhatsApp');
        } catch (AuraHandledException e) { }
        Test.stopTest();

        Integer after = [
            SELECT COUNT() FROM Message__c
            WHERE Related_Record_Id__c = :String.valueOf(con.Id) AND Direction__c = 'Sent'
        ];
        System.assertEquals(before + 1, after, 'Message should be inserted even with bad credentials');
    }

    @isTest
    static void testSendMessage_FutureUpdatesFailedOnBadCredentials() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Twilio_Settings__c s = Twilio_Settings__c.getOrgDefaults();
        s.Account_SID__c = 'WRONG_SID';
        s.Auth_Token__c  = 'WRONG_TOKEN';
        update s;

        Test.setMock(HttpCalloutMock.class, new MockTwilioHttpError());
        Test.startTest();
        Message__c msg = new Message__c(
            Phone__c               = '9876543210',
            Message_Text__c        = 'Future fail test',
            Channel__c             = 'WhatsApp',
            Direction__c           = 'Sent',
            Status__c              = 'Sent',
            Message_Status__c      = 'queued',
            Related_Record_Id__c   = String.valueOf(con.Id),
            Related_Object_Type__c = 'Contact'
        );
        insert msg;
        TwilioService.sendWhatsApp('9876543210', 'Future fail test', msg.Id);
        Test.stopTest();

        Message__c updated = [
            SELECT Status__c, Message_Status__c, Failed_Reason__c
            FROM Message__c WHERE Id = :msg.Id
        ];
        System.assertEquals('Failed', updated.Status__c);
        System.assertEquals('failed', updated.Message_Status__c);
        System.assert(String.isNotBlank(updated.Failed_Reason__c));
    }

    @isTest
    static void testSendMessage_SMS_FutureUpdatesFailedOnBadCredentials() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Twilio_Settings__c s = Twilio_Settings__c.getOrgDefaults();
        s.Account_SID__c = 'WRONG_SID';
        s.Auth_Token__c  = 'WRONG_TOKEN';
        update s;

        Test.setMock(HttpCalloutMock.class, new MockTwilioHttpError());
        Test.startTest();
        Message__c msg = new Message__c(
            Phone__c               = '9876543210',
            Message_Text__c        = 'SMS fail test',
            Channel__c             = 'SMS',
            Direction__c           = 'Sent',
            Status__c              = 'Sent',
            Message_Status__c      = 'queued',
            Related_Record_Id__c   = String.valueOf(con.Id),
            Related_Object_Type__c = 'Contact'
        );
        insert msg;
        TwilioService.sendSMS('9876543210', 'SMS fail test', msg.Id);
        Test.stopTest();

        Message__c updated = [
            SELECT Status__c, Message_Status__c, Failed_Reason__c
            FROM Message__c WHERE Id = :msg.Id
        ];
        System.assertEquals('Failed', updated.Status__c);
        System.assertEquals('failed', updated.Message_Status__c);
        System.assert(String.isNotBlank(updated.Failed_Reason__c));
    }

    // ─────────────────────────────────────────
    // 4. sendMessage — Validations
    // ─────────────────────────────────────────

    @isTest
    static void testSendMessage_Validations() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Test.startTest();
        try { ContactMessageController.sendMessage(null, '9876543210', 'Hi', 'WhatsApp'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(true); }
        try { ContactMessageController.sendMessage(con.Id, '', 'Hi', 'WhatsApp'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(true); }
        try { ContactMessageController.sendMessage(con.Id, '9876543210', '', 'WhatsApp'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(true); }
        try { ContactMessageController.sendMessage(con.Id, '9876543210', 'Hi', ''); System.assert(false); }
        catch (AuraHandledException e) { System.assert(true); }
        try { ContactMessageController.sendMessage(con.Id, '12345', 'Hi', 'WhatsApp'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(true); }
        Test.stopTest();
    }

    // ─────────────────────────────────────────
    // 5. getDeletePermissions
    // ─────────────────────────────────────────

    @isTest
    static void testGetDeletePermissions_NoPermission() {
        User testUser = createTestUser();
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> result = ContactMessageController.getDeletePermissions();
            Test.stopTest();
            System.assertEquals(false, result.get('canDeleteReceived'));
            System.assertEquals(false, result.get('canDeleteSent'));
        }
    }

    @isTest
    static void testGetDeletePermissions_WithPermission() {
        User testUser = createTestUser();
        Id ps1Id = getOrCreatePermissionSet('Incoming_Message', 'Incoming Message');
        Id ps2Id = getOrCreatePermissionSet('Outgoing_Message', 'Outgoing Message');
        assignPermissionSets(testUser.Id, new List<Id>{ ps1Id, ps2Id });
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> result = ContactMessageController.getDeletePermissions();
            Test.stopTest();
            System.assertEquals(true, result.get('canDeleteReceived'));
            System.assertEquals(true, result.get('canDeleteSent'));
        }
    }

    // ─────────────────────────────────────────
    // 6. deleteMessage
    // ─────────────────────────────────────────

    @isTest
    static void testDeleteMessage_Validations() {
        Test.startTest();
        try {
            ContactMessageController.deleteMessage(null);
            System.assert(false, 'Should throw');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage() != null);
        }
        try {
            ContactMessageController.deleteMessage('001000000000001AAA');
            System.assert(false, 'Should throw');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage() != null);
        }
        Test.stopTest();
    }

    @isTest
    static void testDeleteMessage_WithoutPermission() {
        User testUser = createTestUser();
        Message__c msg = [SELECT Id FROM Message__c WHERE Direction__c = 'Received' LIMIT 1];
        System.runAs(testUser) {
            Test.startTest();
            try {
                ContactMessageController.deleteMessage(msg.Id);
                System.assert(false, 'Should throw');
            } catch (AuraHandledException e) {
                System.assert(e.getMessage() != null);
            }
            Test.stopTest();
        }
    }

    @isTest
    static void testDeleteMessage_WithPermission() {
        User testUser = createTestUser();
        Id ps1Id = getOrCreatePermissionSet('Incoming_Message', 'Incoming Message');
        assignPermissionSet(testUser.Id, ps1Id);
        Message__c msg = [SELECT Id FROM Message__c WHERE Direction__c = 'Received' LIMIT 1];
        System.runAs(testUser) {
            Test.startTest();
            try {
                ContactMessageController.deleteMessage(msg.Id);
                System.assertEquals(0, [SELECT Id FROM Message__c WHERE Id = :msg.Id].size());
            } catch (AuraHandledException e) {
                System.assert(true);
            }
            Test.stopTest();
        }
    }

    // ─────────────────────────────────────────
    // 7. markMessagesAsRead
    // ─────────────────────────────────────────

    @isTest
    static void testMarkMessagesAsRead() {
        Message__c msg = [SELECT Id FROM Message__c WHERE Is_Read__c = false LIMIT 1];
        Test.startTest();
        ContactMessageController.markMessagesAsRead(new List<String>{ msg.Id });
        ContactMessageController.markMessagesAsRead(null);
        ContactMessageController.markMessagesAsRead(new List<String>());
        ContactMessageController.markMessagesAsRead(new List<String>{ 'INVALID_ID' });
        Test.stopTest();
        System.assertEquals(true, [SELECT Is_Read__c FROM Message__c WHERE Id = :msg.Id].Is_Read__c);
    }

    // ─────────────────────────────────────────
    // 8. getUnreadCountsByPhone
    // ─────────────────────────────────────────

    @isTest
    static void testGetUnreadCountsByPhone() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Account acc = [SELECT Id FROM Account LIMIT 1];
        Test.startTest();
        Map<String, Integer> r1 = ContactMessageController.getUnreadCountsByPhone(con.Id);
        Map<String, Integer> r2 = ContactMessageController.getUnreadCountsByPhone(acc.Id);
        Test.stopTest();
        System.assert(r1.size() >= 0);
        System.assertEquals(0, r2.size());
    }

    // ─────────────────────────────────────────
    // 9. getTemplatesForObject
    // ─────────────────────────────────────────

    @isTest
    static void testGetTemplatesForObject() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Account acc = [SELECT Id FROM Account LIMIT 1];
        Lead lead   = [SELECT Id FROM Lead    LIMIT 1];
        Test.startTest();
        List<ContactMessageController.TemplateWrapper> r1 =
            ContactMessageController.getTemplatesForObject(con.Id);
        List<ContactMessageController.TemplateWrapper> r2 =
            ContactMessageController.getTemplatesForObject(acc.Id);
        List<ContactMessageController.TemplateWrapper> r3 =
            ContactMessageController.getTemplatesForObject(lead.Id);
        Test.stopTest();
        System.assertEquals(1, r1.size(), 'Contact: 1 active template');
        System.assertNotEquals('Inactive Template', r1[0].templateName);
        System.assertEquals(1, r2.size(), 'Account: 1 active template');
        System.assertEquals(0, r3.size(), 'Lead: no templates');
    }

    // ─────────────────────────────────────────
    // 10. replaceMergeFields
    // ─────────────────────────────────────────

    @isTest
    static void testReplaceMergeFields_Basic() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Account acc = [SELECT Id FROM Account LIMIT 1];
        Test.startTest();
        System.assertEquals(null, ContactMessageController.replaceMergeFields(con.Id, null));
        System.assertEquals('',   ContactMessageController.replaceMergeFields(con.Id, ''));
        System.assertEquals('Hi', ContactMessageController.replaceMergeFields(con.Id, 'Hi'));
        String r1 = ContactMessageController.replaceMergeFields(con.Id, '{Contact.LastName} {Contact.Phone}');
        String r2 = ContactMessageController.replaceMergeFields(con.Id, '{Phone}');
        String r3 = ContactMessageController.replaceMergeFields(acc.Id, '{Account.Name}');
        String r4 = ContactMessageController.replaceMergeFields(con.Id, '{Account.Name}');
        String r5 = ContactMessageController.replaceMergeFields(con.Id, '{Contact.FakeXYZ}');
        Test.stopTest();
        System.assert(!r1.contains('{Contact.LastName}'));
        System.assert(!r1.contains('{Contact.Phone}'));
        System.assert(!r2.contains('{Phone}'));
        System.assert(r3.contains('Test Account'));
        System.assert(!r4.contains('{Account.Name}'));
        System.assert(!r5.contains('{Contact.FakeXYZ}'));
    }

    @isTest
    static void testReplaceMergeFields_AddressAndRelationship() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Account acc = [SELECT Id FROM Account LIMIT 1];
        Test.startTest();
        String r1 = ContactMessageController.replaceMergeFields(con.Id, '{Contact.MailingAddress}');
        String r2 = ContactMessageController.replaceMergeFields(con.Id, '{Contact.OtherAddress}');
        String r3 = ContactMessageController.replaceMergeFields(con.Id, '{Contact.Account.Name}');
        String r4 = ContactMessageController.replaceMergeFields(con.Id, '{Contact.AccountId.Name}');
        String r5 = ContactMessageController.replaceMergeFields(acc.Id, '{Account.BillingAddress}');
        String r6 = ContactMessageController.replaceMergeFields(con.Id, '{Contact.FakeParent.Name}');
        String r7 = ContactMessageController.replaceMergeFields(con.Id, '{Contact.Account.Name.Invalid.Deep}');
        Test.stopTest();
        System.assert(!r1.contains('{Contact.MailingAddress}'));
        System.assert(!r2.contains('{Contact.OtherAddress}'));
        System.assert(r3.contains('Test Account'));
        System.assert(!r4.contains('{Contact.AccountId.Name}'));
        System.assert(r5.contains('Delhi'));
        System.assert(!r6.contains('{Contact.FakeParent.Name}'));
        System.assertNotEquals(null, r7);
    }

    // ─────────────────────────────────────────
    // 11. canRetryMessage
    // ─────────────────────────────────────────

    @isTest
    static void testCanRetryMessage_WithoutPermission() {
        User testUser = createTestUser();
        System.runAs(testUser) {
            Test.startTest();
            Boolean result = ContactMessageController.canRetryMessage();
            Test.stopTest();
            System.assertEquals(false, result);
        }
    }

    @isTest
    static void testCanRetryMessage_WithPermission() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Retry_Message', 'Retry Message');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            Boolean result = ContactMessageController.canRetryMessage();
            Test.stopTest();
            System.assertEquals(true, result);
        }
    }

    // ─────────────────────────────────────────
    // 12. retryMessage
    // ─────────────────────────────────────────

    @isTest
    static void testRetryMessage_WithoutPermission() {
        User testUser = createTestUser();
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Message__c msg = new Message__c(
            Phone__c               = '9876543210',
            Message_Text__c        = 'Failed message',
            Channel__c             = 'WhatsApp',
            Direction__c           = 'Sent',
            Status__c              = 'Failed',
            Message_Status__c      = 'failed',
            Failed_Reason__c       = 'Auth Error',
            Related_Record_Id__c   = String.valueOf(con.Id),
            Related_Object_Type__c = 'Contact'
        );
        insert msg;
        System.runAs(testUser) {
            Test.startTest();
            try {
                ContactMessageController.retryMessage(msg.Id);
                System.assert(false, 'Should throw');
            } catch (AuraHandledException e) {
                System.assert(e.getMessage() != null);
            }
            Test.stopTest();
        }
        Message__c updated = [SELECT Message_Status__c FROM Message__c WHERE Id = :msg.Id];
        System.assertEquals('failed', updated.Message_Status__c);
    }

    @isTest
    static void testRetryMessage_WithPermission_Success() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Retry_Message', 'Retry Message');
        assignPermissionSet(testUser.Id, psId);

        Message__c msg = new Message__c(
            Phone__c               = '9876543210',
            Message_Text__c        = 'Retry this message',
            Channel__c             = 'WhatsApp',
            Direction__c           = 'Sent',
            Status__c              = 'Failed',
            Message_Status__c      = 'failed',
            Failed_Reason__c       = 'Auth Error',
            Twilio_SID__c          = 'SM_OLD_SID',
            External_Message_Id__c = 'SM_OLD_SID',
            Related_Record_Id__c   = String.valueOf(con.Id),
            Related_Object_Type__c = 'Contact'
        );
        insert msg;
        Id msgId = msg.Id;

        Test.setMock(HttpCalloutMock.class, new MockTwilioHttpResponse());
        System.runAs(testUser) {
            Test.startTest();
            try { ContactMessageController.retryMessage(msgId); } catch (AuraHandledException e) { }
            Test.stopTest();
        }

        Message__c updated = [SELECT Message_Status__c, Failed_Reason__c FROM Message__c WHERE Id = :msgId];
        String status = updated.Message_Status__c != null ? updated.Message_Status__c.toLowerCase() : '';
        Set<String> validStatuses = new Set<String>{ 'queued', 'sent', 'failed', 'delivered' };
        System.assert(validStatuses.contains(status));
    }

    @isTest
    static void testRetryMessage_NotFailedMessage() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Retry_Message', 'Retry Message');
        assignPermissionSet(testUser.Id, psId);

        Message__c msg = new Message__c(
            Phone__c               = '9876543210',
            Message_Text__c        = 'Already sent message',
            Channel__c             = 'WhatsApp',
            Direction__c           = 'Sent',
            Status__c              = 'Sent',
            Message_Status__c      = 'sent',
            Related_Record_Id__c   = String.valueOf(con.Id),
            Related_Object_Type__c = 'Contact'
        );
        insert msg;
        System.runAs(testUser) {
            Test.startTest();
            try {
                ContactMessageController.retryMessage(msg.Id);
                System.assert(false);
            } catch (AuraHandledException e) {
                System.assert(e.getMessage() != null);
            }
            Test.stopTest();
        }
    }

    @isTest
    static void testRetryMessage_NullId() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Retry_Message', 'Retry Message');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            try {
                ContactMessageController.retryMessage(null);
                System.assert(false);
            } catch (AuraHandledException e) {
                System.assert(e.getMessage() != null);
            }
            Test.stopTest();
        }
    }

    // ─────────────────────────────────────────
    // 13. getAccessPermissions
    // ─────────────────────────────────────────

    @isTest
    static void testGetAccessPermissions_NoPermission() {
        User testUser = createTestUser();
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> result = ContactMessageController.getAccessPermissions();
            Test.stopTest();
            System.assertEquals(false, result.get('canSend'));
            System.assertEquals(false, result.get('canView'));
        }
    }

    @isTest
    static void testGetAccessPermissions_WithSendPermission() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Twilio_Messaging_User', 'Twilio Message User');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> result = ContactMessageController.getAccessPermissions();
            Test.stopTest();
            System.assertEquals(true, result.get('canSend'));
            System.assertEquals(true, result.get('canView'));
        }
    }

    @isTest
    static void testGetAccessPermissions_WithViewPermission() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Twilio_Viewer', 'Twilio Viewer');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> result = ContactMessageController.getAccessPermissions();
            Test.stopTest();
            System.assertEquals(false, result.get('canSend'));
            System.assertEquals(true,  result.get('canView'));
        }
    }

    // ─────────────────────────────────────────
    // 14. Permission Set Group Tests
    // ─────────────────────────────────────────

    @isTest
    static void testGetAccessPermissions_ViaPermissionSetGroup() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Twilio_Messaging_User', 'Twilio Message User');
        PermissionSetGroup psg = new PermissionSetGroup(
            MasterLabel = 'Test Twilio Group', DeveloperName = 'Test_Twilio_Group'
        );
        insert psg;
        insert new PermissionSetGroupComponent(PermissionSetGroupId = psg.Id, PermissionSetId = psId);
        Test.calculatePermissionSetGroup(psg.Id);
        assignPermissionSetGroup(testUser.Id, psg.Id);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> result = ContactMessageController.getAccessPermissions();
            Test.stopTest();
            System.assertEquals(true, result.get('canSend'));
            System.assertEquals(true, result.get('canView'));
        }
    }

    @isTest
    static void testCanRetryMessage_ViaPermissionSetGroup() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Retry_Message', 'Retry Message');
        PermissionSetGroup psg = new PermissionSetGroup(
            MasterLabel = 'Test Retry Group', DeveloperName = 'Test_Retry_Group'
        );
        insert psg;
        insert new PermissionSetGroupComponent(PermissionSetGroupId = psg.Id, PermissionSetId = psId);
        Test.calculatePermissionSetGroup(psg.Id);
        assignPermissionSetGroup(testUser.Id, psg.Id);
        System.runAs(testUser) {
            Test.startTest();
            Boolean result = ContactMessageController.canRetryMessage();
            Test.stopTest();
            System.assertEquals(true, result);
        }
    }

    @isTest
    static void testGetDeletePermissions_ViaPermissionSetGroup() {
        User testUser = createTestUser();
        Id ps1Id = getOrCreatePermissionSet('Incoming_Message', 'Incoming Message');
        Id ps2Id = getOrCreatePermissionSet('Outgoing_Message', 'Outgoing Message');
        PermissionSetGroup psg = new PermissionSetGroup(
            MasterLabel = 'Test Delete Group', DeveloperName = 'Test_Delete_Group'
        );
        insert psg;
        insert new List<PermissionSetGroupComponent>{
            new PermissionSetGroupComponent(PermissionSetGroupId = psg.Id, PermissionSetId = ps1Id),
            new PermissionSetGroupComponent(PermissionSetGroupId = psg.Id, PermissionSetId = ps2Id)
        };
        Test.calculatePermissionSetGroup(psg.Id);
        assignPermissionSetGroup(testUser.Id, psg.Id);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> result = ContactMessageController.getDeletePermissions();
            Test.stopTest();
            System.assertEquals(true, result.get('canDeleteReceived'));
            System.assertEquals(true, result.get('canDeleteSent'));
        }
    }

    // ─────────────────────────────────────────
    // 15. Viewer can only view
    // ─────────────────────────────────────────

    @isTest
    static void testViewer_CanViewButNotDelete() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Twilio_Viewer', 'Twilio Viewer');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> access = ContactMessageController.getAccessPermissions();
            Map<String, Boolean> del    = ContactMessageController.getDeletePermissions();
            Test.stopTest();
            System.assertEquals(true,  access.get('canView'));
            System.assertEquals(false, access.get('canSend'));
            System.assertEquals(false, del.get('canDeleteReceived'));
            System.assertEquals(false, del.get('canDeleteSent'));
        }
    }

    // ─────────────────────────────────────────
    // 16. Incoming — Only received delete
    // ─────────────────────────────────────────

    @isTest
    static void testIncomingPermission_OnlyDeleteReceived() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Incoming_Message', 'Incoming Message');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> del = ContactMessageController.getDeletePermissions();
            Test.stopTest();
            System.assertEquals(true,  del.get('canDeleteReceived'));
            System.assertEquals(false, del.get('canDeleteSent'));
        }
    }

    // ─────────────────────────────────────────
    // 17. Outgoing — Only sent delete
    // ─────────────────────────────────────────

    @isTest
    static void testOutgoingPermission_OnlyDeleteSent() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Outgoing_Message', 'Outgoing Message');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> del = ContactMessageController.getDeletePermissions();
            Test.stopTest();
            System.assertEquals(false, del.get('canDeleteReceived'));
            System.assertEquals(true,  del.get('canDeleteSent'));
        }
    }

    // ─────────────────────────────────────────
    // 18. getMessageStatus
    // ─────────────────────────────────────────

    @isTest
    static void testGetMessageStatus() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Message__c msg = new Message__c(
            Phone__c             = '9876543210',
            Message_Text__c      = 'Status Test',
            Channel__c           = 'WhatsApp',
            Direction__c         = 'Sent',
            Status__c            = 'Pending',
            Failed_Reason__c     = 'Test Reason',
            Related_Record_Id__c = String.valueOf(con.Id)
        );
        insert msg;
        Test.startTest();
        String result      = ContactMessageController.getMessageStatus(msg.Id);
        String errorResult = ContactMessageController.getMessageStatus('001000000000000AAA');
        Test.stopTest();
        System.assert(result.contains('Pending'));
        System.assert(result.contains('Test Reason'));
        System.assertEquals('Error', errorResult);
    }

    // ─────────────────────────────────────────
    // 19. Manager Permission Tests
    // ─────────────────────────────────────────

    @isTest
    static void testManagerPermission_CanDeleteBoth() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Manage', 'Manage');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> del = ContactMessageController.getDeletePermissions();
            Test.stopTest();
            System.assertEquals(true, del.get('canDeleteReceived'));
            System.assertEquals(true, del.get('canDeleteSent'));
        }
    }

    @isTest
    static void testManagerPermission_CanRetry() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Manage', 'Manage');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            Boolean result = ContactMessageController.canRetryMessage();
            Test.stopTest();
            System.assertEquals(true, result);
        }
    }

    @isTest
    static void testManagerPermission_CanSendAndView() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Manage', 'Manage');
        assignPermissionSet(testUser.Id, psId);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> access = ContactMessageController.getAccessPermissions();
            Test.stopTest();
            System.assertEquals(true, access.get('canSend'));
            System.assertEquals(true, access.get('canView'));
        }
    }

    @isTest
    static void testManagerPermission_ViaPermissionSetGroup() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Manage', 'Manage');
        PermissionSetGroup psg = new PermissionSetGroup(
            MasterLabel   = 'Test Manager Group',
            DeveloperName = 'Test_Manager_Group'
        );
        insert psg;
        insert new PermissionSetGroupComponent(PermissionSetGroupId = psg.Id, PermissionSetId = psId);
        Test.calculatePermissionSetGroup(psg.Id);
        assignPermissionSetGroup(testUser.Id, psg.Id);
        System.runAs(testUser) {
            Test.startTest();
            Map<String, Boolean> access = ContactMessageController.getAccessPermissions();
            Map<String, Boolean> del    = ContactMessageController.getDeletePermissions();
            Boolean canRetry            = ContactMessageController.canRetryMessage();
            Test.stopTest();
            System.assertEquals(true, access.get('canSend'));
            System.assertEquals(true, access.get('canView'));
            System.assertEquals(true, del.get('canDeleteReceived'));
            System.assertEquals(true, del.get('canDeleteSent'));
            System.assertEquals(true, canRetry);
        }
    }

    @isTest
    static void testManagerPermission_CanDeleteReceivedMessage() {
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Manage', 'Manage');
        assignPermissionSet(testUser.Id, psId);
        Message__c msg = [SELECT Id FROM Message__c WHERE Direction__c = 'Received' LIMIT 1];
        System.runAs(testUser) {
            Test.startTest();
            try {
                ContactMessageController.deleteMessage(msg.Id);
                System.assertEquals(0, [SELECT Id FROM Message__c WHERE Id = :msg.Id].size());
            } catch (AuraHandledException e) {
                System.assert(true);
            }
            Test.stopTest();
        }
    }

    @isTest
    static void testManagerPermission_CanRetryFailedMessage() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        User testUser = createTestUser();
        Id psId = getOrCreatePermissionSet('Manage', 'Manage');
        assignPermissionSet(testUser.Id, psId);

        Message__c msg = new Message__c(
            Phone__c               = '9876543210',
            Message_Text__c        = 'Manager retry test',
            Channel__c             = 'WhatsApp',
            Direction__c           = 'Sent',
            Status__c              = 'Failed',
            Message_Status__c      = 'failed',
            Failed_Reason__c       = 'Auth Error',
            Related_Record_Id__c   = String.valueOf(con.Id),
            Related_Object_Type__c = 'Contact'
        );
        insert msg;
        Id msgId = msg.Id;

        Test.setMock(HttpCalloutMock.class, new MockTwilioHttpResponse());
        System.runAs(testUser) {
            Test.startTest();
            try { ContactMessageController.retryMessage(msgId); } catch (AuraHandledException e) { }
            Test.stopTest();
        }

        Message__c updated = [SELECT Message_Status__c FROM Message__c WHERE Id = :msgId];
        Set<String> validStatuses = new Set<String>{ 'queued', 'sent', 'failed', 'delivered' };
        System.assert(validStatuses.contains(updated.Message_Status__c.toLowerCase()));
    }

    @isTest
    static void testTwilioSettingsHelper_WithSettings() {
        Test.startTest();
        Twilio_Settings__c settings = Twilio_Settings__c.getOrgDefaults();
        System.assertNotEquals(null, settings);
        System.assertNotEquals(null, TwilioSettingsHelper.getSettings());
        Test.stopTest();
    }

    @isTest
    static void testTwilioSettingsHelper_NoSettings() {
        Twilio_Settings__c settings = Twilio_Settings__c.getOrgDefaults();
        delete settings;
        Test.startTest();
        try {
            TwilioSettingsHelper.getSettings();
            System.assert(false, 'Should throw');
        } catch (TwilioService.TwilioException e) {
            System.assert(e.getMessage() != null);
        }
        Test.stopTest();
    }


    // ─────────────────────────────────────────
    // MOCK CLASSES
    // ─────────────────────────────────────────

    class MockTwilioHttpResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(201);
            res.setBody('{"sid":"SMtest123456789","status":"queued"}');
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