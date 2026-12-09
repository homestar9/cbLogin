/**
 * CbPasskeysProvider compliance
 *
 * Runs the IPasskeyProvider compliance spec against the harness adapter over
 * the real cbpasskeys verifier, with real signatures. This is the release gate
 * for passkeys on each engine, and the worked example of overriding the
 * compliance spec's helpers.
 *
 * Each assertion comes from a FakeAuthenticator (tests/resources/): it
 * registers a passkey for harness user 1 through cbpasskeys, then signs the
 * provider's sign-in options the way a browser would.
 */
component extends="tests.specs.unit.interfaces.IPasskeyProviderComplianceTest" {

    /**
     * getSubject
     * Returns the harness adapter. Its memory store needs no reset, because
     * every assertion registers a new passkey with a random id.
     */
    private any function getSubject() {
        return getInstance( "CbPasskeysProvider" );
    }

    /**
     * getAssertion
     * Registers a new passkey for user 1 and signs a fresh sign-in challenge
     * with it. Returns `{ credential, challenge, userId }`, the credential
     * shaped as the browser's `PublicKeyCredential.toJSON()`.
     *
     * @subject The provider under test.
     */
    private struct function getAssertion( required any subject ) {
        var relyingParty  = getInstance( "RelyingParty@cbpasskeys" );
        var authenticator = new tests.resources.FakeAuthenticator(
            origin = relyingParty.getSettings().origins[ 1 ],
            rpId   = relyingParty.getSettings().rpId
        );
        var user          = { "id" : "1", "name" : "admin@domain.com" };
        var enrolment     = {};

        // tamper() signs with the same key
        variables.lastAuthenticator = authenticator;

        relyingParty.register( user, enrolment, authenticator.create( relyingParty.registrationOptions( user, enrolment ) ) );

        var options = arguments.subject.getAuthenticationOptions();
        var answer  = authenticator.get( options );

        return {
            "credential" : {
                "id"       : answer.id,
                "rawId"    : answer.id,
                "type"     : "public-key",
                "response" : {
                    "clientDataJSON"    : answer.clientDataJSON,
                    "authenticatorData" : answer.authenticatorData,
                    "signature"         : answer.signature,
                    "userHandle"        : answer.userHandle
                }
            },
            "challenge"  : options.challenge,
            "userId"     : "1"
        };
    }

    /**
     * tamper
     * Returns a copy of the credential with a real signature from the same
     * key over other bytes. It is well-formed, so the verifier reaches the
     * signature check itself.
     *
     * @credential The credential from `getAssertion()`.
     */
    private struct function tamper( required struct credential ) {
        var copy = duplicate( arguments.credential );
        var otherSignature = variables.lastAuthenticator.sign( charsetDecode( "not what was asked", "utf-8" ) );
        copy.response.signature = createObject( "java", "java.util.Base64" ).getUrlEncoder().withoutPadding().encodeToString( otherSignature );
        return copy;
    }

}
