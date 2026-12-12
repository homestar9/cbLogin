component 
    extends="BaseHandler"
    hint="I handle login related events"
{

    /**
     * preIndex
     *
     * Runs the module security checks before the login action.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function preIndex( event, rc, prc ) {
        announce( "onLoginSecurityCheck", {} );
    }


    
    /**
     * index
     *
     * Prepares the login page, resolves its return target, and processes a
     * submitted login form.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function index( event, rc, prc ) {

        resolveTarget( event, rc, prc );
        param rc.rememberMe = false;
        param rc.username = "";

        prc.pageTitle = settings.login.title;
        prc.scripts.append( "resources/js/main-index.js" );
        // Shows the passkey button (views/main/_passkey.cfm). The challenge itself is
        // issued later, by a POST to Passkeys.options, when the script asks for it.
        prc.passkeysEnabled = loginService.hasPasskeyProvider();
        // The "Sign in with ..." buttons (views/main/_sso.cfm). Asked only of a visitor
        // who can use them; a broken provider returns [] and the password form stays.
        prc.ssoButtons = loginService.isLoggedIn() ? [] : loginService.getSsoButtons();

        // Prepare the Continue button for an authenticated visitor.
        // An empty URL hides the button.
        if ( loginService.isLoggedIn() ) {
            prc.continueUrl = loginService.resolveContinueUrl(
                target = len( trim( settings.alreadyLoggedIn.continueTarget ) )
                    ? settings.alreadyLoggedIn.continueTarget
                    : rc.target,
                event  = event
            );
        }

        event.setView( getViewConfig( "mainIndex" ) );

        handleForm( event, rc, prc );

    }


    /**
     * handleForm
     *
     * Validates and authenticates a submitted login form, then announces the
     * result for audit and throttling listeners.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    private function handleForm( event, rc, prc ) {

        var loginAttemptSuccess = false;
        var loginAttemptMessage = "";
        // False when this submit must not be recorded as a login attempt (see the two-factor catches).
        var announceAttempt = true;
        prc.success = false;
        
        // Treat only POST as a submission. OriginGuard must remove a forged
        // `_method`, or a browser GET can enter this branch and attempt a login.
        if (
            event.getHTTPMethod() == "POST" &&
            !loginService.isLoggedIn()
        ) {

            try {

                trimScope( rc );
                
                validateOrFail(
                    target = rc,
                    constraints = {
                        "username": { 
                            required: true, 
                            type: settings.username.type, 
                            size: "1..#settings.username.maxSize#" 
                        },
                        "password": {
                            required: true,
                            size: "1..#settings.password.maxSize#"
                        }
                    }
                );

                // Check the human challenge before the password is ever tried.
                verifyHumanOrFail( rc = rc, prc = prc );

                // Authenticate the validated credentials.
                loginService.authenticate( rc.username, rc.password );

                // Authentication succeeded if no exception was thrown.
                loginAttemptSuccess = true;
                loginAttemptMessage = "Login Successful";
                prc.success = true;
                
                // Save a remember-me token when the user selected the option.
                if ( 
                    settings.rememberMe.enabled && 
                    isBoolean( rc.rememberMe ) && 
                    rc.rememberMe 
                ) {
                    loginService.rememberMe( auth().getUserId() );
                }

                relocate( argumentCollection = parseRelocation( rc.target ) );

            } catch( invalidCredentials e ) {

                loginAttemptMessage = "Invalid credentials";
    
                prc.message = "Invalid credentials. Please check your login information and try again.";
                // Only warn about a block that can actually happen.
                if ( settings.security.enableBlockedIp && prc.attemptsRemaining <= 5 ) {
                    prc.message &= " You have #prc.attemptsRemaining# remaining before you will be blocked.";
                }
                
                cbMessagebox().setMessage(
                    type="error",
                    message = prc.message
                );
                
            } catch( notAuthenticatable e ) {

                loginAttemptMessage = "Authentication denied by canAuthenticate()";

                var args = parseRelocation( settings.relocate.onAuthenticationDenied );
                // Encode the username so it cannot inject extra query parameters into the redirect.
                args[ "queryString" ] = "username=#urlEncodedFormat( rc.username )#";

                relocate( argumentcollection = args );

            } catch( twoFactorRequired e ) {

                // The password was right, but nobody is logged in yet. That is neither
                // a success nor a failure, so onLoginAttempt is not announced: a failure
                // here would throttle every honest two-factor user.
                announceAttempt = false;

                holdPendingLogin(
                    event        = event,
                    rc           = rc,
                    auditMessage = "Password accepted, two-factor #twoFactorStep()# required",
                    nextEvent    = "#prc.entryPoint#.two-factor."
                );

            } catch( deviceVerificationRequired e ) {

                // The same hold as above: a sign-in code was emailed for a browser this
                // user has not used before. Not announced, for the same reason: on the
                // day the feature is turned on, every user is on a new device.
                announceAttempt = false;

                holdPendingLogin(
                    event        = event,
                    rc           = rc,
                    auditMessage = "Password accepted, new device code sent",
                    nextEvent    = "#prc.entryPoint#.device."
                );

            } catch( deviceCodeLimited e ) {

                // The store's per-user send cap was reached. Refused: letting the user in
                // would make the cap a way around the check. Not announced, but the failed
                // audit row counts toward the IP throttle, as every non-success does.
                announceAttempt = false;

                loginService.createAttempt(
                    username = rc.username,
                    success  = false,
                    event    = event.getCurrentEvent(),
                    message  = "Password accepted, new device code refused: too many codes sent"
                );

                cbMessagebox().setMessage(
                    type    = "error",
                    message = "Too many sign-in codes were sent. Please try again later."
                );

            } catch( twoFactorUnavailable e ) {

                // The provider is broken. Refuse the login (never skip the second
                // step), but do not count it against the visitor's IP.
                announceAttempt = false;

                cbMessagebox().setMessage(
                    type    = "error",
                    message = "We could not complete your login right now. Please try again later."
                );

            } catch( validationException e ) {
                
                handleValidationException(
                    prc = prc,
                    exception = e,
                    setMessage = true
                );

                // Name the failed fields so audit records of bot probes are readable.
                loginAttemptMessage = "Validation failed: " & prc.errorFields.toList();

            } finally {

                // Notify audit and throttling listeners after every submitted attempt,
                // except a login that is waiting on (or blocked by) the second step.
                if ( announceAttempt ) {
                    announce( "onLoginAttempt", {
                        "username": rc.username,
                        "success": loginAttemptSuccess,
                        "message": loginAttemptMessage
                    } );
                }

            }

        }

    }


    /**
     * holdPendingLogin
     *
     * Finishes a submit whose password was right but which owes one more step
     * (a two-factor code or set-up, or a device sign-in code): keeps the
     * return target and the remember-me choice on the pending login, writes
     * one audit row that does not count toward throttling, and relocates to
     * the step's page. A correct password that never gets its code is worth
     * seeing in the audit log.
     *
     * @event        The current request context.
     * @rc           The request collection.
     * @auditMessage The audit row's message. Names the step, so a device check
     *               is never written down as two-factor.
     * @nextEvent    The event of the step's page.
     */
    private void function holdPendingLogin(
        required any event,
        required struct rc,
        required string auditMessage,
        required string nextEvent
    ) {

        // The return target was already made safe by resolveTarget().
        loginService.updatePendingTwoFactor( {
            "target"     : arguments.rc.target,
            "rememberMe" : ( settings.rememberMe.enabled && isBoolean( arguments.rc.rememberMe ) && arguments.rc.rememberMe ) ? true : false
        } );

        loginService.createAttempt(
            username = arguments.rc.username,
            success  = true,
            event    = arguments.event.getCurrentEvent(),
            message  = arguments.auditMessage
        );

        // Built the same way the views build module links (see main/_form.cfm).
        relocate( event = arguments.nextEvent );

    }


    /**
     * resolveTarget
     *
     * Stores the safe post-login destination in `rc.target`. It prefers an
     * explicit target, then cbSecurity's `_securedUrl`, then `relocate.onLogin`.
     * Both GET and POST call this method, so a submitted hidden target is checked again.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    private function resolveTarget( event, rc, prc ) {

        // Use the configured landing page when return targets are disabled.
        if ( !settings.relocate.honorReturnTarget ) {
            param rc.target = settings.relocate.onLogin;
            return;
        }

        // Select the first available return target.
        var candidate = "";
        if ( rc.keyExists( "target" ) && len( trim( rc.target ) ) ) {
            candidate = trim( rc.target );
        } else if ( rc.keyExists( "_securedUrl" ) && len( trim( rc._securedUrl ) ) ) {
            candidate = trim( rc._securedUrl );
        } else if ( len( trim( flash.get( "_securedUrl", "" ) ) ) ) {
            candidate = trim( flash.get( "_securedUrl", "" ) );
        }

        // Normalize and validate the exact value used by the form and redirect.
        rc.target = loginService.resolveRedirectTarget(
            target       = candidate,
            allowedHosts = settings.relocate.allowedRedirectHosts,
            fallback     = settings.relocate.onLogin
        );

    }

}
