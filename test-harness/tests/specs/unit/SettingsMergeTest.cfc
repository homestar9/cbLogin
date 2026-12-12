/**
 * Verifies that ModuleConfig.onLoad() deep-merges the shipped settingDefaults() back over
 * the host overrides ColdBox shallow-merges on top. The harness config
 * (test-harness/config/Coldbox.cfc) overrides only a few NESTED keys under `login`:
 * rememberMeService, rememberMe.enabled/label, security.humanVerifier, and
 * errors.onInvalidRoute.
 *
 * Before the fix, ColdBox's shallow structAppend would replace the whole `security`
 * struct, dropping enableBlockedIp / maxFailedLoginsByIp / maxSeconds / etc. These specs
 * assert the host overrides win AND the unspecified defaults survive the merge.
 */
component extends="tests.resources.BaseUnitSpec" {

    function run() {

        describe( "ModuleConfig settings deep-merge", function() {

            beforeEach( function() {
                // The live struct ColdBox publishes as coldbox:modulesettings:cblogin --
                // the same reference shared by handlers, the interceptor, and LoginService.
                variables.settings = getInstance( "coldbox:moduleSettings:cblogin" );
            } );

            it( "applies the host's nested security override", function() {
                expect( settings.security.humanVerifier ).toBe( "MockHumanVerifier@cblogin" );
            } );

            it( "keeps the security.* defaults the host did NOT override", function() {
                expect( settings.security.enableBlockedIp ).toBeTrue();
                expect( settings.security.minFailedLoginsByIp ).toBe( 5 );
                expect( settings.security.maxFailedLoginsByIp ).toBe( 10 );
                expect( settings.security.maxSeconds ).toBe( 1800 );
                expect( settings.security.blockSeconds ).toBe( 3600 );
                expect( settings.security ).toHaveKey( "trustUpstream" );
                expect( settings.security.trustUpstream ).toBeFalse();
            } );

            it( "applies the host's rememberMe and errors overrides", function() {
                expect( settings.rememberMe.enabled ).toBeTrue();
                expect( settings.rememberMe.label ).toBe( "Remember Me" );
                expect( settings.errors.onInvalidRoute ).toBe( "main.notFound" );
            } );

            it( "ships the redirect-after-login defaults", function() {
                expect( settings.relocate ).toHaveKey( "honorReturnTarget" );
                expect( settings.relocate.honorReturnTarget ).toBeTrue();
                expect( settings.relocate ).toHaveKey( "allowedRedirectHosts" );
                expect( settings.relocate.allowedRedirectHosts ).toBeArray();
                expect( settings.relocate.allowedRedirectHosts ).toBeEmpty();
            } );

            it( "preserves top-level default structs the host never touched", function() {
                // views is a default struct with no host override -> must be intact.
                expect( settings.views ).toHaveKey( "layout" );
                expect( settings.views ).toHaveKey( "mainForm" );
                expect( settings.views ).toHaveKey( "emailReset" );
                expect( settings.views ).toHaveKey( "emailUpdated" );
                expect( settings.views.mainIndex ).toBe( "main/index" );
                // a sampling of other untouched default groups
                expect( settings.password.minSize ).toBe( 8 );
                expect( settings.reset.expireHours ).toBe( 24 );
                expect( settings.email.type ).toBe( "html" );
            } );

            it( "ships the already-logged-in panel defaults", function() {
                // The Tier 2 view key for the "You are Logged In" panel.
                expect( settings.views ).toHaveKey( "mainAlready" );
                expect( settings.views.mainAlready ).toBe( "main/_already" );
                // The panel's config block: Continue button + optional raw-HTML message.
                expect( settings ).toHaveKey( "alreadyLoggedIn" );
                expect( settings.alreadyLoggedIn.continueLabel ).toBe( "Continue" );
                expect( settings.alreadyLoggedIn.continueTarget ).toBe( "" );
                expect( settings.alreadyLoggedIn.message ).toBe( "" );
            } );

            it( "ships the device verification defaults, with the host's partial override merged in", function() {
                // The harness sets only enabled and store; the rest is backfilled.
                expect( settings.deviceVerification.enabled ).toBeFalse();
                expect( settings.deviceVerification.store ).toBe( "MockDeviceStore@cblogin" );
                expect( settings.deviceVerification.rememberDays ).toBe( 365 );
                expect( settings.deviceVerification.cookieName ).toBe( "cblogin_device" );
                expect( settings.deviceVerification.codeMinutes ).toBe( 10 );
                expect( settings.deviceVerification.maxCodesPerHour ).toBe( 5 );
                expect( settings.deviceVerification.emailSubject ).toBe( "Your sign-in code" );
                expect( settings.views.deviceChecksIndex ).toBe( "devicechecks/index" );
                expect( settings.views.emailDeviceCode ).toBe( "emails/deviceCode" );
            } );

            it( "ships the 3.0 theming defaults", function() {
                // styling.palette is new in 3.0; the host sets no styling, so it is backfilled.
                expect( settings.styling ).toHaveKey( "palette" );
                expect( settings.styling.palette ).toBe( "" );
                expect( settings.styling.theme ).toBe( "auto" );
                // themeProvider sits at the top level, beside rememberMeService.
                expect( settings ).toHaveKey( "themeProvider" );
                expect( settings.themeProvider ).toBe( "" );
            } );

        } );
    }
}
