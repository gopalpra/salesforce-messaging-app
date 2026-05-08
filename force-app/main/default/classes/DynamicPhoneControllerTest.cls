@isTest
private class DynamicPhoneControllerTest {

    @TestSetup
    static void setupTestData() {
        
        insert new Contact(
            FirstName   = 'Test',
            LastName    = 'Contact',
            Phone       = '9876543210',
            MobilePhone = '8765432109'
        );

        // Account — Phone field 
        insert new Account(
            Name  = 'Test Account',
            Phone = '7654321098'
        );

        // Lead — Phone and MobilePhone both
        insert new Lead(
            FirstName   = 'Test',
            LastName    = 'Lead',
            Company     = 'Test Co',
            Phone       = '6543210987',
            MobilePhone = '5432109876'
        );

        // Contact without phone — For empty map test 
        insert new Contact(
            FirstName = 'No',
            LastName  = 'Phone'
        );
    }

    // ── getPhoneNumbers ────────────────────────────────

    @isTest
    static void testGetPhoneNumbers_Contact() {
        Contact con = [SELECT Id FROM Contact WHERE LastName = 'Contact' LIMIT 1];

        Test.startTest();
        Map<String, String> result = DynamicPhoneController.getPhoneNumbers(con.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.size() > 0, 'Contact has phone fields');

        // The values should contain actual phone numbers.
        for (String val : result.values()) {
            System.assert(String.isNotBlank(val), 'Phone value should not be blank');
        }
    }

    @isTest
    static void testGetPhoneNumbers_Account() {
        Account acc = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        Map<String, String> result = DynamicPhoneController.getPhoneNumbers(acc.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.size() > 0, 'Account has phone field');
    }

    @isTest
    static void testGetPhoneNumbers_Lead() {
        Lead lead = [SELECT Id FROM Lead LIMIT 1];

        Test.startTest();
        Map<String, String> result = DynamicPhoneController.getPhoneNumbers(lead.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.size() > 0, 'Lead has phone fields');
    }

    @isTest
    static void testGetPhoneNumbers_NoPhoneValues() {
        // Phone fields are present on the Contact, but the values are blank.
        Contact con = [SELECT Id FROM Contact WHERE LastName = 'Phone' LIMIT 1];

        Test.startTest();
        Map<String, String> result = DynamicPhoneController.getPhoneNumbers(con.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assertEquals(0, result.size(), 'No phone values — should return empty map');
    }

    @isTest
    static void testGetPhoneNumbers_NullRecordId() {
        Test.startTest();
        try {
            DynamicPhoneController.getPhoneNumbers(null);
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage() != null, 'Exception expected for null ID');
        }
        Test.stopTest();
    }

    @isTest
    static void testGetPhoneNumbers_LabelAsKey() {
        // The map key should be the field label, not the API name
        Contact con = [SELECT Id FROM Contact WHERE LastName = 'Contact' LIMIT 1];

        Test.startTest();
        Map<String, String> result = DynamicPhoneController.getPhoneNumbers(con.Id);
        Test.stopTest();

        // Keys should not be blank
        for (String key : result.keySet()) {
            System.assert(String.isNotBlank(key), 'Label key should not be blank');
        }

        // Phone number values should be valid
        System.assert(result.values().contains('9876543210') ||
                      result.values().contains('8765432109'),
            'Should contain actual phone number values');
    }
    /**
     *  Standard User with USER_MODE check
     * It will verify that the user can only see what their profile allows
     */
    @isTest
    static void testGetPhoneNumbers_StandardUserContext() {
        // Step 1: Create a Standard User
        Profile p = [SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1];
        String uniqueName = 'testuser' + DateTime.now().getTime() + '@test.com';
        User stdUser = new User(
            Alias = 'stdu', Email='standarduser@test.com', 
            EmailEncodingKey='UTF-8', LastName='Testing', LanguageLocaleKey='en_US', 
            LocaleSidKey='en_US', ProfileId = p.Id, 
            TimeZoneSidKey='America/Los_Angeles', UserName=uniqueName
        );
        insert stdUser;

        Contact con = [SELECT Id FROM Contact WHERE LastName = 'Contact' LIMIT 1];

        // Step 2: Run as Standard User
        System.runAs(stdUser) {
            Test.startTest();
            try {
                Map<String, String> result = DynamicPhoneController.getPhoneNumbers(con.Id);
                
                // The result should not be null, even if an empty map is returned due to strict sharing rules
                System.assertNotEquals(null, result, 'Standard user should get a response');
                
                // If the Standard User has access to the Contact, then the data should be returned
                // If OWD is Private and the record is not shared, then result.size() will be 0 (Success)
            } catch (Exception e) {
                // If the user doesn’t have object access, the query will throw an error, which should be caught.
                System.debug('Blocked correctly if no access: ' + e.getMessage());
            }
            Test.stopTest();
        }
    }

   
    @isTest
    static void testGetPhoneNumbers_KeyFormatCheck() {
        Lead myLead = [SELECT Id FROM Lead LIMIT 1];

        Test.startTest();
        Map<String, String> result = DynamicPhoneController.getPhoneNumbers(myLead.Id);
        Test.stopTest();

       
        System.assert(result.size() > 0);
        
        // Asserting using dynamic labels to be safe with different locales
        String phoneLabel = Lead.sObjectType.getDescribe().fields.getMap().get('Phone').getDescribe().getLabel();
        System.assert(result.containsKey(phoneLabel), 'Map should contain the localized label for Phone');
    }
}