/**
 * PendingLogins
 *
 * The session state that sits between "first step passed" and "logged in",
 * and the single-use tokens a way in hands out. It owns the session keys,
 * their shapes, their expiry checks and the module's clock. `LoginService`
 * decides everything else: when to store, the order of clear, rotate and
 * write, stages, providers, users and audit.
 *
 * This component never calls `LoginService`, so the two singletons never
 * need each other. Only `LoginService` injects it: `saveLogin()` writes the
 * pending login with no allowlist and no session rotation, so a handler that
 * called it could move a login to another user or stage.
 *
 * Everything is kept in `SessionStorage@cbauth` as simple values, with expiry
 * times in epoch seconds, so any storage backend keeps it.
 */
component
    hint="I keep pending logins, set-up steps, device codes, SSO round trips and passkey challenges in the session"
    singleton
{

    property name="wirebox" inject="wirebox";

    // ------------------------------------------------------------------
    // User-bound state. These belong to one pending login and end with it
    // (see clearLogin()).
    // ------------------------------------------------------------------

    // The pending login (see getLogin()).
    variables.LOGIN_KEY = "login__pendingTwoFactor";

    // The step the built-in set-up page shows: `{ enrolmentId, destinationInput, step }`.
    variables.ENROLMENT_STEP_KEY = "login__twoFactorSetupStep";

    // The device verification code, kept apart from the pending login so getLogin()
    // never returns it: `{ codeHash, attempts }`.
    variables.DEVICE_CODE_KEY = "login__deviceCode";

    // Deleted together, in this order, whenever the pending login ends. A new kind of
    // state that belongs to a pending login goes on this list.
    variables.LOGIN_KEYS = [
        variables.LOGIN_KEY,
        variables.ENROLMENT_STEP_KEY,
        variables.DEVICE_CODE_KEY
    ];

    // The only pending-login keys updateLogin() may change. An allowlist, so no
    // handler can move a login to another user, stage, target or expiry by accident.
    // `target` and `rememberMe` are set once, when the pending login is built.
    variables.LOGIN_EDITABLE = "methodId,sendFailed";

    // Wrong tries one device verification code allows before the pending login ends.
    // A counter in the session is enough here, unlike for two-factor codes: it belongs
    // to one code, and every new code costs a send that the store caps per user.
    variables.DEVICE_CODE_ATTEMPTS = 5;

    // ------------------------------------------------------------------
    // Single-use tokens. These are not tied to a pending login.
    // ------------------------------------------------------------------

    // The pending single sign-on round trip (see holdSso()).
    variables.SSO_KEY = "login__pendingSso";

    // The open passkey challenges, and how many may be open at once (see holdChallenge()).
    variables.PASSKEY_CHALLENGES_KEY  = "login__passkeyChallenges";
    variables.PASSKEY_CHALLENGE_LIMIT = 5;


    /**
     * epochSeconds
     *
     * Returns the current time as whole seconds since 1970. The module's one
     * clock: every expiry is written and checked with it. A plain number
     * stores and compares the same way on every engine and storage backend,
     * which a date object does not.
     */
    numeric function epochSeconds() {
        return int( createObject( "java", "java.lang.System" ).currentTimeMillis() / 1000 );
    }


    /**
     * clearAll
     *
     * Ends everything bound to a pending login or a round trip: the pending
     * login with its set-up step and device code, and the pending single
     * sign-on. `LoginService.completeLogin()` and the logout page call it.
     *
     * Open passkey challenges are kept on purpose. A challenge is anonymous
     * (anyone can get one from the options endpoint), and clearing it would
     * break a passkey prompt waiting in another tab.
     */
    void function clearAll() {
        clearLogin();
        clearSso();
    }


    // ==================================================================
    // The pending login
    // ==================================================================


    /**
     * getLogin
     *
     * Returns the pending login, or an empty struct when there is none or it
     * has expired (an expired one is cleared). Keys are documented on
     * `LoginService.getPendingTwoFactor()`.
     */
    struct function getLogin() {

        var pending = getStorage().get( variables.LOGIN_KEY, {} );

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
            clearLogin();
            return {};
        }

        return pending;

    }


    /**
     * saveLogin
     *
     * Writes the pending login as given. For `LoginService` only: to store a
     * new pending login (after it cleared the old one and rotated the session
     * id) and to change its stage or expiry. Everything else goes through
     * updateLogin().
     *
     * @pending The whole pending login, simple values only.
     */
    void function saveLogin( required struct pending ) {
        getStorage().set( variables.LOGIN_KEY, arguments.pending );
    }


    /**
     * updateLogin
     *
     * Changes keys on the pending login and saves it. Does nothing when there
     * is none. Only `methodId` and `sendFailed` can change; every other key is
     * ignored.
     *
     * @changes The keys to set, for example `{ methodId: "email" }`.
     */
    void function updateLogin( required struct changes ) {

        var pending = getLogin();

        if ( pending.isEmpty() ) {
            return;
        }

        for ( var key in arguments.changes ) {
            if ( listFindNoCase( variables.LOGIN_EDITABLE, key ) ) {
                pending[ key ] = arguments.changes[ key ];
            }
        }

        // Always write back: only a plain session scope keeps structs by reference.
        getStorage().set( variables.LOGIN_KEY, pending );

    }


    /**
     * clearLogin
     *
     * Removes the pending login and the set-up step and device code held for
     * it (finish, logout, expiry, a new first step).
     */
    void function clearLogin() {
        for ( var key in variables.LOGIN_KEYS ) {
            getStorage().delete( key );
        }
    }


    // ==================================================================
    // The built-in set-up page's step
    // ==================================================================


    /**
     * holdEnrolmentStep
     *
     * Keeps the step the built-in set-up page shows, under the pending
     * login's `enrolmentId`. Replaces any step held before.
     *
     * @enrolmentId      The pending login's enrolmentId.
     * @destinationInput The destination the user typed, kept for Resend.
     * @step             The checked step, simple values only.
     */
    void function holdEnrolmentStep( required string enrolmentId, required string destinationInput, required struct step ) {
        getStorage().set( variables.ENROLMENT_STEP_KEY, {
            "enrolmentId"      : arguments.enrolmentId,
            "destinationInput" : arguments.destinationInput,
            "step"             : arguments.step
        } );
    }


    /**
     * getEnrolmentStep
     *
     * The held `{ enrolmentId, destinationInput, step }`, or `{}` when there is
     * none or its enrolmentId does not match (compared case-sensitively: the
     * id is base64url).
     *
     * @enrolmentId The pending login's enrolmentId.
     */
    struct function getEnrolmentStep( required string enrolmentId ) {

        var held = getStorage().get( variables.ENROLMENT_STEP_KEY, {} );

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
     * clearEnrolmentStep
     *
     * Forgets the held set-up step.
     */
    void function clearEnrolmentStep() {
        getStorage().delete( variables.ENROLMENT_STEP_KEY );
    }


    // ==================================================================
    // The device verification code
    // ==================================================================


    /**
     * holdDeviceCode
     *
     * Keeps a new sign-in code's hash for the pending login, with no tries
     * used. Call it after the pending login is saved: storing a pending login
     * clears any code held before.
     *
     * @codeHash The code's hash from `DeviceVerification.newCode()`.
     */
    void function holdDeviceCode( required string codeHash ) {
        getStorage().set( variables.DEVICE_CODE_KEY, {
            "codeHash" : arguments.codeHash,
            "attempts" : 0
        } );
    }


    /**
     * tryDeviceCode
     *
     * Counts one try of the held code and compares it. Returns:
     *
     * - `ok`: the hash matches. The code is deleted, so it works once.
     * - `wrong`: no match; tries remain.
     * - `exhausted`: no match and it was the last try. The pending login ended.
     * - `missing`: no code is held, or it is malformed. The pending login ended.
     *
     * The try is written BEFORE the comparison, under a lock per user, so
     * parallel guesses cannot share one count.
     *
     * @userId   The pending login's user id. `any`: hosts may use string ids.
     * @codeHash The submitted code's hash.
     */
    string function tryDeviceCode( required any userId, required string codeHash ) {

        var result = "missing";

        // No return inside the lock: engines differ on leaving a lock body early.
        lock name="cblogin-device-code-#arguments.userId#" type="exclusive" timeout="5" {

            var held = getStorage().get( variables.DEVICE_CODE_KEY, {} );

            if ( isNull( held ) || !isStruct( held ) || !held.keyExists( "codeHash" ) || !held.keyExists( "attempts" ) || !isNumeric( held.attempts ) ) {
                clearLogin();
            } else {

                // Count the try first: a crash or a parallel request can never skip it.
                held.attempts = held.attempts + 1;
                getStorage().set( variables.DEVICE_CODE_KEY, held );

                if ( compare( held.codeHash, arguments.codeHash ) == 0 ) {
                    // Single use: gone before the login is even finished.
                    getStorage().delete( variables.DEVICE_CODE_KEY );
                    result = "ok";
                } else if ( held.attempts >= variables.DEVICE_CODE_ATTEMPTS ) {
                    clearLogin();
                    result = "exhausted";
                } else {
                    result = "wrong";
                }

            }

        }

        return result;

    }


    // ==================================================================
    // The single sign-on round trip
    // ==================================================================


    /**
     * holdSso
     *
     * Keeps the pending single sign-on, replacing any older one.
     *
     * @pending `{ providerId, state, flow, callbackUrl, target, expiresAt }`, simple values only.
     */
    void function holdSso( required struct pending ) {
        getStorage().set( variables.SSO_KEY, arguments.pending );
    }


    /**
     * takeSso
     *
     * Removes the pending single sign-on and returns it, or `{}` when there is
     * none, it is malformed, or it has expired. Removing it first makes every
     * callback single use, whatever happens next.
     */
    struct function takeSso() {

        var pending = getStorage().get( variables.SSO_KEY, {} );
        clearSso();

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
     * clearSso
     *
     * Removes the pending single sign-on, if any.
     */
    void function clearSso() {
        getStorage().delete( variables.SSO_KEY );
    }


    // ==================================================================
    // Passkey challenges
    // ==================================================================


    /**
     * holdChallenge
     *
     * Adds a challenge to the session's list of open ones. Several stay open
     * at once, so a second tab or a page restored by the back button still
     * works. The list is capped; the oldest drop out first.
     *
     * Stored as an array of `{ challenge, expiresAt }` rather than a struct
     * keyed by challenge, because struct keys are case-insensitive and a
     * base64url challenge is not.
     *
     * @challenge The base64url challenge to keep.
     * @expiresAt When it expires, in epoch seconds.
     */
    void function holdChallenge( required string challenge, required numeric expiresAt ) {

        var open = openChallenges();

        open.append( {
            "challenge" : arguments.challenge,
            "expiresAt" : arguments.expiresAt
        } );

        while ( open.len() > variables.PASSKEY_CHALLENGE_LIMIT ) {
            open.deleteAt( 1 );
        }

        // Always write back: only a plain session scope keeps arrays by reference.
        getStorage().set( variables.PASSKEY_CHALLENGES_KEY, open );

    }


    /**
     * takeChallenge
     *
     * Removes a challenge from the open list and returns true when it was
     * there and had not expired. Compared case-sensitively. The caller checks
     * the challenge's shape first.
     *
     * @challenge The challenge the browser posted back.
     */
    boolean function takeChallenge( required string challenge ) {

        var open  = openChallenges();
        var found = false;
        var kept  = [];

        for ( var item in open ) {
            if ( !found && compare( item.challenge, arguments.challenge ) == 0 ) {
                found = true;
            } else {
                kept.append( item );
            }
        }

        getStorage().set( variables.PASSKEY_CHALLENGES_KEY, kept );

        return found;

    }


    /**
     * openChallenges
     *
     * Returns the session's open challenges that have not expired, dropping
     * anything malformed.
     */
    private array function openChallenges() {

        var stored = getStorage().get( variables.PASSKEY_CHALLENGES_KEY, [] );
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
     * getStorage
     *
     * Returns the session storage cbAuth itself uses, so pending state lives
     * and dies with the same session as the login it leads to. Looked up on
     * each call so specs can stub it.
     */
    private any function getStorage() {
        return wirebox.getInstance( "SessionStorage@cbauth" );
    }

}
