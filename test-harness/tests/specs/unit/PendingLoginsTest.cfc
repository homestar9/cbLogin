/**
 * PendingLoginsTest
 *
 * Unit coverage for `models.PendingLogins` on its own: what clearAll() ends,
 * the device code's four outcomes, the pending login's allowlist and expiry.
 * The LoginService specs cover the same state through its delegates; these
 * pin the new surface. The session is an in-memory stand-in and the clock is
 * stubbed.
 */
component extends="tests.resources.BaseUnitSpec" {

    function run() {

        describe( "PendingLogins", function() {

            beforeEach( function( currentSpec ) {
                variables.storage = new tests.resources.MemoryStorage();
                variables.model   = createMock( "cblogin.models.PendingLogins" );
                getWireBox().autowire( model );
                model.$( "getStorage", storage );
                model.$( "epochSeconds", 1000 );
            } );

            describe( "clearAll()", function() {

                it( "ends every kind of state except the open passkey challenges", function() {
                    // A tripwire: a new kind of pending state that clearAll() forgets fails here.
                    model.saveLogin( { userId: 2, via: "password", expiresAt: 2000, stage: "device" } );
                    model.holdEnrolmentStep( "enrol-id", "", { methodId: "totp" } );
                    model.holdDeviceCode( "hash" );
                    model.holdSso( { providerId: "mock", state: "s", flow: {}, callbackUrl: "/cb", target: "", expiresAt: 2000 } );
                    model.holdChallenge( "challenge-number-0001", 2000 );

                    model.clearAll();

                    expect( storage.keys() ).toBe( [ "login__passkeyChallenges" ], "challenges are anonymous and may belong to another tab" );
                } );

            } );

            describe( "the pending login", function() {

                it( "returns a live pending login", function() {
                    model.saveLogin( { userId: 2, expiresAt: 1001 } );

                    expect( model.getLogin().userId ).toBe( 2 );
                } );

                it( "clears an expired pending login with its set-up step and device code", function() {
                    model.saveLogin( { userId: 2, expiresAt: 1000 } );
                    model.holdEnrolmentStep( "enrol-id", "", { methodId: "totp" } );
                    model.holdDeviceCode( "hash" );

                    expect( model.getLogin() ).toBeEmpty();
                    expect( storage.keys() ).toBeEmpty();
                } );

                it( "updateLogin() changes only methodId and sendFailed", function() {
                    model.saveLogin( { userId: 2, expiresAt: 2000, stage: "code", methodId: "totp", sendFailed: false } );

                    model.updateLogin( { methodId: "email", sendFailed: true, userId: 99, stage: "enrol", expiresAt: 999999 } );

                    var pending = model.getLogin();
                    expect( pending.methodId ).toBe( "email" );
                    expect( pending.sendFailed ).toBeTrue();
                    expect( pending.userId ).toBe( 2 );
                    expect( pending.stage ).toBe( "code" );
                    expect( pending.expiresAt ).toBe( 2000 );
                } );

                it( "getEnrolmentStep() matches the enrolment id exactly", function() {
                    model.holdEnrolmentStep( "Enrol-Id", "+15555550100", { methodId: "sms" } );

                    expect( model.getEnrolmentStep( "Enrol-Id" ).destinationInput ).toBe( "+15555550100" );
                    expect( model.getEnrolmentStep( "enrol-id" ) ).toBeEmpty( "base64url ids are case-sensitive" );
                    expect( model.getEnrolmentStep( "" ) ).toBeEmpty();
                } );

            } );

            describe( "tryDeviceCode()", function() {

                beforeEach( function( currentSpec ) {
                    model.saveLogin( { userId: 2, expiresAt: 2000, stage: "device" } );
                    model.holdDeviceCode( "right" );
                } );

                it( "answers ok once for the right hash, then missing", function() {
                    expect( model.tryDeviceCode( 2, "right" ) ).toBe( "ok" );
                    expect( model.tryDeviceCode( 2, "right" ) ).toBe( "missing", "a code works once" );
                    expect( model.getLogin() ).toBeEmpty( "a missing code ends the pending login" );
                } );

                it( "answers wrong while tries remain, then exhausted on the fifth", function() {
                    for ( var i = 1; i <= 4; i++ ) {
                        expect( model.tryDeviceCode( 2, "wrong" ) ).toBe( "wrong" );
                    }
                    expect( model.tryDeviceCode( 2, "wrong" ) ).toBe( "exhausted" );
                    expect( model.getLogin() ).toBeEmpty();
                    expect( model.tryDeviceCode( 2, "right" ) ).toBe( "missing" );
                } );

                it( "accepts a string user id", function() {
                    expect( model.tryDeviceCode( "user-abc", "right" ) ).toBe( "ok" );
                } );

            } );

        } );

    }

}
