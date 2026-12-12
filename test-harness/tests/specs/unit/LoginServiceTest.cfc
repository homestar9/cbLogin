/**
 * LoginServiceTest
 *
 * Unit coverage for `models.LoginService`. We treat the service as a single
 * unit and isolate its collaborators (cbAuth, audit service, mail service,
 * remember service) via stubs.
 */
component extends="tests.resources.BaseUnitSpec" {

    /**
     * deletedKeys
     * Returns the session keys the stub storage was asked to delete, in order.
     */
    private array function deletedKeys() {
        return variables.mockStorage.$callLog().delete.map( function( call ) {
            return call[ 1 ];
        } );
    }

    function run() {

        describe( "LoginService", function() {

            beforeEach( function( currentSpec ) {
                variables.model = createMock( "cblogin.models.LoginService" );
                // LoginService has no init()/onDIComplete (it's a property-injection
                // singleton), so just autowire its dependencies after mocking.
                getWireBox().autowire( variables.model );

                // collaborator stubs
                // Plain createStub() for every collaborator. Binding a stub to an interface
                // (createStub( extends/implements = "...interface..." )) is not cross-engine:
                // on Adobe CF, extends throws "component cannot extend interface", and
                // implements makes MockBox generate a stub that fails to compile. These specs
                // only need dynamic $() mocks on the collaborators (see below), so a plain stub
                // is enough and runs on both Lucee and Adobe.
                variables.mockAuth      = createStub();
                variables.mockAudit     = createStub();
                variables.mockRemember  = createStub();
                variables.mockUserSvc   = createStub();

                // wire collaborators in directly so we don't have to mess with WireBox
                variables.model.$( "getAuth", variables.mockAuth );
                variables.model.$( "getAuditService", variables.mockAudit );
                variables.model.$( "getRemember", variables.mockRemember );
                variables.model.$( "getUserService", variables.mockUserSvc );
                variables.model.$( "getIpAddress", "10.0.0.7" );

                // sessionRotate() would rotate the test runner's own session. The rotation
                // itself is covered by the "rotateSessionId()" specs and over the wire in MainTest.
                variables.model.$( "rotateSessionId" );
                // cbAuth's authentication events, announced by authenticate().
                variables.mockInterceptors = createStub();
                variables.mockInterceptors.$( "announce" );
                variables.model.$property( "interceptorService", "variables", variables.mockInterceptors );
            } );

            describe( "authenticate()", function() {

                // The path every host without a second step takes. The harness configures
                // a two-factor provider, so it is switched off here.
                beforeEach( function( currentSpec ) {
                    model.$( "hasTwoFactorProvider", false );

                    variables.mockStorage = createStub();
                    mockStorage.$( "set", mockStorage );
                    mockStorage.$( "delete", true );
                    variables.pendingLogins = usePendingLogins( model, mockStorage );

                    variables.user = createStub();
                    user.$( "canAuthenticate", true );
                    user.$( "getId", 42 );

                    mockUserSvc.$( "isValidCredentials", true );
                    mockUserSvc.$( "retrieveUserByUsername", user );

                    // Registered so a call count of zero reads 0, not -1.
                    mockAuth.$( "authenticate" );
                    mockAuth.$( "login" );
                    mockAuth.$( "logout" );
                    model.$( "rememberMe" );
                } );

                it( "checks the password ONCE and never calls the authentication service's authenticate()", function() {
                    model.authenticate( "admin@domain.com", "adminPassword" );

                    expect( mockUserSvc.$count( "isValidCredentials" ) ).toBe( 1 );
                    expect( mockAuth.$count( "authenticate" ) ).toBe( 0 );
                    expect( mockAuth.$once( "login" ) ).toBeTrue();
                    expect( mockAuth.$callLog().login[ 1 ][ 1 ] ).toBe( user );
                } );

                it( "ends in completeLogin(), which rotates the session id before login()", function() {
                    model.authenticate( "admin@domain.com", "adminPassword" );

                    expect( model.$once( "rotateSessionId" ) ).toBeTrue();
                    expect( mockAuth.$count( "logout" ) ).toBe( 0, "should not log out on success" );
                } );

                it( "announces cbAuth's events with cbAuth's data on a right password", function() {
                    model.authenticate( "admin@domain.com", "adminPassword" );

                    var calls = mockInterceptors.$callLog().announce;
                    expect( calls.map( function( call ) { return call[ 1 ]; } ) )
                        .toBe( [ "preAuthentication", "postAuthentication" ] );

                    expect( calls[ 1 ][ 2 ] ).toBe( { "username" : "admin@domain.com", "password" : "adminPassword" } );

                    var post = calls[ 2 ][ 2 ];
                    expect( post.keyList().listSort( "textnocase" ) ).toBe( "password,requestStorage,sessionStorage,user,username" );
                    expect( post.user ).toBe( user );
                    expect( post.username ).toBe( "admin@domain.com" );
                } );

                it( "announces onInvalidCredentials and throws InvalidCredentials on a wrong password", function() {
                    mockUserSvc.$( "isValidCredentials", false );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "wrong" );
                    } ).toThrow( type = "invalidCredentials" );

                    var calls = mockInterceptors.$callLog().announce;
                    expect( calls.map( function( call ) { return call[ 1 ]; } ) )
                        .toBe( [ "preAuthentication", "onInvalidCredentials" ] );
                    expect( calls[ 2 ][ 2 ] ).toBe( { "username" : "admin@domain.com", "password" : "wrong" } );

                    expect( mockUserSvc.$count( "isValidCredentials" ) ).toBe( 1 );
                    expect( mockAuth.$count( "login" ) ).toBe( 0 );
                    expect( model.$count( "rotateSessionId" ) ).toBe( 0, "a wrong password must not rotate the session" );
                } );

                it( "throws notAuthenticatable BEFORE anyone is logged in when canAuthenticate=false", function() {
                    user.$( "canAuthenticate", false );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "notAuthenticatable" );

                    expect( mockAuth.$count( "login" ) ).toBe( 0 );
                    expect( mockAuth.$count( "logout" ) ).toBe( 0, "nobody was logged in, so nobody is logged out" );
                    expect( model.$count( "rotateSessionId" ) ).toBe( 0 );
                } );

                it( "saves a remember-me token only when the context asks for one", function() {
                    model.authenticate( "admin@domain.com", "adminPassword" );
                    expect( model.$count( "rememberMe" ) ).toBe( 0 );

                    model.authenticate( "admin@domain.com", "adminPassword", { rememberMe : true } );
                    expect( model.$once( "rememberMe" ) ).toBeTrue();
                } );

            } );

            describe( "authenticate() with a two-factor provider", function() {

                beforeEach( function( currentSpec ) {
                    variables.mockProvider = createStub();
                    variables.mockStorage  = createStub();
                    mockStorage.$( "set", mockStorage );
                    mockStorage.$( "delete", true );

                    model.$( "hasTwoFactorProvider", true );
                    // The harness turns required set-up at login on; these specs are about codes.
                    model.$( "hasTwoFactorEnrolment", false );
                    model.$( "getTwoFactorProvider", mockProvider );
                    variables.pendingLogins = usePendingLogins( model, mockStorage );

                    variables.user = createStub();
                    user.$( "canAuthenticate", true );
                    user.$( "getId", 42 );

                    mockUserSvc.$( "isValidCredentials", true );
                    mockUserSvc.$( "retrieveUserByUsername", user );

                    mockAuth.$( "authenticate" );
                    mockAuth.$( "getUser", user );
                    mockAuth.$( "logout" );
                    mockAuth.$( "login" );
                } );

                it( "stores a pending login and throws twoFactorRequired WITHOUT logging in", function() {
                    mockProvider.$( "getMethods", [ { id: "totp" } ] );
                    mockProvider.$( "sendCode", true );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorRequired" );

                    // The whole point: nobody is logged in yet.
                    expect( mockAuth.$count( "authenticate" ) ).toBe( 0 );
                    expect( mockAuth.$count( "login" ) ).toBe( 0 );
                    // The password is checked once (LOGIN-13).
                    expect( mockUserSvc.$count( "isValidCredentials" ) ).toBe( 1 );

                    var pending = mockStorage.$callLog().set[ 1 ][ 2 ];
                    expect( pending.userId ).toBe( 42 );
                    expect( pending.via ).toBe( "password" );
                    expect( pending.methodId ).toBe( "totp" );
                    expect( pending ).notToHaveKey( "password" );
                    // Not a delivered method, so nothing is sent.
                    expect( mockProvider.$count( "sendCode" ) ).toBe( 0 );
                } );

                it( "rotates the session id before it stores the pending login", function() {
                    mockProvider.$( "getMethods", [ { id: "totp" } ] );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorRequired" );

                    // A pending login is already a privilege: the enrol stage owes no code.
                    expect( model.$once( "rotateSessionId" ) ).toBeTrue();
                } );

                it( "clears the old pending login, THEN rotates the session id, THEN writes the new one", function() {
                    // With cache-backed storage the old id's data is left behind, not moved.
                    // Each callback records how many rotations had happened by then.
                    var log = { "clears" : [], "writes" : [] };
                    mockProvider.$( "getMethods", [ { id: "totp" } ] );
                    mockStorage.$( "delete" ).$callback( function() { log.clears.append( model.$count( "rotateSessionId" ) ); return true; } );
                    mockStorage.$( "set" ).$callback( function() { log.writes.append( model.$count( "rotateSessionId" ) ); return mockStorage; } );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorRequired" );

                    expect( model.$once( "rotateSessionId" ) ).toBeTrue();
                    expect( log.clears ).notToBeEmpty();
                    expect( log.clears.every( function( count ) { return count == 0; } ) ).toBeTrue( "every clear must come before the rotation" );
                    expect( log.writes ).toBe( [ 1 ], "the pending login is written after the rotation" );
                } );

                it( "keeps the context's target and remember-me choice on the pending login", function() {
                    mockProvider.$( "getMethods", [ { id: "totp" } ] );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword", { rememberMe : true, target : "/admin/" } );
                    } ).toThrow( type = "twoFactorRequired" );

                    var pending = mockStorage.$callLog().set[ 1 ][ 2 ];
                    expect( pending.target ).toBe( "/admin/" );
                    expect( pending.rememberMe ).toBeTrue();
                } );

                it( "announces postAuthentication for a user who still owes a code", function() {
                    mockProvider.$( "getMethods", [ { id: "totp" } ] );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorRequired" );

                    expect( mockInterceptors.$callLog().announce.map( function( call ) { return call[ 1 ]; } ) )
                        .toBe( [ "preAuthentication", "postAuthentication" ] );
                } );

                it( "tells the provider the user came in by password", function() {
                    mockProvider.$( "getMethods", [] );

                    model.authenticate( "admin@domain.com", "adminPassword" );

                    expect( mockProvider.$callLog().getMethods[ 1 ][ 2 ].via ).toBe( "password" );
                } );

                it( "sends the first code when the first method is delivered", function() {
                    mockProvider.$( "getMethods", [ { id: "sms", delivered: true }, { id: "totp" } ] );
                    mockProvider.$( "sendCode", true );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorRequired" );

                    expect( mockProvider.$once( "sendCode" ) ).toBeTrue();
                    expect( mockProvider.$callLog().sendCode[ 1 ][ 2 ] ).toBe( "sms" );
                    expect( mockStorage.$callLog().set[ 1 ][ 2 ].sendFailed ).toBeFalse();
                } );

                it( "still challenges when the first code could not be sent", function() {
                    mockProvider.$( "getMethods", [ { id: "sms", delivered: true } ] );
                    mockProvider.$( "sendCode", false );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorRequired" );

                    expect( mockStorage.$callLog().set[ 1 ][ 2 ].sendFailed ).toBeTrue();
                } );

                it( "logs a user with no methods in, checking the password once", function() {
                    mockProvider.$( "getMethods", [] );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).notToThrow();

                    expect( mockAuth.$once( "login" ) ).toBeTrue();
                    expect( mockAuth.$count( "authenticate" ) ).toBe( 0 );
                    expect( mockUserSvc.$count( "isValidCredentials" ) ).toBe( 1 );
                    expect( mockStorage.$count( "set" ) ).toBe( 0 );
                } );

                it( "never asks the provider about a wrong password, and checks it once", function() {
                    mockUserSvc.$( "isValidCredentials", false );
                    mockProvider.$( "getMethods", [ { id: "totp" } ] );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "wrong" );
                    } ).toThrow( type = "invalidCredentials" );

                    expect( mockProvider.$count( "getMethods" ) ).toBe( 0 );
                    expect( mockUserSvc.$count( "isValidCredentials" ) ).toBe( 1 );
                } );

                it( "never challenges a user that canAuthenticate() denies", function() {
                    user.$( "canAuthenticate", false );
                    mockProvider.$( "getMethods", [ { id: "sms", delivered: true } ] );
                    mockProvider.$( "sendCode", true );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "notAuthenticatable" );

                    expect( mockProvider.$count( "getMethods" ) ).toBe( 0 );
                    expect( mockProvider.$count( "sendCode" ) ).toBe( 0 );
                    expect( mockAuth.$count( "login" ) ).toBe( 0 );
                } );

                it( "FAILS CLOSED when the provider throws", function() {
                    mockProvider.$( "getMethods" ).$throws( type = "Boom", message = "provider down" );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorUnavailable" );

                    expect( mockAuth.$count( "login" ) ).toBe( 0, "a broken provider must never fall back to a password-only login" );
                } );

                it( "FAILS CLOSED when the provider returns something that is not an array", function() {
                    mockProvider.$( "getMethods", "nope" );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorUnavailable" );

                    expect( mockAuth.$count( "login" ) ).toBe( 0 );
                } );

                it( "FAILS CLOSED when a method has no usable id", function() {
                    mockProvider.$( "getMethods", [ { label: "No id" } ] );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorUnavailable" );

                    expect( mockAuth.$count( "login" ) ).toBe( 0 );
                } );

            } );

            describe( "required two-factor set-up at login", function() {

                beforeEach( function( currentSpec ) {
                    variables.mockProvider = createStub();
                    variables.mockStorage  = createStub();
                    mockStorage.$( "set", mockStorage );
                    mockStorage.$( "delete", true );

                    model.$( "hasTwoFactorProvider", true );
                    model.$( "hasTwoFactorEnrolment", true );
                    model.$( "getTwoFactorProvider", mockProvider );
                    variables.pendingLogins = usePendingLogins( model, mockStorage );
                    pendingLogins.$( "epochSeconds", 1000 );

                    variables.user = createStub();
                    user.$( "canAuthenticate", true );
                    user.$( "getId", 42 );

                    mockUserSvc.$( "isValidCredentials", true );
                    mockUserSvc.$( "retrieveUserByUsername", user );

                    mockAuth.$( "authenticate" );
                    mockAuth.$( "getUser", user );
                    mockAuth.$( "logout" );
                    mockAuth.$( "login" );
                } );

                it( "requiresTwoFactorEnrolment() returns a strict true or false from the provider", function() {
                    mockProvider.$( "requiresEnrolment", true );
                    expect( model.requiresTwoFactorEnrolment( user, { via: "password" } ) ).toBeTrue();

                    mockProvider.$( "requiresEnrolment", false );
                    expect( model.requiresTwoFactorEnrolment( user, { via: "password" } ) ).toBeFalse();
                } );

                it( "requiresTwoFactorEnrolment() accepts a comparison result (Adobe prints it YES or NO)", function() {
                    mockProvider.$( "requiresEnrolment", ( 1 == 1 ) );
                    expect( model.requiresTwoFactorEnrolment( user, { via: "password" } ) ).toBeTrue();

                    mockProvider.$( "requiresEnrolment", !( 1 == 1 ) );
                    expect( model.requiresTwoFactorEnrolment( user, { via: "password" } ) ).toBeFalse();
                } );

                it( "requiresTwoFactorEnrolment() returns false, and never asks, when set-up is off", function() {
                    model.$( "hasTwoFactorEnrolment", false );
                    mockProvider.$( "requiresEnrolment", true );

                    expect( model.requiresTwoFactorEnrolment( user, { via: "password" } ) ).toBeFalse();
                    expect( mockProvider.$count( "requiresEnrolment" ) ).toBe( 0 );
                } );

                for ( var answer in [ "yes", "no", 1, 0, "maybe", "" ] ) {
                    it(
                        title = "requiresTwoFactorEnrolment() FAILS CLOSED on the loose answer '#answer#'",
                        data  = { "answer" : answer },
                        body  = function( data ) {
                            mockProvider.$( "requiresEnrolment", data.answer );

                            expect( function() {
                                model.requiresTwoFactorEnrolment( user, { via: "password" } );
                            } ).toThrow( type = "twoFactorUnavailable" );
                        }
                    );
                }

                it( "requiresTwoFactorEnrolment() FAILS CLOSED on a struct", function() {
                    mockProvider.$( "requiresEnrolment", { required: false } );

                    expect( function() {
                        model.requiresTwoFactorEnrolment( user, { via: "password" } );
                    } ).toThrow( type = "twoFactorUnavailable" );
                } );

                it( "requiresTwoFactorEnrolment() FAILS CLOSED when the provider throws", function() {
                    mockProvider.$( "requiresEnrolment" ).$throws( type = "Boom", message = "storage down" );

                    expect( function() {
                        model.requiresTwoFactorEnrolment( user, { via: "password" } );
                    } ).toThrow( type = "twoFactorUnavailable" );
                } );

                it( "requiresTwoFactorEnrolment() FAILS CLOSED when the provider lacks the method", function() {
                    // A plain stub with no requiresEnrolment(): the setting is the switch.
                    expect( function() {
                        model.requiresTwoFactorEnrolment( user, { via: "password" } );
                    } ).toThrow( type = "twoFactorUnavailable" );
                } );

                it( "holds a user with no methods who must set up 2FA in the enrol stage, sending no code", function() {
                    mockProvider.$( "getMethods", [] );
                    mockProvider.$( "requiresEnrolment", true );
                    mockProvider.$( "sendCode", true );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorRequired" );

                    expect( mockAuth.$count( "authenticate" ) ).toBe( 0 );
                    expect( mockProvider.$count( "sendCode" ) ).toBe( 0 );

                    var pending = mockStorage.$callLog().set[ 1 ][ 2 ];
                    expect( pending.stage ).toBe( "enrol" );
                    expect( pending.enrolmentId ).notToBeEmpty();
                    expect( pending.verifiedMethodId ).toBe( "" );
                    expect( pending.methodId ).toBe( "" );
                    expect( pending.userId ).toBe( 42 );
                } );

                it( "logs a user with no methods in as before when the provider requires no set-up", function() {
                    mockProvider.$( "getMethods", [] );
                    mockProvider.$( "requiresEnrolment", false );

                    model.authenticate( "admin@domain.com", "adminPassword" );

                    expect( mockAuth.$once( "login" ) ).toBeTrue();
                    expect( mockStorage.$count( "set" ) ).toBe( 0 );
                } );

                it( "asks a user with methods for a code first, without asking about set-up yet", function() {
                    mockProvider.$( "getMethods", [ { id: "email-proof" } ] );
                    mockProvider.$( "requiresEnrolment", true );

                    expect( function() {
                        model.authenticate( "admin@domain.com", "adminPassword" );
                    } ).toThrow( type = "twoFactorRequired" );

                    expect( mockProvider.$count( "requiresEnrolment" ) ).toBe( 0 );
                    var pending = mockStorage.$callLog().set[ 1 ][ 2 ];
                    expect( pending.stage ).toBe( "code" );
                    expect( pending ).notToHaveKey( "enrolmentId" );
                } );

                it( "beginTwoFactorEnrolment() moves a pending login to the enrol stage with a fresh id and a fixed expiry", function() {
                    mockStorage.$( "get", { userId: 42, via: "password", expiresAt: 1300, stage: "code", methodId: "email-proof" } );
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );

                    model.beginTwoFactorEnrolment( "email-proof" );

                    var saved = mockStorage.$callLog().set[ 1 ][ 2 ];
                    expect( saved.stage ).toBe( "enrol" );
                    expect( saved.verifiedMethodId ).toBe( "email-proof" );
                    expect( saved.enrolmentId ).notToBeEmpty();
                    expect( saved.expiresAt ).toBe( 1000 + settings.twoFactor.enrolment.pendingSeconds );
                    expect( saved.userId ).toBe( 42 );
                } );

                it( "getTwoFactorStage() reads a missing or unknown stage as the code stage", function() {
                    expect( model.getTwoFactorStage( {} ) ).toBe( "code" );
                    expect( model.getTwoFactorStage( { stage: "code" } ) ).toBe( "code" );
                    expect( model.getTwoFactorStage( { stage: "ENROLX" } ) ).toBe( "code" );
                    expect( model.getTwoFactorStage( { stage: [ "enrol" ] } ) ).toBe( "code" );
                    expect( model.getTwoFactorStage( { stage: "enrol" } ) ).toBe( "enrol" );
                    expect( model.getTwoFactorStage( { stage: "device" } ) ).toBe( "device" );
                    expect( model.getTwoFactorStage( { stage: "DEVICEX" } ) ).toBe( "code" );
                } );

                it( "beginTwoFactorEnrolment() never moves a device sign-in to set-up", function() {
                    mockStorage.$( "get", { userId: 42, via: "password", expiresAt: 1300, stage: "device", methodId: "" } );

                    model.beginTwoFactorEnrolment( "email-proof" );

                    expect( mockStorage.$count( "set" ) ).toBe( 0, "a device code proves the inbox, not a second factor" );
                } );

                it( "updatePendingTwoFactor() changes only methodId and sendFailed", function() {
                    mockStorage.$( "get", { userId: 42, via: "password", expiresAt: 1001, stage: "code", methodId: "totp", sendFailed: false, target: "", rememberMe: false } );

                    model.updatePendingTwoFactor( {
                        stage            : "enrol",
                        userId           : 9,
                        via              : "passkey",
                        expiresAt        : 999999,
                        enrolmentId      : "forged",
                        verifiedMethodId : "totp",
                        methodId         : "email",
                        sendFailed       : true,
                        target           : "/admin/",
                        rememberMe       : true
                    } );

                    var saved = mockStorage.$callLog().set[ 1 ][ 2 ];
                    expect( saved.stage ).toBe( "code" );
                    expect( saved.userId ).toBe( 42 );
                    expect( saved.via ).toBe( "password" );
                    expect( saved.expiresAt ).toBe( 1001 );
                    expect( saved ).notToHaveKey( "enrolmentId" );
                    expect( saved ).notToHaveKey( "verifiedMethodId" );
                    expect( saved.methodId ).toBe( "email" );
                    expect( saved.sendFailed ).toBeTrue();
                    // Set once by storePendingLogin(), from authenticate()'s context.
                    expect( saved.target ).toBe( "" );
                    expect( saved.rememberMe ).toBeFalse();
                } );

            } );

            describe( "two-factor helpers", function() {

                beforeEach( function( currentSpec ) {
                    variables.mockProvider = createStub();
                    variables.mockStorage  = createStub();
                    mockStorage.$( "set", mockStorage );
                    mockStorage.$( "delete", true );

                    model.$( "getTwoFactorProvider", mockProvider );
                    variables.pendingLogins = usePendingLogins( model, mockStorage );
                    pendingLogins.$( "epochSeconds", 1000 );
                } );

                it( "getTwoFactorMethods() fills in the defaults for each method", function() {
                    mockProvider.$( "getMethods", [ { id: "recovery", numeric: false }, { id: "sms", label: "Text me", delivered: true } ] );

                    var methods = model.getTwoFactorMethods( createStub(), { via: "password" } );

                    expect( methods ).toHaveLength( 2 );
                    expect( methods[ 1 ].label ).toBe( "recovery" );
                    expect( methods[ 1 ].numeric ).toBeFalse();
                    expect( methods[ 1 ].delivered ).toBeFalse();
                    expect( methods[ 1 ].prompt ).notToBeEmpty();
                    expect( methods[ 2 ].label ).toBe( "Text me" );
                    expect( methods[ 2 ].numeric ).toBeTrue();
                    expect( methods[ 2 ].delivered ).toBeTrue();
                } );

                it( "getPendingTwoFactor() returns an empty struct when nothing is stored", function() {
                    mockStorage.$( "get", {} );

                    expect( model.getPendingTwoFactor() ).toBeEmpty();
                } );

                it( "getPendingTwoFactor() returns a live pending login", function() {
                    mockStorage.$( "get", { userId: 42, expiresAt: 1001, methodId: "totp" } );

                    expect( model.getPendingTwoFactor().userId ).toBe( 42 );
                    expect( mockStorage.$count( "delete" ) ).toBe( 0 );
                } );

                it( "getPendingTwoFactor() removes and hides an expired pending login", function() {
                    mockStorage.$( "get", { userId: 42, expiresAt: 1000, methodId: "totp" } );

                    expect( model.getPendingTwoFactor() ).toBeEmpty();
                    // The pending login, and the set-up step and device code held for it.
                    expect( mockStorage.$count( "delete" ) ).toBe( 3 );
                } );

                it( "updatePendingTwoFactor() saves changes but never the user or the expiry", function() {
                    mockStorage.$( "get", { userId: 42, expiresAt: 1001, methodId: "totp" } );

                    model.updatePendingTwoFactor( { methodId: "email", userId: 99, expiresAt: 999999 } );

                    var saved = mockStorage.$callLog().set[ 1 ][ 2 ];
                    expect( saved.methodId ).toBe( "email" );
                    expect( saved.userId ).toBe( 42 );
                    expect( saved.expiresAt ).toBe( 1001 );
                } );

                it( "updatePendingTwoFactor() does nothing without a pending login", function() {
                    mockStorage.$( "get", {} );

                    model.updatePendingTwoFactor( { methodId: "email" } );

                    expect( mockStorage.$count( "set" ) ).toBe( 0 );
                } );

                it( "sendTwoFactorCode() returns false instead of throwing when the provider fails", function() {
                    mockProvider.$( "sendCode" ).$throws( type = "Boom", message = "sms gateway down" );

                    expect( model.sendTwoFactorCode( createStub(), "sms" ) ).toBeFalse();
                } );

                it( "verifyTwoFactorCode() accepts only an explicit true", function() {
                    mockProvider.$( "verifyCode", true );
                    expect( model.verifyTwoFactorCode( createStub(), "totp", "123456" ) ).toBeTrue();

                    mockProvider.$( "verifyCode", false );
                    expect( model.verifyTwoFactorCode( createStub(), "totp", "123456" ) ).toBeFalse();

                    mockProvider.$( "verifyCode", "maybe" );
                    expect( model.verifyTwoFactorCode( createStub(), "totp", "123456" ) ).toBeFalse();
                } );

                it( "verifyTwoFactorCode() throws twoFactorUnavailable when the provider fails", function() {
                    mockProvider.$( "verifyCode" ).$throws( type = "Boom", message = "provider down" );

                    expect( function() {
                        model.verifyTwoFactorCode( createStub(), "totp", "123456" );
                    } ).toThrow( type = "twoFactorUnavailable" );
                } );

                it( "completeLogin() logs the user in and clears the pending login", function() {
                    var user = createStub();
                    user.$( "canAuthenticate", true );
                    mockAuth.$( "login", user );
                    model.$( "rememberMe" );

                    model.completeLogin( user, { via: "password", rememberMe: false } );

                    expect( mockAuth.$once( "login" ) ).toBeTrue();
                    expect( model.$count( "rememberMe" ) ).toBe( 0 );
                    expect( deletedKeys() ).toBe( [ "login__pendingTwoFactor", "login__twoFactorSetupStep", "login__deviceCode", "login__pendingSso" ] );
                } );

                it( "completeLogin() saves a remember-me token only when asked", function() {
                    var user = createStub();
                    user.$( "canAuthenticate", true );
                    mockAuth.$( "login", user );
                    model.$( "rememberMe" );

                    model.completeLogin( user, { via: "password", rememberMe: true } );

                    expect( model.$once( "rememberMe" ) ).toBeTrue();
                } );

                it( "completeLogin() refuses a user that canAuthenticate() denies", function() {
                    var user = createStub();
                    user.$( "canAuthenticate", false );
                    mockAuth.$( "login", user );

                    expect( function() {
                        model.completeLogin( user, { via: "password" } );
                    } ).toThrow( type = "notAuthenticatable" );

                    expect( mockAuth.$count( "login" ) ).toBe( 0 );
                    expect( model.$count( "rotateSessionId" ) ).toBe( 0 );
                    expect( deletedKeys() ).toBe( [ "login__pendingTwoFactor", "login__twoFactorSetupStep", "login__deviceCode", "login__pendingSso" ] );
                } );

                it( "completeLogin() clears the pending state, THEN rotates the session id, THEN logs in", function() {
                    // With cache-backed storage the old id's data is left behind, not moved,
                    // so it must be cleared before the rotation. postLogin must see the new id.
                    // Each callback records how many rotations had happened by then.
                    var log = { "clears" : [], "logins" : [] };
                    var user = createStub();
                    user.$( "canAuthenticate", true );
                    mockStorage.$( "delete" ).$callback( function() { log.clears.append( model.$count( "rotateSessionId" ) ); return true; } );
                    mockAuth.$( "login" ).$callback( function() { log.logins.append( model.$count( "rotateSessionId" ) ); return user; } );

                    model.completeLogin( user, { via: "passkey" } );

                    expect( model.$once( "rotateSessionId" ) ).toBeTrue();
                    expect( log.clears ).notToBeEmpty();
                    expect( log.clears.every( function( count ) { return count == 0; } ) ).toBeTrue( "every clear must come before the rotation" );
                    expect( log.logins ).toBe( [ 1 ], "login() must come after the rotation" );
                } );

            } );

            describe( "rotateSessionId()", function() {

                beforeEach( function( currentSpec ) {
                    // A fresh instance: the outer beforeEach stubs rotateSessionId() itself.
                    variables.rotator = createMock( "cblogin.models.LoginService" );
                    getWireBox().autowire( variables.rotator );
                    variables.mockLogger = createStub();
                    mockLogger.$( "error" );
                    mockLogger.$( "warn" );
                    rotator.$property( "logger", "variables", mockLogger );
                } );

                it( "calls the engine's sessionRotate()", function() {
                    // Stubbed: the real one would rotate the test runner's session.
                    rotator.$( "invokeSessionRotate", true );
                    rotator.$( "warnOnce" );

                    rotator.rotateSessionId();

                    expect( rotator.$once( "invokeSessionRotate" ) ).toBeTrue();
                } );

                it( "FAILS OPEN: a rotation that throws is logged at error and the login goes on", function() {
                    rotator.$( "invokeSessionRotate" ).$throws( type = "Boom", message = "no sessions" );

                    expect( function() {
                        rotator.rotateSessionId();
                    } ).notToThrow();

                    expect( mockLogger.$once( "error" ) ).toBeTrue();
                } );

                it( "warns once at error level when the session id did not change", function() {
                    // The stub rotates nothing, as Adobe does for J2EE sessions.
                    rotator.$( "invokeSessionRotate", true );
                    rotator.$( "warnOnce" );

                    rotator.rotateSessionId();

                    expect( rotator.$once( "warnOnce" ) ).toBeTrue();
                    expect( rotator.$callLog().warnOnce[ 1 ][ 1 ] ).toBe( "rotateSessionId.unchanged" );
                    expect( rotator.$callLog().warnOnce[ 1 ][ 3 ] ).toBe( "error" );
                } );

                it( "does nothing when security.rotateSessionId is false", function() {
                    var settings = duplicate( rotator.$getProperty( "settings" ) );
                    settings.security.rotateSessionId = false;
                    rotator.$property( propertyName = "settings", mock = settings );
                    rotator.$( "invokeSessionRotate", true );

                    rotator.rotateSessionId();

                    expect( rotator.$count( "invokeSessionRotate" ) ).toBe( 0 );
                } );

            } );

            describe( "audit-service-backed convenience methods", function() {

                it( "getBlockedIp() proxies to audit.getActiveBlock", function() {
                    var blockStruct = { active: true, unblockDate: now(), timeRemaining: "30 Minutes" };
                    mockAudit.$( "getActiveBlock", blockStruct );

                    expect( model.getBlockedIp( "10.0.0.7" ) ).toBe( blockStruct );
                    expect( mockAudit.$once( "getActiveBlock" ) ).toBeTrue();
                } );

                it( "getFailedAttemptCount() reads the configured maxSeconds window", function() {
                    mockAudit.$( "countRecentFailures", 4 );

                    expect( model.getFailedAttemptCount() ).toBe( 4 );

                    var args = mockAudit.$callLog().countRecentFailures[ 1 ];
                    expect( args.ipAddress ).toBe( "10.0.0.7" );
                    expect( args.withinSeconds ).toBe( model.$getProperty( "settings" ).security.maxSeconds );
                } );

                it( "blockIp() forwards the configured blockSeconds", function() {
                    var result = { active: true, unblockDate: now(), timeRemaining: "60 Minutes" };
                    mockAudit.$( "blockIp", result );

                    expect( model.blockIp( "10.0.0.7" ) ).toBe( result );

                    var args = mockAudit.$callLog().blockIp[ 1 ];
                    expect( args.ipAddress ).toBe( "10.0.0.7" );
                    expect( args.durationSeconds ).toBe( model.$getProperty( "settings" ).security.blockSeconds );
                } );

                it( "createAttempt() records via the audit service with the IP injected", function() {
                    mockAudit.$( "recordAttempt" );

                    model.createAttempt(
                        username = "admin@domain.com",
                        success  = true,
                        event    = "login.",
                        message  = "ok"
                    );

                    var args = mockAudit.$callLog().recordAttempt[ 1 ];
                    expect( args.username ).toBe( "admin@domain.com" );
                    expect( args.ipAddress ).toBe( "10.0.0.7" );
                    expect( args.success ).toBeTrue();
                } );

            } );

            describe( "audit service configuration", function() {

                it( "getAuditService() throws login.MissingAuditService when the setting is empty", function() {
                    // Fresh mock: the outer beforeEach stubs getAuditService itself,
                    // which would hide the real method under test.
                    var freshModel = createMock( "cblogin.models.LoginService" );
                    getWireBox().autowire( freshModel );

                    // settings is the live module-settings singleton; duplicate before mutating.
                    var settings = duplicate( freshModel.$getProperty( "settings" ) );
                    settings.auditService = "";
                    freshModel.$property( propertyName = "settings", mock = settings );

                    makePublic( freshModel, "getAuditService" );

                    expect( function() { freshModel.getAuditService(); } )
                        .toThrow( type = "login.MissingAuditService" );
                } );

            } );

            describe( "human verifier gating", function() {

                it( "isHumanCheckRequired returns false when no verifier is configured", function() {
                    var settings = duplicate( model.$getProperty( "settings" ) );
                    settings.security.humanVerifier = "";
                    model.$property( propertyName="settings", mock=settings );

                    expect( model.isHumanCheckRequired( 99 ) ).toBeFalse();
                } );

                it( "isHumanCheckRequired returns true at threshold when a verifier IS configured", function() {
                    var settings = duplicate( model.$getProperty( "settings" ) );
                    settings.security.humanVerifier = "mockHumanVerifier@cblogin";
                    settings.security.minFailedLoginsByIp = 5;
                    model.$property( propertyName="settings", mock=settings );

                    expect( model.isHumanCheckRequired( 4 ) ).toBeFalse();
                    expect( model.isHumanCheckRequired( 5 ) ).toBeTrue();
                    expect( model.isHumanCheckRequired( 99 ) ).toBeTrue();
                } );

                it( "shouldBlockIp matches maxFailedLoginsByIp", function() {
                    var settings = duplicate( model.$getProperty( "settings" ) );
                    settings.security.maxFailedLoginsByIp = 10;
                    model.$property( propertyName="settings", mock=settings );

                    expect( model.shouldBlockIp( 9 ) ).toBeFalse();
                    expect( model.shouldBlockIp( 10 ) ).toBeTrue();
                    expect( model.shouldBlockIp( 11 ) ).toBeTrue();
                } );

                it( "shouldBlockIp is always false when enableBlockedIp is false", function() {
                    var settings = duplicate( model.$getProperty( "settings" ) );
                    settings.security.maxFailedLoginsByIp = 10;
                    settings.security.enableBlockedIp = false;
                    model.$property( propertyName="settings", mock=settings );

                    expect( model.shouldBlockIp( 10 ) ).toBeFalse();
                    expect( model.shouldBlockIp( 999 ) ).toBeFalse();
                } );

                it( "getRemainingAttempts subtracts the current count from the cap", function() {
                    var settings = duplicate( model.$getProperty( "settings" ) );
                    settings.security.maxFailedLoginsByIp = 10;
                    model.$property( propertyName="settings", mock=settings );

                    expect( model.getRemainingAttempts( 3 ) ).toBe( 7 );
                } );

            } );

            describe( "remember-me graceful no-op", function() {

                it( "rememberMe() is a no-op when no remember service is configured", function() {
                    model.$( "hasRememberService", false );
                    // Register the method so $count tracks it from 0. MockBox's $count returns
                    // -1 for a method that was never stubbed, which would fail toBe( 0 ).
                    mockRemember.$( "rememberMe" );

                    expect( function() { model.rememberMe(); } ).notToThrow();
                    expect( mockRemember.$count( "rememberMe" ) ).toBe( 0 );
                } );

                it( "forgetMe() is a no-op when no remember service is configured", function() {
                    model.$( "hasRememberService", false );
                    mockRemember.$( "forgetMe" );

                    expect( function() { model.forgetMe(); } ).notToThrow();
                    expect( mockRemember.$count( "forgetMe" ) ).toBe( 0 );
                } );

                it( "attemptRememberMeRecall() is a no-op when no remember service is configured", function() {
                    model.$( "hasRememberService", false );
                    mockAuth.$( "isLoggedIn" );
                    var event = createStub();
                    event.$( "getCurrentEvent", "login." );

                    expect( function() { model.attemptRememberMeRecall( event ); } ).notToThrow();
                    expect( mockAuth.$count( "isLoggedIn" ) ).toBe( 0 );
                } );

                it( "attemptRememberMeRecall() bails when no cookie is present", function() {
                    model.$( "hasRememberService", true );
                    mockAuth.$( "isLoggedIn", false );
                    mockRemember.$( "cookieExists", false );
                    mockRemember.$( "recallMe" );

                    var event = createStub();
                    event.$( "getCurrentEvent", "login." );

                    model.attemptRememberMeRecall( event );

                    expect( mockRemember.$count( "recallMe" ) ).toBe( 0 );
                } );

                it( "attemptRememberMeRecall() logs in + records an attempt on a valid cookie", function() {
                    model.$( "hasRememberService", true );
                    mockAuth.$( "isLoggedIn", false );
                    mockAuth.$( "login" );
                    mockRemember.$( "cookieExists", true );

                    var user = createStub();
                    user.$( "isLoaded", true );
                    user.$( "getUsername", "admin@domain.com" );
                    user.$( "canAuthenticate", true );
                    mockRemember.$( "recallMe", user );

                    mockAudit.$( "recordAttempt" );

                    var event = createStub();
                    event.$( "getCurrentEvent", "login." );

                    model.attemptRememberMeRecall( event );

                    expect( mockAuth.$once( "login" ) ).toBeTrue();
                    // Recall ends in completeLogin(), so it gets a new session id too.
                    expect( model.$once( "rotateSessionId" ) ).toBeTrue();
                    expect( mockAudit.$once( "recordAttempt" ) ).toBeTrue();
                } );

                it( "attemptRememberMeRecall() refuses a user that canAuthenticate() denies", function() {
                    model.$( "hasRememberService", true );
                    mockAuth.$( "isLoggedIn", false );
                    mockAuth.$( "login" );
                    mockRemember.$( "cookieExists", true );
                    mockRemember.$( "forgetMe" );

                    var user = createStub();
                    user.$( "isLoaded", true );
                    user.$( "getUsername", "admin@domain.com" );
                    user.$( "canAuthenticate", false );
                    mockRemember.$( "recallMe", user );

                    mockAudit.$( "recordAttempt" );

                    var event = createStub();
                    event.$( "getCurrentEvent", "login." );

                    model.attemptRememberMeRecall( event );

                    // No session, the token is removed, and the denial is audited as a failure.
                    expect( mockAuth.$count( "login" ) ).toBe( 0 );
                    expect( mockRemember.$once( "forgetMe" ) ).toBeTrue();
                    expect( mockAudit.$once( "recordAttempt" ) ).toBeTrue();
                    expect( mockAudit.$callLog().recordAttempt[ 1 ].success ).toBeFalse();
                } );

                it( "attemptRememberMeRecall() forgets the user on InvalidToken", function() {
                    model.$( "hasRememberService", true );
                    mockAuth.$( "isLoggedIn", false );
                    mockRemember.$( "cookieExists", true );
                    mockRemember.$( "recallMe" ).$throws( type = "InvalidToken", message = "bad" );
                    mockRemember.$( "forgetMe" );

                    var event = createStub();
                    event.$( "getCurrentEvent", "login." );

                    expect( function() { model.attemptRememberMeRecall( event ); } ).notToThrow();
                    expect( mockRemember.$once( "forgetMe" ) ).toBeTrue();
                } );

            } );

            describe( "remember-me backend failure tolerance", function() {

                beforeEach( function( currentSpec ) {
                    // Use a fake logger so these tests can check for an error.
                    // Tests outside this describe block still use the real logger.
                    variables.mockLogger = createStub();
                    mockLogger.$( "error" );
                    model.$property( propertyName = "logger", mock = mockLogger );
                } );

                it( "rememberMe() logs an error and continues when the backend throws", function() {
                    model.$( "hasRememberService", true );
                    mockAuth.$( "getUserId", 1 );
                    mockRemember.$( "rememberMe" ).$throws( type = "Database", message = "backend down" );

                    expect( function() { model.rememberMe(); } ).notToThrow();
                    expect( mockLogger.$once( "error" ) ).toBeTrue();
                } );

                it( "forgetMe() logs an error and continues when the backend throws", function() {
                    model.$( "hasRememberService", true );
                    mockRemember.$( "forgetMe" ).$throws( type = "Database", message = "backend down" );

                    expect( function() { model.forgetMe(); } ).notToThrow();
                    expect( mockLogger.$once( "error" ) ).toBeTrue();
                } );

                it( "logOut() completes when the remember-me backend throws", function() {
                    model.$( "hasRememberService", true );
                    mockAuth.$( "getUser", createStub() );
                    mockAuth.$( "logout" );
                    mockRemember.$( "forgetMe" ).$throws( type = "Database", message = "backend down" );

                    expect( function() { model.logOut(); } ).notToThrow();
                    // Logout must end the cbAuth session even if token removal fails.
                    expect( mockAuth.$once( "logout" ) ).toBeTrue();
                    expect( mockLogger.$once( "error" ) ).toBeTrue();
                } );

                it( "attemptRememberMeRecall() logs and skips on a non-InvalidToken failure, leaving the cookie alone", function() {
                    model.$( "hasRememberService", true );
                    mockAuth.$( "isLoggedIn", false );
                    mockRemember.$( "cookieExists", true );
                    mockRemember.$( "recallMe" ).$throws( type = "Database", message = "backend down" );
                    // Register forgetMe() before checking its call count.
                    // MockBox returns -1 when $count() checks an unknown method.
                    mockRemember.$( "forgetMe" );

                    var event = createStub();
                    event.$( "getCurrentEvent", "login." );

                    expect( function() { model.attemptRememberMeRecall( event ); } ).notToThrow();
                    expect( mockLogger.$once( "error" ) ).toBeTrue();
                    // A service outage does not mean the token is invalid. Keep the cookie.
                    expect( mockRemember.$count( "forgetMe" ) ).toBe( 0 );
                } );

                it( "attemptRememberMeRecall() logs and skips when the remember service itself cannot be built", function() {
                    // Make getRemember() fail as it did when WireBox lost the service mapping.
                    model.$( "hasRememberService", true );
                    model.$( "getRemember" ).$throws( type = "Injector.InstanceNotFoundException", message = "no mapping" );
                    mockAuth.$( "login" );

                    var event = createStub();
                    event.$( "getCurrentEvent", "login." );

                    expect( function() { model.attemptRememberMeRecall( event ); } ).notToThrow();
                    expect( mockLogger.$once( "error" ) ).toBeTrue();
                    expect( mockAuth.$count( "login" ) ).toBe( 0 );
                } );

                it( "attemptRememberMeRecall() logs and continues when the InvalidToken cleanup forgetMe also throws", function() {
                    model.$( "hasRememberService", true );
                    mockAuth.$( "isLoggedIn", false );
                    mockRemember.$( "cookieExists", true );
                    mockRemember.$( "recallMe" ).$throws( type = "InvalidToken", message = "bad" );
                    mockRemember.$( "forgetMe" ).$throws( type = "Database", message = "backend down" );

                    var event = createStub();
                    event.$( "getCurrentEvent", "login." );

                    expect( function() { model.attemptRememberMeRecall( event ); } ).notToThrow();
                    // attemptRememberMeRecall() tries to remove the bad token.
                    // The method logs the removal error instead of throwing it.
                    expect( mockRemember.$once( "forgetMe" ) ).toBeTrue();
                    expect( mockLogger.$once( "error" ) ).toBeTrue();
                } );

                it( "attemptRememberMeRecall() still recalls the user when the audit service is broken", function() {
                    // The user stays logged in when the audit write fails.
                    //
                    // Make recordAttempt() throw instead of createAttempt(). MockBox
                    // does not run $throws() for methods like createAttempt() that
                    // have a void return type.
                    model.$( "hasRememberService", true );
                    mockAuth.$( "isLoggedIn", false );
                    mockAuth.$( "login" );
                    mockRemember.$( "cookieExists", true );

                    var user = createStub();
                    user.$( "isLoaded", true );
                    user.$( "getUsername", "admin@domain.com" );
                    user.$( "canAuthenticate", true );
                    mockRemember.$( "recallMe", user );

                    mockAudit.$( "recordAttempt" ).$throws( type = "Database", message = "audit backend down" );

                    var event = createStub();
                    event.$( "getCurrentEvent", "login." );

                    expect( function() { model.attemptRememberMeRecall( event ); } ).notToThrow();
                    expect( mockAuth.$once( "login" ) ).toBeTrue( "auth.login should have been called once" );
                    expect( mockLogger.$once( "error" ) ).toBeTrue( "logger.error should have been called once" );
                } );

            } );

            describe( "user lookup", function() {

                it( "getUserByEmailAddress proxies to the host user service", function() {
                    var user = createStub();
                    user.$( "isLoaded", true );
                    mockUserSvc.$( "retrieveUserByUsername", user );

                    expect( model.getUserByEmailAddress( "admin@domain.com" ) ).toBe( user );
                } );

                it( "getUserByEmailAddressOrFail throws EntityNotFound on null-object", function() {
                    var user = createStub();
                    user.$( "isLoaded", false );
                    mockUserSvc.$( "retrieveUserByUsername", user );

                    expect( function() {
                        model.getUserByEmailAddressOrFail( "ghost@example.com" );
                    } ).toThrow( type = "EntityNotFound" );
                } );

                it( "getUserByPasswordResetKeyOrFail throws InvalidKey on bad key", function() {
                    var user = createStub();
                    user.$( "isLoaded", true );
                    user.$( "isValidPasswordResetKey", false );
                    mockUserSvc.$( "retrieveUserByUsername", user );

                    expect( function() {
                        model.getUserByPasswordResetKeyOrFail( "admin@domain.com", "bad-key" );
                    } ).toThrow( type = "InvalidKey" );
                } );

                it( "getUserByPasswordResetKeyOrFail returns the user on a valid key", function() {
                    var user = createStub();
                    user.$( "isLoaded", true );
                    user.$( "isValidPasswordResetKey", true );
                    mockUserSvc.$( "retrieveUserByUsername", user );

                    expect( model.getUserByPasswordResetKeyOrFail( "admin@domain.com", "good-key" ) ).toBe( user );
                } );

            } );

            describe( "enablePasswordReset() reset-link encoding (25A)", function() {

                it( "URL-encodes the email so + and @ cannot corrupt the reset link", function() {
                    // A raw '+' arrives at the server as a space and a raw '@' splits the
                    // query string, so an unencoded address produces a link that never
                    // matches. Both characters must be percent-encoded in the built link.
                    var user = createStub();
                    user.$( "createPasswordResetKey", "deadbeefkey" );

                    // getRequestContext() is private; stub it so buildLink() returns a known base.
                    var mockContext = createStub();
                    mockContext.$( "buildLink", "http://site/login/update/" );
                    model.$( "getRequestContext", mockContext );
                    model.$( "getUserByEmailAddressOrFail", user );

                    // capture the link handed to the email renderer instead of rendering/mailing.
                    model.$( "renderEmailBody", "<html>reset body</html>" );

                    var mockMail    = createStub();
                    var mailPayload = createStub();
                    mailPayload.$( "hasErrors", false );
                    mockMail.$( "newMail", mailPayload );
                    mockMail.$( "send", mailPayload );
                    model.$( "getMailService", mockMail );

                    model.enablePasswordReset( "dave+test@example.com" );

                    // the link is the 2nd positional arg to renderEmailBody( viewKey, { link, ... } )
                    var renderArgs = model.$callLog().renderEmailBody[ 1 ];
                    var data       = structKeyExists( renderArgs, "2" ) ? renderArgs[ 2 ] : renderArgs.args;

                    expect( data.link ).toInclude( "dave%2Btest%40example", "email + and @ must be percent-encoded" );
                    expect( data.link ).notToInclude( "dave+test@example.com", "the raw address must not appear in the link" );
                } );

            } );

            describe( "buildEmailLink() trusted link host", function() {

                beforeEach( function( currentSpec ) {
                    // A forged X-Forwarded-Host is exactly what this stub's link looks like.
                    variables.mockContext = createStub();
                    mockContext.$( "buildLink", "http://evil.example/login/update/" );
                    model.$( "getRequestContext", mockContext );

                    variables.mockRouter = createStub();
                    mockRouter.$( "getMultiDomainDiscovery", true );
                    model.$property( propertyName = "router", mock = mockRouter );

                    variables.mockLogger = createStub();
                    mockLogger.$( "canWarn", true );
                    mockLogger.$( "warn" );
                    model.$property( propertyName = "logger", mock = mockLogger );
                } );

                it( "replaces the request's host with the configured origin", function() {
                    useLinkBaseUrl( "https://app.example.com" );

                    expect( model.buildEmailLink( "login.update." ) ).toBe( "https://app.example.com/login/update/" );
                } );

                it( "keeps a port and drops a trailing slash", function() {
                    useLinkBaseUrl( " https://app.example.com:8443/ " );

                    expect( model.buildEmailLink( "login.update." ) ).toBe( "https://app.example.com:8443/login/update/" );
                } );

                it( "keeps the routing app mapping in the path", function() {
                    mockContext.$( "buildLink", "http://evil.example/myapp/login/update/" );
                    useLinkBaseUrl( "https://app.example.com" );

                    expect( model.buildEmailLink( "login.update." ) ).toBe( "https://app.example.com/myapp/login/update/" );
                } );

                it( "passes the ColdBox link through when the setting is empty", function() {
                    useLinkBaseUrl( "" );

                    expect( model.buildEmailLink( "login.update." ) ).toBe( "http://evil.example/login/update/" );
                } );

                it( "warns once when the setting is empty and the router trusts the request's host", function() {
                    useLinkBaseUrl( "" );

                    model.buildEmailLink( "login.update." );
                    model.buildEmailLink( "login.update." );

                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                } );

                it( "does not warn when the router uses a fixed base URL", function() {
                    useLinkBaseUrl( "" );
                    mockRouter.$( "getMultiDomainDiscovery", false );

                    model.buildEmailLink( "login.update." );

                    expect( mockLogger.$count( "warn" ) ).toBe( 0 );
                } );

                it( "does not warn when a link base URL is configured", function() {
                    useLinkBaseUrl( "https://app.example.com" );

                    model.buildEmailLink( "login.update." );

                    expect( mockLogger.$count( "warn" ) ).toBe( 0 );
                } );

                for ( var invalid in [ "https://app.example.com/path", "javascript:alert(1)", "app.example.com", "ftp://app.example.com", "https://app.example.com?x=1", "https://app.example.com##frag" ] ) {
                    it(
                        title = "throws login.InvalidLinkBaseUrl for '#invalid#'",
                        data  = { "invalid": invalid },
                        body  = function( data ) {
                            useLinkBaseUrl( data.invalid );

                            expect( function() {
                                model.buildEmailLink( "login.update." );
                            } ).toThrow( "login.InvalidLinkBaseUrl" );
                        }
                    );
                }

                it( "uses the trusted origin in the reset email", function() {
                    useLinkBaseUrl( "https://app.example.com" );

                    var user = createStub();
                    user.$( "createPasswordResetKey", "deadbeefkey" );
                    model.$( "getUserByEmailAddressOrFail", user );
                    model.$( "renderEmailBody", "<html>reset body</html>" );

                    var mockMail    = createStub();
                    var mailPayload = createStub();
                    mailPayload.$( "hasErrors", false );
                    mockMail.$( "newMail", mailPayload );
                    mockMail.$( "send", mailPayload );
                    model.$( "getMailService", mockMail );

                    model.enablePasswordReset( "admin@domain.com" );

                    var renderArgs = model.$callLog().renderEmailBody[ 1 ];
                    var data       = structKeyExists( renderArgs, "2" ) ? renderArgs[ 2 ] : renderArgs.args;

                    // Engines disagree on encoding the "." in the address, so pin the prefix and the key.
                    expect( left( data.link, 51 ) ).toBe( "https://app.example.com/login/update/?emailAddress=" );
                    expect( data.link ).toInclude( "&key=deadbeefkey" );
                    expect( data.link ).notToInclude( "evil.example" );
                } );

            } );

            describe( "resolveClientIp()", function() {

                it( "uses the remote address when upstream headers are not trusted", function() {
                    var ip = model.resolveClientIp(
                        headers       = { "X-Forwarded-For": "6.6.6.6" },
                        remoteAddr    = "10.0.0.1",
                        trustUpstream = false
                    );
                    expect( ip ).toBe( "10.0.0.1" );
                } );

                it( "uses the RIGHTMOST X-Forwarded-For entry, which the proxy appended", function() {
                    // The client sent 6.6.6.6; the proxy appended the address it really saw.
                    var ip = model.resolveClientIp(
                        headers       = { "X-Forwarded-For": "6.6.6.6, 1.2.3.4" },
                        remoteAddr    = "10.0.0.1",
                        trustUpstream = true
                    );
                    expect( ip ).toBe( "1.2.3.4" );
                } );

                it( "reads a configured single-value header", function() {
                    var ip = model.resolveClientIp(
                        headers       = { "X-Forwarded-For": "6.6.6.6, 9.9.9.9", "CF-Connecting-IP": "1.2.3.4" },
                        remoteAddr    = "10.0.0.1",
                        trustUpstream = true,
                        headerName    = "CF-Connecting-IP"
                    );
                    expect( ip ).toBe( "1.2.3.4" );
                } );

                it( "falls back to the remote address when the header is missing or blank", function() {
                    expect( model.resolveClientIp( headers = {}, remoteAddr = "10.0.0.1", trustUpstream = true ) ).toBe( "10.0.0.1" );
                    expect( model.resolveClientIp( headers = { "X-Forwarded-For": " " }, remoteAddr = "10.0.0.1", trustUpstream = true ) ).toBe( "10.0.0.1" );
                } );

                it( "ignores x-cluster-client-ip unless it is the configured header", function() {
                    var ip = model.resolveClientIp(
                        headers       = { "x-cluster-client-ip": "6.6.6.6" },
                        remoteAddr    = "10.0.0.1",
                        trustUpstream = true
                    );
                    expect( ip ).toBe( "10.0.0.1" );
                } );

                it( "defaults an empty remote address to 127.0.0.1", function() {
                    expect( model.resolveClientIp( headers = {}, remoteAddr = "" ) ).toBe( "127.0.0.1" );
                } );

            } );

            describe( "sendPasswordUpdatedConfirmation()", function() {

                it( "renders the confirmation view and mails it to the user with the configured subject", function() {
                    // Swap in stubs for the renderer + mail service so the spec neither
                    // renders a real layout nor sends real mail. settings.email.layout
                    // defaults to "email", so the layout() branch runs -- but we stub both
                    // branches to keep the test robust if that default ever changes.
                    var mockRenderer = createStub();
                    mockRenderer.$( "layout", "<html>confirmation body</html>" );
                    mockRenderer.$( "view", "<html>confirmation body</html>" );

                    var mockMail    = createStub();
                    var mailPayload = createStub();
                    // send() returns the populated Mail bean; logMailResult calls
                    // hasErrors() on it, so the stub must answer that (no error here).
                    mailPayload.$( "hasErrors", false );
                    mockMail.$( "newMail", mailPayload );
                    mockMail.$( "send", mailPayload );

                    model.$property( propertyName = "renderer", mock = mockRenderer );
                    model.$( "getMailService", mockMail );

                    var user = createStub();
                    user.$( "getDisplayName", "Ada" );

                    model.sendPasswordUpdatedConfirmation( "admin@domain.com", user );

                    // exactly one email was built and sent
                    expect( mockMail.$once( "send" ) ).toBeTrue();

                    // ...addressed to the user, with the subject from settings.update.emailSubject
                    var args = mockMail.$callLog().newMail[ 1 ];
                    expect( args.to ).toBe( "admin@domain.com" );
                    expect( args.subject ).toBe( model.$getProperty( "settings" ).update.emailSubject );
                } );

            } );

            describe( "logOut()", function() {

                it( "calls auth.logout and forgetMe (no-op when remember absent)", function() {
                    var user = createStub();
                    mockAuth.$( "getUser", user );
                    mockAuth.$( "logout" );
                    model.$( "hasRememberService", false );

                    expect( function() { model.logOut(); } ).notToThrow();
                    expect( mockAuth.$once( "logout" ) ).toBeTrue();
                } );

            } );

            describe( "resolveTheme()", function() {

                beforeEach( function() {
                    // Capture warnings. Register every method before asserting a count:
                    // $count returns -1 for a method that was never stubbed.
                    variables.mockLogger = createStub();
                    mockLogger.$( "warn" );
                    mockLogger.$( "error" );
                    mockLogger.$( "canWarn", true );
                    mockLogger.$( "canError", true );
                    model.$property( "logger", "variables", mockLogger );
                    model.$( "getPaletteNames", [ "amber", "emerald", "mono", "synthwave" ] );
                } );

                it( "describes the standalone look for 'auto'", function() {
                    var t = model.resolveTheme( { theme: "auto" } );
                    expect( t.provider ).toBeFalse();
                    expect( t.prefix ).toBe( "login" );
                    expect( t.name ).toBe( "login" );
                    expect( t.mode ).toBe( "auto" );
                    expect( t.modes ).toBe( "light dark" );
                    expect( t.defaultMode ).toBe( "auto" );
                    // Never "auto": the server prints a concrete mode the boot script corrects.
                    expect( t.initialMode ).toBe( "light" );
                    expect( t.allowUserMode ).toBeFalse();
                    expect( t.modeStorageKey ).toBe( "" );
                    expect( t.legacyModeKey ).toBe( "" );
                    expect( t.shipKit ).toBeTrue();
                    expect( t.shipModuleCss ).toBeTrue();
                    expect( t.headMarkup ).toBe( "" );
                    expect( t.htmlAttributes ).toBeStruct().toBeEmpty();
                } );

                it( "fixes the mode for 'light' and 'dark'", function() {
                    var light = model.resolveTheme( { theme: "light" } );
                    expect( light.modes ).toBe( "light" );
                    expect( light.defaultMode ).toBe( "light" );
                    expect( light.initialMode ).toBe( "light" );

                    var dark = model.resolveTheme( { theme: "dark" } );
                    expect( dark.modes ).toBe( "dark" );
                    expect( dark.defaultMode ).toBe( "dark" );
                    expect( dark.initialMode ).toBe( "dark" );
                } );

                it( "ships no CSS for 'unstyled'", function() {
                    var t = model.resolveTheme( { theme: "unstyled", palette: "emerald", accent: "##1d4ed8" } );
                    expect( t.mode ).toBe( "unstyled" );
                    expect( t.shipKit ).toBeFalse();
                    expect( t.shipModuleCss ).toBeFalse();
                    expect( t.palette ).toBe( "" );
                    expect( t.accentCss ).toBe( "" );
                } );

                it( "maps the simple* themes to their base mode and warns once each", function() {
                    expect( model.resolveTheme( { theme: "simpleDark" } ).mode ).toBe( "dark" );
                    expect( model.resolveTheme( { theme: "simpleDark" } ).mode ).toBe( "dark" );
                    expect( model.resolveTheme( { theme: "simpleLight" } ).mode ).toBe( "light" );
                    expect( model.resolveTheme( { theme: "SimpleAuto" } ).mode ).toBe( "auto" );
                    expect( mockLogger.$count( "warn" ) ).toBe( 3 );
                } );

                it( "maps 'none' to 'auto' and explains why, once", function() {
                    var t = model.resolveTheme( { theme: "none" } );
                    model.resolveTheme( { theme: "none" } );
                    expect( t.mode ).toBe( "auto" );
                    expect( t.shipKit ).toBeTrue();
                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                    expect( mockLogger.$callLog().warn[ 1 ][ 1 ] ).toInclude( "--ntn-*" );
                } );

                it( "falls back to 'auto' on an unknown theme and warns once", function() {
                    expect( model.resolveTheme( { theme: "bogus" } ).mode ).toBe( "auto" );
                    model.resolveTheme( { theme: "bogus" } );
                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                } );

                it( "does not warn for a valid theme in any casing", function() {
                    expect( model.resolveTheme( { theme: "DARK" } ).mode ).toBe( "dark" );
                    expect( model.resolveTheme( {} ).mode ).toBe( "auto" );
                    expect( mockLogger.$count( "warn" ) ).toBe( 0 );
                } );

                it( "accepts a built palette and names its Vite entry", function() {
                    var t = model.resolveTheme( { theme: "auto", palette: "Emerald" } );
                    expect( t.palette ).toBe( "emerald" );
                    expect( t.paletteEntry ).toBe( "resources/kits/nocturne/themes/emerald.css" );
                } );

                it( "ignores a palette the build did not produce, and warns once", function() {
                    // violet is the kit's built-in default and has no palette file.
                    var t = model.resolveTheme( { theme: "auto", palette: "violet" } );
                    model.resolveTheme( { theme: "auto", palette: "violet" } );
                    expect( t.palette ).toBe( "" );
                    expect( t.paletteEntry ).toBe( "" );
                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                } );

                it( "builds the accent ramp from a hex or oklch() colour", function() {
                    var hex = model.resolveTheme( { theme: "auto", accent: "##1d4ed8" } ).accentCss;
                    expect( hex ).toInclude( "--ntn-accent-600:##1d4ed8" );
                    expect( hex ).toInclude( "--ntn-accent-fg:" );
                    expect( model.resolveTheme( { theme: "auto", accent: "oklch(0.6 0.16 258)" } ).accentCss ).toInclude( "--ntn-accent-500:" );
                } );

                it( "picks a dark ink and dark check art for a light accent", function() {
                    var css = model.resolveTheme( { theme: "auto", accent: "##f5c542" } ).accentCss;
                    expect( css ).notToInclude( "--ntn-accent-fg:##ffffff" );
                    expect( css ).toInclude( "--ntn-check-mark:var(--ntn-check-mark-ink)" );
                } );

                it( "drops other colour syntaxes and injection attempts, and warns once each", function() {
                    expect( model.resolveTheme( { theme: "auto", accent: "rgb(29, 78, 216)" } ).accentCss ).toBe( "" );
                    expect( model.resolveTheme( { theme: "auto", accent: "rgb(29, 78, 216)" } ).accentCss ).toBe( "" );
                    var t = model.resolveTheme( { theme: "auto", accent: "red; } body { display:none" } );
                    expect( t.accentCss ).toBe( "" );
                    expect( mockLogger.$count( "warn" ) ).toBe( 2 );
                } );

                it( "reports the accepted accent, and nothing for a rejected one", function() {
                    expect( model.resolveTheme( { theme: "auto", accent: " ##1d4ed8 " } ).accent ).toBe( "##1d4ed8" );
                    expect( model.resolveTheme( { theme: "auto", accent: "rgb(1,2,3)" } ).accent ).toBe( "" );
                } );

                it( "no longer returns the 2.x Bootstrap keys", function() {
                    var t = model.resolveTheme( { theme: "auto" } );
                    for ( var key in [ "key", "bodyClass", "bsColorMode", "shipStructural", "shipTheme" ] ) {
                        expect( t ).notToHaveKey( key );
                    }
                } );

                it( "never echoes the host's accent string into the CSS", function() {
                    var css = model.resolveTheme( { theme: "auto", accent: "oklch(0.6 0.16 258)" } ).accentCss;
                    expect( css ).notToInclude( "oklch(" );
                } );

            } );

            describe( "theme provider", function() {

                beforeEach( function() {
                    variables.mockLogger = createStub();
                    mockLogger.$( "warn" );
                    mockLogger.$( "error" );
                    model.$property( "logger", "variables", mockLogger );
                    model.$( "getPaletteNames", [ "emerald" ] );

                    variables.provider = getInstance( "MockThemeProvider@cblogin" ).reset();
                    variables.providerSettings = duplicate( model.$getProperty( "settings" ) );
                    providerSettings.themeProvider = "MockThemeProvider@cblogin";
                    model.$property( "settings", "variables", providerSettings );
                } );

                afterEach( function() {
                    getInstance( "MockThemeProvider@cblogin" ).reset();
                } );

                describe( "fetchProviderTheme()", function() {

                    it( "returns {} when no provider is configured", function() {
                        providerSettings.themeProvider = "";
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( provider.getCalls() ).toBe( 0 );
                    } );

                    it( "returns the provider's answer and keeps it for the request", function() {
                        var prc = {};
                        expect( model.fetchProviderTheme( createStub(), prc ).prefix ).toBe( "acme" );
                        model.fetchProviderTheme( createStub(), prc );
                        expect( provider.getCalls() ).toBe( 1 );
                        expect( prc ).toHaveKey( "_loginProviderTheme" );
                    } );

                    it( "soft-fails and logs once when the provider throws", function() {
                        provider.setThrows( true );
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( mockLogger.$count( "error" ) ).toBe( 1 );
                    } );

                    it( "soft-fails and logs once when the provider cannot be resolved", function() {
                        providerSettings.themeProvider = "NoSuchProvider@nowhere";
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( mockLogger.$count( "error" ) ).toBe( 1 );
                    } );

                    it( "treats an empty answer as 'use the standalone look' without logging", function() {
                        provider.setTheme( {} );
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( mockLogger.$count( "error" ) ).toBe( 0 );
                    } );

                } );

                describe( "resolveTheme() with a provider theme", function() {

                    it( "takes the provider's values", function() {
                        var t = model.resolveTheme( { theme: "auto" }, provider.defaultTheme() );
                        expect( t.provider ).toBeTrue();
                        expect( t.prefix ).toBe( "acme" );
                        expect( t.name ).toBe( "acme-theme" );
                        expect( t.modes ).toBe( "dark light" );
                        expect( t.defaultMode ).toBe( "auto" );
                        expect( t.initialMode ).toBe( "dark" );
                        expect( t.allowUserMode ).toBeTrue();
                        expect( t.modeStorageKey ).toBe( "acme-mode" );
                        expect( t.legacyModeKey ).toBe( "acme-theme" );
                        expect( t.headMarkup ).toInclude( "data-acme-head" );
                        expect( t.htmlAttributes[ "data-density" ] ).toBe( "compact" );
                    } );

                    it( "ships no kit, palette or accent of its own, but keeps the module CSS", function() {
                        var t = model.resolveTheme( { theme: "auto", palette: "emerald", accent: "##1d4ed8" }, provider.defaultTheme() );
                        expect( t.shipKit ).toBeFalse();
                        expect( t.shipModuleCss ).toBeTrue();
                        expect( t.palette ).toBe( "" );
                        expect( t.paletteEntry ).toBe( "" );
                        expect( t.accentCss ).toBe( "" );
                    } );

                    it( "lets the provider opt out of the module CSS", function() {
                        var answer = provider.defaultTheme();
                        answer.shipModuleCss = false;
                        expect( model.resolveTheme( { theme: "auto" }, answer ).shipModuleCss ).toBeFalse();
                    } );

                    it( "drops the module CSS for 'unstyled' but keeps the provider's head markup", function() {
                        var t = model.resolveTheme( { theme: "unstyled" }, provider.defaultTheme() );
                        expect( t.shipModuleCss ).toBeFalse();
                        expect( t.headMarkup ).toInclude( "data-acme-head" );
                    } );

                    it( "keeps styling.logo unless the provider supplies one", function() {
                        expect( model.resolveTheme( { logo: "/host.png" }, provider.defaultTheme() ).logo ).toBe( "/host.png" );
                        var answer = provider.defaultTheme();
                        answer.logo = "/acme.png";
                        expect( model.resolveTheme( { logo: "/host.png" }, answer ).logo ).toBe( "/acme.png" );
                    } );

                    it( "ignores a provider without a valid prefix, and logs once", function() {
                        for ( var bad in [ "", "Acme", "acme-ui", "1acme", "acme;" ] ) {
                            var answer = provider.defaultTheme();
                            answer.prefix = bad;
                            var t = model.resolveTheme( { theme: "auto" }, answer );
                            expect( t.provider ).toBeFalse( "prefix [#bad#]" );
                            expect( t.prefix ).toBe( "login" );
                        }
                        model.resolveTheme( { theme: "auto" }, { prefix: "acme-ui" } );
                        expect( mockLogger.$count( "error" ) ).toBe( 5 );
                    } );

                    it( "falls back to defaults for invalid optional values", function() {
                        var t = model.resolveTheme( { theme: "auto" }, {
                            prefix         : "acme",
                            name           : "Bad Name!",
                            modes          : "dark sepia dark",
                            defaultMode    : "sometimes",
                            initialMode    : "light",
                            allowUserMode  : "maybe",
                            modeStorageKey : "acme mode<",
                            headMarkup     : { html: "a struct, not a string" }
                        } );
                        expect( t.name ).toBe( "acme" );
                        expect( t.modes ).toBe( "dark" );
                        expect( t.defaultMode ).toBe( "auto" );
                        // light is not in modes, so the first supported mode wins.
                        expect( t.initialMode ).toBe( "dark" );
                        expect( t.allowUserMode ).toBeFalse();
                        expect( t.modeStorageKey ).toBe( "" );
                        expect( t.headMarkup ).toBe( "" );
                    } );

                    it( "keeps only safe data-* html attributes", function() {
                        var t = model.resolveTheme( { theme: "auto" }, {
                            prefix         : "acme",
                            htmlAttributes : {
                                "data-density"    : "compact",
                                "DATA-Zone"       : "eu",
                                "onclick"         : "alert(1)",
                                "data-theme"      : "light",
                                "data-mode-key"   : "x",
                                "data-login-test" : "x",
                                "data-bad name"   : "x",
                                "data-complex"    : { a: 1 }
                            }
                        } );
                        // arraySort() in place: the member sort() returns a boolean on Adobe CF.
                        var kept = structKeyArray( t.htmlAttributes );
                        arraySort( kept, "text" );
                        expect( kept ).toBe( [ "data-density", "data-zone" ] );
                    } );

                } );

            } );

            describe( "getPaletteNames()", function() {

                it( "lists the palettes in the built Vite manifest", function() {
                    var names = model.getPaletteNames();
                    expect( names ).toBeArray();
                    expect( names ).toInclude( "emerald" );
                    expect( names ).notToInclude( "violet" );
                    // Sorted, and only names, never paths.
                    for ( var name in names ) {
                        expect( name ).toMatch( "^[a-z][a-z0-9-]*$" );
                    }
                } );

            } );

            describe( "applyLayout() theme extras", function() {

                it( "points the boot script at the module root with a content hash", function() {
                    var mockEvent = createStub();
                    mockEvent.$( "setLayout" );
                    mockEvent.$( "setHTTPHeader" );
                    mockEvent.$( "getModuleRoot", "/modules/cblogin" );
                    var prc = {};

                    model.applyLayout( mockEvent, prc );

                    expect( prc.theme.bootScriptUrl ).toMatch( "^/modules/cblogin/includes/boot/mode-boot\.js\?v=[0-9a-f]{10}$" );
                    expect( prc.theme ).toHaveKey( "version" );
                } );

                it( "publishes the provider's theme when one is configured", function() {
                    var provider = getInstance( "MockThemeProvider@cblogin" ).reset();
                    var s = duplicate( model.$getProperty( "settings" ) );
                    s.themeProvider = "MockThemeProvider@cblogin";
                    model.$property( "settings", "variables", s );

                    var mockEvent = createStub();
                    mockEvent.$( "setLayout" );
                    mockEvent.$( "setHTTPHeader" );
                    mockEvent.$( "getModuleRoot", "/modules/cblogin" );
                    var prc = {};

                    model.applyLayout( mockEvent, prc );
                    // Widgets.cfc runs a second event: the provider is asked once per request.
                    model.applyLayout( mockEvent, prc );

                    expect( prc.theme.provider ).toBeTrue();
                    expect( prc.theme.prefix ).toBe( "acme" );
                    expect( provider.getCalls() ).toBe( 1 );
                } );

                it( "hashes the boot script once per singleton", function() {
                    expect( model.getBootScriptHash() ).toBe( model.getBootScriptHash() );
                    expect( len( model.getBootScriptHash() ) ).toBe( 10 );
                } );

            } );

            describe( "resolveSecurityHeaders()", function() {

                // The struct the module actually ships. Specs copy and edit it so each one
                // states only the setting it is about.
                var SHIPPED = {
                    contentSecurityPolicy : "",
                    frameOptions          : "SAMEORIGIN",
                    referrerPolicy        : "strict-origin"
                };

                it( "sends the two shipped headers and no CSP by default", function() {
                    var h = model.resolveSecurityHeaders( duplicate( SHIPPED ) );

                    expect( h ).toHaveKey( "X-Frame-Options" );
                    expect( h[ "X-Frame-Options" ] ).toBe( "SAMEORIGIN" );
                    expect( h ).toHaveKey( "Referrer-Policy" );
                    expect( h[ "Referrer-Policy" ] ).toBe( "strict-origin" );

                    // The whole point of the change: this module ships no policy, because a
                    // hard-coded frame-src blocked every captcha provider except reCAPTCHA.
                    expect( h ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "omits a header whose setting is an empty string", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions   = "";
                    config.referrerPolicy = "";

                    var h = model.resolveSecurityHeaders( config );

                    expect( h ).notToHaveKey( "X-Frame-Options" );
                    expect( h ).notToHaveKey( "Referrer-Policy" );
                    expect( h ).toBeEmpty();
                } );

                it( "sends a host-configured CSP exactly as written", function() {
                    var config = duplicate( SHIPPED );
                    config.contentSecurityPolicy = "default-src 'self'; frame-src https://challenges.cloudflare.com";

                    var h = model.resolveSecurityHeaders( config );

                    expect( h[ "Content-Security-Policy" ] ).toBe( config.contentSecurityPolicy );
                } );

                it( "drops an unknown frameOptions value instead of sending it", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions = "ALLOW-FROM https://partner.example";

                    var h = model.resolveSecurityHeaders( config );

                    // ALLOW-FROM was removed from the spec; sending it protects nobody.
                    expect( h ).notToHaveKey( "X-Frame-Options" );
                    // The other headers still resolve.
                    expect( h ).toHaveKey( "Referrer-Policy" );
                } );

                it( "drops an unknown referrerPolicy value instead of sending it", function() {
                    var config = duplicate( SHIPPED );
                    config.referrerPolicy = "strict";

                    var h = model.resolveSecurityHeaders( config );

                    expect( h ).notToHaveKey( "Referrer-Policy" );
                    expect( h ).toHaveKey( "X-Frame-Options" );
                } );

                it( "returns canonical casing when a host miscases a value", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions   = "sameorigin";
                    config.referrerPolicy = "SAME-ORIGIN";

                    var h = model.resolveSecurityHeaders( config );

                    expect( h[ "X-Frame-Options" ] ).toBe( "SAMEORIGIN" );
                    expect( h[ "Referrer-Policy" ] ).toBe( "same-origin" );
                } );

                it( "accepts DENY for frameOptions", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions = "DENY";

                    expect( model.resolveSecurityHeaders( config )[ "X-Frame-Options" ] ).toBe( "DENY" );
                } );

                it( "trims surrounding whitespace off a configured value", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions = "  DENY  ";

                    expect( model.resolveSecurityHeaders( config )[ "X-Frame-Options" ] ).toBe( "DENY" );
                } );

                it( "refuses a CSP containing a line break", function() {
                    // Response splitting: everything after the CRLF would be read as another
                    // header. Settings can come from an environment variable, so the value is
                    // checked rather than trusted.
                    var config = duplicate( SHIPPED );
                    config.contentSecurityPolicy = "default-src 'self'#chr( 13 )##chr( 10 )#X-Evil: 1";

                    expect( model.resolveSecurityHeaders( config ) ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "refuses a CSP containing a bare line feed", function() {
                    var config = duplicate( SHIPPED );
                    config.contentSecurityPolicy = "default-src 'self'#chr( 10 )#X-Evil: 1";

                    expect( model.resolveSecurityHeaders( config ) ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "falls back to the shipped defaults when keys are missing", function() {
                    // A host may override one key, and a foreign caller may pass a partial
                    // struct. Neither should lose the other headers.
                    var h = model.resolveSecurityHeaders( { frameOptions: "DENY" } );

                    expect( h[ "X-Frame-Options" ] ).toBe( "DENY" );
                    expect( h[ "Referrer-Policy" ] ).toBe( "strict-origin" );
                    expect( h ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "returns an empty struct when every header is disabled", function() {
                    var h = model.resolveSecurityHeaders( {
                        contentSecurityPolicy : "",
                        frameOptions          : "",
                        referrerPolicy        : ""
                    } );

                    expect( h ).toBeEmpty();
                } );

            } );

            describe( "security header emission", function() {

                // These specs prove the headers are actually put on the response. An
                // integration spec cannot prove it here: the harness installs cbsecurity,
                // which replaces the same headers at postProcess, so the wire shows its
                // values rather than the module's. See the header block in MainTest.

                // A request context that records what the service asked it to do.
                var stubEvent = function() {
                    var e = createStub();
                    e.$( "setLayout" );
                    e.$( "setHTTPHeader" );
                    e.$( "getModuleRoot", "/modules/cblogin" );
                    return e;
                };

                it( "applyLayout sends one header per resolved value", function() {
                    // The real public seam, using the module's shipped settings: two headers,
                    // because contentSecurityPolicy ships empty.
                    var mockEvent = stubEvent();
                    var prc       = {};

                    model.applyLayout( mockEvent, prc );

                    expect( mockEvent.$count( "setHTTPHeader" ) ).toBe( 2 );
                    expect( prc ).toHaveKey( "securityHeaders" );
                    expect( prc.securityHeaders[ "X-Frame-Options" ] ).toBe( "SAMEORIGIN" );
                } );

                it( "applyLayout passes the name and value as NAMED arguments", function() {
                    // setHTTPHeader( statusCode, statusText, name, value ) branches on whether
                    // statusCode was passed. Calling it positionally would set a response
                    // status code instead of a header, so the named arguments are required.
                    var mockEvent = stubEvent();

                    model.applyLayout( mockEvent, {} );

                    var call = mockEvent.$callLog().setHTTPHeader[ 1 ];
                    expect( call ).toHaveKey( "name" );
                    expect( call ).notToHaveKey( "statusCode" );
                    expect( call.name ).toBe( "X-Frame-Options" );
                    expect( call.value ).toBe( "SAMEORIGIN" );
                } );

                it( "emitSecurityHeaders sends nothing when every header is disabled", function() {
                    makePublic( model, "emitSecurityHeaders" );

                    var mockEvent = createStub();
                    // Register the method first: $count returns -1 for a method never stubbed.
                    mockEvent.$( "setHTTPHeader" );

                    model.emitSecurityHeaders( mockEvent, structNew( "ordered" ) );

                    expect( mockEvent.$count( "setHTTPHeader" ) ).toBe( 0 );
                } );

                it( "emitSecurityHeaders sends every header it is given", function() {
                    makePublic( model, "emitSecurityHeaders" );

                    var mockEvent = createStub();
                    mockEvent.$( "setHTTPHeader" );

                    var headers = structNew( "ordered" );
                    headers[ "Content-Security-Policy" ] = "default-src 'self'";
                    headers[ "X-Frame-Options" ]         = "DENY";
                    headers[ "Referrer-Policy" ]         = "no-referrer";

                    model.emitSecurityHeaders( mockEvent, headers );

                    expect( mockEvent.$count( "setHTTPHeader" ) ).toBe( 3 );

                    var calls = mockEvent.$callLog().setHTTPHeader;
                    expect( calls[ 1 ].name ).toBe( "Content-Security-Policy" );
                    expect( calls[ 1 ].value ).toBe( "default-src 'self'" );
                } );

            } );

            describe( "isSafeRedirectTarget()", function() {

                // currentHost is passed explicitly so the spec never depends on cgi.server_name.
                var HOST = "myhost.com";

                it( "allows a relative URI", function() {
                    expect( model.isSafeRedirectTarget( "/admin/", [], HOST ) ).toBeTrue();
                    expect( model.isSafeRedirectTarget( "/admin/secret/?next=1", [], HOST ) ).toBeTrue();
                } );

                it( "allows a ./ relative path", function() {
                    expect( model.isSafeRedirectTarget( "./admin/pages/", [], HOST ) ).toBeTrue();
                    expect( model.isSafeRedirectTarget( "./", [], HOST ) ).toBeTrue();
                } );

                it( "rejects a ../ parent-directory path", function() {
                    expect( model.isSafeRedirectTarget( "../admin/", [], HOST ) ).toBeFalse();
                } );

                it( "rejects .// because it normalizes to a protocol-relative URL", function() {
                    // The ./ rewrite has to run BEFORE the "//" check, or this slips through.
                    expect( model.isSafeRedirectTarget( ".//evil.com", [], HOST ) ).toBeFalse();
                } );

                it( "allows internal event names (plain and module-qualified)", function() {
                    expect( model.isSafeRedirectTarget( "dashboard.index", [], HOST ) ).toBeTrue();
                    expect( model.isSafeRedirectTarget( "cblogin:reset.index", [], HOST ) ).toBeTrue();
                } );

                it( "allows an absolute URL on the same host", function() {
                    expect( model.isSafeRedirectTarget( "https://myhost.com/admin", [], HOST ) ).toBeTrue();
                } );

                it( "rejects an absolute URL on a different host", function() {
                    expect( model.isSafeRedirectTarget( "http://evil.com/phish", [], HOST ) ).toBeFalse();
                    expect( model.isSafeRedirectTarget( "https://myhost.com.evil.com/x", [], HOST ) ).toBeFalse();
                } );

                it( "allows a foreign host only when it is allowlisted", function() {
                    expect( model.isSafeRedirectTarget( "https://sso.example.com/auth", [], HOST ) ).toBeFalse();
                    expect( model.isSafeRedirectTarget( "https://sso.example.com/auth", [ "sso.example.com" ], HOST ) ).toBeTrue();
                } );

                it( "rejects protocol-relative URLs, including backslash variants", function() {
                    expect( model.isSafeRedirectTarget( "//evil.com", [], HOST ) ).toBeFalse();
                    expect( model.isSafeRedirectTarget( "/\evil.com", [], HOST ) ).toBeFalse();
                    expect( model.isSafeRedirectTarget( "\\evil.com", [], HOST ) ).toBeFalse();
                } );

                it( "rejects scheme-bearing junk like javascript: and data:", function() {
                    expect( model.isSafeRedirectTarget( "javascript:alert(1)", [], HOST ) ).toBeFalse();
                    expect( model.isSafeRedirectTarget( "data:text/html,<script>", [], HOST ) ).toBeFalse();
                } );

                it( "rejects a path carrying a control character", function() {
                    // Browsers strip the tab before parsing, so this reaches them as
                    // "//evil.com" -- protocol-relative, and off-site.
                    expect( model.isSafeRedirectTarget( "/#chr( 9 )#/evil.com", [], HOST ) ).toBeFalse();
                    expect( model.isSafeRedirectTarget( "/#chr( 10 )#/evil.com", [], HOST ) ).toBeFalse();
                    expect( model.isSafeRedirectTarget( "/#chr( 13 )#/evil.com", [], HOST ) ).toBeFalse();
                } );

                it( "rejects empty and whitespace-only values", function() {
                    expect( model.isSafeRedirectTarget( "", [], HOST ) ).toBeFalse();
                    expect( model.isSafeRedirectTarget( "   ", [], HOST ) ).toBeFalse();
                } );

            } );

            describe( "resolveRedirectTarget()", function() {

                var HOST     = "myhost.com";
                var FALLBACK = "login.";

                // Keeps each spec readable: same host + fallback every time.
                var resolve = function( required string target, array allowedHosts = [] ) {
                    return model.resolveRedirectTarget(
                        target       = arguments.target,
                        allowedHosts = arguments.allowedHosts,
                        fallback     = FALLBACK,
                        currentHost  = HOST
                    );
                };

                it( "returns a relative path unchanged", function() {
                    expect( resolve( "/admin/pages/" ) ).toBe( "/admin/pages/" );
                    expect( resolve( "/admin/secret/?next=1" ) ).toBe( "/admin/secret/?next=1" );
                } );

                it( "anchors a ./ path at the site root", function() {
                    expect( resolve( "./admin/pages/" ) ).toBe( "/admin/pages/" );
                } );

                it( "reduces an absolute URL on our own host to just its path", function() {
                    expect( resolve( "https://myhost.com/admin/pages/" ) ).toBe( "/admin/pages/" );
                    expect( resolve( "https://myhost.com/admin/?page=2" ) ).toBe( "/admin/?page=2" );
                    expect( resolve( "https://myhost.com/admin/##section" ) ).toBe( "/admin/##section" );
                    // No path at all still has to come back as something relocatable.
                    expect( resolve( "https://myhost.com" ) ).toBe( "/" );
                } );

                it( "collapses a doubled slash hiding in our own host's path", function() {
                    // The host is genuinely ours, but the path "//evil.com" would turn
                    // straight back into a protocol-relative jump if returned as-is.
                    expect( resolve( "https://myhost.com//evil.com" ) ).toBe( "/evil.com" );
                } );

                it( "is not fooled by userinfo in front of the host", function() {
                    expect( resolve( "http://myhost.com@evil.com/x" ) ).toBe( FALLBACK );
                } );

                it( "keeps the full URL for an allowlisted foreign host", function() {
                    expect( resolve( "https://sso.example.com/auth", [ "sso.example.com" ] ) )
                        .toBe( "https://sso.example.com/auth" );
                } );

                it( "returns the fallback for anything off-site or malformed", function() {
                    expect( resolve( "http://evil.com/phish" ) ).toBe( FALLBACK );
                    expect( resolve( "//evil.com" ) ).toBe( FALLBACK );
                    expect( resolve( "/\evil.com" ) ).toBe( FALLBACK );
                    expect( resolve( "javascript:alert(1)" ) ).toBe( FALLBACK );
                    expect( resolve( "../admin/" ) ).toBe( FALLBACK );
                } );

                it( "returns the fallback for a path carrying a control character", function() {
                    expect( resolve( "/#chr( 9 )#/evil.com" ) ).toBe( FALLBACK );
                } );

                it( "returns the fallback when nothing was supplied", function() {
                    expect( resolve( "" ) ).toBe( FALLBACK );
                    expect( resolve( "   " ) ).toBe( FALLBACK );
                } );

                it( "returns an internal event name unchanged", function() {
                    expect( resolve( "dashboard.index" ) ).toBe( "dashboard.index" );
                    expect( resolve( "cblogin:reset.index" ) ).toBe( "cblogin:reset.index" );
                } );

                it( "hands back the value it actually checked, with backslashes normalized", function() {
                    expect( resolve( "/admin\pages\" ) ).toBe( "/admin/pages/" );
                } );

            } );

            describe( "normalizeRedirectTarget()", function() {

                it( "anchors a ./ path at the site root", function() {
                    expect( model.normalizeRedirectTarget( "./admin/pages/" ) ).toBe( "/admin/pages/" );
                    expect( model.normalizeRedirectTarget( "./" ) ).toBe( "/" );
                } );

                it( "is idempotent", function() {
                    var once = model.normalizeRedirectTarget( "./admin/pages/" );
                    expect( model.normalizeRedirectTarget( once ) ).toBe( "/admin/pages/" );
                } );

                it( "leaves every other shape alone", function() {
                    expect( model.normalizeRedirectTarget( "/admin/" ) ).toBe( "/admin/" );
                    expect( model.normalizeRedirectTarget( "dashboard.index" ) ).toBe( "dashboard.index" );
                    expect( model.normalizeRedirectTarget( "https://myhost.com/x" ) ).toBe( "https://myhost.com/x" );
                    expect( model.normalizeRedirectTarget( "../admin/" ) ).toBe( "../admin/" );
                } );

                it( "trims surrounding whitespace", function() {
                    expect( model.normalizeRedirectTarget( "  ./admin/  " ) ).toBe( "/admin/" );
                } );

            } );

        } );

    }

    /**
     * Points the model under test at a copy of the settings with `email.linkBaseUrl` set.
     *
     * @value The linkBaseUrl value to use.
     */
    private void function useLinkBaseUrl( required string value ) {
        var settings = duplicate( variables.model.$getProperty( "settings" ) );
        settings.email.linkBaseUrl = arguments.value;
        variables.model.$property( propertyName = "settings", mock = settings );
    }

}
