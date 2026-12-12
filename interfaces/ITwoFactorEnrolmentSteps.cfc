/**
 * ITwoFactorEnrolmentSteps
 *
 * Optional companion to `ITwoFactorEnrolment` that lets the module draw the
 * set-up page itself. Implement it when `twoFactor.enrolment.enabled` is true
 * and `twoFactor.enrolment.event` is empty: the module then shows its own
 * set-up page at `/login/two-factor/setup/` and asks your provider for plain
 * data at each step. Your provider never returns HTML.
 *
 * Implement it on the same component as `ITwoFactorProvider` and
 * `ITwoFactorEnrolment`. The module only calls these methods, so declaring
 * `implements` is optional. A provider without them keeps required set-up off
 * (and an error is logged) rather than breaking every login.
 *
 * How the page uses it:
 *
 * 1. `getEnrolmentMethods()` fills the method picker.
 * 2. A method whose `destination` is "phone" asks for a phone number first.
 * 3. `startEnrolment()` returns the step to show: a QR code to scan, or a
 *    code that was sent. The module keeps the step in the session for the
 *    pending login, so a wrong code shows the same QR code again.
 * 4. `confirmEnrolment()` checks the code. On success the module shows the
 *    recovery codes it returned (once; they are never stored), then ends the
 *    login once `requiresEnrolment()` answers false.
 *
 * What a provider MUST do:
 *
 * - Keep a new method unconfirmed until `confirmEnrolment()` accepts its code,
 *   so `requiresEnrolment()` stays true until then.
 * - Lock out repeated wrong codes and cap sends, as for `verifyCode()` and
 *   `sendCode()`. Wrong set-up codes are not login attempts.
 * - Mask personal details in `destination`, `title` and `prompt`.
 */
interface {

    /**
     * getEnrolmentMethods
     *
     * Returns the methods this user can set up, as structs:
     *
     * - `id` (required): letters, digits, `_` and `-`, as for `getMethods()`.
     * - `label`: what the picker shows, such as "Authenticator app".
     * - `description`: one line under the label.
     * - `destination`: "" (nothing to ask), "phone" (ask for a phone number
     *   first) or "email" (codes go to the account's own address).
     * - `recommended`: true to list it first, above "Use a different method".
     *
     * @user    The user setting up two-factor login (the host's User object).
     * @context How the user got this far. `via` is "password" or "sso".
     */
    array function getEnrolmentMethods( required any user, required struct context );

    /**
     * startEnrolment
     *
     * Starts setting up one method and returns the step to show:
     *
     * - `kind`: "scan" (show `otpAuthUri` as a QR code and `secret` as the
     *   manual key) or "code" (a code was sent to `destination`).
     * - `methodId`: the id this step belongs to.
     * - `title`, `prompt`: the heading and the instruction above the code box.
     * - `secret`, `otpAuthUri`: for "scan". The URI starts with `otpauth://`.
     * - `destination`: where a code was sent, MASKED ("•••• 42").
     * - `numeric`: true when the code is digits only (default true).
     * - `canResend`: true to show a Resend button (calls this method again).
     * - `sent`: true when a code was just sent.
     *
     * Throws a type ending in `.InvalidDestination` (for example
     * `MyProvider.InvalidDestination`) when the phone number cannot be used.
     * Its message is shown to the user, so keep it plain and safe to show.
     *
     * @user        The user setting up two-factor login.
     * @methodId    The `id` of one of the methods `getEnrolmentMethods()` returned.
     * @destination The phone number the user typed, for a "phone" method; "" otherwise.
     */
    struct function startEnrolment( required any user, required string methodId, string destination );

    /**
     * confirmEnrolment
     *
     * Checks the code for the method being set up. Returns
     * `{ confirmed, message, recoveryCodes }`: `confirmed` true turns the
     * method on; `message` is shown when it is false ("" for the default);
     * `recoveryCodes` is an array of strings to show once (empty for none).
     *
     * @user     The user setting up two-factor login.
     * @methodId The method being set up.
     * @code     The submitted code, trimmed, at most 64 characters.
     */
    struct function confirmEnrolment( required any user, required string methodId, required string code );

}
