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
		
        var baseUrl = "/login/reset/";
    
        describe( "Password Reset Requests", function(){
			beforeEach( function( currentSpec ){
                // Force log the user out
                getInstance( "authenticationService@cbauth" ).logout();
                // Setup as new Coldbox request
                setup();
            } );

            it( "Will 404 on a missing action", function() {

                var event = get(
                    route = "#baseUrl#idonotexist/"
                );
                expect( event.getStatusCode() ).toBe( "404" );

            } );

            given( "A Logged In User", function() {

                it( "Will redirect to the login form", function() {

                    var user = duplicate( variables.VALID_USERS[ 1 ] );
                    
                    var event = post( 
                        route = "/login/",
                        params = {
                            username = user.emailAddress,
                            password = user.password
                        }  
                    );

                    var auth = getInstance( "authenticationService@cbauth" );
                    expect( auth.isLoggedIn() ).toBeTrue();

                    setup();

                    event = get( 
                        route = baseUrl    
                    );

                    // expect them to be redirected to the login form (from settings)
                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                } );

            } );

            given( "A Logged Out User", function() {

                it( "Can show the password reset request form", function() {

                    var event = execute( 
                        route = baseUrl,
                        renderResults = true    
                    );

                    expect( event.getStatusCode() ).toBe( 200 );
                    var doc = parseHtml( event.getRenderedContent() );
                    
                    // make sure the reset form is present
                    expect( doc.select( '[data-testid="reset-form"]' ).len() ).toBe( 1 );

                    // make sure the reset form has the correct input fields
                    expect( doc.select( '[data-testid="reset-form"] input[name="emailAddress"]' ).len() ).toBe( 1 );

                } );

                given( "An email address that matches a user", function() {

                    it( "Will send a password reset email", function() {

                        // post(), not execute(): only the request()/get()/post() helpers set
                        // rc params and the POST HTTP method. execute() ignores `params` and
                        // leaves the method as GET, so the handler's POST branch never runs.
                        var event = post(
                            route = baseUrl,
                            params = {
                                emailAddress = variables.VALID_USERS[ 1 ].emailAddress
                            }
                        );

                        var prc = event.getPrivateCollection();

                        expect( event.getStatusCode() ).toBe( 200 );
                        expect( prc.success ).toBeTrue( "Expected success to be true but it was #prc.success#" );

                        // expect them to be redirected to the login form (from settings)
                        expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                    } );

                    it( "Counts the request as a failed attempt for throttling", function() {

                        // A reset request is not an authentication success. Recording it as a
                        // success let one client trigger unlimited reset emails.
                        var failuresBefore = countFailedAttempts();

                        post(
                            route = baseUrl,
                            params = {
                                emailAddress = variables.VALID_USERS[ 1 ].emailAddress
                            }
                        );

                        expect( countFailedAttempts() ).toBe( failuresBefore + 1 );

                    } );

                    it( "Blocks the IP once reset requests reach the hard limit", function() {

                        var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                        seedFailedAttemptsUpTo( settings.security.maxFailedLoginsByIp - 1 );

                        var event = post(
                            route = baseUrl,
                            params = {
                                emailAddress = variables.VALID_USERS[ 1 ].emailAddress
                            }
                        );

                        expect( event.getPrivateValue( "blocked", false ) ).toBeTrue(
                            "the request that reaches maxFailedLoginsByIp must create a block"
                        );

                    } );

                    it( "Sends nothing when the human check fails at the threshold", function() {

                        var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                        var verifier = getInstance( settings.security.humanVerifier );

                        seedFailedAttemptsUpTo( settings.security.minFailedLoginsByIp );
                        var failuresBefore = countFailedAttempts();
                        verifier.setPasses( false );

                        try {

                            var event = post(
                                route = baseUrl,
                                params = {
                                    emailAddress = variables.VALID_USERS[ 1 ].emailAddress
                                }
                            );
                            var prc = event.getPrivateCollection();

                            expect( prc.humanCheckRequired ).toBeTrue();
                            // No reset key was created and the form is shown again.
                            expect( prc.success ).toBeFalse();
                            expect( event.valueExists( "relocate_event" ) ).toBeFalse( "a failed check must not complete the request" );
                            expect( prc.errorFields.findNoCase( "humanVerification" ) ).toBeTrue( "Expected error field: humanVerification" );
                            expect( countFailedAttempts() ).toBe( failuresBefore + 1, "the failed human check must count as a failed attempt" );

                        } finally {
                            verifier.setPasses( true );
                        }

                    } );

                } );

                given( "An email address that does not match a user", function() {

                    it( "Will redirect them to the login form", function() {

                        // An address with no matching user. The handler swallows the
                        // EntityNotFound (so it never reveals whether an account exists),
                        // leaves prc.success false, and still relocates to the login form.
                        var event = post(
                            route = baseUrl,
                            params = {
                                emailAddress = "nobody@nowhere.test"
                            }
                        );

                        var prc = event.getPrivateCollection();

                        expect( event.getStatusCode() ).toBe( 200 );
                        expect( prc.success ).toBeFalse( "Expected success to be false but it was #prc.success#" );

                        // expect them to be redirected to the login form (from settings)
                        expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                    } );

                } );

            } );

        } );
	}

}