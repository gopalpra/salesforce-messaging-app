@RestResource(urlMapping='/twilio/webhook')
global without sharing class TwilioWebhookHandler {

    private static final Integer VALID_PHONE_LENGTH = 10;
    private static final String DIRECTION_RECEIVED = 'Received';
    private static final String STATUS_RECEIVED = 'Received';
    private static final String EVENT_REACTION_ADDED = 'onReactionAdded';
    private static final String EVENT_REACTION_REMOVED = 'onReactionRemoved';

    private class RecordMatch {
        public Id recordId;
        public String objectType;
        public String recordName;

        public RecordMatch(Id recId, String objType, String name) {
            this.recordId = recId;
            this.objectType = objType;
            this.recordName = name;
        }
    }

    @HttpPost
    global static void receiveMessage() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;

        try {
            String fromNumber    = req.params.get('From');
            String body          = fixUtf8(req.params.get('Body'));
            String messageSid    = req.params.get('MessageSid');
            String messageStatus = req.params.get('MessageStatus');
            String eventType     = req.params.get('EventType');

            if (String.isNotBlank(messageStatus)
                && String.isNotBlank(messageSid)
                && messageStatus != 'received'
                && String.isBlank(body)) {
                handleStatusUpdate(messageSid, messageStatus);
                res.statusCode = 200;
                res.responseBody = Blob.valueOf('{"status":"ok"}');
                return;
            }

            if (!isWhatsApp(fromNumber)) {
                res.statusCode = 200;
                res.responseBody = Blob.valueOf('{"status":"ignored","reason":"SMS incoming not supported"}');
                return;
            }

            if (String.isNotBlank(body)) {

                if (isReactionEvent(eventType)) {
                    String originalMsgSid = req.params.get('OriginalMessageSid');
                    String emoji = fixUtf8(req.params.get('ReactionEmoji'));
                    handleReaction(originalMsgSid, emoji, eventType);
                    res.statusCode = 200;
                    res.responseBody = Blob.valueOf('{"status":"ok"}');
                    return;
                }

                String cleanPhone = normalizePhoneNumber(fromNumber);
                if (String.isBlank(cleanPhone)) {
                    res.statusCode = 400;
                    res.responseBody = Blob.valueOf('{"error":"Invalid phone number"}');
                    return;
                }

                String result = processIncomingMessage(cleanPhone, body, messageSid, 'WhatsApp');
                res.statusCode = 200;
                res.responseBody = Blob.valueOf('{"status":"ok","result":"' + result + '"}');
            }

        } catch (Exception e) {
            res.statusCode = 500;
            res.responseBody = Blob.valueOf('{"error":"' + e.getMessage() + '"}');
        }
    }

    private static String fixUtf8(String s) {
        if (String.isBlank(s)) return s;
        try {
            String hexChars = '0123456789abcdef';
            String urlEncoded = '';
            for (Integer i = 0; i < s.length(); i++) {
                Integer c = s.charAt(i);
                if (c < 128) {
                    urlEncoded += String.fromCharArray(new List<Integer>{c});
                } else {
                    Integer high = c >> 4;
                    Integer low  = Math.mod(c, 16);
                    urlEncoded += '%' + hexChars.substring(high, high+1).toUpperCase()
                                      + hexChars.substring(low, low+1).toUpperCase();
                }
            }
            return EncodingUtil.urlDecode(urlEncoded, 'UTF-8');
        } catch (Exception e) {
            return s;
        }
    }

    private static void handleStatusUpdate(String messageSid, String status) {
        try {
            List<Message__c> messages = [
                SELECT Id, Message_Status__c
                FROM Message__c
                WHERE External_Message_Id__c = :messageSid OR Twilio_SID__c = :messageSid
                LIMIT 1
            ];
            if (messages.isEmpty()) return;

            Message__c msg = messages[0];
            msg.Message_Status__c = status;
            if (status == 'delivered') {
                msg.Delivered_At__c = DateTime.now();
            } else if (status == 'read') {
                msg.Read_At__c = DateTime.now();
                msg.Is_Read__c = true;
            }
            update msg;
        } catch (Exception e) {
            System.debug('handleStatusUpdate error: ' + e.getMessage());
        }
    }

    private static String processIncomingMessage(String phone, String body, String messageSid, String channel) {
        if (String.isBlank(phone)) return 'INVALID_PHONE';

        if (isDuplicateMessage(messageSid)) return 'DUPLICATE';

        // ✅ Step 1 — First, search from the message history
        RecordMatch recordMatch = findRecordByMessageHistory(phone);

        // ✅ Step 2 — If it’s not found in the history, then search in the phone fields
        if (recordMatch == null) {
            recordMatch = findRecordByPhone(phone);
        }

        // ✅ Step 3 —If it’s not found in either, then it will be saved as an orphan
        Boolean saved = saveIncomingMessage(
            recordMatch != null ? recordMatch.recordId   : null,
            recordMatch != null ? recordMatch.objectType : null,
            phone,
            body,
            messageSid,
            channel
        );
        return saved ? 'SUCCESS' : 'SAVE_FAILED';
    }

    private static String normalizePhoneNumber(String phoneNumber) {
        if (String.isBlank(phoneNumber)) return null;

        String cleanPhone = phoneNumber.replace('whatsapp:', '').replaceAll('[^0-9]', '');
        if (String.isBlank(cleanPhone)) return null;

        if (cleanPhone.startsWith('91') && cleanPhone.length() > 10) cleanPhone = cleanPhone.substring(2);
        if (cleanPhone.startsWith('0') && cleanPhone.length() > 10)  cleanPhone = cleanPhone.substring(1);
        if (cleanPhone.length() > 10) cleanPhone = cleanPhone.substring(cleanPhone.length() - 10);
        if (cleanPhone.length() != 10) return null;

        return cleanPhone;
    }


   private static RecordMatch findRecordByMessageHistory(String phone) {
    if (String.isBlank(phone)) return null;
    try {
        List<Message__c> msgs = [
            SELECT Related_Record_Id__c, Related_Object_Type__c
            FROM Message__c
            WHERE Phone__c = :phone
              AND Related_Record_Id__c != null
              AND Related_Object_Type__c != null
              AND Related_Object_Type__c != 'Unknown'
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        if (msgs.isEmpty()) return null;

        Id recId       = (Id) msgs[0].Related_Record_Id__c;
        String objType = msgs[0].Related_Object_Type__c;

        // ✅ Yeh check add kiya — deleted record nahi jayega
        try {
            List<SObject> check = Database.query(
                'SELECT Id FROM ' + objType +
                ' WHERE Id = :recId LIMIT 1'
            );
            if (check.isEmpty()) return null;
        } catch (Exception e) {
            return null;
        }

        return new RecordMatch(recId, objType, null);

    } catch (Exception e) {
        System.debug('findRecordByMessageHistory error: ' + e.getMessage());
        return null;
    }
}
   private static RecordMatch findRecordByPhone(String cleanPhone) {
    if (String.isBlank(cleanPhone)) return null;
    try {
        String pattern1 = '%' + cleanPhone + '%';
        String pattern2 = '%0' + cleanPhone + '%';

        List<Twilio_Object_Mapping__c> mappings = [
            SELECT Name FROM Twilio_Object_Mapping__c
        ];

        List<String> selectedObjects = new List<String>();
        for (Twilio_Object_Mapping__c m : mappings) {
            selectedObjects.add(m.Name);
        }

        if (selectedObjects.isEmpty()) {
            selectedObjects.add('Contact');
            selectedObjects.add('Lead');
        }

        Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();

        for (String objName : selectedObjects) {
            Schema.SObjectType objType = globalDescribe.get(objName.toLowerCase());
            if (objType == null) continue;

            Schema.DescribeSObjectResult objDescribe = objType.getDescribe();
            Map<String, Schema.SObjectField> fields  = objDescribe.fields.getMap();

            List<String> phoneFields = new List<String>();
            for (String fieldName : fields.keySet()) {
                Schema.DescribeFieldResult f = fields.get(fieldName).getDescribe();
                if (f.getType() == Schema.DisplayType.PHONE) {
                    phoneFields.add(fieldName);
                }
            }

            if (phoneFields.isEmpty()) continue;

            String whereClause = '';
            for (String pf : phoneFields) {
                if (String.isNotBlank(whereClause)) whereClause += ' OR ';
                whereClause += pf + ' LIKE :pattern1 OR ' + pf + ' LIKE :pattern2';
            }

            // ✅ Sirf yeh line add ki — baaki sab same
            String soql = 'SELECT Id, Name FROM ' + objName
                        + ' WHERE (' + whereClause + ')'
                        + ' AND IsDeleted = false'
                        + ' LIMIT 1';

            List<SObject> results = Database.query(soql);
            if (!results.isEmpty()) {
                return new RecordMatch(
                    results[0].Id,
                    objName,
                    (String) results[0].get('Name')
                );
            }
        }

        return null;

    } catch (Exception e) {
        System.debug('findRecordByPhone error: ' + e.getMessage());
        return null;
    }
}
    private static Boolean isDuplicateMessage(String messageSid) {
        if (String.isBlank(messageSid)) return false;
        try {
            List<Message__c> msgs = [
                SELECT Id
                FROM Message__c
                WHERE External_Message_Id__c = :messageSid OR Twilio_SID__c = :messageSid
                LIMIT 1
            ];
            return !msgs.isEmpty();
        } catch (Exception e) {
            return false;
        }
    }

    private static Boolean saveIncomingMessage(
        Id recordId,
        String objectType,
        String phone,
        String body,
        String messageSid,
        String channel
    ) {
        try {
            Message__c msg = new Message__c();

            if (recordId != null) {
                msg.Related_Record_Id__c   = String.valueOf(recordId);
                msg.Related_Object_Type__c = objectType;
            } else {
                msg.Related_Object_Type__c = 'Unknown';
            }

            msg.Phone__c               = phone;
            msg.Message_Text__c        = body;
            msg.Channel__c             = channel;
            msg.Direction__c           = DIRECTION_RECEIVED;
            msg.Status__c              = STATUS_RECEIVED;
            msg.External_Message_Id__c = messageSid;
            msg.Twilio_SID__c          = messageSid;
            msg.Message_Status__c      = 'delivered';
            msg.Delivered_At__c        = DateTime.now();
            msg.Is_Read__c             = false;
            if (recordId != null) {
    try {
        List<SObject> ownerCheck = Database.query(
            'SELECT OwnerId FROM ' + objectType + 
            ' WHERE Id = :recordId LIMIT 1'
        );
        if (!ownerCheck.isEmpty()) {
            msg.OwnerId = (Id) ownerCheck[0].get('OwnerId');
        }
    } catch (Exception ex) {
        System.debug('OwnerId fetch error: ' + ex.getMessage());
    }
}
            insert msg;
            return true;
        } catch (Exception e) {
            System.debug('saveIncomingMessage error: ' + e.getMessage());
            return false;
        }
    }

    private static void handleReaction(String originalMsgSid, String emoji, String eventType) {
        if (String.isBlank(originalMsgSid)) return;
        try {
            List<Message__c> messages = [
                SELECT Id, Reaction__c
                FROM Message__c
                WHERE External_Message_Id__c = :originalMsgSid
                LIMIT 1
            ];
            if (messages.isEmpty()) return;
            messages[0].Reaction__c = (eventType == EVENT_REACTION_ADDED) ? emoji : null;
            update messages[0];
        } catch (Exception e) {
            System.debug('handleReaction error: ' + e.getMessage());
        }
    }

    private static Boolean isWhatsApp(String fromNumber) {
        return String.isNotBlank(fromNumber) && fromNumber.startsWith('whatsapp:');
    }

    private static Boolean isReactionEvent(String eventType) {
        return eventType == EVENT_REACTION_ADDED || eventType == EVENT_REACTION_REMOVED;
    }
}