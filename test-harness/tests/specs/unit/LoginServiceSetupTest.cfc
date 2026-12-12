/**
 * LoginServiceSetupTest
 *
 * Unit coverage for the built-in two-factor set-up page's part of
 * `models.LoginService`: which set-up page is in use, the boot audit of a
 * provider without the step methods, and the checks on the provider's
 * `ITwoFactorEnrolmentSteps` answers (methods, steps, confirmation).
 *
 * Session storage is a stub backed by a struct, so specs can read what the
 * service holds.
 */
component extends="tests.resources.BaseUnitSpec" {

    variables.ENROLMENT = { "enrolmentId" : "enrol-id-1", "via" : "password", "expiresAt" : 0 };

    /**
     * makeSettings
     * Returns a copy of the module settings with the given two-factor set-up values.
     *
     * @enabled  twoFactor.enrolment.enabled
     * @event    twoFactor.enrolment.event
     * @provider twoFactor.provider
     */
    private struct function makeSettings( boolean enabled = true, string event = "", string provider = "StepsProvider" ) {
        var settings = duplicate( getInstance( "coldbox:moduleSettings:cblogin" ) );
        settings.twoFactor.provider          = arguments.provider;
        settings.twoFactor.enrolment.enabled = arguments.enabled;
        settings.twoFactor.enrolment.event   = arguments.event;
        return settings;
    }

    /**
     * makeEnrolment
     * A pending set-up as getPendingEnrolment() returns it, for the stub user.
     */
    private struct function makeEnrolment() {
        var result = duplicate( variables.ENROLMENT );
        result[ "user" ] = variables.user;
        return result;
    }

    function run() {

        describe( "LoginService built-in set-up page", function() {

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
                provider.$( "getEnrolmentMethods", [
                    { "id" : "sms", "label" : "Text message", "destination" : "phone" },
                    { "id" : "totp", "label" : "Authenticator app", "recommended" : true }
                ] );
                provider.$( "startEnrolment", {
                    "kind"       : "scan",
                    "methodId"   : "totp",
                    "secret"     : "JBSWY3DPEHPK3PXP",
                    "otpAuthUri" : "otpauth://totp/x?secret=JBSWY3DPEHPK3PXP"
                } );
                provider.$( "confirmEnrolment", { "confirmed" : true, "message" : "", "recoveryCodes" : [ "AAAA", "BBBB" ] } );

                variables.user = createStub();
                user.$( "getUsername", "enrol@domain.com" );

                variables.mockLogger = createStub();
                mockLogger.$( "error" );
                mockLogger.$( "warn" );

                model.$property( propertyName = "settings", mock = makeSettings() );
                model.$property( propertyName = "logger", mock = mockLogger );
                variables.pendingLogins = usePendingLogins( model, mockStorage );
                model.$( "getTwoFactorProvider", provider );
            } );

            describe( "getTwoFactorEnrolmentPage()", function() {

                it( "is the built-in page when enabled and the provider has the step methods", function() {
                    expect( model.getTwoFactorEnrolmentPage() ).toBe( "builtin" );
                    expect( model.hasTwoFactorEnrolment() ).toBeTrue();
                } );

                it( "is the host's page whenever event is set, enabled or not (4.2 behaviour)", function() {
                    model.$property( propertyName = "settings", mock = makeSettings( enabled = false, event = "security.setup" ) );
                    expect( model.getTwoFactorEnrolmentPage() ).toBe( "event" );

                    model.$property( propertyName = "settings", mock = makeSettings( enabled = true, event = "security.setup" ) );
                    expect( model.getTwoFactorEnrolmentPage() ).toBe( "event" );
                } );

                it( "is off when neither enabled nor event is set", function() {
                    model.$property( propertyName = "settings", mock = makeSettings( enabled = false ) );

                    expect( model.getTwoFactorEnrolmentPage() ).toBe( "" );
                    expect( model.hasTwoFactorEnrolment() ).toBeFalse();
                } );

                it( "is off without a two-factor provider", function() {
                    model.$property( propertyName = "settings", mock = makeSettings( provider = "" ) );

                    expect( model.getTwoFactorEnrolmentPage() ).toBe( "" );
                } );

                it( "stays OFF, and logs one error, when the provider lacks the step methods", function() {
                    var bare = createStub();
                    bare.$( "getMethods", [] );
                    bare.$( "requiresEnrolment", true );
                    model.$( "getTwoFactorProvider", bare );

                    expect( model.getTwoFactorEnrolmentPage() ).toBe( "" );
                    expect( model.hasTwoFactorEnrolment() ).toBeFalse();
                    expect( mockLogger.$count( "error" ) ).toBe( 1, "logged once, not on every request" );
                    expect( mockLogger.$callLog().error[ 1 ][ 1 ] ).toInclude( "startEnrolment" );
                } );

                it( "answers built-in when the provider cannot be built, so the login fails closed at its next call", function() {
                    model.$( "getTwoFactorProvider" ).$throws( type = "Injector.InstanceNotFoundException", message = "nope" );

                    expect( model.getTwoFactorEnrolmentPage() ).toBe( "builtin" );
                } );

            } );

            describe( "auditTwoFactorEnrolment()", function() {

                it( "logs the missing step methods at boot", function() {
                    var bare = createStub();
                    bare.$( "getMethods", [] );
                    model.$( "getTwoFactorProvider", bare );

                    expect( model.auditTwoFactorEnrolment() ).toBe( "" );
                    expect( mockLogger.$count( "error" ) ).toBe( 1 );
                } );

                it( "never throws", function() {
                    model.$( "getTwoFactorEnrolmentPage" ).$throws( type = "Broken", message = "boom" );

                    expect( model.auditTwoFactorEnrolment() ).toBe( "" );
                } );

            } );

            describe( "getTwoFactorEnrolmentMethods()", function() {

                it( "fills in the defaults and lists recommended methods first", function() {
                    var methods = model.getTwoFactorEnrolmentMethods( user, { "via" : "password" } );

                    expect( methods ).toHaveLength( 2 );
                    expect( methods[ 1 ].id ).toBe( "totp" );
                    expect( methods[ 1 ].recommended ).toBeTrue();
                    expect( methods[ 1 ].destination ).toBe( "" );
                    expect( methods[ 2 ] ).toBe( {
                        "id"          : "sms",
                        "label"       : "Text message",
                        "description" : "",
                        "destination" : "phone",
                        "recommended" : false
                    } );
                } );

                it( "drops an unknown destination to """"", function() {
                    provider.$( "getEnrolmentMethods", [ { "id" : "x", "destination" : "pigeon" } ] );

                    expect( model.getTwoFactorEnrolmentMethods( user, {} )[ 1 ].destination ).toBe( "" );
                } );

                it( "FAILS CLOSED on a method without a valid id, a non-array, or a throw", function() {
                    provider.$( "getEnrolmentMethods", [ { "id" : "bad id!" } ] );
                    expect( function() {
                        model.getTwoFactorEnrolmentMethods( user, {} );
                    } ).toThrow( type = "twoFactorUnavailable" );

                    provider.$( "getEnrolmentMethods", "totp" );
                    expect( function() {
                        model.getTwoFactorEnrolmentMethods( user, {} );
                    } ).toThrow( type = "twoFactorUnavailable" );

                    provider.$( "getEnrolmentMethods" ).$throws( type = "Broken", message = "boom" );
                    expect( function() {
                        model.getTwoFactorEnrolmentMethods( user, {} );
                    } ).toThrow( type = "twoFactorUnavailable" );
                } );

            } );

            describe( "startTwoFactorEnrolmentStep()", function() {

                it( "holds the step under the enrolmentId and returns it in a fixed shape", function() {
                    var step = model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );

                    expect( step.kind ).toBe( "scan" );
                    expect( step.methodId ).toBe( "totp" );
                    expect( step.title ).notToBeEmpty();
                    expect( step.prompt ).notToBeEmpty();
                    expect( step.numeric ).toBeTrue();
                    expect( step.canResend ).toBeFalse();
                    expect( model.getTwoFactorEnrolmentStep( "enrol-id-1" ) ).toBe( step );
                    expect( model.getTwoFactorEnrolmentStep( "another-id" ) ).toBeEmpty( "a step belongs to one pending login" );
                    expect( model.getTwoFactorEnrolmentStep( "ENROL-ID-1" ) ).toBeEmpty( "the id is case-sensitive" );
                } );

                it( "turns a provider's *.InvalidDestination into twoFactorInvalidDestination with its message", function() {
                    provider.$( "startEnrolment" ).$throws( type = "MyProvider.InvalidDestination", message = "Use a mobile number." );

                    try {
                        model.startTwoFactorEnrolmentStep( makeEnrolment(), "sms", "123" );
                        fail( "expected a throw" );
                    } catch ( twoFactorInvalidDestination e ) {
                        expect( e.message ).toBe( "Use a mobile number." );
                    }
                    expect( store ).notToHaveKey( "login__twoFactorSetupStep" );
                } );

                it( "FAILS CLOSED on any other throw", function() {
                    provider.$( "startEnrolment" ).$throws( type = "Broken", message = "boom" );

                    expect( function() {
                        model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );
                    } ).toThrow( type = "twoFactorUnavailable" );
                } );

                it( "refuses a scan step without an otpauth:// URI or a secret", function() {
                    provider.$( "startEnrolment", { "kind" : "scan", "secret" : "S", "otpAuthUri" : "javascript:alert(1)" } );
                    expect( function() {
                        model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );
                    } ).toThrow( type = "twoFactorUnavailable" );

                    provider.$( "startEnrolment", { "kind" : "scan", "otpAuthUri" : "otpauth://totp/x" } );
                    expect( function() {
                        model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );
                    } ).toThrow( type = "twoFactorUnavailable" );
                } );

                it( "refuses an unknown kind, and a step for another method", function() {
                    provider.$( "startEnrolment", { "kind" : "html" } );
                    expect( function() {
                        model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );
                    } ).toThrow( type = "twoFactorUnavailable" );

                    provider.$( "startEnrolment", { "kind" : "code", "methodId" : "email" } );
                    expect( function() {
                        model.startTwoFactorEnrolmentStep( makeEnrolment(), "sms" );
                    } ).toThrow( type = "twoFactorUnavailable" );
                } );

                it( "resends with the destination the user typed, never the masked one", function() {
                    provider.$( "startEnrolment", { "kind" : "code", "methodId" : "sms", "destination" : "•••• 99", "canResend" : true } );
                    model.startTwoFactorEnrolmentStep( makeEnrolment(), "sms", "+1 555 010 0199" );

                    model.resendTwoFactorEnrolmentStep( makeEnrolment() );

                    var calls = provider.$callLog().startEnrolment;
                    expect( calls ).toHaveLength( 2 );
                    expect( calls[ 2 ][ 2 ] ).toBe( "sms" );
                    expect( calls[ 2 ][ 3 ] ).toBe( "+1 555 010 0199" );
                } );

                it( "refuses a resend the step does not allow", function() {
                    model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );

                    expect( function() {
                        model.resendTwoFactorEnrolmentStep( makeEnrolment() );
                    } ).toThrow( type = "twoFactorEnrolmentIncomplete" );
                } );

            } );

            describe( "confirmTwoFactorEnrolmentStep()", function() {

                it( "returns the recovery codes once and forgets the step", function() {
                    model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );

                    var result = model.confirmTwoFactorEnrolmentStep( makeEnrolment(), "123456" );

                    expect( result.confirmed ).toBeTrue();
                    expect( result.recoveryCodes ).toBe( [ "AAAA", "BBBB" ] );
                    expect( store ).notToHaveKey( "login__twoFactorSetupStep" );
                    expect( provider.$callLog().confirmEnrolment[ 1 ][ 2 ] ).toBe( "totp", "the held method, never one from the request" );
                } );

                it( "keeps the step on a wrong code, so the page shows the same QR code", function() {
                    provider.$( "confirmEnrolment", { "confirmed" : false, "message" : "Nope." } );
                    var step = model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );

                    var result = model.confirmTwoFactorEnrolmentStep( makeEnrolment(), "000000" );

                    expect( result.confirmed ).toBeFalse();
                    expect( result.message ).toBe( "Nope." );
                    expect( result.recoveryCodes ).toBeEmpty();
                    expect( model.getTwoFactorEnrolmentStep( "enrol-id-1" ) ).toBe( step );
                } );

                it( "refuses without a held step", function() {
                    expect( function() {
                        model.confirmTwoFactorEnrolmentStep( makeEnrolment(), "123456" );
                    } ).toThrow( type = "twoFactorEnrolmentIncomplete" );
                } );

                it( "FAILS CLOSED when confirmed is not a strict boolean", function() {
                    provider.$( "confirmEnrolment", { "confirmed" : "yes" } );
                    model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );

                    expect( function() {
                        model.confirmTwoFactorEnrolmentStep( makeEnrolment(), "123456" );
                    } ).toThrow( type = "twoFactorUnavailable" );
                } );

                it( "keeps only string recovery codes", function() {
                    provider.$( "confirmEnrolment", { "confirmed" : true, "recoveryCodes" : [ "AAAA", {}, "", "BBBB" ] } );
                    model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );

                    expect( model.confirmTwoFactorEnrolmentStep( makeEnrolment(), "123456" ).recoveryCodes ).toBe( [ "AAAA", "BBBB" ] );
                } );

            } );

            describe( "the held step", function() {

                it( "is cleared with the pending login", function() {
                    model.startTwoFactorEnrolmentStep( makeEnrolment(), "totp" );

                    model.clearPendingTwoFactor();

                    expect( store ).notToHaveKey( "login__twoFactorSetupStep" );
                } );

            } );

        } );

    }

}
