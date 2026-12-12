/**
 * DeviceVerification
 *
 * The parts of device verification that do not depend on a pending login: the
 * known-device cookie, the host's `IDeviceStore`, sign-in codes, the per-user
 * send cap and the boot check. `LoginService` owns the pending login and the
 * code email, and calls in here. This component never calls `LoginService`, so
 * the two singletons never need each other.
 *
 * It is a device check, not two-factor login: an emailed code is not a second
 * factor (NIST 800-63B). Never call it "two-factor" in text a person reads.
 */
component
    hint="I manage known devices, sign-in codes and the device store for device verification"
    singleton
{

    property name="settings" inject="coldbox:modulesettings:cblogin";
    property name="wirebox" inject="wirebox";
    property name="logger" inject="logbox:logger:{this}";

    // The default cookie name, used when `deviceVerification.cookieName` is not a valid name.
    variables.DEFAULT_COOKIE_NAME = "cblogin_device";

    // The shape of a token this module made: 256 bits as lowercase hex (see newToken()).
    // Anything else in the cookie is ignored without asking the store.
    variables.TOKEN_PATTERN = "^[a-f0-9]{64}$";

    // The send cap's window, in seconds (`deviceVerification.maxCodesPerHour`).
    variables.SEND_WINDOW_SECONDS = 3600;


    /**
     * init
     *
     * Creates the random number source used for sign-in codes.
     */
    function init() {
        variables.secureRandom = createObject( "java", "java.security.SecureRandom" ).init();
        return this;
    }


    /**
     * isEnabled
     *
     * Returns true when `deviceVerification.enabled` is true.
     */
    boolean function isEnabled() {
        return settings.deviceVerification.keyExists( "enabled" ) &&
            isBoolean( settings.deviceVerification.enabled ) &&
            settings.deviceVerification.enabled;
    }


    /**
     * getStore
     *
     * Returns the host's `IDeviceStore`, named in `deviceVerification.store`.
     * Throws `login.MissingDeviceStore` when the setting is empty or WireBox
     * cannot build it. A typo must not quietly turn the feature off.
     */
    any function getStore() {

        var name = trim( settings.deviceVerification.store );

        if ( !len( name ) ) {
            throwMissingStore( "`moduleSettings.cblogin.deviceVerification.store` is empty." );
        }

        try {
            return wirebox.getInstance( name );
        } catch ( any e ) {
            throwMissingStore( "WireBox could not build '#name#': #e.type# - #e.message#" );
        }

    }


    /**
     * isKnownDevice
     *
     * Returns true when this browser's known-device cookie is stored for this
     * user. A missing or malformed cookie is unknown without asking the store.
     * A store that throws is logged and answers unknown, so the user is asked
     * for a code instead of being let through.
     *
     * @user The user who is signing in.
     */
    boolean function isKnownDevice( required any user ) {

        var token = readCookieToken();

        if ( !len( token ) ) {
            return false;
        }

        var store = getStore();

        try {
            var known = store.isKnown( arguments.user.getId(), hashToken( token ) );
            return ( !isNull( known ) && isBoolean( known ) && known ) ? true : false;
        } catch ( any e ) {
            logger.error(
                "login: the device store '#settings.deviceVerification.store#' failed in isKnown(); the device is treated as new. Cause: #e.type# - #e.message#",
                e
            );
            return false;
        }

    }


    /**
     * allowSend
     *
     * Records a code send with the store and returns whether it is within
     * `deviceVerification.maxCodesPerHour` for this user. A store that throws is
     * logged and the send is allowed: the code still has to be typed, and a
     * broken store must not lock every user out.
     *
     * @user The user the code is for.
     */
    boolean function allowSend( required any user ) {

        var store = getStore();

        try {
            var count = store.recordCodeSent( arguments.user.getId(), variables.SEND_WINDOW_SECONDS );
            if ( isNull( count ) || !isNumeric( count ) ) {
                logger.error( "login: the device store '#settings.deviceVerification.store#' did not return a number from recordCodeSent(); the code is sent without a cap." );
                return true;
            }
            return count <= settings.deviceVerification.maxCodesPerHour;
        } catch ( any e ) {
            logger.error(
                "login: the device store '#settings.deviceVerification.store#' failed in recordCodeSent(); the code is sent without a cap. Cause: #e.type# - #e.message#",
                e
            );
            return true;
        }

    }


    /**
     * newCode
     *
     * Returns a new 6-digit sign-in code and its hash: `{ code, hash }`. Only
     * the hash is kept; the code goes into the email and nowhere else.
     */
    struct function newCode() {
        var code = right( "000000" & variables.secureRandom.nextInt( 1000000 ), 6 );
        return { "code" : code, "hash" : hashSignInCode( code ) };
    }


    /**
     * hashSignInCode
     *
     * Returns the hash a sign-in code is stored and compared as. No salt: with
     * a million possible codes, a salt would not slow a guesser down.
     *
     * @code The 6-digit code.
     */
    string function hashSignInCode( required string code ) {
        return lCase( hash( arguments.code, "SHA-256", "UTF-8" ) );
    }


    /**
     * rememberDevice
     *
     * Marks this browser as known for this user: makes a NEW token, stores its
     * hash, then sets the cookie. Returns the new device id. A token already in
     * the browser is never reused, so a cookie someone planted, or one a
     * password reset revoked, can never become trusted. On a shared browser the
     * last user to verify wins.
     *
     * A store that throws is logged, no cookie is set, and "" is returned: the
     * login itself has already been proven by the code.
     *
     * @user The user who verified the device.
     */
    string function rememberDevice( required any user ) {

        var token    = newToken();
        var deviceId = createUUID();
        var store    = getStore();

        try {
            store.remember( arguments.user.getId(), hashToken( token ), { "id" : deviceId } );
        } catch ( any e ) {
            logger.error(
                "login: the device store '#settings.deviceVerification.store#' failed in remember(); the login continues without a known-device cookie. Cause: #e.type# - #e.message#",
                e
            );
            return "";
        }

        writeCookieToken( token );

        return deviceId;

    }


    /**
     * revokeAll
     *
     * Removes every known device of this user. Errors reach the caller,
     * `LoginService.revokeKnownDevices()`, which decides what to do.
     *
     * @user The user whose devices are removed.
     */
    void function revokeAll( required any user ) {
        getStore().revokeAll( arguments.user.getId() );
    }


    /**
     * maskEmail
     *
     * Hides most of an email address for the code page: `dave@example.com`
     * becomes `d•••@example.com`. Something that is not an address becomes `•••`.
     *
     * @address The address the code was sent to.
     */
    string function maskEmail( required string address ) {

        var at = find( "@", arguments.address );

        if ( at < 2 ) {
            return chr( 8226 ) & chr( 8226 ) & chr( 8226 );
        }

        return left( arguments.address, 1 ) &
            chr( 8226 ) & chr( 8226 ) & chr( 8226 ) &
            mid( arguments.address, at, len( arguments.address ) - at + 1 );

    }


    /**
     * getCodeSeconds
     *
     * Returns how long a sign-in code lasts, in seconds (`deviceVerification.codeMinutes`).
     */
    numeric function getCodeSeconds() {
        return settings.deviceVerification.codeMinutes * 60;
    }


    /**
     * getCookieName
     *
     * Returns `deviceVerification.cookieName`, or the default name (with an
     * error logged once) when it holds anything but letters, digits, `_` and `-`.
     */
    string function getCookieName() {

        var name = trim( settings.deviceVerification.cookieName );

        if ( reFind( "^[A-Za-z0-9_-]+$", name ) ) {
            return name;
        }

        if ( !variables.keyExists( "cookieNameWarned" ) ) {
            variables.cookieNameWarned = true;
            logger.error( "login: deviceVerification.cookieName '#name#' may only hold letters, digits, _ and -; using '#variables.DEFAULT_COOKIE_NAME#'." );
        }

        return variables.DEFAULT_COOKIE_NAME;

    }


    /**
     * readCookieToken
     *
     * Returns the known-device token from the request's cookie, or "" when
     * there is none or it is not a token this module made. Adobe leaves an
     * empty value behind for an expired cookie; that is "none" too.
     */
    string function readCookieToken() {

        var name = getCookieName();

        if ( !structKeyExists( cookie, name ) || !isSimpleValue( cookie[ name ] ) ) {
            return "";
        }

        var token = trim( cookie[ name ] );

        return reFind( variables.TOKEN_PATTERN, token ) ? token : "";

    }


    /**
     * writeCookieToken
     *
     * Sets the known-device cookie for `deviceVerification.rememberDays`.
     *
     * Written the way the rememberMe module writes its cookie, which works on
     * Adobe, Lucee and BoxLang: `cfcookie()` with a date for `expires`.
     * `secure` is always true: browsers accept a Secure cookie on
     * http://localhost, and behind a TLS proxy the request itself looks like
     * plain http, so checking the request would drop the flag in production.
     *
     * @token The token to set.
     */
    void function writeCookieToken( required string token ) {

        var attributes = {
            name         : getCookieName(),
            value        : arguments.token,
            expires      : dateAdd( "d", settings.deviceVerification.rememberDays, now() ),
            httpOnly     : true,
            secure       : true,
            sameSite     : "lax",
            preserveCase : true
        };

        // Adobe needs a domain when cfcookie() gets a path, and a domain cookie
        // would reach more hosts than needed. Adobe's default path is / anyway.
        if ( !findNoCase( "ColdFusion", server.coldfusion.productname ) ) {
            attributes.path = "/";
        }

        cfcookie( attributeCollection = attributes );

    }


    /**
     * auditConfiguration
     *
     * Checks the device verification settings once at boot (ModuleConfig's
     * `afterAspectsLoad`) and logs an error for each problem, before anyone
     * signs in. Does nothing when the feature is off. Never throws. Returns the
     * problems found, for specs.
     */
    array function auditConfiguration() {

        var problems = [];

        try {

            if ( !isEnabled() ) {
                return problems;
            }

            try {
                getStore();
            } catch ( any e ) {
                problems.append( "the device store cannot be used (#e.message# #e.detail#)" );
            }

            var mailName = trim( settings.mailService );
            if ( !len( mailName ) || !wirebox.containsInstance( mailName ) ) {
                problems.append( "the mail service '#mailName#' (settings.mailService) cannot be found, so no sign-in code can be sent; every new device will be let in without a code" );
            }

            if ( settings.username.type != "email" ) {
                problems.append( "username.type is '#settings.username.type#', not 'email'; codes go to the username, so users whose username is not an email address will be let in without a code" );
            }

            for ( var problem in problems ) {
                logger.error( "login: device verification is on, but #problem#." );
            }

        } catch ( any e ) {
            logger.error( "login: could not check the device verification settings at boot. Cause: #e.type# - #e.message#" );
        }

        return problems;

    }


    /**
     * hashToken
     *
     * Returns the hash a known-device token is stored as.
     *
     * @token The raw token.
     */
    private string function hashToken( required string token ) {
        return lCase( hash( arguments.token, "SHA-256", "UTF-8" ) );
    }


    /**
     * newToken
     *
     * Returns 256 random bits as 64 lowercase hex characters. Hex, not
     * base64url: Adobe URL-encodes `_` in a cookie value, and hex needs no
     * encoding on any engine.
     */
    private string function newToken() {
        return lCase( binaryEncode( binaryDecode( generateSecretKey( "AES", 256 ), "base64" ), "hex" ) );
    }


    /**
     * throwMissingStore
     *
     * Throws `login.MissingDeviceStore`, explaining how to fix it.
     *
     * @reason What is wrong with the setting.
     */
    private void function throwMissingStore( required string reason ) {
        throw(
            type    = "login.MissingDeviceStore",
            message = "Device verification is on, but no usable device store is configured.",
            detail  = arguments.reason & " Create a component that implements `cblogin.interfaces.IDeviceStore`, " &
                "then set `moduleSettings.cblogin.deviceVerification.store` to its WireBox name, or set " &
                "`deviceVerification.enabled` to false. See 'Device verification' in docs/configuration.md."
        );
    }

}
