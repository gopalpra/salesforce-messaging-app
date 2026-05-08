public with sharing class DynamicPhoneController {

    @AuraEnabled
    public static Map<String, String> getPhoneNumbers(Id recordId) {
        try {
            if (recordId == null) {
                throw new AuraHandledException('Record ID is required');
            }

            String objectName = recordId.getSObjectType().getDescribe().getName();

            Map<String, Schema.SObjectField> fieldMap =
                Schema.getGlobalDescribe()
                    .get(objectName)
                    .getDescribe()
                    .fields
                    .getMap();

            List<String> phoneFields = new List<String>();

            for (String fieldName : fieldMap.keySet()) {
                Schema.DescribeFieldResult d = fieldMap.get(fieldName).getDescribe();
                // FLS check add kiya
                if (d.getType() == Schema.DisplayType.PHONE && d.isAccessible()) {
                    phoneFields.add(d.getName());
                }
            }

            if (phoneFields.isEmpty()) {
                return new Map<String, String>();
            }

            String soql =
                'SELECT ' + String.join(phoneFields, ',') +
                ' FROM ' + objectName +
                ' WHERE Id = :recordId' +
                ' LIMIT 1';

            // Bind variable + USER_MODE
            List<SObject> records = Database.queryWithBinds(
                soql,
                new Map<String, Object>{ 'recordId' => recordId },
                AccessLevel.USER_MODE
            );

            if (records.isEmpty()) {
                return new Map<String, String>();
            }

            Map<String, String> phoneMap = new Map<String, String>();
            for (String fieldName : phoneFields) {
                Object value = records[0].get(fieldName);
                if (value != null && String.isNotBlank(String.valueOf(value))) {
                    String label = fieldMap.get(fieldName).getDescribe().getLabel();
                    phoneMap.put(label, String.valueOf(value));
                }
            }

            return phoneMap;

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Error loading phones: ' + e.getMessage());
        }
    }
}