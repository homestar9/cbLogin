/**
 * CbPasskeysProvider
 *
 * The harness passkey provider: cbLogin's IPasskeyProvider over cbpasskeys'
 * RelyingParty. This is the adapter docs/configuration.md publishes under
 * "Write a provider". Keep the two in step.
 */
component implements="cblogin.interfaces.IPasskeyProvider" singleton {

    property name="relyingParty" inject="RelyingParty@cbpasskeys";

    /**
     * Usernameless sign-in options with a fresh challenge.
     * cbLogin keeps the challenge itself, so the scratch struct is thrown away.
     */
    struct function getAuthenticationOptions() {
        return relyingParty.signInOptions( {} );
    }

    /**
     * Checks a passkey against the challenge cbLogin issued.
     *
     * @credential        The browser's PublicKeyCredential as JSON.
     * @expectedChallenge The challenge cbLogin issued (already removed from its session list).
     */
    struct function verifyAuthentication( required struct credential, required string expectedChallenge ) {

        // cbpasskeys reads the challenge from a session struct, so hand it one
        // that holds only the challenge cbLogin expects.
        var sessionData = { "passkeyChallenge" : { "sign-in" : {
            "value"   : arguments.expectedChallenge,
            "purpose" : "sign-in",
            "userId"  : "",
            "expires" : createObject( "java", "java.lang.System" ).currentTimeMillis() + 60000
        } } };

        var response = arguments.credential.response;

        try {
            var result = relyingParty.verify( sessionData, {
                "id"                : arguments.credential.id,
                "clientDataJSON"    : response.clientDataJSON,
                "authenticatorData" : response.authenticatorData,
                "signature"         : response.signature,
                "userHandle"        : response.keyExists( "userHandle" ) && !isNull( response.userHandle ) ? response.userHandle : ""
            } );
            return { "verified" : true, "userId" : result.userId, "userVerified" : result.userVerified, "reason" : "" };
        } catch ( "Passkeys.Invalid" e ) {
            // A refused passkey. The message goes to the audit log only.
            return { "verified" : false, "userId" : "", "userVerified" : false, "reason" : e.message };
        }
        // Anything else propagates: cbLogin treats it as an outage.
    }

}
