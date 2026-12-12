component
    extends="BaseHandler"
    hint="I handle the second login step (two-factor authentication)"
{

    // Sending a code changes state, so it is POST-only. A GET answers 405.
    // (ColdBox checks the spoofable `_method`; see OriginGuard in the README.)
    this.allowedMethods = { send : "POST", finish : "POST" };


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
     * Shows the code page for a pending login and checks a submitted code.
     *
     * A right code finishes the login through `LoginService.completeLogin()`.
     * A wrong code is announced as a failed login attempt, so the existing IP
     * throttle and block apply to guessing.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function index( event, rc, prc ) {

        param rc.code = "";

        prc.pageTitle = settings.twoFactor.title;
        prc.success = false;

        if ( !loadChallenge( event, rc, prc ) ) {
            return;
        }

        event.setView( getViewConfig( "twoFactorIndex" ) );

        // Treat only POST as a submission. OriginGuard must remove a forged
        // `_method`, or a browser GET can enter this branch and submit a code.
        if ( event.getHTTPMethod() != "POST" ) {
            return;
        }

        var user    = prc.twoFactor.user;
        var method  = prc.twoFactor.method;
        var pending = prc.twoFactor.pending;
        var code    = isSimpleValue( rc.code ) ? trim( rc.code ) : "";

        // People type "123 456" the way authenticator apps show it.
        if ( method.numeric ) {
            code = reReplace( code, "[\s-]", "", "all" );
        }

        var verified = false;

        try {
            // An empty or oversized code is wrong without asking the provider.
            if ( len( code ) && len( code ) <= 64 ) {
                verified = loginService.verifyTwoFactorCode( user, method.id, code );
            }
        } catch ( twoFactorUnavailable e ) {
            // The provider is broken: refuse, but do not count it against the visitor's IP.
            cbMessagebox().setMessage(
                type    = "error",
                message = "We could not check your code right now. Please try again later."
            );
            return;
        }

        if ( verified ) {

            var enrolNext = false;

            try {
                // Asked again now, not stored at the first step, so the answer is current.
                enrolNext = loginService.requiresTwoFactorEnrolment( user, { "via" : pending.via } );
            } catch ( twoFactorUnavailable e ) {
                loginService.clearPendingTwoFactor();
                cbMessagebox().setMessage(
                    type    = "error",
                    message = "We could not complete your login right now. Please try again later."
                );
                relocateToLogin( prc );
                return;
            }

            if ( enrolNext ) {

                loginService.beginTwoFactorEnrolment( method.id );

                // Not a login yet, so no onLoginAttempt (a failure would throttle
                // honest users). One audit row, as Main writes for a password.
                loginService.createAttempt(
                    username = user.getUsername(),
                    success  = true,
                    event    = event.getCurrentEvent(),
                    message  = "Two-factor code accepted (#method.id#), set-up required"
                );

                relocateToEnrolment();
                return;

            }

        }

        if ( !verified ) {

            // Announced here, not in a `finally`: engines differ on running a
            // `finally` after the abort that relocate() performs.
            announce( "onLoginAttempt", {
                "username" : user.getUsername(),
                "success"  : false,
                "message"  : "Two-factor code rejected"
            } );

            // One message for every reason (wrong, expired, reused, locked out).
            cbMessagebox().setMessage(
                type    = "error",
                message = "That code was not accepted. Please try again."
            );
            return;

        }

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

        prc.success = true;

        announce( "onLoginAttempt", {
            "username" : user.getUsername(),
            "success"  : true,
            "message"  : "Login Successful (two-factor: #method.id#)"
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
     * Switches the pending login to another of the user's methods, and sends
     * a code when that method is delivered. Posting the current method again
     * is a resend. Always ends by going back to the code page.
     *
     * The module sets no send limit of its own. A limit kept in the session
     * could be reset by submitting the password again, so the provider owns it.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function send( event, rc, prc ) {

        param rc.methodId = "";

        if ( !loadChallenge( event, rc, prc ) ) {
            return;
        }

        // Only a method the provider just listed for this user is accepted.
        var requested = isSimpleValue( rc.methodId ) ? trim( rc.methodId ) : "";
        var match = prc.twoFactor.methods.filter( function( item ) {
            return compare( item.id, requested ) == 0;
        } );

        if ( !match.len() ) {
            cbMessagebox().setMessage(
                type    = "error",
                message = "That verification method is not available."
            );
            relocateToChallenge( prc );
            return;
        }

        var changes = { "methodId" : match[ 1 ].id, "sendFailed" : false };

        if ( match[ 1 ].delivered ) {

            changes.sendFailed = !loginService.sendTwoFactorCode( prc.twoFactor.user, match[ 1 ].id );

            if ( !changes.sendFailed ) {
                cbMessagebox().setMessage(
                    type    = "success",
                    message = "We sent you a new code."
                );
            }

        }

        loginService.updatePendingTwoFactor( changes );

        relocateToChallenge( prc );
        return;

    }


    /**
     * finish
     *
     * Ends a pending login after the host's set-up page confirmed a method
     * (required set-up at login). POST-only. The host's page posts here with
     * the `enrolmentId` it was drawn with.
     *
     * The login ends only when the provider no longer requires set-up. A
     * finish posted before set-up is done writes a failed audit row (so it
     * counts toward the IP throttle, as every non-success does) but is not
     * announced. A provider outage writes nothing, so it cannot block honest
     * users.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function finish( event, rc, prc ) {

        param rc.enrolmentId = "";

        // A blocked IP is being sent to the 403 page by the security check.
        if ( prc.keyExists( "blocked" ) && prc.blocked ) {
            return;
        }

        // A stale pending login must never replace a live session.
        if ( loginService.isLoggedIn() ) {
            loginService.clearPendingTwoFactor();
            relocate( argumentCollection = parseRelocation( settings.relocate.onAlreadyLoggedIn ) );
            return;
        }

        var enrolmentId = isSimpleValue( rc.enrolmentId ) ? trim( rc.enrolmentId ) : "";
        var finished    = {};

        // Read first: a denied user's pending login is gone by the time the catch runs.
        var pending     = loginService.getPendingTwoFactor();
        var pendingUser = pending.isEmpty() ? "" : loginService.getPendingTwoFactorUser( pending );
        var username    = ( isObject( pendingUser ) && pendingUser.isLoaded() ) ? pendingUser.getUsername() : "";

        try {

            finished = loginService.finishTwoFactorEnrolment( enrolmentId );

        } catch ( twoFactorEnrolmentIncomplete e ) {

            // Nothing left to set up here (expired, logged out, or another tab started a
            // new login): start again. The other tab's set-up page is unaffected.
            if ( !len( enrolmentId ) || loginService.getPendingEnrolment( enrolmentId ).isEmpty() ) {
                relocateToLogin( prc );
                return;
            }

            loginService.createAttempt(
                username = username,
                success  = false,
                event    = event.getCurrentEvent(),
                message  = "Two-factor set-up not finished"
            );

            cbMessagebox().setMessage(
                type    = "error",
                message = "Finish setting up two-factor login first."
            );
            relocateToEnrolment();
            return;

        } catch ( twoFactorUnavailable e ) {

            cbMessagebox().setMessage(
                type    = "error",
                message = "We could not complete your login right now. Please try again later."
            );
            relocateToEnrolment();
            return;

        } catch ( notAuthenticatable e ) {

            // The account was suspended during set-up. The pending login is already cleared.
            announce( "onLoginAttempt", {
                "username" : username,
                "success"  : false,
                "message"  : "Authentication denied by canAuthenticate()"
            } );

            var args = parseRelocation( settings.relocate.onAuthenticationDenied );
            args[ "queryString" ] = "username=#urlEncodedFormat( username )#";
            relocate( argumentCollection = args );
            return;

        }

        announce( "onLoginAttempt", {
            "username" : finished.user.getUsername(),
            "success"  : true,
            "message"  : "Login Successful (two-factor set up)"
        } );

        // The target was made safe by Main.resolveTarget() and kept server-side since.
        relocate( argumentCollection = parseRelocation(
            len( finished.target ) ? finished.target : settings.relocate.onLogin
        ) );
        return;

    }


    /**
     * loadChallenge
     *
     * Loads everything an action needs into `prc.twoFactor`: the pending
     * login, its user, the user's methods, and the method in use. Returns
     * false after relocating when there is nothing to challenge.
     *
     * The methods are asked for again on every request, so a method the user
     * no longer has cannot be used, and a posted method id is never trusted.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    private boolean function loadChallenge( event, rc, prc ) {

        // A blocked IP is being sent to the 403 page by the security check.
        if ( prc.keyExists( "blocked" ) && prc.blocked ) {
            return false;
        }

        // A stale pending login must never replace a live session.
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

        // Codes are done: the host's set-up page takes over. Checked before the
        // methods, because a user being set up may have none yet.
        if ( loginService.getTwoFactorStage( pending ) == "enrol" ) {
            relocateToEnrolment();
            return false;
        }

        var user = loginService.getPendingTwoFactorUser( pending );

        if ( !user.isLoaded() ) {
            loginService.clearPendingTwoFactor();
            relocateToLogin( prc );
            return false;
        }

        var methods = [];

        try {
            methods = loginService.getTwoFactorMethods( user, { "via" : pending.via } );
        } catch ( twoFactorUnavailable e ) {
            loginService.clearPendingTwoFactor();
            cbMessagebox().setMessage(
                type    = "error",
                message = "We could not complete your login right now. Please try again later."
            );
            relocateToLogin( prc );
            return false;
        }

        // The user no longer has a second step. Log in again the ordinary way.
        // Never move on to set-up from here: a provider that dropped its proof
        // method (send limit, lockout) would let the proof be skipped.
        if ( !methods.len() ) {
            loginService.clearPendingTwoFactor();
            relocateToLogin( prc );
            return false;
        }

        var current = methods.filter( function( item ) {
            return compare( item.id, pending.methodId ) == 0;
        } );

        // The chosen method went away: fall back to the user's first one.
        if ( !current.len() ) {
            current = [ methods[ 1 ] ];
            loginService.updatePendingTwoFactor( { "methodId" : methods[ 1 ].id, "sendFailed" : false } );
            pending.sendFailed = false;
        }

        prc.twoFactor = {
            "pending" : pending,
            "user"    : user,
            "methods" : methods,
            "method"  : current[ 1 ]
        };

        return true;

    }


    /**
     * relocateToChallenge
     *
     * Sends the browser back to the code page.
     *
     * @prc The private request collection.
     */
    private void function relocateToChallenge( required struct prc ) {
        relocate( event = "#arguments.prc.entryPoint#.two-factor." );
    }


    /**
     * relocateToEnrolment
     *
     * Sends the browser to the host's set-up page, `twoFactor.enrolment.event`
     * (an event or a URL).
     */
    private void function relocateToEnrolment() {
        relocate( argumentCollection = parseRelocation( settings.twoFactor.enrolment.event ) );
    }


    /**
     * relocateToLogin
     *
     * Sends the browser back to the password form.
     *
     * @prc The private request collection.
     */
    private void function relocateToLogin( required struct prc ) {
        relocate( event = "#arguments.prc.entryPoint#." );
    }

}
