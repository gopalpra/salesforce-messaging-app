public without sharing class TwilioSettingsHelper {
    public static Twilio_Settings__c getSettings() {
        Twilio_Settings__c settings = 
            Twilio_Settings__c.getOrgDefaults();
        
        if (settings == null || 
            String.isBlank(settings.Account_SID__c) || 
            String.isBlank(settings.Auth_Token__c)) {
            throw new TwilioService.TwilioException(
                'Twilio credentials not configured'
            );
        }
        return settings;
    }
}