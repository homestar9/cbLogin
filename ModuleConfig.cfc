/**
 * cbLogin module configuration.
 * Copyright (c) 2023-2026 Angry Sam Productions, Inc. MIT License (see LICENSE).
 */
component {

	// Module Properties
	this.title 				= "cblogin";
	this.author 			= "Angry Sam Productions, Inc.";
	this.webURL 			= "https://www.angrysam.com";
	this.description 		= "Login screens, password reset, throttling, remember-me and two-factor for ColdBox apps, built on cbAuth";
	this.version 			=  readPackageVersion();

	// Model Namespace
	this.modelNamespace		= "cblogin";

	// CF Mapping
	this.cfmapping			= "cblogin";
    this.entryPoint         = "/login";

	// Tier 1 theming: let the host app's /views and /layouts shadow the module's by name.
	this.viewParentLookup   = true;
	this.layoutParentLookup = true;

	// Dependencies
	this.dependencies 		= [
        "mixr",
        "cbauth",
        "cbmailservices"
    ];

	/**
	 * Configure Module
	 */
	function configure(){
		
        // This module's settings. The single source of truth lives in settingDefaults()
        // so onLoad() can re-read the pristine defaults and deep-merge them back over the
        // host overrides ColdBox shallow-merges on top (see onLoad / backfillDefaults).
        variables.settings = settingDefaults();

        // The module's layout file is layouts/Main.cfm (settings.views.layout = "main"). The old
        // value "Login.cfm" named a file that does not exist; it was harmless only because every
        // handler sets the layout explicitly (LoginService.applyLayout), but a wrong default is
        // exactly the class of bug this seam is meant to remove.
        variables.layoutSettings = {
            defaultLayout = "Main.cfm"
        };

        // Custom Declared Points
		variables.interceptorSettings = {
			customInterceptionPoints = [
				"onLoginSecurityCheck",
                "onLoginAttempt",
                "onPasswordResetAttempt",
                "onPasswordUpdateAttempt",
                "onLogOut",
                "onLoginLayoutHead",
                "onDeviceVerified"
			]
		};

		// Custom Declared Interceptors
		variables.interceptors = [
            { class="cblogin.interceptors.LoginSecurity", properties={} }
        ];

        // Cascading note: ColdBox shallow-merges a host app's `moduleSettings.cblogin`
        // (and an optional `config/modules/cblogin.cfc`) over these defaults, which would
        // otherwise clobber any partially overridden nested struct (e.g. setting
        // `security.humanVerifier` alone would drop the rest of `security`). onLoad()
        // heals that by deep-merging the shipped defaults back in, so hosts can override
        // individual nested keys without restating the whole struct.

	}

	/**
	 * Fired when the module is registered and activated.
	 */
	function onLoad(){
		// By now ColdBox has SHALLOW-merged the host app's moduleSettings.cblogin on top of
		// settingDefaults(), which clobbers any partially overridden nested struct
		// (e.g. security = { humanVerifier } drops the other security.* defaults). Heal it
		// by recursively backfilling the missing default keys, IN PLACE, so the single
		// struct ColdBox publishes as `coldbox:modulesettings:cblogin` (shared by the
		// handlers, the LoginSecurity interceptor, LoginService, and getModuleSettings())
		// carries the deep-merged result with no consumer changes.
		backfillDefaults( variables.settings, settingDefaults() );
	}

	/**
	 * afterAspectsLoad
	 *
	 * Runs once the whole app, every module included, has loaded: the first moment a
	 * host's two-factor provider or device store (often in a module of its own) can be
	 * built. Logs an error now, instead of at the first login, when the built-in set-up
	 * page is on but the provider lacks its step methods, or when device verification
	 * is on but cannot work. Never throws. Each check has its own try, so one failing
	 * check cannot skip the other.
	 *
	 * @event         The request context.
	 * @interceptData The interception data (unused).
	 */
	function afterAspectsLoad( event, interceptData ){
		try {
			wirebox.getInstance( "LoginService@cblogin" ).auditTwoFactorEnrolment();
		} catch ( any e ) {
			// A boot check must never stop the app from starting.
		}
		try {
			wirebox.getInstance( "DeviceVerification@cblogin" ).auditConfiguration();
		} catch ( any e ) {
			// A boot check must never stop the app from starting.
		}
	}

	/**
	 * Fired when the module is unregistered and unloaded
	 */
	function onUnload(){

	}

	/**
	 * The module's shipped default settings: the single source of truth, callable from
	 * both configure() (to seed the defaults) and onLoad() (to re-read pristine defaults
	 * and backfill the keys ColdBox's shallow parent-merge clobbered). Always declare new
	 * defaults here, never inline in configure().
	 */
	private struct function settingDefaults(){
        return {
            // Services
            authenticationService = "authenticationService@cbauth",
            rememberMeService = "", // wirebox lookup name; empty = no remember-me. Set to "rememberMeService@rememberMe" when the optional `rememberMe` module is installed.
            themeProvider = "", // optional. WireBox name of a host component implementing cblogin.interfaces.ILoginThemeProvider. When set, the host supplies the class prefix, stylesheets and colour-mode rules, so the login screens match the host's own UI. Empty = the module's standalone Nocturne look. A provider that fails is logged and the standalone look is used.
            mailService = "mailService@cbmailservices",
            auditService = "", // REQUIRED. WireBox name of a host component implementing cblogin.interfaces.ILoginAuditService. The module ships no default; while this is empty, the first /login/ request throws login.MissingAuditService. See the readme's "Provide an audit service" section for a copy-paste implementation.
            noIndex = true, // true to prevent search engines from indexing this module
            // Misc Settings
            titleSuffix = "", // appears after the all titles in the HTML title tag (e.g. | My Site)
            // Tier 2 theming: per-view overrides. Keys mirror the handler + action that
            // renders each view (e.g. Main.index -> mainIndex), and the paths follow the
            // same convention on disk: views/<handler>/<action>.cfm with partials sitting
            // flat in the handler folder. Hosts can either drop a same-named view in their
            // app (Tier 1, free) OR repoint a key here (Tier 2).
            views = {
                layout                 = "main",                      // module-relative layout name (no .cfm); not a handler view
                mainIndex              = "main/index",                // Main.index (the login page)
                mainForm               = "main/_form",                // login form partial
                resetIndex             = "reset/index",               // Reset.index
                resetForm              = "reset/_form",               // reset request form partial
                updateIndex            = "update/index",              // Update.index
                errorsOnBlockedRequest = "errors/onBlockedRequest",   // Errors.onBlockedRequest (403 page)
                errorsOnMissingPage    = "errors/onMissingPage",      // Errors.onMissingPage (404 page)
                emailReset             = "emails/passwordReset",      // reset-link email (no handler; grouped by domain)
                emailUpdated           = "emails/passwordUpdated",    // post-update confirmation email
                mainAlready            = "main/_already",             // already-logged-in panel rendered by main/index
                twoFactorIndex         = "twofactor/index",           // TwoFactor.index (the code page of the second login step)
                twoFactorSetupIndex    = "twofactorsetup/index",      // TwoFactorSetup (the built-in set-up page of required set-up at login)
                mainPasskey            = "main/_passkey",             // passkey button + sign-in form partial (rendered by main/index when passkeys are on)
                mainSso                = "main/_sso",                 // "Sign in with ..." buttons (rendered by main/index when the SSO provider lists any)
                deviceChecksIndex      = "devicechecks/index",        // DeviceChecks.index (the code page of device verification)
                emailDeviceCode        = "emails/deviceCode"          // the sign-in code email of device verification
            },
            // Tier 3 theming. The standalone look is the Nocturne UI kit. The layout's <head>
            // renders these in this order (later wins):
            //   1. the colour-mode boot script      (includes/boot/mode-boot.js, before any CSS)
            //   2. the kit + module stylesheet      (skipped when theme=unstyled)
            //   3. the kit palette                  (only when `palette` is set)
            //   4. the accent ramp                  (only when `accent` is set; see below)
            //   5. additionalStylesheet             (host CSS file URL or absolute URL)
            //   6. prc.styles                       (stylesheets a handler queued)
            //   7. onLoginLayoutHead interceptor    (last word; can inject inline styles)
            //   8. the human verifier's head markup (only when a verifier is configured)
            // Under a `themeProvider` (top level, above), steps 2-4 become the module-only
            // stylesheet (unless the provider opts out) followed by the provider's own
            // headMarkup. Hosts restyle by overriding the kit's `--ntn-*` tokens from their
            // additional stylesheet.
            //
            // `theme` picks the colour mode. LoginService.resolveTheme() is the single
            // source of truth for valid values:
            //   auto       follow the visitor's OS setting (light <-> dark), live
            //   light      always light
            //   dark       always dark
            //   unstyled   ship NO module CSS at all; host supplies everything
            // Deprecated 2.x values still work and log once: simpleAuto/simpleLight/simpleDark
            // become auto/light/dark, and none becomes auto (the --login-* tokens it relied
            // on are gone). An unknown value falls back to "auto" and logs a warning.
            //
            // `palette` picks one of the kit's accent palettes: amber, emerald, mono or
            // synthwave. Empty = the kit's own violet. An unknown name is ignored with a
            // warning; the valid names come from the built palettes in the Vite manifest.
            //
            // `accent` is the one-line brand shortcut, and it wins over `palette`: set it to a
            // hex colour (#6f42c1) or an oklch() colour and the module builds the kit's whole
            // accent ramp from it (models/AccentPalette.cfc), with readable ink on top. Other
            // CSS colour syntaxes are ignored with a warning.
            styling = {
                theme                = "auto", // auto | light | dark | unstyled (deprecated: simpleAuto | simpleLight | simpleDark | none)
                palette              = "",     // optional kit palette: amber | emerald | mono | synthwave; "" = violet
                accent               = "",     // optional brand colour: #rgb, #rrggbb or oklch(L C H)
                additionalStylesheet = "",     // URL/path to an extra stylesheet rendered after module CSS
                logo                 = "",     // optional URL to a host logo rendered in the layout's brand area
                showBadge            = false   // render the "Secured by ColdBox Auth" footer badge
            },
            // Remember Me Settings (only honored when `rememberMeService` is configured)
            rememberMe = {
                enabled = false,
                label = "Remember Me"
            },
            // Login settings
            login = {
                header = "Please Log In",
                title = "Login"
            },
            // Two-factor authentication (the optional second login step). The module owns
            // the flow and the code page; the host's provider owns the codes. Empty
            // `provider` = feature off, and nothing about login changes. A provider that
            // fails REFUSES the login (it never skips the step); to get back in during an
            // outage, set `provider` to "" and reinit. See docs/configuration.md.
            twoFactor = {
                provider       = "", // WireBox name of a host component implementing cblogin.interfaces.ITwoFactorProvider
                header         = "Two-Step Verification",
                title          = "Verify",
                pendingSeconds = 300, // how long a correct password stays valid while waiting for the code
                // Required set-up at login. On when `enabled` is true OR `event` is set; the
                // provider must then also implement cblogin.interfaces.ITwoFactorEnrolment,
                // and a user it says must set up 2FA sets it up before the login ends.
                // `event` set: your own set-up page (an event or URL). `event` empty: the
                // module's own page at /login/two-factor/setup/, which needs the provider to
                // implement cblogin.interfaces.ITwoFactorEnrolmentSteps too (without it,
                // set-up stays off and an error is logged).
                enrolment = {
                    enabled        = false,
                    event          = "",
                    pendingSeconds = 600 // fixed window for the set-up page; never extended
                }
            },
            // Device verification. After a correct password, a user with no second step
            // (no two-factor methods) who signs in from a browser without a known-device
            // cookie for them is emailed a 6-digit code. A right code logs them in and
            // marks the browser as known. It is a device check, NOT two-factor login.
            // Remember-me recall, passkeys and SSO never ask for it. The host's store
            // keeps known devices and counts code sends. If the code email cannot be
            // sent, the user is let in and an error is logged. See docs/configuration.md.
            deviceVerification = {
                enabled         = false,
                store           = "",       // REQUIRED when enabled. WireBox name of a host component implementing cblogin.interfaces.IDeviceStore
                rememberDays    = 365,      // how long the known-device cookie lasts
                cookieName      = "cblogin_device",
                codeMinutes     = 10,       // how long a sign-in code works
                maxCodesPerHour = 5,        // codes one user can be sent per hour; past it, the sign-in is refused until the hour passes
                emailSubject    = "Your sign-in code",
                header          = "Verify this device",
                title           = "Verify device"
            },
            // Passkey sign-in (WebAuthn). The module owns the button, the challenge and the
            // sign-in route; the host's provider owns the WebAuthn checks and the stored
            // credentials. Empty `provider` = feature off. A provider that fails while
            // building options hides the button (the password form keeps working); one
            // that fails while verifying refuses that sign-in. See docs/configuration.md.
            passkeys = {
                provider       = "", // WireBox name of a host component implementing cblogin.interfaces.IPasskeyProvider
                pendingSeconds = 300 // how long an issued challenge stays valid
            },
            // Single sign-on ("Sign in with Google"). The module owns the buttons, the
            // one-time state, the round trip and the login; the host's provider owns the
            // protocol and which user an outside account belongs to (the loginSso module
            // ships one). Empty `provider` = feature off. A provider that fails while
            // listing buttons hides them (the password form keeps working); one that fails
            // during a sign-in refuses it. See docs/configuration.md.
            sso = {
                provider       = "", // WireBox name of a host component implementing cblogin.interfaces.ISsoProvider
                pendingSeconds = 600 // how long a visitor has to finish signing in at the identity provider
            },
            // The "You are Logged In" panel (views/main/_already), shown when an
            // already-authenticated user lands on /login/. Without a destination the
            // panel is a dead end (welcome text + logout only), so the Continue button
            // gives them a way onward. Destination priority: continueTarget (when set)
            // -> rc.target (the resolved return target, which falls back to
            // relocate.onLogin). The button hides itself when the destination would be
            // the login page again -- see LoginService.resolveContinueUrl().
            alreadyLoggedIn = {
                continueLabel  = "Continue", // text on the Continue button
                continueTarget = "",         // explicit destination: an event ("dashboard.index"), a /URI, or a URL. Empty = fall back to rc.target
                message        = ""          // optional RAW HTML rendered at the bottom of the panel. Developer-authored config, same trust level as a view. Never populate from user input.
            },
            // Password Reset Request settings
            reset = {
                header = "Reset Password",
                title = "Reset Password",
                event = "login.update.", // the event to fire when the user clicks the reset link in their email
                emailSubject = "Password Reset Request",
                expireHours = 24 // number of hours before a reset key expires
            },
            // Update Password settings
            update = {
                header = "Update Password",
                title = "Update Password",
                emailSubject = "Your Password Has Been Changed" // subject of the confirmation email sent after a successful password update
            },
            // Email Settings
            email = {
                from = "webmaster@domain.com",
                layout = "email", // if filled in, renderer will use renderLayout() instead of view()
                layoutModule = "cblogin",
                type = "html", // html or text
                linkBaseUrl = "", // trusted origin for links in emails, e.g. "https://www.example.com" (no path). Empty = build links from the request's host, which a client can forge unless config/Router.cfc sets a fixed base URL.
                mastheadHelper = '/' & this.cfmapping & "/includes/helpers/emailMasthead.cfm", // if populated, can be used to help with branding on outbound emails
                styleHelper= '/' & this.cfmapping & "/includes/helpers/emailStyles.cfm" // if populated, can be used to help with branding on outbound emails
            },
            // Relocations
            relocate = {
                onLogOut = "login.", // where to redirect after logout defaults to the web root
                onLogin = "login.", // where to redirect after login defaults to the web root
                onAlreadyLoggedIn = "login.", // where to redirect if the user attempts to do something only guests can do
                onResetComplete = "login.", // where to redirect after requesting a password reset
                onUpdateComplete = "login.", // where to redirect after password update
                onUpdateInvalidKey = "login.", // where to redirect if they pass a bad key
                onAuthenticationDenied = "login.", // where to redirect when canAuthenticate() returns false (e.g. email not verified, account suspended, wrong account type)
                onBlockedRequest = "cblogin:errors.onBlockedRequest", // Override event if the request is blocked (must be full event!)
                honorReturnTarget = true, // after login, send the user back to the page they originally requested (a safe "target" param or cbSecurity's captured URL). Set false to always use onLogin.
                allowedRedirectHosts = [] // extra hostnames allowed for absolute-URL return targets. The current site's own host is always allowed; everything else is rejected as an open-redirect risk.
            },
            // username and password settings
            username: {
                label: "Email Address",
                type: "email", // email or string
                maxSize: 128,
                autocomplete: "email",
                placeholder: ""
            },
            // Password requirement settings
            password: {
                label: "Password",
                minSize: 8,
                maxSize: 128,
                autocomplete: "current-password",
                placeholder: ""
            },
            // security settings
            security = {
                humanVerifier = "", // wirebox lookup name of an `IHumanVerifier` impl; empty disables the soft challenge
                enableBlockedIp = true, // block ip address after maxFailedLoginsByIp is reached. false = no IP blocking at all (existing blocks are ignored too)
                minFailedLoginsByIp = 5, // once reached, the human verifier challenge is required (when configured)
                maxFailedLoginsByIp = 10, // once reached, locks ipAddress,
                maxSeconds =  1800, // (1800 = 30 minutes) number of seconds to count failed login attempts
                blockSeconds = 3600, // (3600 = 60 minutes) number of seconds to block the ip address
                trustUpstream = false, // trust a proxy header for the client ip address. Only behind a proxy you control.
                upstreamIpHeader = "", // header read when trustUpstream is true; its rightmost entry is used. Empty = X-Forwarded-For. Behind a CDN + load balancer, name the CDN's header (e.g. CF-Connecting-IP)
                rotateSessionId = true // give the session a new id at login and when a login is pending (session fixation). false only for hosts that write their own session cookies
            },
            // Response security headers sent on every page that renders the login layout.
            // Each key is one header, and an EMPTY STRING means "do not send that header".
            // A host that already sends its own headers (cbSecurity's securityHeaders, or a
            // custom interceptor) should set the matching keys to "" so the two never fight.
            //
            // `contentSecurityPolicy` ships EMPTY on purpose. A CSP is a single policy for the
            // whole page, and this module cannot know the values a host needs: the captcha
            // provider, the `onLoginLayoutHead` interceptor, and anything pushed into
            // `prc.scripts` are all host decisions. The old hard-coded policy allowed iframes
            // only from Google, which silently blocked hCaptcha and Turnstile -- the two other
            // providers `IHumanVerifier` is built for. Do not re-add a shipped default policy.
            // See "Response security headers" in docs/configuration.md.
            //
            // Filling this in REPLACES any policy the host already sent for login pages, so
            // only set it in a host that sends no CSP of its own.
            //
            // `referrerPolicy` keeps login URLs out of the Referer header sent to whatever the
            // user opens next. The browser default (strict-origin-when-cross-origin) sends the
            // FULL path on SAME-ORIGIN navigations, and these URLs carry password-reset and
            // email-verification tokens in the query string.
            //
            // strict-origin, not no-referrer: a bare origin still satisfies an origin-comparing
            // CSRF check (OriginGuard falls back to Referer when Sec-Fetch-Site and Origin are
            // both absent), whereas no-referrer deletes the header entirely. Plain `origin` was
            // rejected because it still sends the origin across an https -> http downgrade.
            //
            // The values are validated and emitted by LoginService.resolveSecurityHeaders().
            securityHeaders = {
                contentSecurityPolicy = "",             // empty = this module sends no CSP header
                frameOptions          = "SAMEORIGIN",   // DENY | SAMEORIGIN, or "" to disable
                referrerPolicy        = "strict-origin" // any Referrer-Policy token, or "" to disable
            },
            errors = {
                onInvalidRoute = "cblogin:errors.notFound"
            },
            // mixr settings — Vite driver (mixr 3.0). Asset URLs come back already
            // prefixed with the module root (prependModuleRoot defaults to true), so
            // they resolve wherever the module is mounted with no work in the layout.
            mixr = {
                "driver": "vite",
                "manifestPath": "/includes/vite-manifest.json",
                "buildPath": "/includes",
                "hotFilePath": "/includes/hot",
                // dev-server HMR only in development; shipped/prod hosts read the
                // committed manifest. commandbox-dotenv supplies ENVIRONMENT.
                "devMode": ( getSystemSetting( "ENVIRONMENT", "production" ) == "development" )
            }
		};
	}

	/**
	 * Recursively fills in keys present in `defaults` but missing from `target`, mutating
	 * `target` in place. Existing keys in `target` (host overrides) always win; nested
	 * structs are merged key-by-key instead of being replaced, which is the deep merge
	 * ColdBox's shallow structAppend does not do.
	 *
	 * @target   The live settings struct to mutate (host overrides already applied).
	 * @defaults The shipped defaults to backfill from.
	 */
	private void function backfillDefaults( required struct target, required struct defaults ){
		for ( var key in arguments.defaults ){
			if ( !arguments.target.keyExists( key ) ){
				// Deep-copy struct/array defaults so request-time mutation can never reach
				// back into a shared default value.
				arguments.target[ key ] = isStruct( arguments.defaults[ key ] ) || isArray( arguments.defaults[ key ] )
					? duplicate( arguments.defaults[ key ] )
					: arguments.defaults[ key ];
			} else if ( isStruct( arguments.target[ key ] ) && isStruct( arguments.defaults[ key ] ) ){
				backfillDefaults( arguments.target[ key ], arguments.defaults[ key ] );
			}
			// else: target already holds a host override -> keep it
		}
	}

    /**
	 * readPackageVersion
	 * Reads this module's version out of box.json, which is the single source of truth for it.
	 * CommandBox, ForgeBox and the build (`package show version`) all read box.json
	 *
	 * @return The semver from box.json, or "" if it cannot be read.
	 */
	private string function readPackageVersion(){

		try {

			var boxJsonPath = getDirectoryFromPath( getCurrentTemplatePath() ) & "box.json";

			if ( !fileExists( boxJsonPath ) ) {
				return "";
			}

			var boxJson = deserializeJSON( fileRead( boxJsonPath ) );

			return structKeyExists( boxJson, "version" ) ? boxJson.version : "";

		} catch ( any e ) {
			return "";
		}

	}

}
