/**
 * ILoginThemeProvider
 *
 * Lets a host app hand the login layout its own look, so the login screens match the
 * host's UI exactly. A host selects one with the top-level `themeProvider` setting (a
 * WireBox name). When the setting is empty, the module renders its standalone Nocturne
 * look.
 *
 * The provider is expected to be Nocturne-based too (the module's views use Nocturne's
 * markup). It renders that markup under its OWN class prefix and brings the CSS for it.
 * CaffeineCMS is the reference provider: prefix "cms", its kit build and skin in
 * `headMarkup`.
 *
 * A broken provider never locks anyone out: if it cannot be resolved, throws, returns
 * something other than a struct, returns an empty struct, or returns no valid `prefix`,
 * the module logs the problem once and renders the standalone look.
 */
interface {

    /**
     * getLoginTheme
     *
     * The theme the login layout should render for this request. Every key is optional
     * except `prefix`. The module validates each value and ignores keys it does not know.
     *
     *   prefix         Class prefix the provider's CSS styles, e.g. "cms". REQUIRED.
     *                  Lowercase letters and digits only, starting with a letter
     *                  (^[a-z][a-z0-9]*$): the Nocturne build rejects anything else.
     *   name           Stamped as <html data-theme-name>, e.g. "nocturne". A skin can scope
     *                  its rules on it. Pattern ^[a-z][a-z0-9-]*$. Default: the prefix.
     *   modes          Supported colour modes, space separated, first preferred:
     *                  "dark light", "light dark", "dark" or "light". Default "light dark".
     *   defaultMode    auto, light or dark: the mode before the visitor chooses. Default auto.
     *   initialMode    The concrete mode the server prints in <html data-theme> (light or
     *                  dark, one of `modes`). The boot script corrects it before paint.
     *                  Default: the first of `modes`.
     *   allowUserMode  Boolean. Whether a choice saved in localStorage applies. Default false.
     *   modeStorageKey localStorage key holding that choice, e.g. "cms-mode". Pattern
     *                  ^[a-z0-9_-]*$. Default "" (no storage).
     *   legacyModeKey  An older key the boot script migrates once, e.g. "cms-theme".
     *   headMarkup     TRUSTED raw HTML printed in <head> after the module CSS: the
     *                  provider's stylesheets, palette, skin and accent style. It is printed
     *                  as-is, so build it only from the host's own code, never from user input.
     *   htmlAttributes Struct of extra <html> attributes, e.g. { "data-density": "compact" }.
     *                  Keys must match ^data-[a-z0-9-]+$ and hold simple values (encoded on
     *                  output). data-theme*, data-mode-* and data-login-* are reserved.
     *   logo           URL of a logo for the brand area. Default: settings.styling.logo.
     *   shipModuleCss  Boolean. False skips the module's own stylesheet (login.scss: page
     *                  frame, brand, meta). That CSS reads the kit's --ntn-* tokens, with
     *                  fallbacks, so a Nocturne provider normally leaves it on. Default true.
     *
     * Return an empty struct to use the module's standalone look for this request.
     *
     * @event The current request context.
     */
    struct function getLoginTheme( required any event );

}
