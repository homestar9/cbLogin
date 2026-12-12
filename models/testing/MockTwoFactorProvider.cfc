/**
 * MockTwoFactorProvider
 *
 * Test implementation of `cblogin.interfaces.ITwoFactorProvider`. It keeps
 * everything in memory, so it is NOT suitable for production, but it does
 * follow the contract (per-user lockout, send cap) so the compliance spec can
 * run against it.
 *
 * A user has 2FA only when their username is in `enrolledUsernames`. Every
 * other user gets no methods and logs in as before.
 *
 * It also implements `cblogin.interfaces.ITwoFactorEnrolment` for required
 * set-up at login. A user in `mustEnrolUsernames` must set up 2FA first: they
 * are offered `proofMethods` (an emailed proof code by default) until a spec,
 * or the harness set-up page, calls `enrol( username )`. Empty `proofMethods`
 * means "set up straight after the password".
 *
 * Auto-mapped via the `login` module namespace as `MockTwoFactorProvider@cblogin`.
 */
component
    implements="cblogin.interfaces.ITwoFactorProvider,cblogin.interfaces.ITwoFactorEnrolment"
    singleton
    accessors="true"
{

    /**
     * Usernames that have 2FA switched on.
     */
    property name="enrolledUsernames" type="array";

    /**
     * The methods an enrolled user is offered, best first.
     */
    property name="methods" type="array";

    /**
     * The one code `verifyCode()` accepts.
     */
    property name="validCode" type="string";

    /**
     * Wrong codes allowed before a user is locked out.
     */
    property name="maxFailures" type="numeric";

    /**
     * Codes that may be sent to one user.
     */
    property name="maxSends" type="numeric";

    /**
     * When true, `getMethods()` throws, to simulate a broken provider.
     */
    property name="failing" type="boolean";

    /**
     * Usernames that must set up 2FA before their login ends.
     */
    property name="mustEnrolUsernames" type="array";

    /**
     * The methods offered to a user who must set up 2FA, before they have: the proof step.
     */
    property name="proofMethods" type="array";

    /**
     * When true, `requiresEnrolment()` throws, to simulate unreadable storage.
     */
    property name="failingEnrolment" type="boolean";

    /**
     * Every `sendCode()` call, as `{ username, methodId }`, so specs can prove a send happened.
     */
    property name="sendLog" type="array";

    /**
     * Every `getMethods()` context, so specs can check what the module passed.
     */
    property name="contextLog" type="array";


    /**
     * init
     *
     * Initializes the mock in its default state.
     */
    function init() {
        return reset();
    }

    /**
     * reset
     *
     * Puts the mock back in its default state: one enrolled harness user, an
     * authenticator method plus an emailed method, and no recorded activity.
     */
    function reset() {
        variables.enrolledUsernames = [ "twofactor@domain.com" ];
        variables.methods = [
            {
                "id"        : "totp",
                "label"     : "Authenticator app",
                "prompt"    : "Enter the 6-digit code from your authenticator app.",
                "delivered" : false,
                "numeric"   : true
            },
            {
                "id"        : "email",
                "label"     : "Email a code to t•••@domain.com",
                "prompt"    : "Enter the 6-digit code we emailed you.",
                "delivered" : true,
                "numeric"   : true
            }
        ];
        variables.mustEnrolUsernames = [];
        variables.proofMethods = [
            {
                "id"        : "email-proof",
                "label"     : "Email a code to t•••@domain.com",
                "prompt"    : "Before you set up two-factor login, enter the 6-digit code we emailed you.",
                "delivered" : true,
                "numeric"   : true
            }
        ];
        variables.failingEnrolment = false;
        variables.validCode   = "123456";
        variables.maxFailures = 5;
        variables.maxSends    = 5;
        variables.failing     = false;
        variables.sendLog     = [];
        variables.contextLog  = [];
        variables.failures    = {};
        variables.sends       = {};
        return this;
    }

    /**
     * getMethods
     *
     * Returns the configured methods for an enrolled user, or an empty array.
     *
     * @user    The user who passed the first step.
     * @context How the user got this far.
     */
    array function getMethods( required any user, required struct context ) {
        if ( variables.failing ) {
            throw( type = "MockTwoFactorProvider.Failing", message = "The mock provider was told to fail." );
        }
        variables.contextLog.append( duplicate( arguments.context ) );
        var username = arguments.user.getUsername();
        if ( variables.enrolledUsernames.findNoCase( username ) ) {
            return duplicate( variables.methods );
        }
        if ( variables.mustEnrolUsernames.findNoCase( username ) ) {
            return duplicate( variables.proofMethods );
        }
        return [];
    }

    /**
     * requiresEnrolment
     *
     * True for a user in `mustEnrolUsernames` who is not enrolled yet.
     *
     * @user    The user who passed the first step.
     * @context How the user got this far.
     */
    boolean function requiresEnrolment( required any user, required struct context ) {
        if ( variables.failingEnrolment ) {
            throw( type = "MockTwoFactorProvider.Failing", message = "The mock provider was told to fail." );
        }
        variables.contextLog.append( duplicate( arguments.context ) );
        var username = arguments.user.getUsername();
        // A literal true or false: on Adobe, `findNoCase() && ...` returns the number 0,
        // which the module refuses (it accepts only a real boolean).
        return ( variables.mustEnrolUsernames.findNoCase( username ) > 0 && variables.enrolledUsernames.findNoCase( username ) == 0 ) ? true : false;
    }

    /**
     * enrol
     *
     * Switches 2FA on for a user, as a host's set-up page would after the
     * user confirmed their first method.
     *
     * @username The user to enrol.
     */
    function enrol( required string username ) {
        if ( !variables.enrolledUsernames.findNoCase( arguments.username ) ) {
            variables.enrolledUsernames.append( arguments.username );
        }
        return this;
    }

    /**
     * sendCode
     *
     * Records the send. Returns false once the user's send cap is reached.
     *
     * @user     The user to send the code to.
     * @methodId The method to send with.
     */
    boolean function sendCode( required any user, required string methodId ) {
        var username = arguments.user.getUsername();
        var sent     = variables.sends.keyExists( username ) ? variables.sends[ username ] : 0;
        if ( sent >= variables.maxSends ) {
            return false;
        }
        variables.sends[ username ] = sent + 1;
        variables.sendLog.append( { "username" : username, "methodId" : arguments.methodId } );
        return true;
    }

    /**
     * verifyCode
     *
     * Accepts only `validCode`, and nothing at all once the user is locked out.
     *
     * @user     The user being verified.
     * @methodId The method the code belongs to.
     * @code     The submitted code.
     */
    boolean function verifyCode( required any user, required string methodId, required string code ) {
        var username = arguments.user.getUsername();
        var failed   = variables.failures.keyExists( username ) ? variables.failures[ username ] : 0;

        // A locked-out user is refused even with the right code.
        if ( failed >= variables.maxFailures ) {
            return false;
        }

        // compare() is case-sensitive; a real provider must use a constant-time compare.
        if ( compare( arguments.code, variables.validCode ) == 0 ) {
            variables.failures.delete( username );
            return true;
        }

        variables.failures[ username ] = failed + 1;
        return false;
    }

}
