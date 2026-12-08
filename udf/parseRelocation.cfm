<cfscript>
/**
 * parseRelocation
 *
 * Builds arguments for `relocate()` from a URL, URI, or event name.
 *
 * Check for a leading slash before calling `isValid( "url", ... )`. CFML
 * engines classify root-relative paths differently, so reversing these checks
 * can reject a valid URI. `LoginService.resolveRedirectTarget()` follows the
 * same order.
 *
 * @input The destination to evaluate.
 */
function parseRelocation( required string value ) {

    if ( left( arguments.value, 1 ) == "/" ) {
        return { uri = arguments.value };
    } else if ( isValid( "url", arguments.value ) ) {
        return { url = arguments.value };
    }

    return { event = arguments.value }

}
</cfscript>
