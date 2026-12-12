component extends="coldbox.system.testing.BaseTestCase" appMapping="/" {

    property name="qb" inject="provider:QueryBuilder@qb";
    property name="wirebox" inject="wirebox";
    
    // Load on first test
    this.loadColdBox    = true;
    // Never unload until the request dies
    this.unloadColdBox  = true; // reset between tests manually
    

    /**
     * Run Before all tests
     */
    function beforeAll() {
        // Keep the module identity alive across the request-scope wipes.
        //
        // Application.cfc sets request.MODULE_NAME / MODULE_PATH ONCE at request start. But
        // reset( wipeRequest: true ) calls structClear( request ), and it runs both here (for
        // a fwreinit-style reset between test files) AND in the parent afterTests() after each
        // unit bundle (because unloadColdBox = true). So by the time a *later* unit bundle gets
        // here, the request scope has already been wiped clean and request.MODULE_NAME is gone.
        //
        // The harness's config/Coldbox.cfc afterAspectsLoad reads request.MODULE_NAME to
        // re-register the module-under-test when super.beforeAll() boots ColdBox below. If it's
        // missing, that reload throws "Element MODULE_NAME is undefined in REQUEST" and the
        // whole bundle errors out (this is the GLOBAL BUNDLE EXCEPTION you'd see on the unit
        // specs). Integration specs don't hit it because they never wipe the request.
        //
        // Fix: stash the values in the application scope (which survives the request wipe) the
        // first time we see them, then restore request.MODULE_NAME / MODULE_PATH from there
        // after every reset. We re-seed whatever Application.cfc set (no hardcoded module name),
        // so the harness stays generic and can test any module.
        if ( request.keyExists( "MODULE_NAME" ) ) {
            application._harnessModuleName = request.MODULE_NAME;
        }
        if ( request.keyExists( "MODULE_PATH" ) ) {
            application._harnessModulePath = request.MODULE_PATH;
        }

        reset( wipeRequest: true );

        if ( application.keyExists( "_harnessModuleName" ) ) {
            request.MODULE_NAME = application._harnessModuleName;
        }
        if ( application.keyExists( "_harnessModulePath" ) ) {
            request.MODULE_PATH = application._harnessModulePath;
        }

        super.beforeAll();
        // Wire up the test object with dependencies
        application.wirebox.autowire( this );
    }


    /**
     * This function is tagged as an around each handler.  All the tests we build
     * will be automatically rolled backed. No database corruption
     * 
     * @aroundEach
     */
    function wrapInTransaction( spec ) {
        
        if ( spec.labels.findNoCase( "NoTransaction" ) ) {
            //debug( "No transaction for this spec!" );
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
     * usePendingLogins
     *
     * Gives a LoginService under test its own PendingLogins over the given
     * storage, and returns it so a spec can move the clock or swap the
     * storage later. Stubbing and injecting in one call means no spec can
     * forget one half and write to the test runner's real session.
     *
     * @model   The LoginService mock.
     * @storage A stand-in for SessionStorage@cbauth (a MemoryStorage or a stub).
     * @now     Epoch seconds the clock returns; "" keeps the real clock.
     */
    any function usePendingLogins( required any model, required any storage, any now = "" ) {
        var pendingLogins = createMock( "cblogin.models.PendingLogins" );
        getWireBox().autowire( pendingLogins );
        pendingLogins.$( "getStorage", arguments.storage );
        if ( isNumeric( arguments.now ) ) {
            pendingLogins.$( "epochSeconds", arguments.now );
        }
        arguments.model.$property( propertyName = "pendingLogins", mock = pendingLogins );
        return pendingLogins;
    }


    // shortcut to populate the model with a memento
    function populate() {
        return getInstance( "Wirebox" ).getInstance( "Population@cbDelegates" ).populate( argumentCollection = arguments );
    }

}