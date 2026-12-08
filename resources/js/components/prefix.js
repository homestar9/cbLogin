'use strict'

// The class prefix the page was rendered with. The layout prints it on
// <html data-theme-prefix>: "login" standalone, the host's own prefix under a theme
// provider (for example "cms"). The default covers a page with no such attribute,
// such as the login form embedded by handlers/Widgets.cfc in a host page.
const prefix = document.documentElement.dataset.themePrefix || 'login';

/**
 * cls
 *
 * The prefixed name of a kit class: cls( "field" ) is "login-field" standalone.
 *
 * Every prefixed class in the module's JavaScript goes through this function, called
 * with a literal string. The PurgeCSS build reads `cls( "field" )` in the source and
 * keeps the CSS for `login-field`; it cannot follow a class built any other way, so
 * resources/build/loginClasses.mjs fails the build on template strings and "-"
 * concatenation everywhere except this one file.
 *
 * @param {string} name The unprefixed class, e.g. "progress--danger".
 * @returns {string} The prefixed class.
 */
function cls( name ) {
    return prefix + "-" + name;
}

export { prefix, cls };
