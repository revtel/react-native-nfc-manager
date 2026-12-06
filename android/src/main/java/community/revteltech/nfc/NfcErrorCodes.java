package community.revteltech.nfc;

public final class NfcErrorCodes {
    public static final String ERR_CANCEL = "cancelled";
    public static final String ERR_NOT_REGISTERED = "you should requestTagEvent first";
    public static final String ERR_MULTI_REQ = "You can only issue one request at a time";
    public static final String ERR_NO_TECH_REQ = "no tech request available";
    public static final String ERR_NO_REFERENCE = "no reference available";
    public static final String ERR_SECURITY_VIOLATION = "security violation";
    private static final String ERR_SECURITY_STALE_TAG = "security violation:stale-tag";
    private static final String ERR_SECURITY_PAYMENT_READER = "security violation:payment-reader-permission";
    public static final String ERR_TRANSCEIVE_FAIL = "transceive fail";
    public static final String ERR_API_NOT_SUPPORT = "unsupported tag api";
    public static final String ERR_GET_ACTIVITY_FAIL = "fail to get current activity";
    public static final String ERR_NO_NFC_SUPPORT = "no nfc support";

    // Only fixed codes cross the bridge. Platform messages can contain tag identifiers.
    static String transceiveSecurityError(SecurityException exception) {
        String message = exception.getMessage();
        if (message != null) {
            if (message.startsWith("Permission Denial: Tag ( ID: ")
                    && message.endsWith(") is out of date")) {
                return ERR_SECURITY_STALE_TAG;
            }
            if (message.contains("android.permission.NFC_PAYMENT_AID_READER")) {
                return ERR_SECURITY_PAYMENT_READER;
            }
        }
        return ERR_SECURITY_VIOLATION;
    }

    private NfcErrorCodes() {
    }
}
