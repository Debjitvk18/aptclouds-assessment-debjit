public with sharing class VinDecodeResponse {

    public List<Result> Results;   

    public class Result {
        public String Make;
        public String Model;
        public String ModelYear;   
        public String ErrorCode;   
        public String ErrorText;
    }

    public static VinDecodeResponse parse(String jsonBody) {
        return (VinDecodeResponse) JSON.deserialize(jsonBody, VinDecodeResponse.class);
    }

    public Result first() {
        return (Results == null || Results.isEmpty()) ? null : Results[0];
    }

    public Boolean isValid() {
        Result r = first();
        return r != null && r.ErrorCode == '0';
    }
}