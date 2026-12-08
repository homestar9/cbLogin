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
