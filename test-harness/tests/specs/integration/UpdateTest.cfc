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
		
        var baseUrl = "/login/update/";
    
        describe( "Password Updates", function(){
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

                it( "Can show the password update form when the reset key is valid", function() {

                    // The update page only renders for a valid email + reset key; otherwise the
                    // handler relocates. Prime a real key on the in-memory user the service returns
                    // (the harness UserService is a singleton, so this same instance is what the
                    // handler looks up during the request).
                    var email = variables.VALID_USERS[ 1 ].emailAddress;
                    var user  = getInstance( "authenticationService@cbauth" )
                        .getUserService()
                        .retrieveUserByUsername( email );
                    var key = user.createPasswordResetKey( dateAdd( "h", 1, now() ) );

                    try {
                        setup();
                        var event = get(
                            route = baseUrl,
                            params = { emailAddress = email, key = key },
                            renderResults = true
                        );

                        expect( event.getStatusCode() ).toBe( 200 );
                        var doc = parseHtml( event.getRenderedContent() );

                        // the update form and both password inputs should be present
                        expect( doc.select( 'form[id="update-form"]' ).len() ).toBe( 1 );
                        expect( doc.select( 'input[name="newPassword"]' ).len() ).toBe( 1 );
                        expect( doc.select( 'input[name="newPasswordConfirm"]' ).len() ).toBe( 1 );
                    } finally {
                        // don't leak the key into later specs / re-runs
                        user.setPasswordResetKey( "" );
                    }

                } );

                given( "A valid reset key", function() {

                    it( "Will update the password and redirect to the login form", function() {

                        var email = variables.VALID_USERS[ 1 ].emailAddress;
                        var user  = getInstance( "authenticationService@cbauth" )
                            .getUserService()
                            .retrieveUserByUsername( email );
                        var originalPassword = user.getPassword();
                        var key = user.createPasswordResetKey( dateAdd( "h", 1, now() ) );

                        try {
                            setup();
                            var event = post(
                                route = baseUrl,
                                params = {
                                    emailAddress       = email,
                                    key                = key,
                                    newPassword        = "newSecurePass123",
                                    newPasswordConfirm = "newSecurePass123"
                                }
                            );

                            // the handler relocates to the login form on a successful update
                            expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );
                            expect( user.getPassword() ).toBe( "newSecurePass123" );
                        } finally {
                            // restore the in-memory singleton so other specs / re-runs are unaffected
                            user.setPassword( originalPassword );
                            user.setPasswordResetKey( "" );
                        }

                    } );

                } );

                given( "An invalid or expired reset key", function() {

                    it( "Will redirect them to the login form", function() {

                        // A bad key must never reveal whether an account exists; the handler
                        // simply relocates to the login form.
                        var event = get(
                            route = baseUrl,
                            params = {
                                emailAddress = variables.VALID_USERS[ 1 ].emailAddress,
                                key          = "not-a-valid-key"
                            }
                        );

                        expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                    } );

                    it( "Will relocate (not error) when the form is POSTed with a bad key", function() {

                        // Regression guard: a POST with a bad key must relocate cleanly. The
                        // handler used to fall through to handleForm() after relocating, which
                        // dereferenced an unset prc.user and 500'd. index() now returns right
                        // after the invalid-key relocate.
                        setup();
                        var event = post(
                            route = baseUrl,
                            params = {
                                emailAddress       = variables.VALID_USERS[ 1 ].emailAddress,
                                key                = "not-a-valid-key",
                                newPassword        = "whateverPass123",
                                newPasswordConfirm = "whateverPass123"
                            }
                        );

                        expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );

                    } );

                } );

            } );

        } );
	}

}