/**
 * QbLoginAuditService
 *
 * The test harness's `cblogin.interfaces.ILoginAuditService` implementation.
 * Stores audit data in the `loginAttempt` and `blockedIp` tables using the qb
 * query builder. The cfmigrations files under `test-harness/migrations/`
 * define their schema.
 *
 * This is the old shipped `DefaultLoginAuditService`, kept here so the
 * integration suite exercises a real database backend. It is also published
 * in the module readme ("Provide an audit service") as copy-paste reference
 * code for host apps that already carry qb (for example via Quick ORM).
 */
component
	implements="cblogin.interfaces.ILoginAuditService"
	singleton
	accessors="true"
{

	property name="qb" inject="provider:QueryBuilder@qb";

	include "/cblogin/udf/friendlyDate.cfm";

	/**
	 * getActiveBlock
	 *
	 * Returns information about the active block on the given IP, if any.
	 *
	 * @ipAddress The IP address to check.
	 */
	public struct function getActiveBlock( required string ipAddress ) {
		var row = variables.qb
			.from( "blockedIp" )
			.where( "ipAddress", arguments.ipAddress )
			.where( "unblockDate", ">", now() )
			.first();

		return toBlockStruct( row );
	}

	/**
	 * countRecentFailures
	 *
	 * Counts failed login attempts for the given IP within a sliding window.
	 *
	 * @ipAddress     The IP address to count failures for.
	 * @withinSeconds Window size in seconds.
	 */
	public numeric function countRecentFailures(
		required string ipAddress,
		required numeric withinSeconds
	) {
		return variables.qb
			.from( "loginAttempt" )
			.where( "ipAddress", arguments.ipAddress )
			.where( "success", 0 )
			.where( "createdDate", ">=", dateAdd( "s", -arguments.withinSeconds, now() ) )
			.count();
	}

	/**
	 * recordAttempt
	 *
	 * Records a single login attempt.
	 *
	 * @username  The submitted username or email address.
	 * @ipAddress The source IP address.
	 * @success   Whether authentication succeeded.
	 * @event     The ColdBox event for the attempt.
	 * @message   A short description of the result.
	 */
	public void function recordAttempt(
		required string username,
		required string ipAddress,
		required boolean success,
		required string event,
		required string message
	) {
		variables.qb.from( "loginAttempt" ).insert(
			values = {
				"ipAddress":    left( arguments.ipAddress, 50 ),
				"username":     left( arguments.username, 128 ),
				"success":      ( arguments.success ? 1 : 0 ),
				"event":        left( arguments.event, 50 ),
				"message":      left( arguments.message, 255 ),
				"createdDate":  now(),
				"modifiedDate": now()
			}
		);
	}

	/**
	 * blockIp
	 *
	 * Places the given IP on a block list for `durationSeconds` seconds.
	 *
	 * @ipAddress       The IP address to block.
	 * @durationSeconds How long the block should last, in seconds.
	 */
	public struct function blockIp(
		required string ipAddress,
		required numeric durationSeconds
	) {
		var unblockDate = dateAdd( "s", arguments.durationSeconds, now() );

		variables.qb.from( "blockedIp" ).insert(
			values = {
				"ipAddress":    arguments.ipAddress,
				"unblockDate":  unblockDate,
				"createdDate":  now(),
				"modifiedDate": now()
			}
		);

		return toBlockStruct( { "unblockDate": unblockDate } );
	}

	/**
	 * toBlockStruct
	 *
	 * Converts a `blockedIp` row into the struct returned by this service. An
	 * empty struct (no matching row) reports an inactive block.
	 *
	 * @row A `blockedIp` row, or an empty struct when there is no block.
	 */
	private struct function toBlockStruct( required struct row ) {
		if ( structIsEmpty( arguments.row ) ) {
			return { "active": false, "unblockDate": "", "timeRemaining": "0 Seconds" };
		}

		var unblockDate = arguments.row.unblockDate;
		return {
			"active":        unblockDate > now(),
			"unblockDate":   unblockDate,
			"timeRemaining": ( unblockDate > now() ? friendlyDate( unblockDate ) : "0 Seconds" )
		};
	}

}
