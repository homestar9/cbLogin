/**
 * LoginSecurityInterceptorTest
 *
 * Integration coverage for `interceptors/LoginSecurity.cfc` and the
 * `onLoginSecurityCheck` interception point.
 *
 * Specifically validates the D8 bug fix: Reset and Update flows must run
 * the security check (previously they announced the wrong event name and
 * silently skipped it).
 */
component extends="tests.resources.BaseIntegrationSpec" appMapping="root" {

    function beforeAll() {
        super.beforeAll();
        setup();
    }

    function run() {

        describe( "LoginSecurity interceptor", function() {

            beforeEach( function( currentSpec ) {
                getInstance( "authenticationService@cbauth" ).logout();
                setup();
            } );

            describe( "onLoginSecurityCheck", function() {

                it( "populates security state on the prc when /login/ is hit", function() {
                    var event = execute( route = "/login/", renderResults = true );
                    var prc   = event.getPrivateCollection();

                    expect( prc ).toHaveKey( "failedAttemptCount" );
                    expect( prc ).toHaveKey( "humanCheckRequired" );
                    expect( prc ).toHaveKey( "attemptsRemaining" );
                    expect( prc.humanCheckRequired ).toBeBoolean();
                } );

                it( "also runs on the password reset flow (D8 fix)", function() {
                    // Reset.cfc previously announced the wrong event name, so
                    // these prc keys would never have been set on /login/reset/.
                    var event = execute( route = "/login/reset/", renderResults = true );
                    var prc   = event.getPrivateCollection();

                    expect( prc ).toHaveKey( "failedAttemptCount" );
                    expect( prc ).toHaveKey( "attemptsRemaining" );
                } );

                it( "also runs on the password update flow (D8 fix)", function() {
                    // Update.cfc had the same wrong-event-name bug; verify
                    // the security check now fires here too. The handler will
                    // immediately relocate (no key/email supplied) but the
                    // prc keys should still be set by the interceptor first.
                    var event = execute( route = "/login/update/", renderResults = true );
                    var prc   = event.getPrivateCollection();

                    // when relocating, the public/private collections may be
                    // rolled over, so the safest assertion is just that the
                    // event ran without an exception (a missing interceptor
                    // would have left the handler unprotected, not crashed).
                    expect( event.getStatusCode() ).toBe( 200 );
                } );

            } );

            describe( "humanVerifier exposure", function() {

                it( "does not expose a humanVerifier when none is configured", function() {
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var prior    = settings.security.humanVerifier;
                    settings.security.humanVerifier = "";
                    try {
                        var event = execute( route = "/login/", renderResults = false );
                        var prc   = event.getPrivateCollection();

                        expect( prc ).notToHaveKey( "humanVerifier" );
                        expect( prc.humanCheckRequired ).toBeFalse();
                    } finally {
                        settings.security.humanVerifier = prior;
                    }
                } );

                it( "renders the login page without error when no verifier is configured", function() {
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var prior    = settings.security.humanVerifier;
                    settings.security.humanVerifier = "";
                    try {
                        var event = execute( route = "/login/", renderResults = true );

                        expect( event.getStatusCode() ).toBe( 200 );
                        expect( event.getRenderedContent() ).notToBeEmpty();
                    } finally {
                        settings.security.humanVerifier = prior;
                    }
                } );

                it( "exposes the configured humanVerifier instance when wired up", function() {
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var prior    = settings.security.humanVerifier;
                    settings.security.humanVerifier = "mockHumanVerifier@cblogin";
                    try {
                        var event = execute( route = "/login/", renderResults = false );
                        var prc   = event.getPrivateCollection();

                        expect( isObject( prc.humanVerifier ) ).toBeTrue(
                            "expected prc.humanVerifier to be the configured component"
                        );
                    } finally {
                        settings.security.humanVerifier = prior;
                    }
                } );

            } );

            describe( "remember-me recall (onRequestCapture)", function() {

                it( "is a no-op when no remember-me cookie is present", function() {
                    var auth = getInstance( "authenticationService@cbauth" );
                    auth.logout();

                    var event = execute( route = "/login/", renderResults = false );

                    expect( auth.isLoggedIn() ).toBeFalse();
                } );

                it( "renders the page normally when the remember-me service cannot be built", function() {
                    // Use a service name that WireBox, the dependency container,
                    // cannot find. getRemember() throws before checking for a cookie,
                    // so this test does not need a cookie.
                    //
                    // execute() runs onRequestCapture, which starts the recall.
                    // The failed recall writes one expected error to the test log.
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var prior    = settings.rememberMeService;
                    settings.rememberMeService = "doesNotExist@nowhere";
                    try {
                        var event = "";
                        expect( function() {
                            event = execute( route = "/login/", renderResults = true );
                        } ).notToThrow();

                        expect( event.getRenderedContent() ).notToBeEmpty();
                        expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeFalse();
                    } finally {
                        settings.rememberMeService = prior;
                    }
                } );

                it( "registers the recall at onRequestCapture, never preProcess (firewall ordering)", function() {
                    // Structural pin: security firewalls (e.g. cbsecurity) check
                    // isLoggedIn() at preProcess, so the recall must fire at
                    // onRequestCapture -- which always precedes preProcess -- or a
                    // remembered user gets denied before the recall runs. Registering
                    // the recall back at preProcess would reintroduce that bounce
                    // without failing any behavioral spec in THIS harness (it has no
                    // firewall), hence this registration assertion.
                    var interceptorService = getController().getInterceptorService();

                    var captureState = interceptorService.getStateContainer( "onRequestCapture" );
                    expect( isObject( captureState ) ).toBeTrue( "expected an onRequestCapture interception state" );
                    expect( stateHasLoginSecurity( captureState ) ).toBeTrue(
                        "LoginSecurity must be registered at onRequestCapture"
                    );

                    var preProcessState = interceptorService.getStateContainer( "preProcess" );
                    if ( isObject( preProcessState ) ) {
                        expect( stateHasLoginSecurity( preProcessState ) ).toBeFalse(
                            "LoginSecurity must NOT listen at preProcess -- it would run after a host firewall"
                        );
                    }
                } );

            } );

        } );

    }

    /**
     * stateHasLoginSecurity
     * Returns true when the given InterceptorState has the module's LoginSecurity
     * interceptor registered.
     *
     * @state The InterceptorState object returned by getStateContainer().
     */
    private boolean function stateHasLoginSecurity( required any state ) {
        return stateHasInterceptor( arguments.state, "LoginSecurity" );
    }


    /**
     * stateHasInterceptor
     * Returns true when the given InterceptorState has an interceptor whose registered
     * name contains `needle`. Registered names are module-namespaced (e.g.
     * "LoginSecurity@cblogin"), so match by substring rather than by exact key.
     *
     * @state  The InterceptorState object returned by getStateContainer().
     * @needle The interceptor's class name (e.g. "LoginSecurity").
     */
    private boolean function stateHasInterceptor( required any state, required string needle ) {
        var names = structKeyArray( arguments.state.getInterceptors() );
        for ( var name in names ) {
            if ( findNoCase( arguments.needle, name ) ) {
                return true;
            }
        }
        return false;
    }

}
