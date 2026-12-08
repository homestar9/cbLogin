// Keyboard use of the login page: the tab order, a visible focus indicator at every
// stop, the password toggle, and the swap to the reset panel and back.
import { test, expect } from "@playwright/test";

/**
 * Names the focused element by id, data-testid or name.
 *
 * @param {import("@playwright/test").Page} page The page under test.
 * @returns {Promise<string>} The focused element's name, or "" for none.
 */
function focusedName( page ) {
	return page.evaluate( () => {
		const el = document.activeElement;
		if ( !el || el === document.body ) {
			return "";
		}
		return el.id || el.getAttribute( "data-testid" ) || el.getAttribute( "name" ) || el.tagName;
	} );
}

/**
 * Reports what makes focus visible on the focused element: its own outline, or the ring
 * the kit draws on the field control around it (`__control:focus-within`). The kit turns
 * the outline off for anything inside a field control and rings the whole control
 * instead.
 *
 * @param {import("@playwright/test").Page} page The page under test.
 * @returns {Promise<{ outline: boolean, controlRing: string }>} The focus indicators.
 */
function focusIndicator( page ) {
	return page.evaluate( () => {
		const el = document.activeElement;
		const own = getComputedStyle( el );
		const control = el.closest( ".login-field__control" );
		return {
			outline: own.outlineStyle !== "none" && parseFloat( own.outlineWidth ) > 0,
			controlRing: control ? getComputedStyle( control ).boxShadow : ""
		};
	} );
}

test.beforeEach( async ( { page } ) => {
	await page.goto( "/login/" );
} );

test( "tabs through the form in order with a visible focus indicator at every stop", async ( { page } ) => {
	const restingRing = await page.evaluate(
		() => getComputedStyle( document.querySelector( ".login-field__control" ) ).boxShadow
	);
	const expected = [ "username", "password", "togglePassword", "rememberMe", "submit2", "login-recover" ];

	const seen = [];
	for ( let i = 0; i < 12 && seen.length < expected.length; i++ ) {
		await page.keyboard.press( "Tab" );
		const name = await focusedName( page );
		if ( !expected.includes( name ) ) {
			continue;
		}
		seen.push( name );

		const indicator = await focusIndicator( page );
		const ringed = indicator.controlRing !== "" && indicator.controlRing !== restingRing;
		expect( indicator.outline || ringed, `${ name } shows focus` ).toBe( true );
	}

	expect( seen ).toEqual( expected );
} );

test( "the eye toggle shows and hides the password from the keyboard", async ( { page } ) => {
	await page.locator( "#togglePassword" ).focus();

	await page.keyboard.press( "Space" );
	await expect( page.locator( "#password" ) ).toHaveAttribute( "type", "text" );
	await expect( page.locator( "#togglePassword" ) ).toHaveAttribute( "aria-pressed", "true" );

	await page.keyboard.press( "Space" );
	await expect( page.locator( "#password" ) ).toHaveAttribute( "type", "password" );
	await expect( page.locator( "#togglePassword" ) ).toHaveAttribute( "aria-pressed", "false" );
} );

test( "Enter on the reset link swaps panels and moves focus, and Cancel swaps back", async ( { page } ) => {
	const recover = page.getByTestId( "login-recover" );
	await recover.focus();
	await page.keyboard.press( "Enter" );

	await expect( page.locator( "#login-reset-panel" ) ).toBeVisible();
	await expect( page.locator( "#login-login-panel" ) ).toBeHidden();
	await expect( recover ).toHaveAttribute( "aria-expanded", "true" );
	expect( await focusedName( page ) ).toBe( "resetEmailAddress" );
	expect( page.url(), "the swap does not navigate" ).toMatch( /\/login\/$/ );

	await page.locator( '#login-reset-panel [data-login-swap="login-login-panel"]' ).focus();
	await page.keyboard.press( "Enter" );

	await expect( page.locator( "#login-login-panel" ) ).toBeVisible();
	await expect( page.locator( "#login-reset-panel" ) ).toBeHidden();
	expect( await focusedName( page ) ).toBe( "username" );
} );
