component
    extends="BaseHandler"
    hint="I handle logout requests"
{

    // A normal GET must not end the session, so logout accepts POST only and returns
    // 405 for other methods. ColdBox trusts the spoofable `_method` value; OriginGuard
    // must remove forged values before this check.
    this.allowedMethods = { index : "POST" };


    /**
     * index
     *
     * Logs out the current user, announces `onLogOut`, and redirects to
     * `settings.relocate.onLogout`.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function index( event, rc, prc ) {

        if ( auth().isLoggedIn() ) {

            var user = auth().getUser();
            
            loginService.logOut();

            cbMessageBox().success( "You logged out successfully" );

            // Notify listeners after the user is logged out.
            announce( "onLogOut", {
                "username": user.getUsername(),
                "success": true,
                "message": "Succesfully Logged Out"
            } );

        }
        
        relocate( argumentCollection = parseRelocation( settings.relocate.onLogout ) );
    }

}
