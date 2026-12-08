/**
 * IUserServiceComplianceTest
 *
 * Verifies that an implementation of `cbsecurity.interfaces.IUserService`
 * (the interface cbAuth/cbSecurity already require) plays well with the
 * login module's expectations: it returns ILoginUser-compatible instances
 * and provides null-object responses for misses.
 *
 * Host applications can copy this file and override `getSubject()`,
 * `validUsername()`, and `validUserId()`.
 */
component extends="tests.resources.BaseUnitSpec" {

    /**
     * getSubject
     * Returns the user service under test. Override in host suites.
     */
    private any function getSubject() {
        return getInstance( "UserService" );
    }

    /**
     * validUsername
     * Returns a username that exists in the underlying store.
     */
    private string function validUsername() {
        return "admin@domain.com";
    }

    /**
     * validUserId
     * Returns an id that exists in the underlying store.
     */
    private any function validUserId() {
        return 1;
    }

    function run() {

        describe( "cbsecurity.interfaces.IUserService compliance", function() {

            it( "implements cbsecurity.interfaces.IUserService", function() {
                // isInstanceOf() is cross-engine safe; walking getMetadata().implements throws
                // on Adobe CF, where that key is an AttributeCollection rather than an array.
                expect( isInstanceOf( getSubject(), "cbsecurity.interfaces.IUserService" ) )
                    .toBeTrue( "Subject must implement cbsecurity.interfaces.IUserService" );
            } );

            it( "validates correct credentials", function() {
                expect( getSubject().isValidCredentials( validUsername(), "adminPassword" ) ).toBeTrue();
            } );

            it( "rejects bad credentials", function() {
                expect( getSubject().isValidCredentials( validUsername(), "wrong" ) ).toBeFalse();
            } );

            it( "retrieves an ILoginUser by username", function() {
                var user = getSubject().retrieveUserByUsername( validUsername() );
                expect( user.isLoaded() ).toBeTrue();
                expect( isInstanceOf( user, "cblogin.interfaces.ILoginUser" ) )
                    .toBeTrue( "Returned user must implement cblogin.interfaces.ILoginUser" );
            } );

            it( "returns a null-object on unknown username", function() {
                var user = getSubject().retrieveUserByUsername( "nobody-#createUuid()#@example.com" );
                expect( user.isLoaded() ).toBeFalse();
            } );

            it( "retrieves an ILoginUser by id", function() {
                var user = getSubject().retrieveUserById( validUserId() );
                expect( user.isLoaded() ).toBeTrue();
            } );

            it( "returns a null-object on unknown id", function() {
                var user = getSubject().retrieveUserById( -999999 );
                expect( user.isLoaded() ).toBeFalse();
            } );

        } );

    }

}
