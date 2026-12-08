/*
 * mode-boot.js: paints the right colour mode (light or dark) before the first paint.
 *
 * layouts/Main.cfm loads this file as a classic, blocking <script src> at the top of
 * <head>, before any stylesheet, so the page never flashes the wrong mode. It is a
 * plain file served by the module (not a Vite entry), so a host's Content-Security-
 * Policy needs only script-src 'self' for it. No inline script, no nonce.
 *
 * Everything it needs comes from attributes the server prints on <html>:
 *
 *   data-theme            the mode the server picked (always concrete: light | dark)
 *   data-theme-modes      the modes the theme supports, space separated ("dark light")
 *   data-theme-default    auto | light | dark, used when the visitor saved nothing
 *   data-theme-user       "on" lets a saved choice win; "off" ignores storage
 *   data-mode-key         localStorage key holding the saved choice ("" = no storage)
 *   data-mode-legacy-key  older key to migrate once ("" = none); "system" means auto
 *
 * "auto" follows the operating system. While the visitor is on auto and the theme
 * supports both modes, a listener follows OS changes live without a reload.
 *
 * Any failure leaves the server's data-theme in place, so the page still renders in
 * a supported mode. Hand-written ES5 so every browser that can log in can run it.
 * resources/js/test/modeBoot.test.js runs this file's real text.
 */
(function (win, doc) {
    var root = doc.documentElement;
    var MODES = { auto: true, light: true, dark: true };

    function attr(name, fallback) {
        var value = root.getAttribute(name);
        return value === null ? fallback : value;
    }

    function supportedModes() {
        var list = attr('data-theme-modes', 'dark light').split(/\s+/);
        var modes = [];
        for (var i = 0; i < list.length; i++) {
            if (list[i] === 'light' || list[i] === 'dark') modes.push(list[i]);
        }
        return modes.length ? modes : ['dark', 'light'];
    }

    // The visitor's preference: a saved choice when allowed, else the default.
    function preference() {
        var pref = null;
        var key = attr('data-mode-key', '');
        if (key && attr('data-theme-user', 'on') !== 'off') {
            try {
                pref = win.localStorage.getItem(key);
                var legacyKey = attr('data-mode-legacy-key', '');
                if (!pref && legacyKey) {
                    var legacy = win.localStorage.getItem(legacyKey);
                    if (legacy) {
                        pref = legacy === 'system' ? 'auto' : legacy;
                        if (MODES[pref] === true) win.localStorage.setItem(key, pref);
                        win.localStorage.removeItem(legacyKey);
                    }
                }
            } catch (e) {
                // Storage blocked (private mode, disabled cookies): use the default.
                pref = null;
            }
        }
        if (MODES[pref] !== true) pref = attr('data-theme-default', 'auto');
        return pref;
    }

    // A concrete mode the theme supports.
    function resolve(pref, modes, prefersLight) {
        var mode = pref === 'auto' ? (prefersLight ? 'light' : 'dark') : pref;
        for (var i = 0; i < modes.length; i++) {
            if (modes[i] === mode) return mode;
        }
        return modes[0];
    }

    var query = null;
    var pref;

    try {
        pref = preference();
        // Only "auto" needs the OS preference, so a fixed choice paints even where
        // matchMedia is missing. With auto and no matchMedia, the server's mode stays.
        if (pref === 'auto') query = win.matchMedia('(prefers-color-scheme: light)');
        root.setAttribute('data-theme', resolve(pref, supportedModes(), query !== null && query.matches));
    } catch (e) {
        return;
    }

    // Follow the OS live, but only for a visitor on auto with both modes available.
    // Separate from the paint above so a missing listener API can never block it.
    // The window flag stops a second copy of this script adding a second listener.
    try {
        if (pref !== 'auto' || supportedModes().length < 2 || win.__loginModeBoot) return;
        win.__loginModeBoot = true;

        var follow = function () {
            // Re-read the preference: host JS may have saved a fixed mode since boot.
            if (preference() === 'auto') {
                root.setAttribute('data-theme', resolve('auto', supportedModes(), query.matches));
            }
        };
        if (typeof query.addEventListener === 'function') {
            query.addEventListener('change', follow);
        } else if (typeof query.addListener === 'function') {
            query.addListener(follow);
        }
    } catch (e) {}
})(window, document);
