component extends="tests.resources.BaseIntegrationSpec" appMapping="root" {

    function beforeAll() {
        super.beforeAll();
        setup();
    }

    function run() {

        describe( "Login module theming overrides", function() {

            beforeEach( function( currentSpec ) {
                getInstance( "authenticationService@cbauth" ).logout();
                setup();
            } );

            describe( "Tier 1 (viewParentLookup)", function() {

                it( "lets a host's same-named view shadow the module view", function() {
                    // The harness ships a sentinel override at
                    // test-harness/views/modules/cblogin/errors/onMissingPage.cfm. That `views/modules/<module>/`
                    // path is exactly where ColdBox's viewParentLookup looks first when a module renders
                    // a view (see Renderer.locateModuleView). Because the login module ALSO ships its own
                    // errors/onMissingPage.cfm, the override must live there to win — a plain
                    // views/errors/onMissingPage.cfm would never be reached. Hitting an unknown action under the
                    // login module should render the host override instead of the module's own 404.
                    var event = get( 
                        route = "/login/idontexist"
                    );
                    var body = event.getRenderedContent();

                    expect( event.getStatusCode() ).toBe( "404" );
                    expect( body ).toInclude(
                        "__HOST_OVERRIDE_404__",
                        "expected host-side views/errors/onMissingPage.cfm to win via viewParentLookup"
                    );
                } );

            } );

            describe( "Tier 2 (settings.views config)", function() {

                it( "exposes prc.viewConfig with the configured view paths", function() {
                    // NOTE: use execute()/get(), never request(). On Adobe CF `request` is a
                    // reserved scope, so calling the inherited request() helper throws
                    // "request is not a function". The rest of this file uses execute().
                    var event    = execute( route = "/login/", renderResults = true );
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );

                    expect( settings ).toHaveKey( "views" );
                    expect( settings.views.mainIndex ).toBe( "main/index" );
                    expect( settings.views.mainForm ).toBe( "main/_form" );

                    var prc = event.getPrivateCollection();
                    expect( prc ).toHaveKey( "viewConfig" );
                    expect( prc.viewConfig.mainIndex ).toBe( settings.views.mainIndex );
                } );

                it( "BaseHandler.getViewConfig throws on unknown keys", function() {
                    var handler = getController().getHandlerService().getHandler(
                        getController().getHandlerService().getHandlerBean( "cblogin:main.index" ),
                        getRequestContext()
                    );
                    var helper = makePublic( handler, "getViewConfig" );
                    expect( function() {
                        helper.getViewConfig( "doesNotExist" );
                    } ).toThrow( type = "login.UnknownViewConfigKey" );
                } );

            } );

            describe( "Tier 3 (CSS layering)", function() {

                // Renders /login/ with some styling keys changed on the LIVE settings
                // struct (a shared singleton), restoring every key afterwards.
                var renderWith = function( struct styling = {} ) {
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var prior    = duplicate( settings.styling );
                    structAppend( settings.styling, arguments.styling, true );
                    try {
                        return execute( route = "/login/", renderResults = true ).getRenderedContent();
                    } finally {
                        settings.styling = prior;
                    }
                };

                it( "loads the colour-mode boot script before every stylesheet", function() {
                    var body   = renderWith();
                    var bootAt = body.findNoCase( "data-login-mode-boot" );

                    expect( bootAt ).toBeGT( 0 );
                    expect( bootAt ).toBeLT( body.findNoCase( "data-login-shipped-css" ) );
                    expect( bootAt ).toBeLT( body.findNoCase( "<link" ) );

                    // Classic and blocking: no module type, no async or defer.
                    var doc  = parseHtml( body );
                    var boot = doc.select( "script[data-login-mode-boot]" );
                    expect( boot.len() ).toBe( 1 );
                    expect( boot.first().hasAttr( "type" ) ).toBeFalse();
                    expect( boot.first().hasAttr( "async" ) ).toBeFalse();
                    expect( boot.first().hasAttr( "defer" ) ).toBeFalse();
                } );

                it( "prints the colour-mode attributes on <html>", function() {
                    var html = parseHtml( renderWith() ).select( "html" ).first();

                    expect( html.attr( "data-theme-name" ) ).toBe( "login" );
                    // Concrete, never "auto": the kit renders a bare auto as dark.
                    expect( html.attr( "data-theme" ) ).toBe( "light" );
                    expect( html.attr( "data-theme-modes" ) ).toBe( "light dark" );
                    expect( html.attr( "data-theme-default" ) ).toBe( "auto" );
                    expect( html.attr( "data-theme-user" ) ).toBe( "off" );
                    expect( html.hasAttr( "data-mode-key" ) ).toBeTrue();
                    expect( html.attr( "data-mode-key" ) ).toBe( "" );
                    expect( html.hasAttr( "data-mode-legacy-key" ) ).toBeTrue();
                    expect( html.attr( "data-theme-prefix" ) ).toBe( "login" );
                    // The 2.x Bootstrap hook is gone.
                    expect( html.hasAttr( "data-bs-theme" ) ).toBeFalse();
                } );

                it( "fixes the mode for theme 'dark'", function() {
                    var html = parseHtml( renderWith( { theme: "dark" } ) ).select( "html" ).first();

                    expect( html.attr( "data-theme" ) ).toBe( "dark" );
                    expect( html.attr( "data-theme-modes" ) ).toBe( "dark" );
                    expect( html.attr( "data-theme-default" ) ).toBe( "dark" );
                } );

                it( "serves the boot script from the module as JavaScript", function() {
                    // Not "url": that is a scope name, and BoxLang resolves it to the URL scope.
                    var bootSrc = parseHtml( renderWith() ).select( "script[data-login-mode-boot]" ).first().attr( "src" );
                    expect( bootSrc ).toMatch( "/includes/boot/mode-boot\.js\?v=[0-9a-f]{10}$" );

                    cfhttp( url = "http://127.0.0.1:#cgi.server_port##bootSrc#", method = "GET", result = "local.response", timeout = 20 );
                    expect( local.response.statusCode ).toInclude( "200" );
                    expect( local.response.mimeType ).toInclude( "javascript" );
                    // Adobe CF hands back a non-text MIME type as binary or as a Java
                    // ByteArrayOutputStream; toString() reads both, and a string as itself.
                    var content = isBinary( local.response.fileContent )
                        ? charsetEncode( local.response.fileContent, "utf-8" )
                        : local.response.fileContent.toString();
                    expect( content ).toInclude( "data-theme-modes" );
                } );

                it( "renders the shipped stylesheet by default, and no 2.x theme layer", function() {
                    var body = renderWith();

                    expect( body ).toInclude( "data-login-shipped-css" );
                    expect( body ).notToInclude( "data-login-theme-css" );
                    expect( body ).notToInclude( "data-login-palette-css" );
                    expect( body ).notToInclude( "data-login-accent" );
                } );

                it( "ships no module CSS when theme is 'unstyled', but keeps the boot script", function() {
                    var body = renderWith( { theme: "unstyled" } );

                    expect( body ).notToInclude( "data-login-shipped-css" );
                    expect( body ).notToInclude( "data-login-palette-css" );
                    expect( body ).toInclude( "data-login-mode-boot" );
                } );

                it( "treats the deprecated 'none' as the standalone look", function() {
                    expect( renderWith( { theme: "none" } ) ).toInclude( "data-login-shipped-css" );
                } );

                it( "links a palette after the shipped stylesheet", function() {
                    var body = renderWith( { palette: "emerald" } );

                    expect( body ).toInclude( "data-login-palette-css" );
                    expect( body.findNoCase( "data-login-palette-css" ) ).toBeGT( body.findNoCase( "data-login-shipped-css" ) );
                } );

                it( "ignores a palette the build did not produce", function() {
                    expect( renderWith( { palette: "violet" } ) ).notToInclude( "data-login-palette-css" );
                } );

                it( "orders kit, palette, accent, then the additional stylesheet", function() {
                    var body = renderWith( {
                        palette              : "emerald",
                        accent               : "##6f42c1",
                        additionalStylesheet : "/host/host-overrides.css"
                    } );

                    var shippedAt    = body.findNoCase( "data-login-shipped-css" );
                    var paletteAt    = body.findNoCase( "data-login-palette-css" );
                    var accentAt     = body.findNoCase( "data-login-accent" );
                    var additionalAt = body.findNoCase( "data-login-additional-css" );

                    expect( shippedAt ).toBeGT( 0 );
                    expect( paletteAt ).toBeGT( shippedAt );
                    expect( accentAt ).toBeGT( paletteAt );
                    expect( additionalAt ).toBeGT( accentAt );
                    // Read the decoded href: the URL is HTML-attribute encoded in the source.
                    expect( parseHtml( body ).select( "link[data-login-additional-css]" ).first().attr( "href" ) )
                        .toBe( "/host/host-overrides.css" );
                } );

                it( "prints the accent as the kit's ramp, never the raw setting", function() {
                    var body  = renderWith( { accent: "oklch(0.6 0.16 258)" } );
                    var style = parseHtml( body ).select( "style[data-login-accent]" );

                    expect( style.len() ).toBe( 1 );
                    expect( style.first().html() ).toInclude( "--ntn-accent-600:##" );
                    expect( style.first().html() ).notToInclude( "oklch(" );
                } );

                it( "runs onLoginLayoutHead after every module stylesheet", function() {
                    var interceptorService = getController().getInterceptorService();
                    var listener = function( event, data, buffer ) {
                        arguments.buffer.append( '<meta name="x-login-head-test">' );
                    };
                    interceptorService.listen( listener, "onLoginLayoutHead" );
                    try {
                        var body = renderWith( {
                            palette              : "emerald",
                            accent               : "##6f42c1",
                            additionalStylesheet : "/host/host-overrides.css"
                        } );
                        var headAt = body.findNoCase( "x-login-head-test" );

                        expect( headAt ).toBeGT( body.findNoCase( "data-login-additional-css" ) );
                        expect( headAt ).toBeGT( body.findNoCase( "data-login-accent" ) );
                        expect( headAt ).toBeLT( body.findNoCase( "</head>" ) );
                    } finally {
                        interceptorService.unlisten( listener, "onLoginLayoutHead" );
                    }
                } );

                it( "renders a struct prc.scripts entry as an ES module script, encoded", function() {
                    // prc.scripts is read at the end of <body>, after onLoginLayoutHead, so a
                    // head listener can queue scripts the way a host handler would.
                    var interceptorService = getController().getInterceptorService();
                    var listener = function( event, data, buffer ) {
                        // Appended through the struct: Adobe copies an array assigned to a variable.
                        var prc = arguments.event.getPrivateCollection();
                        prc.scripts.append( { "src" : "/host/setup.js?a=1&b=2", "type" : "module" } );
                        prc.scripts.append( { "src" : "/host/classic.js" } );
                        prc.scripts.append( { "src" : "", "type" : "module" } );
                        prc.scripts.append( { "type" : "module" } );
                    };
                    interceptorService.listen( listener, "onLoginLayoutHead" );
                    try {
                        var doc = parseHtml( renderWith() );

                        var moduleScript = doc.select( 'script[src="/host/setup.js?a=1&b=2"]' );
                        expect( moduleScript.len() ).toBe( 1 );
                        expect( moduleScript.first().attr( "type" ) ).toBe( "module" );

                        var classic = doc.select( 'script[src="/host/classic.js"]' );
                        expect( classic.len() ).toBe( 1 );
                        expect( classic.first().hasAttr( "type" ) ).toBeFalse();

                        // An entry without a usable src prints nothing.
                        expect( doc.select( 'script[src=""]' ).len() ).toBe( 0 );
                    } finally {
                        interceptorService.unlisten( listener, "onLoginLayoutHead" );
                    }
                } );

                it( "renders the host logo when settings.styling.logo is set", function() {
                    var img = parseHtml( renderWith( { logo: "/images/host-logo.png?a=1&b=2" } ) ).select( "img.login-brand__logo" );

                    expect( img.len() ).toBe( 1 );
                    expect( img.first().attr( "src" ) ).toBe( "/images/host-logo.png?a=1&b=2" );
                } );

                it( "encodes the logo URL so it cannot break out of the attribute", function() {
                    var logo = '/images/x.png" onerror="alert(1)';
                    var img  = parseHtml( renderWith( { logo: logo } ) ).select( "img.login-brand__logo" );

                    expect( img.len() ).toBe( 1 );
                    expect( img.first().attr( "src" ) ).toBe( logo );
                    expect( img.first().hasAttr( "onerror" ) ).toBeFalse();
                } );

                it( "renders the module's light and dark logos when no logo is set", function() {
                    var doc = parseHtml( renderWith() );

                    expect( doc.select( "img.login-brand__logo--light" ).attr( "src" ) ).toInclude( "/includes/images/cblogin-logo-light.webp" );
                    expect( doc.select( "img.login-brand__logo--dark" ).attr( "src" ) ).toInclude( "/includes/images/cblogin-logo-dark.webp" );
                } );

                it( "renders only the host logo when settings.styling.logo is set", function() {
                    var doc = parseHtml( renderWith( { logo: "/images/host-logo.png" } ) );

                    expect( doc.select( "img.login-brand__logo--light, img.login-brand__logo--dark" ).len() ).toBe( 0 );
                } );

            } );

            describe( "Theme provider (settings.themeProvider)", function() {

                // Renders /login/ with MockThemeProvider@cblogin configured, restoring the
                // setting and the mock afterwards. `configure` adjusts the mock first.
                var renderWithProvider = function( any configure ) {
                    var settings = getInstance( "coldbox:moduleSettings:cblogin" );
                    var provider = getInstance( "MockThemeProvider@cblogin" ).reset();
                    var prior    = settings.themeProvider;
                    if ( !isNull( arguments.configure ) ) {
                        arguments.configure( provider );
                    }
                    settings.themeProvider = "MockThemeProvider@cblogin";
                    try {
                        return execute( route = "/login/", renderResults = true ).getRenderedContent();
                    } finally {
                        settings.themeProvider = prior;
                        provider.reset();
                    }
                };

                it( "renders the kit markup under the provider's prefix", function() {
                    var doc = parseHtml( renderWithProvider() );

                    expect( doc.select( ".acme-card" ).len() ).toBe( 1 );
                    expect( doc.select( ".acme-field" ).len() ).toBeGTE( 2 );
                    expect( doc.select( ".acme-btn.acme-btn--primary" ).len() ).toBeGTE( 1 );
                    expect( doc.select( ".login-card" ).len() ).toBe( 0 );
                    // Module blocks keep their own names.
                    expect( doc.select( ".login-shell" ).len() ).toBe( 1 );
                    // The provider's skin paints the backdrop; the kit's ambient is standalone only.
                    expect( doc.select( ".login-backdrop.acme-backdrop" ).len() ).toBe( 1 );
                    expect( doc.select( ".acme-ambient" ).len() ).toBe( 0 );
                } );

                it( "prints the provider's colour-mode rules and attributes on <html>", function() {
                    var html = parseHtml( renderWithProvider() ).select( "html" ).first();

                    expect( html.attr( "data-theme-prefix" ) ).toBe( "acme" );
                    expect( html.attr( "data-theme-name" ) ).toBe( "acme-theme" );
                    expect( html.attr( "data-theme" ) ).toBe( "dark" );
                    expect( html.attr( "data-theme-modes" ) ).toBe( "dark light" );
                    expect( html.attr( "data-theme-user" ) ).toBe( "on" );
                    expect( html.attr( "data-mode-key" ) ).toBe( "acme-mode" );
                    expect( html.attr( "data-mode-legacy-key" ) ).toBe( "acme-theme" );
                    expect( html.attr( "data-density" ) ).toBe( "compact" );
                } );

                it( "loads the module CSS, not the kit, then the provider's head markup", function() {
                    var body = renderWithProvider();

                    expect( body ).notToInclude( "data-login-shipped-css" );
                    expect( body ).toInclude( "data-login-module-css" );
                    expect( body.findNoCase( "data-acme-head" ) ).toBeGT( body.findNoCase( "data-login-module-css" ) );
                    expect( body.findNoCase( "data-acme-head" ) ).toBeGT( body.findNoCase( "data-login-mode-boot" ) );
                } );

                it( "leaves the module CSS out when the provider opts out", function() {
                    var body = renderWithProvider( function( provider ) {
                        var theme = provider.defaultTheme();
                        theme.shipModuleCss = false;
                        provider.setTheme( theme );
                    } );

                    expect( body ).notToInclude( "data-login-module-css" );
                    expect( body ).toInclude( "data-acme-head" );
                } );

                it( "renders the standalone look when the provider throws", function() {
                    var doc = parseHtml( renderWithProvider( function( provider ) {
                        provider.setThrows( true );
                    } ) );

                    expect( doc.select( ".login-card" ).len() ).toBe( 1 );
                    expect( doc.select( "html" ).first().attr( "data-theme-prefix" ) ).toBe( "login" );
                    expect( doc.select( "[data-login-shipped-css]" ).len() ).toBe( 1 );
                } );

                it( "renders the standalone look when the provider's prefix is invalid", function() {
                    var doc = parseHtml( renderWithProvider( function( provider ) {
                        var theme = provider.defaultTheme();
                        theme.prefix = "acme-ui";
                        provider.setTheme( theme );
                    } ) );

                    expect( doc.select( ".login-card" ).len() ).toBe( 1 );
                    expect( doc.select( ".acme-card" ).len() ).toBe( 0 );
                } );

            } );

        } );

    }

}
