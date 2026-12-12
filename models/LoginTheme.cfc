/**
 * LoginTheme
 *
 * Decides how the login pages look: the colour mode, the kit palette, the
 * accent ramp, the class prefix and the host's theme provider. It is the one
 * place that validates `settings.styling` and shapes `prc.theme`, and it
 * renders nothing: `layouts/Main.cfm` prints what it decides.
 *
 * Only `LoginService` injects it. Callers use `LoginService.applyLayout()`,
 * `resolveTheme()` and the other theme methods there, which delegate here.
 * It never calls `LoginService`.
 */
component
    hint="I resolve the login pages' theme: colour mode, palette, accent, prefix and the host's theme provider"
    singleton
{

    property name="settings" inject="coldbox:modulesettings:cblogin";
    property name="wirebox" inject="wirebox";
    property name="logger" inject="logbox:logger:{this}";
    property name="accentPalette" inject="AccentPalette@cblogin";
    property name="moduleConfig" inject="coldbox:moduleConfig:cblogin";

    include "../udf/warnOnce.cfm";

    // Manifest keys of the kit palettes, e.g. resources/kits/nocturne/themes/emerald.css.
    variables.PALETTE_ENTRY_PATTERN = "^resources/kits/nocturne/themes/([a-z][a-z0-9-]*)\.css$";


    /**
     * forRequest
     *
     * Returns `prc.theme` for this request: `resolveTheme()` over the module's
     * `styling` settings and the host's theme provider, plus `bootScriptUrl`
     * and `version`.
     *
     * The colour-mode boot script is a plain file under includes/boot/, served by
     * the module itself (not a Vite entry), so its URL is built here. The content
     * hash in the query string changes whenever the file does, so a browser never
     * runs a stale copy. `version` busts the cache of queued prc.styles files.
     *
     * @event The current request context.
     * @prc   The private request collection (holds the provider's per-request memo).
     */
    struct function forRequest( required any event, required struct prc ) {

        var theme      = resolveTheme( settings.styling, fetchProviderTheme( arguments.event, arguments.prc ) );
        var moduleRoot = arguments.event.getModuleRoot( "cblogin" );

        theme[ "bootScriptUrl" ] = moduleRoot & "/includes/boot/mode-boot.js?v=" & getBootScriptHash();
        theme[ "version" ]       = moduleConfig.keyExists( "version" ) ? moduleConfig.version : "";

        return theme;
    }


    /**
     * resolveTheme
     *
     * Validates `settings.styling` and returns everything the login layout needs
     * to render the standalone look: the class prefix, the colour-mode rules the
     * boot script reads, which stylesheets to load, and the accent CSS. It is the
     * single source of truth for the valid `theme` and `palette` values.
     *
     * Deprecated and unknown values are mapped and logged ONCE per value for the
     * life of the app (see `warnOnce()`), not on every request.
     *
     * Returned struct (3.0):
     *   provider       - False here; true once a theme provider supplied the theme.
     *   prefix         - Class prefix for kit blocks in the views ("login").
     *   name           - Stamped as `<html data-theme-name>` ("login").
     *   mode           - `styling.theme` after deprecations: auto, light, dark or unstyled.
     *   modes          - Modes the page supports, space separated, first preferred.
     *   defaultMode    - auto, light or dark: what the boot script uses with no saved choice.
     *   initialMode    - The concrete mode the server prints in `<html data-theme>`.
     *   allowUserMode  - Whether a saved choice applies (false: these pages have no picker).
     *   modeStorageKey - localStorage key the boot script reads ("" = none).
     *   legacyModeKey  - Older key the boot script migrates once ("" = none).
     *   shipKit        - Whether to load the kit + module stylesheet (standalone.scss).
     *   shipModuleCss  - Whether the module's own blocks ship (always with the kit here).
     *   palette        - A valid kit palette name, or "".
     *   paletteEntry   - That palette's Vite entry key, or "".
     *   accent         - The accepted accent colour as configured, or "" when it was
     *                    empty or rejected. For reference only; the layout prints accentCss.
     *   accentCss      - The accent ramp from AccentPalette, or "". Computed hex only:
     *                    the host's string never reaches the page.
     *   headMarkup     - Raw head markup from a provider ("" here).
     *   htmlAttributes - Extra `<html>` attributes from a provider ({} here).
     *   logo           - Logo URL for the brand area ("" = the module's own light and dark logos).
     *
     * With a provider theme (see `ILoginThemeProvider`), the result is passed through
     * `mergeProviderTheme()`, which validates the provider's values over these.
     *
     * The 2.x keys (key, bodyClass, bsColorMode, shipStructural, shipTheme) were
     * removed in 3.0 with the Bootstrap layout.
     *
     * @styling       The module's settings.styling struct.
     * @providerTheme What the configured theme provider returned for this request
     *                ({} = none, or it failed; see `fetchProviderTheme()`).
     */
    struct function resolveTheme( required struct styling, struct providerTheme = {} ) {

        var requested = arguments.styling.keyExists( "theme" ) ? trim( arguments.styling.theme ) : "auto";
        var mode      = resolveThemeMode( requested );
        var shipCss   = ( mode != "unstyled" );

        var palette = "";
        if ( shipCss && arguments.styling.keyExists( "palette" ) ) {
            palette = resolvePalette( arguments.styling.palette );
        }

        var accentCss = "";
        var seed      = arguments.styling.keyExists( "accent" ) ? trim( arguments.styling.accent ) : "";
        if ( shipCss && len( seed ) ) {
            accentCss = accentPalette.tokensFor( seed );
            if ( !len( accentCss ) ) {
                warnOnce(
                    "accent:" & lCase( seed ),
                    "login: styling.accent '#left( seed, 64 )#' is not a ##rgb, ##rrggbb or oklch() colour, so it is ignored. "
                    & "3.0 builds the kit's accent ramp from the colour and needs one of those forms."
                );
            }
        }

        var theme = {
            "provider"       : false,
            "prefix"         : "login",
            "name"           : "login",
            "mode"           : mode,
            "modes"          : ( mode == "light" ? "light" : mode == "dark" ? "dark" : "light dark" ),
            "defaultMode"    : ( listFind( "light,dark", mode ) ? mode : "auto" ),
            // `auto` paints light until the boot script reads the OS, so a visitor
            // without JavaScript gets light.
            "initialMode"    : ( mode == "dark" ? "dark" : "light" ),
            "allowUserMode"  : false,
            "modeStorageKey" : "",
            "legacyModeKey"  : "",
            "shipKit"        : shipCss,
            "shipModuleCss"  : shipCss,
            "palette"        : palette,
            "paletteEntry"   : ( len( palette ) ? "resources/kits/nocturne/themes/#palette#.css" : "" ),
            "accent"         : ( len( accentCss ) ? seed : "" ),
            "accentCss"      : accentCss,
            "headMarkup"     : "",
            "htmlAttributes" : {},
            "logo"           : ( arguments.styling.keyExists( "logo" ) ? trim( arguments.styling.logo ) : "" )
        };

        if ( !structIsEmpty( arguments.providerTheme ) ) {
            return mergeProviderTheme( theme, arguments.providerTheme );
        }
        return theme;
    }


    /**
     * fetchProviderTheme
     *
     * Asks the configured theme provider (`settings.themeProvider`) for this request's
     * theme. Soft-fails like `rememberMeService`: a provider that cannot be resolved,
     * throws, or returns something other than a struct is logged once and treated as
     * absent, so the login page renders its standalone look instead of an error. A
     * broken provider must never lock users out.
     *
     * The answer is kept in `prc._loginProviderTheme` for the rest of the request:
     * `handlers/Widgets.cfc` runs another event, so `applyLayout()` can run twice.
     *
     * @event The current request context.
     * @prc   The private request collection (holds the per-request memo).
     */
    struct function fetchProviderTheme( required any event, required struct prc ) {

        if ( !len( settings.themeProvider ) ) {
            return {};
        }
        if ( structKeyExists( arguments.prc, "_loginProviderTheme" ) ) {
            return arguments.prc._loginProviderTheme;
        }

        var result = {};
        try {
            var answer = wirebox.getInstance( settings.themeProvider ).getLoginTheme( arguments.event );
            if ( !isNull( answer ) && isStruct( answer ) ) {
                result = answer;
            } else {
                warnOnce(
                    "provider:notstruct",
                    "login: theme provider '#settings.themeProvider#' did not return a struct; using the standalone look.",
                    "error"
                );
            }
        } catch ( any e ) {
            warnOnce(
                "provider:" & e.type & ":" & e.message,
                "login: theme provider '#settings.themeProvider#' failed (#e.type#: #e.message#); using the standalone look.",
                "error"
            );
        }

        arguments.prc._loginProviderTheme = result;
        return result;
    }


    /**
     * mergeProviderTheme
     *
     * Validates a theme provider's answer and lays it over the standalone theme. Every
     * value is checked; an invalid one keeps the standalone value (or the documented
     * default), and unknown keys are ignored. Without a valid `prefix` the provider is
     * ignored entirely and the standalone theme comes back unchanged (logged once).
     *
     * Under a provider the module ships no kit, palette or accent of its own: the
     * provider's `headMarkup` brings them. `unstyled` still drops the module CSS, but
     * `headMarkup` is printed anyway, because it is the host's own choice.
     *
     * @theme    The standalone theme from `resolveTheme()`.
     * @provider What the provider returned.
     */
    struct function mergeProviderTheme( required struct theme, required struct provider ) {

        var p = arguments.provider;

        var prefix = p.keyExists( "prefix" ) && isSimpleValue( p.prefix ) ? trim( p.prefix ) : "";
        if ( !reFind( "^[a-z][a-z0-9]*$", prefix ) ) {
            warnOnce(
                "provider:prefix:" & left( prefix, 64 ),
                "login: theme provider '#settings.themeProvider#' returned no valid prefix ('#left( prefix, 64 )#'); "
                & "it must be lowercase letters and digits, starting with a letter. Using the standalone look.",
                "error"
            );
            return arguments.theme;
        }

        var merged = duplicate( arguments.theme );
        merged[ "provider" ] = true;
        merged[ "prefix" ]   = prefix;
        merged[ "name" ]     = providerValue( p, "name", "^[a-z][a-z0-9-]*$", prefix );

        // Modes: light and/or dark, in the provider's order, no repeats.
        var modes = [];
        if ( p.keyExists( "modes" ) && isSimpleValue( p.modes ) ) {
            for ( var m in listToArray( lCase( p.modes ), " " ) ) {
                if ( listFind( "light,dark", m ) && !arrayFind( modes, m ) ) {
                    modes.append( m );
                }
            }
        }
        if ( !arrayLen( modes ) ) {
            modes = [ "light", "dark" ];
        }
        merged[ "modes" ]       = arrayToList( modes, " " );
        merged[ "defaultMode" ] = providerValue( p, "defaultMode", "^(auto|light|dark)$", "auto" );
        var initial             = providerValue( p, "initialMode", "^(light|dark)$", "" );
        merged[ "initialMode" ] = arrayFind( modes, initial ) ? initial : modes[ 1 ];

        merged[ "allowUserMode" ]  = p.keyExists( "allowUserMode" ) && isBoolean( p.allowUserMode ) && p.allowUserMode;
        merged[ "modeStorageKey" ] = providerValue( p, "modeStorageKey", "^[a-z0-9_-]*$", "" );
        merged[ "legacyModeKey" ]  = providerValue( p, "legacyModeKey", "^[a-z0-9_-]*$", "" );

        // Trusted: built by the host's own code (see ILoginThemeProvider).
        merged[ "headMarkup" ] = p.keyExists( "headMarkup" ) && isSimpleValue( p.headMarkup ) ? p.headMarkup : "";

        // Extra <html> attributes: data-* only, simple values, nothing the module owns.
        // Sorted, so the markup is the same on every engine.
        var attributes = structNew( "ordered" );
        if ( p.keyExists( "htmlAttributes" ) && isStruct( p.htmlAttributes ) ) {
            var names = structKeyArray( p.htmlAttributes );
            arraySort( names, "textnocase" );
            for ( var attrName in names ) {
                var key = lCase( attrName );
                if ( reFind( "^data-[a-z0-9-]+$", key )
                    && !reFind( "^data-(theme|mode-|login-)", key )
                    && isSimpleValue( p.htmlAttributes[ attrName ] ) ) {
                    attributes[ key ] = p.htmlAttributes[ attrName ];
                }
            }
        }
        merged[ "htmlAttributes" ] = attributes;

        if ( p.keyExists( "logo" ) && isSimpleValue( p.logo ) && len( trim( p.logo ) ) ) {
            merged[ "logo" ] = trim( p.logo );
        }

        // The provider brings the kit, palette and accent; the module only adds its own blocks.
        var shipModuleCss = !( p.keyExists( "shipModuleCss" ) && isBoolean( p.shipModuleCss ) && !p.shipModuleCss );
        merged[ "shipKit" ]       = false;
        merged[ "shipModuleCss" ] = shipModuleCss && arguments.theme.mode != "unstyled";
        merged[ "palette" ]       = "";
        merged[ "paletteEntry" ]  = "";
        merged[ "accentCss" ]     = "";

        return merged;
    }


    /**
     * providerValue
     *
     * One simple value from a provider theme when it matches the pattern, else the
     * fallback.
     *
     * @provider The provider's struct.
     * @key      The key to read.
     * @pattern  A regex the value must match (case-sensitive).
     * @fallback What to use when the key is missing or invalid.
     */
    private string function providerValue( required struct provider, required string key, required string pattern, required string fallback ) {
        if ( arguments.provider.keyExists( arguments.key ) && isSimpleValue( arguments.provider[ arguments.key ] ) ) {
            var value = trim( arguments.provider[ arguments.key ] );
            if ( reFind( arguments.pattern, value ) ) {
                return value;
            }
        }
        return arguments.fallback;
    }


    /**
     * resolveThemeMode
     *
     * Maps a `styling.theme` value to a 3.0 mode: auto, light, dark or unstyled.
     * Deprecated 2.x values map to their nearest 3.0 value, and they and unknown
     * values are logged once each.
     *
     * @requested The configured theme value (any casing).
     */
    private string function resolveThemeMode( required string requested ) {

        var value = lCase( arguments.requested );

        if ( listFind( "auto,light,dark,unstyled", value ) ) {
            return value;
        }

        if ( listFind( "simpleauto,simplelight,simpledark", value ) ) {
            var mapped = replace( value, "simple", "" );
            warnOnce(
                "theme:" & value,
                "login: styling.theme '#arguments.requested#' is deprecated in 3.0; using '#mapped#'. "
                & "The glass and flat looks were replaced by the Nocturne kit."
            );
            return mapped;
        }

        if ( value == "none" ) {
            warnOnce(
                "theme:none",
                "login: styling.theme 'none' is deprecated in 3.0; using 'auto'. The --login-* colour tokens it relied on no longer exist. "
                & "Restyle with styling.additionalStylesheet over the kit's --ntn-* tokens, or use 'unstyled' to ship no module CSS."
            );
            return "auto";
        }

        warnOnce(
            "theme:" & value,
            "login: unknown styling.theme '#left( arguments.requested, 64 )#'; falling back to 'auto'. Valid values: auto, light, dark, unstyled."
        );
        return "auto";
    }


    /**
     * resolvePalette
     *
     * Returns the palette name when it is one the build produced, else "" (with
     * a warning logged once). Checking against the built manifest, rather than a
     * hard-coded list, means a palette the layout asks mixr for always exists, so
     * a kit upgrade can never turn a setting into an `EntryNotFound` error.
     *
     * @requested The configured palette name.
     */
    private string function resolvePalette( required string requested ) {

        var value = lCase( trim( arguments.requested ) );
        if ( !len( value ) ) {
            return "";
        }

        var valid = getPaletteNames();
        if ( arrayFind( valid, value ) ) {
            return value;
        }

        warnOnce(
            "palette:" & value,
            "login: unknown styling.palette '#left( arguments.requested, 64 )#'; using the kit's default accent. "
            & "Valid values: #( arrayLen( valid ) ? arrayToList( valid, ', ' ) : '(none built)' )#."
        );
        return "";
    }


    /**
     * getPaletteNames
     *
     * The kit palettes present in `includes/vite-manifest.json`, read once and
     * kept for the life of the singleton. An unreadable manifest yields an
     * empty list (and one logged error), so every palette setting is ignored
     * rather than breaking the page.
     */
    array function getPaletteNames() {

        if ( structKeyExists( variables, "paletteNames" ) ) {
            return variables.paletteNames;
        }

        var names = [];
        try {
            var manifest = deserializeJSON( fileRead( moduleConfig.path & "/includes/vite-manifest.json" ) );
            for ( var entry in manifest ) {
                if ( reFind( variables.PALETTE_ENTRY_PATTERN, entry ) ) {
                    names.append( reReplace( entry, variables.PALETTE_ENTRY_PATTERN, "\1" ) );
                }
            }
            arraySort( names, "text" );
        } catch ( any e ) {
            warnOnce( "manifest", "login: could not read the Vite manifest to list the kit palettes (#e.message#); styling.palette is ignored.", "error" );
        }

        variables.paletteNames = names;
        return names;
    }


    /**
     * getBootScriptHash
     *
     * A short hash of `includes/boot/mode-boot.js`, read once and kept for the
     * life of the singleton. Used to cache-bust the boot script URL. Falls back
     * to the module version if the file cannot be read.
     */
    string function getBootScriptHash() {

        if ( !structKeyExists( variables, "bootScriptHash" ) ) {
            try {
                variables.bootScriptHash = left( lCase( hash( fileRead( moduleConfig.path & "/includes/boot/mode-boot.js" ), "MD5" ) ), 10 );
            } catch ( any e ) {
                variables.bootScriptHash = moduleConfig.keyExists( "version" ) ? moduleConfig.version : "0";
            }
        }
        return variables.bootScriptHash;
    }

}
