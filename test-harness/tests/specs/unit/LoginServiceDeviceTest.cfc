/**
 * LoginServiceDeviceTest
 *
 * Unit coverage for device verification in `models.LoginService`: when a
 * sign-in is challenged, the code's life (expiry, single use, tries), the
 * resend, the send cap, the fail-open paths and revocation. The session is an
 * in-memory stand-in, the store a fresh MockDeviceStore, and the mailer a stub
 * that keeps every code it was asked to send.
 */
component extends="tests.resources.BaseUnitSpec" {

    /**
     * makeUser
     * Returns a stub user.
     *
     * @id             The user id.
     * @username       The username (the code goes there).
     * @canAuthenticate What canAuthenticate() answers.
     */
    private any function makeUser( any id = 2, string username = "user@domain.com", boolean canAuthenticate = true ) {
        var user = createStub();
        user.$( "getId", arguments.id );
        user.$( "getUsername", arguments.username );
        user.$( "getDisplayName", "" );
        user.$( "canAuthenticate", arguments.canAuthenticate );
        user.$( "isLoaded", true );
        return user;
    }

    /**
     * sentCodes
     * Returns every code the model rendered into an email, oldest first.
     */
    private array function sentCodes() {
        var log = variables.model.$callLog();
        if ( !log.keyExists( "renderEmailBody" ) ) {
            return [];
        }
        return log.renderEmailBody.map( function( call ) {
            return call[ 2 ].code;
        } );
    }

    /**
     * auditMessages
     * Returns every message written to the audit stub.
     */
    private array function auditMessages() {
        var log = variables.mockAudit.$callLog();
        if ( !log.keyExists( "recordAttempt" ) ) {
            return [];
        }
        return log.recordAttempt.map( function( call ) {
            return call.keyExists( "message" ) ? call.message : call[ 5 ];
        } );
    }

    function run() {

        describe( "LoginService device verification", function() {

            beforeEach( function( currentSpec ) {

                // A copy, so no spec changes the settings every other spec shares.
                variables.testSettings = duplicate( getInstance( "coldbox:moduleSettings:cblogin" ) );
                testSettings.deviceVerification.enabled = true;
                testSettings.deviceVerification.store   = "MockDeviceStore@cblogin";

                variables.store = createObject( "component", "cblogin.models.testing.MockDeviceStore" ).init();

                variables.device = createMock( "cblogin.models.DeviceVerification" );
                device.init();
                getWireBox().autowire( device );
                device.$property( propertyName = "settings", mock = testSettings );
                device.$( "getStore", store );
                device.$( "readCookieToken", "" );
                device.$( "writeCookieToken" );

                variables.storage = new tests.resources.MemoryStorage();
                variables.mockAudit = createStub();
                mockAudit.$( "recordAttempt" );

                variables.mailResult = createStub();
                mailResult.$( "hasErrors", false );
                mailResult.$( "getResultMessages", [] );
                variables.mockMail = createStub();
                mockMail.$( "newMail", createStub() );
                mockMail.$( "send", mailResult );

                var requestContext = createStub();
                requestContext.$( "getCurrentEvent", "cblogin:main.index" );

                variables.model = createMock( "cblogin.models.LoginService" );
                getWireBox().autowire( model );
                model.$property( propertyName = "settings", mock = testSettings );
                model.$property( propertyName = "deviceVerification", mock = device );
                model.$( "getMailService", mockMail );
                variables.pendingLogins = usePendingLogins( model, storage );
                model.$( "getAuditService", mockAudit );
                model.$( "getIpAddress", "10.0.0.7" );
                model.$( "getRequestContext", requestContext );
                model.$( "renderEmailBody", "body" );
                pendingLogins.$( "epochSeconds", 1000 );
                // sessionRotate() would rotate the test runner's own session.
                model.$( "rotateSessionId" );
                variables.mockInterceptors = createStub();
                mockInterceptors.$( "announce" );
                model.$property( "interceptorService", "variables", mockInterceptors );

                variables.user = makeUser();
                model.$( "getPendingTwoFactorUser", user );

            } );

            describe( "startDeviceVerificationIfRequired()", function() {

                it( "does nothing while the feature is off: no cookie read, no store call, no email", function() {
                    testSettings.deviceVerification.enabled = false;
                    store.setFailing( true );

                    expect( model.startDeviceVerificationIfRequired( user, { via: "password" } ) ).toBeFalse();

                    expect( device.$count( "readCookieToken" ) ).toBe( 0 );
                    expect( sentCodes() ).toBeEmpty();
                    expect( model.getPendingTwoFactor() ).toBeEmpty();
                } );

                it( "challenges an unknown device: emails a code and holds a pending sign-in in the device stage", function() {
                    expect( model.startDeviceVerificationIfRequired( user, { via: "password" } ) ).toBeTrue();

                    expect( sentCodes() ).toHaveLength( 1 );
                    expect( sentCodes()[ 1 ] ).toMatch( "^[0-9]{6}$" );
                    expect( mockMail.$callLog().newMail[ 1 ].to ).toBe( "user@domain.com" );

                    var pending = model.getPendingTwoFactor();
                    expect( pending.stage ).toBe( "device" );
                    expect( pending.userId ).toBe( 2 );
                    expect( pending.expiresAt ).toBe( 1000 + testSettings.deviceVerification.codeMinutes * 60 );
                    // The public pending login never holds the code or its hash.
                    expect( serializeJSON( pending ) ).notToInclude( sentCodes()[ 1 ] );
                    expect( pending ).notToHaveKey( "codeHash" );
                } );

                it( "never challenges a user the host denies, and sends them nothing", function() {
                    var denied = makeUser( canAuthenticate = false );

                    expect( model.startDeviceVerificationIfRequired( denied, { via: "password" } ) ).toBeFalse();
                    expect( sentCodes() ).toBeEmpty();
                } );

                it( "lets a known device through without a code", function() {
                    device.$( "readCookieToken", repeatString( "a", 64 ) );
                    store.remember( 2, lCase( hash( repeatString( "a", 64 ), "SHA-256", "UTF-8" ) ), { id: "d1" } );

                    expect( model.startDeviceVerificationIfRequired( user, { via: "password" } ) ).toBeFalse();
                    expect( sentCodes() ).toBeEmpty();
                } );

                it( "does not count another user's known-device cookie", function() {
                    device.$( "readCookieToken", repeatString( "a", 64 ) );
                    store.remember( 1, lCase( hash( repeatString( "a", 64 ), "SHA-256", "UTF-8" ) ), { id: "d1" } );

                    expect( model.startDeviceVerificationIfRequired( user, { via: "password" } ) ).toBeTrue();
                } );

                it( "asks for a code when the store fails while checking the cookie", function() {
                    device.$( "readCookieToken", repeatString( "a", 64 ) );
                    var failingStore = createStub();
                    failingStore.$( "isKnown" ).$throws( type = "Database", message = "down" );
                    failingStore.$( "recordCodeSent", 1 );
                    device.$( "getStore", failingStore );

                    expect( model.startDeviceVerificationIfRequired( user, { via: "password" } ) ).toBeTrue();
                } );

                it( "fails open with an audit row when the code email cannot be sent", function() {
                    mailResult.$( "hasErrors", true );

                    expect( model.startDeviceVerificationIfRequired( user, { via: "password" } ) ).toBeFalse();
                    expect( model.getPendingTwoFactor() ).toBeEmpty( "a failed send leaves no pending sign-in" );
                    expect( auditMessages()[ 1 ] ).toInclude( "Device check skipped" );
                } );

                it( "fails open when the mailer throws", function() {
                    mockMail.$( "send" ).$throws( type = "MailError", message = "smtp down" );

                    expect( model.startDeviceVerificationIfRequired( user, { via: "password" } ) ).toBeFalse();
                } );

                it( "fails open, without sending, when the username is not an email address", function() {
                    var named = makeUser( username = "jdoe" );

                    expect( model.startDeviceVerificationIfRequired( named, { via: "password" } ) ).toBeFalse();
                    expect( sentCodes() ).toBeEmpty();
                } );

                it( "refuses (fails closed) once the user was sent too many codes, even from a new session", function() {
                    testSettings.deviceVerification.maxCodesPerHour = 2;

                    expect( model.startDeviceVerificationIfRequired( user, { via: "password" } ) ).toBeTrue();
                    // A new session, as an attacker who posts the password again would get.
                    pendingLogins.$( "getStorage", new tests.resources.MemoryStorage() );
                    expect( model.startDeviceVerificationIfRequired( user, { via: "password" } ) ).toBeTrue();
                    pendingLogins.$( "getStorage", new tests.resources.MemoryStorage() );

                    expect( function() {
                        model.startDeviceVerificationIfRequired( user, { via: "password" } );
                    } ).toThrow( "deviceCodeLimited" );
                    expect( sentCodes() ).toHaveLength( 2 );
                } );

                it( "keeps the return target and remember-me choice for the end of the code step", function() {
                    testSettings.rememberMe.enabled = true;

                    model.startDeviceVerificationIfRequired( user, { via: "password", target: "/admin/", rememberMe: true } );

                    var pending = model.getPendingTwoFactor();
                    expect( pending.target ).toBe( "/admin/" );
                    expect( pending.rememberMe ).toBeTrue();
                } );

            } );

            describe( "verifyDeviceCode()", function() {

                beforeEach( function( currentSpec ) {
                    model.startDeviceVerificationIfRequired( user, { via: "password" } );
                    variables.code = sentCodes()[ 1 ];
                    variables.wrong = code == "000000" ? "111111" : "000000";
                } );

                it( "accepts the right code once", function() {
                    expect( model.verifyDeviceCode( code ).result ).toBe( "ok" );
                    expect( model.verifyDeviceCode( code ).result ).toBe( "missing", "a code works once" );
                } );

                it( "accepts the code with the spaces people type", function() {
                    expect( model.verifyDeviceCode( " #code# " ).result ).toBe( "ok" );
                } );

                it( "refuses a wrong code and ends the sign-in on the fifth wrong try", function() {
                    for ( var i = 1; i <= 4; i++ ) {
                        expect( model.verifyDeviceCode( wrong ).result ).toBe( "wrong" );
                    }
                    expect( model.verifyDeviceCode( wrong ).result ).toBe( "exhausted" );
                    expect( model.getPendingTwoFactor() ).toBeEmpty();
                    expect( model.verifyDeviceCode( code ).result ).toBe( "missing", "the right code is useless once the tries ran out" );
                } );

                it( "refuses the code after it expires", function() {
                    pendingLogins.$( "epochSeconds", 1000 + testSettings.deviceVerification.codeMinutes * 60 + 1 );

                    expect( model.verifyDeviceCode( code ).result ).toBe( "missing" );
                } );

                it( "is not fooled by a two-factor pending login", function() {
                    storage.set( "login__pendingTwoFactor", { userId: 2, via: "password", expiresAt: 2000, stage: "code", methodId: "totp" } );

                    expect( model.verifyDeviceCode( code ).result ).toBe( "missing" );
                } );

            } );

            describe( "resendDeviceCode()", function() {

                beforeEach( function( currentSpec ) {
                    model.startDeviceVerificationIfRequired( user, { via: "password" } );
                } );

                it( "sends a new code that replaces the old one, with fresh tries and expiry", function() {
                    var first = sentCodes()[ 1 ];
                    var wrong = first == "000000" ? "111111" : "000000";
                    model.verifyDeviceCode( wrong );
                    pendingLogins.$( "epochSeconds", 1300 );

                    expect( model.resendDeviceCode() ).toBe( "sent" );

                    var second = sentCodes()[ 2 ];
                    expect( model.getPendingTwoFactor().expiresAt ).toBe( 1300 + testSettings.deviceVerification.codeMinutes * 60 );
                    if ( compare( first, second ) != 0 ) {
                        expect( model.verifyDeviceCode( first ).result ).toBe( "wrong", "the old code stops working" );
                    }
                    expect( model.verifyDeviceCode( second ).result ).toBe( "ok" );
                } );

                it( "answers limited, and keeps the sign-in, past the send cap", function() {
                    testSettings.deviceVerification.maxCodesPerHour = 1;

                    expect( model.resendDeviceCode() ).toBe( "limited" );
                    expect( model.getPendingTwoFactor() ).notToBeEmpty();
                } );

                it( "answers failed, and never lets the user in, when the email cannot be sent", function() {
                    mailResult.$( "hasErrors", true );

                    expect( model.resendDeviceCode() ).toBe( "failed" );
                    expect( model.getPendingTwoFactor().stage ).toBe( "device" );
                } );

                it( "answers missing without a device sign-in", function() {
                    model.clearPendingTwoFactor();

                    expect( model.resendDeviceCode() ).toBe( "missing" );
                } );

            } );

            describe( "revokeKnownDevices()", function() {

                it( "removes this user's devices and no one else's", function() {
                    store.remember( 2, "hash-a", { id: "a" } );
                    store.remember( 1, "hash-b", { id: "b" } );

                    expect( model.revokeKnownDevices( user ) ).toBeTrue();

                    expect( store.list( 2 ) ).toBeEmpty();
                    expect( store.list( 1 ) ).toHaveLength( 1 );
                } );

                it( "does nothing without a store setting", function() {
                    testSettings.deviceVerification.store = "";

                    expect( model.revokeKnownDevices( user ) ).toBeFalse();
                } );

                it( "returns false instead of throwing when the store fails", function() {
                    store.setFailing( true );

                    expect( model.revokeKnownDevices( user ) ).toBeFalse();
                } );

            } );

            it( "never writes the code into an audit row", function() {
                model.startDeviceVerificationIfRequired( user, { via: "password" } );
                var code = sentCodes()[ 1 ];
                mailResult.$( "hasErrors", true );
                model.resendDeviceCode();
                model.startDeviceVerificationIfRequired( user, { via: "password" } );

                for ( var message in auditMessages() ) {
                    expect( message ).notToInclude( code );
                }
            } );

            describe( "authenticate()", function() {

                beforeEach( function( currentSpec ) {
                    variables.mockAuth    = createStub();
                    variables.mockUserSvc = createStub();
                    mockUserSvc.$( "isValidCredentials", true );
                    mockUserSvc.$( "retrieveUserByUsername", user );
                    mockAuth.$( "authenticate" );
                    mockAuth.$( "login" );
                    mockAuth.$( "getUser", user );
                    model.$( "getAuth", mockAuth );
                    model.$( "getUserService", mockUserSvc );
                    model.$( "hasTwoFactorProvider", false );
                } );

                it( "throws deviceVerificationRequired WITHOUT logging in for an unknown device", function() {
                    expect( function() {
                        model.authenticate( "user@domain.com", "userPassword" );
                    } ).toThrow( "deviceVerificationRequired" );

                    expect( mockAuth.$count( "login" ) ).toBe( 0, "nobody is logged in before the code" );
                    expect( mockUserSvc.$count( "isValidCredentials" ) ).toBe( 1, "the password is checked once" );
                    expect( model.$once( "rotateSessionId" ) ).toBeTrue( "a pending login gets a new session id" );
                } );

                it( "logs a user without a second step in while the feature is off", function() {
                    testSettings.deviceVerification.enabled = false;

                    model.authenticate( "user@domain.com", "userPassword" );

                    expect( mockAuth.$once( "login" ) ).toBeTrue();
                    expect( mockAuth.$count( "authenticate" ) ).toBe( 0 );
                    expect( mockUserSvc.$count( "isValidCredentials" ) ).toBe( 1 );
                } );

                it( "asks a two-factor user for their two-factor code, never a device code", function() {
                    model.$( "startTwoFactorIfRequired", true );

                    expect( function() {
                        model.authenticate( "twofactor@domain.com", "twoFactorPassword" );
                    } ).toThrow( "twoFactorRequired" );
                    expect( sentCodes() ).toBeEmpty();
                } );

            } );

        } );

    }

}
