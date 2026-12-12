/**
 * ITwoFactorEnrolmentSteps compliance
 *
 * Checks that a provider gives the module's built-in set-up page the plain
 * data it needs, in the right shape, and that a method only counts as set up
 * once its code is confirmed. A provider that confirms too early lets a held
 * user finish the login without a working second step.
 *
 * Hosts: copy this file into your own test suite and override the helper
 * methods below to point at your provider, your test user, and a way to get a
 * code your provider accepts for a method being set up.
 */
component extends="tests.resources.BaseUnitSpec" {

    /**
     * getSubject
     * Returns the provider under test, in a clean state, with
     * `getMustEnrolUser()` required to set up 2FA and not yet set up.
     */
    private any function getSubject() {
        var subject = getInstance( "MockTwoFactorProvider@cblogin" ).reset();
        subject.setMustEnrolUsernames( [ "enrol@domain.com" ] );
        return subject;
    }

    /**
     * getMustEnrolUser
     * Returns a user who must use two-factor login and has NO confirmed method.
     */
    private any function getMustEnrolUser() {
        return getInstance( "UserService" ).retrieveUserByUsername( "enrol@domain.com" );
    }

    /**
     * getConfirmCode
     * Returns a code `confirmEnrolment()` accepts right now for the step just started.
     * For an authenticator app, work it out from `step.secret`.
     *
     * @subject The provider under test.
     * @user    The must-enrol user.
     * @step    What `startEnrolment()` returned.
     */
    private string function getConfirmCode( required any subject, required any user, required struct step ) {
        return arguments.subject.getValidCode();
    }

    /**
     * getValidDestination
     * Returns a phone number your provider accepts for a "phone" method.
     */
    private string function getValidDestination() {
        return "+1 555 010 0199";
    }

    /**
     * getInvalidDestination
     * Returns a phone number your provider refuses.
     */
    private string function getInvalidDestination() {
        return "not a number";
    }

    /**
     * destinationFor
     * The destination to start a method with: a valid phone number for a "phone" method.
     *
     * @method A method from `getEnrolmentMethods()`.
     */
    private string function destinationFor( required struct method ) {
        return ( arguments.method.keyExists( "destination" ) && arguments.method.destination == "phone" ) ? getValidDestination() : "";
    }

    /**
     * isStrictBoolean
     * True for a real true or false, the same test the module applies.
     *
     * @value The value to check.
     */
    private boolean function isStrictBoolean( any value ) {
        if ( isNull( arguments.value ) || !isSimpleValue( arguments.value ) || !isBoolean( arguments.value ) ) {
            return false;
        }
        return compareNoCase( toString( arguments.value ), "true" ) == 0
            || compareNoCase( toString( arguments.value ), "false" ) == 0
            || isInstanceOf( arguments.value, "java.lang.Boolean" );
    }

    function run() {

        describe( "ITwoFactorEnrolmentSteps compliance", function() {

            it( "has the three step methods (declaring implements is optional)", function() {
                var subject = getSubject();

                for ( var name in [ "getEnrolmentMethods", "startEnrolment", "confirmEnrolment" ] ) {
                    expect( structKeyExists( subject, name ) ).toBeTrue( "Missing #name#(): the module keeps set-up off without it" );
                }
            } );

            it( "getEnrolmentMethods() returns well-formed methods", function() {
                var methods = getSubject().getEnrolmentMethods( getMustEnrolUser(), { "via" : "password" } );

                expect( methods ).toBeArray();
                expect( methods ).notToBeEmpty( "A user who must set up 2FA needs at least one way to do it" );

                for ( var method in methods ) {
                    expect( method ).toBeStruct();
                    expect( method ).toHaveKey( "id" );
                    expect( reFind( "^[A-Za-z0-9_-]{1,50}$", method.id ) ).toBeGT( 0, "id '#method.id#': letters, digits, _ and - only" );
                    if ( method.keyExists( "destination" ) ) {
                        expect( method.destination == "" || listFind( "phone,email", method.destination ) > 0 ).toBeTrue( "destination must be """", ""phone"" or ""email""" );
                    }
                    if ( method.keyExists( "recommended" ) ) {
                        expect( isStrictBoolean( method.recommended ) ).toBeTrue( "recommended must be true or false" );
                    }
                }
            } );

            it( "startEnrolment() returns a step the page can show, for every method", function() {
                var subject = getSubject();
                var user    = getMustEnrolUser();

                for ( var method in subject.getEnrolmentMethods( user, { "via" : "password" } ) ) {
                    var step = subject.startEnrolment( user, method.id, destinationFor( method ) );

                    expect( step ).toBeStruct();
                    expect( listFind( "scan,code", step.kind ) ).toBeGT( 0, "#method.id#: kind must be ""scan"" or ""code""" );
                    if ( step.keyExists( "methodId" ) ) {
                        expect( step.methodId ).toBe( method.id );
                    }
                    if ( step.kind == "scan" ) {
                        expect( step.secret ).notToBeEmpty( "#method.id#: a scan step needs the manual key" );
                        expect( reFindNoCase( "^otpauth://[^\s]+$", step.otpAuthUri ) ).toBeGT( 0, "#method.id#: otpAuthUri must be an otpauth:// URI" );
                    }
                }
            } );

            it( "startEnrolment() throws a type ending in .InvalidDestination for a phone number it refuses", function() {
                var subject = getSubject();
                var user    = getMustEnrolUser();
                var phone   = subject.getEnrolmentMethods( user, { "via" : "password" } ).filter( function( item ) {
                    return item.keyExists( "destination" ) && item.destination == "phone";
                } );

                if ( !phone.len() ) {
                    return;
                }

                var type = "";
                try {
                    subject.startEnrolment( user, phone[ 1 ].id, getInvalidDestination() );
                } catch ( any e ) {
                    type = e.type;
                }

                expect( reFindNoCase( "\.InvalidDestination$", type ) ).toBeGT( 0, "Threw '#type#'. The module shows only an .InvalidDestination message to the user" );
            } );

            it( "a wrong code is not confirmed, and the user still must set up", function() {
                var subject = getSubject();
                var user    = getMustEnrolUser();
                var method  = subject.getEnrolmentMethods( user, { "via" : "password" } )[ 1 ];
                subject.startEnrolment( user, method.id, destinationFor( method ) );

                var result = subject.confirmEnrolment( user, method.id, "000000-wrong" );

                expect( result ).toHaveKey( "confirmed" );
                expect( isStrictBoolean( result.confirmed ) ).toBeTrue( "confirmed must be true or false" );
                expect( result.confirmed ).toBeFalse();
                expect( subject.requiresEnrolment( user, { "via" : "password" } ) )
                    .toBeTrue( "A wrong code must not turn the method on" );
            } );

            it( "the right code confirms the method, and the user no longer must set up", function() {
                var subject = getSubject();
                var user    = getMustEnrolUser();
                var method  = subject.getEnrolmentMethods( user, { "via" : "password" } )[ 1 ];
                var step    = subject.startEnrolment( user, method.id, destinationFor( method ) );

                expect( subject.requiresEnrolment( user, { "via" : "password" } ) )
                    .toBeTrue( "Starting set-up must not turn the method on before its code is confirmed" );

                var result = subject.confirmEnrolment( user, method.id, getConfirmCode( subject, user, step ) );

                expect( isStrictBoolean( result.confirmed ) ).toBeTrue( "confirmed must be true or false" );
                expect( result.confirmed ).toBeTrue();
                if ( result.keyExists( "recoveryCodes" ) ) {
                    expect( result.recoveryCodes ).toBeArray();
                    for ( var code in result.recoveryCodes ) {
                        expect( isSimpleValue( code ) && len( code ) ).toBeTrue( "Recovery codes are strings" );
                    }
                }
                expect( subject.requiresEnrolment( user, { "via" : "password" } ) )
                    .toBeFalse( "After a confirmed set-up the login must be able to end" );
            } );

        } );

    }

}
