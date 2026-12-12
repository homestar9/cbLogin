/**
 * TwoFactorTest
 *
 * The second login step, end to end: a correct password for a user with
 * two-factor authentication must NOT log anyone in until a code is accepted.
 *
 * The harness wires `MockTwoFactorProvider@cblogin`, which enrolls only
 * `twofactor@domain.com` and accepts the code "123456".
 */
component extends="tests.resources.BaseIntegrationSpec" appMapping="root" {

    property name="qb" inject="provider:QueryBuilder@qb";

    function beforeAll() {
        super.beforeAll();
        setup();
    }

    /**
     * Posts the 2FA user's correct password, then starts a fresh request.
     *
     * @extra Extra form fields, for example `{ rememberMe: true }`.
     */
    private any function submitPassword( struct extra = {} ) {
        var params = {
            username = variables.TWO_FACTOR_USER.emailAddress,
            password = variables.TWO_FACTOR_USER.password
        };
        structAppend( params, arguments.extra );
        var event = post( route = "/login/", params = params );
        setup();
        return event;
    }

    /**
     * Counts every audit row (success or failure) for the 2FA user.
     */
    private numeric function countUserRows() {
        return qb.from( "loginAttempt" ).where( "username", variables.TWO_FACTOR_USER.emailAddress ).count();
    }

    // The harness user with no 2FA yet. The required set-up specs name it in the
    // mock's mustEnrolUsernames.
    variables.ENROL_USER = { id: 4, emailAddress: "enrol@domain.com", password: "enrolPassword" };

    /**
     * Posts the must-enrol user's correct password, then starts a fresh request.
     *
     * @extra Extra form fields, for example `{ rememberMe: true }`.
     */
    private any function submitEnrolPassword( struct extra = {} ) {
        var params = {
            username = variables.ENROL_USER.emailAddress,
            password = variables.ENROL_USER.password
        };
        structAppend( params, arguments.extra );
        var event = post( route = "/login/", params = params );
        setup();
        return event;
    }

    /**
     * Takes the must-enrol user through the password and the proof code to the
     * set-up page, and returns the enrolmentId the page would be drawn with.
     *
     * @extra Extra password form fields.
     */
    private string function reachEnrolStage( struct extra = {} ) {
        submitEnrolPassword( arguments.extra );
        post( route = "/login/two-factor/", params = { code : getInstance( "MockTwoFactorProvider@cblogin" ).getValidCode() } );
        setup();
        var enrolment = getInstance( "LoginService@cblogin" ).getPendingEnrolment();
        return enrolment.isEmpty() ? "" : enrolment.enrolmentId;
    }

    /**
     * Counts every audit row (success or failure) for the must-enrol user.
     */
    private numeric function countEnrolUserRows() {
        return qb.from( "loginAttempt" ).where( "username", variables.ENROL_USER.emailAddress ).count();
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

        var loginUrl = "/login/";
        var codeUrl  = "/login/two-factor/";
        var sendUrl  = "/login/two-factor/send/";

        describe( "Two-factor login", function() {

            beforeEach( function( currentSpec ) {
                variables.auth     = getInstance( "authenticationService@cbauth" );
                variables.service  = getInstance( "LoginService@cblogin" );
                variables.provider = getInstance( "MockTwoFactorProvider@cblogin" ).reset();

                // Session state survives between specs, so clear it by hand.
                auth.logout();
                service.clearPendingTwoFactor();
                service.forgetMe();
                setup();
            } );

            afterEach( function( currentSpec ) {
                getInstance( "authenticationService@cbauth" ).logout();
                getInstance( "LoginService@cblogin" ).clearPendingTwoFactor();
                getInstance( "MockTwoFactorProvider@cblogin" ).reset();
            } );

            given( "A correct password for a user with 2FA", function() {

                it( "does NOT log the user in", function() {
                    var event = submitPassword();

                    expect( auth.isLoggedIn() ).toBeFalse( "A correct password alone must never start a session for a 2FA user." );
                    expect( event.getPrivateValue( "success", false ) ).toBeFalse();
                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "two-factor" );
                    expect( service.getPendingTwoFactor() ).notToBeEmpty();
                } );

                it( "writes an audit row but NOT a failed attempt", function() {
                    var failuresBefore = countFailedAttempts();
                    var rowsBefore     = countUserRows();

                    submitPassword();

                    // An honest 2FA user must never be throttled for logging in.
                    expect( countFailedAttempts() ).toBe( failuresBefore );
                    expect( countUserRows() ).toBe( rowsBefore + 1, "the pending step should leave one audit row" );
                } );

                it( "keeps the password and the code out of the pending login", function() {
                    submitPassword();

                    var pending = service.getPendingTwoFactor();
                    expect( pending.userId ).toBe( variables.TWO_FACTOR_USER.id );
                    expect( pending.via ).toBe( "password" );
                    expect( serializeJSON( pending ) ).notToInclude( variables.TWO_FACTOR_USER.password );
                    expect( serializeJSON( pending ) ).notToInclude( provider.getValidCode() );
                } );

                it( "shows the code page", function() {
                    submitPassword();

                    var event = get( route = codeUrl, renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );

                    expect( event.getStatusCode() ).toBe( 200 );
                    expect( doc.select( '[data-testid="two-factor-form"]' ).len() ).toBe( 1 );
                    expect( doc.select( '##two-factor-form input[name="code"]' ).attr( "autocomplete" ) ).toBe( "one-time-code" );
                    expect( doc.select( '[data-testid="two-factor-prompt"]' ).text() ).toInclude( "authenticator" );
                    // The other method is offered; the current one (not delivered) has no resend.
                    expect( doc.select( '[data-testid="two-factor-switch"]' ).len() ).toBe( 1 );
                    expect( doc.select( '[data-testid="two-factor-resend"]' ).len() ).toBe( 0 );
                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

            } );

            given( "A pending login", function() {

                it( "logs the user in with the right code and sends them to their target", function() {
                    submitPassword( { target : "/admin/pages/" } );
                    var rowsBefore = countUserRows();

                    var event = post( route = codeUrl, params = { code : provider.getValidCode() } );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( auth.getUserId() ).toBe( variables.TWO_FACTOR_USER.id );
                    expect( event.getPrivateValue( "success", false ) ).toBeTrue();
                    expect( event.getValue( "relocate_URI", "" ) ).toBe( "/admin/pages/" );
                    expect( service.getPendingTwoFactor() ).toBeEmpty( "the pending login must be single use" );
                    expect( countUserRows() ).toBe( rowsBefore + 1, "the finished login should be audited" );
                } );

                it( "accepts a code typed with a space, the way authenticator apps show it", function() {
                    submitPassword();

                    post( route = codeUrl, params = { code : "123 456" } );

                    expect( auth.isLoggedIn() ).toBeTrue();
                } );

                it( "rejects a wrong code, counts a failed attempt, and stays on the code page", function() {
                    submitPassword();
                    var failuresBefore = countFailedAttempts();

                    var event = post( route = codeUrl, params = { code : "000000" }, renderResults = true );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1, "guessing must count toward the IP throttle" );
                    expect( service.getPendingTwoFactor() ).notToBeEmpty();
                    expect( event.getValue( "relocate_event", "" ) ).toBe( "" );
                    expect( parseHtml( event.getRenderedContent() ).select( '[data-testid="two-factor-form"]' ).len() ).toBe( 1 );
                } );

                it( "rejects an empty code without asking the provider to verify it", function() {
                    submitPassword();
                    var failuresBefore = countFailedAttempts();

                    post( route = codeUrl, params = { code : "   " } );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                } );

                it( "sets the remember-me cookie only AFTER the code is accepted", function() {
                    var remember = getInstance( "rememberMeService@rememberMe" );

                    submitPassword( { rememberMe : true } );
                    expect( remember.cookieExists() ).toBeFalse( "a password alone must not earn a remember-me cookie" );

                    post( route = codeUrl, params = { code : provider.getValidCode() } );
                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( remember.cookieExists() ).toBeTrue();

                    service.forgetMe();
                } );

                it( "does not log in a user that canAuthenticate() denies after the password step", function() {
                    submitPassword();
                    var user = getInstance( "UserService" ).retrieveUserByUsername( variables.TWO_FACTOR_USER.emailAddress );
                    user.setAuthenticationAllowed( false );

                    try {
                        post( route = codeUrl, params = { code : provider.getValidCode() } );

                        expect( auth.isLoggedIn() ).toBeFalse();
                        expect( service.getPendingTwoFactor() ).toBeEmpty();
                    } finally {
                        // The harness user service is a singleton holding live User objects.
                        user.setAuthenticationAllowed( true );
                    }
                } );

                it( "refuses the code when the provider breaks, without counting a failure", function() {
                    submitPassword();
                    var failuresBefore = countFailedAttempts();
                    provider.setFailing( true );

                    var event = post( route = codeUrl, params = { code : provider.getValidCode() } );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore, "an outage must not block honest users" );
                    expect( event.getValue( "relocate_event", "" ) ).notToInclude( "two-factor" );
                } );

                it( "expires", function() {
                    submitPassword();

                    // Rewind the stored expiry instead of waiting five minutes.
                    var storage = getInstance( "SessionStorage@cbauth" );
                    var pending = storage.get( "login__pendingTwoFactor" );
                    pending.expiresAt = 1;
                    storage.set( "login__pendingTwoFactor", pending );

                    var event = post( route = codeUrl, params = { code : provider.getValidCode() } );

                    expect( auth.isLoggedIn() ).toBeFalse( "an expired pending login must not be usable, even with the right code" );
                    expect( event.getValue( "relocate_event", "" ) ).notToBe( "" );
                    expect( storage.exists( "login__pendingTwoFactor" ) ).toBeFalse();
                } );

                it( "is replaced by a new password submit, never added to", function() {
                    submitPassword( { target : "/first/" } );
                    submitPassword( { target : "/second/" } );

                    expect( service.getPendingTwoFactor().target ).toBe( "/second/" );
                } );

            } );

            given( "Switching method and resending", function() {

                it( "switches to a delivered method and sends its code", function() {
                    submitPassword();
                    expect( provider.getSendLog() ).toBeEmpty( "the first method is an authenticator app: nothing to send" );

                    var event = post( route = sendUrl, params = { methodId : "email" } );
                    setup();

                    expect( provider.getSendLog() ).toHaveLength( 1 );
                    expect( provider.getSendLog()[ 1 ].methodId ).toBe( "email" );
                    expect( service.getPendingTwoFactor().methodId ).toBe( "email" );
                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "two-factor" );
                    expect( auth.isLoggedIn() ).toBeFalse();

                    // The delivered method now shows a resend button.
                    var doc = parseHtml( get( route = codeUrl, renderResults = true ).getRenderedContent() );
                    expect( doc.select( '[data-testid="two-factor-resend"]' ).len() ).toBe( 1 );
                } );

                it( "refuses a method the user does not have", function() {
                    submitPassword();

                    post( route = sendUrl, params = { methodId : "carrier-pigeon" } );

                    expect( provider.getSendLog() ).toBeEmpty();
                    expect( service.getPendingTwoFactor().methodId ).toBe( "totp" );
                } );

                it( "shows a message, and does not fail the login, when a code cannot be sent", function() {
                    submitPassword();
                    provider.setMaxSends( 0 );
                    var failuresBefore = countFailedAttempts();

                    post( route = sendUrl, params = { methodId : "email" } );
                    setup();

                    expect( service.getPendingTwoFactor().sendFailed ).toBeTrue();
                    expect( countFailedAttempts() ).toBe( failuresBefore );

                    var doc = parseHtml( get( route = codeUrl, renderResults = true ).getRenderedContent() );
                    expect( doc.select( '[data-testid="two-factor-send-failed"]' ).len() ).toBe( 1 );
                } );

                it( "sends the first code during the password step when the first method is delivered", function() {
                    provider.setMethods( [ { "id" : "email", "label" : "Email", "delivered" : true } ] );

                    submitPassword();

                    expect( provider.getSendLog() ).toHaveLength( 1 );
                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

            } );

            given( "No pending login", function() {

                it( "sends a visitor on the code page back to the login form", function() {
                    var event = get( route = codeUrl );

                    expect( event.getValue( "relocate_event", "" ) ).notToBe( "" );
                    expect( event.getValue( "relocate_event", "" ) ).notToInclude( "two-factor" );
                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "cannot be completed with a code alone", function() {
                    post( route = codeUrl, params = { code : provider.getValidCode() } );

                    expect( auth.isLoggedIn() ).toBeFalse( "the code page must be useless without a fresh correct password" );
                } );

                it( "does not send codes", function() {
                    post( route = sendUrl, params = { methodId : "email" } );

                    expect( provider.getSendLog() ).toBeEmpty();
                } );

            } );

            given( "A visitor who is already logged in", function() {

                it( "drops a stale pending login instead of switching accounts", function() {
                    // Leave a pending login for the 2FA user...
                    submitPassword();

                    // ...then log in as someone else in the same session.
                    post(
                        route  = loginUrl,
                        params = {
                            username = variables.VALID_USERS[ 1 ].emailAddress,
                            password = variables.VALID_USERS[ 1 ].password
                        }
                    );
                    setup();
                    expect( auth.getUserId() ).toBe( variables.VALID_USERS[ 1 ].id );

                    post( route = codeUrl, params = { code : provider.getValidCode() } );

                    expect( auth.getUserId() ).toBe( variables.VALID_USERS[ 1 ].id, "a pending login must never replace a live session" );
                    expect( service.getPendingTwoFactor() ).toBeEmpty();
                } );

            } );

            given( "A broken provider", function() {

                it( "refuses the login, even for a user without 2FA, and counts no failure", function() {
                    provider.setFailing( true );
                    var failuresBefore = countFailedAttempts();

                    var event = post(
                        route  = loginUrl,
                        params = {
                            username = variables.VALID_USERS[ 1 ].emailAddress,
                            password = variables.VALID_USERS[ 1 ].password
                        }
                    );

                    expect( auth.isLoggedIn() ).toBeFalse( "a broken provider must fail closed" );
                    expect( event.getPrivateValue( "success", false ) ).toBeFalse();
                    expect( countFailedAttempts() ).toBe( failuresBefore );
                } );

            } );

            given( "Users and requests that 2FA must not change", function() {

                it( "logs a user without 2FA straight in", function() {
                    post(
                        route  = loginUrl,
                        params = {
                            username = variables.VALID_USERS[ 1 ].emailAddress,
                            password = variables.VALID_USERS[ 1 ].password
                        }
                    );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( service.getPendingTwoFactor() ).toBeEmpty();
                } );

                it( "tells the provider the way in was a password", function() {
                    submitPassword();

                    expect( provider.getContextLog() ).notToBeEmpty();
                    expect( provider.getContextLog()[ 1 ].via ).toBe( "password" );
                } );

                it( "treats a wrong password for a 2FA user as an ordinary failed login", function() {
                    var failuresBefore = countFailedAttempts();

                    post(
                        route  = loginUrl,
                        params = {
                            username = variables.TWO_FACTOR_USER.emailAddress,
                            password = "wrongPassword"
                        }
                    );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( service.getPendingTwoFactor() ).toBeEmpty();
                    expect( countFailedAttempts() ).toBe( failuresBefore + 1 );
                } );

                it( "404s on extra path segments under the code page", function() {
                    expect( get( route = "/login/two-factor/extra/" ).getStatusCode() ).toBe( "404" );
                    setup();
                    expect( get( route = "/login/two-factor/send/extra/" ).getStatusCode() ).toBe( "404" );
                    setup();
                    expect( get( route = "/login/two-factor/finish/extra/" ).getStatusCode() ).toBe( "404" );
                } );

            } );

        } );

        // The harness sets twoFactor.enrolment.event = "enrol.index" (handlers/Enrol.cfc).
        // MockTwoFactorProvider@cblogin requires set-up of enrol@domain.com only when a
        // spec names it in mustEnrolUsernames, and offers it an emailed proof code first.
        describe( "Required two-factor set-up at login", function() {

            var finishUrl   = "/login/two-factor/finish/";
            var enrolEvent  = "enrol.index";
            var storageKey  = "login__pendingTwoFactor";

            beforeEach( function( currentSpec ) {
                variables.auth     = getInstance( "authenticationService@cbauth" );
                variables.service  = getInstance( "LoginService@cblogin" );
                variables.storage  = getInstance( "SessionStorage@cbauth" );
                variables.provider = getInstance( "MockTwoFactorProvider@cblogin" ).reset();
                provider.setMustEnrolUsernames( [ variables.ENROL_USER.emailAddress ] );

                auth.logout();
                service.clearPendingTwoFactor();
                service.forgetMe();
                setup();
            } );

            afterEach( function( currentSpec ) {
                getInstance( "authenticationService@cbauth" ).logout();
                getInstance( "LoginService@cblogin" ).clearPendingTwoFactor();
                getInstance( "LoginService@cblogin" ).forgetMe();
                getInstance( "MockTwoFactorProvider@cblogin" ).reset();
            } );

            given( "A user who must set up 2FA and has a proof method", function() {

                it( "asks for the proof code first, then sends the user to the set-up page, logged out throughout", function() {
                    var event = submitEnrolPassword();

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "two-factor" );
                    expect( service.getTwoFactorStage( service.getPendingTwoFactor() ) ).toBe( "code" );
                    expect( provider.getSendLog() ).toHaveLength( 1, "the proof code is emailed with the password step" );
                    expect( provider.getSendLog()[ 1 ].methodId ).toBe( "email-proof" );

                    var rowsBefore     = countEnrolUserRows();
                    var failuresBefore = countFailedAttempts();
                    var result         = {};
                    var attempts       = recordAttempts( function() {
                        result.event = post( route = codeUrl, params = { code : provider.getValidCode() } );
                    } );
                    event = result.event;
                    setup();

                    expect( auth.isLoggedIn() ).toBeFalse( "a proof code is not a login" );
                    expect( event.getValue( "relocate_event", "" ) ).toBe( enrolEvent );
                    expect( attempts ).toBeEmpty( "the proof code is neither a failed nor a finished login" );
                    expect( countEnrolUserRows() ).toBe( rowsBefore + 1, "the proof step leaves one audit row" );
                    expect( countFailedAttempts() ).toBe( failuresBefore );

                    var pending = service.getPendingTwoFactor();
                    expect( service.getTwoFactorStage( pending ) ).toBe( "enrol" );
                    expect( pending.enrolmentId ).notToBeEmpty();

                    var enrolment = service.getPendingEnrolment();
                    expect( enrolment.user.getUsername() ).toBe( variables.ENROL_USER.emailAddress );
                    expect( enrolment.via ).toBe( "password" );
                    expect( enrolment.verifiedMethodId ).toBe( "email-proof" );
                    expect( enrolment.enrolmentId ).toBe( pending.enrolmentId );
                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "gives the set-up stage its own, longer, fixed expiry", function() {
                    submitEnrolPassword();
                    var codeExpiry = service.getPendingTwoFactor().expiresAt;

                    post( route = codeUrl, params = { code : provider.getValidCode() } );
                    setup();

                    // 300 seconds for the code, 600 for set-up.
                    expect( service.getPendingTwoFactor().expiresAt ).toBeGT( codeExpiry + 200 );
                } );

                it( "forwards the code page to the set-up page once the code is done", function() {
                    reachEnrolStage();

                    var event = get( route = codeUrl );

                    expect( event.getValue( "relocate_event", "" ) ).toBe( enrolEvent );
                    expect( service.getPendingEnrolment() ).notToBeEmpty( "visiting the code page must not end the set-up" );
                } );

                it( "refuses the login when the provider cannot read the set-up status, counting no failure", function() {
                    submitEnrolPassword();
                    provider.setFailingEnrolment( true );
                    var failuresBefore = countFailedAttempts();

                    var event = post( route = codeUrl, params = { code : provider.getValidCode() } );

                    expect( auth.isLoggedIn() ).toBeFalse( "an unreadable status must never skip set-up" );
                    expect( service.getPendingTwoFactor() ).toBeEmpty();
                    expect( event.getValue( "relocate_event", "" ) ).notToInclude( "two-factor" );
                    expect( event.getValue( "relocate_event", "" ) ).notToBe( enrolEvent );
                    expect( countFailedAttempts() ).toBe( failuresBefore, "an outage must not block honest users" );
                } );

            } );

            given( "A user who must set up 2FA and is offered no proof method", function() {

                it( "skips the code page and goes straight to set-up", function() {
                    provider.setProofMethods( [] );

                    submitEnrolPassword();

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( provider.getSendLog() ).toBeEmpty( "no code is owed" );

                    var enrolment = service.getPendingEnrolment();
                    expect( enrolment ).notToBeEmpty();
                    expect( enrolment.verifiedMethodId ).toBe( "" );

                    // The password step lands on the code page, which hands over to set-up.
                    var event = get( route = codeUrl );
                    expect( event.getValue( "relocate_event", "" ) ).toBe( enrolEvent );
                } );

                it( "refuses the login at the password step when the provider cannot read the status", function() {
                    provider.setProofMethods( [] );
                    provider.setFailingEnrolment( true );
                    var failuresBefore = countFailedAttempts();

                    var event = submitEnrolPassword();

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( service.getPendingTwoFactor() ).toBeEmpty();
                    expect( event.getValue( "relocate_event", "" ) ).toBe( "" );
                    expect( countFailedAttempts() ).toBe( failuresBefore );
                } );

            } );

            given( "Finishing the set-up", function() {

                it( "logs the user in and sends them to their target once a method is set up", function() {
                    var enrolmentId = reachEnrolStage( { target : "/admin/pages/" } );
                    provider.enrol( variables.ENROL_USER.emailAddress );

                    var result   = {};
                    var attempts = recordAttempts( function() {
                        result.event = post( route = finishUrl, params = { enrolmentId : enrolmentId } );
                    } );
                    var event = result.event;

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( auth.getUserId() ).toBe( variables.ENROL_USER.id );
                    expect( event.getValue( "relocate_URI", "" ) ).toBe( "/admin/pages/" );
                    expect( service.getPendingTwoFactor() ).toBeEmpty( "the pending login must be single use" );
                    expect( attempts ).toHaveLength( 1 );
                    expect( attempts[ 1 ].success ).toBeTrue();
                    expect( attempts[ 1 ].username ).toBe( variables.ENROL_USER.emailAddress );
                    expect( attempts[ 1 ].message ).toBe( "Login Successful (two-factor set up)" );
                } );

                it( "keeps the remember-me choice to the end", function() {
                    var remember    = getInstance( "rememberMeService@rememberMe" );
                    var enrolmentId = reachEnrolStage( { rememberMe : true } );

                    expect( remember.cookieExists() ).toBeFalse( "nothing is remembered before the login ends" );

                    provider.enrol( variables.ENROL_USER.emailAddress );
                    post( route = finishUrl, params = { enrolmentId : enrolmentId } );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( remember.cookieExists() ).toBeTrue();
                } );

                it( "refuses while set-up is not done, keeps the pending login and goes back to the set-up page", function() {
                    var enrolmentId = reachEnrolStage();
                    var rowsBefore  = countEnrolUserRows();

                    var result   = {};
                    var attempts = recordAttempts( function() {
                        result.event = post( route = finishUrl, params = { enrolmentId : enrolmentId } );
                    } );
                    var event = result.event;
                    setup();

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( event.getValue( "relocate_event", "" ) ).toBe( enrolEvent );
                    expect( attempts ).toBeEmpty( "a refusal here is audited, not announced" );
                    expect( countEnrolUserRows() ).toBe( rowsBefore + 1 );
                    expect( service.getPendingEnrolment( enrolmentId ) ).notToBeEmpty();
                } );

                it( "refuses a wrong enrolmentId and sends the visitor to the login form", function() {
                    reachEnrolStage();
                    provider.enrol( variables.ENROL_USER.emailAddress );

                    var event = post( route = finishUrl, params = { enrolmentId : "not-the-id" } );
                    setup();

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( event.getValue( "relocate_event", "" ) ).notToBe( "" );
                    expect( event.getValue( "relocate_event", "" ) ).notToBe( enrolEvent );
                    expect( service.getPendingEnrolment() ).notToBeEmpty( "a wrong id does not end the real set-up" );
                } );

                it( "refuses a missing enrolmentId", function() {
                    reachEnrolStage();
                    provider.enrol( variables.ENROL_USER.emailAddress );

                    post( route = finishUrl );

                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "refuses a different-case enrolmentId (the id is case-sensitive)", function() {
                    var enrolmentId = reachEnrolStage();
                    provider.enrol( variables.ENROL_USER.emailAddress );
                    var swapped = reReplace( enrolmentId, "[a-z]", "Z", "one" ) == enrolmentId
                        ? reReplace( enrolmentId, "[A-Z]", "z", "one" )
                        : reReplace( enrolmentId, "[a-z]", "Z", "one" );

                    post( route = finishUrl, params = { enrolmentId : swapped } );

                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "answers 405 to a GET", function() {
                    var enrolmentId = reachEnrolStage();
                    provider.enrol( variables.ENROL_USER.emailAddress );

                    var event = get( route = finishUrl, params = { enrolmentId : enrolmentId } );

                    expect( event.getStatusCode() ).toBe( "405" );
                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "does nothing without a pending login", function() {
                    var event = post( route = finishUrl, params = { enrolmentId : "anything" } );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( event.getValue( "relocate_event", "" ) ).notToBe( "" );
                    expect( event.getValue( "relocate_event", "" ) ).notToBe( enrolEvent );
                } );

                it( "does not finish a login still waiting on its code", function() {
                    submitEnrolPassword();
                    provider.enrol( variables.ENROL_USER.emailAddress );

                    post( route = finishUrl, params = { enrolmentId : "" } );

                    expect( auth.isLoggedIn() ).toBeFalse( "the code page cannot be skipped through finish" );
                    expect( service.getTwoFactorStage( service.getPendingTwoFactor() ) ).toBe( "code" );
                } );

                it( "refuses a user that canAuthenticate() denies during set-up, as a failed attempt", function() {
                    var enrolmentId = reachEnrolStage();
                    provider.enrol( variables.ENROL_USER.emailAddress );
                    var user = getInstance( "UserService" ).retrieveUserByUsername( variables.ENROL_USER.emailAddress );
                    user.setAuthenticationAllowed( false );

                    try {
                        var result   = {};
                        var attempts = recordAttempts( function() {
                            result.event = post( route = finishUrl, params = { enrolmentId : enrolmentId } );
                        } );
                        var event = result.event;

                        expect( auth.isLoggedIn() ).toBeFalse();
                        expect( service.getPendingTwoFactor() ).toBeEmpty();
                        expect( attempts ).toHaveLength( 1 );
                        expect( attempts[ 1 ].success ).toBeFalse();
                        expect( attempts[ 1 ].username ).toBe( variables.ENROL_USER.emailAddress );
                        expect( event.getValue( "relocate_event", event.getValue( "relocate_URI", "" ) ) ).notToBe( enrolEvent );
                    } finally {
                        // The harness user service is a singleton holding live User objects.
                        user.setAuthenticationAllowed( true );
                    }
                } );

                it( "refuses, without ending the set-up, when the provider breaks at the finish", function() {
                    var enrolmentId = reachEnrolStage();
                    provider.enrol( variables.ENROL_USER.emailAddress );
                    provider.setFailingEnrolment( true );
                    var failuresBefore = countFailedAttempts();

                    var event = post( route = finishUrl, params = { enrolmentId : enrolmentId } );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( event.getValue( "relocate_event", "" ) ).toBe( enrolEvent );
                    expect( countFailedAttempts() ).toBe( failuresBefore );
                } );

            } );

            given( "The life of a pending set-up", function() {

                it( "expires", function() {
                    var enrolmentId = reachEnrolStage();
                    provider.enrol( variables.ENROL_USER.emailAddress );

                    var pending = storage.get( storageKey );
                    pending.expiresAt = 1;
                    storage.set( storageKey, pending );

                    expect( service.getPendingEnrolment() ).toBeEmpty();

                    post( route = finishUrl, params = { enrolmentId : enrolmentId } );

                    expect( auth.isLoggedIn() ).toBeFalse( "an expired set-up must not end in a login" );
                    expect( storage.exists( storageKey ) ).toBeFalse();
                } );

                it( "ends on logout, even though nobody is logged in", function() {
                    reachEnrolStage();

                    post( route = "/login/logout/" );

                    expect( service.getPendingTwoFactor() ).toBeEmpty();
                    expect( service.getPendingEnrolment() ).toBeEmpty();
                } );

                it( "starts over at the code stage when the password is posted again", function() {
                    var enrolmentId = reachEnrolStage();

                    submitEnrolPassword();

                    var pending = service.getPendingTwoFactor();
                    expect( service.getTwoFactorStage( pending ) ).toBe( "code" );
                    expect( pending ).notToHaveKey( "enrolmentId" );

                    provider.enrol( variables.ENROL_USER.emailAddress );
                    post( route = finishUrl, params = { enrolmentId : enrolmentId } );
                    expect( auth.isLoggedIn() ).toBeFalse( "the old set-up page's id is dead" );
                } );

                it( "is cleared, not used, once someone is logged in", function() {
                    reachEnrolStage();
                    post(
                        route  = loginUrl,
                        params = {
                            username = variables.VALID_USERS[ 1 ].emailAddress,
                            password = variables.VALID_USERS[ 1 ].password
                        }
                    );
                    setup();
                    expect( auth.getUserId() ).toBe( variables.VALID_USERS[ 1 ].id );

                    expect( service.getPendingEnrolment() ).toBeEmpty();
                    expect( service.getPendingTwoFactor() ).toBeEmpty( "getPendingEnrolment() clears a stale pending login" );
                } );

                it( "is cleared when canAuthenticate() refuses the user", function() {
                    reachEnrolStage();
                    var user = getInstance( "UserService" ).retrieveUserByUsername( variables.ENROL_USER.emailAddress );
                    user.setAuthenticationAllowed( false );

                    try {
                        expect( service.getPendingEnrolment() ).toBeEmpty();
                        expect( service.getPendingTwoFactor() ).toBeEmpty();
                    } finally {
                        user.setAuthenticationAllowed( true );
                    }
                } );

                it( "returns nothing, and keeps the login, for an id that does not match", function() {
                    reachEnrolStage();

                    expect( service.getPendingEnrolment( "not-the-id" ) ).toBeEmpty();
                    expect( service.getPendingEnrolment() ).notToBeEmpty();
                } );

            } );

            given( "The stage of a pending login", function() {

                it( "cannot be changed through updatePendingTwoFactor()", function() {
                    submitPassword();
                    var before = service.getPendingTwoFactor();

                    service.updatePendingTwoFactor( { stage : "enrol", userId : 9, expiresAt : 1, enrolmentId : "x", target : "/changed/", methodId : "changed" } );

                    var after = service.getPendingTwoFactor();
                    expect( service.getTwoFactorStage( after ) ).toBe( "code" );
                    expect( after.userId ).toBe( variables.TWO_FACTOR_USER.id );
                    expect( after.expiresAt ).toBe( before.expiresAt );
                    expect( after ).notToHaveKey( "enrolmentId" );
                    // The target is set once, when the password is accepted.
                    expect( after.target ).toBe( before.target );
                    expect( after.methodId ).toBe( "changed", "allowed keys still change" );
                } );

                it( "is read as the code stage when the pending login has none", function() {
                    submitPassword();
                    var pending = storage.get( storageKey );
                    pending.delete( "stage" );
                    storage.set( storageKey, pending );

                    var event = get( route = codeUrl, renderResults = true );
                    expect( parseHtml( event.getRenderedContent() ).select( '[data-testid="two-factor-form"]' ).len() ).toBe( 1 );

                    setup();
                    post( route = codeUrl, params = { code : provider.getValidCode() } );
                    expect( auth.isLoggedIn() ).toBeTrue();
                } );

            } );

            given( "Required set-up switched off (empty twoFactor.enrolment.event)", function() {

                it( "never asks the provider, and a must-enrol user with no methods logs in as before", function() {
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var prior    = settings.twoFactor.enrolment.event;
                    settings.twoFactor.enrolment.event = "";
                    provider.setProofMethods( [] );
                    // A call would throw and refuse the login, so a login proves there was none.
                    provider.setFailingEnrolment( true );

                    try {
                        submitEnrolPassword();

                        expect( auth.isLoggedIn() ).toBeTrue();
                        expect( service.getPendingTwoFactor() ).toBeEmpty();
                    } finally {
                        settings.twoFactor.enrolment.event = prior;
                    }
                } );

                it( "ends the login at the proof code", function() {
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var prior    = settings.twoFactor.enrolment.event;
                    settings.twoFactor.enrolment.event = "";
                    provider.setFailingEnrolment( true );

                    try {
                        submitEnrolPassword();
                        post( route = codeUrl, params = { code : provider.getValidCode() } );

                        expect( auth.isLoggedIn() ).toBeTrue();
                    } finally {
                        settings.twoFactor.enrolment.event = prior;
                    }
                } );

            } );

            given( "The harness set-up page", function() {

                it( "renders under the login layout with the pending user, no-store, and the three forms", function() {
                    var enrolmentId = reachEnrolStage();

                    var event = get( route = "/enrol/", renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );

                    expect( doc.select( '[data-testid="enrol-user"]' ).text() ).toBe( variables.ENROL_USER.emailAddress );
                    expect( doc.select( '[data-testid="enrol-finish-form"]' ).attr( "action" ) ).toBe( finishUrl );
                    expect( doc.select( '[data-testid="enrol-finish-form"] input[name="enrolmentId"]' ).attr( "value" ) ).toBe( enrolmentId );
                    expect( doc.select( '[data-testid="enrol-setup-form"] input[name="enrolmentId"]' ).attr( "value" ) ).toBe( enrolmentId );
                    expect( doc.select( '[data-testid="enrol-cancel-form"]' ).attr( "action" ) ).toBe( "/login/logout/" );
                    expect( doc.select( "script[data-login-mode-boot]" ).len() ).toBe( 1, "the login layout" );
                    expect( event.getResponseHeaders() ).toHaveKey( "Cache-Control" );
                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "sends a visitor with nothing to set up to the login form", function() {
                    var event = get( route = "/enrol/" );

                    expect( event.getValue( "relocate_URI", "" ) ).toBe( "/login/" );
                } );

                it( "sets up 2FA only for the posted enrolmentId's user", function() {
                    var enrolmentId = reachEnrolStage();

                    post( route = "/enrol/confirm/", params = { enrolmentId : "not-the-id" } );
                    setup();
                    expect( provider.getEnrolledUsernames().findNoCase( variables.ENROL_USER.emailAddress ) ).toBe( 0 );

                    post( route = "/enrol/confirm/", params = { enrolmentId : enrolmentId } );
                    setup();
                    expect( provider.getEnrolledUsernames().findNoCase( variables.ENROL_USER.emailAddress ) ).toBeGT( 0 );

                    post( route = finishUrl, params = { enrolmentId : enrolmentId } );
                    expect( auth.getUserId() ).toBe( variables.ENROL_USER.id );
                } );

            } );

        } );

    }

}
