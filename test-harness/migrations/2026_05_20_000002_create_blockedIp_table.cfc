/**
 * Migration: create the `blockedIp` table.
 *
 * Stores IP addresses that have been temporarily blocked from logging in
 * after exceeding the configured failed-attempt threshold. The login
 * security interceptor consults this table on every request to decide
 * whether to short-circuit with a 403.
 */
component {

	/**
	 * Apply the migration.
	 *
	 * @schema The qb SchemaBuilder instance.
	 * @qb     The qb QueryBuilder instance.
	 */
	function up( schema, qb ) {
		schema.create( "blockedIp", function( table ) {
			table.increments( "id" );
			table.timestamp( "createdDate" );
			table.timestamp( "modifiedDate" );
			table.timestamp( "unblockDate" );
			table.string( "ipAddress", 50 );
			table.index( [ "ipAddress" ], "idx_blockedIp_ipAddress" );
		} );
	}

	/**
	 * Roll back the migration.
	 *
	 * @schema The qb SchemaBuilder instance.
	 * @qb     The qb QueryBuilder instance.
	 */
	function down( schema, qb ) {
		schema.drop( "blockedIp" );
	}

}
