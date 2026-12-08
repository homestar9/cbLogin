// The login page under a strict `default-src 'self'` policy, which the module promises
// to support (AGENTS.md "Response security headers"). The harness sends no policy, so
// the test adds one to the page response.
import { test, expect } from "@playwright/test";

test( "works under default-src 'self'", async ( { page } ) => {
	const violations = [];
	page.on( "console", ( message ) => {
		if ( /Content Security Policy|Refused to/i.test( message.text() ) ) {
			violations.push( message.text() );
		}
	} );

	await page.route( /\/login\/(\?.*)?$/, async ( route ) => {
		const response = await route.fetch();
		await route.fulfill( {
			response,
			headers: { ...response.headers(), "content-security-policy": "default-src 'self'" }
		} );
	} );

	// The server prints data-theme="light" for auto, so landing on dark proves the
	// boot script ran.
	await page.emulateMedia( { colorScheme: "dark" } );
	await page.goto( "/login/" );
	await expect( page.locator( "html" ) ).toHaveAttribute( "data-theme", "dark" );

	// The kit stylesheet applied: the card has a painted background.
	const background = await page.evaluate(
		() => getComputedStyle( document.querySelector( ".login-shell__card" ) ).backgroundColor
	);
	expect( background ).not.toBe( "rgba(0, 0, 0, 0)" );

	// The module scripts ran: the reset link swaps panels instead of navigating.
	await page.getByTestId( "login-recover" ).click();
	await expect( page.locator( "#login-reset-panel" ) ).toBeVisible();

	expect( violations ).toEqual( [] );
} );
