component
    extends="BaseHandler"
    hint="I handle device verification: the sign-in code emailed for a browser a user has not used before"
{

    property name="deviceVerification" inject="DeviceVerification@cblogin";

    // Sending a code changes state, so it is POST-only. A GET answers 405.
    // (ColdBox checks the spoofable `_method`; see OriginGuard in the README.)
    this.allowedMethods = { send : "POST" };


    /**
     * preHandler
     *
     * Runs the module security checks before each action, so a blocked IP
     * cannot reach the code page and the failed-attempt count is loaded.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function preHandler( event, rc, prc ) {

        announce( "onLoginSecurityCheck", {} );

    }


    /**
     * index
     *
     * Shows the code page for a pending sign-in from a new device, and checks
     * a submitted code.
     *
     * A right code logs the user in through `LoginService.completeLogin()`,
     * marks this browser as known, and announces `onDeviceVerified`. A wrong
     * code is announced as a failed login attempt, so the IP throttle applies
     * to guessing. The last allowed wrong code ends the pending sign-in.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function index( event, rc, prc ) {

        param rc.code = "";

        prc.pageTitle = settings.deviceVerification.title;
        prc.success = false;

        if ( !loadPending( event, rc, prc ) ) {
            return;
        }

        event.setView( getViewConfig( "deviceChecksIndex" ) );

        // Treat only POST as a submission. OriginGuard must remove a forged
        // `_method`, or a browser GET can enter this branch and submit a code.
        if ( event.getHTTPMethod() != "POST" ) {
            return;
        }

        var user = prc.deviceCheck.user;
        // People type "123 456" or "123-456". An oversized value is simply wrong.
        var code = isSimpleValue( rc.code ) ? reReplace( trim( rc.code ), "[\s-]", "", "all" ) : "";
        if ( len( code ) > 64 ) {
            code = "";
        }

        var outcome = loginService.verifyDeviceCode( code );

        if ( outcome.result == "missing" ) {
            relocateToLogin( prc );
            return;
        }

        if ( outcome.result != "ok" ) {

            // Announced here, not in a `finally`: engines differ on running a
            // `finally` after the abort that relocate() performs.
            announce( "onLoginAttempt", {
                "username" : user.getUsername(),
                "success"  : false,
                "message"  : outcome.result == "exhausted" ? "Device code rejected, no tries left" : "Device code rejected"
            } );

            if ( outcome.result == "exhausted" ) {
                cbMessagebox().setMessage(
                    type    = "error",
                    message = "That code was not accepted, and there are no tries left. Please sign in again."
                );
                relocateToLogin( prc );
                return;
            }

            // One message for every reason (wrong, expired, reused).
            cbMessagebox().setMessage(
                type    = "error",
                message = "That code was not accepted. Please try again."
            );
            return;

        }

        var pending = outcome.pending;

        try {

            loginService.completeLogin( user, {
                "via"        : pending.via,
                "rememberMe" : pending.rememberMe
            } );

        } catch ( notAuthenticatable e ) {

            // The account was suspended between the password and the code.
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

        // After the login, so a store error can never undo it. "" when the store failed.
        var deviceId = deviceVerification.rememberDevice( user );

        prc.success = true;

        if ( len( deviceId ) ) {
            announce( "onDeviceVerified", {
                "user"     : user,
                "deviceId" : deviceId,
                "ip"       : loginService.getIpAddress()
            } );
        }

        announce( "onLoginAttempt", {
            "username" : user.getUsername(),
            "success"  : true,
            "message"  : "Login Successful (new device verified)"
        } );

        // The target was made safe by Main.resolveTarget() and kept server-side since.
        relocate( argumentCollection = parseRelocation(
            len( pending.target ) ? pending.target : settings.relocate.onLogin
        ) );
        return;

    }


    /**
     * send
     *
     * Emails a new sign-in code for the pending sign-in, then goes back to the
     * code page. POST-only. Not announced as an attempt: sends are capped per
     * user by the device store, and counting them against the IP would block
     * an office behind one address on the day the feature is turned on.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function send( event, rc, prc ) {

        if ( !loadPending( event, rc, prc ) ) {
            return;
        }

        var result = loginService.resendDeviceCode();

        if ( result == "missing" ) {
            relocateToLogin( prc );
            return;
        }

        if ( result == "sent" ) {
            cbMessagebox().setMessage( type = "success", message = "We sent you a new code." );
        } else if ( result == "limited" ) {
            cbMessagebox().setMessage( type = "error", message = "Too many sign-in codes were sent. Please try again later." );
        } else {
            cbMessagebox().setMessage( type = "error", message = "We could not send a new code. Please try again in a moment." );
        }

        relocateToDeviceCheck( prc );
        return;

    }


    /**
     * loadPending
     *
     * Loads the pending sign-in and its user into `prc.deviceCheck`. Returns
     * false after relocating (or throwing `NotFound`) when there is nothing
     * to check here.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    private boolean function loadPending( event, rc, prc ) {

        // The routes do not exist while the feature is off.
        if ( !deviceVerification.isEnabled() ) {
            throw( type = "NotFound", message = "Device verification is off." );
        }

        // A blocked IP is being sent to the 403 page by the security check.
        if ( prc.keyExists( "blocked" ) && prc.blocked ) {
            return false;
        }

        // A stale pending sign-in must never replace a live session.
        if ( loginService.isLoggedIn() ) {
            loginService.clearPendingTwoFactor();
            relocate( argumentCollection = parseRelocation( settings.relocate.onAlreadyLoggedIn ) );
            return false;
        }

        // Empty also when it expired. The user starts again at the password form.
        var pending = loginService.getPendingTwoFactor();

        if ( pending.isEmpty() ) {
            relocateToLogin( prc );
            return false;
        }

        // A two-factor sign-in belongs on its own pages.
        var stage = loginService.getTwoFactorStage( pending );

        if ( stage == "enrol" ) {
            relocateToEnrolment( prc );
            return false;
        }

        if ( stage != "device" ) {
            relocate( event = "#prc.entryPoint#.two-factor." );
            return false;
        }

        var user = loginService.getPendingTwoFactorUser( pending );

        if ( !user.isLoaded() ) {
            loginService.clearPendingTwoFactor();
            relocateToLogin( prc );
            return false;
        }

        prc.deviceCheck = {
            "pending" : pending,
            "user"    : user,
            "address" : loginService.getDeviceCodeAddress( user )
        };

        return true;

    }

}
