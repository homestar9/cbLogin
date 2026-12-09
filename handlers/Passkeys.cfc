component
    extends="BaseHandler"
    hint="I handle passkey sign-in (WebAuthn)"
{

    // Both actions change state (one issues a challenge, one logs a user in), so
    // both are POST-only. A GET answers 405. (ColdBox checks the spoofable
    // `_method`; see OriginGuard in the README.)
    this.allowedMethods = { options : "POST", index : "POST" };

    // A real assertion is a few KB. Anything far larger is refused before parsing.
    variables.MAX_CREDENTIAL_LENGTH = 16384;


    /**
     * preHandler
     *
     * Runs the module security checks before each action, so a blocked IP
     * cannot get a challenge or sign in, and the failed-attempt count is loaded.
     *
     * There is deliberately no human check on this path. A passkey cannot be
     * guessed, so a CAPTCHA would add friction and no protection. The IP block
     * still applies.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function preHandler( event, rc, prc ) {

        announce( "onLoginSecurityCheck", {} );

    }


    /**
     * options
     *
     * Returns the options for `navigator.credentials.get()` as JSON, with a
     * fresh challenge the session will accept once. Returns `{}` when passkeys
     * are off, the provider fails, the visitor is already logged in, or the IP
     * is blocked; the page then hides the passkey button.
     *
     * Issuing a challenge is not a login attempt and is not counted.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function options( event, rc, prc ) {

        var data = {};

        if (
            !( prc.keyExists( "blocked" ) && prc.blocked ) &&
            !loginService.isLoggedIn()
        ) {
            data = loginService.issuePasskeyOptions();
        }

        // A challenge must never be served from a cache.
        event.setHTTPHeader( name = "Cache-Control", value = "no-store" );

        return event.renderData( type = "json", data = data );

    }


    /**
     * index
     *
     * Checks a posted passkey sign-in and finishes the login through
     * `LoginService.completeLogin()` with `via: "passkey"`.
     *
     * A rejected passkey is announced as a failed login attempt, so the IP
     * throttle applies. The visitor always sees the same message, so nothing
     * reveals whether a credential or account exists. A broken provider
     * refuses the sign-in but is not counted.
     *
     * A passkey login never asks for a two-factor code: the provider must
     * require user verification, so the passkey is already two factors.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function index( event, rc, prc ) {

        param rc.credential = "";
        param rc.challenge  = "";
        param rc.rememberMe = false;

        // A blocked IP is being sent to the 403 page by the security check.
        if ( prc.keyExists( "blocked" ) && prc.blocked ) {
            return;
        }

        if ( loginService.isLoggedIn() ) {
            relocate( argumentCollection = parseRelocation( settings.relocate.onAlreadyLoggedIn ) );
            return;
        }

        var target     = resolvePasskeyTarget( rc );
        var rememberMe = ( settings.rememberMe.enabled && isBoolean( rc.rememberMe ) && rc.rememberMe ) ? true : false;
        var challenge  = isSimpleValue( rc.challenge ) ? trim( rc.challenge ) : "";
        var credential = parseCredential( rc.credential );
        var user       = "";

        try {

            if ( credential.isEmpty() ) {
                throw( type = "passkeyRejected", message = "Passkey rejected: malformed credential" );
            }

            user = loginService.verifyPasskey( credential, challenge );

        } catch ( passkeyRejected e ) {

            // Announced here, not in a `finally`: engines differ on running a
            // `finally` after the abort that relocate() performs. No username is
            // known for a rejected passkey.
            announce( "onLoginAttempt", {
                "username" : "",
                "success"  : false,
                "message"  : e.message
            } );

            relocateToLogin( prc, target, "That passkey didn't work. Try again or use your password." );
            return;

        } catch ( passkeyUnavailable e ) {

            // The provider is broken: refuse, but do not count it against the visitor's IP.
            relocateToLogin( prc, target, "We could not check your passkey right now. Please use your password." );
            return;

        }

        try {

            loginService.completeLogin( user, {
                "via"        : "passkey",
                "rememberMe" : rememberMe
            } );

        } catch ( notAuthenticatable e ) {

            announce( "onLoginAttempt", {
                "username" : user.getUsername(),
                "success"  : false,
                "message"  : "Authentication denied by canAuthenticate()"
            } );

            var args = parseRelocation( settings.relocate.onAuthenticationDenied );
            args[ "queryString" ] = "username=#urlEncodedFormat( user.getUsername() )#";
            relocate( argumentCollection = args );
            return;

        }

        announce( "onLoginAttempt", {
            "username" : user.getUsername(),
            "success"  : true,
            "message"  : "Login Successful (passkey)"
        } );

        relocate( argumentCollection = parseRelocation( target ) );
        return;

    }


    /**
     * parseCredential
     *
     * Turns the posted credential JSON into a struct. Returns `{}` when it is
     * missing, too large, not JSON, or not shaped like a PublicKeyCredential
     * (`type` "public-key", `id` equal to `rawId`, a `response` struct).
     *
     * @raw The posted `credential` value.
     */
    private struct function parseCredential( required any raw ) {

        if (
            !isSimpleValue( arguments.raw ) ||
            !len( arguments.raw ) ||
            len( arguments.raw ) > variables.MAX_CREDENTIAL_LENGTH
        ) {
            return {};
        }

        var parsed = "";

        try {
            parsed = deserializeJSON( arguments.raw );
        } catch ( any e ) {
            return {};
        }

        if (
            !isStruct( parsed ) ||
            !parsed.keyExists( "type" ) || !isSimpleValue( parsed.type ) || compare( parsed.type, "public-key" ) != 0 ||
            !parsed.keyExists( "id" ) || !isSimpleValue( parsed.id ) || !len( parsed.id ) ||
            !parsed.keyExists( "rawId" ) || !isSimpleValue( parsed.rawId ) || compare( parsed.id, parsed.rawId ) != 0 ||
            !parsed.keyExists( "response" ) || !isStruct( parsed.response )
        ) {
            return {};
        }

        return parsed;

    }


    /**
     * resolvePasskeyTarget
     *
     * Returns the safe post-login destination for a posted `target`, through
     * `LoginService.resolveRedirectTarget()`, the one home for that decision.
     *
     * @rc The request collection.
     */
    private string function resolvePasskeyTarget( required struct rc ) {

        if ( !settings.relocate.honorReturnTarget ) {
            return settings.relocate.onLogin;
        }

        var candidate = ( arguments.rc.keyExists( "target" ) && isSimpleValue( arguments.rc.target ) )
            ? trim( arguments.rc.target )
            : "";

        return loginService.resolveRedirectTarget(
            target       = candidate,
            allowedHosts = settings.relocate.allowedRedirectHosts,
            fallback     = settings.relocate.onLogin
        );

    }


    /**
     * relocateToLogin
     *
     * Shows an error and sends the browser back to the login form, keeping
     * the return target.
     *
     * @prc     The private request collection.
     * @target  The resolved return target.
     * @message The message to show.
     */
    private void function relocateToLogin( required struct prc, required string target, required string message ) {

        cbMessagebox().setMessage( type = "error", message = arguments.message );

        relocate(
            event       = "#arguments.prc.entryPoint#.",
            queryString = "target=#urlEncodedFormat( arguments.target )#"
        );

    }

}
