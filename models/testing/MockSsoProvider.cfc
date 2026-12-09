/**
 * MockSsoProvider
 *
 * Test implementation of `cblogin.interfaces.ISsoProvider`. It talks to no
 * identity provider, so it is NOT suitable for production. It keeps the
 * contract's shape so the module's flow and the compliance spec can run
 * against it.
 *
 * start() returns a URL on a fake identity provider carrying the state.
 * finish() decides by the callback's `code`:
 *
 * | code        | result                                                   |
 * | ----------- | -------------------------------------------------------- |
 * | `good`      | harness user 1 (admin@domain.com)                        |
 * | `twofactor` | harness user 3 (twofactor@domain.com), who has 2FA       |
 * | `outage`    | throws `ssoUnavailable`                                  |
 * | `explode`   | throws an unrelated type (the module treats it as an outage) |
 * | `garbage`   | returns a string instead of a user                       |
 * | anything else, or a missing code | throws `ssoRejected`                |
 *
 * It also refuses a callback whose `flow.nonce` is not the one start() made.
 *
 * Auto-mapped via the module namespace as `MockSsoProvider@cblogin`.
 */
component
    implements="cblogin.interfaces.ISsoProvider"
    singleton
    accessors="true"
{

    property name="wirebox" inject="wirebox";

    /**
     * The buttons getProviders() returns.
     */
    property name="providers" type="array";

    /**
     * When true, getProviders() throws, to simulate a broken provider.
     */
    property name="failingList" type="boolean";

    /**
     * When true, start() throws, to simulate a broken provider.
     */
    property name="failingStart" type="boolean";

    /**
     * Every context start() and finish() received, oldest first.
     */
    property name="contextLog" type="array";


    /**
     * init
     *
     * Initializes the mock in its default state.
     */
    function init() {
        return reset();
    }


    /**
     * reset
     *
     * Puts the mock back in its default state: one "mock" button, nothing failing.
     */
    function reset() {
        // Keys quoted so Adobe keeps their case.
        variables.providers    = [ { "id" : "mock", "label" : "Mock ID SSO" } ];
        variables.failingList  = false;
        variables.failingStart = false;
        variables.contextLog   = [];
        return this;
    }


    /**
     * getProviders
     *
     * Returns the configured buttons.
     *
     * @context Reserved; empty today.
     */
    array function getProviders( struct context = {} ) {
        if ( variables.failingList ) {
            throw( type = "MockSsoProvider.Failure", message = "Simulated provider failure" );
        }
        return duplicate( variables.providers );
    }


    /**
     * start
     *
     * Returns a fake authorization URL carrying the state, and a nonce in `flow`.
     *
     * @providerId The provider the visitor chose.
     * @context    `{ state, callbackUrl }`.
     */
    struct function start( required string providerId, required struct context ) {

        if ( variables.failingStart ) {
            throw( type = "MockSsoProvider.Failure", message = "Simulated provider failure" );
        }

        variables.contextLog.append( { "method" : "start", "providerId" : arguments.providerId, "context" : duplicate( arguments.context ) } );

        var nonce = "nonce-" & lCase( replace( createUUID(), "-", "", "all" ) );

        return {
            "url"  : "https://idp.example.test/authorize?client_id=harness"
                & "&state=" & arguments.context.state
                & "&redirect_uri=" & urlEncodedFormat( arguments.context.callbackUrl ),
            "flow" : { "nonce" : nonce }
        };

    }


    /**
     * finish
     *
     * Decides by `params.code` (see the table above).
     *
     * @providerId The provider the sign-in started with.
     * @params     The callback's query string values.
     * @context    `{ callbackUrl, flow }`.
     */
    any function finish( required string providerId, required struct params, required struct context ) {

        variables.contextLog.append( { "method" : "finish", "providerId" : arguments.providerId, "context" : duplicate( arguments.context ) } );

        if ( arguments.params.keyExists( "error" ) ) {
            throw( type = "ssoRejected", message = "Identity provider returned an error" );
        }

        if (
            !arguments.context.keyExists( "flow" ) || !isStruct( arguments.context.flow ) ||
            !arguments.context.flow.keyExists( "nonce" ) || !reFind( "^nonce-[a-f0-9]{32}$", arguments.context.flow.nonce )
        ) {
            throw( type = "ssoRejected", message = "Flow is missing its nonce" );
        }

        var code = ( arguments.params.keyExists( "code" ) && isSimpleValue( arguments.params.code ) ) ? arguments.params.code : "";

        switch ( code ) {
            case "good":
                return getUserService().retrieveUserByUsername( "admin@domain.com" );
            case "twofactor":
                return getUserService().retrieveUserByUsername( "twofactor@domain.com" );
            case "outage":
                throw( type = "ssoUnavailable", message = "Simulated identity provider outage" );
            case "explode":
                throw( type = "MockSsoProvider.Failure", message = "Simulated provider bug" );
            case "garbage":
                return "not a user";
        }

        throw( type = "ssoRejected", message = "Unknown account" );

    }


    /**
     * getUserService
     *
     * Returns the host's user service, the one cbAuth uses.
     */
    private any function getUserService() {
        return variables.wirebox.getInstance( "authenticationService@cbauth" ).getUserService();
    }

}
