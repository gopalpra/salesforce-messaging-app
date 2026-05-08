public with sharing class TwilioService {

    private static final String TWILIO_BASE_URL = System.Label.Twilio_API_Base_URL;
    private static final String SEND_PERMISSION = 'Twilio_Messaging_User';

    // ─────────────────────────────────────────
    // SECURITY CHECKS
    // ─────────────────────────────────────────

    private static Boolean isSystemAdmin() {
        try {
            String profileName = [
                SELECT Profile.Name 
                FROM User 
                WHERE Id = :UserInfo.getUserId() 
                WITH USER_MODE 
                LIMIT 1
            ].Profile.Name;
            return profileName == 'System Administrator';
        } catch (Exception e) {
            return false;
        }
    }

    private static Set<String> getUserPermissionNames() {
        Id userId = UserInfo.getUserId();
        Set<String> permNames = new Set<String>();

        for (PermissionSetAssignment psa : [
            SELECT PermissionSet.Name
            FROM PermissionSetAssignment
            WHERE AssigneeId = :userId AND PermissionSet.Name != null
            WITH USER_MODE
        ]) {
            permNames.add(psa.PermissionSet.Name);
        }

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

    private static Boolean canSendMessage() {
        if (isSystemAdmin()) return true;
        Set<String> perms = getUserPermissionNames();
         return perms.contains(SEND_PERMISSION)
        || perms.contains('Manage');
    }

    
    private static Twilio_Settings__c getSettings() {
        return TwilioSettingsHelper.getSettings();
    }

    // ─────────────────────────────────────────
    // WHATSAPP SYNC
    // ─────────────────────────────────────────

    public static String sendWhatsAppSync(String toPhone, String messageBody) {
        if (!canSendMessage()) {
            throw new TwilioException('Access Denied: You do not have permission to send messages');
        }

        Twilio_Settings__c settings = getSettings();
        String ACCOUNT_SID = settings.Account_SID__c;
        String AUTH_TOKEN  = settings.Auth_Token__c;
        String FROM_NUMBER = settings.WhatsApp_Number__c;

        if (String.isBlank(FROM_NUMBER)) {
            return 'Error: WhatsApp number not configured in settings';
        }

        String cleanNumber = toPhone.replaceAll('[^0-9]', '');
        if (cleanNumber.startsWith('0')) cleanNumber = cleanNumber.substring(1);
        if (cleanNumber.length() > 10)  cleanNumber = cleanNumber.substring(cleanNumber.length() - 10);
        if (cleanNumber.length() == 10) cleanNumber = '91' + cleanNumber;

        String finalTo = 'whatsapp:+' + cleanNumber;

        System.debug('WhatsApp | To: ' + finalTo + ' | From: ' + FROM_NUMBER + ' | User: ' + UserInfo.getUserName());

        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(TWILIO_BASE_URL + '/' + ACCOUNT_SID + '/Messages.json');
            req.setMethod('POST');
            req.setTimeout(60000);

            String body =
                'From=' + EncodingUtil.urlEncode(FROM_NUMBER, 'UTF-8') +
                '&To='   + EncodingUtil.urlEncode(finalTo, 'UTF-8') +
                '&Body=' + EncodingUtil.urlEncode(messageBody, 'UTF-8');

            req.setBody(body);
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            req.setHeader('Authorization', 'Basic ' + EncodingUtil.base64Encode(
                Blob.valueOf(ACCOUNT_SID + ':' + AUTH_TOKEN)
            ));

            HttpResponse res = new Http().send(req);

            System.debug('Response Code: ' + res.getStatusCode());
            System.debug('Response Body: ' + res.getBody());

            if (res.getStatusCode() == 200 || res.getStatusCode() == 201) {
                String sid = extractSidFromResponse(res.getBody());
                System.debug('Twilio SID: ' + sid);
                return 'Success:' + sid;
            } else {
                return 'Failed: ' + res.getBody();
            }
        } catch (Exception e) {
            System.debug('WhatsApp Exception: ' + e.getMessage());
            return 'Exception: ' + e.getMessage();
        }
    }

    // ─────────────────────────────────────────
    // WHATSAPP ASYNC
    // ─────────────────────────────────────────

    @future(callout=true)
    public static void sendWhatsApp(String toPhone, String messageBody, Id messageId) {
        System.debug('Async sendWhatsApp | Phone: ' + toPhone + ' | MessageId: ' + messageId);

        try {
            String result = sendWhatsAppSync(toPhone, messageBody);
            System.debug('WhatsApp Result: ' + result);

            if (result.startsWith('Success:')) {
                String twilioSid = result.substring(8);
                Database.update(new Message__c(
                    Id                              = messageId,
                    Message_Status__c      = 'sent',
                    Status__c              = 'Sent',
                    Twilio_SID__c          = twilioSid,
                    External_Message_Id__c = twilioSid
                ), AccessLevel.SYSTEM_MODE);
                System.debug('SID saved: ' + twilioSid);
            } else {
                Database.update(new Message__c(
                    Id                         = messageId,
                    Status__c         = 'Failed',
                    Message_Status__c = 'failed',
                    Failed_Reason__c  = result
                ), AccessLevel.SYSTEM_MODE);
            }
        } catch (Exception e) {
            System.debug('Failed to update Message record: ' + e.getMessage());
            try {
                Database.update(new Message__c(
                    Id                         = messageId,
                    Status__c         = 'Failed',
                    Message_Status__c = 'failed',
                    Failed_Reason__c  = 'System Error: ' + e.getMessage()
                ), AccessLevel.SYSTEM_MODE);
            } catch (Exception updateEx) {
                System.debug('Could not update error status: ' + updateEx.getMessage());
            }
        }
    }

    // ─────────────────────────────────────────
    // SMS SYNC
    // ─────────────────────────────────────────

    public static String sendSMSSync(String toPhone, String messageBody) {
        if (!canSendMessage()) {
            throw new TwilioException('Access Denied: You do not have permission to send messages');
        }

        Twilio_Settings__c settings = getSettings();
        String ACCOUNT_SID = settings.Account_SID__c;
        String AUTH_TOKEN  = settings.Auth_Token__c;
        String FROM_NUMBER = settings.SMS_Number__c;

        if (String.isBlank(FROM_NUMBER)) {
            return 'Error: SMS number not configured in settings';
        }

        String cleanNumber = toPhone.replaceAll('[^0-9]', '');
        if (cleanNumber.startsWith('0')) cleanNumber = cleanNumber.substring(1);
        if (cleanNumber.length() > 10)  cleanNumber = cleanNumber.substring(cleanNumber.length() - 10);
        if (cleanNumber.length() == 10) cleanNumber = '91' + cleanNumber;

        String finalTo = '+' + cleanNumber;

        System.debug('SMS | To: ' + finalTo + ' | From: ' + FROM_NUMBER + ' | User: ' + UserInfo.getUserName());

        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(TWILIO_BASE_URL + '/' + ACCOUNT_SID + '/Messages.json');
            req.setMethod('POST');
            req.setTimeout(60000);

            String body =
                'From=' + EncodingUtil.urlEncode(FROM_NUMBER, 'UTF-8') +
                '&To='   + EncodingUtil.urlEncode(finalTo, 'UTF-8') +
                '&Body=' + EncodingUtil.urlEncode(messageBody, 'UTF-8');

            req.setBody(body);
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            req.setHeader('Authorization', 'Basic ' + EncodingUtil.base64Encode(
                Blob.valueOf(ACCOUNT_SID + ':' + AUTH_TOKEN)
            ));

            HttpResponse res = new Http().send(req);
            System.debug('SMS Response Code: ' + res.getStatusCode());

            if (res.getStatusCode() == 200 || res.getStatusCode() == 201) {
                String sid = extractSidFromResponse(res.getBody());
                return 'Success:' + sid;
            } else {
                return 'Failed: ' + res.getBody();
            }
        } catch (Exception e) {
            System.debug('SMS Exception: ' + e.getMessage());
            return 'Exception: ' + e.getMessage();
        }
    }

    // ─────────────────────────────────────────
    // SMS ASYNC
    // ─────────────────────────────────────────

    @future(callout=true)
    public static void sendSMS(String toPhone, String messageBody, Id messageId) {
        System.debug('Async sendSMS | Phone: ' + toPhone + ' | MessageId: ' + messageId);

        try {
            String result = sendSMSSync(toPhone, messageBody);
            System.debug('SMS Result: ' + result);

            if (result.startsWith('Success:')) {
                String twilioSid = result.substring(8);
                Database.update(new Message__c(
                    Id                              = messageId,
                    Message_Status__c      = 'sent',
                    Status__c              = 'Sent',
                    Twilio_SID__c          = twilioSid,
                    External_Message_Id__c = twilioSid
                ), AccessLevel.SYSTEM_MODE);
            } else {
                Database.update(new Message__c(
                    Id                         = messageId,
                    Status__c         = 'Failed',
                    Message_Status__c = 'failed',
                    Failed_Reason__c  = result
                ), AccessLevel.SYSTEM_MODE);
            }
        } catch (Exception e) {
            System.debug('Failed to update Message record: ' + e.getMessage());
            try {
                Database.update(new Message__c(
                    Id                         = messageId,
                    Status__c         = 'Failed',
                    Message_Status__c = 'failed',
                    Failed_Reason__c  = 'System Error: ' + e.getMessage()
                ), AccessLevel.SYSTEM_MODE);
            } catch (Exception updateEx) {
                System.debug('Could not update error status: ' + updateEx.getMessage());
            }
        }
    }

    // ─────────────────────────────────────────
    // HELPER — SID extractor
    // ─────────────────────────────────────────

    private static String extractSidFromResponse(String responseBody) {
        try {
            Integer sidIndex    = responseBody.indexOf('"sid"');
            if (sidIndex == -1) return '';
            Integer colonIndex  = responseBody.indexOf(':', sidIndex);
            Integer firstQuote  = responseBody.indexOf('"', colonIndex);
            Integer secondQuote = responseBody.indexOf('"', firstQuote + 1);
            if (firstQuote == -1 || secondQuote == -1) return '';
            return responseBody.substring(firstQuote + 1, secondQuote);
        } catch (Exception e) {
            System.debug('SID extraction error: ' + e.getMessage());
            return '';
        }
    }

    public class TwilioException extends Exception {}
}