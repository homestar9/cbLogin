/**
 * Account
 *
 * The harness passkey enrolment page: the page every host must build before
 * anyone can sign in with a passkey (docs/configuration.md, "Who does what").
 * It is the reference example. A real host protects these actions the way it
 * protects any account page, for example with a cbSecurity rule.
 *
 * Registration is cbpasskeys' own: registrationOptions() and register(), with
 * the challenge in the session. cbLogin is not involved until sign-in.
 */
component {

    property name="auth" inject="authenticationService@cbauth";
    property name="relyingParty" inject="RelyingParty@cbpasskeys";

    this.allowedMethods = { passkeyOptions : "POST", addPasskey : "POST" };

    /**
     * The page: the signed-in user's passkeys and an "Add a passkey" button.
     * Sends a visitor who is not signed in to the login page and back.
     *
     * @event The request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function passkeys( event, rc, prc ) {
        if ( !auth.isLoggedIn() ) {
            relocate( uri = "/login/?target=/account/passkeys" );
            return;
        }
        prc.user     = auth.getUser();
        prc.passkeys = relyingParty.getStore().listForUser( toString( prc.user.getId() ) );
        event.setView( "account/passkeys" );
    }

    /**
     * Registration options for the signed-in user, as JSON.
     *
     * @event The request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function passkeyOptions( event, rc, prc ) {
        if ( !auth.isLoggedIn() ) {
            return refuse( event, "Sign in first", 401 );
        }
        var user = auth.getUser();
        try {
            var options = relyingParty.registrationOptions(
                { "id" : toString( user.getId() ), "name" : user.getUsername() },
                session
            );
            return event.renderData( type = "json", data = options );
        } catch ( "Passkeys.Invalid" e ) {
            return refuse( event, e.message, 400 );
        }
    }

    /**
     * Saves the browser's new passkey for the signed-in user.
     *
     * @event The request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function addPasskey( event, rc, prc ) {
        if ( !auth.isLoggedIn() ) {
            return refuse( event, "Sign in first", 401 );
        }
        var body = event.getHTTPContent( json = true );
        try {
            var credential = relyingParty.register(
                { "id" : toString( auth.getUser().getId() ) },
                session,
                isStruct( body ) ? body : {}
            );
            return event.renderData( type = "json", data = { "id" : credential.credentialId, "name" : credential.name } );
        } catch ( "Passkeys.Invalid" e ) {
            return refuse( event, e.message, 400 );
        }
    }

    /**
     * A JSON error with a status code.
     *
     * @event   The request context.
     * @message The message for the page to show.
     * @status  The HTTP status code.
     */
    private function refuse( event, required string message, required numeric status ) {
        return event.renderData( type = "json", data = { "error" : arguments.message }, statusCode = arguments.status );
    }

}
