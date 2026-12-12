component extends="tests.resources.BaseIntegrationSpec" appMapping="root" {

    function beforeAll() {
        super.beforeAll();
        setup();
    }

    function run() {

        describe( "Login module routing", function() {

            beforeEach( function( currentSpec ) {
                getInstance( "authenticationService@cbauth" ).logout();
                setup();
            } );

            it( "does not translate extra login path segments into rc values", function() {
                var event = get( route = "/login/target/admin/" );

                expect( event.getStatusCode() ).toBe( "404" );
                expect( event.valueExists( "target" ) ).toBeFalse();
            } );

            it( "does not translate extra update path segments into rc values", function() {
                var event = get( route = "/login/update/emailAddress/user@example.com/key/abc123/" );

                expect( event.getStatusCode() ).toBe( "404" );
                expect( event.valueExists( "emailAddress" ) ).toBeFalse();
                expect( event.valueExists( "key" ) ).toBeFalse();
            } );

            it( "does not translate extra two-factor finish path segments into rc values", function() {
                var event = get( route = "/login/two-factor/finish/enrolmentId/abc123/" );

                expect( event.getStatusCode() ).toBe( "404" );
                expect( event.valueExists( "enrolmentId" ) ).toBeFalse();
            } );

            it( "does not translate extra device page path segments into rc values", function() {
                var event = get( route = "/login/device/code/123456/" );

                expect( event.getStatusCode() ).toBe( "404" );
                expect( event.valueExists( "code" ) ).toBeFalse();
            } );

        } );

    }

}
