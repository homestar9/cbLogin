component 
    extends="BaseHandler"
    hint="I handle password reset requests"
{

    /**
     * preHandler
     *
     * Runs the module security checks before each reset action.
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
     * Prepares the password reset request page and processes a submitted form.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    public function index( event, rc, prc ) {

        param name="rc.emailAddress" default="";
        prc.pageTitle = settings.reset.title;
        prc.scripts.append( "resources/js/reset-index.js" );

        event.setView( getViewConfig( "resetIndex" ) );

        // Redirect authenticated users away from the reset request page.
        if ( loginService.isLoggedIn() ) {
            relocate( argumentCollection = parseRelocation( settings.relocate.onAlreadyLoggedIn ) ) ;
        }

        handleForm( event, rc, prc );

    }


    /**
     * handleForm
     *
     * Validates a reset request, sends the email for a known account, and
     * announces the result without revealing whether the account exists.
     *
     * Every submitted request is announced with `success: false`, even when an
     * email was sent. A reset request is not an authentication success, and
     * counting it as a failure is what lets IP throttling limit how many reset
     * emails one client can trigger.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    private function handleForm( event, rc, prc ) {

        prc.success = false;

        // Treat only POST as a submission. OriginGuard must remove a forged
        // `_method`, or a browser GET can enter this branch and request a reset.
        if ( event.getHTTPMethod() == "POST" ) {

            try {

                validateOrFail(
                    target = rc,
                    constraints = {
                        "emailAddress": {
                            required: true,
                            type="email",
                            size="1..254" // Maximum accepted email length.
                        }
                    }
                );

                // Check the human challenge before any reset key is created.
                verifyHumanOrFail( rc = rc, prc = prc );

                try {
                    loginService.enablePasswordReset( rc.emailAddress );
                    // A reset email was sent if no exception was thrown.
                    prc.success = true;
                } catch ( EntityNotFound e ) {
                    // Keep the public response identical when no account matches.
                }

                // Notify audit and throttling listeners. Always a failure for throttling.
                announce( "onPasswordResetAttempt", {
                    "emailAddress": rc.emailAddress,
                    "success": false,
                    "message": "Password reset requested; the system #( prc.success ? 'found' : 'did not find' )# a match."
                } );

                cbMessagebox().setMessage(
                    type="success",
                    message = "If we found a matching account and you are authorized to access this website, you will receive an email shortly at #encodeForHtml( rc.emailAddress )# with a link to reset your password."
                );

                relocate( argumentCollection = parseRelocation( settings.relocate.onResetComplete ) );

            } catch( validationException e ) {
                
                handleValidationException(
                    prc = prc,
                    exception = e,
                    setMessage = true
                );

                // Count rejected requests too, including a failed human check.
                // This is announced here rather than in a `finally` because the
                // success path ends in relocate(), and engines differ on whether
                // a `finally` runs after the abort that relocate() performs.
                announce( "onPasswordResetAttempt", {
                    "emailAddress": rc.emailAddress,
                    "success": false,
                    "message": "Validation failed: " & prc.errorFields.toList()
                } );

            }
        
        }

    }
}
