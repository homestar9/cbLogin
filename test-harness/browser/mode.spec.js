// Colour mode on the default `auto` theme: the boot script follows the OS setting
// before the first paint, and keeps following it live without a reload.
import { test, expect } from "@playwright/test";

/**
 * Reads the card's computed background colour.
 *
 * @param {import("@playwright/test").Page} page The page under test.
 * @returns {Promise<string>} The background colour.
 */
function cardBackground( page ) {
	return page.evaluate( () => getComputedStyle( document.querySelector( ".login-shell__card" ) ).backgroundColor );
}

test( "auto mode follows the OS, live", async ( { page } ) => {
	await page.emulateMedia( { colorScheme: "dark" } );
	await page.goto( "/login/" );
	const html = page.locator( "html" );

	await expect( html ).toHaveAttribute( "data-theme", "dark" );
	const dark = await cardBackground( page );

	await page.emulateMedia( { colorScheme: "light" } );
	await expect( html ).toHaveAttribute( "data-theme", "light" );
	const light = await cardBackground( page );

	expect( light ).not.toBe( dark );

	await page.emulateMedia( { colorScheme: "dark" } );
	await expect( html ).toHaveAttribute( "data-theme", "dark" );
} );
