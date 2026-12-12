/**
 * LoginServiceSsoTest
 *
 * Unit coverage for the single sign-on part of `models.LoginService`: the
 * buttons failing soft, the checks on the provider's start() answer, the
 * single-use pending sign-in, the failure directions of finish(), and the
 * two-factor hand-off `startTwoFactorIfRequired()`.
 *
 * Session storage is a stub backed by a struct, so specs can read and age
 * what the service stored.
 */
component extends="tests.resources.BaseUnitSpec" {

    variables.CALLBACK = "https://app.example.com/login/sso/callback/";

    /**
     * startMock
     * Starts a sign-in through the service under test and returns the stored pending struct.
     */
    private struct function startMock() {
        variables.model.startSso( providerId = "mock", target = "/admin/", callbackUrl = CALLBACK );
        return variables.store[ "login__pendingSso" ];
    }

    function run() {

        describe( "LoginService single sign-on", function() {

            beforeEach( function( currentSpec ) {
                variables.model = createMock( "cblogin.models.LoginService" );
                getWireBox().autowire( variables.model );

                variables.store = {};
                variables.mockStorage = createStub();
                mockStorage.$( "get" ).$callback( function( required string key, any defaultValue ) {
                    return variables.store.keyExists( arguments.key ) ? duplicate( variables.store[ arguments.key ] ) : arguments.defaultValue;
                } );
                mockStorage.$( "set" ).$callback( function( required string key, required any value ) {
                    variables.store[ arguments.key ] = duplicate( arguments.value );
                    return variables.mockStorage;
                } );
                mockStorage.$( "delete" ).$callback( function( required string key ) {
                    variables.store.delete( arguments.key );
                    return true;
                } );

                variables.provider = createStub();
                provider.$( "getProviders", [ { "id" : "mock", "label" : "Mock ID" } ] );
                provider.$( "start" ).$callback( function( required string providerId, required struct context ) {
                    return { "url" : "https://idp.example.test/authorize?state=" & arguments.context.state, "flow" : { "nonce" : "n-1" } };
                } );

                variables.user = createStub();
                user.$( "getUsername", "admin@domain.com" );
                provider.$( "finish", user );

                variables.pendingLogins = usePendingLogins( model, mockStorage );
                model.$( "getSsoProvider", provider );
                model.$( "hasSsoProvider", true );
            } );

            describe( "getSsoButtons()", function() {

                it( "returns the provider's buttons", function() {
                    expect( model.getSsoButtons() ).toBe( [ { "id" : "mock", "label" : "Mock ID" } ] );
                } );

                it( "returns [] when single sign-on is off, without asking the provider", function() {
                    model.$( "hasSsoProvider", false );

                    expect( model.getSsoButtons() ).toBeEmpty();
                    expect( provider.$count( "getProviders" ) ).toBe( 0 );
                } );

                it( "FAILS SOFT: a throwing provider hides the buttons", function() {
                    provider.$( "getProviders" ).$throws( type = "Broken", message = "boom" );

                    expect( model.getSsoButtons() ).toBeEmpty();
                } );

                it( "drops buttons with an invalid id or label", function() {
                    provider.$( "getProviders", [
                        { "id" : "Bad Id", "label" : "x" },
                        { "id" : "nolabel", "label" : " " },
                        { "id" : "ok", "label" : "OK" },
                        "not a struct"
                    ] );

                    expect( model.getSsoButtons() ).toBe( [ { "id" : "ok", "label" : "OK" } ] );
                } );

            } );

            describe( "startSso()", function() {

                it( "stores a pending sign-in with a fresh base64url state and returns the provider URL", function() {
                    var url1     = model.startSso( providerId = "mock", target = "/admin/", callbackUrl = CALLBACK );
                    var pending1 = store[ "login__pendingSso" ];
                    model.startSso( providerId = "mock", target = "/admin/", callbackUrl = CALLBACK );

                    expect( reFind( "^[A-Za-z0-9_-]{43}$", pending1.state ) ).toBe( 1 );
                    expect( url1 ).toInclude( pending1.state );
                    expect( store[ "login__pendingSso" ].state ).notToBe( pending1.state, "a new start replaces the old state" );
                    expect( pending1.providerId ).toBe( "mock" );
                    expect( pending1.target ).toBe( "/admin/" );
                    expect( pending1.callbackUrl ).toBe( CALLBACK );
                    expect( pending1.flow ).toBe( { "nonce" : "n-1" } );
                } );

                it( "rejects a provider id that is not on the login page", function() {
                    expect( function() {
                        model.startSso( providerId = "MOCK", target = "/", callbackUrl = CALLBACK );
                    } ).toThrow( type = "ssoRejected" );
                    expect( store ).notToHaveKey( "login__pendingSso" );
                } );

                it(
                    title = "FAILS CLOSED on a malformed answer from the provider",
                    body  = function() {
                        var answers = [
                            { "flow" : {} },
                            { "url" : "javascript:alert(1)", "flow" : {} },
                            { "url" : "https://idp.example.test/authorize", "flow" : {} },
                            { "url" : "https://idp.example.test/authorize?state=STATE x", "flow" : {} },
                            { "url" : "https://idp.example.test/authorize?state=STATE", "flow" : { "nested" : { "a" : 1 } } },
                            "not a struct"
                        ];
                        for ( var answer in answers ) {
                            provider.$( "start" ).$callback( function( required string providerId, required struct context ) {
                                return isStruct( answer ) && answer.keyExists( "url" )
                                    ? { "url" : replace( answer.url, "STATE", arguments.context.state ), "flow" : answer.flow }
                                    : answer;
                            } );
                            expect( function() {
                                model.startSso( providerId = "mock", target = "/", callbackUrl = CALLBACK );
                            } ).toThrow( type = "ssoUnavailable" );
                        }
                        expect( store ).notToHaveKey( "login__pendingSso" );
                    }
                );

                it( "maps a throwing provider to ssoUnavailable", function() {
                    provider.$( "start" ).$throws( type = "Broken", message = "boom" );

                    expect( function() {
                        model.startSso( providerId = "mock", target = "/", callbackUrl = CALLBACK );
                    } ).toThrow( type = "ssoUnavailable" );
                } );

            } );

            describe( "takePendingSso()", function() {

                it( "returns the pending sign-in once", function() {
                    var stored = startMock();

                    expect( model.takePendingSso().state ).toBe( stored.state );
                    expect( model.takePendingSso() ).toBeEmpty();
                } );

                it( "returns {} for an expired sign-in, and removes it", function() {
                    var stored = startMock();
                    stored.expiresAt = 1;
                    store[ "login__pendingSso" ] = stored;

                    expect( model.takePendingSso() ).toBeEmpty();
                    expect( store ).notToHaveKey( "login__pendingSso" );
                } );

                it( "returns {} for a malformed one", function() {
                    store[ "login__pendingSso" ] = { "state" : "x" };

                    expect( model.takePendingSso() ).toBeEmpty();
                } );

            } );

            describe( "finishSso()", function() {

                it( "returns the provider's user for a matching state, passing the stored callback and flow", function() {
                    var pending = startMock();

                    expect( model.finishSso( pending, { "code" : "c", "state" : pending.state } ) ).toBe( user );

                    var call = provider.$callLog().finish[ 1 ];
                    expect( call[ 1 ] ).toBe( "mock" );
                    expect( call[ 3 ] ).toBe( { "callbackUrl" : CALLBACK, "flow" : { "nonce" : "n-1" } } );
                } );

                it( "rejects an empty pending sign-in and a state mismatch without asking the provider", function() {
                    var pending = startMock();

                    expect( function() {
                        model.finishSso( {}, { "state" : pending.state } );
                    } ).toThrow( type = "ssoRejected" );
                    expect( function() {
                        model.finishSso( pending, { "state" : uCase( pending.state ) } );
                    } ).toThrow( type = "ssoRejected" );
                    expect( function() {
                        model.finishSso( pending, {} );
                    } ).toThrow( type = "ssoRejected" );
                    expect( provider.$count( "finish" ) ).toBe( 0 );
                } );

                it( "keeps the provider's reason on ssoRejected", function() {
                    var pending = startMock();
                    provider.$( "finish" ).$throws( type = "ssoRejected", message = "Unknown account" );

                    try {
                        model.finishSso( pending, { "state" : pending.state } );
                        fail( "should have thrown" );
                    } catch ( ssoRejected e ) {
                        expect( e.message ).toBe( "SSO rejected: Unknown account" );
                    }
                } );

                it( "maps every other provider exception to ssoUnavailable", function() {
                    var pending = startMock();
                    provider.$( "finish" ).$throws( type = "database", message = "down" );

                    expect( function() {
                        model.finishSso( pending, { "state" : pending.state } );
                    } ).toThrow( type = "ssoUnavailable" );
                } );

                it( "rejects an answer that is not a user", function() {
                    var pending = startMock();
                    provider.$( "finish", "not a user" );

                    expect( function() {
                        model.finishSso( pending, { "state" : pending.state } );
                    } ).toThrow( type = "ssoRejected" );
                } );

            } );

            describe( "startTwoFactorIfRequired()", function() {

                beforeEach( function() {
                    user.$( "canAuthenticate", true );
                    user.$( "getId", "7" );
                    model.$( "hasTwoFactorProvider", true );
                    // The harness turns required set-up at login on; these specs are about codes.
                    model.$( "hasTwoFactorEnrolment", false );
                    model.$( "getTwoFactorMethods", [ { "id" : "totp", "label" : "App", "prompt" : "", "delivered" : false, "numeric" : true } ] );
                } );

                it( "stores a pending login carrying via, target and rememberMe, and returns true", function() {
                    var started = model.startTwoFactorIfRequired( user, { "via" : "sso", "target" : "/admin/", "rememberMe" : false } );

                    expect( started ).toBeTrue();
                    var pending = store[ "login__pendingTwoFactor" ];
                    expect( pending.userId ).toBe( "7" );
                    expect( pending.via ).toBe( "sso" );
                    expect( pending.target ).toBe( "/admin/" );
                    expect( pending.rememberMe ).toBeFalse();
                    expect( pending.methodId ).toBe( "totp" );
                    expect( model.$callLog().getTwoFactorMethods[ 1 ][ 2 ] ).toBe( { "via" : "sso" } );
                } );

                it( "returns false for a user without methods, a denied user, or no provider", function() {
                    model.$( "getTwoFactorMethods", [] );
                    expect( model.startTwoFactorIfRequired( user, { "via" : "sso" } ) ).toBeFalse();

                    model.$( "getTwoFactorMethods", [ { "id" : "totp", "delivered" : false } ] );
                    user.$( "canAuthenticate", false );
                    expect( model.startTwoFactorIfRequired( user, { "via" : "sso" } ) ).toBeFalse();

                    user.$( "canAuthenticate", true );
                    model.$( "hasTwoFactorProvider", false );
                    expect( model.startTwoFactorIfRequired( user, { "via" : "sso" } ) ).toBeFalse();

                    expect( store ).notToHaveKey( "login__pendingTwoFactor" );
                } );

            } );

        } );

    }

}
