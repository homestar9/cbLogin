/**
 * ISsoProvider compliance
 *
 * Checks that a single sign-on provider keeps the promises the login module
 * relies on: valid buttons, an authorization URL that carries the module's
 * state, a `flow` of simple values, and a callback that refuses a bad answer
 * with `ssoRejected` and accepts a good one with a user the host can log in.
 *
 * Hosts: copy this file into your own test suite and override the helper
 * methods below. A real provider cannot produce a good callback without a
 * live identity provider, so `acceptedParams()` may return `{}`, which skips
 * that one spec; cover it with a stubbed network in the provider's own specs.
 *
 * There is no `implements` check: the module calls the provider by name, and
 * a provider module may leave `implements` off so it loads without cblogin.
 */
component extends="tests.resources.BaseUnitSpec" {

    variables.CALLBACK = "https://app.example.com/login/sso/callback/";
    variables.STATE    = "compliance-state-value-0123456789_abcdefghij";

    /**
     * getSubject
     * Returns the provider under test, in a clean state.
     */
    private any function getSubject() {
        return getInstance( "MockSsoProvider@cblogin" ).reset();
    }

    /**
     * acceptedParams
     * Returns callback params the subject accepts for a sign-in that start()
     * began, or `{}` when they cannot be produced in a test.
     *
     * @subject The provider under test.
     * @started What start() returned.
     */
    private struct function acceptedParams( required any subject, required struct started ) {
        return { "code" : "good", "state" : variables.STATE };
    }

    /**
     * firstProviderId
     * Returns the id of the subject's first button.
     *
     * @subject The provider under test.
     */
    private string function firstProviderId( required any subject ) {
        return arguments.subject.getProviders( {} )[ 1 ].id;
    }

    function run() {

        describe( "ISsoProvider compliance", function() {

            it( "getProviders() returns at least one { id, label } button with a valid id", function() {
                var providers = getSubject().getProviders( {} );

                expect( providers ).toBeArray();
                expect( providers.len() ).toBeGT( 0, "Configure at least one provider for this spec." );
                for ( var item in providers ) {
                    expect( item ).toHaveKey( "id" );
                    expect( item ).toHaveKey( "label" );
                    expect( reFind( "^[a-z0-9_-]{1,50}$", item.id ) ).toBe( 1, "ids are 1 to 50 of a-z, 0-9, _ and -" );
                    expect( len( trim( item.label ) ) ).toBeGT( 0 );
                }
            } );

            it( "start() returns an http(s) URL that carries the state unchanged", function() {
                var subject = getSubject();
                var started = subject.start( firstProviderId( subject ), { "state" : STATE, "callbackUrl" : CALLBACK } );

                expect( started ).toHaveKey( "url" );
                expect( reFindNoCase( "^https?://", started.url ) ).toBe( 1 );
                expect( started.url ).toInclude( STATE );
            } );

            it( "start() returns a flow of simple values only", function() {
                var subject = getSubject();
                var started = subject.start( firstProviderId( subject ), { "state" : STATE, "callbackUrl" : CALLBACK } );

                expect( started ).toHaveKey( "flow" );
                expect( started.flow ).toBeStruct();
                for ( var key in started.flow ) {
                    expect( isSimpleValue( started.flow[ key ] ) ).toBeTrue( "flow.#key# must be a simple value, so any session storage keeps it" );
                }
            } );

            it( "finish() refuses a bad code with ssoRejected", function() {
                var subject    = getSubject();
                var providerId = firstProviderId( subject );
                var started    = subject.start( providerId, { "state" : STATE, "callbackUrl" : CALLBACK } );

                expect( function() {
                    subject.finish( providerId, { "code" : "not-a-real-code", "state" : STATE }, { "callbackUrl" : CALLBACK, "flow" : started.flow } );
                } ).toThrow( type = "ssoRejected" );
            } );

            it( "finish() refuses an identity provider error with ssoRejected", function() {
                var subject    = getSubject();
                var providerId = firstProviderId( subject );
                var started    = subject.start( providerId, { "state" : STATE, "callbackUrl" : CALLBACK } );

                expect( function() {
                    subject.finish( providerId, { "error" : "access_denied", "state" : STATE }, { "callbackUrl" : CALLBACK, "flow" : started.flow } );
                } ).toThrow( type = "ssoRejected" );
            } );

            it( "finish() returns a user the host can log in for a good answer", function() {
                var subject    = getSubject();
                var providerId = firstProviderId( subject );
                var started    = subject.start( providerId, { "state" : STATE, "callbackUrl" : CALLBACK } );
                var params     = acceptedParams( subject, started );

                if ( params.isEmpty() ) {
                    return;
                }

                var user = subject.finish( providerId, params, { "callbackUrl" : CALLBACK, "flow" : started.flow } );

                expect( isObject( user ) ).toBeTrue();
                expect( len( user.getUsername() ) ).toBeGT( 0 );
                expect( user.canAuthenticate() ).toBeTrue();
            } );

        } );

    }

}
