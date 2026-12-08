component
    extends="BaseHandler"
    hint="I handle the module's error pages (blocked IP, bad request, missing page)"
{


    /**
     * index
     *
     * Returns a plain message when a request reaches the errors handler directly.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function index( event, rc, prc ) {
        return "You should not be here";
    }

    /**
     * onBlockedRequest
     *
     * Renders the configured 403 view for a blocked IP. When available,
     * `prc.blockInfo` supplies the remaining block time.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function onBlockedRequest( event, rc, prc ) {

        prc.pageTitle = "Forbidden";

        event.setView( getViewConfig( "errorsOnBlockedRequest" ) ).setHTTPHeader( "403", "Forbidden" );
        
        prc.message = "This IP address has been blocked.";

        if ( prc.keyExists( "blockInfo" ) && prc.blockInfo.active ) {
            prc.message = prc.message & " You may try again in #prc.blockInfo.timeRemaining#";
        }
        
        cbMessagebox().setMessage(
            type="error",
            message = prc.message
        );

    }

    /**
     * onBadRequest
     *
     * Returns a plain 400 response for malformed or invalid request data.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function onBadRequest( event, rc, prc ) {
        
        // Mark the response as a bad request.
        event.setHTTPHeader( "400", "Bad Request" );

        return "Bad Request";

    }

    /**
     * onMissingPage
     *
     * Renders the configured 404 view for missing module routes and actions.
     *
     * @event The current request context.
     * @rc    The request collection.
     * @prc   The private request collection.
     */
    function onMissingPage( event, rc, prc ) {
        
        prc.pageTitle = "Not Found";

        // Render the missing-page view with a 404 response.
        event.setView( getViewConfig( "errorsOnMissingPage" ) ).setHTTPHeader( "404", "Not Found" );
    }


}
