<cfscript>
/**
 * trimScope
 *
 * Trims simple values in a submitted request struct and its arrays.
 *
 * TODO: Add direct tests for this helper.
 *
 * @scope The struct to update.
 */
private function trimScope( required struct scope ) {
    scope.each( function( k, v ) {
        if ( isSimpleValue( v ) ) {
            scope[ k ] = trim( v );
        } else if ( isArray( v ) ) {
            v.each( function( item, index ) {
                if ( isSimpleValue( item ) ) {
                    v[ index ] = trim( item );
                } else if ( isStruct( v ) ) {
                    v[ index ] = trimScope( item );
                }
            } );
        } else if ( isStruct( v ) ) {
            v = trimScope( v );
        }
    } );
}
</cfscript>
