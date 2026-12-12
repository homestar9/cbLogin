/**
 * SsoTest
 *
 * Single sign-on, end to end through the Sso handler, against
 * `MockSsoProvider@cblogin`. The harness config already names that mock, but
 * these specs set it themselves and put the old value back after each spec,
 * so they do not depend on the harness config.
 *
 * The mock decides by the callback's `code`: "good" is harness user 1
 * (admin@domain.com), "twofactor" is harness user 3 (who has 2FA), "outage"
 * and "explode" are provider failures, "garbage" is not a user, anything else
 * is refused.
 */
component extends="tests.resources.BaseIntegrationSpec" appMapping="root" {

    variables.START_URL    = "/login/sso/start/";
    variables.CALLBACK_URL = "/login/sso/callback/";

    function beforeAll() {
        super.beforeAll();
        setup();
    }

    /**
     * Posts the "Sign in with Mock ID SSO" button and returns the event and the
     * pending sign-in it stored.
     *
     * @target The return target to post.
     */
    private struct function startSignIn( string target = "" ) {
        var params = { "provider" : "mock" };
        if ( len( arguments.target ) ) {
            params[ "target" ] = arguments.target;
        }
        var event   = post( route = variables.START_URL, params = params );
        var pending = getInstance( "SessionStorage@cbauth" ).get( "login__pendingSso", {} );
        setup();
        return { "event" : event, "pending" : pending };
    }

    /**
     * Sends the browser back from the identity provider.
     *
     * @code  The mock's outcome code.
     * @state The state to send; defaults to the pending sign-in's.
     */
    private any function returnFromProvider( required string code, string state ) {
        if ( isNull( arguments.state ) ) {
            arguments.state = getInstance( "SessionStorage@cbauth" ).get( "login__pendingSso", { "state" : "" } ).state;
        }
        return get( route = variables.CALLBACK_URL, params = { "code" : arguments.code, "state" : arguments.state } );
    }

    function run() {

        describe( "Single sign-on", function() {

            beforeEach( function( currentSpec ) {
                variables.auth      = getInstance( "authenticationService@cbauth" );
                variables.service   = getInstance( "LoginService@cblogin" );
                variables.provider  = getInstance( "MockSsoProvider@cblogin" ).reset();
                variables.twoFactor = getInstance( "MockTwoFactorProvider@cblogin" ).reset();
                variables.settings  = getInstance( "coldbox:moduleSettings:cblogin" );
                variables.harnessProvider = settings.sso.provider;
                settings.sso.provider = "MockSsoProvider@cblogin";
                auth.logout();
                service.clearPendingSso();
                service.clearPendingTwoFactor();
                service.forgetMe();
                setup();
            } );

            afterEach( function( currentSpec ) {
                getInstance( "authenticationService@cbauth" ).logout();
                getInstance( "LoginService@cblogin" ).clearPendingSso();
                getInstance( "MockSsoProvider@cblogin" ).reset();
                getInstance( "coldbox:moduleSettings:cblogin" ).sso.provider = variables.harnessProvider;
            } );

            describe( "the login page", function() {

                it( "renders one button per provider in its own form, outside the login form", function() {
                    var event = get( route = "/login/", renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );

                    expect( doc.select( '[data-testid="login-sso"]' ).len() ).toBe( 1 );
                    expect( doc.select( '[data-testid="login-sso-mock"]' ).text() ).toBe( "Sign in with Mock ID SSO" );
                    expect( doc.select( '[data-testid="login-sso-mock"]' ).attr( "value" ) ).toBe( "mock" );
                    expect( doc.select( "##login-form [data-login-sso-form]" ).len() ).toBe( 0, "forms cannot nest" );
                    expect( doc.select( "[data-login-sso-form]" ).attr( "action" ) ).toInclude( "/login/sso/start/" );
                    expect( doc.select( "[data-login-sso-form]" ).attr( "method" ) ).toBe( "post" );
                } );

                it( "carries the return target in the button form", function() {
                    var event = get( route = "/login/", params = { "target" : "/admin/" }, renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );

                    expect( doc.select( '[data-login-sso-form] input[name="target"]' ).attr( "value" ) ).toBe( "/admin/" );
                } );

                it( "renders no buttons when single sign-on is off", function() {
                    settings.sso.provider = "";
                    var event = get( route = "/login/", renderResults = true );

                    expect( parseHtml( event.getRenderedContent() ).select( '[data-testid="login-sso"]' ).len() ).toBe( 0 );
                } );

                it( "still renders the password form when the provider's list fails", function() {
                    provider.setFailingList( true );
                    var event = get( route = "/login/", renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );

                    expect( doc.select( '[data-testid="login-sso"]' ).len() ).toBe( 0 );
                    expect( doc.select( '[data-testid="login-form"]' ).len() ).toBe( 1 );
                } );

            } );

            describe( "start", function() {

                it( "sends the browser to the identity provider and keeps the sign-in in the session", function() {
                    var started = startSignIn( "/admin/" );

                    expect( started.event.getValue( "relocate_URL", "" ) ).toInclude( "https://idp.example.test/authorize" );
                    expect( started.event.getValue( "relocate_URL", "" ) ).toInclude( "state=" & started.pending.state );
                    expect( started.pending.providerId ).toBe( "mock" );
                    expect( started.pending.target ).toBe( "/admin/" );
                    expect( reFind( "^[A-Za-z0-9_-]{43}$", started.pending.state ) ).toBe( 1 );
                } );

                it( "gives the provider an absolute callback URL and the target never leaves the server", function() {
                    var started = startSignIn( "/admin/" );
                    var context = provider.getContextLog()[ 1 ].context;

                    expect( context.callbackUrl ).toMatch( "^https?://[^/]+/.*login/sso/callback/$" );
                    expect( started.pending.callbackUrl ).toBe( context.callbackUrl );
                    expect( started.event.getValue( "relocate_URL", "" ) ).notToInclude( "admin" );
                } );

                it( "replaces an unsafe target with the default", function() {
                    var started = startSignIn( "//evil.example.com/" );

                    expect( started.pending.target ).notToInclude( "evil" );
                } );

                it( "COUNTS an unknown provider as a failed attempt and stores nothing", function() {
                    var failuresBefore = countFailedAttempts();

                    var event = post( route = START_URL, params = { "provider" : "myspace" } );

                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                    expect( event.getValue( "relocate_URL", "" ) ).toBe( "" );
                    expect( getInstance( "SessionStorage@cbauth" ).get( "login__pendingSso", {} ) ).toBeEmpty();
                } );

                it( "does NOT count a broken provider against the IP", function() {
                    provider.setFailingStart( true );
                    var failuresBefore = countFailedAttempts();

                    var event = post( route = START_URL, params = { "provider" : "mock" } );

                    expect( countFailedAttempts() ).toBe( failuresBefore );
                    expect( event.getValue( "relocate_URL", "" ) ).toBe( "" );
                } );

                it( "answers 405 to a GET", function() {
                    expect( get( route = START_URL, params = { "provider" : "mock" } ).getStatusCode() ).toBe( "405" );
                } );

                it( "sends 404 when single sign-on is off", function() {
                    settings.sso.provider = "";

                    expect( post( route = START_URL, params = { "provider" : "mock" } ).getStatusCode() ).toBe( "404" );
                    expect( get( route = CALLBACK_URL ).getStatusCode() ).toBe( "404" );
                } );

                it( "sends 404 for unknown sub-paths", function() {
                    expect( get( route = "/login/sso/start/extra/" ).getStatusCode() ).toBe( "404" );
                    expect( get( route = "/login/sso/callback/extra/" ).getStatusCode() ).toBe( "404" );
                } );

            } );

            describe( "callback", function() {

                it( "logs the user in and relocates to the target", function() {
                    startSignIn( "/admin/" );

                    var event = returnFromProvider( "good" );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( auth.getUserId() ).toBe( 1 );
                    expect( event.getValue( "relocate_URI", event.getValue( "relocate_event", "" ) ) ).toInclude( "admin" );
                } );

                it( "records a successful attempt and no failure", function() {
                    startSignIn();
                    var failuresBefore = countFailedAttempts();

                    returnFromProvider( "good" );

                    expect( countFailedAttempts() ).toBe( failuresBefore );
                } );

                it( "hands the provider the stored callback URL and flow", function() {
                    var started = startSignIn();

                    returnFromProvider( "good" );

                    var finish = provider.getContextLog()[ 2 ];
                    expect( finish.method ).toBe( "finish" );
                    expect( finish.providerId ).toBe( "mock" );
                    expect( finish.context.callbackUrl ).toBe( started.pending.callbackUrl );
                    expect( finish.context.flow ).toBe( started.pending.flow );
                } );

                it( "COUNTS a refused account as a failed attempt and does not log in", function() {
                    startSignIn();
                    var failuresBefore = countFailedAttempts();

                    var event = returnFromProvider( "unknown" );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                    expect( event.getValue( "relocate_event", "" ) ).notToInclude( "sso" );
                } );

                it( "COUNTS a state that does not match, and never asks the provider", function() {
                    startSignIn();
                    var failuresBefore = countFailedAttempts();

                    returnFromProvider( code = "good", state = "forged-state-value" );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                    expect( provider.getContextLog().len() ).toBe( 1, "only start() was called" );
                } );

                it( "matches the state case-sensitively", function() {
                    var started = startSignIn();

                    returnFromProvider( code = "good", state = uCase( started.pending.state ) );

                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "refuses a replayed callback", function() {
                    var started = startSignIn();
                    returnFromProvider( "good" );
                    auth.logout();
                    setup();

                    returnFromProvider( code = "good", state = started.pending.state );

                    expect( auth.isLoggedIn() ).toBeFalse( "a callback is single use" );
                } );

                it( "refuses an expired sign-in", function() {
                    var started = startSignIn();
                    var storage = getInstance( "SessionStorage@cbauth" );
                    var pending = storage.get( "login__pendingSso" );
                    pending.expiresAt = 1;
                    storage.set( "login__pendingSso", pending );

                    returnFromProvider( code = "good", state = started.pending.state );

                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "refuses a callback with no sign-in in progress", function() {
                    var failuresBefore = countFailedAttempts();

                    returnFromProvider( code = "good", state = "" );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                } );

                it( "COUNTS a cancelled sign-in (an `error` from the identity provider)", function() {
                    var started = startSignIn();
                    var failuresBefore = countFailedAttempts();

                    get( route = CALLBACK_URL, params = { "error" : "access_denied", "state" : started.pending.state } );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                } );

                it( "refuses an answer that is not a user", function() {
                    startSignIn();
                    var failuresBefore = countFailedAttempts();

                    returnFromProvider( "garbage" );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                } );

                it( "does NOT count an identity provider outage, or a provider bug, against the IP", function() {
                    var failuresBefore = countFailedAttempts();

                    startSignIn();
                    returnFromProvider( "outage" );
                    startSignIn();
                    returnFromProvider( "explode" );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore );
                } );

                it( "refuses a user the host denies", function() {
                    var user = getInstance( "UserService" ).retrieveUserById( 1 );
                    user.setAuthenticationAllowed( false );

                    try {
                        startSignIn();
                        var event = returnFromProvider( "good" );

                        expect( auth.isLoggedIn() ).toBeFalse();
                        expect( event.getValue( "relocate_event", event.getValue( "relocate_URI", "" ) ) ).notToBeEmpty();
                    } finally {
                        // The harness user service is a singleton holding live User objects.
                        user.setAuthenticationAllowed( true );
                    }
                } );

                it( "hands a user with two-factor to the code page, keeping the target", function() {
                    startSignIn( "/admin/" );

                    var event = returnFromProvider( "twofactor" );

                    expect( auth.isLoggedIn() ).toBeFalse( "nobody is logged in before the code" );
                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "two-factor" );
                    var pending = service.getPendingTwoFactor();
                    expect( pending.via ).toBe( "sso" );
                    expect( pending.target ).toBe( "/admin/" );
                    expect( pending.rememberMe ).toBeFalse();
                    expect( twoFactor.getContextLog()[ 1 ].via ).toBe( "sso" );
                } );

                it( "takes a user who must set up two-factor through set-up to the target, via sso", function() {
                    // User 3 without 2FA, required to set it up, with no proof code asked.
                    twoFactor.setEnrolledUsernames( [] );
                    twoFactor.setMustEnrolUsernames( [ "twofactor@domain.com" ] );
                    twoFactor.setProofMethods( [] );

                    try {
                        startSignIn( "/admin/" );
                        returnFromProvider( "twofactor" );
                        setup();

                        expect( auth.isLoggedIn() ).toBeFalse( "nobody is logged in before set-up" );
                        var enrolment = service.getPendingEnrolment();
                        expect( enrolment ).notToBeEmpty();
                        expect( enrolment.via ).toBe( "sso" );

                        twoFactor.enrol( "twofactor@domain.com" );
                        var event = post( route = "/login/two-factor/finish/", params = { "enrolmentId" : enrolment.enrolmentId } );

                        expect( auth.isLoggedIn() ).toBeTrue();
                        expect( auth.getUserId() ).toBe( 3 );
                        expect( event.getValue( "relocate_URI", "" ) ).toBe( "/admin/" );
                        expect( twoFactor.getContextLog().filter( function( item ) {
                            return item.via != "sso";
                        } ) ).toBeEmpty( "every provider call is told the way in was sso" );
                    } finally {
                        service.clearPendingTwoFactor();
                        twoFactor.reset();
                    }
                } );

                it( "does NOT count a broken two-factor provider, and never skips the step", function() {
                    twoFactor.setFailing( true );
                    startSignIn();
                    var failuresBefore = countFailedAttempts();

                    returnFromProvider( "twofactor" );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore );
                } );

                it( "keeps a blocked IP out", function() {
                    startSignIn();
                    service.blockIp( service.getIpAddress() );

                    var event = returnFromProvider( "good" );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( event.getPrivateCollection() ).toHaveKey( "blocked" );
                } );

                it( "leaves a logged-in visitor alone and drops the pending sign-in", function() {
                    var user = duplicate( variables.VALID_USERS[ 2 ] );
                    startSignIn();
                    post( route = "/login/", params = { username = user.emailAddress, password = user.password } );
                    setup();

                    returnFromProvider( "good" );

                    expect( auth.getUserId() ).toBe( 2, "the session was not replaced" );
                    expect( getInstance( "SessionStorage@cbauth" ).get( "login__pendingSso", {} ) ).toBeEmpty();
                } );

            } );

        } );

    }

}
