// Device verification in a real browser: a correct password from a browser the user has not
// used before leads to the device code page, the emailed code finishes the sign-in, and the
// next sign-in from the same browser needs no code. The last part proves the browser keeps the
// Secure known-device cookie on http://localhost.
//
// The harness endpoint /main/browserDeviceCheck (loopback only) switches the feature on with
// an empty in-memory store and a mailer that keeps every email instead of sending it;
// ?code=1 reads the newest code and ?clear=1 switches everything back.
//
// Like twofactor.spec.js, these specs never submit a WRONG code: it would be committed as a
// failed attempt against this machine's IP. Wrong codes are covered in DeviceChecksTest.cfc.
import { test, expect } from "@playwright/test";

const USER = { username: "user@domain.com", password: "userPassword" };

/**
 * Submits the user's correct password on the login page.
 *
 * @param {import("@playwright/test").Page} page The page under test.
 */
async function submitPassword( page ) {
	await page.goto( "/login/" );
	await page.locator( "#username" ).fill( USER.username );
	await page.locator( "#password" ).fill( USER.password );
	await page.locator( "#login-form button[type=submit]" ).click();
}

/**
 * Reads the newest emailed code from the harness.
 *
 * @param {import("@playwright/test").APIRequestContext} request The request fixture.
 * @returns {Promise<string>} The 6-digit code.
 */
async function lastCode( request ) {
	const response = await request.get( "/main/browserDeviceCheck?code=1" );
	const body = await response.json();
	return body.code;
}

test.describe( "device verification", () => {

	test.beforeEach( async ( { request } ) => {
		await request.get( "/main/browserDeviceCheck" );
	} );

	test.afterAll( async ( { request } ) => {
		await request.get( "/main/browserDeviceCheck?clear=1" );
	} );

	test( "a new browser is asked for the emailed code, and is remembered after it", async ( { page, request } ) => {
		await submitPassword( page );
		await page.waitForURL( "**/login/device/" );

		await expect( page.locator( '[data-testid="device-check-prompt"]' ) ).toContainText( "new device" );
		const code = page.locator( "#deviceCode" );
		await expect( code ).toBeFocused();
		await expect( code ).toHaveAttribute( "autocomplete", "one-time-code" );

		// Enter must use the Verify button, not "Send a new code" in the same form.
		await code.fill( await lastCode( request ) );
		await page.keyboard.press( "Enter" );
		await expect( page.locator( '[data-testid="user-already"]' ) ).toContainText( USER.username );

		// Sign out, then in again: the browser is known now, so no code.
		await page.locator( '[data-testid="already-logout"] button[type=submit]' ).click();
		await expect( page.locator( '[data-testid="login-form"]' ) ).toBeVisible();
		await submitPassword( page );
		await expect( page.locator( '[data-testid="user-already"]' ) ).toContainText( USER.username );
	} );

	test( "the code page fits a phone screen without sideways scrolling", async ( { page } ) => {
		await page.setViewportSize( { width: 320, height: 640 } );
		await submitPassword( page );
		await page.waitForURL( "**/login/device/" );

		const overflow = await page.evaluate( () => document.documentElement.scrollWidth > window.innerWidth );
		expect( overflow ).toBe( false );
	} );

} );
