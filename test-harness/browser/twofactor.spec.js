// The second login step in a real browser: a correct password leads to the code page,
// the page works with no JavaScript of its own, and the right code finishes the login.
//
// The harness wires MockTwoFactorProvider@cblogin. It enrolls only twofactor@domain.com,
// offers an authenticator method first and an emailed method second, and accepts "123456".
//
// These specs never submit a WRONG code on purpose. A wrong code is a real failed login
// attempt, it is committed to the harness database (no transaction here), and it would
// count against this machine's IP for 30 minutes and break the throttling specs in the
// TestBox suite. Wrong codes are covered there instead (TwoFactorTest.cfc).
import { test, expect } from "@playwright/test";

const USER = { username: "twofactor@domain.com", password: "twoFactorPassword" };
const VALID_CODE = "123456";

/**
 * Submits the 2FA user's correct password on the login page.
 *
 * @param {import("@playwright/test").Page} page The page under test.
 */
async function submitPassword( page ) {
	await page.goto( "/login/" );
	await page.locator( "#username" ).fill( USER.username );
	await page.locator( "#password" ).fill( USER.password );
	await page.locator( "#login-form button[type=submit]" ).click();
	await page.waitForURL( "**/login/two-factor/" );
}

test( "a correct password shows the code page and does not log the user in", async ( { page } ) => {
	await submitPassword( page );

	await expect( page.locator( '[data-testid="two-factor-form"]' ) ).toBeVisible();
	await expect( page.locator( '[data-testid="two-factor-prompt"]' ) ).toContainText( "authenticator" );

	// Still a guest: the login page shows the form, not the "You are Logged In" panel.
	await page.goto( "/login/" );
	await expect( page.locator( '[data-testid="login-form"]' ) ).toBeVisible();
	await expect( page.locator( '[data-testid="user-already"]' ) ).toHaveCount( 0 );
} );

test( "the code box is focused and set up for one-time codes", async ( { page } ) => {
	await submitPassword( page );

	const code = page.locator( "#twoFactorCode" );
	await expect( code ).toBeFocused();
	await expect( code ).toHaveAttribute( "autocomplete", "one-time-code" );
	await expect( code ).toHaveAttribute( "inputmode", "numeric" );
} );

test( "pressing Enter with the right code finishes the login", async ( { page } ) => {
	await submitPassword( page );

	// Enter must use the Verify button, not one of the "send" buttons in the same form.
	await page.locator( "#twoFactorCode" ).fill( VALID_CODE );
	await page.keyboard.press( "Enter" );

	await expect( page.locator( '[data-testid="user-already"]' ) ).toContainText( USER.username );

	// The code page is single use: going back to it finds nothing to verify.
	await page.goto( "/login/two-factor/" );
	await expect( page.locator( '[data-testid="two-factor-form"]' ) ).toHaveCount( 0 );
} );

test( "the user can switch to another method and back", async ( { page } ) => {
	await submitPassword( page );

	// The authenticator method is not delivered, so there is nothing to resend yet.
	await expect( page.locator( '[data-testid="two-factor-resend"]' ) ).toHaveCount( 0 );

	await page.locator( '[data-testid="two-factor-switch"]' ).click();
	await page.waitForURL( "**/login/two-factor/" );
	await expect( page.locator( '[data-testid="two-factor-prompt"]' ) ).toContainText( "emailed" );
	await expect( page.locator( '[data-testid="two-factor-resend"]' ) ).toBeVisible();

	await page.locator( '[data-testid="two-factor-switch"]' ).click();
	await page.waitForURL( "**/login/two-factor/" );
	await expect( page.locator( '[data-testid="two-factor-prompt"]' ) ).toContainText( "authenticator" );
} );

test( "the code page fits a phone screen without sideways scrolling", async ( { page } ) => {
	await page.setViewportSize( { width: 320, height: 640 } );
	await submitPassword( page );

	const overflow = await page.evaluate(
		() => document.documentElement.scrollWidth - document.documentElement.clientWidth
	);
	expect( overflow ).toBeLessThanOrEqual( 0 );
} );

test( "the code page has no pending login to show a visitor who skipped the password", async ( { page } ) => {
	await page.goto( "/login/two-factor/" );

	// Sent straight back to the login form.
	await expect( page.locator( '[data-testid="login-form"]' ) ).toBeVisible();
	await expect( page.locator( '[data-testid="two-factor-form"]' ) ).toHaveCount( 0 );
} );

// Required set-up at login: enrol@domain.com has no 2FA yet and must set it up before the
// login ends. The harness endpoint /main/browserEnrolUser (loopback only) resets the mock
// so the user starts without 2FA on every run; ?clear=1 puts the mock back afterwards.
// The proof step is an emailed code, which the mock accepts as "123456".
test.describe( "required two-factor set-up at login", () => {
	const ENROL_USER = { username: "enrol@domain.com", password: "enrolPassword" };

	test.beforeEach( async ( { request } ) => {
		await request.get( "/main/browserEnrolUser" );
	} );

	test.afterAll( async ( { request } ) => {
		await request.get( "/main/browserEnrolUser?clear=1" );
	} );

	/**
	 * Takes the must-enrol user through the password and the proof code to the set-up page.
	 *
	 * @param {import("@playwright/test").Page} page The page under test.
	 */
	async function reachSetUpPage( page ) {
		await page.goto( "/login/" );
		await page.locator( "#username" ).fill( ENROL_USER.username );
		await page.locator( "#password" ).fill( ENROL_USER.password );
		await page.locator( "#login-form button[type=submit]" ).click();
		await page.waitForURL( "**/login/two-factor/" );

		await expect( page.locator( '[data-testid="two-factor-prompt"]' ) ).toContainText( "Before you set up" );
		await page.locator( "#twoFactorCode" ).fill( VALID_CODE );
		await page.keyboard.press( "Enter" );

		await expect( page.locator( '[data-testid="enrol-page"]' ) ).toBeVisible();
		await expect( page.locator( '[data-testid="enrol-user"]' ) ).toHaveText( ENROL_USER.username );
	}

	test( "password, proof code, set-up page, Set up, Continue: the user is logged in", async ( { page } ) => {
		await reachSetUpPage( page );

		// Still a guest on the set-up page.
		const guest = await page.context().newPage();
		await guest.goto( "/login/" );
		await expect( guest.locator( '[data-testid="login-form"]' ) ).toBeVisible();
		await guest.close();

		await page.locator( '[data-testid="enrol-setup"]' ).click();
		await expect( page.locator( '[data-testid="enrol-done"]' ) ).toBeVisible();

		await page.locator( '[data-testid="enrol-continue"]' ).click();
		await expect( page.locator( '[data-testid="user-already"]' ) ).toContainText( ENROL_USER.username );
	} );

	test( "Cancel ends the pending login", async ( { page } ) => {
		await reachSetUpPage( page );

		await page.locator( '[data-testid="enrol-cancel"]' ).click();
		await expect( page.locator( '[data-testid="login-form"]' ) ).toBeVisible();

		// Nothing is left to set up or to finish.
		await page.goto( "/enrol/" );
		await expect( page.locator( '[data-testid="login-form"]' ) ).toBeVisible();
		await expect( page.locator( '[data-testid="enrol-page"]' ) ).toHaveCount( 0 );
	} );
} );

// The module's built-in set-up page (/login/two-factor/setup/). /main/browserEnrolUser?builtin=1
// switches the harness from its own page to the built-in one; ?clear=1 switches back.
// The mock offers an authenticator app first and accepts "123456" as the set-up code.
test.describe( "built-in two-factor set-up page", () => {
	const ENROL_USER = { username: "enrol@domain.com", password: "enrolPassword" };

	test.beforeEach( async ( { request } ) => {
		await request.get( "/main/browserEnrolUser?builtin=1" );
	} );

	test.afterAll( async ( { request } ) => {
		await request.get( "/main/browserEnrolUser?clear=1" );
	} );

	/**
	 * Takes the must-enrol user through the password and the proof code to the set-up page.
	 *
	 * @param {import("@playwright/test").Page} page The page under test.
	 */
	async function reachBuiltInPage( page ) {
		await page.goto( "/login/" );
		await page.locator( "#username" ).fill( ENROL_USER.username );
		await page.locator( "#password" ).fill( ENROL_USER.password );
		await page.locator( "#login-form button[type=submit]" ).click();
		await page.waitForURL( "**/login/two-factor/" );
		await page.locator( "#twoFactorCode" ).fill( VALID_CODE );
		await page.keyboard.press( "Enter" );
		await page.waitForURL( "**/login/two-factor/setup/" );
	}

	test( "pick, scan the QR code drawn in the page, confirm, save the recovery codes, continue: logged in", async ( { page } ) => {
		await reachBuiltInPage( page );

		await expect( page.locator( '[data-testid="setup-page"]' ) ).toHaveAttribute( "data-setup-screen", "pick" );
		await expect( page.locator( '[data-testid="setup-expiry"]' ) ).toContainText( "expires" );
		await page.locator( '[data-testid="setup-pick"]' ).click();

		// The QR code is an SVG drawn by the module's own script; the key sits under it.
		await expect( page.locator( '[data-testid="setup-qr"] svg path' ) ).toHaveCount( 1 );
		await expect( page.locator( '[data-testid="setup-secret"]' ) ).toHaveText( "JBSWY3DPEHPK3PXP" );

		// A wrong code keeps the same QR code.
		const qr = await page.locator( '[data-testid="setup-qr"]' ).getAttribute( "data-login-qr" );
		await page.locator( "#setupCode" ).fill( "000000" );
		await page.keyboard.press( "Enter" );
		await expect( page.locator( ".login-messages" ) ).toContainText( "did not match" );
		await expect( page.locator( '[data-testid="setup-qr"]' ) ).toHaveAttribute( "data-login-qr", qr );

		await page.locator( "#setupCode" ).fill( VALID_CODE );
		await page.keyboard.press( "Enter" );

		await expect( page.locator( '[data-testid="setup-recovery-codes"] li' ) ).toHaveCount( 4 );
		await expect( page.locator( '[data-testid="setup-download"]' ) ).toBeVisible();

		// Continue needs the "I have saved these codes" box.
		await page.locator( '[data-testid="setup-continue"]' ).click();
		await expect( page.locator( '[data-testid="setup-recovery-codes"]' ) ).toBeVisible();

		await page.locator( '[data-testid="setup-saved"]' ).check();
		await page.locator( '[data-testid="setup-continue"]' ).click();
		await expect( page.locator( '[data-testid="user-already"]' ) ).toContainText( ENROL_USER.username );
	} );

	test( "Use a different account ends the pending login", async ( { page } ) => {
		await reachBuiltInPage( page );

		await page.locator( '[data-testid="setup-logout"]' ).click();
		await expect( page.locator( '[data-testid="login-form"]' ) ).toBeVisible();

		await page.goto( "/login/two-factor/setup/" );
		await expect( page.locator( '[data-testid="login-form"]' ) ).toBeVisible();
		await expect( page.locator( '[data-testid="setup-page"]' ) ).toHaveCount( 0 );
	} );
} );
