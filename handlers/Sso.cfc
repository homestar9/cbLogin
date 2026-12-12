component
    extends="BaseHandler"
    hint="I handle single sign-on (Sign in with Google and other identity providers)"
{

    // `start` changes state (it begins a sign-in), so it is POST-only and a GET
    // answers 405. `callback` must accept a GET: the identity provider sends the
    // browser back with one. The one-time, session-bound `state` protects it
    // instead. (ColdBox checks the spoofable `_method`; see OriginGuard in the README.)
    this.allowedMethods = { start : "POST" };


    /**
     * preHandler
     *
     * Runs the module security checks before each action, so a blocked IP
     * cannot start or finish a sign-in, and the failed-attempt count is loaded.
     *
     * There is deliberately no human check on this path. The identity provider
     * runs its own checks, and nothing here can be guessed. The IP block still
     * applies.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function preHandler( event, rc, prc ) {

        announce( "onLoginSecurityCheck", {} );

    }


    /**
     * start
     *
     * Begins a sign-in with the chosen identity provider and sends the browser
     * there. The return target is resolved now and kept in the session, never
     * in the URL. The callback URL is built from `email.linkBaseUrl` when it
     * is set, so a forged Host header cannot redirect the code elsewhere.
     *
     * An unknown provider id is a failed login attempt. A broken provider is
     * refused but not counted.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function start( event, rc, prc ) {

        if ( !loginService.hasSsoProvider() ) {
            throw( type = "NotFound", message = "Single sign-on is off." );
        }

        // A blocked IP is being sent to the 403 page by the security check.
        if ( prc.keyExists( "blocked" ) && prc.blocked ) {
            return;
        }

        if ( loginService.isLoggedIn() ) {
            relocate( argumentCollection = parseRelocation( settings.relocate.onAlreadyLoggedIn ) );
            return;
        }

        var target     = resolveSsoTarget( rc );
        var providerId = ( rc.keyExists( "provider" ) && isSimpleValue( rc.provider ) ) ? left( trim( rc.provider ), 50 ) : "";
        var signInUrl  = "";

        try {

            signInUrl = loginService.startSso(
                providerId  = providerId,
                target      = target,
                callbackUrl = loginService.buildEmailLink( "#prc.entryPoint#.sso.callback." )
            );

        } catch ( ssoRejected e ) {

            announce( "onLoginAttempt", {
                "username" : ssoUsername( providerId ),
                "success"  : false,
                "message"  : e.message
            } );

            relocateToLogin( prc, target, "That sign-in didn't work. Try again or use your password." );
            return;

        } catch ( ssoUnavailable e ) {

            relocateToLogin( prc, target, "We could not sign you in that way right now. Please try again later or use your password." );
            return;

        }

        // An outside URL, so ColdBox must not add its session token to it.
        relocate( URL = signInUrl, addToken = false );
        return;

    }


    /**
     * callback
     *
     * Finishes a sign-in when the identity provider sends the browser back.
     * The pending sign-in is removed from the session first, so a callback
     * works once. Then the `state` must match exactly, the provider must
     * accept the answer, and the user goes through the two-factor step when
     * they have one, or straight to `completeLogin()` with `via: "sso"`.
     *
     * Every refusal shows the same message, so nothing reveals whether an
     * account exists, and counts as a failed attempt. A broken provider or
     * two-factor provider is refused but not counted.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function callback( event, rc, prc ) {

        if ( !loginService.hasSsoProvider() ) {
            throw( type = "NotFound", message = "Single sign-on is off." );
        }

        if ( prc.keyExists( "blocked" ) && prc.blocked ) {
            return;
        }

        if ( loginService.isLoggedIn() ) {
            // A stale pending sign-in must never replace the current session.
            loginService.clearPendingSso();
            relocate( argumentCollection = parseRelocation( settings.relocate.onAlreadyLoggedIn ) );
            return;
        }

        var pending = loginService.takePendingSso();
        var target  = pending.keyExists( "target" ) ? pending.target : settings.relocate.onLogin;
        var user    = "";

        try {

            user = loginService.finishSso( pending, callbackParams( rc ) );

        } catch ( ssoRejected e ) {

            announce( "onLoginAttempt", {
                "username" : ssoUsername( pending.keyExists( "providerId" ) ? pending.providerId : "" ),
                "success"  : false,
                "message"  : e.message
            } );

            relocateToLogin( prc, target, "That sign-in didn't work. Try again or use your password." );
            return;

        } catch ( ssoUnavailable e ) {

            relocateToLogin( prc, target, "We could not sign you in that way right now. Please try again later or use your password." );
            return;

        }

        try {

            // The provider sees `via: "sso"`, so a host can skip its second step for
            // an identity provider that already asked for one.
            if ( loginService.startTwoFactorIfRequired( user, { "via" : "sso", "target" : target, "rememberMe" : false } ) ) {

                // Not announced: a failure would throttle honest users, a success
                // would be early. One audit row instead, as for a password.
                loginService.createAttempt(
                    username = user.getUsername(),
                    success  = true,
                    event    = event.getCurrentEvent(),
                    message  = "SSO accepted, two-factor #twoFactorStep()# required"
                );

                relocate( event = "#prc.entryPoint#.two-factor." );
                return;

            }

            loginService.completeLogin( user, { "via" : "sso" } );

        } catch ( twoFactorUnavailable e ) {

            // Never skip the second step; but an outage is not the visitor's fault.
            relocateToLogin( prc, target, "We could not complete your login right now. Please try again later." );
            return;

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
            "message"  : "Login Successful (sso)"
        } );

        relocate( argumentCollection = parseRelocation( target ) );
        return;

    }


    /**
     * callbackParams
     *
     * Returns the callback's simple request values for the provider (`code`,
     * `state`, `error`, `iss`, ...). Structs and arrays are left out.
     *
     * @rc The request collection.
     */
    private struct function callbackParams( required struct rc ) {

        var params = {};

        for ( var key in arguments.rc ) {
            if ( !isNull( arguments.rc[ key ] ) && isSimpleValue( arguments.rc[ key ] ) ) {
                params[ key ] = arguments.rc[ key ];
            }
        }

        return params;

    }


    /**
     * ssoUsername
     *
     * The username recorded for a refused sign-in, before any user is known:
     * `sso:<providerId>`, so the audit log shows which provider was used.
     *
     * @providerId The provider id, if known.
     */
    private string function ssoUsername( required string providerId ) {
        return "sso:" & reReplace( arguments.providerId, "[^a-z0-9_-]", "", "all" );
    }


    /**
     * resolveSsoTarget
     *
     * Returns the safe post-login destination for a posted `target`, through
     * `LoginService.resolveRedirectTarget()`, the one home for that decision.
     *
     * @rc The request collection.
     */
    private string function resolveSsoTarget( required struct rc ) {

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
