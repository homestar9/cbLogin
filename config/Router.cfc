component {

	function configure(){
		
        // route( "/index" ).toRedirect( "main." ); <-- not sure if I need this?
        
        // logouts
        newRoute( "/logout/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/logout/" ).to( "logout.index" );

        // password reset enable
        newRoute( "/reset/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/reset/" ).to( "reset.index" );

        // password reset update
        newRoute( "/update/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/update/" ).to( "update.index" );

        // two-factor code page (the second login step)
        newRoute( "/two-factor/send/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/two-factor/send/" ).to( "twoFactor.send" );
        newRoute( "/two-factor/finish/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/two-factor/finish/" ).to( "twoFactor.finish" );
        newRoute( "/two-factor/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/two-factor/" ).to( "twoFactor.index" );

        // passkey sign-in: the challenge (JSON) and the sign-in POST
        newRoute( "/passkey/options/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/passkey/options/" ).to( "passkeys.options" );
        newRoute( "/passkey/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/passkey/" ).to( "passkeys.index" );

        // single sign-on: the button POST that leaves for the identity provider, and the
        // GET the identity provider sends the browser back to
        newRoute( "/sso/start/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/sso/start/" ).to( "sso.start" );
        newRoute( "/sso/callback/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/sso/callback/" ).to( "sso.callback" );

        // catch all for missing pages
        newRoute( "/:anything" ).to( "errors.onMissingPage" );

        // default: login
        newRoute( "/" ).to( "main.index" );
        
	}

    /**
     * newRoute
     * Auto sets valuePairTranslation to false for all routes.
     * @param pattern
     */
    private function newRoute( required string pattern ) {
        return route( arguments.pattern ).valuePairTranslation( false );
    }

}
