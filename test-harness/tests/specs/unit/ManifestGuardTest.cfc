/**
 * ManifestGuardTest
 *
 * mixr's Vite driver looks each asset up by its exact source path in
 * includes/vite-manifest.json and throws EntryNotFound on a miss, which turns a
 * missing build entry into a broken login page. These specs check that every entry
 * the layout or a handler can ask for is in the committed manifest, so a rename in
 * vite.config.js (or a forgotten `npm run build`) fails here first.
 */
component extends="tests.resources.BaseUnitSpec" {

    function run() {

        describe( "the committed Vite manifest", function() {

            beforeEach( function() {
                var moduleConfig = getInstance( "coldbox:moduleConfig:cblogin" );
                variables.modulePath = moduleConfig.path;
                variables.manifest   = deserializeJSON( fileRead( modulePath & "/includes/vite-manifest.json" ) );
            } );

            it( "holds the stylesheets the layout loads", function() {
                expect( manifest ).toHaveKey( "resources/scss/standalone.scss" );
                expect( manifest ).toHaveKey( "resources/scss/login.scss" );
            } );

            it( "holds every per-action script a handler queues", function() {
                // Read the literal keys straight out of the handlers, so a new
                // prc.scripts.append() is covered without editing this spec.
                var found = 0;
                for ( var file in directoryList( modulePath & "/handlers", false, "path", "*.cfc" ) ) {
                    for ( var match in reMatch( "prc\.scripts\.append\(\s*""[^""]+""", fileRead( file ) ) ) {
                        var entry = reReplace( match, "^.*""([^""]+)""$", "\1" );
                        expect( manifest ).toHaveKey( entry, "#getFileFromPath( file )# queues #entry#" );
                        found++;
                    }
                }
                expect( found ).toBeGTE( 3 );
            } );

            it( "holds every palette LoginService accepts", function() {
                var service = createMock( "cblogin.models.LoginService" );
                getWireBox().autowire( service );
                var names = service.getPaletteNames();

                expect( names ).notToBeEmpty();
                for ( var name in names ) {
                    expect( manifest ).toHaveKey( "resources/kits/nocturne/themes/#name#.css" );
                }
            } );

            it( "no longer holds the 2.x global script", function() {
                // A host layout override that still calls mixr().bundle( "resources/js/app.js" )
                // throws EntryNotFound after upgrading; the CHANGELOG upgrade notes say so.
                expect( manifest ).notToHaveKey( "resources/js/app.js" );
            } );

        } );

        describe( "the boot script", function() {

            it( "ships as a plain file outside the build output", function() {
                var path = getInstance( "coldbox:moduleConfig:cblogin" ).path & "/includes/boot/mode-boot.js";
                expect( fileExists( path ) ).toBeTrue();
            } );

        } );

    }

}
