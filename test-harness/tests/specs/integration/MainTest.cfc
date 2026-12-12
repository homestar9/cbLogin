component extends="tests.resources.BaseIntegrationSpec" appMapping="root" {

    property name="qb" inject="provider:QueryBuilder@qb";
    
    /*********************************** LIFE CYCLE Methods ***********************************/

	function beforeAll(){
		super.beforeAll();
		setup();
	}

	function afterAll(){
		super.afterAll();
	}

	/*********************************** BDD SUITES ***********************************/

	function run(){
		
        var baseUrl = "/login/";

        var testData = {
            required = [
                "username",
                "password"
            ],
            invalid = [
                {
                    username = "notanemail", // not an email address
                    password = "muhtfbzvdobcfbxroomwffiskkfxxyctppfihztmrmezoojweqebjwasnoemefgugnxneuazmytyllviwotzizavghtmhzcuxlpqrwrrqrompperqoihykochgsknllyd" //too long
                },
                {
                    username = "ioqtltcwoxvlyhxyrlisovsgfljfbqghkzkajzljslgrwnktqqjltvccxuanynqrbgqnvnngdyzeoirdzmocjzjxnjdupfcesuqmgykwpftkraqk@apfgkrsbrarb.com" // too long
                }
            ]
        };
    
        describe( "Login Module", function(){
			beforeEach( function( currentSpec ){
                // Force log the user out
                getInstance( "authenticationService@cbauth" ).logout();
                // Setup as new Coldbox request
                setup();

                // todo: prepMockInterceptorService(); 
            } );
            afterEach( function( currentSpec ){
				//variables.delete( "interceptorService" );
                session = {};
            } );

            it( "Will 404 on a missing action", function() {

                var event = get(
                    route = "#baseUrl#idonotexist/"
                );

                expect( event.getStatusCode() ).toBe( "404" );

            } );

            it( "Can show the login form", function() {
                
                var event = get( 
                    route = baseUrl,
                    renderResults = true    
                );

                expect( event.getStatusCode() ).toBe( 200 );
                var doc = parseHtml( event.getRenderedContent() );
                
                // make sure the login form and the reset form are present
                expect( doc.select( '[data-testid="login-form"]' ).len() ).toBe( 1 );
                expect( doc.select( '[data-testid="reset-form"]' ).len() ).toBe( 1 );

                // make sure the login form has the correct input fields
                expect( doc.select( '##login-form input##username' ).len() ).toBe( 1 );
                expect( doc.select( '##login-form input##password' ).len() ).toBe( 1 );

                // Check for Interceptor expectations
                /* runInterceptorExpectations(
                    announcements = [ "onLoginInit", "onLoginLayoutHead" ]
                ); */
            
            } );

            given( "Valid Data", function() {

                it( "Can log in a valid user", function() {

                    var user = duplicate( variables.VALID_USERS[ 1 ] );
                    var logCount1 = qb.from( "loginAttempt" ).where( "username", user.emailAddress ).count();
                    
                    var event = post( 
                        route = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password
                        }  
                    );
            
                    var auth = getInstance( "authenticationService@cbauth" );
                    var logCount2 = qb.from( "loginAttempt" ).where( "username", user.emailAddress ).count();

                    expect( event.getStatusCode() ).toBe( "200" );
                    expect( event.getPrivateValue( "success", false ) ).toBe( true );
                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( logCount2 ).toBe( logCount1 + 1, "login attempt count did not increment" );

                    // Check for Interceptor expectations
                    /* runInterceptorExpectations(
                        announcements = [ "onLoginInit", "onLoginAttempt" ]
                    ); */
                
                } );

                it( "Can remember a logged in user after session expiration", function() {

                    var user = duplicate( variables.VALID_USERS[ 1 ] );
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );

                    expect( settings.rememberMe.enabled ).toBeTrue( "Remember Me should be enabled for this test." );
                    
                    var event = post( 
                        route = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password,
                            rememberMe = true 
                        }  
                    );
            
                    var auth = getInstance( "authenticationService@cbauth" );

                
                    expect( event.getStatusCode() ).toBe( "200" );
                    expect( event.getPrivateValue( "success", false ) ).toBe( true );
                    expect( auth.isLoggedIn() ).toBeTrue();

                    debug( cookie );

                    // Simulate session expiration: clear cbAuth's server-side login so isLoggedIn()
                    // is false, while leaving the remember-me cookie in place so recall has something
                    // to recall. (session = {} only shadows the scope name in this spec; it does NOT
                    // empty the real session scope that cbAuth's SessionStorage singleton reads.)
                    getInstance( "authenticationService@cbauth" ).logout();
                    setup();

                    var logCount1 = qb.from( "loginAttempt" ).where( "username", user.emailAddress ).count();

                    event = get( 
                        route = baseUrl,
                        renderResults = true    
                    );

                    auth = getInstance( "authenticationService@cbauth" );
                    var logCount2 = qb.from( "loginAttempt" ).where( "username", user.emailAddress ).count();

                    expect( event.getStatusCode() ).toBe( "200" );
                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( logCount2 ).toBe( logCount1 + 1, "login attempt count did not increment upon recall" );

                } );

                it( "Does not recall a remembered user that canAuthenticate() now denies", function() {

                    var user = duplicate( variables.VALID_USERS[ 1 ] );

                    post(
                        route = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password,
                            rememberMe = true
                        }
                    );
                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();

                    // Expire the session but keep the remember-me cookie, as in the spec above.
                    getInstance( "authenticationService@cbauth" ).logout();
                    setup();

                    // The account is suspended after the cookie was issued.
                    var liveUser = getInstance( "UserService" ).retrieveUserByUsername( user.emailAddress );
                    liveUser.setAuthenticationAllowed( false );

                    try {

                        var deniedBefore = qb.from( "loginAttempt" )
                            .where( "username", user.emailAddress )
                            .where( "success", 0 )
                            .count();

                        get( route = baseUrl, renderResults = true );

                        var deniedAfter = qb.from( "loginAttempt" )
                            .where( "username", user.emailAddress )
                            .where( "success", 0 )
                            .count();

                        expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeFalse();
                        expect( deniedAfter ).toBe( deniedBefore + 1, "the denied recall must be audited as a failure" );
                        expect( getInstance( "rememberMeService@rememberMe" ).cookieExists() ).toBeFalse(
                            "the denied user's remember-me cookie must be removed"
                        );

                    } finally {
                        liveUser.setAuthenticationAllowed( true );
                    }

                } );

                it( "Shows the 'already logged in' view to an authenticated visitor", function() {

                    var user = duplicate( variables.VALID_USERS[ 1 ] );

                    // Log in via the real form, exactly like a user would.
                    post(
                        route = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password
                        }
                    );
                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();

                    // Start a fresh ColdBox request (still logged in), then GET the login page again.
                    setup();
                    var event = get( route = baseUrl, renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );

                    expect( event.getStatusCode() ).toBe( 200 );
                    // The "already logged in" card (main/_already) renders...
                    expect( doc.select( '[data-testid="user-already"]' ).len() ).toBe( 1 );
                    // ...and the login form is NOT shown.
                    expect( doc.select( '[data-testid="login-form"]' ).len() ).toBe( 0 );

                } );

            } );

            given( "Invalid Data", function() {

                it( "Requires specific fields", function() {

                    var user = duplicate( variables.VALID_USERS[ 1 ] );

                    // loop through the required fields and test each one
                    for ( var field in testData.required ) {
                        user.delete( field );
                    }
                    
                    var event = post( 
                        route = baseUrl,
                        params = user
                    );

                    // we still expect a 200 status code
                    expect( event.getStatusCode() ).toBe( "200" );

                    // run validation expectations: required fields should fail
                    runValidationExpectations( testData.required, event );

                } );

                // Loop through the invalid data and test each one
                for ( var a = 1; a <= testData.invalid.len(); a++ ) {

                    it( 
                        title = "Requires valid data (scenario: #a#)", 
                        data = {
                            "invalidData": testData.invalid[ a ]
                        },
                        body = function( data ) {

                            var user = duplicate( variables.VALID_USERS[ 1 ] );

                            user.append( data.invalidData, true ); // override the user data with the invalid data
                            
                            var event = post( 
                                route = baseUrl,
                                params = {
                                    username = user.username,
                                    password = user.password
                                }  
                            );

                            var auth = getInstance( "authenticationService@cbauth" );

                            expect( event.getStatusCode() ).toBe( "200" );
                            expect( event.getPrivateValue( "success", true ) ).toBe( false );
                            expect( auth.isLoggedIn() ).toBeFalse();

                            // run validation expectations: invalid fields should fail
                            runValidationExpectations( data.invalidData, event );


                        }
                    );

                }

                it( "Rejects invalid user credentials", function() {

                    var user = duplicate( variables.VALID_USERS[ 1 ] );
                    user.password = "wrongPassword"; // intentionally wrong password
                    
                    var event = post( 
                        route = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password
                        }  
                    );
            
                    var auth = getInstance( "authenticationService@cbauth" );

                    expect( event.getStatusCode() ).toBe( "200" );
                    expect( event.getPrivateValue( "success", true ) ).toBe( false );
                    expect( auth.isLoggedIn() ).toBeFalse();

                } );

                it( "URL-encodes the username in the authentication-denied redirect", function() {

                    var user = duplicate( variables.VALID_USERS[ 1 ] );

                    // Flip the live user's canAuthenticate() gate so valid credentials are denied.
                    var liveUser = getInstance( "UserService" ).retrieveUserByUsername( user.emailAddress );
                    liveUser.setAuthenticationAllowed( false );

                    try {

                        var event = post(
                            route = baseUrl,
                            params = {
                                username = user.emailAddress,
                                password = user.password
                            }
                        );

                        expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeFalse();
                        expect( event.valueExists( "relocate_queryString" ) ).toBeTrue( "expected the denied redirect to carry a query string" );
                        // The raw address contains '@'; the redirect must carry it encoded so the
                        // username cannot inject extra query parameters.
                        expect( event.getValue( "relocate_queryString" ) ).toBe(
                            "username=" & urlEncodedFormat( user.emailAddress )
                        );

                    } finally {
                        // Restore the shared singleton so later specs can log in again.
                        liveUser.setAuthenticationAllowed( true );
                    }

                } );

                it( "Requires human verification after too many failed login attempts", function() {

                    var badCredentials = duplicate( variables.VALID_USERS[ 1 ] );
                    badCredentials.password = "wrongPassword"; // intentionally wrong password
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );

                    expect( len( settings.security.humanVerifier ) ).toBeTrue( "Human verifier should be configured for this test." );

                    // Force the mock verifier to FAIL so that crossing the
                    // failure threshold trips the soft-challenge constraint.
                    var verifier = getInstance( settings.security.humanVerifier );
                    verifier.setPasses( false );

                    var attempts = 0;

                    try {

                        // Go two posts PAST the threshold. The preHandler reads the failure
                        // count before this post is recorded, so post N sees N - 1 failures.
                        // Stopping at the threshold meant the else branch below never ran.
                        for ( var i = 1; i <= settings.security.minFailedLoginsByIp + 2; i++ ) {

                            // reset the Coldbox request to ensure we are starting fresh on each iteration after the first
                            if ( i > 1 ) {
                                setup();
                            }

                            var event = post(
                                route = baseUrl,
                                params = {
                                    username = badCredentials.emailAddress,
                                    password = badCredentials.password
                                }
                            );

                            attempts++;

                            var auth = getInstance( "authenticationService@cbauth" );
                            var prc = event.getPrivateCollection();

                            expect( event.getStatusCode() ).toBe( "200" );
                            expect( event.getPrivateValue( "success", true ) ).toBe( false );
                            expect( auth.isLoggedIn() ).toBeFalse();
                            expect( prc ).toHaveKey( "humanCheckRequired" );

                            if ( attempts <= settings.security.minFailedLoginsByIp ) {
                                // before the min failed logins, no soft challenge yet
                                expect( prc.humanCheckRequired ).toBeFalse(  "Expected humanCheckRequired to be false before #settings.security.minFailedLoginsByIp# failed logins." );
                            } else {
                                // after the min failed logins, the verifier gate engages
                                expect( prc.humanCheckRequired ).toBeTrue(  "Expected humanCheckRequired to be true after #settings.security.minFailedLoginsByIp# failed logins." );
                                expect( prc ).toHaveKey( "errorFields" );
                                expect( prc.errorFields.findNoCase( "humanVerification" ) ).toBeTrue( "Expected error field: humanVerification" );
                            }
                        }

                    } finally {
                        // restore the mock so other specs aren't affected
                        verifier.setPasses( true );
                    }

                } );

                it( "Refuses VALID credentials when the human check fails at the threshold", function() {

                    // Valid credentials make this the spec that proves the password is
                    // never tried: with a skipped check the user would be logged in.
                    var user     = duplicate( variables.VALID_USERS[ 1 ] );
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var verifier = getInstance( settings.security.humanVerifier );

                    seedFailedAttemptsUpTo( settings.security.minFailedLoginsByIp );
                    var failuresBefore = countFailedAttempts();
                    verifier.setPasses( false );

                    try {

                        var event = post(
                            route = baseUrl,
                            params = {
                                username = user.emailAddress,
                                password = user.password
                            }
                        );
                        var prc = event.getPrivateCollection();

                        expect( prc.humanCheckRequired ).toBeTrue();
                        expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeFalse();
                        expect( prc ).toHaveKey( "errorFields" );
                        expect( prc.errorFields.findNoCase( "humanVerification" ) ).toBeTrue( "Expected error field: humanVerification" );
                        expect( countFailedAttempts() ).toBe( failuresBefore + 1, "the failed human check must count as a failed attempt" );

                    } finally {
                        verifier.setPasses( true );
                    }

                } );

                it( "Logs in VALID credentials when the human check passes at the threshold", function() {

                    var user     = duplicate( variables.VALID_USERS[ 1 ] );
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var verifier = getInstance( settings.security.humanVerifier );

                    seedFailedAttemptsUpTo( settings.security.minFailedLoginsByIp );
                    verifier.setPasses( true );
                    verifier.resetCalls();

                    var event = post(
                        route = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password
                        }
                    );

                    expect( event.getPrivateValue( "humanCheckRequired", false ) ).toBeTrue();
                    expect( verifier.getCalls() ).toBe( 1, "the verifier must actually be consulted" );
                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();

                } );

                it( "Does not consult the verifier below the threshold", function() {

                    var user     = duplicate( variables.VALID_USERS[ 1 ] );
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var verifier = getInstance( settings.security.humanVerifier );

                    expect( getInstance( "LoginService@cblogin" ).getFailedAttemptCount() )
                        .toBeLT( settings.security.minFailedLoginsByIp, "precondition: this IP must start below the threshold" );
                    verifier.resetCalls();

                    post(
                        route = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password
                        }
                    );

                    expect( verifier.getCalls() ).toBe( 0 );
                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();

                } );

                it( "Records the failed fields as the audit message on a validation failure", function() {

                    var event = post(
                        route = baseUrl,
                        params = {
                            username = "notanemail",
                            password = "whatever"
                        }
                    );

                    var row = qb.from( "loginAttempt" )
                        .where( "username", "notanemail" )
                        .orderBy( "id", "desc" )
                        .first();

                    expect( row ).notToBeEmpty( "expected the validation failure to be audited" );
                    expect( row.message ).toInclude( "Validation failed: " );
                    expect( row.message ).toInclude( "username" );

                } );

                it( "Never blocks an IP when security.enableBlockedIp is false", function() {

                    var badCredentials = duplicate( variables.VALID_USERS[ 1 ] );
                    badCredentials.password = "wrongPassword";
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var service  = getInstance( "LoginService@cblogin" );

                    // Start past the hard limit, with an active block row already in place.
                    seedFailedAttemptsUpTo( settings.security.maxFailedLoginsByIp + 1 );
                    service.blockIp( service.getIpAddress() );

                    settings.security.enableBlockedIp = false;

                    try {

                        var event = post(
                            route = baseUrl,
                            params = {
                                username = badCredentials.emailAddress,
                                password = badCredentials.password
                            }
                        );
                        var prc = event.getPrivateCollection();

                        // The existing block is ignored and no new one is created.
                        expect( event.getStatusCode() ).toBe( "200" );
                        expect( prc ).notToHaveKey( "blocked" );
                        // And the user is not warned about a block that cannot happen.
                        expect( prc.message ).notToInclude( "before you will be blocked" );

                    } finally {
                        settings.security.enableBlockedIp = true;
                    }

                } );

                it( "Will block an IP address after too many failed login attempts", function() {

                    var badCredentials = duplicate( variables.VALID_USERS[ 1 ] );
                    badCredentials.password = "wrongPassword"; // intentionally wrong password
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );

                    expect( settings.security.enableBlockedIp ).toBeTrue( "Blocked IP should be enabled for this test." );

                    var attempts = 0;

                    for ( var i = 1; i < settings.security.maxFailedLoginsByIp + 2; i++ ) {
                        
                        // reset the Coldbox request to ensure we are starting fresh on each iteration after the first
                        if ( i > 1 ) {
                            setup();
                        }
                        
                        var event = post( 
                            route = baseUrl,
                            params = {
                                username = badCredentials.emailAddress,
                                password = badCredentials.password
                            }  
                        );

                        attempts++;

                        var auth = getInstance( "authenticationService@cbauth" );
                        var prc = event.getPrivateCollection();

                        expect( auth.isLoggedIn() ).toBeFalse();

                        if ( attempts < settings.security.maxFailedLoginsByIp ) {
                            // below the threshold: a normal failed login, no block row yet
                            expect( event.getStatusCode() ).toBe( "200" );
                            expect( prc ).notToHaveKey( "blocked" );
                        } else if ( attempts == settings.security.maxFailedLoginsByIp ) {
                            // threshold attempt: the block row is created during onLoginAttempt,
                            // but this request already cleared the preHandler check, so it still
                            // returns 200. The 403 blocked page is served on the NEXT request.
                            expect( event.getStatusCode() ).toBe( "200" );
                        } else {
                            // beyond the threshold: the preHandler now sees the active block
                            expect( event.getStatusCode() ).toBe( "403" );
                            expect( prc ).toHaveKey( "blocked" );
                            expect( prc.blocked ).toBeTrue( "Expected prc.blocked to be true after too many failed login attempts." );
                            expect( prc ).toHaveKey( "blockInfo" );
                            expect( prc.blockInfo.active ).toBeTrue( "Expected blockInfo.active to be true." );
                        }
                    }

                } );

            } );

            given( "Already logged in panel", function() {

                // Log in via the real form and start a fresh request, so each spec
                // GETs /login/ as an authenticated visitor.
                beforeEach( function( currentSpec ) {
                    var user = duplicate( variables.VALID_USERS[ 1 ] );
                    post(
                        route = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password
                        }
                    );
                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();
                    setup();
                } );

                it( "renders NO Continue button under the shipped defaults", function() {
                    // With relocate.onLogin at its shipped "login." default, the resolved
                    // destination is the login page itself -- a self-linking Continue
                    // button would recreate the dead end, so it must not render.
                    var event = get( route = baseUrl, renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );

                    expect( doc.select( '[data-testid="user-already"]' ).len() ).toBe( 1 );
                    expect( doc.select( '[data-testid="already-continue"]' ).len() ).toBe( 0 );
                } );

                it( "renders a Continue button pointing at a safe ?target", function() {
                    var event = get(
                        route         = baseUrl,
                        params        = { target = "/admin/secret/" },
                        renderResults = true
                    );
                    var doc    = parseHtml( event.getRenderedContent() );
                    var button = doc.select( '[data-testid="already-continue"]' );

                    expect( button.len() ).toBe( 1, "expected the Continue button" );
                    expect( button.first().attr( "href" ) ).toBe( "/admin/secret/" );
                    expect( button.first().text() ).toBe( "Continue" );
                    // Pin the button styling: the Continue link is the panel's primary
                    // action, drawn as the kit's primary button (prefix "login" standalone).
                    expect( button.first().hasClass( "login-btn" ) ).toBeTrue( "Continue must be a kit button" );
                    expect( button.first().hasClass( "login-btn--primary" ) ).toBeTrue(
                        "Continue must be the kit's primary button"
                    );
                } );

                it( "suppresses the Continue button when the target is the login page itself", function() {
                    var event = get(
                        route         = baseUrl,
                        params        = { target = "/login/" },
                        renderResults = true
                    );
                    var doc = parseHtml( event.getRenderedContent() );

                    expect( doc.select( '[data-testid="user-already"]' ).len() ).toBe( 1 );
                    expect( doc.select( '[data-testid="already-continue"]' ).len() ).toBe( 0 );
                } );

                it( "prefers a configured continueTarget over the request target", function() {
                    // Mutate the LIVE settings struct (shared singleton) and restore it,
                    // exactly like the human-verifier spec toggles its mock.
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    settings.alreadyLoggedIn.continueTarget = "/dashboard/";
                    try {
                        var event = get(
                            route         = baseUrl,
                            params        = { target = "/admin/secret/" },
                            renderResults = true
                        );
                        var doc    = parseHtml( event.getRenderedContent() );
                        var button = doc.select( '[data-testid="already-continue"]' );

                        expect( button.len() ).toBe( 1, "expected the Continue button" );
                        expect( button.first().attr( "href" ) ).toBe( "/dashboard/" );
                    } finally {
                        settings.alreadyLoggedIn.continueTarget = "";
                    }
                } );

                it( "renders a configured message as RAW html", function() {
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    settings.alreadyLoggedIn.message = '<strong data-testid="already-message">Head to the <a href="/admin/">dashboard</a></strong>';
                    try {
                        var event = get( route = baseUrl, renderResults = true );
                        var doc   = parseHtml( event.getRenderedContent() );

                        // jsoup finding the element proves the html was NOT encoded.
                        expect( doc.select( '[data-testid="already-message"]' ).len() ).toBe( 1 );
                        expect( doc.select( '[data-testid="already-message"] a' ).len() ).toBe( 1 );
                    } finally {
                        settings.alreadyLoggedIn.message = "";
                    }
                } );

                it( "renders the logout control as a POST form (Logout.cfc is POST-only)", function() {
                    var event = get( route = baseUrl, renderResults = true );
                    var doc   = parseHtml( event.getRenderedContent() );
                    // NOTE: select by tag and read the attribute -- this jsoup build's
                    // FormElement does not match attribute selectors reliably, so
                    // "form[data-testid=...]" (and even "[data-testid=...]") can miss it.
                    var forms = doc.select( "form" );

                    expect( forms.len() ).toBe( 1, "expected exactly one form (the logout form)" );
                    expect( forms.first().attr( "data-testid" ) ).toBe( "already-logout" );
                    expect( forms.first().attr( "method" ) ).toBe( "post" );

                    var submit = forms.first().select( "button[type=submit]" );
                    expect( submit.len() ).toBe( 1 );
                    // The control must stay a real submit button, so the logout is a
                    // genuine transport POST. It is the kit's low-key subtle button, never
                    // the primary one (that is Continue).
                    expect( submit.first().hasClass( "login-btn--subtle" ) ).toBeTrue(
                        "the logout control must be the kit's subtle button"
                    );
                    expect( submit.first().hasClass( "login-btn--primary" ) ).toBeFalse( "the logout control must not be a primary button" );
                } );

                it( "resolveContinueUrl() suppresses every spelling of the login page", function() {
                    var service = getInstance( "LoginService@cblogin" );
                    var context = getRequestContext();

                    // No destination / the login page itself -> empty string (no button).
                    expect( service.resolveContinueUrl( "", context ) ).toBe( "" );
                    expect( service.resolveContinueUrl( "login.", context ) ).toBe( "" );
                    expect( service.resolveContinueUrl( "cblogin:main.index", context ) ).toBe( "" );
                    expect( service.resolveContinueUrl( "/login/", context ) ).toBe( "" );
                    expect( service.resolveContinueUrl( "/login", context ) ).toBe( "" );
                    // A same-host absolute URL to the login page (what buildLink emits).
                    expect( service.resolveContinueUrl( context.buildLink( to = "login." ), context ) ).toBe( "" );

                    // Real destinations pass through.
                    expect( service.resolveContinueUrl( "/admin/", context ) ).toBe( "/admin/" );
                    expect( service.resolveContinueUrl( "/admin/pages/?page=2", context ) ).toBe( "/admin/pages/?page=2" );
                    // A ./ destination is anchored at the site root first.
                    expect( service.resolveContinueUrl( "./admin/pages/", context ) ).toBe( "/admin/pages/" );
                    expect( service.resolveContinueUrl( "./login/", context ) ).toBe( "" );
                    // An event name builds through buildLink (non-empty, not the login page).
                    expect( service.resolveContinueUrl( "main.notFound", context ) ).notToBe( "" );
                } );

            } );

            given( "Redirect after login (return target)", function() {

                it( "captures a safe ?target into the hidden field on GET", function() {

                    var event = get(
                        route         = baseUrl,
                        params        = { target = "/admin/secret/" },
                        renderResults = true
                    );

                    expect( event.getStatusCode() ).toBe( 200 );

                    var doc   = parseHtml( event.getRenderedContent() );
                    var field = doc.select( '##login-form input[name=target]' );

                    expect( field.len() ).toBe( 1, "expected the hidden target field" );
                    expect( field.first().attr( "value" ) ).toBe( "/admin/secret/" );

                } );

                it( "relocates to a safe target after a successful login", function() {

                    var user  = duplicate( variables.VALID_USERS[ 1 ] );
                    var event = post(
                        route  = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password,
                            target   = "/admin/secret/"
                        }
                    );

                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();
                    // In test mode relocate() records its arguments as rc.relocate_* keys.
                    expect( event.valueExists( "relocate_URI" ) ).toBeTrue( "expected a URI relocation" );
                    expect( event.getValue( "relocate_URI" ) ).toBe( "/admin/secret/" );

                } );

                it( "anchors a ./ target at the site root in the hidden field", function() {

                    var event = get(
                        route         = baseUrl,
                        params        = { target = "./admin/secret/" },
                        renderResults = true
                    );

                    expect( event.getStatusCode() ).toBe( 200 );

                    var doc   = parseHtml( event.getRenderedContent() );
                    var field = doc.select( '##login-form input[name=target]' );

                    expect( field.len() ).toBe( 1, "expected the hidden target field" );
                    expect( field.first().attr( "value" ) ).toBe( "/admin/secret/" );

                } );

                it( "relocates to a ./ target as a root-anchored URI", function() {

                    var user  = duplicate( variables.VALID_USERS[ 1 ] );
                    var event = post(
                        route  = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password,
                            target   = "./admin/secret/"
                        }
                    );

                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();
                    // A relative path must relocate as a URI, never as an event or a URL.
                    expect( event.valueExists( "relocate_URI" ) ).toBeTrue( "expected a URI relocation" );
                    expect( event.getValue( "relocate_URI" ) ).toBe( "/admin/secret/" );

                } );

                it( "ignores a .// target that normalizes to a protocol-relative URL", function() {

                    var user  = duplicate( variables.VALID_USERS[ 1 ] );
                    var event = post(
                        route  = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password,
                            target   = ".//evil.com"
                        }
                    );

                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();
                    expect( event.valueExists( "relocate_URI" ) ).toBeFalse( "protocol-relative target must not be honored" );
                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                } );

                it( "reduces an absolute target on our own host to a path", function() {

                    var user  = duplicate( variables.VALID_USERS[ 1 ] );
                    var event = post(
                        route  = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password,
                            // What cbSecurity's _securedUrl looks like: a full URL back to us.
                            target   = "http://#cgi.server_name#/admin/secret/?page=2"
                        }
                    );

                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();
                    // The scheme and host are dropped: the browser supplies those, so the
                    // target can never move the user off-site or downgrade https to http.
                    expect( event.valueExists( "relocate_URI" ) ).toBeTrue( "expected a URI relocation" );
                    expect( event.getValue( "relocate_URI" ) ).toBe( "/admin/secret/?page=2" );

                } );

                it( "ignores an off-site target and falls back to the default", function() {

                    var user  = duplicate( variables.VALID_USERS[ 1 ] );
                    var event = post(
                        route  = baseUrl,
                        params = {
                            username = user.emailAddress,
                            password = user.password,
                            target   = "http://evil.com/phish"
                        }
                    );

                    expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();
                    // Unsafe target rejected: no URI relocation, the default onLogin event is used instead.
                    expect( event.valueExists( "relocate_URI" ) ).toBeFalse( "off-site target must not be honored" );
                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                } );

            } );

            /* Every spec above asserts what the MODULE decided, because BaseTestCase
               replaces relocate() with rc.relocate_* keys. None of them can see the
               Location header a browser would actually receive, and that header is
               where an open redirect finally happens. These specs close that gap by
               making real HTTP requests back into the running harness and reading the
               header off the response.

               Note they run outside the spec transaction (a separate request), so the
               successful logins here leave committed loginAttempt rows. That is
               harmless: only failed attempts count toward IP throttling. */
            given( "the real Location header (no mocked relocate)", function() {

                // Logs in for real over HTTP and returns the Location header that came
                // back. Fails the spec if the response was not a redirect, so a broken
                // login can never make an assertion pass by accident.
                var locationFor = function( required string target ) {
                    var response = "";
                    cfhttp(
                        url          = "http://127.0.0.1:#cgi.server_port#/login/",
                        method       = "POST",
                        redirect     = false,
                        timeout      = 20,
                        throwOnError = false,
                        result       = "response"
                    ) {
                        cfhttpparam( type = "formfield", name = "username", value = variables.VALID_USERS[ 1 ].emailAddress );
                        cfhttpparam( type = "formfield", name = "password", value = variables.VALID_USERS[ 1 ].password );
                        cfhttpparam( type = "formfield", name = "target", value = arguments.target );
                    }

                    expect( response.statusCode ).toInclude(
                        "302",
                        "target '#arguments.target#' did not redirect at all (status #response.statusCode#)"
                    );
                    expect( response.responseHeader.keyExists( "Location" ) ).toBeTrue(
                        "target '#arguments.target#' redirected with no Location header"
                    );

                    return response.responseHeader.Location;
                };

                it( "sends a safe target back as the Location header", function() {
                    expect( locationFor( "/admin/secret/?page=2" ) ).toBe( "/admin/secret/?page=2" );
                } );

                it( "never emits a Location that leaves this origin", function() {
                    // Each of these is a way of writing "evil.com" that some validators miss.
                    var attacks = [
                        "http://evil.com/phish",
                        "//evil.com",
                        "/\evil.com",
                        "/#chr( 9 )#/evil.com",
                        ".//evil.com",
                        "https://127.0.0.1@evil.com/x"
                    ];

                    for ( var attack in attacks ) {
                        var location = locationFor( attack );
                        // Whatever it redirected to, the host has to still be us. A
                        // relative path has no host at all, which is the safest answer.
                        expect( location ).notToInclude(
                            "evil.com",
                            "target '#attack#' produced Location '#location#'"
                        );
                    }
                } );

            } );

            /* Session fixation (LOGIN-14). Every login, and every pending login, gives the
               session a new id. In-process specs cannot show it: BaseIntegrationSpec stubs
               rotateSessionId(), because those requests share the runner's own session. So
               these specs log in over HTTP, like the Location header block above, keep the
               cookies from BEFORE the login, and prove they no longer reach the session.

               No cookie name is hard-coded: Adobe uses CFID/CFTOKEN, Lucee cfid/cftoken
               (plus JSESSIONID), BoxLang jsessionid. Lucee and BoxLang accept an old id
               sent back to them, but the session behind it is empty, which is what counts.
               Correct passwords only: a failure would count against 127.0.0.1. */
            given( "a login over the wire (session fixation)", function() {

                // Returns the cookies a response set, as name -> value. cfhttp gives a
                // repeated header as a struct or array instead of a string. A cookie
                // deleted in the same response (Max-Age=0) is skipped.
                var cookiesFrom = function( required struct response ) {
                    var jar = {};
                    if ( !arguments.response.responseHeader.keyExists( "Set-Cookie" ) ) {
                        return jar;
                    }
                    var raw = arguments.response.responseHeader[ "Set-Cookie" ];
                    var lines = [];
                    if ( isSimpleValue( raw ) ) {
                        lines = [ raw ];
                    } else if ( isArray( raw ) ) {
                        lines = raw;
                    } else {
                        for ( var key in raw ) {
                            lines.append( raw[ key ] );
                        }
                    }
                    for ( var line in lines ) {
                        var pair = listFirst( line, ";" );
                        if ( !find( "=", pair ) || reFindNoCase( "max-age=0(;|$)", line ) ) {
                            continue;
                        }
                        jar[ trim( listFirst( pair, "=" ) ) ] = listRest( pair, "=" );
                    }
                    return jar;
                };

                // One raw Cookie header: cfhttpparam type="cookie" re-encodes values on some engines.
                var cookieHeader = function( required struct jar ) {
                    var pairs = [];
                    for ( var name in arguments.jar ) {
                        pairs.append( name & "=" & arguments.jar[ name ] );
                    }
                    return pairs.toList( "; " );
                };

                var send = function( required string method, required string path, required struct jar, struct fields = {} ) {
                    var response = "";
                    cfhttp(
                        url          = "http://127.0.0.1:#cgi.server_port##arguments.path#",
                        method       = arguments.method,
                        redirect     = false,
                        timeout      = 20,
                        throwOnError = false,
                        result       = "response"
                    ) {
                        if ( !arguments.jar.isEmpty() ) {
                            cfhttpparam( type = "header", name = "Cookie", value = cookieHeader( arguments.jar ) );
                        }
                        for ( var field in arguments.fields ) {
                            cfhttpparam( type = "formfield", name = field, value = arguments.fields[ field ] );
                        }
                    }
                    return response;
                };

                // The anonymous session a visitor (or an attacker) holds before signing in.
                var anonymousSession = function() {
                    var jar = cookiesFrom( send( "GET", "/login/", {} ) );
                    expect( jar ).notToBeEmpty( "the login page set no session cookie" );
                    return jar;
                };

                it( "gives the session a new id when a login completes", function() {
                    var before = anonymousSession();

                    var login = send( "POST", "/login/", before, {
                        "username" : variables.VALID_USERS[ 1 ].emailAddress,
                        "password" : variables.VALID_USERS[ 1 ].password
                    } );
                    expect( login.statusCode ).toInclude( "302", "the login did not succeed" );

                    var issued = cookiesFrom( login );
                    var changed = before.keyArray().filter( function( name ) {
                        return issued.keyExists( name ) && issued[ name ] != before[ name ];
                    } );
                    expect( changed ).notToBeEmpty( "the login response set no new value for any session cookie" );

                    // The new cookies are logged in, so the check below is not passing by accident.
                    var after = duplicate( before );
                    after.append( issued );
                    expect( send( "GET", "/login/", after ).fileContent ).toInclude( 'data-testid="user-already"' );

                    // The cookies from before the login reach no logged-in session.
                    var old = send( "GET", "/login/", before ).fileContent;
                    expect( old ).toInclude( 'data-testid="login-form"' );
                    expect( old ).notToInclude( 'data-testid="user-already"' );
                } );

                it( "gives the session a new id when a login is pending a second step", function() {
                    var before = anonymousSession();

                    var login = send( "POST", "/login/", before, {
                        "username" : variables.TWO_FACTOR_USER.emailAddress,
                        "password" : variables.TWO_FACTOR_USER.password
                    } );
                    expect( login.statusCode ).toInclude( "302", "the password step did not succeed" );

                    var after = duplicate( before );
                    after.append( cookiesFrom( login ) );
                    expect( send( "GET", "/login/two-factor/", after ).fileContent )
                        .toInclude( 'data-testid="two-factor-form"', "the new cookies should reach the code page" );

                    // Whoever planted the old id cannot use the pending login.
                    expect( send( "GET", "/login/two-factor/", before ).fileContent )
                        .notToInclude( 'data-testid="two-factor-form"' );
                } );

            } );

            /* The module's response security headers used to be three cfheader calls at the
               top of layouts/Main.cfm. They now come from LoginService.applyLayout(), which
               runs from BaseHandler.aroundHandler.

               READ THIS BEFORE CHANGING AN ASSERTION HERE. This harness installs cbsecurity,
               whose SecurityHeaders interceptor sends its OWN X-Frame-Options, Referrer-Policy,
               X-XSS-Protection, X-Content-Type-Options and Strict-Transport-Security at
               postProcess using event.setHTTPHeader(). postProcess runs AFTER applyLayout, and
               setHTTPHeader REPLACES, so on the wire cbsecurity's values win:

                   module sets Referrer-Policy: strict-origin  (applyLayout)
                   cbsecurity replaces it with same-origin     (postProcess)

               That is the designed outcome, not a bug. The module must never fight a host that
               sends its own headers. It is also why these specs assert the SHAPE of the
               response (one header per name, no CSP) rather than the module's own values.
               The module's values are pinned by the SecurityHeadersTest unit specs, and the
               emission itself by the "security header emission" specs in LoginServiceTest.

               The cfhttp requests run outside the spec transaction and need the server up,
               the same as the Location header block above. */
            given( "the module's response security headers", function() {

                // Reads the response headers from a real request into the running harness.
                var headersFor = function( required string path ) {
                    var response = "";
                    cfhttp(
                        url          = "http://127.0.0.1:#cgi.server_port##arguments.path#",
                        method       = "GET",
                        redirect     = false,
                        timeout      = 20,
                        throwOnError = false,
                        result       = "response"
                    );

                    return response.responseHeader;
                };

                it( "publishes the resolved headers as prc.securityHeaders", function() {
                    // What the MODULE decided, before any host interceptor gets a turn.
                    var event = get( route = baseUrl );
                    var prc   = event.getPrivateCollection();

                    expect( prc ).toHaveKey( "securityHeaders" );
                    expect( prc.securityHeaders[ "X-Frame-Options" ] ).toBe( "SAMEORIGIN" );
                    expect( prc.securityHeaders[ "Referrer-Policy" ] ).toBe( "strict-origin" );
                    expect( prc.securityHeaders ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "sends no Content-Security-Policy of its own", function() {
                    // The module ships no policy, because a shipped frame-src cannot know which
                    // captcha provider a host chose. cbsecurity's CSP is off by default too, so
                    // nothing on this page sends one.
                    expect( headersFor( "/login/" ) ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "sends exactly one header per name, never a duplicate", function() {
                    // This is the spec that would have caught the old bug. cfheader APPENDS, so
                    // the module and a host each sending one produced two headers of the same
                    // name -- and two Content-Security-Policy headers are enforced as their
                    // intersection with nothing reporting it. setHTTPHeader REPLACES, so there
                    // is always exactly one.
                    //
                    // cfhttp reports a repeated header as a struct/array keyed by occurrence
                    // instead of a string, so isSimpleValue() is the cross-engine duplicate check.
                    var headers = headersFor( "/login/" );

                    for ( var name in [ "X-Frame-Options", "Referrer-Policy" ] ) {
                        expect( headers ).toHaveKey( name );
                        expect( isSimpleValue( headers[ name ] ) ).toBeTrue(
                            "header '#name#' was sent more than once"
                        );
                    }
                } );

                it( "still sends the headers on an error page", function() {
                    // Errors.cfc extends BaseHandler, so the 404 page runs applyLayout() too.
                    // The harness overrides views/modules/cblogin/errors/onMissingPage.cfm, so
                    // this is also the spec that fails if the headers move back into a view.
                    var headers = headersFor( "/login/idonotexist/" );

                    expect( headers ).toHaveKey( "X-Frame-Options" );
                    expect( headers ).toHaveKey( "Referrer-Policy" );
                } );

            } );

		} );
	}

}
