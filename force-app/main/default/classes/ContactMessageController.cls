public with sharing class ContactMessageController {

    private static final String  INCOMING_PERMISSION = 'Incoming_Message';
    private static final String  OUTGOING_PERMISSION = 'Outgoing_Message';
    private static final String  RETRY_PERMISSION    = 'Retry_Message';
    private static final String  SEND_PERMISSION     = 'Twilio_Messaging_User';
    private static final String  VIEW_PERMISSION     = 'Twilio_Viewer';
    private static final String  MANAGER_PERMISSION  = 'Manage';

    // ─────────────────────────────────────────
    // PERMISSION HELPER — with USER_MODE
    // ─────────────────────────────────────────

    private static Set<String> getUserPermissionNames() {
        Id userId = UserInfo.getUserId();
        Set<String> permNames = new Set<String>();

        // Direct permission sets
        for (PermissionSetAssignment psa : [
            SELECT PermissionSet.Name
            FROM PermissionSetAssignment
            WHERE AssigneeId = :userId AND PermissionSet.Name != null
            WITH USER_MODE
        ]) {
            permNames.add(psa.PermissionSet.Name);
        }

        // Permission sets inside groups
        List<Id> groupIds = new List<Id>();
        for (PermissionSetAssignment psa : [
            SELECT PermissionSetGroupId
            FROM PermissionSetAssignment
            WHERE AssigneeId = :userId AND PermissionSetGroupId != null
            WITH USER_MODE
        ]) {
            groupIds.add(psa.PermissionSetGroupId);
        }

        if (!groupIds.isEmpty()) {
            for (PermissionSetGroupComponent psgc : [
                SELECT PermissionSet.Name
                FROM PermissionSetGroupComponent
                WHERE PermissionSetGroupId IN :groupIds AND PermissionSet.Name != null
                WITH USER_MODE
            ]) {
                permNames.add(psgc.PermissionSet.Name);
            }
        }

        return permNames;
    }

    private static Boolean isSystemAdmin() {
        try {
            String profileName = [
                SELECT Profile.Name FROM User
                WHERE Id = :UserInfo.getUserId()
                WITH USER_MODE LIMIT 1
            ].Profile.Name;
            return profileName == 'System Administrator';
        } catch (Exception e) {
            return false;
        }
    }

    // ─────────────────────────────────────────
    // PHONES & UNREAD COUNTS
    // ─────────────────────────────────────────

    @AuraEnabled(cacheable=false)
    public static Map<String, Object> getContactPhonesWithUnread(Id recordId) {
        try {
            return new Map<String, Object>{
                'phones'            => DynamicPhoneController.getPhoneNumbers(recordId),
                'unreadCounts'      => getUnreadCountsByPhone(recordId),
                'channelWiseUnread' => new Map<String, Map<String, Integer>>()
            };
        } catch (Exception e) {
            return new Map<String, Object>{
                'phones'            => new Map<String, String>(),
                'unreadCounts'      => new Map<String, Integer>(),
                'channelWiseUnread' => new Map<String, Map<String, Integer>>()
            };
        }
    }

    // ─────────────────────────────────────────
    // MESSAGES (USER_MODE enforced)
    // ─────────────────────────────────────────

    @AuraEnabled(cacheable=false)
    public static List<MessageWrapper> getChatMessages(Id recordId) {
        try {
            String recIdStr   = String.valueOf(recordId);
            String objectType = recordId.getSObjectType().getDescribe().getName();
            Id currentUser    = UserInfo.getUserId();

            return convertToWrappers([
                SELECT Id, Message_Text__c, Direction__c, Channel__c, Phone__c, CreatedDate,
                       Reaction__c, External_Message_Id__c, Twilio_SID__c, Message_Status__c,
                       Delivered_At__c, Read_At__c, Failed_Reason__c, Is_Read__c, Status__c,
                       Related_Record_Id__c, Related_Object_Type__c
                FROM   Message__c
                WHERE  Related_Record_Id__c   = :recIdStr
                  AND  Related_Object_Type__c = :objectType
                  AND  (
                      (Direction__c = 'Sent'     AND CreatedById = :currentUser) OR
                      (Direction__c = 'Received' AND OwnerId     = :currentUser)
                  )
                WITH USER_MODE
                ORDER BY CreatedDate ASC
            ]);
        } catch (Exception e) {
            throw new AuraHandledException('Error loading messages: ' + e.getMessage());
        }
    }

    // ─────────────────────────────────────────
    // SEND MESSAGE (WITH SECURITY CHECKS)
    // ─────────────────────────────────────────

    @AuraEnabled
    public static String sendMessage(Id recordId, String phone, String message, String type) {
        try {
            if (!canSendMessage()) {
                throw new AuraHandledException('Access Denied: You do not have permission to send messages');
            }

            if (recordId == null || String.isBlank(phone) ||
                String.isBlank(message) || String.isBlank(type)) {
                throw new AuraHandledException('All fields are required');
            }

            // ✅ International phone clean & validate
            String cleanPhone = cleanAndValidatePhone(phone);
            String objectType = recordId.getSObjectType().getDescribe().getName();

            Message__c msg = new Message__c(
                Phone__c               = cleanPhone,
                Message_Text__c        = message,
                Channel__c             = type,
                Direction__c           = 'Sent',
                Status__c              = 'Pending',
                Message_Status__c      = 'queued',
                Is_Read__c             = true,
                Related_Record_Id__c   = String.valueOf(recordId),
                Related_Object_Type__c = objectType
            );

            Database.insert(msg, AccessLevel.USER_MODE);

            if (type == 'WhatsApp') {
                TwilioService.sendWhatsApp(cleanPhone, message, msg.Id);
            } else if (type == 'SMS') {
                TwilioService.sendSMS(cleanPhone, message, msg.Id);
            }

            return msg.Id;

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Failed to send: ' + e.getMessage());
        }
    }

    @AuraEnabled
    public static String getMessageStatus(Id msgId) {
        try {
            Message__c msg = [
                SELECT Status__c, Failed_Reason__c
                FROM Message__c
                WHERE Id = :msgId
                LIMIT 1
            ];
            String response = msg.Status__c;
            if (String.isNotBlank(msg.Failed_Reason__c)) {
                response += '::' + msg.Failed_Reason__c;
            }
            return response;
        } catch (Exception e) {
            return 'Error';
        }
    }

    // ─────────────────────────────────────────
    // ACCESS PERMISSIONS
    // ─────────────────────────────────────────

    @AuraEnabled(cacheable=false)
    public static Map<String, Boolean> getAccessPermissions() {
        try {
            if (isSystemAdmin()) {
                return new Map<String, Boolean>{
                    'canSend' => true,
                    'canView' => true
                };
            }

            Set<String> perms    = getUserPermissionNames();
            Boolean     isManager = perms.contains(MANAGER_PERMISSION);

            Boolean canSend = isManager || perms.contains(SEND_PERMISSION);
            Boolean canView = isManager
                           || perms.contains(VIEW_PERMISSION)
                           || perms.contains(SEND_PERMISSION)
                           || perms.contains(INCOMING_PERMISSION)
                           || perms.contains(OUTGOING_PERMISSION)
                           || perms.contains(RETRY_PERMISSION);

            return new Map<String, Boolean>{
                'canSend' => canSend,
                'canView' => canView
            };
        } catch (Exception e) {
            return new Map<String, Boolean>{
                'canSend' => false,
                'canView' => false
            };
        }
    }

    private static Boolean canSendMessage() {
        if (isSystemAdmin()) return true;
        Set<String> perms = getUserPermissionNames();
        return perms.contains(SEND_PERMISSION) || perms.contains(MANAGER_PERMISSION);
    }

    // ─────────────────────────────────────────
    // DELETE PERMISSIONS
    // ─────────────────────────────────────────

    @AuraEnabled(cacheable=false)
    public static Map<String, Boolean> getDeletePermissions() {
        try {
            if (isSystemAdmin()) {
                return new Map<String, Boolean>{
                    'canDeleteReceived' => true,
                    'canDeleteSent'     => true
                };
            }

            Set<String> perms     = getUserPermissionNames();
            Boolean     isManager = perms.contains(MANAGER_PERMISSION);

            return new Map<String, Boolean>{
                'canDeleteReceived' => isManager || perms.contains(INCOMING_PERMISSION),
                'canDeleteSent'     => isManager || perms.contains(OUTGOING_PERMISSION)
            };
        } catch (Exception e) {
            return new Map<String, Boolean>{
                'canDeleteReceived' => false,
                'canDeleteSent'     => false
            };
        }
    }

    @AuraEnabled
    public static void deleteMessage(Id messageId) {
        try {
            if (messageId == null) {
                throw new AuraHandledException('Message ID required');
            }

            List<Message__c> msgs = [
                SELECT Id, Direction__c
                FROM Message__c
                WHERE Id = :messageId
                WITH USER_MODE LIMIT 1
            ];

            if (msgs.isEmpty()) {
                throw new AuraHandledException('Message not found');
            }

            String direction = msgs[0].Direction__c;
            Map<String, Boolean> perms = getDeletePermissions();

            if (direction == 'Received' && !perms.get('canDeleteReceived')) {
                throw new AuraHandledException('No permission to delete received messages');
            }
            if (direction == 'Sent' && !perms.get('canDeleteSent')) {
                throw new AuraHandledException('No permission to delete sent messages');
            }

            Database.delete(msgs[0], AccessLevel.USER_MODE);

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Failed to delete: ' + e.getMessage());
        }
    }

    // ─────────────────────────────────────────
    // READ STATUS
    // ─────────────────────────────────────────

    @AuraEnabled
    public static void markMessagesAsRead(List<String> messageIds) {
        if (messageIds == null || messageIds.isEmpty()) return;
        try {
            List<Message__c> msgs = [
                SELECT Id
                FROM Message__c
                WHERE Id IN :messageIds
                  AND Direction__c = 'Received'
                  AND Is_Read__c = false
                WITH USER_MODE
            ];

            if (msgs.isEmpty()) return;

            DateTime now = DateTime.now();
            for (Message__c m : msgs) {
                m.Is_Read__c = true;
                m.Read_At__c = now;
            }

            Database.update(msgs, AccessLevel.USER_MODE);
        } catch (Exception e) {
            // Silently fail — read status is non-critical
        }
    }

    @AuraEnabled
    public static Map<String, Integer> getUnreadCountsByPhone(Id recordId) {
        try {
            String recIdStr   = String.valueOf(recordId);
            String objectType = recordId.getSObjectType().getDescribe().getName();
            Id currentUser    = UserInfo.getUserId();

            Map<String, Integer> counts = new Map<String, Integer>();
            for (AggregateResult ar : [
                SELECT Phone__c, COUNT(Id) unread
                FROM   Message__c
                WHERE  Related_Record_Id__c   = :recIdStr
                  AND  Related_Object_Type__c = :objectType
                  AND  Direction__c           = 'Received'
                  AND  Is_Read__c             = false
                  AND  OwnerId                = :currentUser
                WITH USER_MODE
                GROUP BY Phone__c
            ]) {
                String phone = (String) ar.get('Phone__c');
                if (phone != null) counts.put(phone, (Integer) ar.get('unread'));
            }
            return counts;
        } catch (Exception e) {
            return new Map<String, Integer>();
        }
    }

    // ─────────────────────────────────────────
    // TEMPLATES
    // ─────────────────────────────────────────

    @AuraEnabled(cacheable=false)
    public static List<TemplateWrapper> getTemplatesForObject(Id recordId) {
        try {
            String objectType = recordId.getSObjectType().getDescribe().getName();

            if (isObjectBlocked(objectType)) {
                return new List<TemplateWrapper>();
            }

            List<TemplateWrapper> wrappers = new List<TemplateWrapper>();
            for (Template__c t : [
                SELECT Id, Name, Template_Body__c, Description__c
                FROM   Template__c
                WHERE  Related_Object__c = :objectType
                  AND  Is_Active__c = true
                WITH USER_MODE
                ORDER BY Name ASC
            ]) {
                TemplateWrapper w = new TemplateWrapper();
                w.templateId   = t.Id;
                w.templateName = t.Name;
                w.templateBody = t.Template_Body__c;
                w.description  = t.Description__c;
                wrappers.add(w);
            }
            return wrappers;
        } catch (Exception e) {
            return new List<TemplateWrapper>();
        }
    }

    private static Boolean isObjectBlocked(String objectApiName) {
        try {
            Set<String> blockedSet = new Set<String>();
            for (Template_Excluded_Object__mdt rec : [
                SELECT Object_API_Name__c
                FROM   Template_Excluded_Object__mdt
                WITH USER_MODE
            ]) {
                if (String.isNotBlank(rec.Object_API_Name__c)) {
                    blockedSet.add(rec.Object_API_Name__c.toLowerCase());
                }
            }
            return blockedSet.contains(objectApiName.toLowerCase());
        } catch (Exception e) {
            return false;
        }
    }

    // ─────────────────────────────────────────
    // MERGE FIELDS
    // ─────────────────────────────────────────

    @AuraEnabled(cacheable=false)
    public static String replaceMergeFields(Id recordId, String templateBody) {
        if (String.isBlank(templateBody)) return templateBody;
        try {
            String baseObjType = recordId.getSObjectType().getDescribe().getName();
            String result      = templateBody;

            Matcher m = Pattern.compile('\\{([^}]+)\\}').matcher(templateBody);
            Set<String> tokens = new Set<String>();
            while (m.find()) tokens.add(m.group(1).trim());

            for (String token : tokens) {
                String value = resolveToken(token, baseObjType, recordId);
                result = result.replace('{' + token + '}', value == null ? '' : value);
            }
            return result;
        } catch (Exception e) {
            return templateBody;
        }
    }

    private static String resolveToken(String token, String baseObjType, Id baseRecordId) {
        try {
            if (Limits.getQueries() >= Limits.getLimitQueries() - 5) return '';

            List<String> parts = token.split('\\.');
            if (parts.size() == 1) return getFieldValue(baseObjType, baseRecordId, parts[0]);
            if (!parts[0].equalsIgnoreCase(baseObjType)) return '';
            if (parts.size() == 2) return getFieldValue(baseObjType, baseRecordId, parts[1]);

            String currentObjType = baseObjType;
            Id     currentRecId   = baseRecordId;

            for (Integer i = 1; i < parts.size() - 1; i++) {
                String lookupField = findLookupFieldByRelationship(currentObjType, parts[i]);
                if (lookupField == null) return '';

                List<SObject> rows = Database.query(
                    'SELECT ' + lookupField + ' FROM ' + currentObjType +
                    ' WHERE Id = :currentRecId WITH USER_MODE LIMIT 1'
                );
                if (rows.isEmpty()) return '';

                Id parentId = (Id) rows[0].get(lookupField);
                if (parentId == null) return '';

                currentObjType = parentId.getSObjectType().getDescribe().getName();
                currentRecId   = parentId;
            }
            return getFieldValue(currentObjType, currentRecId, parts[parts.size() - 1]);
        } catch (Exception e) {
            return '';
        }
    }

    private static String findLookupFieldByRelationship(String objectApiName, String segment) {
        try {
            Schema.SObjectType objType = Schema.getGlobalDescribe().get(objectApiName);
            if (objType == null) return null;

            Map<String, Schema.SObjectField> fieldsMap = objType.getDescribe().fields.getMap();
            String segLower = segment.toLowerCase();

            for (Schema.SObjectField f : fieldsMap.values()) {
                Schema.DescribeFieldResult fd = f.getDescribe();
                if (fd.getType() != Schema.DisplayType.REFERENCE || !fd.isAccessible()) continue;
                String relName = fd.getRelationshipName();
                if (String.isNotBlank(relName) && relName.toLowerCase() == segLower) return fd.getName();
            }

            for (Schema.SObjectField f : fieldsMap.values()) {
                Schema.DescribeFieldResult fd = f.getDescribe();
                if (fd.getType() != Schema.DisplayType.REFERENCE || !fd.isAccessible()) continue;
                String apiName = fd.getName().toLowerCase();
                if (apiName.endsWith('id')) {
                    if (apiName.substring(0, apiName.length() - 2) == segLower) return fd.getName();
                } else if (apiName.endsWith('__c')) {
                    String asRel = apiName.substring(0, apiName.length() - 3) + '__r';
                    if (asRel == segLower) return fd.getName();
                }
            }
            return null;
        } catch (Exception e) {
            return null;
        }
    }

    private static String getFieldValue(String objectApiName, Id recId, String fieldName) {
        try {
            if (isAddressField(fieldName)) return getFormattedAddress(recId, fieldName);

            Schema.SObjectType objType = Schema.getGlobalDescribe().get(objectApiName);
            if (objType == null) return '';

            Map<String, Schema.SObjectField> fieldsMap = objType.getDescribe().fields.getMap();
            String safeField = String.escapeSingleQuotes(fieldName);

            if (!fieldsMap.containsKey(safeField.toLowerCase())) return '';

            Schema.DescribeFieldResult fd = fieldsMap.get(safeField.toLowerCase()).getDescribe();
            if (!fd.isAccessible()) return '';

            List<SObject> rows = Database.query(
                'SELECT ' + safeField + ' FROM ' + objectApiName +
                ' WHERE Id = :recId WITH USER_MODE LIMIT 1'
            );
            if (rows.isEmpty()) return '';
            Object val = rows[0].get(safeField);
            return val == null ? '' : String.valueOf(val);
        } catch (Exception e) {
            return '';
        }
    }

    private static final Set<String> ADDRESS_FIELDS = new Set<String>{
        'MailingAddress', 'OtherAddress', 'BillingAddress', 'ShippingAddress',
        'Address', 'PersonMailingAddress', 'PersonOtherAddress'
    };

    private static Boolean isAddressField(String f) {
        return ADDRESS_FIELDS.contains(f);
    }

    private static String getFormattedAddress(Id recordId, String addressFieldName) {
        try {
            String objectType = recordId.getSObjectType().getDescribe().getName();
            String prefix     = addressFieldName.replace('Address', '');
            String q = 'SELECT ' + prefix + 'Street, ' + prefix + 'City, ' +
                       prefix + 'State, ' + prefix + 'PostalCode, ' + prefix + 'Country' +
                       ' FROM ' + objectType + ' WHERE Id = :recordId WITH USER_MODE LIMIT 1';

            SObject rec = Database.query(q);
            List<String> lines = new List<String>();
            String street = (String) rec.get(prefix + 'Street');
            if (String.isNotBlank(street)) lines.add(street);

            List<String> csz = new List<String>();
            for (String f : new List<String>{
                prefix + 'City', prefix + 'State', prefix + 'PostalCode'
            }) {
                String v = (String) rec.get(f);
                if (String.isNotBlank(v)) csz.add(v);
            }
            if (!csz.isEmpty()) lines.add(String.join(csz, ', '));

            String country = (String) rec.get(prefix + 'Country');
            if (String.isNotBlank(country)) lines.add(country);
            return String.join(lines, '\n');
        } catch (Exception e) {
            return '';
        }
    }

    // ─────────────────────────────────────────
    // RETRY PERMISSION CHECK
    // ─────────────────────────────────────────

    @AuraEnabled(cacheable=false)
    public static Boolean canRetryMessage() {
        try {
            if (isSystemAdmin()) return true;
            Set<String> perms = getUserPermissionNames();
            return perms.contains(RETRY_PERMISSION) || perms.contains(MANAGER_PERMISSION);
        } catch (Exception e) {
            return false;
        }
    }

    // ─────────────────────────────────────────
    // RETRY MESSAGE
    // ─────────────────────────────────────────

    @AuraEnabled
    public static void retryMessage(Id messageId) {
        try {
            if (messageId == null) {
                throw new AuraHandledException('Message ID is required');
            }

            if (!canRetryMessage()) {
                throw new AuraHandledException('You do not have permission to retry messages');
            }

            List<Message__c> msgs = [
                SELECT Id, Message_Text__c, Phone__c, Channel__c,
                       Message_Status__c, Status__c
                FROM   Message__c
                WHERE  Id = :messageId
                  AND  Message_Status__c = 'failed'
                WITH USER_MODE
                LIMIT 1
            ];

            if (msgs.isEmpty()) {
                throw new AuraHandledException('Failed message not found');
            }

            Message__c msg = msgs[0];

            Database.update(new Message__c(
                Id                     = messageId,
                Message_Status__c      = 'queued',
                Status__c              = 'Sent',
                Failed_Reason__c       = null,
                Twilio_SID__c          = null,
                External_Message_Id__c = null
            ), AccessLevel.USER_MODE);

            if (msg.Channel__c == 'WhatsApp') {
                TwilioService.sendWhatsApp(msg.Phone__c, msg.Message_Text__c, messageId);
            } else if (msg.Channel__c == 'SMS') {
                TwilioService.sendSMS(msg.Phone__c, msg.Message_Text__c, messageId);
            }

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Retry failed: ' + e.getMessage());
        }
    }

    // ─────────────────────────────────────────
    // ✅ PHONE VALIDATION — INTERNATIONAL SUPPORT
    // Removed India-specific hardcoding.
    // Accepts any valid international number (7–15 digits).
    // Strips spaces, dashes, brackets only.
    // Preserves country code (e.g. +1, +44, +971, +91).
    // ─────────────────────────────────────────

    private static String cleanAndValidatePhone(String phone) {
        if (String.isBlank(phone)) {
            throw new AuraHandledException('Phone number is required');
        }

        // Keep digits and leading + for international format
        String clean = phone.replaceAll('[\\s\\-\\(\\)]', ''); // Remove spaces, dashes, brackets
        clean = clean.replaceAll('[^0-9+]', '');               // Remove everything except digits and +

        // + is only valid at the very start
        if (clean.contains('+') && !clean.startsWith('+')) {
            clean = clean.replaceAll('\\+', '');
        }

        // Strip leading + for length check only
        String digitsOnly = clean.startsWith('+') ? clean.substring(1) : clean;

        if (digitsOnly.length() < 7) {
            throw new AuraHandledException(
                'Invalid phone number: too short. Got ' + digitsOnly.length() + ' digits, minimum is 7.'
            );
        }

        if (digitsOnly.length() > 15) {
            throw new AuraHandledException(
                'Invalid phone number: too long. Got ' + digitsOnly.length() + ' digits, maximum is 15.'
            );
        }

        return clean; // Return with + if present (e.g. +14155552671)
    }

    // ─────────────────────────────────────────
    // HELPERS
    // ─────────────────────────────────────────

    private static List<MessageWrapper> convertToWrappers(List<Message__c> messages) {
        List<MessageWrapper> result = new List<MessageWrapper>();
        for (Message__c msg : messages) {
            MessageWrapper w    = new MessageWrapper();
            w.msgId             = msg.Id;
            w.messageText       = msg.Message_Text__c;
            w.direction         = String.isNotBlank(msg.Direction__c) ? msg.Direction__c : 'Received';
            w.channel           = msg.Channel__c;
            w.phone             = msg.Phone__c;
            w.formattedTime     = msg.CreatedDate;
            w.reaction          = msg.Reaction__c;
            w.externalMessageId = msg.External_Message_Id__c;
            w.twilioSid         = msg.Twilio_SID__c;
            w.messageStatus     = msg.Message_Status__c;
            w.deliveredAt       = msg.Delivered_At__c;
            w.readAt            = msg.Read_At__c;
            w.failedReason      = msg.Failed_Reason__c;
            w.isRead            = msg.Is_Read__c != null ? msg.Is_Read__c : false;
            w.status            = msg.Status__c;
            w.relatedObjectType = msg.Related_Object_Type__c;
            result.add(w);
        }
        return result;
    }

    // ─────────────────────────────────────────
    // WRAPPER CLASSES
    // ─────────────────────────────────────────

    public class MessageWrapper {
        @AuraEnabled public String   msgId;
        @AuraEnabled public String   messageText;
        @AuraEnabled public String   direction;
        @AuraEnabled public String   channel;
        @AuraEnabled public String   phone;
        @AuraEnabled public DateTime formattedTime;
        @AuraEnabled public String   reaction;
        @AuraEnabled public String   externalMessageId;
        @AuraEnabled public String   twilioSid;
        @AuraEnabled public String   messageStatus;
        @AuraEnabled public DateTime deliveredAt;
        @AuraEnabled public DateTime readAt;
        @AuraEnabled public String   failedReason;
        @AuraEnabled public Boolean  isRead;
        @AuraEnabled public String   status;
        @AuraEnabled public String   relatedObjectType;
    }

    public class TemplateWrapper {
        @AuraEnabled public String templateId;
        @AuraEnabled public String templateName;
        @AuraEnabled public String templateBody;
        @AuraEnabled public String description;
    }
}