/**
 * ILoginUser
 *
 * Defines the User methods required by the login module. Host applications
 * must implement this interface for login and password-reset behavior.
 *
 * The User must also implement `cbauth.interfaces.IAuthUser` so cbAuth can
 * store its identifier. Hosts using cbSecurity may implement its matching
 * authentication-user interface as well.
 */
interface {

    /**
     * getUsername
     *
     * Returns the username stored in audit records and logout events.
     */
    string function getUsername();

    /**
     * getDisplayName
     *
     * Returns the name shown in the welcome panel and emails. May be empty.
     */
    string function getDisplayName();

    /**
     * canAuthenticate
     *
     * Returns whether the user may log in after cbAuth verifies the password.
     * A false result ends the new session and redirects to
     * `settings.relocate.onAuthenticationDenied`.
     */
    boolean function canAuthenticate();

    /**
     * isEmailVerified
     *
     * Returns the user's email-verification state. Host applications are
     * responsible for verifying email addresses.
     */
    boolean function isEmailVerified();

    /**
     * createPasswordResetKey
     *
     * Creates and persists an expiring password-reset key, then returns it for
     * the reset email.
     *
     * @expirationDate The date-time when the reset key should stop working.
     */
    string function createPasswordResetKey( required date expirationDate );

    /**
     * isValidPasswordResetKey
     *
     * Returns true only when the supplied key matches the stored key and has
     * not expired.
     *
     * @key The reset key supplied in the URL of the reset link.
     */
    boolean function isValidPasswordResetKey( required string key );

    /**
     * updatePassword
     *
     * Hashes and persists the new password. This method must also invalidate
     * the reset key so the link cannot be used again.
     *
     * @newPassword The new plain-text password supplied by the user.
     */
    void function updatePassword( required string newPassword );

}
