/**
 * IDeviceStore
 *
 * Storage for device verification (`settings.deviceVerification`). The module
 * owns the check, the code page, the code email and the known-device cookie.
 * The host owns where known devices and code sends are kept. The module ships
 * NO implementation: name the host's in `deviceVerification.store`. While the
 * feature is on and that setting is empty, the first login-related request
 * throws `login.MissingDeviceStore`.
 *
 * Rules every implementation must keep (`IDeviceStoreComplianceTest` checks them):
 *
 * - Keep only the token's HASH. The module never passes the raw token, and
 *   `list()` never returns the hash.
 * - Every method is scoped to its `userId`. A hash or device id that belongs to
 *   another user never matches, and is never revoked.
 * - `recordCodeSent()` counts per user and outlives the session. A count kept
 *   in the session would reset each time the password is posted again.
 *
 * `userId` is whatever the host User's `getId()` returns: a number or a string.
 */
interface {

    /**
     * isKnown
     *
     * Returns true when this user has a stored device with this token hash,
     * and updates that device's last-seen date. Returns false for a hash that
     * belongs to another user.
     *
     * @userId    The id of the user who is signing in.
     * @tokenHash The SHA-256 hex hash of the browser's known-device token.
     */
    public boolean function isKnown( required any userId, required string tokenHash );

    /**
     * remember
     *
     * Stores a new known device for this user, with a created and last-seen
     * date of now.
     *
     * @userId    The id of the user who verified the device.
     * @tokenHash The SHA-256 hex hash of the new known-device token.
     * @meta      Details of the device. `meta.id` is the device id the module
     *            made; `list()` returns it and `revoke()` takes it.
     */
    public void function remember( required any userId, required string tokenHash, required struct meta );

    /**
     * revoke
     *
     * Removes one known device. Does nothing when the device does not exist or
     * belongs to another user. For a host "Devices" screen.
     *
     * @userId   The id of the user who owns the device.
     * @deviceId The device id from `list()`.
     */
    public void function revoke( required any userId, required string deviceId );

    /**
     * revokeAll
     *
     * Removes every known device of this user, and no one else's. The module
     * calls it after a password reset.
     *
     * @userId The id of the user whose devices are removed.
     */
    public void function revokeAll( required any userId );

    /**
     * list
     *
     * Returns this user's known devices as `{ id, created, lastSeen }` structs,
     * never the token hash. For a host "Devices" screen.
     *
     * @userId The id of the user whose devices are listed.
     */
    public array function list( required any userId );

    /**
     * recordCodeSent
     *
     * Records that a sign-in code was sent to this user, then returns how many
     * were sent to them in the last `withinSeconds`, this one included. The
     * module refuses to send once the count passes `deviceVerification.maxCodesPerHour`.
     *
     * @userId        The id of the user the code is for.
     * @withinSeconds The window to count in, in seconds.
     */
    public numeric function recordCodeSent( required any userId, required numeric withinSeconds );

}
