/**
 * CapturingMailResult
 *
 * What `CapturingMailService.send()` returns: the two methods of cbMailServices'
 * Mail bean that the login module reads.
 */
component {

    /**
     * init
     *
     * @failing Whether this send reports an error.
     */
    function init( boolean failing = false ) {
        variables.failing = arguments.failing;
        return this;
    }

    /**
     * hasErrors
     *
     * Returns whether the send failed.
     */
    boolean function hasErrors() {
        return variables.failing;
    }

    /**
     * getResultMessages
     *
     * Returns the error messages of a failed send.
     */
    array function getResultMessages() {
        // An if, not a ternary: Adobe cannot parse array literals in both branches.
        if ( variables.failing ) {
            return [ "CapturingMailService was told to fail." ];
        }
        return [];
    }

}
