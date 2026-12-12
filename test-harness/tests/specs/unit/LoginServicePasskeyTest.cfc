/**
 * LoginServicePasskeyTest
 *
 * Unit coverage for the passkey part of `models.LoginService`: the open
 * challenge list (cap, expiry, single use, exact match), the provider's
 * failure directions, and the checks on its answer.
 *
 * Session storage is a stub backed by a struct, so specs can read and age
 * what the service stored.
 */
component extends="tests.resources.BaseUnitSpec" {

    /**
     * issueChallenge
     * Issues options through the service under test and returns their challenge.
     */
    private string function issueChallenge() {
        return variables.model.issuePasskeyOptions().challenge;
    }

    function run() {

        describe( "LoginService passkeys", function() {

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

                variables.provider    = createStub();
                variables.mockUserSvc = createStub();

                variables.pendingLogins = usePendingLogins( model, mockStorage );
                model.$( "getPasskeyProvider", provider );
                model.$( "getUserService", mockUserSvc );
                model.$( "hasPasskeyProvider", true );

                variables.counter = 0;
                provider.$( "getAuthenticationOptions" ).$callback( function() {
                    variables.counter++;
                    return { "challenge" : "challenge-number-#numberFormat( variables.counter, '0000' )#", "allowCredentials" : [] };
                } );

                variables.user = createStub();
                user.$( "isLoaded", true );
                user.$( "getId", "1" );
                mockUserSvc.$( "retrieveUserById", user );
            } );

            describe( "issuePasskeyOptions()", function() {

                it( "returns the provider's options and remembers the challenge", function() {
                    var options = model.issuePasskeyOptions();

                    expect( options.challenge ).toBe( "challenge-number-0001" );
                    expect( store.login__passkeyChallenges ).toHaveLength( 1 );
                    expect( store.login__passkeyChallenges[ 1 ].challenge ).toBe( "challenge-number-0001" );
                } );

                it( "keeps at most 5 open challenges, dropping the oldest", function() {
                    for ( var i = 1; i <= 7; i++ ) {
                        issueChallenge();
                    }

                    var open = store.login__passkeyChallenges.map( function( item ) { return item.challenge; } );
                    expect( open ).toHaveLength( 5 );
                    expect( open[ 1 ] ).toBe( "challenge-number-0003" );
                    expect( open[ 5 ] ).toBe( "challenge-number-0007" );
                } );

                it( "returns {} and stores nothing when passkeys are off", function() {
                    model.$( "hasPasskeyProvider", false );

                    expect( model.issuePasskeyOptions() ).toBeEmpty();
                    expect( store ).notToHaveKey( "login__passkeyChallenges" );
                } );

                it( "FAILS SOFT: a provider that throws gives {} so the password form keeps working", function() {
                    provider.$( "getAuthenticationOptions" ).$throws( type = "Boom", message = "down" );

                    expect( model.issuePasskeyOptions() ).toBeEmpty();
                } );

                it( "returns {} for options without a base64url challenge", function() {
                    provider.$( "getAuthenticationOptions", { "challenge" : "not base64url!" } );

                    expect( model.issuePasskeyOptions() ).toBeEmpty();
                } );

            } );

            describe( "verifyPasskey()", function() {

                beforeEach( function( currentSpec ) {
                    provider.$( "verifyAuthentication", { "verified" : true, "userId" : "1", "userVerified" : true, "reason" : "" } );
                } );

                it( "returns the user for a verified, user-verified passkey", function() {
                    var challenge = issueChallenge();

                    expect( model.verifyPasskey( { "id" : "x" }, challenge ).getId() ).toBe( "1" );
                    expect( provider.$callLog().verifyAuthentication[ 1 ][ 2 ] ).toBe( challenge );
                } );

                it( "refuses a malformed challenge without touching the open list", function() {
                    issueChallenge();
                    var setsBefore = mockStorage.$count( "set" );

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, "not a challenge!" );
                    } ).toThrow( type = "passkeyRejected" );
                    expect( mockStorage.$count( "set" ) ).toBe( setsBefore, "the open list is not rewritten" );
                    expect( store.login__passkeyChallenges ).toHaveLength( 1 );
                    expect( provider.$count( "verifyAuthentication" ) ).toBe( 0, "the provider is never asked" );
                } );

                it( "accepts each challenge only ONCE", function() {
                    var challenge = issueChallenge();
                    model.verifyPasskey( { "id" : "x" }, challenge );

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, challenge );
                    } ).toThrow( type = "passkeyRejected" );
                } );

                it( "removes the challenge BEFORE asking the provider, even when the provider fails", function() {
                    var challenge = issueChallenge();
                    provider.$( "verifyAuthentication" ).$throws( type = "Boom", message = "down" );

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, challenge );
                    } ).toThrow( type = "passkeyUnavailable" );
                    expect( store.login__passkeyChallenges ).toBeEmpty();
                } );

                it( "keeps the other open challenges usable (a second tab)", function() {
                    var first  = issueChallenge();
                    var second = issueChallenge();

                    model.verifyPasskey( { "id" : "x" }, second );
                    expect( model.verifyPasskey( { "id" : "x" }, first ).getId() ).toBe( "1" );
                } );

                it( "rejects a challenge it never issued, without asking the provider", function() {
                    issueChallenge();

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, "challenge-it-never-issued" );
                    } ).toThrow( type = "passkeyRejected" );
                    expect( provider.$count( "verifyAuthentication" ) ).toBe( 0 );
                } );

                it( "matches the challenge case-sensitively", function() {
                    var challenge = issueChallenge();

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, uCase( challenge ) );
                    } ).toThrow( type = "passkeyRejected" );
                } );

                it( "rejects an expired challenge", function() {
                    var challenge = issueChallenge();
                    // Age it past its expiry.
                    store.login__passkeyChallenges[ 1 ].expiresAt = 1;

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, challenge );
                    } ).toThrow( type = "passkeyRejected" );
                } );

                it( "rejects with the provider's reason when it did not verify", function() {
                    var challenge = issueChallenge();
                    provider.$( "verifyAuthentication", { "verified" : false, "userId" : "", "userVerified" : false, "reason" : "bad signature" } );

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, challenge );
                    } ).toThrow( type = "passkeyRejected", regex = "bad signature" );
                } );

                it( "REFUSES a passkey without user verification (it skips 2FA, so it must be two factors)", function() {
                    var challenge = issueChallenge();
                    provider.$( "verifyAuthentication", { "verified" : true, "userId" : "1", "userVerified" : false, "reason" : "" } );

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, challenge );
                    } ).toThrow( type = "passkeyRejected" );
                } );

                it( "rejects a credential whose user no longer exists", function() {
                    var challenge = issueChallenge();
                    user.$( "isLoaded", false );

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, challenge );
                    } ).toThrow( type = "passkeyRejected" );
                } );

                it( "FAILS CLOSED on a malformed provider answer (unavailable, not counted)", function() {
                    var challenge = issueChallenge();
                    provider.$( "verifyAuthentication", { "verified" : "maybe" } );

                    expect( function() {
                        model.verifyPasskey( { "id" : "x" }, challenge );
                    } ).toThrow( type = "passkeyUnavailable" );
                } );

            } );

        } );

    }

}
