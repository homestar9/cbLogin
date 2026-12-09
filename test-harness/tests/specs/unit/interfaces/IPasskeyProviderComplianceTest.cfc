/**
 * IPasskeyProvider compliance
 *
 * Checks that a passkey provider keeps the promises the login module relies
 * on: usernameless options with a fresh base64url challenge and required user
 * verification, and a verify result in the agreed shape that accepts a good
 * assertion and refuses a tampered one or one made for another challenge.
 *
 * Hosts: copy this file into your own test suite and override the helper
 * methods below. A real verifier needs real assertions, so `getAssertion()`
 * usually returns a recorded test vector (or one made by a software
 * authenticator) together with the challenge it signed.
 */
component extends="tests.resources.BaseUnitSpec" {

    /**
     * getSubject
     * Returns the provider under test, in a clean state.
     */
    private any function getSubject() {
        return getInstance( "MockPasskeyProvider@cblogin" ).reset();
    }

    /**
     * getAssertion
     * Returns `{ credential, challenge, userId }`: a credential the subject
     * accepts for that challenge, and the user id it belongs to.
     *
     * @subject The provider under test.
     */
    private struct function getAssertion( required any subject ) {
        var challenge = arguments.subject.getAuthenticationOptions().challenge;
        return {
            "credential" : arguments.subject.buildCredential( "cred-admin", challenge ),
            "challenge"  : challenge,
            "userId"     : "1"
        };
    }

    /**
     * tamper
     * Returns a copy of the credential with its signature broken.
     *
     * @credential The credential from `getAssertion()`.
     */
    private struct function tamper( required struct credential ) {
        var copy = duplicate( arguments.credential );
        copy.response.signature = "tampered-" & copy.response.signature;
        return copy;
    }

    function run() {

        describe( "IPasskeyProvider compliance", function() {

            it( "implements cblogin.interfaces.IPasskeyProvider", function() {
                expect( isInstanceOf( getSubject(), "cblogin.interfaces.IPasskeyProvider" ) )
                    .toBeTrue( "Subject must implement cblogin.interfaces.IPasskeyProvider" );
            } );

            it( "getAuthenticationOptions() returns a base64url challenge of at least 16 characters", function() {
                var options = getSubject().getAuthenticationOptions();

                expect( options ).toBeStruct();
                expect( options ).toHaveKey( "challenge" );
                expect( reFind( "^[A-Za-z0-9_-]{16,512}$", options.challenge ) ).toBe( 1 );
            } );

            it( "getAuthenticationOptions() returns a NEW challenge every time", function() {
                var subject = getSubject();
                expect( subject.getAuthenticationOptions().challenge )
                    .notToBe( subject.getAuthenticationOptions().challenge );
            } );

            it( "getAuthenticationOptions() names no user (empty allowCredentials)", function() {
                var options = getSubject().getAuthenticationOptions();

                if ( options.keyExists( "allowCredentials" ) ) {
                    expect( options.allowCredentials ).toBeEmpty( "Options shown to an anonymous visitor must not list anyone's credentials." );
                }
            } );

            it( "getAuthenticationOptions() requires user verification", function() {
                var options = getSubject().getAuthenticationOptions();

                expect( options ).toHaveKey( "userVerification" );
                expect( options.userVerification ).toBe( "required", "A passkey login skips 2FA, so it must verify the user." );
            } );

            it( "verifyAuthentication() accepts a good assertion and names its user", function() {
                var subject   = getSubject();
                var assertion = getAssertion( subject );
                var result    = subject.verifyAuthentication( assertion.credential, assertion.challenge );

                expect( result ).toBeStruct();
                expect( result ).toHaveKey( "verified" );
                expect( result ).toHaveKey( "userId" );
                expect( result ).toHaveKey( "userVerified" );
                expect( result.verified ).toBeTrue();
                expect( result.userVerified ).toBeTrue();
                expect( toString( result.userId ) ).toBe( assertion.userId );
            } );

            it( "verifyAuthentication() refuses a tampered assertion, without throwing", function() {
                var subject   = getSubject();
                var assertion = getAssertion( subject );
                var result    = subject.verifyAuthentication( tamper( assertion.credential ), assertion.challenge );

                expect( result.verified ).toBeFalse();
            } );

            it( "verifyAuthentication() refuses an assertion made for another challenge", function() {
                var subject   = getSubject();
                var assertion = getAssertion( subject );
                var other     = subject.getAuthenticationOptions().challenge;
                var result    = subject.verifyAuthentication( assertion.credential, other );

                expect( result.verified ).toBeFalse();
            } );

        } );

    }

}
