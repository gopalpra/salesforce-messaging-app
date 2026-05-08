@RestResource(urlMapping='/twilio/status')
global without sharing class TwilioStatusCallbackHandler {
    
    @HttpPost
    global static void handleStatusCallback() {
        RestRequest req = RestContext.request;
        
        // Extract parameters
        String messageSid = req.params.get('MessageSid');
        String messageStatus = req.params.get('MessageStatus');
        String errorCode = req.params.get('ErrorCode');
        String errorMessage = req.params.get('ErrorMessage');
        
        System.debug('📊 STATUS CALLBACK RECEIVED');
        System.debug('MessageSid: ' + messageSid);
        System.debug('Status: ' + messageStatus);
        System.debug('ErrorCode: ' + errorCode);
        System.debug('ErrorMessage: ' + errorMessage);
        
        // Update message
        updateMessageStatus(messageSid, messageStatus, errorCode, errorMessage);
    }
    
    /**
     * Update message status
     */
    private static void updateMessageStatus(
        String messageSid, 
        String status, 
        String errorCode, 
        String errorMessage
    ) {
        if (String.isBlank(messageSid)) {
            System.debug('❌ MessageSid blank');
            return;
        }
        
        try {
            List<Message__c> messages = [
                SELECT Id, Message_Status__c, Delivered_At__c, Read_At__c, Failed_Reason__c
                FROM Message__c
                WHERE External_Message_Id__c = :messageSid
                LIMIT 1
            ];
            
            if (messages.isEmpty()) {
                System.debug('❌ Message not found: ' + messageSid);
                return;
            }
            
            Message__c msg = messages[0];
            msg.Message_Status__c = status;
            
            if (status == 'delivered') {
                msg.Delivered_At__c = System.now();
                System.debug('✅ DELIVERED');
            } else if (status == 'read') {
                msg.Read_At__c = System.now();
                System.debug('✅✅ READ');
            } else if (status == 'failed' || status == 'undelivered') {
                msg.Failed_Reason__c = errorCode + ': ' + errorMessage;
                System.debug('❌ FAILED');
            }
            
            update msg;
            System.debug('✅ Status updated: ' + status);
            
        } catch (Exception e) {
            System.debug('❌ Error: ' + e.getMessage());
        }
    }
}