@isTest
public class VinDecodeMock implements HttpCalloutMock {

    public static final String VALID_BODY =
        '{"Count":1,"Results":[{"Make":"HONDA","Model":"Accord","ModelYear":"2003",'
        + '"ErrorCode":"0","ErrorText":"0 - VIN decoded clean."}]}';

    public static final String INVALID_BODY =
        '{"Count":1,"Results":[{"Make":"","Model":"","ModelYear":"",'
        + '"ErrorCode":"6,7,11","ErrorText":"6 - Incomplete VIN; 11 - Incorrect Model Year"}]}';

    private final Integer statusCode;
    private final String body;

    public VinDecodeMock(Integer statusCode, String body) {
        this.statusCode = statusCode;
        this.body = body;
    }

    public HttpResponse respond(HttpRequest req) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(statusCode);
        res.setHeader('Content-Type', 'application/json');
        res.setBody(body);
        return res;
    }
}