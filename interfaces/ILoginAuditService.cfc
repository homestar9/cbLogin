/**
 * ILoginAuditService
 *
 * Defines the audit and IP-throttling operations used by the login module.
 * The module ships NO implementation: every host app must map its own
 * implementation in WireBox and name it in `settings.auditService`. Until
 * that setting is filled in, the first login-related request throws
 * `login.MissingAuditService`. The readme's "Provide an audit service"
 * section has a copy-paste qb implementation.
 *
 * Contract note: `getActiveBlock()` must always return the full
 * `{ active, unblockDate, timeRemaining }` struct, even when the IP has no
 * block. Report "no block" as `{ active: false, unblockDate: "", timeRemaining: "0 Seconds" }`.
 */
interface {

	/**
	 * getActiveBlock
	 *
	 * Returns information about the active block on the given IP, if any.
	 *
	 * @ipAddress The IP address to check.
	 * @return    A struct containing `active`, `unblockDate`, and `timeRemaining`.
	 */
	public struct function getActiveBlock( required string ipAddress );

	/**
	 * countRecentFailures
	 *
	 * Counts failed login attempts for the given IP within a sliding window.
	 *
	 * @ipAddress     The IP address to count failures for.
	 * @withinSeconds The window size in seconds.
	 * @return        The number of failed attempts in the window.
	 */
	public numeric function countRecentFailures(
		required string ipAddress,
		required numeric withinSeconds
	);

	/**
	 * recordAttempt
	 *
	 * Records one successful or failed attempt.
	 *
	 * Password-reset requests are always recorded with `success = false`, even
	 * when a reset email was sent, so they count toward IP throttling. The
	 * message says whether a matching account was found.
	 *
	 * @username  The submitted username or email address.
	 * @ipAddress The source IP address.
	 * @success   Whether authentication succeeded. Always false for a reset request.
	 * @event     The ColdBox event for the attempt.
	 * @message   A short description of the result.
	 */
	public void function recordAttempt(
		required string username,
		required string ipAddress,
		required boolean success,
		required string event,
		required string message
	);

	/**
	 * blockIp
	 *
	 * Blocks the given IP for `durationSeconds`.
	 *
	 * @ipAddress       The IP address to block.
	 * @durationSeconds How long the block should remain active, in seconds.
	 * @return          The block details in the shape returned by `getActiveBlock`.
	 */
	public struct function blockIp(
		required string ipAddress,
		required numeric durationSeconds
	);

}
