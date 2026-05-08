@isTest
public class TemplateManagerControllerTest {

    // ═══════════════════════════════════════════
    // TEST DATA SETUP
    // ═══════════════════════════════════════════

    @TestSetup
    static void setupTestData() {
        insert new List<Template__c>{
            new Template__c(
                Name = 'Test Template One', Related_Object__c = 'Contact',
                Template_Body__c = 'Hello {Contact.Name}', Description__c = 'Test desc one',
                Is_Active__c = true
            ),
            new Template__c(
                Name = 'Test Template Two', Related_Object__c = 'Account',
                Template_Body__c = 'Dear {Account.Name}', Description__c = 'Test desc two',
                Is_Active__c = true
            ),
            new Template__c(
                Name = 'Inactive Template', Related_Object__c = 'Lead',
                Template_Body__c = 'Some body', Is_Active__c = false
            )
        };
    }

    // ═══════════════════════════════════════════
    // 1. getAllObjects
    // ═══════════════════════════════════════════

    @isTest
    static void testGetAllObjects() {
        Test.startTest();
        List<Map<String, String>> result = TemplateManagerController.getAllObjects();
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.size() > 0, 'Should return at least one object');

        // Label Or value check
        Map<String, String> first = result[0];
        System.assert(first.containsKey('label'), 'Should have label key');
        System.assert(first.containsKey('value'), 'Should have value key');
        System.assert(first.get('label').contains('('), 'Label should contain brackets');
        System.assert(first.get('label').contains(first.get('value')), 'Label should contain API name');

        //Excluded objects should not be present
        Set<String> values = new Set<String>();
        for (Map<String, String> obj : result) values.add(obj.get('value'));
        System.assert(!values.contains('WorkType'), 'WorkType should be excluded');
        System.assert(!values.contains('DuplicateRecordItem'), 'DuplicateRecordItem should be excluded');
        System.assert(!values.contains('EngagementChannelType'), 'EngagementChannelType should be excluded');
    }

    // ═══════════════════════════════════════════
    // 2. getObjectFields
    // ═══════════════════════════════════════════

    @isTest
    static void testGetObjectFields() {
        Test.startTest();
        List<Map<String, String>> valid   = TemplateManagerController.getObjectFields('Contact');
        List<Map<String, String>> blank   = TemplateManagerController.getObjectFields('');
        Test.stopTest();

        // Valid object
        System.assert(valid.size() > 0, 'Contact should have fields');
        System.assert(valid[0].containsKey('label'), 'Should have label');
        System.assert(valid[0].containsKey('value'), 'Should have value');
        System.assert(valid[0].containsKey('type'),  'Should have type');

        // The Account should have a Name field
        Boolean nameFound = false;
        List<Map<String, String>> accFields = TemplateManagerController.getObjectFields('Account');
        for (Map<String, String> f : accFields) {
            if (f.get('value') == 'Name') { nameFound = true; break; }
        }
        System.assert(nameFound, 'Account should have Name field');

        // Blank object
        System.assertEquals(0, blank.size(), 'Blank object should return empty list');

        // Invalid object
        try {
            TemplateManagerController.getObjectFields('FakeObject__xyz');
            System.assert(false, 'Should throw for invalid object');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage() != null);
        }
    }

    // ═══════════════════════════════════════════
    // 3. getParentObjects
    // ═══════════════════════════════════════════

    @isTest
    static void testGetParentObjects() {
        Test.startTest();
        List<Map<String, String>> valid   = TemplateManagerController.getParentObjects('Contact');
        List<Map<String, String>> blank   = TemplateManagerController.getParentObjects('');
        List<Map<String, String>> invalid = TemplateManagerController.getParentObjects('FakeObject__xyz');
        Test.stopTest();

        // Valid object
        System.assert(valid.size() > 0, 'Contact should have parent objects');
        System.assert(valid[0].containsKey('label'),            'Should have label');
        System.assert(valid[0].containsKey('value'),            'Should have value');
        System.assert(valid[0].containsKey('relationshipName'), 'Should have relationshipName');
        System.assert(valid[0].containsKey('lookupField'),      'Should have lookupField');

        // Blank aur invalid
        System.assertEquals(0, blank.size(),   'Blank should return empty');
        System.assertEquals(0, invalid.size(), 'Invalid should return empty');

        // No duplicate lookupFields
        Set<String> seen = new Set<String>();
        for (Map<String, String> p : valid) {
            String lf = p.get('lookupField');
            System.assert(!seen.contains(lf), 'Duplicate lookupField: ' + lf);
            seen.add(lf);
        }

        // The label should include the lookup field
        for (Map<String, String> p : valid) {
            System.assert(p.get('label').contains(p.get('lookupField')),
                'Label should contain lookupField');
        }
    }

    // ═══════════════════════════════════════════
    // 4. saveTemplate
    // ═══════════════════════════════════════════

    @isTest
static void testSaveTemplate_Insert() {
    Test.startTest();
    String id1 = TemplateManagerController.saveTemplate(
        null, 'New Template', 'Contact', 'Hello {Contact.Name}', 'Desc'
    );
    String id2 = TemplateManagerController.saveTemplate(
        null, 'No Desc Template', 'Lead', 'Body text', null
    );
    Test.stopTest();

    Template__c saved = [SELECT Name, Related_Object__c, Template_Body__c,
                                 Description__c, Is_Active__c
                         FROM Template__c WHERE Id = :id1 LIMIT 1];
    System.assertEquals('New Template',         saved.Name);
    System.assertEquals('Contact',              saved.Related_Object__c);
    System.assertEquals('Hello {Contact.Name}', saved.Template_Body__c);
    System.assertEquals('Desc',                 saved.Description__c);
    System.assertEquals(true,                   saved.Is_Active__c);
    System.assertNotEquals(null, id2, 'Should save without description');
}

@isTest
static void testSaveTemplate_StandardUserBlocked() {
    Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    String unique = String.valueOf(System.currentTimeMillis());
    User stdUser = new User(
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
    insert stdUser;

    System.runAs(stdUser) {
        Test.startTest();
        try {
            TemplateManagerController.saveTemplate(
                null, 'Blocked Template', 'Contact', 'Hello', 'Desc'
            );
            System.assert(false, 'Standard user should not be able to save template');
        } catch (AuraHandledException e) {
            System.assert(true, 'Correctly blocked: ' + e.getMessage());
        }
        Test.stopTest();
    }
}

    @isTest
    static void testSaveTemplate_Update() {
        Template__c existing = [SELECT Id, Is_Active__c FROM Template__c
                                WHERE Name = 'Test Template One' LIMIT 1];
        Test.startTest();
        String returnedId = TemplateManagerController.saveTemplate(
            existing.Id, 'Updated Name', 'Contact', 'Updated body', 'Updated desc'
        );
        Test.stopTest();

        System.assertEquals(existing.Id, returnedId, 'Should return same ID');
        Template__c updated = [SELECT Name, Template_Body__c, Description__c, Is_Active__c
                               FROM Template__c WHERE Id = :existing.Id];
        System.assertEquals('Updated Name',  updated.Name);
        System.assertEquals('Updated body',  updated.Template_Body__c);
        System.assertEquals('Updated desc',  updated.Description__c);
        System.assertEquals(true,            updated.Is_Active__c, 'Active status should be preserved');
    }

    @isTest
    static void testSaveTemplate_Validations() {
        Test.startTest();
        try { TemplateManagerController.saveTemplate(null, '',    'Contact', 'Body', 'Desc'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage() != null); }
        try { TemplateManagerController.saveTemplate(null, null,  'Contact', 'Body', 'Desc'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage() != null); }
        try { TemplateManagerController.saveTemplate(null, 'Name', '',      'Body', 'Desc'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage() != null); }
        try { TemplateManagerController.saveTemplate(null, 'Name', 'Contact', '',   'Desc'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage() != null); }
        try { TemplateManagerController.saveTemplate(null, 'Name', 'Contact', null, 'Desc'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage() != null); }
        Test.stopTest();
    }

    // ═══════════════════════════════════════════
    // 5. getAllTemplates
    // ═══════════════════════════════════════════

    @isTest
    static void testGetAllTemplates() {
        Test.startTest();
        List<Template__c> result = TemplateManagerController.getAllTemplates();
        Test.stopTest();

        System.assert(result.size() >= 2, 'Should return at least 2 active templates');

        // Only active ones should be included
        for (Template__c t : result) {
            System.assertEquals(true, t.Is_Active__c, 'Only active templates');
            System.assertNotEquals('Inactive Template', t.Name, 'Inactive should not appear');
        }

        //Fields should be populated
        Template__c t = result[0];
        System.assertNotEquals(null, t.Id);
        System.assertNotEquals(null, t.Name);
        System.assertNotEquals(null, t.Related_Object__c);
        System.assertNotEquals(null, t.Template_Body__c);
        System.assertNotEquals(null, t.CreatedDate);

        // Ordering - DESC
        if (result.size() >= 2) {
            System.assert(result[0].CreatedDate >= result[1].CreatedDate, 'Should be DESC order');
        }
    }

    // ═══════════════════════════════════════════
    // 6. getTemplateById
    // ═══════════════════════════════════════════

    @isTest
    static void testGetTemplateById() {
        Template__c existing = [SELECT Id FROM Template__c WHERE Name = 'Test Template One' LIMIT 1];
        Test.startTest();
        Template__c result = TemplateManagerController.getTemplateById(existing.Id);
        Test.stopTest();

        System.assertEquals(existing.Id,     result.Id);
        System.assertEquals('Test Template One', result.Name);
        System.assertNotEquals(null, result.Related_Object__c);
        System.assertNotEquals(null, result.Template_Body__c);
        System.assertNotEquals(null, result.CreatedDate);

        // Blank Or invalid
        try { TemplateManagerController.getTemplateById(''); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage() != null); }
        try { TemplateManagerController.getTemplateById('001000000000000AAA'); System.assert(false); }
        catch (AuraHandledException e) { System.assert(e.getMessage() != null); }
    }

    // ═══════════════════════════════════════════
    // 7. deleteTemplate
    // ═══════════════════════════════════════════

@isTest
static void testDeleteTemplate() {
    Template__c active   = [SELECT Id FROM Template__c WHERE Name = 'Test Template Two' LIMIT 1];
    Template__c inactive = [SELECT Id FROM Template__c WHERE Name = 'Inactive Template' LIMIT 1];

    Test.startTest();
    TemplateManagerController.deleteTemplate(active.Id);
    TemplateManagerController.deleteTemplate(inactive.Id);
    Test.stopTest();

    System.assertEquals(0, [SELECT Id FROM Template__c WHERE Id = :active.Id].size(),
        'Active template should be deleted');
    System.assertEquals(0, [SELECT Id FROM Template__c WHERE Id = :inactive.Id].size(),
        'Inactive template should be deleted');

    // Blank Or invalid
    try { TemplateManagerController.deleteTemplate(''); System.assert(false); }
    catch (AuraHandledException e) { System.assert(e.getMessage() != null); }
    try { TemplateManagerController.deleteTemplate('001000000000000AAA'); System.assert(false); }
    catch (AuraHandledException e) { System.assert(e.getMessage() != null); }
}

@isTest
static void testDeleteTemplate_StandardUserBlocked() {
    Template__c t = [SELECT Id FROM Template__c WHERE Name = 'Test Template One' LIMIT 1];

    Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    String unique = String.valueOf(System.currentTimeMillis());
    User stdUser = new User(
        FirstName         = 'Del',
        LastName          = 'User',
        Email             = 'deluser' + unique + '@test.com',
        Username          = 'deluser' + unique + '@test.salesforce.com',
        Alias             = 'delu',
        TimeZoneSidKey    = 'America/Los_Angeles',
        LocaleSidKey      = 'en_US',
        EmailEncodingKey  = 'UTF-8',
        LanguageLocaleKey = 'en_US',
        ProfileId         = p.Id
    );
    insert stdUser;

    System.runAs(stdUser) {
        Test.startTest();
        try {
            TemplateManagerController.deleteTemplate(t.Id);
            System.assert(false, 'Standard user should not delete template');
        } catch (AuraHandledException e) {
            System.assert(true, 'Correctly blocked');
        }
        Test.stopTest();
    }
}

}