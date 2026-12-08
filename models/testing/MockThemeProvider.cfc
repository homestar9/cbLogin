/**
 * MockThemeProvider
 *
 * Test implementation of `cblogin.interfaces.ILoginThemeProvider`. Returns a provider
 * theme with the prefix "acme" by default. Specs change what it returns with
 * `setTheme()`, or make it throw with `setThrows()`.
 *
 * Auto-mapped via the `login` module namespace as `MockThemeProvider@cblogin`.
 */
component
    implements="cblogin.interfaces.ILoginThemeProvider"
    singleton
    accessors="true"
{

    /**
     * The struct `getLoginTheme()` returns.
     */
    property name="theme" type="struct";

    /**
     * When true, `getLoginTheme()` throws instead of returning.
     */
    property name="throws" type="boolean" default="false";

    /**
     * Counts `getLoginTheme()` calls so specs can prove the memo works.
     */
    property name="calls" type="numeric" default="0";

    /**
     * init
     *
     * Initializes the mock with the default "acme" theme.
     */
    function init() {
        reset();
        return this;
    }

    /**
     * reset
     *
     * Restores the default theme, stops throwing and clears the call count.
     */
    function reset() {
        variables.theme = defaultTheme();
        variables.throws = false;
        variables.calls = 0;
        return this;
    }

    /**
     * defaultTheme
     *
     * The theme a well-behaved Nocturne provider returns.
     */
    struct function defaultTheme() {
        return {
            "prefix"         : "acme",
            "name"           : "acme-theme",
            "modes"          : "dark light",
            "defaultMode"    : "auto",
            "initialMode"    : "dark",
            "allowUserMode"  : true,
            "modeStorageKey" : "acme-mode",
            "legacyModeKey"  : "acme-theme",
            "headMarkup"     : '<link rel="stylesheet" href="/acme/kit.css" data-acme-head>',
            "htmlAttributes" : { "data-density": "compact" }
        };
    }

    /**
     * getLoginTheme
     *
     * Records the call and returns the configured theme, or throws when told to.
     *
     * @event The current request context.
     */
    struct function getLoginTheme( required any event ) {
        variables.calls++;
        if ( variables.throws ) {
            throw( type = "MockThemeProvider.Failure", message = "The mock theme provider was told to fail." );
        }
        return duplicate( variables.theme );
    }

}
