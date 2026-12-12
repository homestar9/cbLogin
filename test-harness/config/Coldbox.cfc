component{

	// Configure ColdBox Application
	function configure(){

		// coldbox directives
		variables.coldbox = {
			//Application Setup
			appName 				= "Module Tester",

			//Development Settings
			reinitPassword			= "",
			handlersIndexAutoReload = true,
			modulesExternalLocation = [],

			//Implicit Events
			defaultEvent			= "",
			requestStartHandler		= "",
			requestEndHandler		= "",
			applicationStartHandler = "",
			applicationEndHandler	= "",
			sessionStartHandler 	= "",
			sessionEndHandler		= "",
			missingTemplateHandler	= "",

			//Error/Exception Handling
			exceptionHandler		= "",
			onInvalidEvent			= "",
			customErrorTemplate 	= "/coldbox/system/exceptions/Whoops.cfm",

			//Application Aspects
			handlerCaching 			= false,
			eventCaching			= false
		};

		// environment settings, create a detectEnvironment() method to detect it yourself.
		// create a function with the name of the environment so it can be executed if that environment is detected
		// the value of the environment is a list of regex patterns to match the cgi.http_host.
		variables.environments = {
			development = "localhost,127\.0\.0\.1"
		};

		// Module Directives
		variables.modules = {
			// An array of modules names to load, empty means all of them
			include = [],
			// An array of modules names to NOT load, empty means none
			exclude = []
		};

		//Register interceptors as an array, we need order
		variables.interceptors = [
		];

		//LogBox DSL
		variables.logBox = {
			// Define Appenders
			appenders = {
				myConsole : { class : "ConsoleAppender" },
				files : {
					class="RollingFileAppender",
					properties = {
						filename = "tester", filePath="/#appMapping#/logs"
					}
				}
			},
			// Root Logger
			root = { levelmax="WARN", appenders="*" }, // 0=Fatal, Error=1, warn=2, 3=Info 4=debug etc...
			// Implicit Level Categories
			warn = [ "coldbox.system" ]
		};

        variables.moduleSettings = {
			cbAuth     : { userServiceClass : "UserService" }, // cbauth requirement
            qb = {
                defaultGrammar = "SqlServerGrammar@qb"
            },
            rememberMe = {
                userServiceClass = "UserService",
                // Test-only key from .env. Never reuse it in a real app. If it is missing,
                // startup fails with an error that names REMEMBER_ME_KEY (see .env.example).
                tokenEncryptKey = getSystemSetting( "REMEMBER_ME_KEY" ),
                days = 30
            },
            // Test-only verifier for the passkey adapter. Every engine serves the
            // harness on this one origin. A memory store, so each restart starts
            // with no passkeys.
            cbpasskeys = {
                rpId             = "localhost",
                rpName           = "cbLogin harness",
                origins          = [ "http://localhost:55725" ],
                userVerification = "required",
                residentKey      = "required",
                credentialStore  = "MemoryCredentialStore@cbpasskeys"
            },
            cblogin = {
                auditService = "QbLoginAuditService", // harness copy of the old shipped default (test-harness/models/)
                rememberMeService = "rememberMeService@rememberMe",
                rememberMe = {
                    enabled = true,
                    label = "Remember Me"
                },
                security = {
                    humanVerifier = "MockHumanVerifier@cblogin"
                },
                // Only twofactor@domain.com is enrolled in the mock, so the other
                // harness users still log in with a password alone.
                // Required set-up at login is on, with the harness set-up page
                // (handlers/Enrol.cfc). The mock requires it of nobody until a spec, or
                // the /main/browserEnrolUser endpoint, names a user in mustEnrolUsernames.
                twoFactor = {
                    provider  = "MockTwoFactorProvider@cblogin",
                    enrolment = {
                        event = "enrol.index"
                    }
                },
                // The real cbpasskeys adapter (models/CbPasskeysProvider.cfc), so the
                // harness behaves like a host. PasskeysTest switches to
                // MockPasskeyProvider@cblogin, which does no WebAuthn crypto.
                passkeys = {
                    provider = "CbPasskeysProvider"
                },
                // Shows a "Sign in with Mock ID SSO" button. The mock sends the browser to
                // a fake host (idp.example.test); finish by hand with
                // /login/sso/callback/?state=<state from that URL>&code=good.
                // models/testing/MockSsoProvider.cfc lists the other codes.
                sso = {
                    provider = "MockSsoProvider@cblogin"
                },
                // Off, so the other specs sign in without a code. DeviceChecksTest and
                // /main/browserDeviceCheck switch it on and back. The in-memory store
                // forgets every device on a restart or a reinit.
                deviceVerification = {
                    enabled = false,
                    store   = "MockDeviceStore@cblogin"
                },
                errors = {
                    onInvalidRoute = "main.notFound" 
                }
            }
		};

	}

	/**
	 * Load the Module you are testing
	 */
	function afterAspectsLoad( event, interceptData, rc, prc ){

		controller.getModuleService()
			.registerAndActivateModule(
				moduleName 		= request.MODULE_NAME,
				invocationPath 	= "moduleroot"
			);

		// The login module + its mixr dependency are registered HERE, in afterAspectsLoad —
		// after ColdBox's Renderer singleton already loaded its applicationHelper UDFs during
		// startup (LoaderService.startup order: activateAllModules -> Renderer.startup ->
		// announce "afterAspectsLoad"). mixr registers the global mixr() helper via
		// applicationHelper, so without forcing a reload the helper never reaches view/layout
		// scope and layouts/Main.cfm throws "Variable MIXR is undefined". Handlers are
		// unaffected (EventHandler.onHandlerDIComplete reloads helpers per request). This
		// mirrors mixr's own test-harness; see modules/mixr/AGENTS.md "Why the harness
		// force-loads renderer helpers". Harness-only quirk: real host apps install login
		// conventionally, so mixr activates before the Renderer starts.
		controller.getRenderer().loadApplicationHelpers( force = true );

	}

}
