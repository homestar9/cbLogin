/**
 * MemoryStorage
 *
 * A stand-in for cbAuth's `SessionStorage@cbauth` in unit specs: get, set,
 * delete and exists over a plain struct. Make a new one to simulate a new
 * session.
 */
component {

    /**
     * init
     *
     * Starts empty.
     */
    function init() {
        variables.data = {};
        return this;
    }

    /**
     * get
     *
     * Returns the stored value, or the default.
     *
     * @key          The key.
     * @defaultValue Returned when the key is not stored.
     */
    any function get( required string key, any defaultValue = "" ) {
        return variables.data.keyExists( arguments.key ) ? duplicate( variables.data[ arguments.key ] ) : arguments.defaultValue;
    }

    /**
     * set
     *
     * Stores a copy of the value, as a real session store would.
     *
     * @key   The key.
     * @value The value.
     */
    function set( required string key, required any value ) {
        variables.data[ arguments.key ] = duplicate( arguments.value );
        return this;
    }

    /**
     * delete
     *
     * Removes the key.
     *
     * @key The key.
     */
    boolean function delete( required string key ) {
        return structDelete( variables.data, arguments.key, true );
    }

    /**
     * exists
     *
     * Returns whether the key is stored.
     *
     * @key The key.
     */
    boolean function exists( required string key ) {
        return variables.data.keyExists( arguments.key );
    }

    /**
     * keys
     *
     * Returns every stored key, sorted, so a spec can see what is left.
     */
    array function keys() {
        var result = structKeyArray( variables.data );
        arraySort( result, "textnocase" );
        return result;
    }

}
