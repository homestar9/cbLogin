component 
    hint="I am the login service"
    singleton
{

    property name="wirebox" inject="wirebox";
    property name="interceptorService" inject="coldbox:interceptorService";
    property name="deviceVerification" inject="DeviceVerification@cblogin";
    property name="settings" inject="coldbox:modulesettings:cblogin";
    property name="renderer" inject="provider:coldbox:renderer";
    property name="requestService" inject="coldbox:RequestService";
    property name="router" inject="coldbox:router";
    property name="logger" inject="logbox:logger:{this}";
    property name="accentPalette" inject="AccentPalette@cblogin";
    property name="moduleConfig" inject="coldbox:moduleConfig:cblogin";

    // Manifest keys of the kit palettes, e.g. resources/kits/nocturne/themes/emerald.css.
    variables.PALETTE_ENTRY_PATTERN = "^resources/kits/nocturne/themes/([a-z][a-z0-9-]*)\.css$";

    // Session key of the pending two-factor login (see getPendingTwoFactor()).
    variables.PENDING_TWO_FACTOR_KEY = "login__pendingTwoFactor";

    // The stages of a pending login. "code": the user owes a two-factor code on the
    // code page. "enrol": the host must set up a method before the login ends
    // (see beginTwoFactorEnrolment()). "device": the user owes the sign-in code that
    // device verification emailed (see startDeviceVerificationIfRequired()). A
    // pending login without a stage is "code".
    variables.STAGE_CODE   = "code";
    variables.STAGE_ENROL  = "enrol";
    variables.STAGE_DEVICE = "device";

    // Session key of the device verification code, kept apart from the pending login
    // so getPendingTwoFactor() never returns it: `{ codeHash, attempts }`. Ends with
    // the pending login (see clearPendingTwoFactor()).
    variables.DEVICE_CODE_KEY = "login__deviceCode";

    // Wrong tries one device verification code allows before the pending login ends.
    // A counter in the session is enough here, unlike for two-factor codes: it belongs
    // to one code, and every new code costs a send that the store caps per user.
    variables.DEVICE_CODE_ATTEMPTS = 5;

    // The only pending-login keys updatePendingTwoFactor() may change. An allowlist,
    // so no caller can move a login to another user, stage, target or expiry by
    // accident. `target` and `rememberMe` are set once, by storePendingLogin().
    variables.PENDING_TWO_FACTOR_EDITABLE = "methodId,sendFailed";

    // Session key of the step the built-in set-up page shows (see startTwoFactorEnrolmentStep()),
    // and the provider methods that page needs (cblogin.interfaces.ITwoFactorEnrolmentSteps).
    variables.ENROLMENT_STEP_KEY     = "login__twoFactorSetupStep";
    variables.ENROLMENT_STEP_METHODS = "getEnrolmentMethods,startEnrolment,confirmEnrolment";

    // Session key of the open passkey challenges, and how many may be open at once
    // (see rememberPasskeyChallenge()).
    variables.PASSKEY_CHALLENGES_KEY  = "login__passkeyChallenges";
    variables.PASSKEY_CHALLENGE_LIMIT = 5;

    // Session key of the pending single sign-on round trip (see startSso()).
    variables.PENDING_SSO_KEY = "login__pendingSso";


    /**
     * authenticate
     *
     * The password step of every form login. It checks the password ONCE,
     * through the user service's `isValidCredentials()`, and never calls the
     * authentication service's own `authenticate()`. It announces cbAuth's
     * events itself, with the same names and data cbAuth's
     * `AuthenticationService.authenticate()` uses, so host listeners see what
     * they saw before:
     *
     * 1. `preAuthentication` `{ username, password }` on every call.
     * 2. A wrong password announces `onInvalidCredentials` (same data) and
     *    throws `InvalidCredentials`.
     * 3. A right password announces `postAuthentication`
     *    `{ user, username, password, sessionStorage, requestStorage }`. It
     *    means "the password was right", not "logged in": `postLogin` does.
     *
     * Then, when a two-factor provider is configured or device verification
     * is on, `challengeIfSecondStepRequired()` may store a pending login and
     * throw `twoFactorRequired` or `deviceVerificationRequired` (or
     * `deviceCodeLimited`, `twoFactorUnavailable`). Nobody is logged in then.
     *
     * Otherwise the login ends in `completeLogin()`, like every other way in.
     * A user denied by `canAuthenticate()` throws `notAuthenticatable` before
     * anyone is logged in.
     *
     * @username The submitted username, usually an email address.
     * @password The supplied password.
     * @context  `rememberMe` true saves a token when the login ends, now or
     *           after the second step. `target` is kept on a pending login.
     */
    void function authenticate( required string username, required string password, struct context = {} ) {

        var userService = getUserService();

        // The data shapes below are copied from cbAuth's AuthenticationService.authenticate().
        // Hosts listen to them, so changing a key is a breaking change.
        interceptorService.announce( "preAuthentication", {
            "username" : arguments.username,
            "password" : arguments.password
        } );

        // The only password check. Hashing is slow on purpose, so it runs once.
        if ( !userService.isValidCredentials( arguments.username, arguments.password ) ) {
            interceptorService.announce( "onInvalidCredentials", {
                "username" : arguments.username,
                "password" : arguments.password
            } );
            // The type cbAuth throws; Main catches it.
            throw( type = "InvalidCredentials", message = "Incorrect Credentials Entered" );
        }

        var user = userService.retrieveUserByUsername( arguments.username );

        interceptorService.announce( "postAuthentication", {
            "user"           : user,
            "username"       : arguments.username,
            "password"       : arguments.password,
            "sessionStorage" : wirebox.getInstance( "SessionStorage@cbauth" ),
            "requestStorage" : wirebox.getInstance( "RequestStorage@cbauth" )
        } );

        var loginContext = {
            "via"        : "password",
            "rememberMe" : arguments.context.keyExists( "rememberMe" ) ? arguments.context.rememberMe : false,
            "target"     : arguments.context.keyExists( "target" ) ? arguments.context.target : ""
        };

        if ( hasTwoFactorProvider() || deviceVerification.isEnabled() ) {
            challengeIfSecondStepRequired( user, loginContext );
        }

        completeLogin( user, loginContext );
    }

    /**
     * isLoggedIn
     *
     * Returns whether cbAuth has a logged-in user for the current request.
     */
    boolean function isLoggedIn() {
        return getAuth().isLoggedIn();
    }


    /**
     * completeLogin
     *
     * The one exit for every login: the password form, remember-me recall, the
     * two-factor and device code pages, passkey sign-in and single sign-on. It
     * applies the host's `canAuthenticate()` rule, clears any pending two-factor
     * or single sign-on login, gives the session a new id (`rotateSessionId()`),
     * starts the cbAuth session and saves a remember-me token when asked.
     *
     * A user denied by `canAuthenticate()` is not logged in and
     * `notAuthenticatable` is thrown.
     *
     * The caller announces `onLoginAttempt` and relocates. That stays in the
     * handler because it must happen explicitly, right before `relocate()`.
     *
     * @user    The user to log in (the host's User object).
     * @context Details of this login. `via` names the way in ("password",
     *          "rememberMe", "passkey", "sso"). `rememberMe` true saves a token.
     */
    void function completeLogin( required any user, struct context = {} ) {

        // Clear before rotating: with cache-backed storage the pending login lives
        // under the OLD session id, and anything left there stays usable by whoever
        // planted that id. Then rotate before login(), so postLogin sees the new id.
        clearPendingTwoFactor();
        clearPendingSso();

        if ( !arguments.user.canAuthenticate() ) {
            throw(
                type    = "notAuthenticatable",
                message = "User is not allowed to authenticate at this time."
            );
        }

        rotateSessionId();
        getAuth().login( arguments.user );

        if (
            settings.rememberMe.enabled &&
            arguments.context.keyExists( "rememberMe" ) &&
            isBoolean( arguments.context.rememberMe ) &&
            arguments.context.rememberMe
        ) {
            rememberMe();
        }

    }


    /**
     * hasTwoFactorProvider
     *
     * Returns true when the host named a provider in `twoFactor.provider`.
     */
    boolean function hasTwoFactorProvider() {
        return len( trim( settings.twoFactor.provider ) ) > 0;
    }


    /**
     * getTwoFactorMethods
     *
     * Asks the provider which second-step methods this user has and returns
     * them in a fixed shape: `{ id, label, prompt, delivered, numeric }`.
     * An empty array means the user has no second step.
     *
     * FAILS CLOSED. If the provider cannot be found, throws, or returns
     * anything but an array of well-formed methods, this throws
     * `twoFactorUnavailable` and the login is refused. Treating a broken
     * provider as "no methods" would silently turn 2FA off.
     *
     * @user    The user who passed the first step.
     * @context How the user got this far, for example `{ via: "password" }`.
     */
    array function getTwoFactorMethods( required any user, required struct context ) {

        var methods = "";

        try {
            methods = getTwoFactorProvider().getMethods( arguments.user, arguments.context );
        } catch ( any e ) {
            logger.error(
                "login: the two-factor provider '#settings.twoFactor.provider#' failed in getMethods(); the login was refused. Cause: #e.type# - #e.message#",
                e
            );
            throw(
                type    = "twoFactorUnavailable",
                message = "The two-factor provider failed."
            );
        }

        if ( isNull( methods ) || !isArray( methods ) ) {
            logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' did not return an array from getMethods(); the login was refused." );
            throw(
                type    = "twoFactorUnavailable",
                message = "The two-factor provider returned an invalid result."
            );
        }

        var result = [];

        for ( var method in methods ) {

            // One bad entry refuses the login. Dropping it could leave an empty list,
            // which means "no second step".
            if (
                !isStruct( method ) ||
                !method.keyExists( "id" ) ||
                !isSimpleValue( method.id ) ||
                !reFind( "^[A-Za-z0-9_-]{1,50}$", method.id )
            ) {
                logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' returned a method without a valid id; the login was refused." );
                throw(
                    type    = "twoFactorUnavailable",
                    message = "The two-factor provider returned an invalid method."
                );
            }

            result.append( {
                "id"        : toString( method.id ),
                "label"     : ( method.keyExists( "label" ) && isSimpleValue( method.label ) && len( trim( method.label ) ) ) ? toString( method.label ) : toString( method.id ),
                "prompt"    : ( method.keyExists( "prompt" ) && isSimpleValue( method.prompt ) && len( trim( method.prompt ) ) ) ? toString( method.prompt ) : "Enter your verification code.",
                "delivered" : ( method.keyExists( "delivered" ) && isBoolean( method.delivered ) && method.delivered ) ? true : false,
                "numeric"   : ( method.keyExists( "numeric" ) && isBoolean( method.numeric ) && !method.numeric ) ? false : true
            } );

        }

        return result;

    }


    /**
     * sendTwoFactorCode
     *
     * Asks the provider to send a code for a delivered method. Returns false
     * when the provider refused or failed. A failed send is not a failed
     * login: the caller shows a message and lets the user pick another method.
     *
     * @user     The user to send the code to.
     * @methodId The id of one of the user's methods.
     */
    boolean function sendTwoFactorCode( required any user, required string methodId ) {
        try {
            var sent = getTwoFactorProvider().sendCode( arguments.user, arguments.methodId );
            return ( !isNull( sent ) && isBoolean( sent ) && sent ) ? true : false;
        } catch ( any e ) {
            logger.error(
                "login: the two-factor provider '#settings.twoFactor.provider#' failed in sendCode(); no code was sent. Cause: #e.type# - #e.message#",
                e
            );
            return false;
        }
    }


    /**
     * verifyTwoFactorCode
     *
     * Asks the provider whether the code is right. Only an explicit `true`
     * counts. A provider that throws does not verify anything:
     * `twoFactorUnavailable` is thrown instead.
     *
     * @user     The user being verified.
     * @methodId The id of one of the user's methods.
     * @code     The submitted code.
     */
    boolean function verifyTwoFactorCode( required any user, required string methodId, required string code ) {
        try {
            var verified = getTwoFactorProvider().verifyCode( arguments.user, arguments.methodId, arguments.code );
            return ( !isNull( verified ) && isBoolean( verified ) && verified ) ? true : false;
        } catch ( any e ) {
            logger.error(
                "login: the two-factor provider '#settings.twoFactor.provider#' failed in verifyCode(); the code was not accepted. Cause: #e.type# - #e.message#",
                e
            );
            throw(
                type    = "twoFactorUnavailable",
                message = "The two-factor provider failed."
            );
        }
    }


    /**
     * getPendingTwoFactor
     *
     * Returns the pending login: the state kept between a correct password and
     * an accepted code. Returns an empty struct when there is none, or when it
     * has expired (an expired one is removed).
     *
     * Keys: `userId`, `via`, `expiresAt` (seconds since 1970), `stage`
     * ("code", "enrol" or "device"), `methodId`, `rememberMe`, `target`,
     * `sendFailed`. In the enrol stage also `enrolmentId` and
     * `verifiedMethodId`. It never holds a password, a code or a code's hash
     * (the device stage keeps its code hash under `DEVICE_CODE_KEY`). A
     * pending login stored before stages existed has no `stage`; read it with
     * getTwoFactorStage().
     */
    struct function getPendingTwoFactor() {

        var pending = getPendingStorage().get( variables.PENDING_TWO_FACTOR_KEY, {} );

        if (
            isNull( pending ) ||
            !isStruct( pending ) ||
            !pending.keyExists( "userId" ) ||
            !pending.keyExists( "expiresAt" ) ||
            !isNumeric( pending.expiresAt )
        ) {
            return {};
        }

        if ( pending.expiresAt <= epochSeconds() ) {
            clearPendingTwoFactor();
            return {};
        }

        return pending;

    }


    /**
     * updatePendingTwoFactor
     *
     * Changes keys on the pending login and saves it. Does nothing when there
     * is no pending login. Only `methodId` and `sendFailed` can change; every
     * other key is ignored, so no caller can change who the login is for, its
     * stage, where it returns to or when it expires.
     *
     * @changes The keys to set, for example `{ methodId: "email" }`.
     */
    void function updatePendingTwoFactor( required struct changes ) {

        var pending = getPendingTwoFactor();

        if ( pending.isEmpty() ) {
            return;
        }

        for ( var key in arguments.changes ) {
            if ( listFindNoCase( variables.PENDING_TWO_FACTOR_EDITABLE, key ) ) {
                pending[ key ] = arguments.changes[ key ];
            }
        }

        // Always write back: only a plain session scope keeps structs by reference.
        getPendingStorage().set( variables.PENDING_TWO_FACTOR_KEY, pending );

    }


    /**
     * clearPendingTwoFactor
     *
     * Removes the pending login, if any, and the set-up step or device code
     * held for it.
     */
    void function clearPendingTwoFactor() {
        getPendingStorage().delete( variables.PENDING_TWO_FACTOR_KEY );
        // The built-in set-up page's step and the device code belong to the pending
        // login and end with it (finish, logout, expiry, a new password).
        getPendingStorage().delete( variables.ENROLMENT_STEP_KEY );
        getPendingStorage().delete( variables.DEVICE_CODE_KEY );
    }


    /**
     * getPendingTwoFactorUser
     *
     * Loads the user a pending login belongs to. The user service returns an
     * unloaded user when the account no longer exists.
     *
     * This does not use `getUserById()`, which declares a numeric id. Hosts may
     * use string ids, and BoxLang enforces declared argument types.
     *
     * @pending The struct `getPendingTwoFactor()` returned.
     */
    any function getPendingTwoFactorUser( required struct pending ) {
        return getUserService().retrieveUserById( arguments.pending.userId );
    }


    /**
     * challengeIfSecondStepRequired
     *
     * Runs after `authenticate()` has proven the password, when a two-factor
     * provider is configured or device verification is on. When
     * `startTwoFactorIfRequired()` stores a pending login, it throws
     * `twoFactorRequired`. Otherwise, when `startDeviceVerificationIfRequired()`
     * stores one, it throws `deviceVerificationRequired`.
     *
     * In every other case it returns quietly and `authenticate()` finishes the
     * login, so denied users and users without a second step behave exactly as
     * they do with both features off.
     *
     * @user    The user whose password was just proven.
     * @context `via`, `target` and `rememberMe`, kept on a pending login.
     */
    private void function challengeIfSecondStepRequired( required any user, required struct context ) {

        // Bare types on purpose: `catch( twoFactorRequired e )` would not match a dotted one.
        if ( startTwoFactorIfRequired( arguments.user, arguments.context ) ) {
            throw(
                type    = "twoFactorRequired",
                message = "A second login step is required."
            );
        }

        if ( startDeviceVerificationIfRequired( arguments.user, arguments.context ) ) {
            throw(
                type    = "deviceVerificationRequired",
                message = "A sign-in code was sent to verify this device."
            );
        }

    }


    /**
     * startTwoFactorIfRequired
     *
     * Starts the second login step for a user who passed the first one. When
     * a provider is configured, the host allows the user, and the user has at
     * least one second-step method, it stores a pending login, sends the
     * first code if that method is delivered, and returns true. The caller
     * then relocates to the code page; nobody is logged in.
     *
     * A user with no methods whom the provider says must set up 2FA first
     * (`requiresEnrolment()`, only when `twoFactor.enrolment.event` is set)
     * gets a pending login in the enrol stage instead, and also returns true.
     *
     * Returns false in every other case, and the caller logs the user in as
     * usual. A denied user returns false so the caller's own
     * `canAuthenticate()` check refuses them; they never reach the code page
     * and are never sent a code. A broken provider throws `twoFactorUnavailable`.
     *
     * @user    The user who passed the first step.
     * @context `via` names the first step ("password", "sso"); the provider
     *          sees it. `target` and `rememberMe` are carried to the end of
     *          the second step.
     */
    boolean function startTwoFactorIfRequired( required any user, struct context = {} ) {

        if ( !hasTwoFactorProvider() || !arguments.user.canAuthenticate() ) {
            return false;
        }

        var via = ( arguments.context.keyExists( "via" ) && isSimpleValue( arguments.context.via ) && len( arguments.context.via ) )
            ? arguments.context.via
            : "password";

        var methods = getTwoFactorMethods( arguments.user, { "via" : via } );

        // With no methods, only a user who must set up 2FA first is held. Asked
        // only then: a user with methods is asked again after the code is right.
        var enrolOnly = !methods.len() && requiresTwoFactorEnrolment( arguments.user, { "via" : via } );

        if ( !methods.len() && !enrolOnly ) {
            return false;
        }

        var keys = {
            "methodId"  : methods.len() ? methods[ 1 ].id : "",
            "expiresAt" : epochSeconds() + settings.twoFactor.pendingSeconds
        };

        if ( enrolOnly ) {
            // No code is owed: the provider decided the first step is proof enough
            // (see ITwoFactorEnrolment). Go straight to set-up.
            keys.append( enrolmentStage( "" ) );
        } else if ( methods[ 1 ].delivered ) {
            keys.sendFailed = !sendTwoFactorCode( arguments.user, methods[ 1 ].id );
        }

        storePendingLogin( arguments.user, via, arguments.context, keys );

        return true;

    }


    /**
     * storePendingLogin
     *
     * Stores a new pending login for a user who passed the first step,
     * replacing any older one and the set-up step or device code held for it.
     * Every way into a pending login (two-factor, required set-up, device
     * verification) ends here, so its base keys are built in one place.
     *
     * @user    The user who passed the first step.
     * @via     The way in ("password", "sso").
     * @context The caller's context: `target` and `rememberMe` are kept.
     * @keys    Keys that override the defaults: `stage`, `expiresAt`, `methodId`,
     *          `sendFailed`, and the enrol stage's keys.
     */
    private void function storePendingLogin(
        required any user,
        required string via,
        required struct context,
        required struct keys
    ) {

        // Simple values only, so the struct survives any session storage backend.
        var pending = {
            "userId"     : arguments.user.getId(),
            "via"        : arguments.via,
            "expiresAt"  : epochSeconds() + settings.twoFactor.pendingSeconds,
            "stage"      : variables.STAGE_CODE,
            "methodId"   : "",
            "rememberMe" : (
                settings.rememberMe.enabled &&
                arguments.context.keyExists( "rememberMe" ) &&
                isBoolean( arguments.context.rememberMe ) &&
                arguments.context.rememberMe
            ) ? true : false,
            "target"     : ( arguments.context.keyExists( "target" ) && isSimpleValue( arguments.context.target ) ) ? arguments.context.target : "",
            "sendFailed" : false
        };

        pending.append( arguments.keys );

        // A new first step replaces any older pending login, and its set-up step or code.
        // Clear, then rotate, then write: a pending login is already worth stealing
        // (the enrol stage owes no code), so it must never sit under a session id
        // someone could have planted before the password was typed.
        clearPendingTwoFactor();
        rotateSessionId();
        getPendingStorage().set( variables.PENDING_TWO_FACTOR_KEY, pending );

    }


    /**
     * getTwoFactorStage
     *
     * Returns the stage of a pending login: "code", "enrol" or "device". A
     * pending login stored before stages existed has none and is read as
     * "code", as is any unknown value.
     *
     * @pending The struct getPendingTwoFactor() returned.
     */
    string function getTwoFactorStage( required struct pending ) {

        if ( !arguments.pending.keyExists( "stage" ) || !isSimpleValue( arguments.pending.stage ) ) {
            return variables.STAGE_CODE;
        }

        if ( arguments.pending.stage == variables.STAGE_ENROL ) {
            return variables.STAGE_ENROL;
        }

        if ( arguments.pending.stage == variables.STAGE_DEVICE ) {
            return variables.STAGE_DEVICE;
        }

        return variables.STAGE_CODE;

    }


    /**
     * hasTwoFactorEnrolment
     *
     * Returns true when required set-up at login is switched on: a two-factor
     * provider is set, and either `twoFactor.enrolment.event` names the host's
     * set-up page or `twoFactor.enrolment.enabled` turns on the built-in one
     * (see getTwoFactorEnrolmentPage()). The setting is the switch, so a
     * provider that lacks `requiresEnrolment()` is an error, never silently
     * skipped.
     */
    boolean function hasTwoFactorEnrolment() {
        return len( getTwoFactorEnrolmentPage() ) > 0;
    }


    /**
     * getTwoFactorEnrolmentPage
     *
     * Names the set-up page required set-up at login uses: "event" (the host's
     * own page, `twoFactor.enrolment.event`), "builtin" (the module's page at
     * /login/two-factor/setup/) or "" (required set-up is off).
     *
     * `event` wins when set, so a 4.2 host keeps its page. The built-in page
     * needs the provider's `ITwoFactorEnrolmentSteps` methods. Without them
     * set-up stays OFF and an error is logged once: unlike `requiresEnrolment()`,
     * a missing step method cannot weaken a login, it can only make the page
     * unusable, and a page nobody can finish would lock every held user out.
     */
    string function getTwoFactorEnrolmentPage() {

        if ( !hasTwoFactorProvider() ) {
            return "";
        }

        if ( len( trim( settings.twoFactor.enrolment.event ) ) ) {
            return "event";
        }

        var enabled = settings.twoFactor.enrolment.keyExists( "enabled" ) &&
            isBoolean( settings.twoFactor.enrolment.enabled ) &&
            settings.twoFactor.enrolment.enabled;

        if ( !enabled ) {
            return "";
        }

        return hasTwoFactorEnrolmentSteps() ? "builtin" : "";

    }


    /**
     * auditTwoFactorEnrolment
     *
     * Checks the required set-up settings once at boot (ModuleConfig's
     * `afterAspectsLoad`), so a provider without the step methods shows up in
     * the log before anyone logs in. Never throws. Returns what
     * getTwoFactorEnrolmentPage() answered.
     */
    string function auditTwoFactorEnrolment() {
        try {
            return getTwoFactorEnrolmentPage();
        } catch ( any e ) {
            logger.error( "login: could not check the two-factor set-up settings at boot. Cause: #e.type# - #e.message#" );
            return "";
        }
    }


    /**
     * hasTwoFactorEnrolmentSteps
     *
     * True when the provider has every `ITwoFactorEnrolmentSteps` method the
     * built-in set-up page calls. Logs an error once per provider when it does
     * not. A provider that cannot be built answers true, so the login fails
     * closed at the provider's next call instead of skipping set-up.
     */
    private boolean function hasTwoFactorEnrolmentSteps() {

        var provider = "";

        try {
            provider = getTwoFactorProvider();
        } catch ( any e ) {
            return true;
        }

        var missing = [];

        for ( var name in listToArray( variables.ENROLMENT_STEP_METHODS ) ) {
            if ( !structKeyExists( provider, name ) ) {
                missing.append( name );
            }
        }

        if ( missing.len() ) {
            warnOnce(
                "enrolmentSteps:#settings.twoFactor.provider#",
                "login: twoFactor.enrolment.enabled is true, but the two-factor provider '#settings.twoFactor.provider#' has no #arrayToList( missing, ', ' )# (cblogin.interfaces.ITwoFactorEnrolmentSteps). Required set-up at login is OFF until it does, or until twoFactor.enrolment.event names your own set-up page.",
                "error"
            );
            return false;
        }

        return true;

    }


    /**
     * requiresTwoFactorEnrolment
     *
     * Asks the provider whether this user must set up a method before the
     * login can end. Returns false when required set-up is switched off.
     *
     * FAILS CLOSED. A provider that is missing `requiresEnrolment()`, throws,
     * or returns anything but a boolean throws `twoFactorUnavailable`, and
     * the login is refused. Answering false would log the user in on the
     * first step alone.
     *
     * @user    The user who passed the first step.
     * @context How the user got this far, for example `{ via: "password" }`.
     */
    boolean function requiresTwoFactorEnrolment( required any user, required struct context ) {

        if ( !hasTwoFactorEnrolment() ) {
            return false;
        }

        var required = "";

        try {
            required = getTwoFactorProvider().requiresEnrolment( arguments.user, arguments.context );
        } catch ( any e ) {
            logger.error(
                "login: the two-factor provider '#settings.twoFactor.provider#' failed in requiresEnrolment(); the login was refused. Cause: #e.type# - #e.message#",
                e
            );
            throw(
                type    = "twoFactorUnavailable",
                message = "The two-factor provider failed."
            );
        }

        // Only true or false: guessing at "yes" or 1 could switch set-up off.
        if ( isNull( required ) || !isStrictBoolean( required ) ) {
            logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' did not return true or false from requiresEnrolment(); the login was refused." );
            throw(
                type    = "twoFactorUnavailable",
                message = "The two-factor provider returned an invalid result."
            );
        }

        return required ? true : false;

    }


    /**
     * beginTwoFactorEnrolment
     *
     * Moves the pending login to the enrol stage, after the user passed the
     * code page and the provider still requires set-up. Internal: only
     * handlers/TwoFactor.cfc calls it.
     *
     * The stage gets a fresh `enrolmentId` and a FIXED expiry of
     * `twoFactor.enrolment.pendingSeconds` from now. Nothing extends it, so
     * a set-up page left open on a shared computer closes by itself.
     *
     * @verifiedMethodId The id of the method whose code was just accepted.
     */
    void function beginTwoFactorEnrolment( required string verifiedMethodId ) {

        var pending = getPendingTwoFactor();

        // Only a two-factor code leads to set-up. A device sign-in code proves the
        // inbox, not a second factor, so it must never open the set-up page.
        if ( pending.isEmpty() || getTwoFactorStage( pending ) != variables.STAGE_CODE ) {
            return;
        }

        pending.append( enrolmentStage( arguments.verifiedMethodId ) );

        getPendingStorage().set( variables.PENDING_TWO_FACTOR_KEY, pending );

    }


    /**
     * getPendingEnrolment
     *
     * The host's ONLY way to learn who is setting up two-factor login during
     * a pending login. Host set-up pages must use this, never cbAuth's user:
     * nobody is logged in yet.
     *
     * Returns `{ user, via, verifiedMethodId, enrolmentId, expiresAt }`, or
     * `{}` when there is nothing to set up. `verifiedMethodId` is empty when
     * no code was asked for (the provider allowed set-up after the first step).
     *
     * Returns `{}` and clears the pending login when someone is logged in (a
     * stale pending login must not act inside another session), when the
     * user no longer exists, or when `canAuthenticate()` refuses them. Returns
     * `{}` and keeps it when it is not in the enrol stage, or when
     * `enrolmentId` is given and does not match. Host forms post the id back,
     * so a password typed in a second tab cannot swap the account between
     * two set-up steps.
     *
     * @enrolmentId The id the host's page was drawn with. Empty skips the check:
     *              use that only to draw the first page.
     */
    struct function getPendingEnrolment( string enrolmentId = "" ) {

        if ( isLoggedIn() ) {
            clearPendingTwoFactor();
            return {};
        }

        var pending = getPendingTwoFactor();

        if ( pending.isEmpty() || getTwoFactorStage( pending ) != variables.STAGE_ENROL ) {
            return {};
        }

        // Case-sensitive: the id is base64url.
        if (
            len( arguments.enrolmentId ) &&
            ( !pending.keyExists( "enrolmentId" ) || compare( arguments.enrolmentId, pending.enrolmentId ) != 0 )
        ) {
            return {};
        }

        var user = getPendingTwoFactorUser( pending );

        if ( !user.isLoaded() || !user.canAuthenticate() ) {
            clearPendingTwoFactor();
            return {};
        }

        return {
            "user"             : user,
            "via"              : pending.via,
            "verifiedMethodId" : pending.keyExists( "verifiedMethodId" ) ? pending.verifiedMethodId : "",
            "enrolmentId"      : pending.enrolmentId,
            "expiresAt"        : pending.expiresAt
        };

    }


    /**
     * finishTwoFactorEnrolment
     *
     * Ends a pending login once the host has set up a method. Internal: only
     * `TwoFactor.finish` calls it, because the handler announces the login and
     * relocates.
     *
     * The login ends only when the provider answers exactly false to
     * `requiresEnrolment()`. Otherwise `twoFactorEnrolmentIncomplete` is
     * thrown and the pending login stays. A provider failure throws
     * `twoFactorUnavailable`; a denied user throws `notAuthenticatable`.
     *
     * Returns `{ user, target }`: who was logged in, and the return target
     * kept since the first step ("" for the default).
     *
     * @enrolmentId The id posted by the host's set-up page.
     */
    struct function finishTwoFactorEnrolment( required string enrolmentId ) {

        var pending = getPendingTwoFactor();

        // Case-sensitive: the id is base64url. An empty id never matches.
        if (
            pending.isEmpty() ||
            getTwoFactorStage( pending ) != variables.STAGE_ENROL ||
            !len( arguments.enrolmentId ) ||
            !pending.keyExists( "enrolmentId" ) ||
            compare( arguments.enrolmentId, pending.enrolmentId ) != 0
        ) {
            throw(
                type    = "twoFactorEnrolmentIncomplete",
                message = "There is no two-factor set-up to finish."
            );
        }

        var user = getPendingTwoFactorUser( pending );

        if ( !user.isLoaded() ) {
            clearPendingTwoFactor();
            throw(
                type    = "twoFactorEnrolmentIncomplete",
                message = "The account no longer exists."
            );
        }

        // Before asking the provider, so a suspended user is told the same way as on the code page.
        if ( !user.canAuthenticate() ) {
            clearPendingTwoFactor();
            throw(
                type    = "notAuthenticatable",
                message = "User is not allowed to authenticate at this time."
            );
        }

        if ( requiresTwoFactorEnrolment( user, { "via" : pending.via } ) ) {
            throw(
                type    = "twoFactorEnrolmentIncomplete",
                message = "Two-factor set-up is not finished."
            );
        }

        completeLogin( user, {
            "via"        : pending.via,
            "rememberMe" : pending.rememberMe
        } );

        return {
            "user"   : user,
            "target" : pending.target
        };

    }


    /**
     * enrolmentStage
     *
     * Returns the pending-login keys of the enrol stage: a fresh id and a
     * fixed expiry.
     *
     * @verifiedMethodId The method whose code was accepted, or "" when none was asked for.
     */
    private struct function enrolmentStage( required string verifiedMethodId ) {
        return {
            "stage"            : variables.STAGE_ENROL,
            "enrolmentId"      : randomBase64Url(),
            "verifiedMethodId" : arguments.verifiedMethodId,
            "expiresAt"        : epochSeconds() + settings.twoFactor.enrolment.pendingSeconds
        };
    }


    /**
     * isStrictBoolean
     *
     * True only for a real true or false. CFML also calls "yes", "no" and
     * numbers boolean; from a provider those are a bug. A real boolean is
     * accepted by type too: on Adobe a comparison or `!x` gives a
     * java.lang.Boolean whose string form is "YES" or "NO". compareNoCase(),
     * not listFindNoCase(): BoxLang's list search matches "yes" against "true".
     *
     * @value The value a provider returned.
     */
    private boolean function isStrictBoolean( required any value ) {
        return isSimpleValue( arguments.value ) && isBoolean( arguments.value ) && (
            compareNoCase( toString( arguments.value ), "true" ) == 0 ||
            compareNoCase( toString( arguments.value ), "false" ) == 0 ||
            isInstanceOf( arguments.value, "java.lang.Boolean" )
        );
    }


    /**
     * secondsUntil
     *
     * Seconds left until an expiry in epoch seconds (never below 0). The set-up
     * page uses it to say when the sign-in expires.
     *
     * @expiresAt Seconds since 1970, as getPendingEnrolment() returns it.
     */
    numeric function secondsUntil( required numeric expiresAt ) {
        return max( 0, arguments.expiresAt - epochSeconds() );
    }


    /**
     * getTwoFactorEnrolmentMethods
     *
     * Asks the provider which methods this user can set up on the built-in
     * set-up page, in a fixed shape: `{ id, label, description, destination,
     * recommended }`, recommended first. `destination` is "", "phone" or
     * "email".
     *
     * FAILS CLOSED: a provider that throws or returns a malformed list throws
     * `twoFactorUnavailable`.
     *
     * @user    The user setting up two-factor login.
     * @context How the user got this far, for example `{ via: "password" }`.
     */
    array function getTwoFactorEnrolmentMethods( required any user, required struct context ) {

        var methods = "";

        try {
            methods = getTwoFactorProvider().getEnrolmentMethods( arguments.user, arguments.context );
        } catch ( any e ) {
            logger.error(
                "login: the two-factor provider '#settings.twoFactor.provider#' failed in getEnrolmentMethods(). Cause: #e.type# - #e.message#",
                e
            );
            throwTwoFactorUnavailable();
        }

        if ( isNull( methods ) || !isArray( methods ) ) {
            logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' did not return an array from getEnrolmentMethods()." );
            throwTwoFactorUnavailable();
        }

        var recommended = [];
        var others      = [];

        for ( var method in methods ) {

            if (
                isNull( method ) ||
                !isStruct( method ) ||
                !method.keyExists( "id" ) ||
                !isSimpleValue( method.id ) ||
                !reFind( "^[A-Za-z0-9_-]{1,50}$", method.id )
            ) {
                logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' returned a set-up method without a valid id." );
                throwTwoFactorUnavailable();
            }

            var destination = ( method.keyExists( "destination" ) && isSimpleValue( method.destination ) ) ? lCase( trim( method.destination ) ) : "";

            var clean = {
                "id"          : toString( method.id ),
                "label"       : simpleText( method, "label", toString( method.id ) ),
                "description" : simpleText( method, "description", "" ),
                "destination" : listFind( "phone,email", destination ) ? destination : "",
                "recommended" : ( method.keyExists( "recommended" ) && isBoolean( method.recommended ) && method.recommended ) ? true : false
            };

            if ( clean.recommended ) {
                recommended.append( clean );
            } else {
                others.append( clean );
            }

        }

        recommended.append( others, true );
        return recommended;

    }


    /**
     * startTwoFactorEnrolmentStep
     *
     * Starts setting up one method on the built-in set-up page and holds the
     * step in the session under the pending login's `enrolmentId`, so a
     * wrong code shows the same QR code again. Starting another method
     * replaces it. Returns the step (see normaliseEnrolmentStep()).
     *
     * Throws `twoFactorInvalidDestination` (its message is the provider's, safe
     * to show) when the provider refused the phone number, and
     * `twoFactorUnavailable` when the provider failed.
     *
     * @enrolment   The struct getPendingEnrolment() returned.
     * @methodId    A method id from getTwoFactorEnrolmentMethods().
     * @destination The phone number the user typed, or "".
     */
    struct function startTwoFactorEnrolmentStep( required struct enrolment, required string methodId, string destination = "" ) {

        var step = "";

        try {
            step = getTwoFactorProvider().startEnrolment( arguments.enrolment.user, arguments.methodId, arguments.destination );
        } catch ( any e ) {
            // The interface's one user-facing error. Matched by name because the type is the provider's.
            if ( reFindNoCase( "(^|\.)InvalidDestination$", e.type ) ) {
                throw(
                    type    = "twoFactorInvalidDestination",
                    message = len( trim( e.message ) ) ? left( trim( e.message ), 300 ) : "That destination cannot be used."
                );
            }
            logger.error(
                "login: the two-factor provider '#settings.twoFactor.provider#' failed in startEnrolment(). Cause: #e.type# - #e.message#",
                e
            );
            throwTwoFactorUnavailable();
        }

        var clean = normaliseEnrolmentStep( isNull( step ) ? "" : step, arguments.methodId );

        // Simple values only, so any session storage backend keeps it. The typed
        // destination is kept for Resend; only the masked one is ever shown.
        getPendingStorage().set( variables.ENROLMENT_STEP_KEY, {
            "enrolmentId"      : arguments.enrolment.enrolmentId,
            "destinationInput" : arguments.destination,
            "step"             : clean
        } );

        return clean;

    }


    /**
     * resendTwoFactorEnrolmentStep
     *
     * Asks the provider to start the held step's method again (a new code),
     * with the destination the user typed. Returns the new step. Throws
     * `twoFactorEnrolmentIncomplete` when no step that allows a resend is held
     * for this enrolment, and otherwise what startTwoFactorEnrolmentStep() throws.
     *
     * @enrolment The struct getPendingEnrolment() returned.
     */
    struct function resendTwoFactorEnrolmentStep( required struct enrolment ) {

        var held = getHeldEnrolmentStep( arguments.enrolment.enrolmentId );

        if ( held.isEmpty() || !held.step.canResend ) {
            throw( type = "twoFactorEnrolmentIncomplete", message = "There is no code to send again." );
        }

        return startTwoFactorEnrolmentStep( arguments.enrolment, held.step.methodId, held.destinationInput );

    }


    /**
     * getTwoFactorEnrolmentStep
     *
     * The step the built-in set-up page is showing for this enrolment, or `{}`
     * when there is none or it belongs to another pending login.
     *
     * @enrolmentId The pending login's enrolmentId.
     */
    struct function getTwoFactorEnrolmentStep( required string enrolmentId ) {
        var held = getHeldEnrolmentStep( arguments.enrolmentId );
        return held.isEmpty() ? {} : held.step;
    }


    /**
     * clearTwoFactorEnrolmentStep
     *
     * Forgets the held set-up step, so the page shows the method picker again.
     */
    void function clearTwoFactorEnrolmentStep() {
        getPendingStorage().delete( variables.ENROLMENT_STEP_KEY );
    }


    /**
     * confirmTwoFactorEnrolmentStep
     *
     * Asks the provider to check the code for the held step. Returns
     * `{ confirmed, message, recoveryCodes }`. A confirmed step is forgotten;
     * the recovery codes are returned once and never stored. A wrong code
     * keeps the step, so the page shows the same QR code again.
     *
     * Throws `twoFactorEnrolmentIncomplete` when no step is held for this
     * enrolment, and `twoFactorUnavailable` when the provider fails or answers
     * in the wrong shape.
     *
     * @enrolment The struct getPendingEnrolment() returned.
     * @code      The submitted code, trimmed, at most 64 characters.
     */
    struct function confirmTwoFactorEnrolmentStep( required struct enrolment, required string code ) {

        var held = getHeldEnrolmentStep( arguments.enrolment.enrolmentId );

        if ( held.isEmpty() ) {
            throw( type = "twoFactorEnrolmentIncomplete", message = "There is no set-up step to confirm." );
        }

        var result = "";

        try {
            result = getTwoFactorProvider().confirmEnrolment( arguments.enrolment.user, held.step.methodId, arguments.code );
        } catch ( any e ) {
            logger.error(
                "login: the two-factor provider '#settings.twoFactor.provider#' failed in confirmEnrolment(). Cause: #e.type# - #e.message#",
                e
            );
            throwTwoFactorUnavailable();
        }

        if (
            isNull( result ) ||
            !isStruct( result ) ||
            !result.keyExists( "confirmed" ) ||
            isNull( result.confirmed ) ||
            !isStrictBoolean( result.confirmed )
        ) {
            logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' did not return { confirmed: true or false } from confirmEnrolment()." );
            throwTwoFactorUnavailable();
        }

        var codes = [];

        if ( result.keyExists( "recoveryCodes" ) && !isNull( result.recoveryCodes ) ) {
            if ( isArray( result.recoveryCodes ) ) {
                for ( var item in result.recoveryCodes ) {
                    if ( !isNull( item ) && isSimpleValue( item ) && len( trim( item ) ) ) {
                        codes.append( left( trim( toString( item ) ), 100 ) );
                    }
                }
            } else {
                logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' returned recoveryCodes that are not an array from confirmEnrolment(); none were shown." );
            }
        }

        var confirmed = result.confirmed ? true : false;

        if ( confirmed ) {
            clearTwoFactorEnrolmentStep();
        }

        return {
            "confirmed"     : confirmed,
            "message"       : left( simpleText( result, "message", "" ), 300 ),
            "recoveryCodes" : confirmed ? codes : []
        };

    }


    /**
     * getHeldEnrolmentStep
     *
     * The held `{ enrolmentId, destinationInput, step }`, or `{}` when there is
     * none or its enrolmentId does not match (compared case-sensitively).
     *
     * @enrolmentId The pending login's enrolmentId.
     */
    private struct function getHeldEnrolmentStep( required string enrolmentId ) {

        var held = getPendingStorage().get( variables.ENROLMENT_STEP_KEY, {} );

        if (
            isNull( held ) ||
            !isStruct( held ) ||
            !held.keyExists( "enrolmentId" ) ||
            !held.keyExists( "step" ) ||
            !isStruct( held.step ) ||
            !len( arguments.enrolmentId ) ||
            compare( held.enrolmentId, arguments.enrolmentId ) != 0
        ) {
            return {};
        }

        if ( !held.keyExists( "destinationInput" ) ) {
            held[ "destinationInput" ] = "";
        }

        return held;

    }


    /**
     * normaliseEnrolmentStep
     *
     * Checks a provider's step and returns it in a fixed shape: `{ kind,
     * methodId, title, prompt, secret, otpAuthUri, destination, numeric,
     * canResend, sent }`. A step that cannot be shown safely throws
     * `twoFactorUnavailable`: a "scan" step needs a secret and an
     * `otpauth://` URI, and the step must belong to the method asked for.
     *
     * @step     What the provider's startEnrolment() returned.
     * @methodId The method that was asked for.
     */
    private struct function normaliseEnrolmentStep( required any step, required string methodId ) {

        if ( !isStruct( arguments.step ) ) {
            logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' did not return a struct from startEnrolment()." );
            throwTwoFactorUnavailable();
        }

        var kind = ( arguments.step.keyExists( "kind" ) && isSimpleValue( arguments.step.kind ) ) ? lCase( trim( arguments.step.kind ) ) : "";

        if ( !listFind( "scan,code", kind ) ) {
            logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' returned a step whose kind is not ""scan"" or ""code""." );
            throwTwoFactorUnavailable();
        }

        if (
            arguments.step.keyExists( "methodId" ) &&
            ( !isSimpleValue( arguments.step.methodId ) || compare( arguments.step.methodId, arguments.methodId ) != 0 )
        ) {
            logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' returned a step for another method." );
            throwTwoFactorUnavailable();
        }

        var clean = {
            "kind"        : kind,
            "methodId"    : arguments.methodId,
            "title"       : simpleText( arguments.step, "title", kind == "scan" ? "Scan the QR code" : "Enter the code we sent" ),
            "prompt"      : simpleText( arguments.step, "prompt", kind == "scan" ? "Scan this QR code with your authenticator app, then enter the code it shows." : "Enter the code we sent you." ),
            "secret"      : simpleText( arguments.step, "secret", "" ),
            "otpAuthUri"  : simpleText( arguments.step, "otpAuthUri", "" ),
            "destination" : simpleText( arguments.step, "destination", "" ),
            "numeric"     : ( arguments.step.keyExists( "numeric" ) && isBoolean( arguments.step.numeric ) && !arguments.step.numeric ) ? false : true,
            "canResend"   : ( arguments.step.keyExists( "canResend" ) && isBoolean( arguments.step.canResend ) && arguments.step.canResend ) ? true : false,
            "sent"        : ( arguments.step.keyExists( "sent" ) && isBoolean( arguments.step.sent ) && arguments.step.sent ) ? true : false
        };

        // The URI becomes a QR code an authenticator app trusts, so only the one scheme.
        if (
            kind == "scan" &&
            ( !len( clean.secret ) || !reFindNoCase( "^otpauth://[^\s]+$", clean.otpAuthUri ) )
        ) {
            logger.error( "login: the two-factor provider '#settings.twoFactor.provider#' returned a scan step without a secret and an otpauth:// URI." );
            throwTwoFactorUnavailable();
        }

        if ( kind == "code" ) {
            clean.otpAuthUri = "";
        }

        return clean;

    }


    /**
     * simpleText
     *
     * A trimmed simple value from a provider struct, or the fallback when the
     * key is missing, empty or not a simple value.
     *
     * @source   The provider's struct.
     * @key      The key to read.
     * @fallback What to use instead.
     */
    private string function simpleText( required struct source, required string key, required string fallback ) {
        if (
            !arguments.source.keyExists( arguments.key ) ||
            isNull( arguments.source[ arguments.key ] ) ||
            !isSimpleValue( arguments.source[ arguments.key ] ) ||
            !len( trim( arguments.source[ arguments.key ] ) )
        ) {
            return arguments.fallback;
        }
        return trim( toString( arguments.source[ arguments.key ] ) );
    }


    /**
     * throwTwoFactorUnavailable
     *
     * Throws `twoFactorUnavailable`, the provider-failed error. A bare type on
     * purpose: `catch( twoFactorUnavailable e )` would not match a dotted one.
     */
    private void function throwTwoFactorUnavailable() {
        throw( type = "twoFactorUnavailable", message = "The two-factor provider failed." );
    }


    /**
     * startDeviceVerificationIfRequired
     *
     * Starts device verification for a user who passed the password step and
     * has no second step (the caller checked two-factor first). When the
     * feature is on, the host allows the user, and this browser is not a known
     * device for them, it emails a sign-in code, stores a pending login in the
     * device stage and returns true. The caller relocates to the code page;
     * nobody is logged in.
     *
     * Returns false in every other case, and the caller logs the user in as
     * usual. A denied user returns false before any email, so the caller's own
     * `canAuthenticate()` check refuses them.
     *
     * FAILS OPEN when the code cannot be sent (the mailer reports an error or
     * throws, or the username is not an email address): an error is logged, an
     * audit row written, and false returned, so a broken mailer cannot lock
     * every user out. FAILS CLOSED when the user was sent too many codes:
     * `deviceCodeLimited` is thrown. Letting them in would turn the send cap
     * into a way around the check.
     *
     * @user    The user who passed the password step.
     * @context `via` names the first step; `target` and `rememberMe` are
     *          carried to the end of the code step.
     */
    boolean function startDeviceVerificationIfRequired( required any user, struct context = {} ) {

        if ( !deviceVerification.isEnabled() || !arguments.user.canAuthenticate() ) {
            return false;
        }

        if ( deviceVerification.isKnownDevice( arguments.user ) ) {
            return false;
        }

        if ( !isValid( "email", arguments.user.getUsername() ) ) {
            failDeviceCheckOpen( arguments.user, "the username is not an email address" );
            return false;
        }

        if ( !deviceVerification.allowSend( arguments.user ) ) {
            // A bare type on purpose, like twoFactorRequired.
            throw(
                type    = "deviceCodeLimited",
                message = "Too many sign-in codes were sent to this user."
            );
        }

        var code = deviceVerification.newCode();

        if ( !sendDeviceCode( arguments.user, code.code ) ) {
            failDeviceCheckOpen( arguments.user, "the code email could not be sent" );
            return false;
        }

        // Stored only after the email went out, so a failed send leaves no pending login.
        storePendingLogin(
            arguments.user,
            ( arguments.context.keyExists( "via" ) && isSimpleValue( arguments.context.via ) && len( arguments.context.via ) ) ? arguments.context.via : "password",
            arguments.context,
            {
                "stage"     : variables.STAGE_DEVICE,
                "expiresAt" : epochSeconds() + deviceVerification.getCodeSeconds()
            }
        );

        holdDeviceCode( code.hash );

        return true;

    }


    /**
     * verifyDeviceCode
     *
     * Checks a sign-in code against the pending login in the device stage.
     * Returns `{ result, user, pending }`, where `result` is:
     *
     * | result      | meaning                                                         |
     * | ----------- | --------------------------------------------------------------- |
     * | `ok`        | the code is right; it is deleted, so it works once              |
     * | `wrong`     | the code is wrong; tries remain                                 |
     * | `exhausted` | the code is wrong and it was the last try; the pending login ended |
     * | `missing`   | nothing to verify (no, expired or another stage's pending login, or the user is gone) |
     *
     * Every call counts as a try, written BEFORE the comparison and under a
     * lock per user, so parallel guesses cannot share one count. Logging the
     * user in is the caller's job (`completeLogin()`), as are announcements.
     *
     * @code The submitted code.
     */
    struct function verifyDeviceCode( required string code ) {

        var outcome = { "result" : "missing", "user" : "", "pending" : {} };
        var pending = getPendingTwoFactor();

        if ( pending.isEmpty() || getTwoFactorStage( pending ) != variables.STAGE_DEVICE ) {
            return outcome;
        }

        var user = getPendingTwoFactorUser( pending );

        if ( !user.isLoaded() ) {
            clearPendingTwoFactor();
            return outcome;
        }

        outcome.user    = user;
        outcome.pending = pending;

        var codeHash = deviceVerification.hashSignInCode( trim( arguments.code ) );

        // No return inside the lock: engines differ on leaving a lock body early.
        lock name="cblogin-device-code-#pending.userId#" type="exclusive" timeout="5" {

            var held = getPendingStorage().get( variables.DEVICE_CODE_KEY, {} );

            if ( isNull( held ) || !isStruct( held ) || !held.keyExists( "codeHash" ) || !held.keyExists( "attempts" ) || !isNumeric( held.attempts ) ) {
                clearPendingTwoFactor();
                outcome.user = "";
            } else {

                // Count the try first: a crash or a parallel request can never skip it.
                held.attempts = held.attempts + 1;
                getPendingStorage().set( variables.DEVICE_CODE_KEY, held );

                if ( compare( held.codeHash, codeHash ) == 0 ) {
                    // Single use: gone before the login is even finished.
                    getPendingStorage().delete( variables.DEVICE_CODE_KEY );
                    outcome.result = "ok";
                } else if ( held.attempts >= variables.DEVICE_CODE_ATTEMPTS ) {
                    clearPendingTwoFactor();
                    outcome.result = "exhausted";
                } else {
                    outcome.result = "wrong";
                }

            }

        }

        return outcome;

    }


    /**
     * resendDeviceCode
     *
     * Emails a new sign-in code for the pending login in the device stage. The
     * new code replaces the old one, gets the full number of tries, and the
     * pending login gets a fresh `deviceVerification.codeMinutes`. Returns:
     *
     * - `sent`: a new code is on its way.
     * - `limited`: the user was sent too many codes; nothing was sent.
     * - `failed`: the email could not be sent. The pending login stays, so the
     *   user can try again; a failed resend never lets anyone in.
     * - `missing`: there is no pending login in the device stage.
     */
    string function resendDeviceCode() {

        var pending = getPendingTwoFactor();

        if ( pending.isEmpty() || getTwoFactorStage( pending ) != variables.STAGE_DEVICE ) {
            return "missing";
        }

        var user = getPendingTwoFactorUser( pending );

        if ( !user.isLoaded() || !user.canAuthenticate() ) {
            clearPendingTwoFactor();
            return "missing";
        }

        if ( !deviceVerification.allowSend( user ) ) {
            return "limited";
        }

        var code = deviceVerification.newCode();

        if ( !sendDeviceCode( user, code.code ) ) {
            return "failed";
        }

        holdDeviceCode( code.hash );

        // The expiry is not in the editable allowlist, so it is written here.
        pending.expiresAt = epochSeconds() + deviceVerification.getCodeSeconds();
        getPendingStorage().set( variables.PENDING_TWO_FACTOR_KEY, pending );

        return "sent";

    }


    /**
     * revokeKnownDevices
     *
     * The one place known devices are revoked: removes every known device of
     * this user through the store's `revokeAll()`, so their next sign-in from
     * any browser asks for a code. The module calls it after a password reset.
     * A host's own password-change screen should call it too.
     *
     * Does nothing and returns false when no store is configured. Returns
     * false and logs an error when the store fails: by then the password is
     * already saved, so the caller must not undo it. Returns true when the
     * devices were revoked. Writes no audit row; the caller does.
     *
     * @user The user whose devices are revoked.
     */
    boolean function revokeKnownDevices( required any user ) {

        // Revoke whenever a store is set, even with the feature switched off for now,
        // so turning it back on cannot bring back a device from before the change.
        if ( !len( trim( settings.deviceVerification.store ) ) ) {
            return false;
        }

        try {
            deviceVerification.revokeAll( arguments.user );
            return true;
        } catch ( any e ) {
            logger.error(
                "login: could not revoke the known devices of '#arguments.user.getUsername()#' after a password change. Cause: #e.type# - #e.message#",
                e
            );
            return false;
        }

    }


    /**
     * getDeviceCodeAddress
     *
     * Returns the address a pending login's sign-in code went to, partly
     * hidden for the code page (`d•••@example.com`).
     *
     * @user The pending login's user.
     */
    string function getDeviceCodeAddress( required any user ) {
        return deviceVerification.maskEmail( arguments.user.getUsername() );
    }


    /**
     * sendDeviceCode
     *
     * Emails a sign-in code to the user's username (the module's address for
     * the user, as for password resets). Returns false when the mailer reports
     * an error or throws. The code never reaches a log line.
     *
     * @user The user the code is for.
     * @code The 6-digit code.
     */
    private boolean function sendDeviceCode( required any user, required string code ) {

        try {

            var emailBody = renderEmailBody( settings.views.emailDeviceCode, {
                user    = arguments.user,
                code    = arguments.code,
                minutes = settings.deviceVerification.codeMinutes
            } );

            var email = getMailService().newMail(
                to      = arguments.user.getUsername(),
                from    = settings.email.from,
                subject = settings.deviceVerification.emailSubject,
                type    = settings.email.type,
                body    = emailBody
            );

            return logMailResult( getMailService().send( email ), "sign-in code email to #arguments.user.getUsername()#" );

        } catch ( any e ) {
            logger.error(
                "login: the sign-in code email to '#arguments.user.getUsername()#' could not be sent. Cause: #e.type# - #e.message#",
                e
            );
            return false;
        }

    }


    /**
     * holdDeviceCode
     *
     * Keeps a new sign-in code's hash for the pending login, with no tries used.
     *
     * @codeHash The code's hash from `DeviceVerification.newCode()`.
     */
    private void function holdDeviceCode( required string codeHash ) {
        getPendingStorage().set( variables.DEVICE_CODE_KEY, {
            "codeHash" : arguments.codeHash,
            "attempts" : 0
        } );
    }


    /**
     * failDeviceCheckOpen
     *
     * Lets a sign-in through without a device check because the code could
     * not be sent: logs an error and writes an audit row that does not count
     * toward throttling. The row holds no code.
     *
     * @user   The user who is let in.
     * @reason Why the check was skipped.
     */
    private void function failDeviceCheckOpen( required any user, required string reason ) {

        logger.error( "login: device verification was skipped for '#arguments.user.getUsername()#' because #arguments.reason#; the sign-in continues without a code." );

        createAttempt(
            username = arguments.user.getUsername(),
            success  = true,
            event    = getRequestContext().getCurrentEvent(),
            message  = "Device check skipped: #arguments.reason#"
        );

    }


    /**
     * hasPasskeyProvider
     *
     * Returns true when the host named a provider in `passkeys.provider`.
     */
    boolean function hasPasskeyProvider() {
        return len( trim( settings.passkeys.provider ) ) > 0;
    }


    /**
     * issuePasskeyOptions
     *
     * Asks the provider for sign-in options and remembers their challenge in
     * the session, so `verifyPasskey()` can accept it once. Returns `{}` when
     * passkeys are off or the provider fails.
     *
     * FAILS SOFT. A broken provider here only hides the passkey button: the
     * password form must keep working. Verifying fails closed instead.
     */
    struct function issuePasskeyOptions() {

        if ( !hasPasskeyProvider() ) {
            return {};
        }

        var options = "";

        try {
            options = getPasskeyProvider().getAuthenticationOptions();
        } catch ( any e ) {
            logger.error(
                "login: the passkey provider '#settings.passkeys.provider#' failed in getAuthenticationOptions(); the passkey button was hidden. Cause: #e.type# - #e.message#",
                e
            );
            return {};
        }

        if (
            isNull( options ) ||
            !isStruct( options ) ||
            !options.keyExists( "challenge" ) ||
            !isValidPasskeyChallenge( options.challenge )
        ) {
            logger.error( "login: the passkey provider '#settings.passkeys.provider#' returned options without a base64url challenge; the passkey button was hidden." );
            return {};
        }

        rememberPasskeyChallenge( options.challenge );

        return options;

    }


    /**
     * verifyPasskey
     *
     * Checks a passkey sign-in and returns the user it belongs to. Nobody is
     * logged in here; the caller finishes through `completeLogin()`.
     *
     * The challenge is removed BEFORE the provider is asked, so it is single
     * use whatever the provider does. A sign-in without user verification is
     * refused: a passkey login skips the two-factor step, so it must already
     * be two factors (the device plus a PIN or biometric).
     *
     * Throws `passkeyRejected` (counts as a failed attempt; the message is the
     * reason, for the audit log only) or `passkeyUnavailable` (the provider is
     * broken; not counted). A deleted user is a rejection, like a bad signature.
     *
     * @credential The browser's PublicKeyCredential as JSON (already checked for shape).
     * @challenge  The challenge the page was given for this attempt.
     */
    any function verifyPasskey( required struct credential, required string challenge ) {

        if ( !takePasskeyChallenge( arguments.challenge ) ) {
            throwPasskeyRejected( "Passkey challenge unknown or expired" );
        }

        var result = "";

        try {
            result = getPasskeyProvider().verifyAuthentication( arguments.credential, arguments.challenge );
        } catch ( any e ) {
            logger.error(
                "login: the passkey provider '#settings.passkeys.provider#' failed in verifyAuthentication(); the sign-in was refused. Cause: #e.type# - #e.message#",
                e
            );
            throw( type = "passkeyUnavailable", message = "The passkey provider failed." );
        }

        if (
            isNull( result ) ||
            !isStruct( result ) ||
            !result.keyExists( "verified" ) || !isBoolean( result.verified ) ||
            !result.keyExists( "userVerified" ) || !isBoolean( result.userVerified ) ||
            !result.keyExists( "userId" ) || !isSimpleValue( result.userId )
        ) {
            logger.error( "login: the passkey provider '#settings.passkeys.provider#' returned a malformed result from verifyAuthentication(); the sign-in was refused." );
            throw( type = "passkeyUnavailable", message = "The passkey provider returned a malformed result." );
        }

        if ( !result.verified ) {
            var reason = ( result.keyExists( "reason" ) && isSimpleValue( result.reason ) && len( trim( result.reason ) ) )
                ? left( trim( result.reason ), 200 )
                : "rejected";
            throwPasskeyRejected( "Passkey rejected: #reason#" );
        }

        if ( !result.userVerified ) {
            throwPasskeyRejected( "Passkey rejected: user verification missing" );
        }

        if ( !len( trim( result.userId ) ) ) {
            throwPasskeyRejected( "Passkey rejected: no user id" );
        }

        var user = getUserService().retrieveUserById( trim( result.userId ) );

        if ( isNull( user ) || !user.isLoaded() ) {
            throwPasskeyRejected( "Passkey rejected: the credential's user no longer exists" );
        }

        return user;

    }


    /**
     * isValidPasskeyChallenge
     *
     * Returns true for a base64url string of a sensible length. Used on the
     * provider's options and on the challenge a browser posts back.
     *
     * @challenge The value to check.
     */
    boolean function isValidPasskeyChallenge( required any challenge ) {
        return isSimpleValue( arguments.challenge )
            && reFind( "^[A-Za-z0-9_-]{16,512}$", arguments.challenge ) > 0;
    }


    /**
     * rememberPasskeyChallenge
     *
     * Adds a challenge to the session's list of open ones. Several stay open
     * at once, so a second tab or a page restored by the back button still
     * works. The list is capped; the oldest drop out first.
     *
     * Stored as an array of `{ challenge, expiresAt }` rather than a struct
     * keyed by challenge, because struct keys are case-insensitive and a
     * base64url challenge is not.
     *
     * @challenge The base64url challenge to remember.
     */
    private void function rememberPasskeyChallenge( required string challenge ) {

        var open = getOpenPasskeyChallenges();

        open.append( {
            "challenge" : arguments.challenge,
            "expiresAt" : epochSeconds() + settings.passkeys.pendingSeconds
        } );

        while ( open.len() > variables.PASSKEY_CHALLENGE_LIMIT ) {
            open.deleteAt( 1 );
        }

        // Always write back: only a plain session scope keeps arrays by reference.
        getPendingStorage().set( variables.PASSKEY_CHALLENGES_KEY, open );

    }


    /**
     * takePasskeyChallenge
     *
     * Removes a challenge from the open list and returns true when it was
     * there and had not expired. Compared case-sensitively.
     *
     * @challenge The challenge the browser posted back.
     */
    private boolean function takePasskeyChallenge( required string challenge ) {

        if ( !isValidPasskeyChallenge( arguments.challenge ) ) {
            return false;
        }

        var open  = getOpenPasskeyChallenges();
        var found = false;
        var kept  = [];

        for ( var item in open ) {
            if ( !found && compare( item.challenge, arguments.challenge ) == 0 ) {
                found = true;
            } else {
                kept.append( item );
            }
        }

        getPendingStorage().set( variables.PASSKEY_CHALLENGES_KEY, kept );

        return found;

    }


    /**
     * getOpenPasskeyChallenges
     *
     * Returns the session's open challenges that have not expired, dropping
     * anything malformed.
     */
    private array function getOpenPasskeyChallenges() {

        var stored = getPendingStorage().get( variables.PASSKEY_CHALLENGES_KEY, [] );
        var now    = epochSeconds();

        if ( isNull( stored ) || !isArray( stored ) ) {
            return [];
        }

        return stored.filter( function( item ) {
            return isStruct( item )
                && item.keyExists( "challenge" ) && isSimpleValue( item.challenge )
                && item.keyExists( "expiresAt" ) && isNumeric( item.expiresAt )
                && item.expiresAt > now;
        } );

    }


    /**
     * throwPasskeyRejected
     *
     * Throws `passkeyRejected` with the reason as its message. A bare type on
     * purpose: `catch( passkeyRejected e )` would not match a dotted one.
     *
     * @reason Why the sign-in was refused, for the audit log only.
     */
    private void function throwPasskeyRejected( required string reason ) {
        throw( type = "passkeyRejected", message = arguments.reason );
    }


    /**
     * getPasskeyProvider
     *
     * Returns the host's passkey provider. Callers wrap this in a try:
     * WireBox throws when the configured name cannot be found.
     */
    private any function getPasskeyProvider() {
        return wirebox.getInstance( settings.passkeys.provider );
    }


    /**
     * hasSsoProvider
     *
     * Returns true when the host named a provider in `sso.provider`.
     */
    boolean function hasSsoProvider() {
        return len( trim( settings.sso.provider ) ) > 0;
    }


    /**
     * getSsoButtons
     *
     * Returns the provider's `[ { id, label } ]` list for the login page, or
     * `[]` when single sign-on is off or the provider fails. Entries with an
     * invalid id or label are dropped.
     *
     * FAILS SOFT. A broken provider here only hides the buttons: the password
     * form must keep working. Each problem is logged once, because this runs
     * on every login page. finishSso() fails closed instead.
     */
    array function getSsoButtons() {

        if ( !hasSsoProvider() ) {
            return [];
        }

        var providers = "";

        try {
            providers = getSsoProvider().getProviders( {} );
        } catch ( any e ) {
            warnOnce(
                "ssoGetProviders",
                "login: the SSO provider '#settings.sso.provider#' failed in getProviders(); the sign-in buttons were hidden. Cause: #e.type# - #e.message#",
                "error"
            );
            return [];
        }

        if ( isNull( providers ) || !isArray( providers ) ) {
            warnOnce( "ssoProvidersShape", "login: the SSO provider '#settings.sso.provider#' did not return an array from getProviders(); the sign-in buttons were hidden.", "error" );
            return [];
        }

        var result = [];

        for ( var item in providers ) {
            if (
                isStruct( item ) &&
                item.keyExists( "id" ) && isSimpleValue( item.id ) && reFind( "^[a-z0-9_-]{1,50}$", item.id ) &&
                item.keyExists( "label" ) && isSimpleValue( item.label ) && len( trim( item.label ) )
            ) {
                result.append( { "id" : toString( item.id ), "label" : trim( item.label ) } );
            } else {
                warnOnce( "ssoProviderEntry", "login: the SSO provider '#settings.sso.provider#' returned a button without a valid id or label; it was dropped." );
            }
        }

        return result;

    }


    /**
     * startSso
     *
     * Starts a single sign-on round trip and returns the identity provider URL
     * to send the browser to. It makes the one-time `state` value, asks the
     * provider for its URL, and stores the pending sign-in in the session:
     * `{ providerId, state, flow, callbackUrl, target, expiresAt }`. A new
     * start replaces an older pending sign-in.
     *
     * Throws `ssoRejected` for a provider id that is not on the login page
     * (counted), or `ssoUnavailable` when the provider fails or returns a
     * malformed answer (not counted).
     *
     * @providerId  The button the visitor chose.
     * @target      The safe post-login destination (already resolved).
     * @callbackUrl The callback URL, built from the trusted link origin.
     */
    string function startSso( required string providerId, required string target, required string callbackUrl ) {

        var known = false;
        for ( var button in getSsoButtons() ) {
            if ( compare( button.id, arguments.providerId ) == 0 ) {
                known = true;
            }
        }

        if ( !known ) {
            throwSsoRejected( "SSO rejected: unknown provider" );
        }

        var state  = randomBase64Url();
        var result = "";

        try {
            result = getSsoProvider().start( arguments.providerId, {
                "state"       : state,
                "callbackUrl" : arguments.callbackUrl
            } );
        } catch ( any e ) {
            logger.error(
                "login: the SSO provider '#settings.sso.provider#' failed in start(); the sign-in was refused. Cause: #e.type# - #e.message#",
                e
            );
            throw( type = "ssoUnavailable", message = "The SSO provider failed." );
        }

        // The URL must be absolute http(s) with no whitespace or control characters,
        // and must carry our state, or the callback could never match. `flow` must be
        // simple values, so the pending sign-in survives any session storage backend.
        if (
            isNull( result ) ||
            !isStruct( result ) ||
            !result.keyExists( "url" ) || !isSimpleValue( result.url ) ||
            !reFindNoCase( "^https?://[^/?##\s]+", result.url ) ||
            reFind( "[\x00-\x20\x7F]", result.url ) ||
            !find( state, result.url ) ||
            !result.keyExists( "flow" ) || !isStruct( result.flow ) ||
            !isSimpleStruct( result.flow )
        ) {
            logger.error( "login: the SSO provider '#settings.sso.provider#' returned a malformed result from start(); the sign-in was refused." );
            throw( type = "ssoUnavailable", message = "The SSO provider returned a malformed result." );
        }

        getPendingStorage().set( variables.PENDING_SSO_KEY, {
            "providerId"  : arguments.providerId,
            "state"       : state,
            "flow"        : duplicate( result.flow ),
            "callbackUrl" : arguments.callbackUrl,
            "target"      : arguments.target,
            "expiresAt"   : epochSeconds() + settings.sso.pendingSeconds
        } );

        return result.url;

    }


    /**
     * takePendingSso
     *
     * Removes the pending single sign-on from the session and returns it, or
     * `{}` when there is none, it is malformed, or it has expired. Removing it
     * first makes every callback single use, whatever happens next.
     */
    struct function takePendingSso() {

        var pending = getPendingStorage().get( variables.PENDING_SSO_KEY, {} );
        clearPendingSso();

        if (
            isNull( pending ) ||
            !isStruct( pending ) ||
            !pending.keyExists( "providerId" ) || !isSimpleValue( pending.providerId ) ||
            !pending.keyExists( "state" ) || !isSimpleValue( pending.state ) || !len( pending.state ) ||
            !pending.keyExists( "flow" ) || !isStruct( pending.flow ) ||
            !pending.keyExists( "callbackUrl" ) || !isSimpleValue( pending.callbackUrl ) ||
            !pending.keyExists( "target" ) || !isSimpleValue( pending.target ) ||
            !pending.keyExists( "expiresAt" ) || !isNumeric( pending.expiresAt ) ||
            pending.expiresAt <= epochSeconds()
        ) {
            return {};
        }

        return pending;

    }


    /**
     * finishSso
     *
     * Checks a single sign-on callback and returns the user it belongs to.
     * Nobody is logged in here; the caller hands the user to the two-factor
     * step or to `completeLogin()`.
     *
     * Throws `ssoRejected` (counted; the message is the reason, for the audit
     * log only) for a missing or expired pending sign-in, a `state` that does
     * not match exactly, a refusal by the provider, or an answer that is not a
     * user. Throws `ssoUnavailable` (not counted) when the provider fails in
     * any other way.
     *
     * @pending The struct `takePendingSso()` returned.
     * @params  The callback's query string values.
     */
    any function finishSso( required struct pending, required struct params ) {

        if ( arguments.pending.isEmpty() ) {
            throwSsoRejected( "SSO rejected: sign-in unknown or expired" );
        }

        var state = ( arguments.params.keyExists( "state" ) && isSimpleValue( arguments.params.state ) ) ? arguments.params.state : "";

        // Case-sensitive: the state is base64url.
        if ( compare( state, arguments.pending.state ) != 0 ) {
            throwSsoRejected( "SSO rejected: state mismatch" );
        }

        var user = "";

        try {
            user = getSsoProvider().finish( arguments.pending.providerId, arguments.params, {
                "callbackUrl" : arguments.pending.callbackUrl,
                "flow"        : arguments.pending.flow
            } );
        } catch ( ssoRejected e ) {
            throwSsoRejected( "SSO rejected: " & left( e.message, 200 ) );
        } catch ( any e ) {
            logger.error(
                "login: the SSO provider '#settings.sso.provider#' failed in finish(); the sign-in was refused. Cause: #e.type# - #e.message#",
                e
            );
            throw( type = "ssoUnavailable", message = "The SSO provider failed." );
        }

        // The audit trail names the user, so a user without a username is refused too.
        var username = "";
        try {
            if ( !isNull( user ) && isObject( user ) ) {
                username = user.getUsername();
            }
        } catch ( any e ) {
            username = "";
        }

        if ( !isSimpleValue( username ) || !len( trim( username ) ) ) {
            throwSsoRejected( "SSO rejected: the provider returned no user" );
        }

        return user;

    }


    /**
     * clearPendingSso
     *
     * Removes the pending single sign-on, if any.
     */
    void function clearPendingSso() {
        getPendingStorage().delete( variables.PENDING_SSO_KEY );
    }


    /**
     * isSimpleStruct
     *
     * Returns true when every value in the struct is a simple value.
     *
     * @value The struct to check.
     */
    private boolean function isSimpleStruct( required struct value ) {
        for ( var key in arguments.value ) {
            if ( isNull( arguments.value[ key ] ) || !isSimpleValue( arguments.value[ key ] ) ) {
                return false;
            }
        }
        return true;
    }


    /**
     * randomBase64Url
     *
     * Returns 256 random bits as base64url (43 characters, no padding).
     */
    private string function randomBase64Url() {
        var base64 = generateSecretKey( "AES", 256 );
        return reReplace( replace( replace( base64, "+", "-", "all" ), "/", "_", "all" ), "=+$", "" );
    }


    /**
     * throwSsoRejected
     *
     * Throws `ssoRejected` with the reason as its message. A bare type on
     * purpose: `catch( ssoRejected e )` would not match a dotted one.
     *
     * @reason Why the sign-in was refused, for the audit log only.
     */
    private void function throwSsoRejected( required string reason ) {
        throw( type = "ssoRejected", message = arguments.reason );
    }


    /**
     * getSsoProvider
     *
     * Returns the host's single sign-on provider. Callers wrap this in a try:
     * WireBox throws when the configured name cannot be found.
     */
    private any function getSsoProvider() {
        return wirebox.getInstance( settings.sso.provider );
    }


    /**
     * getTwoFactorProvider
     *
     * Returns the host's two-factor provider. Callers wrap this in a try:
     * WireBox throws when the configured name cannot be found.
     */
    private any function getTwoFactorProvider() {
        return wirebox.getInstance( settings.twoFactor.provider );
    }


    /**
     * rotateSessionId
     *
     * Gives the session a new id and keeps its data, so a session id someone
     * learned or planted before sign-in is worthless after it (session
     * fixation). `completeLogin()` calls it before every login, and
     * `storePendingLogin()` before every pending login. Callers clear what the
     * old id could still use BEFORE calling it: with cache-backed storage the
     * old id's data is left behind, not moved.
     *
     * Every supported engine copies the session scope into the new session.
     * Lucee and BoxLang run `onSessionEnd` for the old session; BoxLang also
     * runs `onSessionStart` for the new one. Adobe runs neither.
     *
     * It fails open, like the other infrastructure steps (rule 7): a rotation
     * that throws is logged at error every time and the login goes on, because
     * refusing would lock everyone out over a server setting. An id that does
     * not change (Adobe with J2EE sessions) is logged once. Does nothing when
     * `security.rotateSessionId` is false.
     */
    void function rotateSessionId() {

        if ( !settings.security.rotateSessionId ) {
            return;
        }

        try {
            var before = session.sessionid;
            invokeSessionRotate();
            if ( session.sessionid == before ) {
                warnOnce(
                    "rotateSessionId.unchanged",
                    "login: sessionRotate() left the session id unchanged, so logins are open to session fixation. Adobe ColdFusion does not rotate J2EE (jsessionid) sessions; use ColdFusion sessions, or set security.rotateSessionId = false if you rotate the id yourself.",
                    "error"
                );
            }
        } catch ( any e ) {
            logger.error(
                "login: could not rotate the session id; the login continues without it. Cause: #e.type# - #e.message#",
                e
            );
        }

    }


    /**
     * invokeSessionRotate
     *
     * Calls the engine's `sessionRotate()`. Its own method only so specs can
     * make it throw: MockBox cannot stub a built-in function, and a stubbed
     * `void` method ignores `$throws()`. Always returns true.
     */
    private boolean function invokeSessionRotate() {
        sessionRotate();
        return true;
    }


    /**
     * getPendingStorage
     *
     * Returns the session storage cbAuth itself uses, so the pending login
     * lives and dies with the same session as the login it leads to.
     */
    private any function getPendingStorage() {
        return wirebox.getInstance( "SessionStorage@cbauth" );
    }


    /**
     * epochSeconds
     *
     * Returns the current time as whole seconds since 1970. A plain number
     * stores and compares the same way on every engine and storage backend,
     * which a date object does not.
     */
    private numeric function epochSeconds() {
        return int( createObject( "java", "java.lang.System" ).currentTimeMillis() / 1000 );
    }


    /**
     * getBlockedIp
     *
     * Returns a struct describing the active block on the given IP, if any.
     * Shape: { active: boolean, unblockDate: date|"", timeRemaining: string }
     *
     * @ipAddress The IP address to check.
     */
    struct function getBlockedIp( ipAddress ) {
        return getAuditService().getActiveBlock( arguments.ipAddress );
    }

    /**
     * getFailedAttemptCount
     *
     * Counts failures for the current IP during the configured
     * `security.maxSeconds` window.
     */
    numeric function getFailedAttemptCount() {
        return getAuditService().countRecentFailures(
            ipAddress     = getIpAddress(),
            withinSeconds = settings.security.maxSeconds
        );
    }

    /**
     * isHumanCheckRequired
     *
     * Returns true when the failure threshold is reached and a human verifier
     * is configured.
     *
     * @failedAttempts The current failed-attempt count for the IP.
     */
    boolean function isHumanCheckRequired( required numeric failedAttempts ) {
        return ( arguments.failedAttempts >= settings.security.minFailedLoginsByIp )
            && len( settings.security.humanVerifier );
    }

    /**
     * getRemainingAttempts
     *
     * Returns how many more failures are allowed before the IP is blocked.
     *
     * @failedAttempts The current failed-attempt count for the IP.
     */
    numeric function getRemainingAttempts( required numeric failedAttempts )  {
        return settings.security.maxFailedLoginsByIp - failedAttempts;
    }

    /**
     * shouldBlockIp
     *
     * Returns true if IP blocking is enabled and the failed-attempt count has
     * reached the configured blocking threshold.
     *
     * @failedAttempts The current failed-attempt count.
     */
    boolean function shouldBlockIp( required numeric failedAttempts ) {
        return settings.security.enableBlockedIp
            && ( arguments.failedAttempts >= settings.security.maxFailedLoginsByIp );
    }

    /**
     * blockIp
     *
     * Blocks an IP address for `settings.security.blockSeconds`.
     *
     * @ipAddress The IP to block.
     */
    struct function blockIp( required string ipAddress ) {
        return getAuditService().blockIp(
            ipAddress       = arguments.ipAddress,
            durationSeconds = settings.security.blockSeconds
        );
    }
    

    /**
     * createAttempt
     *
     * Records a single login (or reset/update) attempt via the audit service.
     *
     * @username The username (or email) supplied with the attempt.
     * @success  Whether the attempt succeeded.
     * @event    The ColdBox event for the attempt.
     * @message  A short description of the result.
     */
    void function createAttempt(
        required string username,
        required boolean success,
        required string event,
        required string message
    ) {
        getAuditService().recordAttempt(
            username  = arguments.username,
            ipAddress = getIpAddress(),
            success   = arguments.success,
            event     = arguments.event,
            message   = arguments.message
        );
    }


    /**
     * getUserByEmailAddress
     *
     * Looks up a user by username/email via the host-supplied user service.
     *
     * @emailAddress The email/username to look up.
     */
    any function getUserByEmailAddress( required string emailAddress ) {
        return getUserService().retrieveUserByUsername( arguments.emailAddress );
    }

    /**
     * getUserByEmailAddressOrFail
     *
     * Looks up a user by username/email and throws `EntityNotFound` when no
     * loaded user is returned.
     *
     * @emailAddress The email/username to look up.
     */
    any function getUserByEmailAddressOrFail( required string emailAddress ) {

        var user = getUserByEmailAddress( arguments.emailAddress );

        // Stop the reset flow when the user service returns an unloaded user.
        if ( !user.isLoaded() ) {
            throw( "User Not Found", "EntityNotFound" );
        }

        return user;

    }

    /**
     * getUserById
     *
     * Looks up a user by unique identifier via the host-supplied user service.
     *
     * @userId The unique identifier of the user.
     */
    any function getUserById( required numeric userId ) {
        return getUserService().retrieveUserById( arguments.userId );
    }


    /**
     * rememberMe
     *
     * Saves a token for the current user when remember-me is configured.
     * If remember-me is not configured, this method does nothing. If the
     * service fails, this method logs the error and lets the login finish.
     */
    void function rememberMe() {
        if ( !hasRememberService() ) {
            return;
        }
        try {
            getRemember().rememberMe( getAuth().getUserId() );
        } catch ( any e ) {
            logger.error(
                "login: remember-me save failed; the login succeeded and continues without a remember-me token. Cause: #e.type# - #e.message#",
                e
            );
        }
    }

    /**
     * forgetMe
     *
     * Removes the current remember-me token when remember-me is configured.
     * If remember-me is not configured, this method does nothing. If the
     * service fails, this method logs the error and lets the request finish.
     */
    void function forgetMe() {
        if ( !hasRememberService() ) {
            return;
        }
        try {
            getRemember().forgetMe();
        } catch ( any e ) {
            logger.error(
                "login: remember-me forget failed; continuing without removing the token. Cause: #e.type# - #e.message#",
                e
            );
        }
    }

    /**
     * attemptRememberMeRecall
     *
     * Recalls a user from a remember-me cookie before host security checks.
     * A successful recall ends in `completeLogin()` (so the session gets a new
     * id, like every other login) and records an audit attempt.
     *
     * The recalled user must still pass `canAuthenticate()`, the same gate a
     * form login uses. A denied user is not logged in, the token is removed so
     * it is not retried on every request, and a failed attempt is recorded.
     *
     * An invalid or expired token is removed. Any other error is logged, and
     * the request continues without recall. Service errors leave the cookie
     * in place so a later request can try again. If the audit write fails
     * after login, the user stays logged in.
     *
     * @event The current request context used for the audit event name.
     */
    void function attemptRememberMeRecall( required any event ) {

        // Skip recall when the optional service is not configured.
        if ( !hasRememberService() ) {
            return;
        }

        // Keep the service lookup inside this try. getRemember() can throw
        // when WireBox cannot find the configured service.
        try {
            var auth = getAuth();
            var remember = getRemember();

            if ( auth.isLoggedIn() || !remember.cookieExists() ) {
                return;
            }

            try {
                var user = remember.recallMe();
                if ( user.isLoaded() ) {

                    // Apply the host's account rules before starting a session.
                    if ( !user.canAuthenticate() ) {
                        remember.forgetMe();
                        createAttempt(
                            username = user.getUsername(),
                            success = false,
                            event = arguments.event.getCurrentEvent(),
                            message = "Remember-me recall denied by canAuthenticate()"
                        );
                        return;
                    }

                    completeLogin( user, { "via" : "rememberMe" } );
                    createAttempt(
                        username = user.getUsername(),
                        success = true,
                        event = arguments.event.getCurrentEvent(),
                        message = "User recalled from remember me cookie"
                    );
                }
            } catch ( InvalidToken e ) {
                // Remove the bad token. The outer catch handles a removal error.
                remember.forgetMe();
            }
        } catch ( any e ) {
            logger.error(
                "login: remember-me recall failed; skipping recall for this request and leaving the cookie in place. Cause: #e.type# - #e.message#",
                e
            );
        }

    }

    /**
     * enablePasswordReset
     *
     * Creates an expiring reset key and emails its reset link. Throws
     * `EntityNotFound` when the address does not match a loaded user.
     *
     * @emailAddress The address that requested the reset.
     */
    void function enablePasswordReset( required string emailAddress ) {

        var expirationDate = dateAdd( "h", settings.reset.expireHours, now() );
        // Let the handler hide whether the submitted address has an account.
        var user = getUserByEmailAddressOrFail( arguments.emailAddress );

        var key = user.createPasswordResetKey( expirationDate );
        // Encode both query values so special characters cannot break the reset link.
        var link = buildEmailLink( settings.reset.event ) &
            "?emailAddress=" & urlEncodedFormat( arguments.emailAddress ) &
            "&key=" & urlEncodedFormat( key );

        var emailBody = renderEmailBody( settings.views.emailReset, {
            user = user,
            link = link,
            expireHours = settings.reset.expireHours,
            expirationDate = expirationDate
        } );

        // Build and send the password reset email.
        var email = getMailService().newMail(
            to = arguments.emailAddress,
            from = settings.email.from,
            subject = settings.reset.emailSubject,
            type = settings.email.type,
            body = emailBody
        );

        logMailResult( getMailService().send( email ), "password reset email to #arguments.emailAddress#" );

    }

    /**
     * buildEmailLink
     *
     * Builds an absolute link to an event for use inside an email. This is the
     * one place the module builds email links.
     *
     * ColdBox builds absolute links from the incoming request. With the router's
     * `multiDomainDiscovery` on (the default), the host comes from the
     * `X-Forwarded-Host` header, or else the `Host` header, and a client can
     * forge both. A forged host in a reset email sends the victim's reset key to
     * the attacker's site. When `settings.email.linkBaseUrl` is set, its origin
     * replaces whatever scheme and host ColdBox produced. The path is kept, so a
     * routing app mapping still works.
     *
     * Do not try to pass the origin through `buildLink()`'s `baseURL` argument
     * instead. ColdBox accepts and trims it, then always uses `SESBaseURL`.
     *
     * When the setting is empty, the ColdBox link is returned unchanged, and a
     * warning is logged once per application lifetime if the router would trust
     * the request's host.
     *
     * @to The event to link to, such as `settings.reset.event`.
     */
    string function buildEmailLink( required string to ) {

        var link = getRequestContext().buildLink( to = arguments.to );
        var base = resolveLinkBaseUrl( settings.email.linkBaseUrl );

        if ( !len( base ) ) {
            warnAboutUntrustedLinkHost();
            return link;
        }

        // Drop the scheme and authority, then attach the trusted origin.
        var path = reReplaceNoCase( link, "^[a-z][a-z0-9+.\-]*://[^/]*", "" );
        if ( left( path, 1 ) != "/" ) {
            path = "/" & path;
        }

        return base & path;
    }

    /**
     * resolveLinkBaseUrl
     *
     * Validates `settings.email.linkBaseUrl` and returns it without a trailing
     * slash, or an empty string when it is not set. Only an http or https origin
     * is accepted: a scheme, a host and an optional port, with no path, query,
     * or whitespace. An invalid value throws `login.InvalidLinkBaseUrl` instead
     * of quietly falling back to a link built from the request's host.
     *
     * @linkBaseUrl The configured value.
     */
    string function resolveLinkBaseUrl( required string linkBaseUrl ) {

        var base = reReplace( trim( arguments.linkBaseUrl ), "/+$", "" );

        if ( !len( base ) ) {
            return "";
        }

        if ( !reFindNoCase( "^https?://[^/?##\s]+$", base ) ) {
            throw(
                type    = "login.InvalidLinkBaseUrl",
                message = "The login module's email.linkBaseUrl setting is not a valid origin.",
                detail  = "Set `moduleSettings.cblogin.email.linkBaseUrl` to a scheme and host only, such as " &
                    "`https://www.example.com` (a port is allowed, a path is not). Received: '#arguments.linkBaseUrl#'."
            );
        }

        return base;
    }

    /**
     * warnAboutUntrustedLinkHost
     *
     * Logs one warning per application lifetime when email links are built from
     * the request's host because `email.linkBaseUrl` is empty and the router's
     * `multiDomainDiscovery` is on.
     */
    private void function warnAboutUntrustedLinkHost() {

        if ( variables.keyExists( "linkHostWarningLogged" ) ) {
            return;
        }
        variables.linkHostWarningLogged = true;

        if ( router.getMultiDomainDiscovery() && logger.canWarn() ) {
            logger.warn(
                "login: email links are built from the request's Host / X-Forwarded-Host header, which a client can forge. " &
                "Set `email.linkBaseUrl`, or call setMultiDomainDiscovery( false ) and setBaseUrl() in config/Router.cfc. " &
                "See the 'Protect reset links' section of docs/configuration.md."
            );
        }
    }

    /**
     * sendPasswordUpdatedConfirmation
     *
     * Sends a security notice after a password change. The caller decides how
     * to handle a mail error because the password has already been saved.
     *
     * @emailAddress The address from the reset request.
     * @user         The loaded user used to personalize the email.
     */
    void function sendPasswordUpdatedConfirmation( required string emailAddress, required any user ) {

        var emailBody = renderEmailBody( settings.views.emailUpdated, {
            user = arguments.user
        } );

        // Build and send the password-change confirmation.
        var email = getMailService().newMail(
            to = arguments.emailAddress,
            from = settings.email.from,
            subject = settings.update.emailSubject,
            type = settings.email.type,
            body = emailBody
        );

        logMailResult( getMailService().send( email ), "password updated confirmation to #arguments.emailAddress#" );

    }

    /**
     * renderEmailBody
     *
     * Renders a module email view, with the configured layout when present.
     *
     * @viewKey The module view to render (e.g. settings.views.emailReset).
     * @args    Data struct passed through to the view/layout.
     */
    private string function renderEmailBody( required string viewKey, required struct args ) {

        if ( len( settings.email.layout ) ) {
            return renderer.layout(
                layout = settings.email.layout,
                module = settings.email.layoutModule,
                view = arguments.viewKey,
                viewModule = "cblogin",
                args = arguments.args
            );
        }

        return renderer.view(
            view = arguments.viewKey,
            module = "cblogin",
            args = arguments.args
        );

    }

    /**
     * logMailResult
     *
     * Writes cbMailServices send failures to the application log, and returns
     * true when the email was sent without errors.
     *
     * @mailResult The Mail bean returned by the mail service's send().
     * @context    Short description of which email this was, for the log line.
     */
    private boolean function logMailResult( required any mailResult, required string context ) {

        if ( arguments.mailResult.hasErrors() ) {
            writeLog(
                text = "Login module: #arguments.context# failed to send. #arrayToList( arguments.mailResult.getResultMessages(), '; ' )#",
                type = "error",
                log  = "application"
            );
            return false;
        }

        return true;

    }

    /**
     * getUserByPasswordResetKeyOrFail
     *
     * Returns the user when the email and reset key match. Throws `InvalidKey`
     * for an unknown user or an invalid or expired key.
     *
     * @emailAddress The email/username on the reset link.
     * @key          The reset key on the reset link.
     */
    any function getUserByPasswordResetKeyOrFail( required string emailAddress, required string key ) {

        var user = getUserService().retrieveUserByUsername( arguments.emailAddress );

        if (
            !user.isLoaded() ||
            !user.isValidPasswordResetKey( arguments.key ) ) {
            throw(
                message = "invalid key",
                type = "InvalidKey"
            );
        }

        // The user is loaded and the reset key is valid.
        return user;
    }

    /**
     * logOut
     *
     * Ends the cbAuth session and removes any remember-me token.
     */
    void function logOut() {

        var auth = getAuth();
        var user = auth.getUser();
        auth.logout();
        forgetMe();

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
     * resolveSecurityHeaders
     *
     * Validates `settings.securityHeaders` and returns the response headers the
     * login pages should send. Only headers with a usable value are included, so
     * an empty setting means that header is not sent at all.
     *
     * Every value is checked before it is emitted. An unrecognized
     * `frameOptions` or `referrerPolicy` value is dropped and logged rather than
     * sent, because a typo that silently disables a security header is worse
     * than a missing one you can see in the log. Values containing a carriage
     * return or line feed are dropped as well, which blocks response splitting
     * through a host's configuration.
     *
     * The module ships NO Content-Security-Policy. A CSP applies to the whole
     * page, and only the host knows which script, style and frame sources its
     * login page needs. See "Response security headers" in docs/configuration.md.
     *
     * @securityHeaders The module's settings.securityHeaders struct.
     */
    struct function resolveSecurityHeaders( required struct securityHeaders ) {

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
                logger.warn( "login: unknown securityHeaders.frameOptions '#frame#'; header not sent. Valid values: DENY, SAMEORIGIN." );
            }
        }

        if ( len( referrer ) ) {
            var validReferrer = "no-referrer,no-referrer-when-downgrade,origin,origin-when-cross-origin,same-origin,strict-origin,strict-origin-when-cross-origin,unsafe-url";
            var referrerIdx   = listFindNoCase( validReferrer, referrer );
            if ( referrerIdx ) {
                headers[ "Referrer-Policy" ] = listGetAt( validReferrer, referrerIdx );
            } else {
                logger.warn( "login: unknown securityHeaders.referrerPolicy '#referrer#'; header not sent. Valid values: #validReferrer#." );
            }
        }

        return headers;
    }


    /**
     * applyLayout
     *
     * Applies the module-scoped login layout for this or another module's
     * handler. It publishes the login settings, theme and resolved security
     * headers, sends those headers, then initializes the script and style
     * arrays. It does not set `prc.entryPoint`, `prc.viewConfig`, or the
     * response status.
     *
     * The security headers are sent here rather than from `layouts/Main.cfm`
     * because the layout is replaceable: `layoutParentLookup` lets a host shadow
     * it and `settings.views.layout` lets a host re-point it, either of which
     * would silently drop the headers. Sending them here also runs before the
     * action, so the response can never already be committed.
     *
     * @event The current request context.
     * @prc   The private request collection to update.
     */
    void function applyLayout( required any event, required struct prc ) {

        arguments.event.setLayout(
            name   = settings.views.layout,
            module = "cblogin"
        );

        arguments.prc.settings        = settings;
        arguments.prc.theme           = resolveTheme( settings.styling, fetchProviderTheme( arguments.event, arguments.prc ) );
        arguments.prc.securityHeaders = resolveSecurityHeaders( settings.securityHeaders );

        // The colour-mode boot script is a plain file under includes/boot/, served by
        // the module itself (not a Vite entry), so its URL is built here. The content
        // hash in the query string changes whenever the file does, so a browser never
        // runs a stale copy. `version` busts the cache of queued prc.styles files.
        var moduleRoot = arguments.event.getModuleRoot( "cblogin" );
        arguments.prc.theme[ "bootScriptUrl" ] = moduleRoot & "/includes/boot/mode-boot.js?v=" & getBootScriptHash();
        arguments.prc.theme[ "version" ]       = moduleConfig.keyExists( "version" ) ? moduleConfig.version : "";

        emitSecurityHeaders( arguments.event, arguments.prc.securityHeaders );

        if ( !structKeyExists( arguments.prc, "scripts" ) ) {
            arguments.prc.scripts = [];
        }
        if ( !structKeyExists( arguments.prc, "styles" ) ) {
            arguments.prc.styles = [];
        }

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


    /**
     * warnOnce
     *
     * Logs a configuration problem the first time it is seen and stays quiet
     * after that. LoginService is a singleton, so the memo lasts for the life of
     * the app (until a reinit). Theme settings are resolved on every request, and
     * without this a single bad value would write the same warning on every page
     * view.
     *
     * @key     Identifies the problem; the same key logs only once.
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
            logger.error( arguments.message );
        } else {
            logger.warn( arguments.message );
        }
    }


    /**
     * emitSecurityHeaders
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
    private void function emitSecurityHeaders( required any event, required struct headers ) {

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
            logger.warn( "login: securityHeaders value for '#arguments.name#' contains a line break; header not sent." );
            return false;
        }

        return true;
    }


    /**
     * normalizeRedirectTarget
     *
     * Trims a target and changes a leading `./` to `/`. This keeps the browser
     * from resolving `./admin/` relative to `/login/`. Parent paths remain
     * unchanged for `resolveRedirectTarget()` to reject.
     *
     * @target The candidate destination.
     */
    string function normalizeRedirectTarget( required string target ) {

        var candidate = trim( arguments.target );

        // Leave `../` unchanged so the redirect validator can reject it.
        if ( left( candidate, 2 ) == "./" ) {
            candidate = "/" & removeChars( candidate, 1, 2 );
        }

        return candidate;
    }


    /**
     * resolveRedirectTarget
     *
     * Normalizes and validates a post-login destination, then returns the exact
     * value callers should use. Same-host URLs become root-relative paths,
     * allowlisted external URLs remain absolute, and internal event names remain
     * unchanged. Missing or rejected values return `fallback`.
     *
     * Rejects control characters, protocol-relative URLs, parent paths,
     * untrusted hosts, and unexpected schemes. Path checks must run before
     * `isValid( "url" )` because supported CFML engines classify root-relative
     * paths differently; reversing the order can reject a valid `/admin/` path.
     *
     * @target       The candidate destination (from the `target` param or cbSecurity's `_securedUrl`).
     * @allowedHosts Extra hostnames permitted for absolute-URL targets (the current host is always allowed).
     * @fallback     What to return when the candidate is missing or refused. Usually settings.relocate.onLogin.
     * @currentHost  The host to treat as "this site". Defaults to cgi.server_name; passed explicitly by unit tests.
     */
    string function resolveRedirectTarget(
        required string target,
        array  allowedHosts = [],
        string fallback     = "",
        string currentHost  = cgi.server_name
    ) {

        // Check the normalized value that will be returned to the caller.
        // This also turns `.//evil.com` into a protocol-relative URL for rejection.
        var candidate = normalizeRedirectTarget( arguments.target );

        // A missing target is normal, so use the fallback without logging.
        if ( !len( candidate ) ) {
            return arguments.fallback;
        }

        // Browsers remove tabs and newlines before parsing a URL. Reject them
        // because `/<tab>/evil.com` would become the external URL `//evil.com`.
        if ( reFind( "[[:cntrl:]]", candidate ) ) {
            return rejectRedirectTarget( arguments.target, "it contains a control character", arguments.fallback );
        }

        // Normalize backslashes before checking URL path shapes.
        var normalized = replace( candidate, "\", "/", "all" );

        // Reject protocol-relative URLs because they can point to another host.
        if ( left( normalized, 2 ) == "//" ) {
            return rejectRedirectTarget( arguments.target, "it is protocol-relative", arguments.fallback );
        }

        // Return the checked, slash-normalized root-relative path.
        if ( left( normalized, 1 ) == "/" ) {
            return normalized;
        }

        // Accept an absolute URL only for this host or an allowlisted host.
        if ( isValid( "url", candidate ) ) {
            var parsed = "";
            try {
                parsed = createObject( "java", "java.net.URL" ).init( candidate );
            } catch ( any e ) {
                return rejectRedirectTarget( arguments.target, "the URL could not be parsed", arguments.fallback );
            }

            // Use java.net.URL so user information cannot be mistaken for the host.
            var host = parsed.getHost();
            if ( isNull( host ) || !len( host ) ) {
                return rejectRedirectTarget( arguments.target, "the URL has no host", arguments.fallback );
            }

            // Remove the scheme and host from same-site URLs.
            if ( host == arguments.currentHost ) {
                return pathFromUrl( parsed );
            }

            // Keep the full URL when the host explicitly allows an external redirect.
            if ( arrayFindNoCase( arguments.allowedHosts, host ) > 0 ) {
                return candidate;
            }

            return rejectRedirectTarget(
                arguments.target,
                "the host '#host#' is neither this site nor in relocate.allowedRedirectHosts",
                arguments.fallback
            );
        }

        // Allow only the characters used by ColdBox event names. This excludes
        // URL schemes, slashes, and whitespace.
        if ( reFind( "^[a-zA-Z0-9_.:\-]+$", candidate ) > 0 ) {
            return candidate;
        }

        return rejectRedirectTarget(
            arguments.target,
            "it is not a path, a URL, or an event name",
            arguments.fallback
        );
    }


    /**
     * isSafeRedirectTarget
     *
     * Returns whether `resolveRedirectTarget()` accepts the candidate. New
     * module code should use the resolved destination instead of this boolean.
     *
     * @target       The candidate destination.
     * @allowedHosts Extra hostnames permitted for absolute-URL targets.
     * @currentHost  The host to treat as "this site". Defaults to cgi.server_name.
     */
    boolean function isSafeRedirectTarget(
        required string target,
        array  allowedHosts = [],
        string currentHost  = cgi.server_name
    ) {

        // An empty fallback makes a rejected target return an empty string.
        return len(
            resolveRedirectTarget(
                target       = arguments.target,
                allowedHosts = arguments.allowedHosts,
                fallback     = "",
                currentHost  = arguments.currentHost
            )
        ) > 0;
    }


    /**
     * pathFromUrl
     *
     * Returns a parsed same-host URL as a path, query, and fragment. It reduces
     * multiple leading slashes to one so the result cannot become a
     * protocol-relative URL.
     *
     * @parsedUrl A java.net.URL instance whose host has already been trusted.
     */
    private string function pathFromUrl( required any parsedUrl ) {

        var path = arguments.parsedUrl.getPath();
        if ( isNull( path ) || !len( path ) ) {
            path = "/";
        }
        path = reReplace( path, "^/+", "/" );

        var queryString = arguments.parsedUrl.getQuery();
        if ( !isNull( queryString ) && len( queryString ) ) {
            path &= "?" & queryString;
        }

        var fragment = arguments.parsedUrl.getRef();
        if ( !isNull( fragment ) && len( fragment ) ) {
            path &= "##" & fragment;
        }

        return path;
    }


    /**
     * rejectRedirectTarget
     *
     * Logs a redirect rejection at warning level and returns the fallback.
     *
     * @target   The original candidate.
     * @reason   The validation rule that rejected the candidate.
     * @fallback The destination to return instead.
     */
    private string function rejectRedirectTarget(
        required string target,
        required string reason,
        required string fallback
    ) {

        if ( logger.canWarn() ) {
            logger.warn(
                "Redirect target '#arguments.target#' rejected because #arguments.reason#. Using '#arguments.fallback#' instead."
            );
        }

        return arguments.fallback;
    }


    /**
     * resolveContinueUrl
     *
     * Converts an event name, root-relative path, or URL into the Continue
     * button's href. Returns an empty string when the destination is missing or
     * points back to the login page, which hides the button.
     *
     * @target The resolved return target or configured Continue destination.
     * @event  The current request context used to build event links.
     */
    string function resolveContinueUrl( required string target, required any event ) {

        // Normalize a dot-relative path before deciding how to build the href.
        var candidate = normalizeRedirectTarget( arguments.target );
        if ( !len( candidate ) ) {
            return "";
        }

        // Build an href from an absolute URL, root-relative path, or event name.
        var href = "";
        if ( isValid( "url", candidate ) || left( candidate, 1 ) == "/" ) {
            href = candidate;
        } else {
            href = arguments.event.buildLink( to = candidate );
        }

        // Compare each supported spelling of the login page.
        var selfHrefs = [
            arguments.event.buildLink( to = "login." ),
            arguments.event.buildLink( to = "cblogin:main.index" ),
            arguments.event.getModuleEntryPoint( "cblogin" )
        ];

        var destPath = normalizeHrefPath( href );
        for ( var selfHref in selfHrefs ) {
            if ( destPath == normalizeHrefPath( selfHref ) ) {
                return "";
            }
        }

        return href;
    }


    /**
     * normalizeHrefPath
     *
     * Removes the scheme, host, query string, and trailing slashes from an href,
     * then adds a leading slash to a nonempty result for comparison.
     *
     * @href The href to normalize.
     */
    private string function normalizeHrefPath( required string href ) {
        var path = trim( arguments.href );
        if ( reFindNoCase( "^https?://", path ) ) {
            path = reReplaceNoCase( path, "^https?://[^/]*", "" );
        }
        path = listFirst( path, "?" );
        path = reReplace( path, "/+$", "" );
        if ( len( path ) && left( path, 1 ) != "/" ) {
            path = "/" & path;
        }
        return path;
    }


    /**
     * getAuth
     *
     * Returns the configured authentication service.
     */
    private function getAuth() {
        if ( !len( settings.authenticationService ) ) {
            throw( "No authenticationService defined in module settings" );
        }
        return wirebox.getInstance( settings.authenticationService );
    }

    /**
     * getMailService
     *
     * Returns the mail service named in `settings.mailService` (cbMailServices'
     * `mailService@cbmailservices` by default). Looked up on each send, so a
     * changed setting takes effect without a reinit.
     */
    private any function getMailService() {
        return wirebox.getInstance( settings.mailService );
    }

    /**
     * hasRememberService
     *
     * Returns true when the optional rememberMe module is wired up via
     * `settings.rememberMeService`.
     */
    boolean function hasRememberService() {
        return len( settings.rememberMeService ) > 0;
    }

    /**
     * getRemember
     *
     * Returns the configured remember-me service, or an empty string when the
     * optional service is not configured.
     */
    private function getRemember() {
        if ( !hasRememberService() ) {
            return "";
        }
        return wirebox.getInstance( settings.rememberMeService );
    }

    /**
     * getAuditService
     *
     * Returns the host-provided audit service named in `settings.auditService`.
     * The module ships no default implementation, so an empty setting is a
     * configuration error. The throw stays lazy on purpose: it surfaces on the
     * first login-related request instead of taking down the host app at boot.
     */
    private any function getAuditService() {
        if ( !len( settings.auditService ) ) {
            throw(
                type    = "login.MissingAuditService",
                message = "No auditService is configured for the login module.",
                detail  = "The login module needs a host-provided audit service for attempt logging and IP throttling. " &
                    "Create a component that implements `cblogin.interfaces.ILoginAuditService`, then set " &
                    "`moduleSettings.cblogin.auditService` to its WireBox name. The readme section " &
                    "'Provide an audit service' has a copy-paste qb implementation."
            );
        }
        return wirebox.getInstance( settings.auditService );
    }

    /**
     * getHumanVerifier
     *
     * Returns the configured human-verifier instance, or an empty string
     * when none is configured.
     */
    any function getHumanVerifier() {
        if ( !len( settings.security.humanVerifier ) ) {
            return "";
        }
        return wirebox.getInstance( settings.security.humanVerifier );
    }

    /**
     * getIpAddress
     *
     * Returns the client IP used for throttling and audit records. Proxy headers
     * are used only when `security.trustUpstream` is true (see
     * `resolveClientIp()`). The result is limited to the audit column's 50
     * characters.
     */
    string function getIpAddress() {
        return left( getRealIp( settings.security.trustUpstream ), 50 );
    }

    /**
     * getUserService
     *
     * Returns cbAuth's host-supplied user service.
     */
    private any function getUserService() {
        return getAuth().getUserService();
    }


    /**
     * getRealIP
     *
     * Reads the request's headers and remote address and hands them to
     * `resolveClientIp()`, which makes the actual decision.
     *
     * @trustUpstream If true, read the configured proxy header; otherwise use cgi.remote_addr.
     */
    private string function getRealIP( boolean trustUpstream = true ){
        return resolveClientIp(
            headers       = arguments.trustUpstream ? getHTTPRequestData( false ).headers : {},
            remoteAddr    = cgi.remote_addr,
            trustUpstream = arguments.trustUpstream,
            headerName    = settings.security.upstreamIpHeader
        );
    }

    /**
     * resolveClientIp
     *
     * Returns the client IP used for throttling and audit records.
     *
     * Without `trustUpstream`, this is always the remote address. Forwarded
     * headers are client-controlled, so trusting them lets a visitor pick their
     * own IP and avoid throttling.
     *
     * With `trustUpstream`, the named header is read (`X-Forwarded-For` when
     * `headerName` is empty) and its RIGHTMOST entry is used. Most proxies,
     * including nginx, AWS ALB and Cloudflare, APPEND the address they saw to
     * whatever the client sent, so the leftmost entry is attacker-controlled and
     * the rightmost one was written by the proxy nearest this server. A
     * single-value header such as `CF-Connecting-IP` is used whole. A missing or
     * blank header falls back to the remote address.
     *
     * @headers       The request headers (getHTTPRequestData().headers).
     * @remoteAddr    The connecting address (cgi.remote_addr).
     * @trustUpstream Whether a proxy header may be trusted.
     * @headerName    The proxy header to read. Empty means X-Forwarded-For.
     */
    string function resolveClientIp(
        required struct headers,
        required string remoteAddr,
        boolean trustUpstream = false,
        string headerName     = ""
    ) {

        var fallback = len( trim( arguments.remoteAddr ) ) ? trim( listFirst( arguments.remoteAddr ) ) : "127.0.0.1";

        if ( !arguments.trustUpstream ) {
            return fallback;
        }

        var name = len( trim( arguments.headerName ) ) ? trim( arguments.headerName ) : "X-Forwarded-For";
        if ( !arguments.headers.keyExists( name ) || !isSimpleValue( arguments.headers[ name ] ) ) {
            return fallback;
        }

        var forwarded = trim( listLast( arguments.headers[ name ] ) );
        return len( forwarded ) ? forwarded : fallback;
    }

    /**
     * getRequestContext
     *
     * Returns the current ColdBox request context.
     */
    private function getRequestContext() {
        return requestService.getContext();
    }

}
