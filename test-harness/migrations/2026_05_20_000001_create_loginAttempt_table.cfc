/**
 * Migration: create the `loginAttempt` table.
 *
 * Tracks every login attempt (success or failure) so the audit service can
 * count recent failures by username/IP and decide when to require a human
 * verification challenge or block an IP.
 */
component {

	/**
	 * Apply the migration.
	 *
	 * @schema The qb SchemaBuilder instance.
	 * @qb     The qb QueryBuilder instance.
	 */
	function up( schema, qb ) {
		schema.create( "loginAttempt", function( table ) {
			table.increments( "id" );
			table.timestamp( "createdDate" );
			table.timestamp( "modifiedDate" );
			table.string( "ipAddress", 50 );
			table.string( "username", 255 );
			table.boolean( "success" ).default( 0 );
			table.string( "event", 100 ).nullable();
			table.string( "message", 1000 ).nullable();
			table.index( [ "username" ], "idx_loginAttempt_username" );
			table.index( [ "ipAddress" ], "idx_loginAttempt_ipAddress" );
		} );
	}

	/**
	 * Roll back the migration.
	 *
	 * @schema The qb SchemaBuilder instance.
	 * @qb     The qb QueryBuilder instance.
	 */
	function down( schema, qb ) {
		schema.drop( "loginAttempt" );
	}

}
