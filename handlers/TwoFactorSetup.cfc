component
    extends="BaseHandler"
    hint="I am the built-in set-up page of required two-factor set-up at login"
{

    // Starting, confirming and resending change state, so they are POST-only. A GET answers 405.
    // (ColdBox checks the spoofable `_method`; see OriginGuard in the README.)
    this.allowedMethods = { start : "POST", confirm : "POST", resend : "POST" };


    /**
     * preHandler
     *
     * Runs the module security checks before each action, so a blocked IP
     * cannot reach the set-up page and the failed-attempt count is loaded.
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
     * Shows the set-up page for a pending login in the enrol stage: the step
     * being set up when one is held, "set up" when the provider no longer
     * requires set-up, otherwise the method picker. Nobody is logged in here;
     * the user comes from `LoginService.getPendingEnrolment()`.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function index( event, rc, prc ) {

        if ( !loadEnrolment( event, rc, prc, true ) ) {
            return;
        }

        var enrolment = prc.setup.enrolment;
        var step      = loginService.getTwoFactorEnrolmentStep( enrolment.enrolmentId );

        if ( !step.isEmpty() ) {
            return showScreen( event, prc, "step", { "step" : step } );
        }

        try {

            // Asked on every visit: set-up may have been finished in this session already.
            if ( !loginService.requiresTwoFactorEnrolment( enrolment.user, { "via" : enrolment.via } ) ) {
                return showScreen( event, prc, "done" );
            }

            return showScreen( event, prc, "pick", {
                "methods" : loginService.getTwoFactorEnrolmentMethods( enrolment.user, { "via" : enrolment.via } )
            } );

        } catch ( twoFactorUnavailable e ) {

            // The provider is broken: end the pending login, as the code page does.
            loginService.clearPendingTwoFactor();
            cbMessagebox().setMessage(
                type    = "error",
                message = "We could not complete your login right now. Please try again later."
            );
            relocateToLogin( prc );
            return;

        }

    }


    /**
     * start
     *
     * Starts setting up the posted method (`methodId`, checked against the
     * provider's fresh list). A "phone" method without a posted `destination`
     * shows the phone number form first. An empty `methodId` forgets the held
     * step, so the picker shows again ("Use a different method"). POST-only.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function start( event, rc, prc ) {

        param rc.methodId    = "";
        param rc.destination = "";

        if ( !loadEnrolment( event, rc, prc ) ) {
            return;
        }

        var enrolment = prc.setup.enrolment;
        var requested = isSimpleValue( rc.methodId ) ? trim( rc.methodId ) : "";

        if ( !len( requested ) ) {
            loginService.clearTwoFactorEnrolmentStep();
            relocateToSetup( prc );
            return;
        }

        var methods = [];

        try {
            methods = loginService.getTwoFactorEnrolmentMethods( enrolment.user, { "via" : enrolment.via } );
        } catch ( twoFactorUnavailable e ) {
            cbMessagebox().setMessage(
                type    = "error",
                message = "We could not start the set-up right now. Please try again later."
            );
            relocateToSetup( prc );
            return;
        }

        // Only a method the provider just listed for this user is accepted.
        var method = {};
        for ( var item in methods ) {
            if ( compare( item.id, requested ) == 0 ) {
                method = item;
                break;
            }
        }

        if ( method.isEmpty() ) {
            cbMessagebox().setMessage(
                type    = "error",
                message = "That method is not available."
            );
            relocateToSetup( prc );
            return;
        }

        var destination = ( method.destination == "phone" && isSimpleValue( rc.destination ) ) ? trim( rc.destination ) : "";

        if ( method.destination == "phone" && !len( destination ) ) {
            return showScreen( event, prc, "destination", { "method" : method, "destination" : "" } );
        }

        if ( len( destination ) > 64 ) {
            cbMessagebox().setMessage( type = "error", message = "That phone number is too long." );
            return showScreen( event, prc, "destination", { "method" : method, "destination" : "" } );
        }

        try {

            loginService.startTwoFactorEnrolmentStep( enrolment, method.id, destination );

        } catch ( twoFactorInvalidDestination e ) {

            // The provider's own words, written to be shown.
            cbMessagebox().setMessage( type = "error", message = e.message );

            if ( method.destination == "phone" ) {
                return showScreen( event, prc, "destination", { "method" : method, "destination" : destination } );
            }

            relocateToSetup( prc );
            return;

        } catch ( twoFactorUnavailable e ) {

            cbMessagebox().setMessage(
                type    = "error",
                message = "We could not start the set-up right now. Please try again later."
            );
            relocateToSetup( prc );
            return;

        }

        relocateToSetup( prc );
        return;

    }


    /**
     * confirm
     *
     * Checks the code for the held step. A wrong code goes back to the same
     * step (the same QR code). A right code shows the recovery codes the
     * provider returned, straight from this response (they are never kept),
     * or ends the login at once when there are none. Wrong set-up codes are
     * not login attempts: the provider's lockout covers them. POST-only.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function confirm( event, rc, prc ) {

        param rc.code = "";

        if ( !loadEnrolment( event, rc, prc ) ) {
            return;
        }

        var enrolment = prc.setup.enrolment;
        var step      = loginService.getTwoFactorEnrolmentStep( enrolment.enrolmentId );

        if ( step.isEmpty() ) {
            relocateToSetup( prc );
            return;
        }

        var code = isSimpleValue( rc.code ) ? trim( rc.code ) : "";

        // People type "123 456" the way authenticator apps show it.
        if ( step.numeric ) {
            code = reReplace( code, "[\s-]", "", "all" );
        }

        if ( !len( code ) || len( code ) > 64 ) {
            cbMessagebox().setMessage( type = "error", message = "That code was not accepted. Please try again." );
            relocateToSetup( prc );
            return;
        }

        var result = {};

        try {
            result = loginService.confirmTwoFactorEnrolmentStep( enrolment, code );
        } catch ( twoFactorEnrolmentIncomplete e ) {
            relocateToSetup( prc );
            return;
        } catch ( twoFactorUnavailable e ) {
            cbMessagebox().setMessage(
                type    = "error",
                message = "We could not check your code right now. Please try again later."
            );
            relocateToSetup( prc );
            return;
        }

        if ( !result.confirmed ) {
            cbMessagebox().setMessage(
                type    = "error",
                message = len( result.message ) ? result.message : "That code was not accepted. Please try again."
            );
            relocateToSetup( prc );
            return;
        }

        // No codes to save: nothing more to show, so end the login now.
        if ( !result.recoveryCodes.len() ) {
            rc.enrolmentId = enrolment.enrolmentId;
            return finishEnrolment( event, rc, prc );
        }

        return showScreen( event, prc, "codes", { "recoveryCodes" : result.recoveryCodes } );

    }


    /**
     * resend
     *
     * Sends a new code for the held step, when the provider allows a resend.
     * Always ends by going back to the set-up page. POST-only.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function resend( event, rc, prc ) {

        if ( !loadEnrolment( event, rc, prc ) ) {
            return;
        }

        try {
            loginService.resendTwoFactorEnrolmentStep( prc.setup.enrolment );
            cbMessagebox().setMessage( type = "success", message = "We sent you a new code." );
        } catch ( twoFactorEnrolmentIncomplete e ) {
            // Nothing to resend: the page shows what it can.
        } catch ( twoFactorInvalidDestination e ) {
            cbMessagebox().setMessage( type = "error", message = e.message );
        } catch ( twoFactorUnavailable e ) {
            cbMessagebox().setMessage(
                type    = "error",
                message = "We could not send a code right now. Please try again later."
            );
        }

        relocateToSetup( prc );
        return;

    }


    /**
     * loadEnrolment
     *
     * Loads the pending set-up into `prc.setup.enrolment`, or relocates and
     * returns false. Every action sends `Cache-Control: no-store` (the page
     * shows a secret key and recovery codes) and stops for a blocked IP.
     *
     * The page answers 404 unless the built-in page is the one in use
     * (`twoFactor.enrolment.enabled` on, `twoFactor.enrolment.event` empty).
     *
     * POSTs must carry the `enrolmentId` the page was drawn with, so a
     * password typed in a second tab cannot swap the account between two
     * steps. The page itself reads the stored id.
     *
     * @event       The current request context.
     * @rc          The request collection.
     * @prc         The private request collection.
     * @useStoredId True to read the pending set-up without checking a posted id.
     */
    private boolean function loadEnrolment( event, rc, prc, boolean useStoredId = false ) {

        param rc.enrolmentId = "";

        // A blocked IP is being sent to the 403 page by the security check.
        if ( prc.keyExists( "blocked" ) && prc.blocked ) {
            return false;
        }

        event.setHTTPHeader( name = "Cache-Control", value = "no-store" );

        if ( loginService.getTwoFactorEnrolmentPage() != "builtin" ) {
            throw( type = "NotFound", message = "The built-in two-factor set-up page is off." );
        }

        // A stale pending login must never replace a live session.
        if ( loginService.isLoggedIn() ) {
            loginService.clearPendingTwoFactor();
            relocate( argumentCollection = parseRelocation( settings.relocate.onAlreadyLoggedIn ) );
            return false;
        }

        var enrolment = {};

        if ( arguments.useStoredId ) {
            enrolment = loginService.getPendingEnrolment();
        } else {
            var enrolmentId = isSimpleValue( rc.enrolmentId ) ? trim( rc.enrolmentId ) : "";
            // An empty id never matches: getPendingEnrolment( "" ) would skip the check.
            enrolment = len( enrolmentId ) ? loginService.getPendingEnrolment( enrolmentId ) : {};
        }

        if ( enrolment.isEmpty() ) {

            // A login still waiting on its code belongs on the code page.
            var pending = loginService.getPendingTwoFactor();
            if ( arguments.useStoredId && !pending.isEmpty() && loginService.getTwoFactorStage( pending ) == "code" ) {
                relocate( event = "#prc.entryPoint#.two-factor." );
                return false;
            }

            // A sign-in waiting on its device code belongs on that page.
            if ( arguments.useStoredId && !pending.isEmpty() && loginService.getTwoFactorStage( pending ) == "device" ) {
                relocateToDeviceCheck( prc );
                return false;
            }

            // Expired, logged out, or another tab started a new login. The other
            // tab's set-up is left alone.
            cbMessagebox().setMessage(
                type    = "warn",
                message = "Your sign-in timed out. Enter your password again."
            );
            relocateToLogin( prc );
            return false;

        }

        prc.setup = {
            "enrolment"   : enrolment,
            "secondsLeft" : loginService.secondsUntil( enrolment.expiresAt )
        };

        return true;

    }


    /**
     * showScreen
     *
     * Renders one screen of the set-up page in the login layout.
     *
     * @event  The current request context.
     * @prc    The private request collection.
     * @screen "pick", "destination", "step", "codes" or "done".
     * @data   What the screen shows (methods, method, step, recoveryCodes).
     */
    private function showScreen( event, prc, required string screen, struct data = {} ) {

        prc.setup.append( arguments.data );
        prc.setup[ "screen" ] = arguments.screen;
        prc.pageTitle = "Set up two-factor login";

        // The QR code, Copy and Download. A Vite entry key, resolved by mixr in the layout.
        prc.scripts.append( "resources/js/twofactorsetup-index.js" );

        event.setView( getViewConfig( "twoFactorSetupIndex" ) );

    }


    /**
     * relocateToSetup
     *
     * Sends the browser back to the set-up page.
     *
     * @prc The private request collection.
     */
    private void function relocateToSetup( required struct prc ) {
        relocate( event = "#arguments.prc.entryPoint#.two-factor.setup." );
    }

}
