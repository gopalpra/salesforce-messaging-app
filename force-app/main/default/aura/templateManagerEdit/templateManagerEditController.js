({
    handleInit : function(component, event, helper) {
        // ✅ CRITICAL: Delay editRecordId assignment
        // LWC fully render ho jaye, tab set karo
        setTimeout(function() {
            component.set('v.delayedRecordId', component.get('v.recordId'));
        }, 100);
    }
})