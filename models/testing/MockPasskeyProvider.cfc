/**
 * MockPasskeyProvider
 *
 * Test implementation of `cblogin.interfaces.IPasskeyProvider`. It does NOT
 * do any WebAuthn cryptography, so it is NOT suitable for production. It
 * keeps the contract's shape so the module's flow and the compliance spec
 * can run against it.
 *
 * A credential is "signed" when its `response.signature` equals
 * `validSignature`, its `id` is a key of `credentials`, and its
 * `response.clientDataJSON` (base64url JSON) holds the expected challenge.
 * `buildCredential()` makes one for a spec.
 *
 * Auto-mapped via the module namespace as `MockPasskeyProvider@cblogin`.
 */
component
    implements="cblogin.interfaces.IPasskeyProvider"
    singleton
    accessors="true"
{

    /**
     * Known credentials: credential id -> user id.
     */
    property name="credentials" type="struct";

    /**
     * The signature the mock accepts.
     */
    property name="validSignature" type="string";

    /**
     * What `userVerified` reports on a verified sign-in.
     */
    property name="userVerified" type="boolean";

    /**
     * When true, both methods throw, to simulate a broken provider.
     */
    property name="failing" type="boolean";


    /**
     * init
     *
     * Initializes the mock in its default state.
     */
    function init() {
        return reset();
    }


    /**
     * reset
     *
     * Puts the mock back in its default state: one credential for harness
     * user 1 (admin@domain.com) and one for a user id that does not exist.
     */
    function reset() {
        // Keys quoted so Adobe keeps their case.
        variables.credentials    = {
            "cred-admin"   : "1",
            "cred-deleted" : "999999"
        };
        variables.validSignature = "valid-signature";
        variables.userVerified   = true;
        variables.failing        = false;
        return this;
    }


    /**
     * getAuthenticationOptions
     *
     * Returns usernameless options with a fresh random challenge.
     */
    struct function getAuthenticationOptions() {

        if ( variables.failing ) {
            throw( type = "MockPasskeyProvider.Failure", message = "Simulated provider failure" );
        }

        return {
            "challenge"        : randomChallenge(),
            "rpId"             : "localhost",
            "timeout"          : 120000,
            "userVerification" : "required",
            "allowCredentials" : []
        };

    }


    /**
     * verifyAuthentication
     *
     * Accepts a credential made by `buildCredential()` for the expected
     * challenge. Everything else is rejected with a reason.
     *
     * @credential        The browser's PublicKeyCredential as JSON.
     * @expectedChallenge The challenge the module issued.
     */
    struct function verifyAuthentication( required struct credential, required string expectedChallenge ) {

        if ( variables.failing ) {
            throw( type = "MockPasskeyProvider.Failure", message = "Simulated provider failure" );
        }

        var result = { "verified" : false, "userId" : "", "userVerified" : false, "reason" : "" };
        var id     = arguments.credential.keyExists( "id" ) ? arguments.credential.id : "";

        if ( !variables.credentials.keyExists( id ) ) {
            result.reason = "unknown credential";
            return result;
        }

        var response = arguments.credential.keyExists( "response" ) ? arguments.credential.response : {};
        var clientData = {};

        try {
            clientData = deserializeJSON( charsetEncode( binaryDecodeUrl( response.clientDataJSON ), "utf-8" ) );
        } catch ( any e ) {
            result.reason = "unreadable client data";
            return result;
        }

        if ( !isStruct( clientData ) || !clientData.keyExists( "challenge" ) || compare( clientData.challenge, arguments.expectedChallenge ) != 0 ) {
            result.reason = "challenge mismatch";
            return result;
        }

        if ( !response.keyExists( "signature" ) || compare( response.signature, variables.validSignature ) != 0 ) {
            result.reason = "bad signature";
            return result;
        }

        result.verified     = true;
        result.userId       = variables.credentials[ id ];
        result.userVerified = variables.userVerified;
        return result;

    }


    /**
     * buildCredential
     *
     * Builds a credential JSON struct the mock will accept for a challenge.
     *
     * @credentialId The credential id (a key of `credentials` to be accepted).
     * @challenge    The challenge the credential signs.
     * @signature    The signature to send; the valid one by default.
     */
    struct function buildCredential( required string credentialId, required string challenge, string signature = variables.validSignature ) {
        var clientData = serializeJSON( {
            "type"      : "webauthn.get",
            "challenge" : arguments.challenge,
            "origin"    : "http://localhost"
        } );
        return {
            "id"       : arguments.credentialId,
            "rawId"    : arguments.credentialId,
            "type"     : "public-key",
            "response" : {
                "clientDataJSON"    : binaryEncodeUrl( charsetDecode( clientData, "utf-8" ) ),
                "authenticatorData" : "",
                "signature"         : arguments.signature,
                "userHandle"        : ""
            },
            "clientExtensionResults" : {}
        };
    }


    /**
     * randomChallenge
     *
     * Returns a unique base64url challenge. A mock only needs uniqueness; a
     * real provider uses at least 16 bytes from a secure random source.
     */
    private string function randomChallenge() {
        return binaryEncodeUrl( charsetDecode( createUUID() & createUUID(), "utf-8" ) );
    }


    /**
     * binaryEncodeUrl
     *
     * Encodes bytes as base64url without padding.
     *
     * @bytes The bytes.
     */
    private string function binaryEncodeUrl( required any bytes ) {
        return reReplace( replace( replace( toBase64( arguments.bytes ), "+", "-", "all" ), "/", "_", "all" ), "=+$", "" );
    }


    /**
     * binaryDecodeUrl
     *
     * Decodes base64url (with or without padding) into bytes.
     *
     * @text The base64url text.
     */
    private any function binaryDecodeUrl( required string text ) {
        var base64 = replace( replace( arguments.text, "-", "+", "all" ), "_", "/", "all" );
        while ( len( base64 ) mod 4 ) {
            base64 &= "=";
        }
        return toBinary( base64 );
    }

}
