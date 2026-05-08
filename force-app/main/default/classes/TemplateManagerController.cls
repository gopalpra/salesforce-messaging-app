/**
 * @description Controller class for Template Manager LWC
 * @author Gopal Prajapat
 * @date 2026
 */
public with sharing class TemplateManagerController {

    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getAllObjects() {
        List<Map<String, String>> objectList = new List<Map<String, String>>();
        try {
            
            Set<String> excludedObjects = new Set<String>();
            for (Template_Excluded_Object__mdt exc : [
                SELECT Object_API_Name__c
                FROM Template_Excluded_Object__mdt
                WHERE Object_API_Name__c != null
            ]) {
                excludedObjects.add(exc.Object_API_Name__c.toLowerCase());
            }

            List<EntityDefinition> entityList = [
                SELECT QualifiedApiName, Label, KeyPrefix
                FROM EntityDefinition
                WHERE IsCustomizable = true
                AND IsCustomSetting = false
                AND KeyPrefix != null
                AND IsEverCreatable = true
                AND IsEverUpdatable = true
                AND IsDeprecatedAndHidden = false
                ORDER BY Label
            ];

            Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();

            for (EntityDefinition ed : entityList) {
                String objName = ed.QualifiedApiName;

                // Skip the objects that are excluded in Custom Metadata
                if (excludedObjects.contains(objName.toLowerCase())) continue;

                Schema.SObjectType objType = globalDescribe.get(objName.toLowerCase());
                if (objType == null) continue;

                Schema.DescribeSObjectResult objDescribe = objType.getDescribe();
                if (!objDescribe.isCreateable() || !objDescribe.isQueryable()) continue;

                Map<String, String> objMap = new Map<String, String>();
                objMap.put('label', ed.Label + ' (' + objName + ')');
                objMap.put('value', objName);
                objectList.add(objMap);
            }
        } catch (Exception e) {
            throw new AuraHandledException('Error fetching objects: ' + e.getMessage());
        }
        return objectList;
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getObjectFields(String objectApiName) {
        List<Map<String, String>> fieldList = new List<Map<String, String>>();
        try {
            if (String.isBlank(objectApiName)) return fieldList;
            Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApiName);
            if (objectType == null) throw new AuraHandledException('Object not found: ' + objectApiName);
            Map<String, Schema.SObjectField> fieldsMap = objectType.getDescribe().fields.getMap();
            List<String> fieldNames = new List<String>();
            for (String fieldName : fieldsMap.keySet()) {
                Schema.DescribeFieldResult fieldDescribe = fieldsMap.get(fieldName).getDescribe();
                if (fieldDescribe.isAccessible()) fieldNames.add(fieldDescribe.getName());
            }
            fieldNames.sort();
            for (String fieldName : fieldNames) {
                Schema.SObjectField field = fieldsMap.get(fieldName.toLowerCase());
                if (field != null) {
                    Schema.DescribeFieldResult fieldDescribe = field.getDescribe();
                    Map<String, String> fieldMap = new Map<String, String>();
                    fieldMap.put('label', fieldDescribe.getLabel() + ' (' + fieldDescribe.getName() + ')');
                    fieldMap.put('value', fieldDescribe.getName());
                    fieldMap.put('type', String.valueOf(fieldDescribe.getType()));
                    fieldList.add(fieldMap);
                }
            }
        } catch (Exception e) {
            throw new AuraHandledException('Error fetching fields: ' + e.getMessage());
        }
        return fieldList;
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getParentObjects(String objectApiName) {
        List<Map<String, String>> parentList = new List<Map<String, String>>();
        try {
            if (String.isBlank(objectApiName)) return parentList;
            Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectApiName);
            if (objectType == null) return parentList;
            Map<String, Schema.SObjectField> fieldsMap = objectType.getDescribe().fields.getMap();
            Set<String> addedLookupFields = new Set<String>();
            for (String fieldName : fieldsMap.keySet()) {
                Schema.DescribeFieldResult fieldDescribe = fieldsMap.get(fieldName).getDescribe();
                if (fieldDescribe.getType() != Schema.DisplayType.REFERENCE) continue;
                if (!fieldDescribe.isAccessible()) continue;
                String relationshipName = fieldDescribe.getRelationshipName();
                if (String.isBlank(relationshipName)) continue;
                String lookupFieldName = fieldDescribe.getName();
                if (addedLookupFields.contains(lookupFieldName)) continue;
                addedLookupFields.add(lookupFieldName);
                List<Schema.SObjectType> referenceTo = fieldDescribe.getReferenceTo();
                for (Schema.SObjectType parentType : referenceTo) {
                    Schema.DescribeSObjectResult parentDescribe = parentType.getDescribe();
                    if (!parentDescribe.isQueryable() || !parentDescribe.isAccessible()) continue;
                    String parentName = parentDescribe.getName();
                    Map<String, String> parentMap = new Map<String, String>();
                    parentMap.put('label', parentDescribe.getLabel() + ' (' + lookupFieldName + ')');
                    parentMap.put('value', parentName);
                    parentMap.put('relationshipName', relationshipName);
                    parentMap.put('lookupField', lookupFieldName);
                    parentList.add(parentMap);
                }
            }
        } catch (Exception e) {
            throw new AuraHandledException('Error fetching parent objects: ' + e.getMessage());
        }
        return parentList;
    }

    @AuraEnabled
    public static String saveTemplate(
        String templateId, String templateName, String relatedObject,
        String templateBody, String templateDescription
    ) {
        try {
            if (String.isBlank(templateName)) throw new AuraHandledException('Template name is required');
            if (String.isBlank(relatedObject)) throw new AuraHandledException('Related object is required');
            if (String.isBlank(templateBody)) throw new AuraHandledException('Template body is required');
            Template__c template;
            if (String.isNotBlank(templateId)) {
                template = new Template__c(Id = templateId);
            } else {
                template = new Template__c();
                template.Is_Active__c = true;
            }
            template.Name = templateName;
            template.Related_Object__c = relatedObject;
            template.Template_Body__c = templateBody;
            template.Description__c = templateDescription;
           if (String.isBlank(templateId)) {
    Database.insert(template, AccessLevel.USER_MODE);
} else {
    Database.update(template, AccessLevel.USER_MODE);
}
            return template.Id;
        } catch (DmlException e) {
            throw new AuraHandledException('Error saving template: ' + e.getDmlMessage(0));
        } catch (Exception e) {
            throw new AuraHandledException('Error saving template: ' + e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<Template__c> getAllTemplates() {
        try {
            return [
                SELECT Id, Name, Related_Object__c, Template_Body__c,
                       Description__c, Is_Active__c, CreatedDate, LastModifiedDate
                FROM Template__c
WHERE Is_Active__c = true
WITH USER_MODE
ORDER BY CreatedDate DESC LIMIT 500
            ];
        } catch (Exception e) {
            throw new AuraHandledException('Error fetching templates: ' + e.getMessage());
        }
    }

    @AuraEnabled
    public static Template__c getTemplateById(String templateId) {
        try {
            if (String.isBlank(templateId)) throw new AuraHandledException('Template ID is required');
            List<Template__c> templates = [
                SELECT Id, Name, Related_Object__c, Template_Body__c,
                       Description__c, Is_Active__c, CreatedDate, LastModifiedDate
                FROM Template__c WHERE Id = :templateId WITH USER_MODE LIMIT 1
            ];
            if (templates.isEmpty()) throw new AuraHandledException('Template not found');
            return templates[0];
        } catch (Exception e) {
            throw new AuraHandledException('Error fetching template: ' + e.getMessage());
        }
    }

    @AuraEnabled
    public static void deleteTemplate(String templateId) {
        try {
            if (String.isBlank(templateId)) throw new AuraHandledException('Template ID is required');
            Template__c template = [SELECT Id FROM Template__c WHERE Id = :templateId LIMIT 1];
           Database.delete(template, AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw new AuraHandledException('Error deleting template: ' + e.getMessage());
        }
    }
}