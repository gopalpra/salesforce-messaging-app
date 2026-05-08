@isTest
global class MockTwilioHttpError implements HttpCalloutMock {
    global HTTPResponse respond(HTTPRequest req) {
        HttpResponse res = new HttpResponse();
        res.setHeader('Content-Type', 'application/json');
        res.setBody('{"error": "Invalid credentials"}');
        res.setStatusCode(401);
        return res;
    }
}