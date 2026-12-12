/**
 * TwoFactorSetupTest
 *
 * The built-in set-up page of required set-up at login (/login/two-factor/setup/),
 * end to end. The harness normally uses its own page (`twoFactor.enrolment.event`),
 * so every spec here switches to the built-in one (`enabled` true, `event` empty)
 * and puts the settings back afterwards.
 *
 * `MockTwoFactorProvider@cblogin` offers an authenticator app ("totp", a scan step)
 * and a text message ("sms", a phone method). Its set-up code is "123456" and a
 * confirmed set-up returns four recovery codes.
 */
component extends="tests.resources.BaseIntegrationSpec" appMapping="root" {

    // The harness user with no 2FA yet, named in the mock's mustEnrolUsernames below.
    variables.ENROL_USER = { id: 4, emailAddress: "enrol@domain.com", password: "enrolPassword" };

    variables.SETUP_URL   = "/login/two-factor/setup/";
    variables.START_URL   = "/login/two-factor/setup/start/";
    variables.CONFIRM_URL = "/login/two-factor/setup/confirm/";
    variables.RESEND_URL  = "/login/two-factor/setup/resend/";
    variables.FINISH_URL  = "/login/two-factor/finish/";
    variables.STEP_KEY    = "login__twoFactorSetupStep";
    variables.PENDING_KEY = "login__pendingTwoFactor";

    function beforeAll() {
        super.beforeAll();
        setup();
    }

    /**
     * Posts the must-enrol user's password and the proof code, then starts a fresh
     * request. Returns the relocation the proof code produced.
     */
    private any function passProof() {
        post( route = "/login/", params = { username : variables.ENROL_USER.emailAddress, password : variables.ENROL_USER.password } );
        setup();
        var event = post( route = "/login/two-factor/", params = { code : variables.provider.getValidCode() } );
        setup();
        return event;
    }

    /**
     * Takes the must-enrol user to the set-up page and returns its enrolmentId.
     */
    private string function reachSetUp() {
        passProof();
        var enrolment = variables.service.getPendingEnrolment();
        return enrolment.isEmpty() ? "" : enrolment.enrolmentId;
    }

    /**
     * Renders the set-up page and returns it parsed.
     */
    private any function renderSetUp() {
        var event = get( route = variables.SETUP_URL, renderResults = true );
        setup();
        return parseHtml( event.getRenderedContent() );
    }

    /**
     * Runs `body` and returns the data of every onLoginAttempt announced meanwhile.
     *
     * @body A closure that makes the requests.
     */
    private array function recordAttempts( required any body ) {
        var seen               = { "list" : [] };
        var interceptorService = getController().getInterceptorService();
        var listener           = function( event, data, buffer ) {
            seen.list.append( duplicate( arguments.data ) );
        };
        interceptorService.listen( listener, "onLoginAttempt" );
        try {
            arguments.body();
        } finally {
            interceptorService.unlisten( listener, "onLoginAttempt" );
        }
        return seen.list;
    }

    function run() {

        describe( "The built-in two-factor set-up page", function() {

            beforeEach( function( currentSpec ) {
                variables.auth     = getInstance( "authenticationService@cbauth" );
                variables.service  = getInstance( "LoginService@cblogin" );
                variables.storage  = getInstance( "SessionStorage@cbauth" );
                variables.settings = getInstance( "coldbox:moduleSettings:cblogin" );
                variables.provider = getInstance( "MockTwoFactorProvider@cblogin" ).reset();
                provider.setMustEnrolUsernames( [ variables.ENROL_USER.emailAddress ] );

                variables.prior = duplicate( settings.twoFactor );
                settings.twoFactor.enrolment.event   = "";
                settings.twoFactor.enrolment.enabled = true;

                auth.logout();
                service.clearPendingTwoFactor();
                service.forgetMe();
                setup();
            } );

            afterEach( function( currentSpec ) {
                var moduleSettings = getInstance( "coldbox:moduleSettings:cblogin" );
                moduleSettings.twoFactor.provider          = variables.prior.provider;
                moduleSettings.twoFactor.enrolment.event   = variables.prior.enrolment.event;
                moduleSettings.twoFactor.enrolment.enabled = variables.prior.enrolment.enabled;
                getInstance( "authenticationService@cbauth" ).logout();
                getInstance( "LoginService@cblogin" ).clearPendingTwoFactor();
                getInstance( "LoginService@cblogin" ).forgetMe();
                getInstance( "MockTwoFactorProvider@cblogin" ).reset();
            } );

            given( "A user who must set up 2FA", function() {

                it( "goes password, proof code, set-up page, scan, confirm, recovery codes, finish: logged in at the very end", function() {
                    var event = passProof();
                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "two-factor.setup", "the proof code leads to the built-in page" );
                    expect( auth.isLoggedIn() ).toBeFalse();

                    var enrolmentId = service.getPendingEnrolment().enrolmentId;

                    // The method picker: recommended first, the rest under "Use a different method".
                    var doc = renderSetUp();
                    expect( doc.select( '[data-testid="setup-page"]' ).attr( "data-setup-screen" ) ).toBe( "pick" );
                    expect( doc.select( '[data-testid="setup-why"]' ).len() ).toBe( 1 );
                    expect( doc.select( '[data-testid="setup-pick-form"] input[name="methodId"]' ).first().attr( "value" ) ).toBe( "totp" );
                    expect( doc.select( '[data-testid="setup-pick-form"] input[name="enrolmentId"]' ).attr( "value" ) ).toBe( enrolmentId );
                    expect( doc.select( '[data-testid="setup-expiry"]' ).text() ).toInclude( "minutes" );
                    expect( doc.select( '[data-testid="setup-logout-form"]' ).attr( "action" ) ).toInclude( "/login/logout/" );
                    expect( doc.select( "script[data-login-mode-boot]" ).len() ).toBe( 1, "the login layout" );

                    // Scan step.
                    event = post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "totp" } );
                    setup();
                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "two-factor.setup" );

                    doc = renderSetUp();
                    var qr = doc.select( '[data-testid="setup-qr"]' ).attr( "data-login-qr" );
                    expect( qr ).toInclude( "otpauth://totp/" );
                    expect( doc.select( '[data-testid="setup-secret"]' ).text() ).toBe( "JBSWY3DPEHPK3PXP" );

                    // A wrong code shows the same QR code, without starting again.
                    post( route = CONFIRM_URL, params = { enrolmentId : enrolmentId, code : "000000" } );
                    setup();
                    doc = renderSetUp();
                    expect( doc.select( '[data-testid="setup-qr"]' ).attr( "data-login-qr" ) ).toBe( qr );
                    expect( provider.getEnrolmentLog() ).toHaveLength( 1, "the provider was asked for one secret only" );
                    expect( auth.isLoggedIn() ).toBeFalse();

                    // The right code: the recovery codes, straight from this response.
                    event = post( route = CONFIRM_URL, params = { enrolmentId : enrolmentId, code : "123 456" }, renderResults = true );
                    doc = parseHtml( event.getRenderedContent() );
                    setup();
                    expect( doc.select( '[data-testid="setup-recovery-codes"] li' ).len() ).toBe( 4 );
                    expect( doc.select( '[data-testid="setup-finish-form"]' ).attr( "action" ) ).toInclude( FINISH_URL );
                    expect( doc.select( '[data-testid="setup-finish-form"] input[name="enrolmentId"]' ).attr( "value" ) ).toBe( enrolmentId );
                    expect( doc.select( '[data-testid="setup-saved"]' ).hasAttr( "required" ) ).toBeTrue();
                    expect( storage.exists( STEP_KEY ) ).toBeFalse( "recovery codes and the step are never kept" );
                    expect( auth.isLoggedIn() ).toBeFalse( "nobody is logged in before Continue" );

                    // Continue.
                    var result   = {};
                    var attempts = recordAttempts( function() {
                        result.event = post( route = FINISH_URL, params = { enrolmentId : enrolmentId } );
                    } );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( auth.getUserId() ).toBe( variables.ENROL_USER.id );
                    expect( attempts ).toHaveLength( 1 );
                    expect( attempts[ 1 ].message ).toBe( "Login Successful (two-factor set up)" );
                } );

                it( "ends the login straight after the confirm when there are no recovery codes", function() {
                    provider.setRecoveryCodes( [] );
                    var enrolmentId = reachSetUp();
                    post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "totp" } );
                    setup();

                    post( route = CONFIRM_URL, params = { enrolmentId : enrolmentId, code : provider.getValidCode() } );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( auth.getUserId() ).toBe( variables.ENROL_USER.id );
                } );

                it( "asks for a phone number first, shows the provider's refusal, then sends and resends a code", function() {
                    var enrolmentId = reachSetUp();

                    var event = post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "sms" }, renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );
                    setup();
                    expect( doc.select( '[data-testid="setup-destination-form"] input[name="destination"]' ).len() ).toBe( 1 );
                    expect( provider.getEnrolmentLog() ).toBeEmpty( "nothing is sent before a number is given" );

                    event = post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "sms", destination : "call me" }, renderResults = true );
                    doc   = parseHtml( event.getRenderedContent() );
                    setup();
                    expect( doc.select( '[data-testid="setup-destination-form"]' ).len() ).toBe( 1 );
                    expect( doc.text() ).toInclude( "Enter a phone number with its country code" );
                    expect( storage.exists( STEP_KEY ) ).toBeFalse();

                    post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "sms", destination : "+1 555 010 0199" } );
                    setup();
                    doc = renderSetUp();
                    expect( doc.select( '[data-testid="setup-destination"]' ).text() ).toInclude( "•••• 99" );
                    expect( doc.text() ).notToInclude( "555 010", "only the masked number is shown" );
                    expect( doc.select( '[data-testid="setup-resend"]' ).len() ).toBe( 1 );

                    post( route = RESEND_URL, params = { enrolmentId : enrolmentId } );
                    setup();
                    var log = provider.getEnrolmentLog();
                    expect( log ).toHaveLength( 3 );
                    expect( log[ 3 ].destination ).toBe( "+1 555 010 0199", "the resend uses the number the user typed" );
                } );

                it( "refuses a method the provider did not list", function() {
                    var enrolmentId = reachSetUp();

                    post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "carrier-pigeon" } );

                    expect( provider.getEnrolmentLog() ).toBeEmpty();
                    expect( storage.exists( STEP_KEY ) ).toBeFalse();
                } );

                it( "goes back to the picker with ""Use a different method""", function() {
                    var enrolmentId = reachSetUp();
                    post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "totp" } );
                    setup();
                    expect( storage.exists( STEP_KEY ) ).toBeTrue();

                    post( route = START_URL, params = { enrolmentId : enrolmentId } );
                    setup();

                    expect( storage.exists( STEP_KEY ) ).toBeFalse();
                    expect( renderSetUp().select( '[data-testid="setup-page"]' ).attr( "data-setup-screen" ) ).toBe( "pick" );
                } );

                it( "sends Cache-Control: no-store on the page and on each post", function() {
                    var enrolmentId = reachSetUp();

                    var event = get( route = SETUP_URL, renderResults = true );
                    expect( event.getResponseHeaders()[ "Cache-Control" ] ).toBe( "no-store" );
                    setup();

                    event = post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "sms" }, renderResults = true );
                    expect( event.getResponseHeaders()[ "Cache-Control" ] ).toBe( "no-store" );
                } );

                it( "answers 405 to a GET on start, confirm and resend", function() {
                    reachSetUp();

                    expect( get( route = START_URL ).getStatusCode() ).toBe( "405" );
                    setup();
                    expect( get( route = CONFIRM_URL ).getStatusCode() ).toBe( "405" );
                    setup();
                    expect( get( route = RESEND_URL ).getStatusCode() ).toBe( "405" );
                } );

            } );

            given( "A wrong, stale or missing enrolmentId", function() {

                it( "times out a post with a wrong or missing id, and leaves the real set-up alone", function() {
                    reachSetUp();

                    var event = post( route = START_URL, params = { enrolmentId : "not-the-id", methodId : "totp" } );
                    setup();
                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );
                    expect( provider.getEnrolmentLog() ).toBeEmpty();

                    event = post( route = START_URL, params = { methodId : "totp" } );
                    setup();
                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                    expect( service.getPendingEnrolment() ).notToBeEmpty();
                } );

                it( "keeps a second tab's new login from being confirmed by the first tab", function() {
                    var firstId = reachSetUp();
                    post( route = START_URL, params = { enrolmentId : firstId, methodId : "totp" } );
                    setup();

                    // The password and proof again, in another tab: a new pending login and id.
                    var secondId = reachSetUp();
                    expect( secondId ).notToBe( firstId );
                    expect( storage.exists( STEP_KEY ) ).toBeFalse( "a new login drops the old step" );

                    var event = post( route = CONFIRM_URL, params = { enrolmentId : firstId, code : provider.getValidCode() } );
                    setup();

                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );
                    expect( provider.getEnrolledUsernames().findNoCase( variables.ENROL_USER.emailAddress ) ).toBe( 0 );
                    expect( service.getPendingEnrolment( secondId ) ).notToBeEmpty( "the second tab carries on" );
                } );

                it( "sends a login still owed its code to the code page", function() {
                    post( route = "/login/", params = { username : variables.ENROL_USER.emailAddress, password : variables.ENROL_USER.password } );
                    setup();

                    var event = get( route = SETUP_URL );

                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login.two-factor." );
                } );

                it( "sends a visitor with nothing to set up to the login form", function() {
                    var event = get( route = SETUP_URL );

                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );
                } );

            } );

            given( "The life of the held step", function() {

                it( "ends with an expired sign-in", function() {
                    var enrolmentId = reachSetUp();
                    post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "totp" } );
                    setup();

                    var pending = storage.get( PENDING_KEY );
                    pending.expiresAt = 1;
                    storage.set( PENDING_KEY, pending );

                    var event = get( route = SETUP_URL );
                    setup();

                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );
                    expect( storage.exists( STEP_KEY ) ).toBeFalse();
                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "ends on logout (""Use a different account"")", function() {
                    var enrolmentId = reachSetUp();
                    post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "totp" } );
                    setup();
                    expect( storage.exists( STEP_KEY ) ).toBeTrue();

                    post( route = "/login/logout/" );

                    expect( storage.exists( STEP_KEY ) ).toBeFalse();
                    expect( service.getPendingTwoFactor() ).toBeEmpty();
                } );

                it( "ends with the login", function() {
                    var enrolmentId = reachSetUp();
                    post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "totp" } );
                    setup();
                    provider.enrol( variables.ENROL_USER.emailAddress );

                    post( route = FINISH_URL, params = { enrolmentId : enrolmentId } );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( storage.exists( STEP_KEY ) ).toBeFalse();
                } );

                it( "is cleared, not used, once someone is logged in", function() {
                    reachSetUp();
                    post( route = "/login/", params = { username : variables.VALID_USERS[ 1 ].emailAddress, password : variables.VALID_USERS[ 1 ].password } );
                    setup();

                    get( route = SETUP_URL );

                    expect( service.getPendingTwoFactor() ).toBeEmpty();
                    expect( auth.getUserId() ).toBe( variables.VALID_USERS[ 1 ].id );
                } );

            } );

            given( "A blocked IP", function() {

                it( "never reaches the page or the provider", function() {
                    var enrolmentId = reachSetUp();
                    service.blockIp( service.getIpAddress() );

                    var event = post( route = START_URL, params = { enrolmentId : enrolmentId, methodId : "totp" } );

                    expect( event.getPrivateCollection() ).toHaveKey( "blocked" );
                    expect( provider.getEnrolmentLog() ).toBeEmpty();
                } );

            } );

            given( "Which set-up page is used", function() {

                it( "uses the host's page whenever twoFactor.enrolment.event is set, and the built-in page answers 404", function() {
                    settings.twoFactor.enrolment.event = "enrol.index";

                    var event = passProof();

                    expect( event.getValue( "relocate_event", "" ) ).toBe( "enrol.index" );
                    expect( get( route = SETUP_URL ).getStatusCode() ).toBe( "404" );
                } );

                it( "answers 404 when required set-up is off", function() {
                    settings.twoFactor.enrolment.enabled = false;

                    expect( get( route = SETUP_URL ).getStatusCode() ).toBe( "404" );
                } );

                it( "keeps set-up OFF, and logins working, when the provider lacks the step methods", function() {
                    settings.twoFactor.provider = "StepslessTwoFactorProvider";

                    expect( service.auditTwoFactorEnrolment() ).toBe( "", "the boot audit reports set-up off" );
                    expect( service.hasTwoFactorEnrolment() ).toBeFalse();

                    passProof();

                    expect( auth.isLoggedIn() ).toBeTrue( "the proof code ends the login, as with set-up off" );
                    expect( get( route = SETUP_URL ).getStatusCode() ).toBe( "404" );
                } );

            } );

        } );

    }

}
