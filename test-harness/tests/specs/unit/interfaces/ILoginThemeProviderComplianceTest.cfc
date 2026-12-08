/**
 * ILoginThemeProviderComplianceTest
 *
 * Checks a theme provider against the `cblogin.interfaces.ILoginThemeProvider` contract.
 * Host apps copy this file into their own suite and override `getSubject()` to return
 * their provider. A subject that passes renders under its own prefix; the module falls
 * back to its standalone look (and logs why) for any value that fails here.
 */
component extends="tests.resources.BaseUnitSpec" {

    /**
     * getSubject
     * Override in a host harness to return the host's provider.
     */
    private any function getSubject() {
        return getInstance( "MockThemeProvider@cblogin" ).reset();
    }

    function run() {

        describe( "ILoginThemeProvider compliance", function() {

            beforeEach( function() {
                variables.theme = getSubject().getLoginTheme( getRequestContext() );
            } );

            it( "implements cblogin.interfaces.ILoginThemeProvider", function() {
                expect( isInstanceOf( getSubject(), "cblogin.interfaces.ILoginThemeProvider" ) )
                    .toBeTrue( "Subject must implement cblogin.interfaces.ILoginThemeProvider" );
            } );

            it( "getLoginTheme() returns a struct", function() {
                expect( theme ).toBeStruct();
            } );

            it( "returns a prefix the Nocturne build accepts (or an empty struct)", function() {
                if ( structIsEmpty( theme ) ) {
                    return;
                }
                expect( theme ).toHaveKey( "prefix" );
                expect( reFind( "^[a-z][a-z0-9]*$", theme.prefix ) ).toBeGT( 0, "prefix [#theme.prefix#] must be lowercase letters and digits" );
            } );

            it( "returns valid optional values when it sets them", function() {
                if ( theme.keyExists( "name" ) ) {
                    expect( reFind( "^[a-z][a-z0-9-]*$", theme.name ) ).toBeGT( 0, "name" );
                }
                if ( theme.keyExists( "modes" ) ) {
                    for ( var mode in listToArray( theme.modes, " " ) ) {
                        expect( listFind( "light,dark", mode ) ).toBeGT( 0, "modes: [#mode#]" );
                    }
                }
                if ( theme.keyExists( "defaultMode" ) ) {
                    expect( listFind( "auto,light,dark", theme.defaultMode ) ).toBeGT( 0, "defaultMode" );
                }
                if ( theme.keyExists( "initialMode" ) ) {
                    expect( listFind( "light,dark", theme.initialMode ) ).toBeGT( 0, "initialMode" );
                }
                if ( theme.keyExists( "allowUserMode" ) ) {
                    expect( theme.allowUserMode ).toBeBoolean();
                }
                for ( var key in [ "modeStorageKey", "legacyModeKey" ] ) {
                    if ( theme.keyExists( key ) ) {
                        expect( reFind( "^[a-z0-9_-]*$", theme[ key ] ) ).toBeGT( 0, key );
                    }
                }
                if ( theme.keyExists( "headMarkup" ) ) {
                    expect( theme.headMarkup ).toBeString();
                }
                if ( theme.keyExists( "shipModuleCss" ) ) {
                    expect( theme.shipModuleCss ).toBeBoolean();
                }
            } );

            it( "returns only data-* html attributes the module does not reserve", function() {
                if ( !theme.keyExists( "htmlAttributes" ) ) {
                    return;
                }
                expect( theme.htmlAttributes ).toBeStruct();
                for ( var key in theme.htmlAttributes ) {
                    expect( reFind( "^data-[a-z0-9-]+$", lCase( key ) ) ).toBeGT( 0, "attribute [#key#]" );
                    expect( reFind( "^data-(theme|mode-|login-)", lCase( key ) ) ).toBe( 0, "attribute [#key#] is reserved" );
                    expect( isSimpleValue( theme.htmlAttributes[ key ] ) ).toBeTrue( "attribute [#key#] must be a simple value" );
                }
            } );

        } );

    }

}
