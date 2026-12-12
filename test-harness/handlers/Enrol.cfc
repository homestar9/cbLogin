/**
 * Enrol
 *
 * The harness two-factor set-up page for required set-up at login
 * (`twoFactor.enrolment.event = "enrol.index"`). It is the reference example of
 * the host page docs/configuration.md describes ("Build the set-up page").
 *
 * Nobody is logged in here, so the handler is not secured and reads the user
 * from `LoginService.getPendingEnrolment()`, never from cbAuth. "Set up" stands in
 * for a real set-up form: it switches 2FA on in `MockTwoFactorProvider@cblogin`.
 */
component {

    property name="loginService" inject="LoginService@cblogin";

    this.allowedMethods = { confirm : "POST" };

    /**
     * The set-up page: who is setting up, a "Set up" form, a "Continue" form
     * that posts to the module's finish action, and a "Cancel" logout form.
     *
     * @event The request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function index( event, rc, prc ) {
        if ( !securityCheck( event, prc ) ) {
            return;
        }

        prc.enrolment = loginService.getPendingEnrolment();
        if ( prc.enrolment.isEmpty() ) {
            relocate( uri = "/login/" );
            return;
        }

        prc.enrolled  = getInstance( "MockTwoFactorProvider@cblogin" )
            .getEnrolledUsernames()
            .findNoCase( prc.enrolment.user.getUsername() ) > 0;
        prc.pageTitle = "Set up two-factor login";

        loginService.applyLayout( event, prc );
        event.setView( "enrol/index" );
    }

    /**
     * Switches 2FA on for the pending user, as a real set-up form would after
     * the user confirmed their first method. POST-only.
     *
     * @event The request context.
     * @rc    The request collection; reads `enrolmentId`.
     * @prc   The private request collection.
     */
    function confirm( event, rc, prc ) {
        param rc.enrolmentId = "";

        if ( !securityCheck( event, prc ) ) {
            return;
        }

        // The posted id must match, so a password typed in another tab cannot swap the account.
        var enrolment = loginService.getPendingEnrolment( isSimpleValue( rc.enrolmentId ) ? rc.enrolmentId : "" );
        if ( enrolment.isEmpty() ) {
            relocate( uri = "/login/" );
            return;
        }

        getInstance( "MockTwoFactorProvider@cblogin" ).enrol( enrolment.user.getUsername() );
        relocate( event = "enrol.index" );
    }

    /**
     * Runs the login security check and stops caching. Returns false when the
     * IP is blocked (the check has already sent the request to the 403 page).
     *
     * @event The request context.
     * @prc   The private request collection.
     */
    private boolean function securityCheck( event, prc ) {
        announce( "onLoginSecurityCheck", {} );
        if ( arguments.prc.keyExists( "blocked" ) && arguments.prc.blocked ) {
            return false;
        }
        // The page can show a secret key in a real host.
        arguments.event.setHTTPHeader( name = "Cache-Control", value = "no-store" );
        return true;
    }

}
