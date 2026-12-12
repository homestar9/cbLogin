<cfscript>
/**
 * warnOnce
 *
 * Logs a configuration problem the first time it is seen and stays quiet
 * after that. Settings are fixed for the life of the app, but some are read
 * on every request (theme, security headers, SSO buttons), so without this
 * one bad value would write the same line on every page view.
 *
 * Include this file in a singleton that injects `logger`. The function runs
 * in that component's `variables`, so each component keeps its own memo (for
 * the life of the app, until a reinit) and logs under its own LogBox category.
 *
 * @key     Identifies the problem; the same key logs only once per component.
 * @message The log message.
 * @level   "warn" (default) or "error".
 */
private void function warnOnce( required string key, required string message, string level = "warn" ) {

    if ( !structKeyExists( variables, "warnedOnce" ) ) {
        variables.warnedOnce = {};
    }
    if ( variables.warnedOnce.keyExists( arguments.key ) ) {
        return;
    }
    variables.warnedOnce[ arguments.key ] = true;

    if ( arguments.level == "error" ) {
        variables.logger.error( arguments.message );
    } else {
        variables.logger.warn( arguments.message );
    }
}
</cfscript>
