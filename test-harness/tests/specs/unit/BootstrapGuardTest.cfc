/**
 * BootstrapGuardTest
 *
 * Login 3.0 removed Bootstrap. Its CSS is no longer built, so a Bootstrap class that
 * creeps back into a view renders unstyled with no error anywhere. This spec reads
 * every view and the layout and fails on Bootstrap's class names and data-bs-* hooks.
 *
 * It checks whole class tokens, so kit classes written `#p#-btn--primary` never trip it.
 */
component extends="tests.resources.BaseUnitSpec" {

    // Bootstrap class names the 2.x views used, plus the utility families.
    variables.BOOTSTRAP_CLASS = "^(container|row|col|col-.+|card|card-.+|alert|alert-.+|btn|btn-.+|form-control|form-check.*|form-label|input-group.*|d-.+|[mp][tbsexy]?-[0-5]|text-(center|start|end|danger|success|warning|muted)|small|collapse|collapsing|fade|show|progress|progress-bar|is-invalid)$";

    function run() {

        describe( "the views and layout", function() {

            it( "use no Bootstrap classes or data-bs-* hooks", function() {
                var root  = getInstance( "coldbox:moduleConfig:cblogin" ).path;
                var files = [];
                for ( var folder in [ "views", "layouts" ] ) {
                    for ( var cfmPath in directoryList( root & "/" & folder, true, "path", "*.cfm" ) ) {
                        arrayAppend( files, cfmPath );
                    }
                }
                expect( files.len() ).toBeGTE( 10 );

                var found = [];
                for ( var file in files ) {
                    var source = fileRead( file );
                    var name   = replace( file, root, "" );

                    if ( reFindNoCase( "data-bs-", source ) ) {
                        found.append( "#name#: data-bs-*" );
                    }
                    for ( var attr in reMatch( 'class="[^"]*"', source ) ) {
                        var tokens = listToArray( reReplace( attr, '^class="|"$', "", "all" ), " #chr( 9 )##chr( 10 )##chr( 13 )#" );
                        for ( var token in tokens ) {
                            if ( reFind( variables.BOOTSTRAP_CLASS, token ) ) {
                                found.append( "#name#: #token#" );
                            }
                        }
                    }
                }

                expect( found ).toBeEmpty( "Bootstrap leftovers: #arrayToList( found, '; ' )#" );
            } );

        } );

    }

}
