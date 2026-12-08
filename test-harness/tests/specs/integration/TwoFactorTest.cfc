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
                } );

            } );

        } );

    }

}
