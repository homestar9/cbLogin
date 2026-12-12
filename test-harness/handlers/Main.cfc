/**
* My Event Handler Hint
*/
component{

	// Index
	any function index( event, rc, prc ){
        event.setView( "main/index" );
	}

    function widget( event, rc, prc ) {
        event.setView( "main/widget" );
    }

    function notFound( event, rc, prc ) {
        return "test harness not found"
    }

    /**
     * Primes a password reset key for the browser smoke tests (test-harness/browser/), which
     * need a real key to open the update page and its strength meter. The same call
     * UpdateTest makes in-process. Harness only: answers loopback requests and nothing else.
     * Pass clear=1 to remove the key again.
     *
     * @event The request context.
     * @rc The request collection; reads `clear`.
     * @prc The private request collection.
     */
    function browserResetKey( event, rc, prc ) {
        if ( !listFindNoCase( "127.0.0.1,0:0:0:0:0:0:0:1,::1", cgi.remote_addr ) ) {
            event.setHTTPHeader( statusCode = 403, statusText = "Forbidden" );
            return "loopback only";
        }

        var email = "admin@domain.com";
        var user  = getInstance( "authenticationService@cbauth" )
            .getUserService()
            .retrieveUserByUsername( email );

        if ( event.getValue( "clear", false ) ) {
            user.setPasswordResetKey( "" );
            return event.renderData( type = "json", data = { "emailAddress" : email, "key" : "" } );
        }

        var key = user.createPasswordResetKey( dateAdd( "h", 1, now() ) );
        return event.renderData( type = "json", data = { "emailAddress" : email, "key" : key } );
    }

    /**
     * Makes enrol@domain.com a user who must set up 2FA at login, for the browser
     * specs (test-harness/browser/). Resets MockTwoFactorProvider@cblogin first, so
     * the user starts without 2FA on every run. Harness only: answers loopback
     * requests and nothing else. Pass clear=1 to put the mock back to its defaults.
     *
     * @event The request context.
     * @rc The request collection; reads `clear`.
     * @prc The private request collection.
     */
    function browserEnrolUser( event, rc, prc ) {
        if ( !listFindNoCase( "127.0.0.1,0:0:0:0:0:0:0:1,::1", cgi.remote_addr ) ) {
            event.setHTTPHeader( statusCode = 403, statusText = "Forbidden" );
            return "loopback only";
        }

        var email    = "enrol@domain.com";
        var provider = getInstance( "MockTwoFactorProvider@cblogin" ).reset();

        if ( !event.getValue( "clear", false ) ) {
            provider.setMustEnrolUsernames( [ email ] );
        }

        return event.renderData( type = "json", data = { "username" : email, "mustEnrol" : provider.getMustEnrolUsernames() } );
    }

}