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
 * It also implements `cblogin.interfaces.ITwoFactorEnrolmentSteps`, so the
 * module's built-in set-up page can run against it: an authenticator app
 * (a "scan" step) and a text message (a "phone" method, a "code" step). The
 * set-up code is `validCode`; a confirmed method enrols the user and returns
 * `recoveryCodes`.
 *
 * Auto-mapped via the `login` module namespace as `MockTwoFactorProvider@cblogin`.
 */
component
    implements="cblogin.interfaces.ITwoFactorProvider,cblogin.interfaces.ITwoFactorEnrolment,cblogin.interfaces.ITwoFactorEnrolmentSteps"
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
     * The methods the built-in set-up page offers (`getEnrolmentMethods()`).
     */
    property name="enrolmentMethods" type="array";

    /**
     * The recovery codes a confirmed set-up returns. Empty = none.
     */
    property name="recoveryCodes" type="array";

    /**
     * Every `startEnrolment()` call, as `{ username, methodId, destination }`.
     */
    property name="enrolmentLog" type="array";

    /**
     * When true, the set-up step methods throw, to simulate a broken provider.
     */
    property name="failingSteps" type="boolean";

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
        variables.enrolmentMethods = [
            {
                "id"          : "totp",
                "label"       : "Authenticator app",
                "description" : "Use an app such as Google Authenticator or 1Password.",
                "destination" : "",
                "recommended" : true
            },
            {
                "id"          : "sms",
                "label"       : "Text message",
                "description" : "We text a code to your phone.",
                "destination" : "phone",
                "recommended" : false
            }
        ];
        variables.recoveryCodes     = [ "ABCD-EFGH", "IJKL-MNOP", "QRST-UVWX", "YZ23-4567" ];
        variables.enrolmentLog      = [];
        variables.failingSteps      = false;
        variables.startedEnrolments = {};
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


    /**
     * getEnrolmentMethods
     *
     * Returns `enrolmentMethods`: what the built-in set-up page offers.
     *
     * @user    The user setting up two-factor login.
     * @context How the user got this far.
     */
    array function getEnrolmentMethods( required any user, required struct context ) {
        if ( variables.failingSteps ) {
            throw( type = "MockTwoFactorProvider.Failing", message = "The mock provider was told to fail." );
        }
        return duplicate( variables.enrolmentMethods );
    }

    /**
     * startEnrolment
     *
     * "totp" returns a scan step with a fixed secret. "sms" checks the phone
     * number (digits, spaces and a leading +, 7 to 15 digits) and returns a
     * code step sent to the masked number. Records each call.
     *
     * @user        The user setting up two-factor login.
     * @methodId    The method to set up.
     * @destination The phone number for "sms".
     */
    struct function startEnrolment( required any user, required string methodId, string destination = "" ) {
        if ( variables.failingSteps ) {
            throw( type = "MockTwoFactorProvider.Failing", message = "The mock provider was told to fail." );
        }

        var username = arguments.user.getUsername();
        variables.enrolmentLog.append( { "username" : username, "methodId" : arguments.methodId, "destination" : arguments.destination } );

        if ( arguments.methodId == "totp" ) {
            variables.startedEnrolments[ username ] = "totp";
            var secret = "JBSWY3DPEHPK3PXP";
            return {
                "kind"       : "scan",
                "methodId"   : "totp",
                "title"      : "Scan the QR code",
                "prompt"     : "Scan this QR code with your authenticator app, then enter the 6-digit code it shows.",
                "secret"     : secret,
                "otpAuthUri" : "otpauth://totp/cbLogin%20harness:#urlEncodedFormat( username )#?secret=#secret#&issuer=cbLogin%20harness",
                "numeric"    : true,
                "canResend"  : false,
                "sent"       : false
            };
        }

        if ( arguments.methodId == "sms" ) {
            var digits = reReplace( arguments.destination, "[^0-9]", "", "all" );
            if ( !reFind( "^\+?[0-9 ]+$", trim( arguments.destination ) ) || len( digits ) < 7 || len( digits ) > 15 ) {
                throw( type = "MockTwoFactorProvider.InvalidDestination", message = "Enter a phone number with its country code, such as +1 555 010 0199." );
            }
            variables.startedEnrolments[ username ] = "sms";
            return {
                "kind"        : "code",
                "methodId"    : "sms",
                "title"       : "Enter the code we texted you",
                "prompt"      : "Enter the 6-digit code we texted you.",
                "destination" : "•••• " & right( digits, 2 ),
                "numeric"     : true,
                "canResend"   : true,
                "sent"        : true
            };
        }

        throw( type = "MockTwoFactorProvider.UnknownMethod", message = "No set-up method #arguments.methodId#." );
    }

    /**
     * confirmEnrolment
     *
     * Accepts `validCode` for the method last started for this user, enrols
     * the user and returns `recoveryCodes`. Anything else is not confirmed and
     * changes nothing.
     *
     * @user     The user setting up two-factor login.
     * @methodId The method being set up.
     * @code     The submitted code.
     */
    struct function confirmEnrolment( required any user, required string methodId, required string code ) {
        if ( variables.failingSteps ) {
            throw( type = "MockTwoFactorProvider.Failing", message = "The mock provider was told to fail." );
        }

        var username = arguments.user.getUsername();
        var started  = variables.startedEnrolments.keyExists( username ) && variables.startedEnrolments[ username ] == arguments.methodId;

        if ( !started || compare( arguments.code, variables.validCode ) != 0 ) {
            return { "confirmed" : false, "message" : "That code did not match. Check the code and try again.", "recoveryCodes" : [] };
        }

        variables.startedEnrolments.delete( username );
        enrol( username );
        return { "confirmed" : true, "message" : "", "recoveryCodes" : duplicate( variables.recoveryCodes ) };
    }

}
