/**
 * ILoginUserComplianceTest
 *
 * Verifies that an implementation of `cblogin.interfaces.ILoginUser` satisfies
 * the contract the login module relies on.
 *
 * Host applications can copy this file into their own test suite and
 * override `getSubject()` to point at their User class. Override
 * `getDeniedSubject()` to return a user whose `canAuthenticate()` returns
 * false.
 */
component extends="tests.resources.BaseUnitSpec" {

    /**
     * getSubject
     * Returns a fully-loaded user that should be able to authenticate. Override
     * in host test suites to point at the host's User implementation.
     */
    private any function getSubject() {
        var user = getInstance( "User" );
        user.setId( 1 );
        user.setEmailAddress( "compliance@example.com" );
        user.setFirstName( "Comp" );
        user.setEmailVerified( true );
        user.setAuthenticationAllowed( true );
        return user;
    }

    /**
     * getDeniedSubject
     * Returns a user whose `canAuthenticate()` should return false. Override
     * in host test suites to mirror your "denied" state (suspended, locked,
     * unverified, etc.).
     */
    private any function getDeniedSubject() {
        var user = getSubject();
        user.setAuthenticationAllowed( false );
        return user;
    }

    function run() {

        describe( "ILoginUser compliance", function() {

            it( "implements cblogin.interfaces.ILoginUser", function() {
                // isInstanceOf() is the cross-engine-safe way to assert interface
                // implementation. Walking getMetadata().implements breaks on Adobe CF, where
                // that key is an AttributeCollection (not a plain array, so arrayMap throws).
                expect( isInstanceOf( getSubject(), "cblogin.interfaces.ILoginUser" ) )
                    .toBeTrue( "Subject must implement cblogin.interfaces.ILoginUser" );
            } );

            it( "returns a non-empty username", function() {
                expect( getSubject().getUsername() ).notToBeEmpty();
            } );

            it( "returns a string display name", function() {
                expect( getSubject().getDisplayName() ).toBeTypeOf( "string" );
            } );

            it( "returns a boolean from canAuthenticate", function() {
                expect( getSubject().canAuthenticate() ).toBeBoolean();
            } );

            it( "allows authentication for the standard subject", function() {
                expect( getSubject().canAuthenticate() ).toBeTrue();
            } );

            it( "denies authentication for the denied subject", function() {
                expect( getDeniedSubject().canAuthenticate() ).toBeFalse();
            } );

            it( "returns a boolean from isEmailVerified", function() {
                expect( getSubject().isEmailVerified() ).toBeBoolean();
            } );

            it( "issues a non-empty password reset key", function() {
                var key = getSubject().createPasswordResetKey( dateAdd( "h", 1, now() ) );
                expect( key ).notToBeEmpty();
            } );

            it( "validates a freshly-issued password reset key", function() {
                var subject = getSubject();
                var key = subject.createPasswordResetKey( dateAdd( "h", 1, now() ) );
                expect( subject.isValidPasswordResetKey( key ) ).toBeTrue();
            } );

            it( "rejects a bogus password reset key", function() {
                var subject = getSubject();
                subject.createPasswordResetKey( dateAdd( "h", 1, now() ) );
                expect( subject.isValidPasswordResetKey( "not-a-real-key" ) ).toBeFalse();
            } );

            it( "rejects an expired password reset key", function() {
                var subject = getSubject();
                var key = subject.createPasswordResetKey( dateAdd( "h", -1, now() ) );
                expect( subject.isValidPasswordResetKey( key ) ).toBeFalse();
            } );

            it( "updates the password without throwing", function() {
                expect( function() {
                    getSubject().updatePassword( "new-secret-1234" );
                } ).notToThrow();
            } );

            it( "clears the reset key after updatePassword (single-use)", function() {
                // Contract: a reset key is one-time use. Once the password is
                // updated, the key that authorized it must no longer validate,
                // otherwise the reset link could be replayed.
                var subject = getSubject();
                var key = subject.createPasswordResetKey( dateAdd( "h", 1, now() ) );
                expect( subject.isValidPasswordResetKey( key ) ).toBeTrue( "key should be valid before use" );

                subject.updatePassword( "new-secret-1234" );

                expect( subject.isValidPasswordResetKey( key ) ).toBeFalse(
                    "the reset key must be cleared/invalidated after updatePassword so it cannot be replayed"
                );
            } );

        } );

    }

}
