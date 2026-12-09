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
// password, adds a passkey on the harness enrolment page (handlers/Account.cfc),
// signs out, then signs in with the passkey button and lands on the target.
// Only correct credentials are used, so nothing counts against the IP.
test( "adds a passkey, then signs in with it", async ( { page, context } ) => {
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

	// Sign out by dropping the session; the virtual authenticator keeps the passkey.
	await context.clearCookies();
	await page.goto( "/login/?target=/account/passkeys" );
	await page.getByTestId( "login-passkey-button" ).click();
	await page.waitForURL( "**/account/passkeys" );

	await expect( page.getByTestId( "add-passkey" ) ).toBeVisible();
} );
