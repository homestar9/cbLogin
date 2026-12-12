component {

    property name="html" inject="HtmlHelper@coldbox";
    property name="LoginService" inject="LoginService@cblogin";
    property name="settings" inject="coldbox:modulesettings:cblogin";
    

    include "../udf/trimScope.cfm";
    include "../udf/parseRelocation.cfm";


    /**
     * aroundHandler
     *
     * Prepares shared request data, runs the requested action, and handles
     * known request and validation errors.
     *
     * @event          The current request context.
     * @targetAction   The handler action to run.
     * @eventArguments Extra arguments to pass to the action.
     * @rc             The request collection.
     * @prc            The private request collection.
     */
    function aroundHandler( event, targetAction, eventArguments, rc, prc ) {
        
        // Apply the shared login layout data before the action runs.
        LoginService.applyLayout( arguments.event, arguments.prc );

        event.setHTTPHeader( "200", "Ok" );

        prc.entryPoint = event.getModuleEntryPoint( "cblogin" );
        // Let views use host-configured view paths.
        prc.viewConfig = settings.views;

        try{

            // Prepare the arguments for the action.
            var args = {
                event = arguments.event,
                rc    = arguments.rc,
                prc   = arguments.prc
            };

            structAppend( args, eventArguments );

            // Run the action with the completed argument collection.
            return arguments.targetAction( argumentCollection=args );

        } catch ( BadRequest e ) {

            return runEvent( 
                event = "cblogin:errors.onBadRequest",
                eventArguments = {
                    "exception": e
                }
            );
    
        } catch ( NotFound e ) {

            return runEvent( 
                event = "cblogin:errors.onMissingPage",
                eventArguments = {
                    "exception": e
                }
            );

        } catch ( EntityNotFound e ) {

            return runEvent( 
                event = "cblogin:errors.onMissingPage",
                eventArguments = {
                    "exception": e
                }
            );

        } catch( validationException e ) {
            handleValidationException(
                prc = arguments.prc,
                exception = e,
                setMessage = true
            );
        }

    }


    /**
     * handleValidationException
     *
     * Copies field errors from a cbValidation exception into `prc`. It can also
     * add the messages to cbMessageBox for the next rendered view.
     *
     * @prc        The private request collection to update.
     * @exception  The validation exception containing serialized field errors.
     * @setMessage Whether to add the errors to cbMessageBox.
     */
    private function handleValidationException( required struct prc, required any exception, boolean setMessage = true ) {

        var result = deserializeJson( arguments.exception.extendedInfo );
        prc.errorFields = [];
        prc.errorMessages = [];
        prc.error = true;

        result.each( function( key, value ) {

            prc.errorFields.append( key );
            value.each( function( item ) {
                prc.errorMessages.append( item.message );
            } );

        } );
        
        if ( arguments.setMessage ) {

            cbMessagebox().setMessage(
                type="error",
                message = prc.errorMessages
            );

        }

        return {
            "errorFields": prc.errorFields,
            "errorMessages": prc.errorMessages
        };

    }


    /**
     * verifyHumanOrFail
     *
     * Runs the configured human verifier once the failed-attempt threshold is
     * reached. A failed check throws a `ValidationException` in the same shape
     * cbValidation uses, so `handleValidationException()` reports it as the
     * `humanVerification` field.
     *
     * This is deliberately NOT a cbValidation rule. cbValidation skips a `udf`
     * rule when the field is empty, and no challenge widget posts a field named
     * `humanVerification` (reCAPTCHA posts `g-recaptcha-response`, for example).
     * As a rule, the verifier never ran at all.
     *
     * @rc  The request data passed to the verifier.
     * @prc The private request data containing the verifier state.
     */
    private void function verifyHumanOrFail( required struct rc, required struct prc ) {

        // Skip verification until the failed-attempt threshold is reached.
        if ( !arguments.prc.humanCheckRequired ) {
            return;
        }

        if ( arguments.prc.humanVerifier.validateResponse( arguments.rc ) ) {
            return;
        }

        // Quoted keys keep their case on Adobe CF.
        throw(
            type         = "ValidationException",
            message      = "Human verification failed",
            extendedInfo = serializeJSON( {
                "humanVerification": [ { "message": "Please prove that you are human" } ]
            } )
        );

    }


    /**
     * onInvalidHTTPMethod
     *
     * Returns 405 when an action receives a method outside `this.allowedMethods`.
     * Without this handler, ColdBox returns 500. ColdBox checks the spoofable
     * `_method` value, so OriginGuard must remove forged values before this check.
     *
     * @event          The request context.
     * @rc             The request collection.
     * @prc            The private request collection.
     * @faultAction    The action that was called with a disallowed method.
     * @eventArguments Extra arguments ColdBox forwards from the caller.
     */
    function onInvalidHTTPMethod( event, rc, prc, faultAction = "", eventArguments = {} ) {
        return event.renderData(
            type       = "html",
            data       = "<h1>405 Method Not Allowed</h1><p>That action cannot be reached with an HTTP #encodeForHtml( event.getHTTPMethod() )# request.</p>",
            statusCode = 405,
            statusText = "Method Not Allowed"
        );
    }


    /**
     * getViewConfig
     *
     * Looks up a view path from the module's `settings.views` map.
     *
     * @key The view setting key, such as `mainForm` or `errorsOnMissingPage`.
     */
    private string function getViewConfig( required string key ) {
        if ( !settings.views.keyExists( arguments.key ) ) {
            throw(
                type    = "login.UnknownViewConfigKey",
                message = "No view configured for key '#arguments.key#'. Configured keys: #structKeyList( settings.views )#."
            );
        }
        return settings.views[ arguments.key ];
    }


    /**
     * twoFactorStep
     *
     * Names what the pending login waits on, for audit messages: "code" on
     * the code page, "set-up" when the host's set-up page comes next.
     */
    private string function twoFactorStep() {
        return loginService.getTwoFactorStage( loginService.getPendingTwoFactor() ) == "enrol" ? "set-up" : "code";
    }


}
