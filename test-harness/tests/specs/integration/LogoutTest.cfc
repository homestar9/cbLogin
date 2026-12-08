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
		
        var baseUrl = "/login/logout/";
    
        describe( "Logging Out", function(){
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

            given( "A GET request to logout (unconditional, 2.0 breaking change)", function() {

                it( "answers 405 and does NOT log the user out", function() {

                    // Logout is POST-only from 2.0 so an <img src="/login/logout/"> cannot log
                    // a visitor out. Note this only covers an HONEST GET. The companion case --
                    // a GET that FORGES `_method=POST` to defeat this very lock -- is NOT closed
                    // by this module; stripping the forgery is OriginGuard's job (see the readme).

                    var user = duplicate( variables.VALID_USERS[ 1 ] );
                    post(
                        route = "/login/",
                        params = { username = user.emailAddress, password = user.password }
                    );

                    var auth = getInstance( "authenticationService@cbauth" );
                    expect( auth.isLoggedIn() ).toBeTrue( "should be logged in before the GET logout attempt" );

                    setup();
                    var event = get( route = baseUrl );

                    expect( event.getStatusCode() ).toBe( "405", "a GET to logout must be a 405, not a redirect" );
                    expect( auth.isLoggedIn() ).toBeTrue( "a GET must never destroy the session" );

                } );

            } );

            given( "A Logged Out User", function() {

                it( "Will redirect them to the login form", function() {

                    var event = post(
                        route = baseUrl
                    );

                    var auth = getInstance( "authenticationService@cbauth" );

                    // expect them to be logged out
                    expect( auth.isLoggedIn() ).toBeFalse( "user was logged in but expected logged out" );

                    // expect them to be redirected to the login form (from settings)
                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                } );

            } );

            given( "A Logged In User", function() {

                it( "Will log them out and redirect to the login form", function() {

                    var user = duplicate( variables.VALID_USERS[ 1 ] );
                    
                    var event = post( 
                        route = "/login/",
                        params = {
                            username = user.emailAddress,
                            password = user.password
                        }  
                    );

                    var auth = getInstance( "authenticationService@cbauth" );
                    var logCount1 = qb.from( "loginAttempt" ).where( "username", user.emailAddress ).count();

                    expect( auth.isLoggedIn() ).toBeTrue();

                    setup();

                    event = post(
                        route = baseUrl
                    );

                    var logCount2 = qb.from( "loginAttempt" ).where( "username", user.emailAddress ).count();

                    expect( auth.isLoggedIn() ).toBeFalse( "user was logged out but expected logged in" );
                    expect( logCount2 ).toBe( logCount1 + 1, "logout attempt count did not increment" );

                    // expect them to be redirected to the login form (from settings)
                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                } );

            } );

        } );
	}

}
