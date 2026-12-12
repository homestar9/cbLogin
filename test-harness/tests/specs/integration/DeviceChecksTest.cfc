/**
 * DeviceChecksTest
 *
 * Device verification (/login/device/), end to end. The harness keeps the
 * feature off, so every spec here switches it on with the in-memory
 * `MockDeviceStore@cblogin` and puts the setting back afterwards. The mail
 * service is replaced with a stub that keeps every email, so a spec can read
 * the code the way a user would.
 */
component extends="tests.resources.BaseIntegrationSpec" appMapping="root" {

    property name="qb" inject="provider:QueryBuilder@qb";

    // A harness user with no second step.
    variables.DEVICE_USER = { id: 2, emailAddress: "user@domain.com", password: "userPassword" };

    variables.DEVICE_URL  = "/login/device/";
    variables.SEND_URL    = "/login/device/send/";
    variables.COOKIE_NAME = "cblogin_device";

    function beforeAll() {
        super.beforeAll();
        setup();
    }

    /**
     * Posts the device user's password and starts a fresh request. Returns the event.
     *
     * @user The user to sign in as.
     */
    private any function postPassword( struct user = variables.DEVICE_USER ) {
        var event = post( route = "/login/", params = { username : arguments.user.emailAddress, password : arguments.user.password } );
        setup();
        return event;
    }

    /**
     * Returns the code in the newest email the capturing mailer kept, or "".
     */
    private string function lastCode() {
        return variables.mailer.getLastCode();
    }

    /**
     * Returns every email body the capturing mailer kept, oldest first.
     */
    private array function lastBodies() {
        return variables.mailer.getSent().map( function( mail ) {
            return mail.body;
        } );
    }

    /**
     * Calls the harness helper /main/browserDeviceCheck in the running app (not
     * the spec's in-process ColdBox) and returns its JSON answer.
     *
     * @query The query string: "" (switch on), "code=1" or "clear=1".
     */
    private struct function liveHelper( string query = "" ) {
        var response = "";
        cfhttp(
            url          = "http://127.0.0.1:#cgi.server_port#/main/browserDeviceCheck?#arguments.query#",
            method       = "GET",
            timeout      = 20,
            throwOnError = true,
            result       = "response"
        );
        return deserializeJSON( response.fileContent );
    }

    /**
     * Runs `body` and returns the data of every announcement of `point` meanwhile.
     *
     * @point The interception point.
     * @body  A closure that makes the requests.
     */
    private array function recordAnnouncements( required string point, required any body ) {
        var seen               = { "list" : [] };
        var interceptorService = getController().getInterceptorService();
        var listener           = function( event, data, buffer ) {
            seen.list.append( arguments.data );
        };
        interceptorService.listen( listener, arguments.point );
        try {
            arguments.body();
        } finally {
            interceptorService.unlisten( listener, arguments.point );
        }
        return seen.list;
    }

    /**
     * POSTs a form to the running harness over real HTTP and returns
     * `{ statusCode, cookies }`, where `cookies` is every Set-Cookie header.
     *
     * @path   The path to post to.
     * @fields The form fields.
     * @cookie A Cookie request header to send, or "".
     */
    private struct function overTheWire( required string path, required struct fields, string cookie = "" ) {
        var response = "";
        var formFields = arguments.fields;
        var sent     = arguments.cookie;
        cfhttp(
            url          = "http://127.0.0.1:#cgi.server_port##arguments.path#",
            method       = "POST",
            redirect     = false,
            timeout      = 20,
            throwOnError = false,
            result       = "response"
        ) {
            for ( var name in formFields ) {
                cfhttpparam( type = "formfield", name = name, value = formFields[ name ] );
            }
            if ( len( sent ) ) {
                cfhttpparam( type = "header", name = "Cookie", value = sent );
            }
        }

        // One Set-Cookie arrives as a string, several as a struct or array, by engine.
        var raw     = response.responseHeader.keyExists( "Set-Cookie" ) ? response.responseHeader[ "Set-Cookie" ] : [];
        var cookies = [];
        if ( isSimpleValue( raw ) ) {
            cookies.append( raw );
        } else if ( isArray( raw ) ) {
            cookies.append( raw, true );
        } else if ( isStruct( raw ) ) {
            for ( var key in raw ) {
                cookies.append( raw[ key ] );
            }
        }

        return { "statusCode" : response.statusCode, "cookies" : cookies };
    }

    /**
     * Builds a Cookie request header from Set-Cookie headers.
     *
     * @setCookies The Set-Cookie headers.
     */
    private string function cookieHeader( required array setCookies ) {
        return arguments.setCookies.map( function( header ) {
            return listFirst( header, ";" );
        } ).toList( "; " );
    }

    /**
     * Returns the audit messages written for a username during this spec.
     *
     * @username The username.
     */
    private array function auditMessages( required string username ) {
        return qb.from( "loginAttempt" )
            .where( "username", arguments.username )
            .get()
            .map( function( row ) {
                return row.message;
            } );
    }

    function run() {

        describe( "Device verification", function() {

            beforeEach( function( currentSpec ) {
                variables.auth     = getInstance( "authenticationService@cbauth" );
                variables.service  = getInstance( "LoginService@cblogin" );
                variables.settings = getInstance( "coldbox:moduleSettings:cblogin" );
                variables.store    = getInstance( "MockDeviceStore@cblogin" ).reset();

                variables.mailer   = getInstance( "CapturingMailService" ).reset();

                variables.prior = duplicate( settings.deviceVerification );
                variables.priorMailService = settings.mailService;
                settings.deviceVerification.enabled = true;
                settings.deviceVerification.store   = "MockDeviceStore@cblogin";
                settings.mailService                = "CapturingMailService";

                auth.logout();
                service.clearPendingTwoFactor();
                structDelete( cookie, variables.COOKIE_NAME );
                setup();
            } );

            afterEach( function( currentSpec ) {
                var moduleSettings = getInstance( "coldbox:moduleSettings:cblogin" );
                moduleSettings.deviceVerification.enabled = variables.prior.enabled;
                moduleSettings.deviceVerification.store   = variables.prior.store;
                moduleSettings.deviceVerification.maxCodesPerHour = variables.prior.maxCodesPerHour;
                moduleSettings.mailService                = variables.priorMailService;
                getInstance( "CapturingMailService" ).reset();
                getInstance( "authenticationService@cbauth" ).logout();
                getInstance( "LoginService@cblogin" ).clearPendingTwoFactor();
                getInstance( "MockDeviceStore@cblogin" ).reset();
                structDelete( cookie, variables.COOKIE_NAME );
            } );

            given( "A user with no second step on a new browser", function() {

                it( "emails a code and holds the sign-in on the device page", function() {
                    var event = postPassword();

                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "device" );
                    expect( auth.isLoggedIn() ).toBeFalse( "nobody is logged in before the code" );
                    expect( lastCode() ).toMatch( "^[0-9]{6}$" );
                    expect( mailer.getSent()[ 1 ].to ).toBe( variables.DEVICE_USER.emailAddress );
                } );

                it( "logs in with the right code, remembers the device and announces onDeviceVerified once", function() {
                    postPassword();

                    var verified = recordAnnouncements( "onDeviceVerified", function() {
                        var event = post( route = variables.DEVICE_URL, params = { code : lastCode() } );
                        expect( event.getValue( "relocate_event", "" ) & event.getValue( "relocate_URI", "" ) & event.getValue( "relocate_URL", "" ) ).notToBeEmpty();
                        setup();
                    } );

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( verified ).toHaveLength( 1 );
                    expect( verified[ 1 ].user.getId() ).toBe( variables.DEVICE_USER.id );
                    expect( verified[ 1 ].deviceId ).notToBeEmpty();
                    expect( verified[ 1 ] ).toHaveKey( "ip" );
                    expect( store.list( variables.DEVICE_USER.id ) ).toHaveLength( 1 );
                } );

                it( "sets the known-device cookie HttpOnly, Secure and SameSite=Lax (over the wire)", function() {
                    // Engines write cookies at the end of the real response, so the flags
                    // can only be read over HTTP, from the running app (whose settings the
                    // helper switches). These requests run outside the spec transaction;
                    // they leave successful audit rows only (harmless).
                    var second = { "cookies" : [] };
                    liveHelper();
                    try {
                        var first = overTheWire( "/login/", { username : variables.DEVICE_USER.emailAddress, password : variables.DEVICE_USER.password } );
                        expect( first.statusCode ).toInclude( "302" );

                        second = overTheWire( variables.DEVICE_URL, { code : liveHelper( "code=1" ).code }, cookieHeader( first.cookies ) );
                        expect( second.statusCode ).toInclude( "302" );
                    } finally {
                        liveHelper( "clear=1" );
                    }

                    var device = second.cookies.filter( function( header ) {
                        return reFindNoCase( "^#variables.COOKIE_NAME#=", header ) > 0;
                    } );

                    expect( device ).notToBeEmpty( "Set-Cookie headers seen: #serializeJSON( second.cookies )#" );
                    var header = device[ device.len() ];
                    expect( header ).toMatch( "(?i);\s*HttpOnly" );
                    expect( header ).toMatch( "(?i);\s*Secure" );
                    expect( header ).toMatch( "(?i);\s*SameSite=Lax" );
                    expect( header ).toMatch( "^#variables.COOKIE_NAME#=[a-f0-9]{64};" );
                } );

                it( "does not ask again on the next sign-in from the same browser", function() {
                    postPassword();
                    post( route = variables.DEVICE_URL, params = { code : lastCode() } );
                    setup();
                    expect( auth.isLoggedIn() ).toBeTrue();
                    auth.logout();

                    var event = postPassword();

                    expect( auth.isLoggedIn() ).toBeTrue( "a known device signs in with the password alone" );
                    expect( event.getValue( "relocate_event", "" ) ).notToInclude( "device" );
                    expect( lastBodies() ).toHaveLength( 1, "no second code was sent" );
                } );

                it( "refuses a wrong code as a failed login attempt", function() {
                    postPassword();
                    var wrong = lastCode() == "000000" ? "111111" : "000000";

                    var attempts = recordAnnouncements( "onLoginAttempt", function() {
                        post( route = variables.DEVICE_URL, params = { code : wrong } );
                        setup();
                    } );

                    expect( auth.isLoggedIn() ).toBeFalse();
                    expect( attempts ).toHaveLength( 1 );
                    expect( attempts[ 1 ].success ).toBeFalse();
                } );

                it( "ends the sign-in after five wrong codes", function() {
                    postPassword();
                    var right = lastCode();
                    var wrong = right == "000000" ? "111111" : "000000";

                    var event = "";
                    for ( var i = 1; i <= 5; i++ ) {
                        event = post( route = variables.DEVICE_URL, params = { code : wrong } );
                        setup();
                    }

                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );
                    post( route = variables.DEVICE_URL, params = { code : right } );
                    setup();
                    expect( auth.isLoggedIn() ).toBeFalse( "the right code is useless once the tries ran out" );
                } );

                it( "sends a new code on resend", function() {
                    postPassword();

                    var event = post( route = variables.SEND_URL );
                    setup();

                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "device" );
                    expect( lastBodies() ).toHaveLength( 2 );
                    post( route = variables.DEVICE_URL, params = { code : lastCode() } );
                    setup();
                    expect( auth.isLoggedIn() ).toBeTrue();
                } );

                it( "lets the user in, without a code, when the code email cannot be sent", function() {
                    mailer.setFailing( true );
                    // Counted before and after: over-the-wire specs commit rows outside the transaction.
                    var skipped = function() {
                        return auditMessages( variables.DEVICE_USER.emailAddress ).filter( function( message ) {
                            return message contains "Device check skipped";
                        } ).len();
                    };
                    var before = skipped();

                    postPassword();

                    expect( auth.isLoggedIn() ).toBeTrue();
                    expect( skipped() ).toBe( before + 1 );
                } );

                it( "refuses the sign-in once the user was sent too many codes", function() {
                    settings.deviceVerification.maxCodesPerHour = 1;
                    try {
                        postPassword();
                        service.clearPendingTwoFactor();

                        var event = postPassword();

                        expect( auth.isLoggedIn() ).toBeFalse();
                        expect( event.getValue( "relocate_event", "" ) ).notToInclude( "device" );
                        expect( lastBodies() ).toHaveLength( 1 );
                    } finally {
                        settings.deviceVerification.maxCodesPerHour = variables.prior.maxCodesPerHour;
                    }
                } );

                it( "never calls it two-factor on the page, in the email or in the audit log", function() {
                    postPassword();
                    var event = get( route = variables.DEVICE_URL, renderResults = true );
                    setup();
                    var wrong = lastCode() == "000000" ? "111111" : "000000";
                    post( route = variables.DEVICE_URL, params = { code : wrong } );
                    setup();
                    post( route = variables.DEVICE_URL, params = { code : lastCode() } );
                    setup();

                    var page = parseHtml( event.getRenderedContent() ).select( "main, .login-forms" ).text();
                    expect( page ).toInclude( "new device" );
                    var texts = [ page, lastBodies()[ 1 ] ];
                    texts.append( auditMessages( variables.DEVICE_USER.emailAddress ), true );
                    for ( var text in texts ) {
                        expect( reFindNoCase( "two[- ]?(factor|step)|2fa", text ) ).toBe( 0, "found in: #text#" );
                    }
                } );

            } );

            given( "Ways in that never get a device code", function() {

                it( "a two-factor user gets their two-factor code page instead", function() {
                    var event = postPassword( variables.TWO_FACTOR_USER );

                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "two-factor" );
                    expect( lastBodies() ).toBeEmpty();
                } );

            } );

            given( "Pages of the other step", function() {

                it( "sends a device sign-in from the two-factor pages to the device page", function() {
                    postPassword();

                    var event = get( route = "/login/two-factor/" );
                    setup();
                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "device" );

                    settings.twoFactor.enrolment.event   = "";
                    settings.twoFactor.enrolment.enabled = true;
                    try {
                        event = get( route = "/login/two-factor/setup/" );
                        setup();
                        expect( event.getValue( "relocate_event", "" ) ).toInclude( "device" );
                    } finally {
                        settings.twoFactor.enrolment.event   = "enrol.index";
                        settings.twoFactor.enrolment.enabled = false;
                    }

                    expect( service.getPendingTwoFactor().stage ).toBe( "device", "the sign-in survives the detour" );
                } );

                it( "sends a two-factor sign-in from the device page to the two-factor page", function() {
                    postPassword( variables.TWO_FACTOR_USER );

                    var event = get( route = variables.DEVICE_URL );
                    setup();

                    expect( event.getValue( "relocate_event", "" ) ).toInclude( "two-factor" );
                } );

                it( "sends a visitor with nothing pending back to the login form", function() {
                    var event = get( route = variables.DEVICE_URL );

                    expect( event.getValue( "relocate_event", "" ) ).toBe( "login." );
                } );

            } );

            given( "A password reset", function() {

                it( "revokes every known device of that user", function() {
                    store.remember( variables.DEVICE_USER.id, "hash-a", { id: "a" } );
                    store.remember( 1, "hash-b", { id: "b" } );

                    var user = auth.getUserService().retrieveUserByUsername( variables.DEVICE_USER.emailAddress );
                    var originalPassword = user.getPassword();
                    var key = user.createPasswordResetKey( dateAdd( "h", 1, now() ) );

                    try {
                        post( route = "/login/update/", params = {
                            emailAddress       = variables.DEVICE_USER.emailAddress,
                            key                = key,
                            newPassword        = "newSecurePass123",
                            newPasswordConfirm = "newSecurePass123"
                        } );
                        setup();

                        expect( store.list( variables.DEVICE_USER.id ) ).toBeEmpty();
                        expect( store.list( 1 ) ).toHaveLength( 1, "other users keep their devices" );
                    } finally {
                        user.setPassword( originalPassword );
                        user.setPasswordResetKey( "" );
                    }
                } );

                it( "still saves the new password when the store fails", function() {
                    store.setFailing( true );

                    var user = auth.getUserService().retrieveUserByUsername( variables.DEVICE_USER.emailAddress );
                    var originalPassword = user.getPassword();
                    var key = user.createPasswordResetKey( dateAdd( "h", 1, now() ) );

                    try {
                        post( route = "/login/update/", params = {
                            emailAddress       = variables.DEVICE_USER.emailAddress,
                            key                = key,
                            newPassword        = "newSecurePass123",
                            newPasswordConfirm = "newSecurePass123"
                        } );
                        setup();

                        expect( user.getPassword() ).toBe( "newSecurePass123" );
                    } finally {
                        store.setFailing( false );
                        user.setPassword( originalPassword );
                        user.setPasswordResetKey( "" );
                    }
                } );

            } );

            given( "The routes", function() {

                it( "answers 405 to a GET on send", function() {
                    expect( get( route = variables.SEND_URL ).getStatusCode() ).toBe( "405" );
                } );

                it( "sends 404 while the feature is off", function() {
                    settings.deviceVerification.enabled = false;

                    expect( get( route = variables.DEVICE_URL ).getStatusCode() ).toBe( "404" );
                } );

                it( "sends 404 for unknown sub-paths", function() {
                    expect( get( route = "/login/device/extra/" ).getStatusCode() ).toBe( "404" );
                } );

                it( "throws login.MissingDeviceStore on the first login request when no store is set", function() {
                    settings.deviceVerification.store = "";

                    expect( function() {
                        get( route = "/login/" );
                    } ).toThrow( "login.MissingDeviceStore" );
                } );

            } );

        } );

    }

}
