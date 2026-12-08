// The password update page's strength meter and "Match" hint. The page only renders
// for a valid reset key, so the harness primes one (test-harness/handlers/Main.cfc
// browserResetKey, loopback only) and clears it afterwards.
import { test, expect } from "@playwright/test";

let reset;

test.beforeAll( async ( { request } ) => {
	reset = await ( await request.get( "/main/browserResetKey" ) ).json();
} );

test.afterAll( async ( { request } ) => {
	await request.get( "/main/browserResetKey?clear=1" );
} );

test( "the strength meter and the match hint follow what is typed", async ( { page } ) => {
	const query = new URLSearchParams( { emailAddress: reset.emailAddress, key: reset.key } );
	await page.goto( "/login/update/?" + query );

	const progress = page.locator( "#password-strength-progress" );
	const track = progress.locator( '[role="progressbar"]' );
	const fill = progress.locator( ".login-progress__fill" );

	await expect( track ).toHaveAttribute( "aria-valuetext", "No password yet" );

	// zxcvbn scores "abc" 0, which the meter shows as a quarter, "Weak", danger tone.
	await page.locator( "#newPassword" ).pressSequentially( "abc" );
	await expect( track ).toHaveAttribute( "aria-valuetext", "Weak" );
	await expect( track ).toHaveAttribute( "aria-valuenow", "25" );
	await expect( progress ).toHaveClass( /login-progress--danger/ );
	expect( await fill.evaluate( ( el ) => el.style.width ) ).toBe( "25%" );

	await page.locator( "#newPassword" ).fill( "" );
	await page.locator( "#newPassword" ).pressSequentially( "correct horse battery staple 9!" );
	await expect( track ).toHaveAttribute( "aria-valuetext", "Excellent" );
	await expect( progress ).toHaveClass( /login-progress--success/ );
	await expect( progress ).not.toHaveClass( /login-progress--danger/ );

	// The fill really spans the track, so the kit's CSS for it survived the purge. The
	// kit animates the width, so poll until the transition settles.
	await expect.poll( () => page.evaluate( () => {
		const box = ( selector ) => document.querySelector( selector ).getBoundingClientRect().width;
		return Math.round(
			box( '#password-strength-progress [role="progressbar"]' ) -
			box( "#password-strength-progress .login-progress__fill" )
		);
	} ) ).toBe( 0 );

	const hint = page.locator( "#password-confirm-message" );
	await page.locator( "#newPasswordConfirm" ).pressSequentially( "correct horse" );
	await expect( hint ).toHaveText( "" );
	await page.locator( "#newPasswordConfirm" ).pressSequentially( " battery staple 9!" );
	await expect( hint ).toHaveText( "Match" );
} );
