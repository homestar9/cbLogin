<cfscript>
// Response security headers are NOT set here. They are resolved and sent by
// LoginService.applyLayout(), which runs from BaseHandler.aroundHandler before the action.
// This layout is replaceable (layoutParentLookup, settings.views.layout), so a header set
// here would disappear the moment a host re-skinned the module. See
// ModuleConfig.cfc's `securityHeaders` block and "Response security headers" in docs/configuration.md.

// defaults
param prc.pageTitle = "Untitled Document";
param prc.pageTitleSuffix = prc.settings.titleSuffix;
param prc.scripts = [];
param prc.styles = [];

// Module root for module-relative view includes (e.g. shared/messages.cfm).
// Pin to "cblogin": this layout can be applied to a FOREIGN module's event (e.g. CaffeineCMS's
// userVerify screens borrow it via LoginService.applyLayout), and a bare getModuleRoot() would
// resolve to the CURRENT event's module, pointing module-relative includes at the wrong module.
prc.root = event.getModuleRoot( "cblogin" );

styling = prc.settings.styling;

// The theme is resolved upstream in LoginService.resolveTheme() (called from
// LoginService.applyLayout) and published as prc.theme. This layout does no theme
// logic of its own; it only prints what prc.theme says.
theme = prc.theme;

// The class prefix for kit blocks. Every kit class in this layout and the views is
// written #p#-name (never built any other way), because that is the one form the
// PurgeCSS build can see (resources/build/loginClasses.mjs). Module blocks are always
// login-*. Views set the same variable themselves.
p = theme.prefix;

showBadge = structKeyExists( styling, "showBadge" ) && styling.showBadge;

</cfscript>

<cfoutput>

    <!doctype html>
    <!--- The boot script (includes/boot/mode-boot.js) reads these attributes and sets
          data-theme before the first paint. data-theme always starts concrete (light or
          dark): the kit renders a bare "auto" as dark. --->
    <html lang="en"
        data-theme-name="#encodeForHtmlAttribute( theme.name )#"
        data-theme="#encodeForHtmlAttribute( theme.initialMode )#"
        data-theme-modes="#encodeForHtmlAttribute( theme.modes )#"
        data-theme-default="#encodeForHtmlAttribute( theme.defaultMode )#"
        data-theme-user="#( theme.allowUserMode ? 'on' : 'off' )#"
        data-mode-key="#encodeForHtmlAttribute( theme.modeStorageKey )#"
        data-mode-legacy-key="#encodeForHtmlAttribute( theme.legacyModeKey )#"
        data-theme-prefix="#encodeForHtmlAttribute( p )#"
        <!--- A theme provider's extra data-* attributes (validated in LoginService.mergeProviderTheme). --->
        <cfloop collection="#theme.htmlAttributes#" item="attrName">
            #attrName#="#encodeForHtmlAttribute( theme.htmlAttributes[ attrName ] )#"
        </cfloop>
    >
    <head>

        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="#encodeForHtmlAttribute( theme.modes )#">

        <!---Base URL --->
        <base href="#event.getHTMLBaseURL()#" />

        <cfif prc.settings.noIndex>
            <meta name="robots" content="noindex">
        </cfif>

        <title>#prc.pageTitle##prc.pageTitleSuffix#</title>

        <!--- Colour mode, before any stylesheet so the page never flashes the wrong mode.
              A classic blocking script served by the module, so a host's CSP needs only
              script-src 'self' for it. The URL carries a content hash. --->
        <script src="#encodeForHtmlAttribute( theme.bootScriptUrl )#" data-login-mode-boot></script>

        <!--- Vite dev-server client: emits @vite/client in dev, nothing in production.
            Every mixr() call in this layout is scoped to moduleName="cblogin": the layout may render
            a FOREIGN module's event (CaffeineCMS borrows it for the email-verification screens), and
            a bare mixr() defaults to the current event's module -- which would look up the login
            module's asset entries in the WRONG module's Vite manifest and throw EntryNotFound. --->
        #mixr( moduleName = "cblogin" ).viteClient()#

        <!--- Tier 3 theming, layer 1: the Nocturne kit, its fonts and the module's own
            blocks, in one stylesheet (skipped when theme=unstyled). mixr's Vite driver
            returns module-root-relative hrefs, and tags() renders a <link> in prod and a
            dev-server <script type="module"> in dev. Our marker attribute rides on
            whichever tag is emitted. --->
        <cfif theme.shipKit>
            #mixr( moduleName = "cblogin" ).tags( "resources/scss/standalone.scss", { attributes: { "data-login-shipped-css": true } } )#

            <!--- A kit palette (styling.palette), validated against the built manifest. --->
            <cfif len( theme.paletteEntry )>
                #mixr( moduleName = "cblogin" ).tags( theme.paletteEntry, { attributes: { "data-login-palette-css": true } } )#
            </cfif>

            <!--- The brand accent (styling.accent): the kit's accent ramp, computed on the
                server by AccentPalette. Only generated hex values, never the host's string.
                Needs style-src 'unsafe-inline' in a host's CSP. --->
            <cfif len( theme.accentCss )>
                <style data-login-accent>#theme.accentCss#</style>
            </cfif>

        <cfelseif theme.provider>
            <!--- A theme provider (settings.themeProvider) brings the kit under its own
                prefix. The module adds only its own blocks (page frame, brand, meta),
                unless the provider opted out with shipModuleCss: false. --->
            <cfif theme.shipModuleCss>
                #mixr( moduleName = "cblogin" ).tags( "resources/scss/login.scss", { attributes: { "data-login-module-css": true } } )#
            </cfif>
        </cfif>

        <!--- A theme provider's own head markup: its stylesheets, palette, skin and accent.
            TRUSTED raw HTML from the host's code (ILoginThemeProvider), printed as-is. It is
            printed even under theme=unstyled, because it is the host's own choice. --->
        <cfif theme.provider>
            #theme.headMarkup#
        </cfif>

        <!--- Tier 3 theming, layer 2: host-supplied additional stylesheet --->
        <cfif len( styling.additionalStylesheet )>
            <link href="#encodeForHtmlAttribute( styling.additionalStylesheet )#" rel="stylesheet" data-login-additional-css>
        </cfif>

        <!--- Any additional stylesheets queued via prc.styles. Local paths get the module
              version as a cache buster. --->
        <cfloop array="#prc.styles#" item="styleHref">
            <cfif !isValid( "url", styleHref ) && len( theme.version )>
                <cfset styleHref &= ( find( "?", styleHref ) ? "&" : "?" ) & "v=" & theme.version>
            </cfif>
            <link href="#encodeForHtmlAttribute( styleHref )#" rel="stylesheet" />
        </cfloop>

        <!--- Tier 3 theming, layer 3: interceptor for inline overrides / extra link tags --->
        #announce( "onLoginLayoutHead" )#

        <!--- human verifier (if configured) head markup, e.g. SDK script tags --->
        <cfif structKeyExists( prc, "humanVerifier" )>
            #prc.humanVerifier.getHeadMarkup()#
        </cfif>

    </head>

    <!--- login-theme is a stable hook for hosts and tests; it paints nothing itself. --->
    <body class="login-theme">

        <!--- The backdrop layer. The module pins it behind the page (login-backdrop). The
              standalone look paints it with the kit's centred ambient glow; under a theme
              provider, the host's skin can paint it through #p#-backdrop (for CaffeineCMS,
              cms-backdrop). --->
        <cfif theme.provider>
            <div class="login-backdrop #p#-backdrop" aria-hidden="true"></div>
        <cfelse>
            <div class="login-backdrop #p#-ambient #p#-ambient--center" aria-hidden="true"></div>
        </cfif>

        <main class="login-shell">

            <cfif len( theme.logo )>
                <div class="login-brand">
                    <img src="#encodeForHtmlAttribute( theme.logo )#" alt="" class="login-brand__logo">
                </div>
            <cfelse>
                <!--- The module's own logo, one image per colour mode. Both are sent and CSS
                      shows the one matching data-theme (see login/_brand.scss), so the
                      mode toggle swaps them without a reload. --->
                <div class="login-brand" aria-hidden="true">
                    <img src="#encodeForHtmlAttribute( prc.root & '/includes/images/cblogin-logo-light.webp' )#" alt="" class="login-brand__logo login-brand__logo--light">
                    <img src="#encodeForHtmlAttribute( prc.root & '/includes/images/cblogin-logo-dark.webp' )#" alt="" class="login-brand__logo login-brand__logo--dark">
                </div>
            </cfif>

            <div class="#p#-card login-shell__card">
                #view()#
            </div>

            <cfif showBadge>
                <div class="login-meta" aria-hidden="true">
                    <svg class="login-svg login-svg--xs" viewBox="0 0 24 24" fill="none"
                        stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
                        <path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6l-8-3Z" />
                        <path d="m9 12 2 2 4-4" />
                    </svg>
                    <span>Secured by ColdBox Auth</span>
                </div>
            </cfif>

        </main>

        <!--- Per-action entry scripts queued by handlers (Vite entry keys), plus any raw
              URLs a host may have pushed. mixr's hrefs are already module-root-relative
              (dev: absolute dev-server URL), so no prefixing. There is no global script:
              the boot script in <head> owns the colour mode.
              A struct entry { src, type: "module" } is a host's ES module bundle, which a
              classic <script> cannot load (for example another module's mixr URL). --->
        <cfloop array="#prc.scripts#" item="scriptItem">
            <cfif isStruct( scriptItem )>
                <cfif scriptItem.keyExists( "src" ) AND isSimpleValue( scriptItem.src ) AND len( scriptItem.src )>
                    <cfif scriptItem.keyExists( "type" ) AND isSimpleValue( scriptItem.type ) AND scriptItem.type == "module">
                        <script type="module" src="#encodeForHtmlAttribute( scriptItem.src )#"></script>
                    <cfelse>
                        <script src="#encodeForHtmlAttribute( scriptItem.src )#"></script>
                    </cfif>
                </cfif>
            <cfelseif isValid( "url", scriptItem ) OR left( scriptItem, 1 ) == "/">
                <!--- raw URL / host-absolute path: emit as-is --->
                <script src="#encodeForHtmlAttribute( scriptItem )#"></script>
            <cfelse>
                <!--- Vite entry key: resolve through mixr --->
                <cfset scriptBundle = mixr( moduleName = "cblogin" ).bundle( scriptItem )>
                <cfloop array="#scriptBundle.preload#" item="preloadHref">
                    <link rel="modulepreload" href="#preloadHref#">
                </cfloop>
                <script type="module" src="#scriptBundle.js#"></script>
            </cfif>
        </cfloop>

    </body>
    </html>

</cfoutput>
