// The passkey block on the login page. It starts hidden in the HTML and the script
// reveals it only where WebAuthn exists, so a visitor without JavaScript never sees a
// dead button. Edge has WebAuthn, so here it must appear.
import { test, expect } from "@playwright/test";

test( "shows the passkey button where the browser supports passkeys", async ( { page } ) => {
	await page.goto( "/login/" );

	await expect( page.getByTestId( "login-passkey-button" ) ).toBeVisible();
	await expect( page.locator( "#username" ) ).toHaveAttribute( "autocomplete", /\bwebauthn$/ );
} );

test( "keeps the passkey button hidden without WebAuthn", async ( { page } ) => {
	await page.addInitScript( () => {
		delete window.PublicKeyCredential;
	} );
	await page.goto( "/login/" );

	await expect( page.getByTestId( "login-passkey" ) ).toBeHidden();
	await expect( page.getByTestId( "login-form" ) ).toBeVisible();
} );

// The whole round trip with real WebAuthn: a virtual authenticator (Chromium's
// DevTools WebAuthn domain) stands in for the device. The user signs in with a
// password, adds a passkey on the harness enrolment page (handlers/Account.cfc) and
// signs out. Only correct credentials are used, so nothing counts against the IP.
//
// The virtual authenticator's automaticPresenceSimulation answers a conditional
// (autofill) request with no user action, which no real browser does. The login page
// starts one on load (components/passkey.js), so a spec that clicks the button must
// switch autofill off first, or autofill signs in under the click (LOGIN-8).

/**
 * Adds a virtual authenticator, signs in with a password, adds a passkey on the
 * enrolment page, then signs out by dropping the session. The authenticator keeps
 * the passkey.
 *
 * @param {import("@playwright/test").Page} page The page.
 * @param {import("@playwright/test").BrowserContext} context Its browser context.
 */
async function enrolPasskeyThenSignOut( page, context ) {
	const cdp = await context.newCDPSession( page );
	await cdp.send( "WebAuthn.enable" );
	await cdp.send( "WebAuthn.addVirtualAuthenticator", {
		options: {
			protocol: "ctap2",
			transport: "internal",
			hasResidentKey: true,
			hasUserVerification: true,
			isUserVerified: true,
			automaticPresenceSimulation: true
		}
	} );

	await page.goto( "/login/?target=/account/passkeys" );
	await page.locator( "#username" ).fill( "admin@domain.com" );
	await page.locator( "#password" ).fill( "adminPassword" );
	await page.locator( "#login-form button[type=submit]" ).click();
	await page.waitForURL( "**/account/passkeys" );

	await page.getByTestId( "add-passkey" ).click();
	await expect( page.getByTestId( "passkey-status" ) ).toContainText( "Passkey added" );

	await context.clearCookies();
}

test( "adds a passkey, then signs in with the button", async ( { page, context } ) => {
	await enrolPasskeyThenSignOut( page, context );

	// No autofill: passkey.js starts it only when conditional mediation is available.
	await page.addInitScript( () => {
		window.PublicKeyCredential.isConditionalMediationAvailable = () => Promise.resolve( false );
	} );
	await page.goto( "/login/?target=/account/passkeys" );
	await page.getByTestId( "login-passkey-button" ).click();
	await page.waitForURL( "**/account/passkeys" );

	await expect( page.getByTestId( "add-passkey" ) ).toBeVisible();
} );

test( "adds a passkey, then signs in through autofill", async ( { page, context } ) => {
	await enrolPasskeyThenSignOut( page, context );

	// No click: the autofill request the page starts on load signs in by itself here,
	// because the virtual authenticator picks the passkey without asking.
	await page.goto( "/login/?target=/account/passkeys" );
	await page.waitForURL( "**/account/passkeys" );

	await expect( page.getByTestId( "add-passkey" ) ).toBeVisible();
} );
