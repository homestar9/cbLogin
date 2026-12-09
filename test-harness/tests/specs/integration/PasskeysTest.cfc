/**
 * PasskeysTest
 *
 * Passkey sign-in, end to end through the Passkeys handler.
 *
 * The harness wires the real cbpasskeys adapter. These specs switch to
 * `MockPasskeyProvider@cblogin`, which does no WebAuthn crypto, except the
 * "with the cbpasskeys adapter" block, which signs with a FakeAuthenticator.
 * The mock It accepts a credential from `buildCredential()` for a challenge the
 * module issued. "cred-admin" belongs to harness user 1 (admin@domain.com);
 * "cred-deleted" belongs to a user id that does not exist.
 */
component extends="tests.resources.BaseIntegrationSpec" appMapping="root" {

    function beforeAll() {
        super.beforeAll();
        setup();
    }

    /**
     * Issues a challenge in this session and returns a signed credential for it.
     *
     * @credentialId The mock credential to sign with.
     * @signature    Override to send a bad signature.
     */
    private struct function signIn( string credentialId = "cred-admin", string signature = "" ) {
        var provider  = getInstance( "MockPasskeyProvider@cblogin" );
        var challenge = getInstance( "LoginService@cblogin" ).issuePasskeyOptions().challenge;
        var credential = len( arguments.signature )
            ? provider.buildCredential( arguments.credentialId, challenge, arguments.signature )
            : provider.buildCredential( arguments.credentialId, challenge );
        return {
            "credential" : serializeJSON( credential ),
            "challenge"  : challenge
        };
    }

    /**
     * Registers a new passkey for harness user 1 through cbpasskeys, then
     * signs a challenge the module issued in this session, as a browser would.
     *
     * @forged Sign with a different key, which cbpasskeys must refuse.
     */
    private struct function realSignIn( boolean forged = false ) {
        var relyingParty  = getInstance( "RelyingParty@cbpasskeys" );
        var rpSettings    = relyingParty.getSettings();
        var authenticator = new tests.resources.FakeAuthenticator( origin = rpSettings.origins[ 1 ], rpId = rpSettings.rpId );
        var user          = { "id" : "1", "name" : "admin@domain.com" };
        var enrolment     = {};

        relyingParty.register( user, enrolment, authenticator.create( relyingParty.registrationOptions( user, enrolment ) ) );

        var options = getInstance( "LoginService@cblogin" ).issuePasskeyOptions();
        var answer  = arguments.forged
            ? authenticator.get( options = options, signer = new tests.resources.FakeAuthenticator( origin = rpSettings.origins[ 1 ], rpId = rpSettings.rpId ) )
            : authenticator.get( options );

        return {
            "credential" : serializeJSON( {
                "id"       : answer.id,
                "rawId"    : answer.id,
                "type"     : "public-key",
                "response" : {
                    "clientDataJSON"    : answer.clientDataJSON,
                    "authenticatorData" : answer.authenticatorData,
                    "signature"         : answer.signature,
                    "userHandle"        : answer.userHandle
                }
            } ),
            "challenge"  : options.challenge
        };
    }

    function run() {

        var signInUrl  = "/login/passkey/";
        var optionsUrl = "/login/passkey/options/";

        describe( "Passkey sign-in", function() {

            beforeEach( function( currentSpec ) {
                variables.auth     = getInstance( "authenticationService@cbauth" );
                variables.service  = getInstance( "LoginService@cblogin" );
                variables.provider = getInstance( "MockPasskeyProvider@cblogin" ).reset();
                variables.harnessProvider = getInstance( "coldbox:moduleSettings:cblogin" ).passkeys.provider;
                getInstance( "coldbox:moduleSettings:cblogin" ).passkeys.provider = "MockPasskeyProvider@cblogin";
                auth.logout();
                service.forgetMe();
                setup();
            } );

            afterEach( function( currentSpec ) {
                getInstance( "authenticationService@cbauth" ).logout();
                getInstance( "MockPasskeyProvider@cblogin" ).reset();
                getInstance( "coldbox:moduleSettings:cblogin" ).passkeys.provider = variables.harnessProvider;
            } );

            describe( "the login page", function() {

                it( "renders the hidden passkey block and its own form outside the login form", function() {
                    var event = get( route = "/login/", renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );
                    var block = doc.select( '[data-testid="login-passkey"]' );

                    expect( block.len() ).toBe( 1 );
                    expect( block.hasAttr( "hidden" ) ).toBeTrue( "the script reveals it, so no-JS visitors never see a dead button" );
                    expect( block.attr( "data-login-passkey-options-url" ) ).toInclude( "/login/passkey/options/" );
                    expect( doc.select( '##login-form [data-login-passkey-form]' ).len() ).toBe( 0, "forms cannot nest" );
                    expect( doc.select( '[data-login-passkey-form]' ).attr( "action" ) ).toInclude( "/login/passkey/" );
                } );

                it( "adds the webauthn autofill token after the configured one", function() {
                    var event = get( route = "/login/", renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );

                    expect( doc.select( "##username" ).attr( "autocomplete" ) ).toBe( "email webauthn" );
                } );

                it( "issues no challenge just for viewing the page", function() {
                    get( route = "/login/", renderResults = true );

                    expect( getInstance( "SessionStorage@cbauth" ).get( "login__passkeyChallenges", [] ) ).toBeEmpty();
                } );

                it( "renders no passkey block when passkeys are off", function() {
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var original = settings.passkeys.provider;
                    settings.passkeys.provider = "";
                    try {
                        var event = get( route = "/login/", renderResults = true );
                        var doc   = parseHtml( event.getRenderedContent() );
                        expect( doc.select( '[data-testid="login-passkey"]' ).len() ).toBe( 0 );
                        expect( doc.select( "##username" ).attr( "autocomplete" ) ).toBe( "email" );
                    } finally {
                        settings.passkeys.provider = original;
                    }
                } );

            } );

            describe( "options", function() {

                it( "returns options with a challenge, uncached", function() {
                    var event = post( route = optionsUrl, renderResults = true );
                    var data  = deserializeJSON( event.getRenderedContent() );

                    expect( data ).toHaveKey( "challenge" );
                    var headers = event.getResponseHeaders();
                    expect( headers.keyExists( "Cache-Control" ) ? headers[ "Cache-Control" ] : "" ).toBe( "no-store" );
                } );

                it( "returns {} when the provider is broken", function() {
                    provider.setFailing( true );
                    var event = post( route = optionsUrl, renderResults = true );

                    expect( deserializeJSON( event.getRenderedContent() ) ).toBeEmpty();
                } );

                it( "returns {} to a visitor who is already logged in", function() {
                    var user = duplicate( variables.VALID_USERS[ 1 ] );
                    post( route = "/login/", params = { username = user.emailAddress, password = user.password } );
                    setup();

                    var event = post( route = optionsUrl, renderResults = true );
                    expect( deserializeJSON( event.getRenderedContent() ) ).toBeEmpty();
                } );

                it( "answers 405 to a GET", function() {
                    expect( get( route = optionsUrl ).getStatusCode() ).toBe( "405" );
                } );

            } );

            describe( "sign-in", function() {

                it( "logs the user in and relocates to the target", function() {
                    var params = signIn();
                    params[ "target" ] = "/admin/";

                    var event = post( route = signInUrl, params = params );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( auth.getUserId() ).toBe( 1 );
                    expect( event.getValue( "relocate_URI", event.getValue( "relocate_event", "" ) ) ).toInclude( "admin" );
                } );

                it( "records a successful attempt and no failure", function() {
                    var failuresBefore = countFailedAttempts();

                    post( route = signInUrl, params = signIn() );

                    expect( countFailedAttempts() ).toBe( failuresBefore );
                } );

                it( "refuses an unsafe target", function() {
                    var params = signIn();
                    params[ "target" ] = "//evil.example.com/";

                    var event = post( route = signInUrl, params = params );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( event.getValue( "relocate_URL", "" ) ).notToInclude( "evil" );
                    expect( event.getValue( "relocate_URI", "" ) ).notToInclude( "evil" );
                } );

                it( "COUNTS a rejected passkey as a failed attempt and does not log in", function() {
                    var failuresBefore = countFailedAttempts();

                    var event = post( route = signInUrl, params = signIn( signature = "forged" ) );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                    expect( event.getValue( "relocate_event", "" ) ).notToInclude( "passkey" );
                } );

                it( "refuses a replayed challenge", function() {
                    var params = signIn();
                    post( route = signInUrl, params = params );
                    auth.logout();
                    setup();

                    post( route = signInUrl, params = params );

                    expect( auth.isLoggedIn() ).toBeFalse( "a challenge is single use" );
                } );

                it( "refuses a passkey without user verification", function() {
                    provider.setUserVerified( false );

                    post( route = signInUrl, params = signIn() );

                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "rejects a credential whose user no longer exists, like any other rejection", function() {
                    var failuresBefore = countFailedAttempts();

                    post( route = signInUrl, params = signIn( credentialId = "cred-deleted" ) );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                } );

                it( "rejects a malformed or oversized credential", function() {
                    var params = signIn();
                    params.credential = "{not json";
                    post( route = signInUrl, params = params );
                    expect( auth.isLoggedIn() ).toBeFalse();

                    setup();
                    params = signIn();
                    params.credential = repeatString( "x", 20000 );
                    post( route = signInUrl, params = params );
                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "does NOT count a broken provider against the IP", function() {
                    var params = signIn();
                    provider.setFailing( true );
                    var failuresBefore = countFailedAttempts();

                    post( route = signInUrl, params = params );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore );
                } );

                it( "never asks for a two-factor code", function() {
                    var twoFactor = getInstance( "MockTwoFactorProvider@cblogin" ).reset();

                    post( route = signInUrl, params = signIn() );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( twoFactor.getContextLog() ).toBeEmpty();
                } );

                it( "saves a remember-me token when asked", function() {
                    var params = signIn();
                    params[ "rememberMe" ] = "1";

                    post( route = signInUrl, params = params );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( getInstance( "rememberMeService@rememberMe" ).cookieExists() ).toBeTrue();
                } );

                it( "refuses a user the host denies", function() {
                    var user = getInstance( "UserService" ).retrieveUserById( 1 );
                    user.setAuthenticationAllowed( false );

                    try {
                        var event = post( route = signInUrl, params = signIn() );

                        expect( auth.isLoggedIn() ).toBeFalse();
                        expect( event.getValue( "relocate_event", event.getValue( "relocate_URI", "" ) ) ).notToBeEmpty();
                    } finally {
                        // The harness user service is a singleton holding live User objects.
                        user.setAuthenticationAllowed( true );
                    }
                } );

                it( "answers 405 to a GET", function() {
                    expect( get( route = signInUrl ).getStatusCode() ).toBe( "405" );
                } );

                it( "keeps a blocked IP out", function() {
                    var params = signIn();
                    service.blockIp( service.getIpAddress() );

                    var event = post( route = signInUrl, params = params );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( event.getPrivateCollection() ).toHaveKey( "blocked" );
                } );

                it( "sends 404 for unknown sub-paths", function() {
                    expect( get( route = "/login/passkey/extra/" ).getStatusCode() ).toBe( "404" );
                    expect( get( route = "/login/passkey/options/extra/" ).getStatusCode() ).toBe( "404" );
                } );

            } );

            describe( "with the cbpasskeys adapter (real signatures)", function() {

                beforeEach( function( currentSpec ) {
                    getInstance( "coldbox:moduleSettings:cblogin" ).passkeys.provider = "CbPasskeysProvider";
                } );

                it( "logs in with a registered passkey", function() {
                    var event = post( route = signInUrl, params = realSignIn() );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( auth.getUserId() ).toBe( 1 );
                } );

                it( "COUNTS a signature from another key as a failed attempt", function() {
                    var failuresBefore = countFailedAttempts();

                    post( route = signInUrl, params = realSignIn( forged = true ) );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                } );

            } );

        } );

    }

}
