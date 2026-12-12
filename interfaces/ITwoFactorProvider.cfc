/**
 * ITwoFactorProvider
 *
 * Defines the service that supplies a second login step (two-factor
 * authentication, "2FA"): a code from an authenticator app, a code sent by SMS
 * or email, a recovery code, and so on. The module ships no production
 * implementation. A host selects one with `twoFactor.provider`.
 *
 * The module owns the flow: it holds the login open after a correct password,
 * shows the code page, and finishes the login when the code is accepted. The
 * provider owns the codes: creating, sending, storing and checking them.
 *
 * When the setting is empty, the module skips this step entirely.
 *
 * A provider that throws, or returns the wrong type, REFUSES the login. This
 * is the opposite of the theme provider on purpose: skipping a broken provider
 * would silently turn 2FA off.
 *
 * What a provider MUST do, because the module has no per-user storage and
 * cannot do these itself:
 *
 * - Lock a user out for a while after several wrong codes. The module only
 *   throttles by IP address, and someone who knows the password can always
 *   start a new attempt. While locked, `verifyCode()` returns false even for
 *   a correct code.
 * - Cap how many codes it sends to one user. `sendCode()` runs every time the
 *   password form is submitted for a user whose first method is delivered.
 * - Make every code single use, give it an expiry, and cancel the old code
 *   when a new one is sent.
 * - Compare codes in constant time.
 * - Mask anything personal in `label` and `prompt` ("Text to •••• 42").
 *   Someone who only has the password can see them.
 */
interface {

    /**
     * getMethods
     *
     * Returns the methods this user can use right now, best first. An empty
     * array means the user has no 2FA and logs in as before, unless required
     * set-up at login is on and `ITwoFactorEnrolment.requiresEnrolment()`
     * says this user must set up a method first.
     *
     * Each method is a struct:
     *
     * - `id` (required): a short name the provider recognizes, such as "totp",
     *   "sms", "email" or "recovery". Letters, digits, `_` and `-` only.
     * - `label`: what the user sees when choosing, such as "Authenticator app".
     *   Defaults to the id.
     * - `prompt`: the instruction above the code box. Defaults to a generic one.
     * - `delivered`: true when the code must be sent (SMS, email). The module
     *   then calls `sendCode()` and shows a Resend button. Default false.
     * - `numeric`: true when the code is digits only, so phones show a number
     *   pad and spaces are removed before checking. Default true.
     *
     * Unknown keys are ignored, so later versions can add more.
     *
     * @user    The user who passed the first step (the host's User object).
     * @context How the user got this far. `via` is "password" today; later
     *          versions add other values such as "sso". A provider can use it
     *          to skip the second step for some ways in. A passkey sign-in
     *          never reaches this method: it already verified the user.
     */
    array function getMethods( required any user, required struct context );

    /**
     * sendCode
     *
     * Sends a fresh code for a delivered method. Returns false when the send
     * was refused (send cap reached) or failed. The module then shows a
     * generic "could not send" message; it is not counted as a failed login.
     *
     * @user     The user to send the code to.
     * @methodId The `id` of one of the methods `getMethods()` returned.
     */
    boolean function sendCode( required any user, required string methodId );

    /**
     * verifyCode
     *
     * Returns true only when the code is correct for this user and method,
     * has not been used before, has not expired, and the user is not locked
     * out. A wrong code counts toward the provider's per-user lockout.
     *
     * @user     The user being verified.
     * @methodId The `id` of one of the methods `getMethods()` returned.
     * @code     The submitted code, trimmed, at most 64 characters.
     */
    boolean function verifyCode( required any user, required string methodId, required string code );

}
