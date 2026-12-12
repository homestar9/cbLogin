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
     * Pass builtin=1 to use the module's built-in set-up page instead of the
     * harness page (handlers/Enrol.cfc); clear=1 switches back.
     *
     * @event The request context.
     * @rc The request collection; reads `clear` and `builtin`.
     * @prc The private request collection.
     */
    function browserEnrolUser( event, rc, prc ) {
        if ( !listFindNoCase( "127.0.0.1,0:0:0:0:0:0:0:1,::1", cgi.remote_addr ) ) {
            event.setHTTPHeader( statusCode = 403, statusText = "Forbidden" );
            return "loopback only";
        }

        var email    = "enrol@domain.com";
        var provider = getInstance( "MockTwoFactorProvider@cblogin" ).reset();

        var settings = getInstance( "coldbox:moduleSettings:cblogin" );
        var builtin  = ( event.getValue( "builtin", false ) && !event.getValue( "clear", false ) ) ? true : false;

        if ( !event.getValue( "clear", false ) ) {
            provider.setMustEnrolUsernames( [ email ] );
        }

        // The harness default is its own page; the built-in page needs `event` empty.
        settings.twoFactor.enrolment.event   = builtin ? "" : "enrol.index";
        settings.twoFactor.enrolment.enabled = builtin;

        return event.renderData( type = "json", data = { "username" : email, "mustEnrol" : provider.getMustEnrolUsernames() } );
    }

    /**
     * Switches device verification on for the browser specs and DeviceChecksTest's
     * over-the-wire spec, with the in-memory store (emptied) and the capturing mailer
     * (emptied), so the specs can read the code a user would get. Harness only:
     * answers loopback requests and nothing else.
     *
     * Pass code=1 to read the newest emailed code instead (the feature stays as it is).
     * Pass clear=1 to switch the feature off and put the real mailer back.
     *
     * @event The request context.
     * @rc The request collection; reads `code` and `clear`.
     * @prc The private request collection.
     */
    function browserDeviceCheck( event, rc, prc ) {
        if ( !listFindNoCase( "127.0.0.1,0:0:0:0:0:0:0:1,::1", cgi.remote_addr ) ) {
            event.setHTTPHeader( statusCode = 403, statusText = "Forbidden" );
            return "loopback only";
        }

        var settings = getInstance( "coldbox:moduleSettings:cblogin" );
        var mailer   = getInstance( "CapturingMailService" );

        if ( event.getValue( "code", false ) ) {
            return event.renderData( type = "json", data = { "code" : mailer.getLastCode() } );
        }

        var clear = event.getValue( "clear", false ) ? true : false;

        getInstance( "MockDeviceStore@cblogin" ).reset();
        mailer.reset();
        settings.deviceVerification.enabled = !clear;
        settings.deviceVerification.store   = "MockDeviceStore@cblogin";
        settings.mailService                = clear ? "mailService@cbmailservices" : "CapturingMailService";

        return event.renderData( type = "json", data = { "enabled" : !clear, "username" : "user@domain.com" } );
    }

}