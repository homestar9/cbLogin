/**
 * LoginSecurity
 *
 * Recalls remembered users before host security checks. It also prepares
 * throttling state and records login, password-reset, password-update, and
 * logout attempts.
 */
component 
    hint="I am an interceptor that handles application lifecylce events."
{

    property name="environment" inject="coldbox:setting:environment";
    property name="settings" inject="coldbox:modulesettings:cblogin";
    property name="logger" inject="logbox:logger:{this}";
    property name="loginService" inject="LoginService@cblogin";
    property name="deviceVerification" inject="DeviceVerification@cblogin";


    /**
     * onRequestCapture
     *
     * Recalls a user after routing and flash inflation but before event-cache
     * checks and `preProcess`. The recall must run before host security
     * interceptors check `isLoggedIn()`, or they can reject a remembered user.
     * Routing has already set the event name used for audit records.
     *
     * Do not move this to `preProcess`. No behavioral spec would fail, because
     * the harness has no firewall. Only the registration spec in
     * `LoginSecurityInterceptorTest` catches it.
     *
     * @event  The current ColdBox RequestContext.
     * @data   The intercept data struct (empty for this point).
     * @buffer The interceptor string buffer (unused, part of the signature).
     * @rc     The request collection.
     * @prc    The private request collection.
     */
    function onRequestCapture( event, data, buffer, rc, prc ) {

        // This does nothing when the optional remember-me service is not configured.
        loginService.attemptRememberMeRecall( arguments.event );

    }


    /**
     * onLoginSecurityCheck
     *
     * Loads IP-blocking and human-verification state before a login, reset, or
     * update action runs.
     *
     * @event  The current ColdBox RequestContext.
     * @data   The intercept data struct (empty for this point).
     * @buffer The interceptor string buffer (unused).
     * @rc     The request collection.
     * @prc    The private request collection.
     */
    function onLoginSecurityCheck( event, data, buffer, rc, prc ) {

        // With device verification on, a missing or broken store setting throws
        // login.MissingDeviceStore here, on the first login request, the way a
        // missing audit service does. Outside any catch, so it cannot be swallowed
        // by the sign-in's fail-open paths.
        if ( deviceVerification.isEnabled() ) {
            deviceVerification.getStore();
        }

        // With IP blocking disabled, existing block rows are ignored too, so turning
        // the setting off stops every 403 rather than only new blocks.
        if ( settings.security.enableBlockedIp ) {

            // Use LoginService so blocking and audit records use the same client IP.
            var blockInfo = loginService.getBlockedIp( loginService.getIpAddress() );

            if ( blockInfo.active ) {
                prc.blocked = true;
                prc.blockInfo = blockInfo;
                // The setting must include the module because this code runs in an interceptor.
                event.overrideEvent( settings.relocate.onBlockedRequest );
            }

        }

        // Load the failed-attempt count used by the remaining security checks.
        prc.failedAttemptCount = loginService.getFailedAttemptCount();

        // Expose a configured verifier to the handlers, forms, and layout.
        var humanVerifier = loginService.getHumanVerifier();
        if ( isObject( humanVerifier ) ) {
            prc.humanVerifier = humanVerifier;
        }

        // Decide whether the current failure count requires a human check.
        prc.humanCheckRequired = loginService.isHumanCheckRequired( prc.failedAttemptCount );

        // Calculate how many more failed attempts are allowed.
        prc.attemptsRemaining = loginService.getRemainingAttempts( prc.failedAttemptCount );

    }

    /**
     * onLoginAttempt
     *
     * Blocks the client IP when a failed attempt reaches the configured limit,
     * then records the attempt.
     *
     * @event  The current ColdBox RequestContext.
     * @data   The attempt data: username, success, and message.
     * @buffer The interceptor string buffer (unused).
     * @rc     The request collection.
     * @prc    The private request collection.
     */
    function onLoginAttempt( event, data, buffer, rc, prc ) {

        // Block the IP when this failure reaches the limit.
        if ( 
            !data.success && 
            loginService.shouldBlockIp( prc.failedAttemptCount + 1 )
        ) {
            prc.blockInfo = loginService.blockIp( loginService.getIpAddress() );
            prc.blocked = true;
            data.message = listAppend( data.message, "You have been blocked for #prc.blockInfo.timeRemaining#" );
        }
        
        loginService.createAttempt(
            username = data.username,
            success = data.success,
            event = event.getCurrentEvent(),
            message = data.message
        );

    }

    /**
     * onPasswordResetAttempt
     *
     * Records a submitted password-reset request using its email address as
     * the audit username.
     *
     * @event  The current ColdBox RequestContext.
     * @data   The attempt data: emailAddress, success, and message.
     * @buffer The interceptor string buffer (unused).
     * @rc     The request collection.
     * @prc    The private request collection.
     */
    function onPasswordResetAttempt( event, data, buffer, rc, prc ) {
        recordEmailAttempt( argumentCollection = arguments );
    }

    /**
     * onPasswordUpdateAttempt
     *
     * Records a password-update result using its email address as the audit
     * username.
     *
     * @event  The current ColdBox RequestContext.
     * @data   The attempt data: emailAddress, success, and message.
     * @buffer The interceptor string buffer (unused).
     * @rc     The request collection.
     * @prc    The private request collection.
     */
    function onPasswordUpdateAttempt( event, data, buffer, rc, prc ) {
        recordEmailAttempt( argumentCollection = arguments );
    }

    /**
     * recordEmailAttempt
     *
     * Copies `emailAddress` to `username`, then applies the login attempt's
     * blocking and audit behavior.
     *
     * @event         The ColdBox RequestContext.
     * @data          The attempt data: emailAddress, success, and message.
     * @buffer        The interceptor string buffer (unused).
     * @rc            The request collection.
     * @prc           The private request collection.
     */
    private function recordEmailAttempt( event, data, buffer, rc, prc ) {
        data.username = data.emailAddress;
        onLoginAttempt( argumentCollection = arguments );
    }

    /**
     * onLogOut
     *
     * Records the result of a logout request.
     *
     * @event The current ColdBox RequestContext.
     * @data  The logout data: username, success, and message.
     */
    function onLogOut( event, data ) {

        loginService.createAttempt(
            username = data.username,
            success = data.success,
            event = event.getCurrentEvent(),
            message = data.message
        );

    }

}
