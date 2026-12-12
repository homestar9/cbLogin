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
        // the built-in set-up page of required set-up at login (before /two-factor/:anything)
        newRoute( "/two-factor/setup/start/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/two-factor/setup/start/" ).to( "twoFactorSetup.start" );
        newRoute( "/two-factor/setup/confirm/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/two-factor/setup/confirm/" ).to( "twoFactorSetup.confirm" );
        newRoute( "/two-factor/setup/resend/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/two-factor/setup/resend/" ).to( "twoFactorSetup.resend" );
        newRoute( "/two-factor/setup/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/two-factor/setup/" ).to( "twoFactorSetup.index" );
        newRoute( "/two-factor/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/two-factor/" ).to( "twoFactor.index" );

        // device verification: the code page for a sign-in from an unknown browser, and its resend POST
        newRoute( "/device/send/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/device/send/" ).to( "deviceChecks.send" );
        newRoute( "/device/:anything" ).to( "errors.onMissingPage" );
        newRoute( "/device/" ).to( "deviceChecks.index" );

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
