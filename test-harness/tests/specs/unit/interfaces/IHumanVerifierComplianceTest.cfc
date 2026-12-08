component extends="tests.resources.BaseUnitSpec" {

    /**
     * getSubject
     * Override in subclass / host harness to point at the host's
     * `IHumanVerifier` implementation. The returned subject must be in its
     * "passing" state — `validateResponse` should return true for an empty
     * form scope.
     */
    private any function getSubject() {
        var verifier = getInstance( "MockHumanVerifier@cblogin" );
        verifier.setPasses( true );
        return verifier;
    }

    /**
     * getFailingSubject
     * Returns a subject configured to FAIL validation. Default implementation
     * uses `MockHumanVerifier.setPasses( false )`. Hosts can override.
     */
    private any function getFailingSubject() {
        var verifier = getInstance( "MockHumanVerifier@cblogin" );
        verifier.setPasses( false );
        return verifier;
    }

    function run() {

        describe( "IHumanVerifier compliance", function() {

            it( "implements cblogin.interfaces.IHumanVerifier", function() {
                var subject = getSubject();
                expect( isInstanceOf( subject, "cblogin.interfaces.IHumanVerifier" ) )
                    .toBeTrue( "Subject must implement cblogin.interfaces.IHumanVerifier" );
            } );

            it( "renderChallenge() returns a string", function() {
                expect( getSubject().renderChallenge() ).toBeString();
            } );

            it( "getHeadMarkup() returns a string", function() {
                expect( getSubject().getHeadMarkup() ).toBeString();
            } );

            it( "validateResponse() accepts a struct and returns a boolean", function() {
                var result = getSubject().validateResponse( {} );
                expect( result ).toBeBoolean();
            } );

            it( "validateResponse() returns true when the challenge passes", function() {
                expect( getSubject().validateResponse( {} ) ).toBeTrue();
            } );

            it( "validateResponse() returns false when the challenge fails", function() {
                expect( getFailingSubject().validateResponse( {} ) ).toBeFalse();
            } );

        } );

    }

}
