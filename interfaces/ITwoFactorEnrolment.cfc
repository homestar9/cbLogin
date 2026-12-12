/**
 * ITwoFactorEnrolment
 *
 * Optional companion to `ITwoFactorProvider` for required set-up at login: a
 * user who must use two-factor login but has no method yet sets one up
 * BEFORE the login ends, instead of being logged in with the password alone.
 *
 * The module calls this only when `twoFactor.enrolment.event` is set, and then
 * always. The setting is the switch: a provider without this method refuses
 * every login rather than silently skipping set-up. Implement it on the same
 * component as `ITwoFactorProvider`:
 *
 *     component implements="cblogin.interfaces.ITwoFactorProvider,cblogin.interfaces.ITwoFactorEnrolment"
 *
 * How it fits the login:
 *
 * 1. After the first step, the module asks `getMethods()`. A user with methods
 *    gets the code page as usual. When the code is right, the module asks
 *    `requiresEnrolment()`: true sends the user to the host's set-up page.
 * 2. A user with no methods is asked `requiresEnrolment()` straight away:
 *    true sends them to the set-up page with no code at all.
 * 3. The set-up page posts to `/login/two-factor/finish/`. The login ends only
 *    when `requiresEnrolment()` now answers false.
 *
 * What a provider MUST do:
 *
 * - Return a strict `true` or `false`. Anything else refuses the login.
 * - THROW when the user's status cannot be read (storage down). Never answer
 *   false then: false ends the login on the first step alone.
 * - Answer false for a user who has a confirmed method.
 * - Keep a proof step in front of set-up. While this answers true and the
 *   site offers any set-up other than codes emailed to the account's own
 *   address, `getMethods()` must list a proof method (for example a code
 *   emailed to the account), and keep listing it while its send limit or
 *   lockout is reached. Otherwise a stolen password alone could set up the
 *   thief's own authenticator app. Returning no methods means "the first
 *   step is proof enough"; do that only when emailed codes are the only
 *   set-up on offer.
 */
interface {

    /**
     * requiresEnrolment
     *
     * Returns true when this user must set up a two-factor method before the
     * login can end, false when they need not (or already have).
     *
     * @user    The user who passed the first step (the host's User object).
     * @context How the user got this far. `via` is "password" or "sso".
     */
    boolean function requiresEnrolment( required any user, required struct context );

}
