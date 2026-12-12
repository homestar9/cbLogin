/**
 * LoginThemeTest
 *
 * Unit coverage for `models.LoginTheme`. Moved from LoginServiceTest with the code
 * (LOGIN-15); `LoginService` delegates here.
 */
component extends="tests.resources.BaseUnitSpec" {

    function run() {

        describe( "LoginTheme", function() {

            beforeEach( function( currentSpec ) {
                // A fresh instance per spec, so the warnOnce() and palette memos never
                // carry from one spec to the next.
                variables.model = createMock( "cblogin.models.LoginTheme" );
                getWireBox().autowire( variables.model );
            } );

            describe( "resolveTheme()", function() {

                beforeEach( function() {
                    // Capture warnings. Register every method before asserting a count:
                    // $count returns -1 for a method that was never stubbed.
                    variables.mockLogger = createStub();
                    mockLogger.$( "warn" );
                    mockLogger.$( "error" );
                    mockLogger.$( "canWarn", true );
                    mockLogger.$( "canError", true );
                    model.$property( "logger", "variables", mockLogger );
                    model.$( "getPaletteNames", [ "amber", "emerald", "mono", "synthwave" ] );
                } );

                it( "describes the standalone look for 'auto'", function() {
                    var t = model.resolveTheme( { theme: "auto" } );
                    expect( t.provider ).toBeFalse();
                    expect( t.prefix ).toBe( "login" );
                    expect( t.name ).toBe( "login" );
                    expect( t.mode ).toBe( "auto" );
                    expect( t.modes ).toBe( "light dark" );
                    expect( t.defaultMode ).toBe( "auto" );
                    // Never "auto": the server prints a concrete mode the boot script corrects.
                    expect( t.initialMode ).toBe( "light" );
                    expect( t.allowUserMode ).toBeFalse();
                    expect( t.modeStorageKey ).toBe( "" );
                    expect( t.legacyModeKey ).toBe( "" );
                    expect( t.shipKit ).toBeTrue();
                    expect( t.shipModuleCss ).toBeTrue();
                    expect( t.headMarkup ).toBe( "" );
                    expect( t.htmlAttributes ).toBeStruct().toBeEmpty();
                } );

                it( "fixes the mode for 'light' and 'dark'", function() {
                    var light = model.resolveTheme( { theme: "light" } );
                    expect( light.modes ).toBe( "light" );
                    expect( light.defaultMode ).toBe( "light" );
                    expect( light.initialMode ).toBe( "light" );

                    var dark = model.resolveTheme( { theme: "dark" } );
                    expect( dark.modes ).toBe( "dark" );
                    expect( dark.defaultMode ).toBe( "dark" );
                    expect( dark.initialMode ).toBe( "dark" );
                } );

                it( "ships no CSS for 'unstyled'", function() {
                    var t = model.resolveTheme( { theme: "unstyled", palette: "emerald", accent: "##1d4ed8" } );
                    expect( t.mode ).toBe( "unstyled" );
                    expect( t.shipKit ).toBeFalse();
                    expect( t.shipModuleCss ).toBeFalse();
                    expect( t.palette ).toBe( "" );
                    expect( t.accentCss ).toBe( "" );
                } );

                it( "maps the simple* themes to their base mode and warns once each", function() {
                    expect( model.resolveTheme( { theme: "simpleDark" } ).mode ).toBe( "dark" );
                    expect( model.resolveTheme( { theme: "simpleDark" } ).mode ).toBe( "dark" );
                    expect( model.resolveTheme( { theme: "simpleLight" } ).mode ).toBe( "light" );
                    expect( model.resolveTheme( { theme: "SimpleAuto" } ).mode ).toBe( "auto" );
                    expect( mockLogger.$count( "warn" ) ).toBe( 3 );
                } );

                it( "maps 'none' to 'auto' and explains why, once", function() {
                    var t = model.resolveTheme( { theme: "none" } );
                    model.resolveTheme( { theme: "none" } );
                    expect( t.mode ).toBe( "auto" );
                    expect( t.shipKit ).toBeTrue();
                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                    expect( mockLogger.$callLog().warn[ 1 ][ 1 ] ).toInclude( "--ntn-*" );
                } );

                it( "falls back to 'auto' on an unknown theme and warns once", function() {
                    expect( model.resolveTheme( { theme: "bogus" } ).mode ).toBe( "auto" );
                    model.resolveTheme( { theme: "bogus" } );
                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                } );

                it( "does not warn for a valid theme in any casing", function() {
                    expect( model.resolveTheme( { theme: "DARK" } ).mode ).toBe( "dark" );
                    expect( model.resolveTheme( {} ).mode ).toBe( "auto" );
                    expect( mockLogger.$count( "warn" ) ).toBe( 0 );
                } );

                it( "accepts a built palette and names its Vite entry", function() {
                    var t = model.resolveTheme( { theme: "auto", palette: "Emerald" } );
                    expect( t.palette ).toBe( "emerald" );
                    expect( t.paletteEntry ).toBe( "resources/kits/nocturne/themes/emerald.css" );
                } );

                it( "ignores a palette the build did not produce, and warns once", function() {
                    // violet is the kit's built-in default and has no palette file.
                    var t = model.resolveTheme( { theme: "auto", palette: "violet" } );
                    model.resolveTheme( { theme: "auto", palette: "violet" } );
                    expect( t.palette ).toBe( "" );
                    expect( t.paletteEntry ).toBe( "" );
                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                } );

                it( "builds the accent ramp from a hex or oklch() colour", function() {
                    var hex = model.resolveTheme( { theme: "auto", accent: "##1d4ed8" } ).accentCss;
                    expect( hex ).toInclude( "--ntn-accent-600:##1d4ed8" );
                    expect( hex ).toInclude( "--ntn-accent-fg:" );
                    expect( model.resolveTheme( { theme: "auto", accent: "oklch(0.6 0.16 258)" } ).accentCss ).toInclude( "--ntn-accent-500:" );
                } );

                it( "picks a dark ink and dark check art for a light accent", function() {
                    var css = model.resolveTheme( { theme: "auto", accent: "##f5c542" } ).accentCss;
                    expect( css ).notToInclude( "--ntn-accent-fg:##ffffff" );
                    expect( css ).toInclude( "--ntn-check-mark:var(--ntn-check-mark-ink)" );
                } );

                it( "drops other colour syntaxes and injection attempts, and warns once each", function() {
                    expect( model.resolveTheme( { theme: "auto", accent: "rgb(29, 78, 216)" } ).accentCss ).toBe( "" );
                    expect( model.resolveTheme( { theme: "auto", accent: "rgb(29, 78, 216)" } ).accentCss ).toBe( "" );
                    var t = model.resolveTheme( { theme: "auto", accent: "red; } body { display:none" } );
                    expect( t.accentCss ).toBe( "" );
                    expect( mockLogger.$count( "warn" ) ).toBe( 2 );
                } );

                it( "reports the accepted accent, and nothing for a rejected one", function() {
                    expect( model.resolveTheme( { theme: "auto", accent: " ##1d4ed8 " } ).accent ).toBe( "##1d4ed8" );
                    expect( model.resolveTheme( { theme: "auto", accent: "rgb(1,2,3)" } ).accent ).toBe( "" );
                } );

                it( "no longer returns the 2.x Bootstrap keys", function() {
                    var t = model.resolveTheme( { theme: "auto" } );
                    for ( var key in [ "key", "bodyClass", "bsColorMode", "shipStructural", "shipTheme" ] ) {
                        expect( t ).notToHaveKey( key );
                    }
                } );

                it( "never echoes the host's accent string into the CSS", function() {
                    var css = model.resolveTheme( { theme: "auto", accent: "oklch(0.6 0.16 258)" } ).accentCss;
                    expect( css ).notToInclude( "oklch(" );
                } );

            } );

            describe( "theme provider", function() {

                beforeEach( function() {
                    variables.mockLogger = createStub();
                    mockLogger.$( "warn" );
                    mockLogger.$( "error" );
                    model.$property( "logger", "variables", mockLogger );
                    model.$( "getPaletteNames", [ "emerald" ] );

                    variables.provider = getInstance( "MockThemeProvider@cblogin" ).reset();
                    variables.providerSettings = duplicate( model.$getProperty( "settings" ) );
                    providerSettings.themeProvider = "MockThemeProvider@cblogin";
                    model.$property( "settings", "variables", providerSettings );
                } );

                afterEach( function() {
                    getInstance( "MockThemeProvider@cblogin" ).reset();
                } );

                describe( "fetchProviderTheme()", function() {

                    it( "returns {} when no provider is configured", function() {
                        providerSettings.themeProvider = "";
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( provider.getCalls() ).toBe( 0 );
                    } );

                    it( "returns the provider's answer and keeps it for the request", function() {
                        var prc = {};
                        expect( model.fetchProviderTheme( createStub(), prc ).prefix ).toBe( "acme" );
                        model.fetchProviderTheme( createStub(), prc );
                        expect( provider.getCalls() ).toBe( 1 );
                        expect( prc ).toHaveKey( "_loginProviderTheme" );
                    } );

                    it( "soft-fails and logs once when the provider throws", function() {
                        provider.setThrows( true );
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( mockLogger.$count( "error" ) ).toBe( 1 );
                    } );

                    it( "soft-fails and logs once when the provider cannot be resolved", function() {
                        providerSettings.themeProvider = "NoSuchProvider@nowhere";
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( mockLogger.$count( "error" ) ).toBe( 1 );
                    } );

                    it( "treats an empty answer as 'use the standalone look' without logging", function() {
                        provider.setTheme( {} );
                        expect( model.fetchProviderTheme( createStub(), {} ) ).toBeEmpty();
                        expect( mockLogger.$count( "error" ) ).toBe( 0 );
                    } );

                } );

                describe( "resolveTheme() with a provider theme", function() {

                    it( "takes the provider's values", function() {
                        var t = model.resolveTheme( { theme: "auto" }, provider.defaultTheme() );
                        expect( t.provider ).toBeTrue();
                        expect( t.prefix ).toBe( "acme" );
                        expect( t.name ).toBe( "acme-theme" );
                        expect( t.modes ).toBe( "dark light" );
                        expect( t.defaultMode ).toBe( "auto" );
                        expect( t.initialMode ).toBe( "dark" );
                        expect( t.allowUserMode ).toBeTrue();
                        expect( t.modeStorageKey ).toBe( "acme-mode" );
                        expect( t.legacyModeKey ).toBe( "acme-theme" );
                        expect( t.headMarkup ).toInclude( "data-acme-head" );
                        expect( t.htmlAttributes[ "data-density" ] ).toBe( "compact" );
                    } );

                    it( "ships no kit, palette or accent of its own, but keeps the module CSS", function() {
                        var t = model.resolveTheme( { theme: "auto", palette: "emerald", accent: "##1d4ed8" }, provider.defaultTheme() );
                        expect( t.shipKit ).toBeFalse();
                        expect( t.shipModuleCss ).toBeTrue();
                        expect( t.palette ).toBe( "" );
                        expect( t.paletteEntry ).toBe( "" );
                        expect( t.accentCss ).toBe( "" );
                    } );

                    it( "lets the provider opt out of the module CSS", function() {
                        var answer = provider.defaultTheme();
                        answer.shipModuleCss = false;
                        expect( model.resolveTheme( { theme: "auto" }, answer ).shipModuleCss ).toBeFalse();
                    } );

                    it( "drops the module CSS for 'unstyled' but keeps the provider's head markup", function() {
                        var t = model.resolveTheme( { theme: "unstyled" }, provider.defaultTheme() );
                        expect( t.shipModuleCss ).toBeFalse();
                        expect( t.headMarkup ).toInclude( "data-acme-head" );
                    } );

                    it( "keeps styling.logo unless the provider supplies one", function() {
                        expect( model.resolveTheme( { logo: "/host.png" }, provider.defaultTheme() ).logo ).toBe( "/host.png" );
                        var answer = provider.defaultTheme();
                        answer.logo = "/acme.png";
                        expect( model.resolveTheme( { logo: "/host.png" }, answer ).logo ).toBe( "/acme.png" );
                    } );

                    it( "ignores a provider without a valid prefix, and logs once", function() {
                        for ( var bad in [ "", "Acme", "acme-ui", "1acme", "acme;" ] ) {
                            var answer = provider.defaultTheme();
                            answer.prefix = bad;
                            var t = model.resolveTheme( { theme: "auto" }, answer );
                            expect( t.provider ).toBeFalse( "prefix [#bad#]" );
                            expect( t.prefix ).toBe( "login" );
                        }
                        model.resolveTheme( { theme: "auto" }, { prefix: "acme-ui" } );
                        expect( mockLogger.$count( "error" ) ).toBe( 5 );
                    } );

                    it( "falls back to defaults for invalid optional values", function() {
                        var t = model.resolveTheme( { theme: "auto" }, {
                            prefix         : "acme",
                            name           : "Bad Name!",
                            modes          : "dark sepia dark",
                            defaultMode    : "sometimes",
                            initialMode    : "light",
                            allowUserMode  : "maybe",
                            modeStorageKey : "acme mode<",
                            headMarkup     : { html: "a struct, not a string" }
                        } );
                        expect( t.name ).toBe( "acme" );
                        expect( t.modes ).toBe( "dark" );
                        expect( t.defaultMode ).toBe( "auto" );
                        // light is not in modes, so the first supported mode wins.
                        expect( t.initialMode ).toBe( "dark" );
                        expect( t.allowUserMode ).toBeFalse();
                        expect( t.modeStorageKey ).toBe( "" );
                        expect( t.headMarkup ).toBe( "" );
                    } );

                    it( "keeps only safe data-* html attributes", function() {
                        var t = model.resolveTheme( { theme: "auto" }, {
                            prefix         : "acme",
                            htmlAttributes : {
                                "data-density"    : "compact",
                                "DATA-Zone"       : "eu",
                                "onclick"         : "alert(1)",
                                "data-theme"      : "light",
                                "data-mode-key"   : "x",
                                "data-login-test" : "x",
                                "data-bad name"   : "x",
                                "data-complex"    : { a: 1 }
                            }
                        } );
                        // arraySort() in place: the member sort() returns a boolean on Adobe CF.
                        var kept = structKeyArray( t.htmlAttributes );
                        arraySort( kept, "text" );
                        expect( kept ).toBe( [ "data-density", "data-zone" ] );
                    } );

                } );

            } );

            describe( "getPaletteNames()", function() {

                it( "lists the palettes in the built Vite manifest", function() {
                    var names = model.getPaletteNames();
                    expect( names ).toBeArray();
                    expect( names ).toInclude( "emerald" );
                    expect( names ).notToInclude( "violet" );
                    // Sorted, and only names, never paths.
                    for ( var name in names ) {
                        expect( name ).toMatch( "^[a-z][a-z0-9-]*$" );
                    }
                } );

            } );

            describe( "forRequest()", function() {

                it( "points the boot script at the module root with a content hash", function() {
                    var mockEvent = createStub();
                    mockEvent.$( "setLayout" );
                    mockEvent.$( "setHTTPHeader" );
                    mockEvent.$( "getModuleRoot", "/modules/cblogin" );
                    var prc = {};

                    prc.theme = model.forRequest( mockEvent, prc );

                    expect( prc.theme.bootScriptUrl ).toMatch( "^/modules/cblogin/includes/boot/mode-boot\.js\?v=[0-9a-f]{10}$" );
                    expect( prc.theme ).toHaveKey( "version" );
                } );

                it( "publishes the provider's theme when one is configured", function() {
                    var provider = getInstance( "MockThemeProvider@cblogin" ).reset();
                    var s = duplicate( model.$getProperty( "settings" ) );
                    s.themeProvider = "MockThemeProvider@cblogin";
                    model.$property( "settings", "variables", s );

                    var mockEvent = createStub();
                    mockEvent.$( "setLayout" );
                    mockEvent.$( "setHTTPHeader" );
                    mockEvent.$( "getModuleRoot", "/modules/cblogin" );
                    var prc = {};

                    prc.theme = model.forRequest( mockEvent, prc );
                    // Widgets.cfc runs a second event: the provider is asked once per request.
                    prc.theme = model.forRequest( mockEvent, prc );

                    expect( prc.theme.provider ).toBeTrue();
                    expect( prc.theme.prefix ).toBe( "acme" );
                    expect( provider.getCalls() ).toBe( 1 );
                } );

                it( "hashes the boot script once per singleton", function() {
                    expect( model.getBootScriptHash() ).toBe( model.getBootScriptHash() );
                    expect( len( model.getBootScriptHash() ) ).toBe( 10 );
                } );

            } );

        } );

    }

}
