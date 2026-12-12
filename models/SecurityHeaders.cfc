/**
 * SecurityHeaders
 *
 * Validates `settings.securityHeaders` and puts the resulting headers on the
 * response. It renders nothing.
 *
 * Only `LoginService` injects it. Callers use `LoginService.applyLayout()` and
 * `resolveSecurityHeaders()`, which delegate here. It never calls `LoginService`.
 */
component
    hint="I validate and send the login pages' response security headers"
    singleton
{

    property name="logger" inject="logbox:logger:{this}";

    include "../udf/warnOnce.cfm";


    /**
     * resolve
     *
     * Validates `settings.securityHeaders` and returns the response headers the
     * login pages should send. Only headers with a usable value are included, so
     * an empty setting means that header is not sent at all.
     *
     * Every value is checked before it is emitted. An unrecognized
     * `frameOptions` or `referrerPolicy` value is dropped and logged rather than
     * sent, because a typo that silently disables a security header is worse
     * than a missing one you can see in the log. Each bad value is logged once
     * (`warnOnce()`), not on every page view: settings are fixed for the life of
     * the app, and this runs on every request. Values containing a carriage
     * return or line feed are dropped as well, which blocks response splitting
     * through a host's configuration.
     *
     * The module ships NO Content-Security-Policy. A CSP applies to the whole
     * page, and only the host knows which script, style and frame sources its
     * login page needs. See "Response security headers" in docs/configuration.md.
     *
     * @securityHeaders The module's settings.securityHeaders struct.
     */
    struct function resolve( required struct securityHeaders ) {

        var config = arguments.securityHeaders;

        // Fall back to the shipped defaults so a partial struct is safe.
        var csp      = config.keyExists( "contentSecurityPolicy" ) ? trim( config.contentSecurityPolicy ) : "";
        var frame    = config.keyExists( "frameOptions" )          ? trim( config.frameOptions )          : "SAMEORIGIN";
        var referrer = config.keyExists( "referrerPolicy" )        ? trim( config.referrerPolicy )        : "strict-origin";

        // Ordered so the emitted headers keep a predictable order across engines.
        var headers = structNew( "ordered" );

        // The policy is free-form, so it only gets the header-injection check.
        if ( len( csp ) && isEmittableHeaderValue( "Content-Security-Policy", csp ) ) {
            headers[ "Content-Security-Policy" ] = csp;
        }

        // ALLOW-FROM was removed from the spec, so these are the only two values
        // browsers still honor.
        if ( len( frame ) ) {
            var frameIdx = listFindNoCase( "DENY,SAMEORIGIN", frame );
            if ( frameIdx ) {
                headers[ "X-Frame-Options" ] = uCase( frame );
            } else {
                warnOnce(
                    "header:frameOptions:" & lCase( left( frame, 64 ) ),
                    "login: unknown securityHeaders.frameOptions '#frame#'; header not sent. Valid values: DENY, SAMEORIGIN."
                );
            }
        }

        if ( len( referrer ) ) {
            var validReferrer = "no-referrer,no-referrer-when-downgrade,origin,origin-when-cross-origin,same-origin,strict-origin,strict-origin-when-cross-origin,unsafe-url";
            var referrerIdx   = listFindNoCase( validReferrer, referrer );
            if ( referrerIdx ) {
                headers[ "Referrer-Policy" ] = listGetAt( validReferrer, referrerIdx );
            } else {
                warnOnce(
                    "header:referrerPolicy:" & lCase( left( referrer, 64 ) ),
                    "login: unknown securityHeaders.referrerPolicy '#referrer#'; header not sent. Valid values: #validReferrer#."
                );
            }
        }

        return headers;
    }


    /**
     * emit
     *
     * Sends each resolved header on the response.
     *
     * `setHTTPHeader()` calls the servlet response's `setHeader()`, which
     * REPLACES an existing header of the same name. `cfheader` appends instead,
     * and two `Content-Security-Policy` headers are enforced as their
     * intersection with no error reported anywhere. Replacing guarantees exactly
     * one header per name.
     *
     * The `name` and `value` arguments MUST be named. `setHTTPHeader()` takes
     * `statusCode` first and branches on whether it was passed, so a positional
     * call sets a status code instead of a header.
     *
     * `event` is declared `any` because BoxLang enforces declared types and
     * cannot resolve a bare `RequestContext` name.
     *
     * @event   The current request context.
     * @headers The resolved header name/value pairs.
     */
    void function emit( required any event, required struct headers ) {

        for ( var headerName in arguments.headers ) {
            arguments.event.setHTTPHeader(
                name  = headerName,
                value = arguments.headers[ headerName ]
            );
        }

    }


    /**
     * isEmittableHeaderValue
     *
     * Returns false when a configured header value contains a carriage return or
     * line feed. Those characters would end the header early and let the rest of
     * the value be read as additional headers or as response body, which is
     * response splitting. Module settings can come from an environment variable,
     * so the value is checked rather than trusted.
     *
     * @name  The header name, used only for the warning.
     * @value The configured value.
     */
    private boolean function isEmittableHeaderValue( required string name, required string value ) {

        if ( findOneOf( chr( 13 ) & chr( 10 ), arguments.value ) ) {
            // Keyed by the header name only, so a CR or LF never lands in a memo key.
            warnOnce(
                "header:crlf:" & arguments.name,
                "login: securityHeaders value for '#arguments.name#' contains a line break; header not sent."
            );
            return false;
        }

        return true;
    }

}
