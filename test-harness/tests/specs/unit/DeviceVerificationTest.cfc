/**
 * DeviceVerificationTest
 *
 * Unit coverage for `models.DeviceVerification`: the known-device cookie,
 * sign-in codes, the send cap, the store lookup and the boot check.
 */
component extends="tests.resources.BaseUnitSpec" {

    function run() {

        describe( "DeviceVerification", function() {

            beforeEach( function( currentSpec ) {
                variables.testSettings = duplicate( getInstance( "coldbox:moduleSettings:cblogin" ) );
                testSettings.deviceVerification.enabled = true;
                testSettings.deviceVerification.store   = "MockDeviceStore@cblogin";

                variables.store = createObject( "component", "cblogin.models.testing.MockDeviceStore" ).init();

                variables.model = createMock( "cblogin.models.DeviceVerification" );
                model.init();
                getWireBox().autowire( model );
                model.$property( propertyName = "settings", mock = testSettings );

                variables.user = createStub();
                user.$( "getId", 2 );
            } );

            afterEach( function( currentSpec ) {
                structDelete( cookie, "cblogin_device" );
                structDelete( cookie, "custom_device" );
            } );

            describe( "codes", function() {

                it( "newCode() makes a 6-digit code and the hash it is checked by", function() {
                    for ( var i = 1; i <= 20; i++ ) {
                        var made = model.newCode();
                        expect( made.code ).toMatch( "^[0-9]{6}$" );
                        expect( made.hash ).toBe( model.hashSignInCode( made.code ) );
                        expect( made.hash ).notToInclude( made.code );
                    }
                } );

                it( "maskEmail() hides all but the first letter of the mailbox", function() {
                    var bullets = chr( 8226 ) & chr( 8226 ) & chr( 8226 );
                    expect( model.maskEmail( "dave@example.com" ) ).toBe( "d#bullets#@example.com" );
                    expect( model.maskEmail( "jdoe" ) ).toBe( bullets );
                    expect( model.maskEmail( "@example.com" ) ).toBe( bullets );
                } );

            } );

            describe( "the known-device cookie", function() {

                it( "readCookieToken() returns only a token this module could have made", function() {
                    expect( model.readCookieToken() ).toBe( "" );

                    cookie[ "cblogin_device" ] = "";
                    expect( model.readCookieToken() ).toBe( "", "Adobe leaves an empty value for an expired cookie" );

                    cookie[ "cblogin_device" ] = "not a token";
                    expect( model.readCookieToken() ).toBe( "" );

                    var token = repeatString( "0a1b2c3d", 8 );
                    cookie[ "cblogin_device" ] = token;
                    expect( model.readCookieToken() ).toBe( token );
                } );

                it( "getCookieName() falls back to the default for an unsafe name", function() {
                    testSettings.deviceVerification.cookieName = "custom_device";
                    expect( model.getCookieName() ).toBe( "custom_device" );

                    testSettings.deviceVerification.cookieName = "bad name;";
                    expect( model.getCookieName() ).toBe( "cblogin_device" );
                } );

                it( "isKnownDevice() matches the cookie against this user only", function() {
                    model.$( "getStore", store );
                    var token = repeatString( "a", 64 );
                    model.$( "readCookieToken", token );

                    expect( model.isKnownDevice( user ) ).toBeFalse();

                    store.remember( 1, lCase( hash( token, "SHA-256", "UTF-8" ) ), { id: "other" } );
                    expect( model.isKnownDevice( user ) ).toBeFalse( "another user's device does not count" );

                    store.remember( 2, lCase( hash( token, "SHA-256", "UTF-8" ) ), { id: "mine" } );
                    expect( model.isKnownDevice( user ) ).toBeTrue();
                } );

                it( "isKnownDevice() does not ask the store when there is no cookie", function() {
                    model.$( "getStore", store );
                    model.$( "readCookieToken", "" );
                    store.setFailing( true );

                    expect( model.isKnownDevice( user ) ).toBeFalse();
                } );

                it( "rememberDevice() mints a new token and never adopts the one in the browser", function() {
                    model.$( "getStore", store );
                    var planted = repeatString( "f", 64 );
                    model.$( "readCookieToken", planted );
                    model.$( "writeCookieToken" );

                    var deviceId = model.rememberDevice( user );

                    expect( deviceId ).notToBeEmpty();
                    var written = model.$callLog().writeCookieToken[ 1 ][ 1 ];
                    expect( written ).toMatch( "^[a-f0-9]{64}$" );
                    expect( written ).notToBe( planted );

                    // The store holds the new token's hash, under the device id it was given.
                    var devices = store.list( 2 );
                    expect( devices ).toHaveLength( 1 );
                    expect( devices[ 1 ].id ).toBe( deviceId );
                    expect( store.isKnown( 2, lCase( hash( written, "SHA-256", "UTF-8" ) ) ) ).toBeTrue();
                    expect( store.isKnown( 2, lCase( hash( planted, "SHA-256", "UTF-8" ) ) ) ).toBeFalse();
                } );

                it( "rememberDevice() sets no cookie and returns '' when the store fails", function() {
                    model.$( "getStore", store );
                    model.$( "writeCookieToken" );
                    store.setFailing( true );

                    expect( model.rememberDevice( user ) ).toBe( "" );
                    expect( model.$count( "writeCookieToken" ) ).toBe( 0 );
                } );

            } );

            describe( "the send cap", function() {

                it( "allowSend() allows maxCodesPerHour sends per user, then refuses", function() {
                    model.$( "getStore", store );
                    testSettings.deviceVerification.maxCodesPerHour = 2;

                    expect( model.allowSend( user ) ).toBeTrue();
                    expect( model.allowSend( user ) ).toBeTrue();
                    expect( model.allowSend( user ) ).toBeFalse();

                    store.ageCodeSends( 3601 );
                    expect( model.allowSend( user ) ).toBeTrue( "sends older than an hour no longer count" );
                } );

                it( "allowSend() allows the send when the store fails, so nobody is locked out", function() {
                    model.$( "getStore", store );
                    store.setFailing( true );

                    expect( model.allowSend( user ) ).toBeTrue();
                } );

            } );

            describe( "the store", function() {

                it( "getStore() throws login.MissingDeviceStore when the setting is empty", function() {
                    testSettings.deviceVerification.store = "";

                    expect( function() {
                        model.getStore();
                    } ).toThrow( "login.MissingDeviceStore" );
                } );

                it( "getStore() throws login.MissingDeviceStore when WireBox cannot build it", function() {
                    testSettings.deviceVerification.store = "NoSuchDeviceStore@nowhere";

                    expect( function() {
                        model.getStore();
                    } ).toThrow( "login.MissingDeviceStore" );
                } );

                it( "getStore() returns the configured store", function() {
                    expect( isInstanceOf( model.getStore(), "cblogin.interfaces.IDeviceStore" ) ).toBeTrue();
                } );

            } );

            describe( "auditConfiguration()", function() {

                it( "finds nothing to report while the feature is off", function() {
                    testSettings.deviceVerification.enabled = false;
                    testSettings.deviceVerification.store   = "";

                    expect( model.auditConfiguration() ).toBeEmpty();
                } );

                it( "finds nothing to report for a working configuration", function() {
                    expect( model.auditConfiguration() ).toBeEmpty();
                } );

                it( "reports a missing store, a missing mail service and non-email usernames", function() {
                    testSettings.deviceVerification.store = "";
                    testSettings.mailService              = "NoSuchMailer@nowhere";
                    testSettings.username.type            = "string";

                    expect( model.auditConfiguration() ).toHaveLength( 3 );
                } );

            } );

        } );

    }

}
