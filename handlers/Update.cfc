component 
    extends="BaseHandler"
    hint="I handle password resets (I do the actual saving/updating)"
{

    /**
     * preHandler
     *
     * Runs the module security checks before each password update action.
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
     * Validates the reset link, loads its user, and prepares or processes the
     * password update form.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    public function index( event, rc, prc ) {

        param name="rc.emailAddress" default="";
        param name="rc.key" default="";
        param name="rc.newPassword" default="";
        param name="rc.newPasswordConfirm" default="";

        // Redirect authenticated users and return because `relocate()` does not
        // stop the current ColdBox action.
        if ( auth().isLoggedIn() ) {
            relocate( argumentCollection = parseRelocation( settings.relocate.onAlreadyLoggedIn ) );
            return;
        }

        try {

            // Validate the email address and reset key before loading the user.
            validateOrFail(
                target = rc,
                constraints = {
                    "emailAddress": {
                        "required": true,
                        "type": "email",
                        "size": "1..128"
                    },
                    "key": {
                        "required": true
                    }
                }
            );

            // Load the user only when the reset key is valid and unexpired.
            prc.user = loginService.getUserByPasswordResetKeyOrFail( rc.emailAddress, rc.key );

        // Use the same message for missing or invalid reset-link values.
        } catch( validationException e ) {

            cbMessagebox().setMessage(
                type="error",
                message = "I was unable to find a password reset request or the request has expired. Please try again or contact us for assistance."
            );

            relocate( argumentCollection = parseRelocation( settings.relocate.onUpdateInvalidKey ) );
            return;

        // Report and audit an unknown, mismatched, or expired reset key.
        } catch ( invalidKey e ) {

            cbMessagebox().setMessage(
                type="error",
                message = "I was unable to find a password reset request or the request has expired. Please try again or contact us for assistance."
            );

            announce( "onPasswordUpdateAttempt", {
                "emailAddress": rc.emailAddress,
                "success": false,
                "message": "Failed to produce a valid email address and password reset key"
            } );

            relocate( argumentCollection = parseRelocation( settings.relocate.onUpdateInvalidKey ) );
            return;

        }

        // Process the form only after loading a user with a valid reset key.
        handleForm( event, rc, prc );

        prc.scripts.append( "resources/js/update-index.js" );
        prc.pageTitle = "Reset your Password";
        // Give the update form the configured password length limits.
        prc.passwordSettings = {
            "minLength": settings.password.minSize,
            "maxLength": settings.password.maxSize
        };
        event.setView( getViewConfig( "updateIndex" ) );

    }

    /**
     * handleForm
     *
     * Validates and saves a new password for the user loaded by `index`.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection containing the loaded user.
     */
    private function handleForm( event, rc, prc ) {

        // Treat only POST as a submission. OriginGuard must remove a forged
        // `_method`, or a browser GET can enter this branch and update a password.
        if ( event.getHTTPMethod() == "POST" ) {

            try {

                // Validate the new password and confirmation.
                validateOrFail(
                    target = rc,
                    constraints = {
                        "newPassword": {
                            "required": true,
                            "size": "#settings.password.minSize#..#settings.password.maxSize#"
                        },
                        "newPasswordConfirm": {
                            "required": true,
                            "sameAs": "newPassword"
                        }
                    } 
                );
                
                // Ask the host User to persist the new password.
                prc.user.updatePassword( rc.newPassword );

                // A new password ends every known device, so the next sign-in from any
                // browser asks for a device code. The password is already saved, so a
                // store failure is only logged (by revokeKnownDevices()).
                if ( loginService.revokeKnownDevices( prc.user ) ) {
                    loginService.createAttempt(
                        username = rc.emailAddress,
                        success  = true,
                        event    = event.getCurrentEvent(),
                        message  = "Known devices revoked after password change"
                    );
                }

                // Notify audit and throttling listeners after the password is saved.
                announce( "onPasswordUpdateAttempt", {
                    "emailAddress": rc.emailAddress,
                    "success": true,
                    "message": "Password reset successful."
                } );

                // Log confirmation-email failures without changing the saved update result.
                try {
                    loginService.sendPasswordUpdatedConfirmation( rc.emailAddress, prc.user );
                } catch ( any e ) {
                    writeLog(
                        text = "Login module: failed to send password-updated confirmation email to #rc.emailAddress#: #e.message# #e.detail#",
                        type = "error",
                        log  = "application"
                    );
                }

                // Show the success message after the redirect.
				cbMessagebox().setMessage(
					type="success",
					message = "You have successfully updated your password."
				);

                relocate( argumentCollection = parseRelocation( settings.relocate.onUpdateComplete ) );

            } catch( validationException e ) {
                
                handleValidationException(
                    prc = prc,
                    exception = e,
                    setMessage = true
                );

            }

        }

    }

}
