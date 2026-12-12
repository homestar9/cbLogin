component extends="coldbox.system.testing.BaseTestCase" appMapping="/" {
    
    // Load on first test
    this.loadColdBox    = true;
    // Never unload until the request dies
    this.unloadColdBox  = false;

    variables.VALID_USERS = [
        { id: 1, emailAddress: "admin@domain.com", password: "adminPassword" },
        { id: 2, emailAddress: "user@domain.com", password: "userPassword" }
    ];

    // The one harness user with a second login step (see MockTwoFactorProvider@cblogin).
    // Kept out of VALID_USERS so existing specs keep logging in with a password alone.
    variables.TWO_FACTOR_USER = { id: 3, emailAddress: "twofactor@domain.com", password: "twoFactorPassword" };

    /*variables.INTERCEPTION_METHODS = [
        "onLoginInit",
        "onLoginAttempt",
        "onLogOut",
        "onLoginLayoutHead",
        "onLoginAlreadyBody"
    ];*/


    /**
     * Run Before all tests
     */
    function beforeAll() {
        super.beforeAll();
        // Wire up the test object with dependencies
        application.wirebox.autowire( this );
        // In-process requests share the test runner's own session and response, so a
        // real sessionRotate() here would rotate the runner's session. This ColdBox
        // instance belongs to the specs, so the stub does not leak into the running
        // app. Real rotation is proven over the wire in MainTest.
        prepareMock( getInstance( "LoginService@cblogin" ) ).$( "rotateSessionId" );
        // Every spec file starts with no failed attempts and no blocked IP.
        resetThrottleState();
        // Override module settings for testing
        //overrideModuleSettings();
    }

    /**
     * This function is tagged as an around each handler.  All the integration tests we build
     * will be automatically rolled backed. No database corruption
     * 
     * @aroundEach
     */
    function wrapInTransaction( spec ) {
        
        if ( spec.labels.findNoCase( "NoTransaction" ) ) {
            arguments.spec.body();
            return;
        }
        
        transaction action="begin" {
            try {
                arguments.spec.body();
            } catch ( any e ){
                rethrow;
            } finally {
                transaction action="rollback";
            }
        }
    }

    /**
     * resetThrottleState
     *
     * Empties the harness's audit tables, so a spec file starts with no failed
     * attempts and no blocked IP. Browser specs, cfhttp specs and manual testing
     * commit rows that count against 127.0.0.1 for `security.maxSeconds`;
     * without this, MainTest's throttling specs failed for 30 minutes after any
     * of them. The tables hold harness test data only.
     *
     * It runs once per spec file from beforeAll(), outside any transaction, and
     * commits. Never call it inside a spec's transaction: on SQL Server the
     * DELETE holds a table lock until the rollback, and every cfhttp request a
     * spec sends back into the server then waits on it until it times out.
     */
    private void function resetThrottleState() {
        queryExecute( "DELETE FROM loginAttempt" );
        queryExecute( "DELETE FROM blockedIp" );
    }

    /**
     * Parses an html string into a jsoup Document so specs can run css selectors against it.
     *
     * This goes through getJsoup() rather than the cbjsoup module's own parse() method on
     * purpose. cbjsoup declares parse() as returning a string, but jsoup actually hands back
     * an org.jsoup.nodes.Document. BoxLang checks declared return types and throws; Lucee and
     * Adobe do not. getJsoup() is declared "any", so the object comes back untouched on every
     * engine.
     *
     * @html The rendered html to parse.
     */
    private any function parseHtml( required string html ) {
        return getInstance( "jsoup@cbjsoup" ).getJsoup().parse( arguments.html );
    }

    /**
     * Records failed attempts for the current client IP through the configured audit
     * service, so a spec can start at a throttling threshold without posting the form
     * over and over. The spec transaction rolls the rows back.
     *
     * @count    How many failed attempts to record.
     * @username The username stored on each row.
     */
    private void function seedFailedAttempts( required numeric count, string username = "seed@domain.com" ) {
        var settings     = getInstance( "coldbox:moduleSettings:cblogin" );
        var auditService = getInstance( settings.auditService );
        var ipAddress    = getInstance( "LoginService@cblogin" ).getIpAddress();

        for ( var i = 1; i <= arguments.count; i++ ) {
            auditService.recordAttempt(
                username  = arguments.username,
                ipAddress = ipAddress,
                success   = false,
                event     = "cblogin:main.index",
                message   = "Seeded failure for a spec"
            );
        }
    }

    /**
     * Seeds just enough failed attempts that the current client IP has `total` recent
     * failures, whatever rows already exist.
     *
     * @total The failure count the IP should end up with.
     */
    private void function seedFailedAttemptsUpTo( required numeric total ) {
        var current = getInstance( "LoginService@cblogin" ).getFailedAttemptCount();
        seedFailedAttempts( max( 0, arguments.total - current ) );
    }

    /**
     * Counts the failed audit rows recorded for the current client IP.
     */
    private numeric function countFailedAttempts() {
        return getInstance( "QueryBuilder@qb" )
            .from( "loginAttempt" )
            .where( "ipAddress", getInstance( "LoginService@cblogin" ).getIpAddress() )
            .where( "success", 0 )
            .count();
    }

    /**
     * This function is used to parse the invalid fields from a struct.
     * It will return an array of field names that are expected to be in the validation error.
     * 
     * @fields The struct containing the invalid fields.
     */
    private array function parseInvalidFields( required struct fields ) {

        param arguments.fields._expectFields = [];
        param arguments.fields._ignoreFields = [];

        // create an array to hold the fields we expect to see in the validation error
        var expectFields = [];
        
        // loop through the invalid scenario and populate the errorfields array
        fields.each( function( key, value ) {
            if (
                key != "_expectFields" && 
                key != "_ignoreFields" && 
                !fields._ignoreFields.findNoCase( key )
            ) {
                expectFields.append( key );
            }
        } );

        return expectFields;

    }

    /**
     * This function runs the validation expectations for the given fields.
     * It will check if the fields are in the errorFields collection of the private collection.
     * 
     * @fields The fields to check for validation errors.
     * @event The event context to get the private collection from. Typed "any" on purpose:
     *        a bare "RequestContext" is not a resolvable component path here, and BoxLang
     *        checks declared argument types where Lucee and Adobe let it slide.
     */
    private void function runValidationExpectations( required any fields, required any event ) {
                
        // if fields is a struct, it's likely an object with field names as keys (like an invalid data scenario)
        var expectFields = ( isStruct( fields ) ? parseInvalidFields( fields ) : fields );
        var prc = event.getPrivateCollection();

        expect( expectFields ).toBeArray();
        expect( prc ).toHaveKey( "errorFields" );
        
        // loop through the required fields and check for errors
        for ( var item in expectFields ) {
            expect( prc.errorFields.findNoCase( item ) ).toBeTrue( "Expected error field: #item#" );
        }
    }
    
    /**
     * Todo: If we want to check for the firing of interceptor methods, expand and test these functions
     * saving this for potential future use.
     */
    private void function overideModuleSettings() {
        // override the module settings for testing
        var moduleSettings = getInstance( "coldbox:moduleSettings:cblogin" );

        moduleSettings.security.enableBlockedIp = false; // turn this off because our tests will eventually trigger this.

    }

    /**
     * Prepares the interceptor service mock and spies on the announce method.
     * This is used to verify that the expected interceptor methods are called during the test.
     
    private function prepMockInterceptorService() {
        // get the interceptor service and spy on the announce method
        variables.interceptorService = prepareMock( controller.getInterceptorService() );
        variables.interceptorService.$spy( "announce" );
    }

    private function runInterceptorExpectations( required array announcements ) {
        
        // filter the mocked interceptorservice call log to only include the desired
        var filteredLog = variables.interceptorService.$callLog().announce.filter( function( item ) {
            return announcements.findNoCase( item[ 1 ] );
        } );

        // make sure each expected method was called
        for ( var a= 1; a <= announcements.len(); a++ ) {
            var method = announcements[ a ];
            expect( filteredLog[ a ][ "state" ] ).toBe( method, "Expected interceptor method #a# to be '#method#' but it was #filteredLog[ a ][ 'state' ]#" );
        }
    }*/


}