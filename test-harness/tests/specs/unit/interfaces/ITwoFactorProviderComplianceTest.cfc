/**
 * ITwoFactorProvider compliance
 *
 * Checks that a two-factor provider keeps the promises the login module
 * relies on. The module cannot enforce the per-user lockout or the send cap
 * itself (it has no per-user storage), so these specs are the safety net.
 *
 * Hosts: copy this file into your own test suite and override the five
 * helper methods below to point at your provider and a test user.
 */
component extends="tests.resources.BaseUnitSpec" {

    /**
     * getSubject
     * Returns the provider under test, in a clean state (no failed codes and
     * no sends recorded for the enrolled user).
     */
    private any function getSubject() {
        return getInstance( "MockTwoFactorProvider@cblogin" ).reset();
    }

    /**
     * getEnrolledUser
     * Returns a user that HAS at least one two-factor method.
     */
    private any function getEnrolledUser() {
        return getInstance( "UserService" ).retrieveUserByUsername( "twofactor@domain.com" );
    }

    /**
     * getUnenrolledUser
     * Returns a user that has NO two-factor method.
     */
    private any function getUnenrolledUser() {
        return getInstance( "UserService" ).retrieveUserByUsername( "admin@domain.com" );
    }

    /**
     * getValidCode
     * Returns a code `verifyCode()` accepts right now for the given method.
     * A real provider would compute the current authenticator code, or read
     * the code it just "sent" from a test mailbox.
     *
     * @subject  The provider under test.
     * @user     The enrolled user.
     * @methodId The method the code is for.
     */
    private string function getValidCode( required any subject, required any user, required string methodId ) {
        return arguments.subject.getValidCode();
    }

    /**
     * getLockoutThreshold
     * Returns how many wrong codes lock a user out. The lockout spec submits
     * this many wrong codes and then expects a correct code to be refused.
     */
    private numeric function getLockoutThreshold() {
        return 5;
    }

    /**
     * getSendCap
     * Returns how many codes may be sent to one user before `sendCode()`
     * starts returning false.
     */
    private numeric function getSendCap() {
        return 5;
    }

    function run() {

        describe( "ITwoFactorProvider compliance", function() {

            it( "implements cblogin.interfaces.ITwoFactorProvider", function() {
                expect( isInstanceOf( getSubject(), "cblogin.interfaces.ITwoFactorProvider" ) )
                    .toBeTrue( "Subject must implement cblogin.interfaces.ITwoFactorProvider" );
            } );

            it( "getMethods() returns an empty array for a user without 2FA", function() {
                var methods = getSubject().getMethods( getUnenrolledUser(), { "via" : "password" } );

                expect( methods ).toBeArray();
                expect( methods ).toBeEmpty();
            } );

            it( "getMethods() returns at least one well-formed method for an enrolled user", function() {
                var methods = getSubject().getMethods( getEnrolledUser(), { "via" : "password" } );

                expect( methods ).toBeArray();
                expect( methods ).notToBeEmpty();

                for ( var method in methods ) {
                    expect( method ).toBeStruct();
                    expect( method ).toHaveKey( "id" );
                    expect( reFind( "^[A-Za-z0-9_-]{1,50}$", method.id ) ).toBe( 1, "A method id may only use letters, digits, _ and -" );
                }
            } );

            it( "getMethods() uses each method id only once", function() {
                var methods = getSubject().getMethods( getEnrolledUser(), { "via" : "password" } );
                var seen = {};

                for ( var method in methods ) {
                    expect( seen ).notToHaveKey( method.id, "Duplicate method id: #method.id#" );
                    seen[ method.id ] = true;
                }
            } );

            it( "verifyCode() returns false for a wrong code", function() {
                var subject = getSubject();
                var user    = getEnrolledUser();
                var method  = subject.getMethods( user, { "via" : "password" } )[ 1 ];

                expect( subject.verifyCode( user, method.id, "not-the-code" ) ).toBeFalse();
            } );

            it( "verifyCode() returns false for an empty code", function() {
                var subject = getSubject();
                var user    = getEnrolledUser();
                var method  = subject.getMethods( user, { "via" : "password" } )[ 1 ];

                expect( subject.verifyCode( user, method.id, "" ) ).toBeFalse();
            } );

            it( "verifyCode() returns true for a correct code", function() {
                var subject = getSubject();
                var user    = getEnrolledUser();
                var method  = subject.getMethods( user, { "via" : "password" } )[ 1 ];

                expect( subject.verifyCode( user, method.id, getValidCode( subject, user, method.id ) ) ).toBeTrue();
            } );

            it( "verifyCode() LOCKS THE USER OUT: after too many wrong codes, a correct code is refused", function() {
                var subject = getSubject();
                var user    = getEnrolledUser();
                var method  = subject.getMethods( user, { "via" : "password" } )[ 1 ];

                for ( var i = 1; i <= getLockoutThreshold(); i++ ) {
                    subject.verifyCode( user, method.id, "wrong-#i#" );
                }

                expect( subject.verifyCode( user, method.id, getValidCode( subject, user, method.id ) ) )
                    .toBeFalse( "Without a per-user lockout, a 6-digit code can be guessed. The login module only throttles by IP." );
            } );

            it( "sendCode() returns a boolean, and CAPS how many codes one user can be sent", function() {
                var subject   = getSubject();
                var user      = getEnrolledUser();
                var delivered = subject.getMethods( user, { "via" : "password" } ).filter( function( item ) {
                    return item.keyExists( "delivered" ) && item.delivered;
                } );

                // A provider with no delivered method (authenticator app only) has nothing to cap.
                if ( !delivered.len() ) {
                    return;
                }

                for ( var i = 1; i <= getSendCap(); i++ ) {
                    expect( subject.sendCode( user, delivered[ 1 ].id ) ).toBeBoolean();
                }

                expect( subject.sendCode( user, delivered[ 1 ].id ) )
                    .toBeFalse( "Without a send cap, anyone with the password can make the host send unlimited texts or emails." );
            } );

        } );

    }

}
