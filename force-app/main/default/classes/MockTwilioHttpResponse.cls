@isTest
global class MockTwilioHttpResponse implements HttpCalloutMock {
    global HTTPResponse respond(HTTPRequest req) {
        HttpResponse res = new HttpResponse();
        res.setHeader('Content-Type', 'application/json');
        
        // ✅ Check which endpoint
        if (req.getEndpoint().contains('/Accounts/')) {
            // For test connection (GET request)
            res.setBody('{"sid": "ACtest123", "friendly_name": "Test Account"}');
            res.setStatusCode(200);  // ⬅️ Changed to 200
        } else {
            // For send message (POST request)
            res.setBody('{"sid": "SM123456789", "status": "queued"}');
            res.setStatusCode(201);  // ⬅️ Keep 201 for messages
        }
        
        return res;
    }
}