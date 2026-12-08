component 
    implements="cbsecurity.interfaces.IAuthUser,cblogin.interfaces.ILoginUser"
    accessors="true"
    hint="I am a dummy user object for testing."
{


    property name="id" default="";
    property name="emailAddress" default="";
    property name="password" default="";
    property name="passwordResetKey" default="";
    property name="passwordResetExpirationDate" default="";
    property name="emailVerified" default="true" type="boolean";
    property name="firstName" default="";
    // Test toggle so individual specs can flip the canAuthenticate() gate.
    property name="authenticationAllowed" default="true" type="boolean";


    /**
     * constructor
     */
    User function init() {
        return this;
    }

    /** ILoginUser interface methods **/

    /**
     * isLoaded
     * Null-object pattern marker.
     */
    function isLoaded() {
        return len( getId() );
    }

    /**
     * getUsername
     */
    string function getUsername() {
        return getEmailAddress();
    }

    /**
     * getDisplayName
     * Returns the user's first name, falling back to the username.
     */
    string function getDisplayName() {
        return len( variables.firstName ) ? variables.firstName : getUsername();
    }

    /**
     * canAuthenticate
     * Test gate: requires email to be verified AND the test toggle to be on.
     */
    boolean function canAuthenticate() {
        return isEmailVerified() && getAuthenticationAllowed();
    }

    /**
     * isEmailVerified
     */
    boolean function isEmailVerified() {
        return getEmailVerified();
    }

    /**
     * createPasswordResetKey
     * Reference implementation: createUuid() is fine here (see ILoginUser docs --
     * the key is email-bound, expiring, single-use, and throttled). A high-value
     * host would swap in a CSPRNG-derived key.
     *
     * @expirationDate
     */
    string function createPasswordResetKey( required date expirationDate ) {
        setPasswordResetKey( createUuid() );
        setPasswordResetExpirationDate( arguments.expirationDate );
        return getPasswordResetKey();
    }

    /**
     * isValidPasswordResetKey
     * Matches the stored key and enforces expiry. The len() guard stops an empty
     * stored key (e.g. after the key was consumed) from ever matching.
     *
     * @key
     */
    boolean function isValidPasswordResetKey( required string key ) {
        return (
            len( getPasswordResetKey() ) &&
            compare( arguments.key, getPasswordResetKey() ) == 0 &&
            getPasswordResetExpirationDate() > now()
        );
    }

    /**
     * updatePassword
     * Persists the new password AND clears the reset key so the reset link
     * cannot be replayed (single-use, per the ILoginUser contract).
     *
     * @newPassword
     */
    void function updatePassword( required string newPassword ) {
        setPassword( arguments.newPassword );
        // Single-use: invalidate the reset key now that it has been consumed.
        setPasswordResetKey( "" );
        setPasswordResetExpirationDate( "" );
        // persist!
    }


    /** IAuthUser interface methods **/

    /**
     * Return the unique identifier for the user
     */
    function getId() {
        return variables.id;
    }

    /**
     * Verify if the user has one or more of the passed in permissions
     *
     * @permission One or a list of permissions to check for access
     */
    boolean function hasPermission( required permission ) {
        return true;
    }

    /**
     * Verify if the user has one or more of the passed in roles
     *
     * @role One or a list of roles to check for access
     */
    boolean function hasRole( required role ) {
        return true;
    }

}
