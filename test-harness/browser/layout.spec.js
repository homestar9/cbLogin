// Phone-width layout: the card fits, nothing scrolls sideways, the card title is
// centred, and a reCAPTCHA-sized widget is scaled down to fit a 320px phone.
//
// Headless screenshots cannot show this below about 500px, so it is measured here.
import { test, expect } from "@playwright/test";

const WIDTHS = [ 320, 375, 414 ];
const PAGES = [ "/login/", "/login/reset/" ];

for ( const width of WIDTHS ) {
	for ( const path of PAGES ) {
		test( `${ path } fits a ${ width }px phone`, async ( { page } ) => {
			await page.setViewportSize( { width, height: 800 } );
			await page.goto( path );

			const metrics = await page.evaluate( () => {
				const card = document.querySelector( ".login-shell__card" ).getBoundingClientRect();
				const title = [ ...document.querySelectorAll( ".login-shell__card h1" ) ]
					.find( ( h1 ) => h1.offsetParent !== null )
					.getBoundingClientRect();
				return {
					scrollWidth: document.documentElement.scrollWidth,
					viewport: window.innerWidth,
					card: { left: card.left, right: card.right, centre: card.left + card.width / 2 },
					titleCentre: title.left + title.width / 2
				};
			} );

			expect( metrics.scrollWidth, "no horizontal scroll" ).toBeLessThanOrEqual( metrics.viewport );
			expect( metrics.card.left ).toBeGreaterThanOrEqual( 0 );
			expect( metrics.card.right ).toBeLessThanOrEqual( metrics.viewport );
			expect( Math.abs( metrics.titleCentre - metrics.card.centre ), "title is centred" ).toBeLessThan( 1.5 );
		} );
	}
}

// The harness verifier is a mock that draws nothing, so build reCAPTCHA v2's shape (an
// outer div around a fixed 304 x 78 box) in a captcha wrapper and measure it. The
// fixed inner box matters: it gives the outer div a 304px minimum, as the real iframe
// does, so flexbox cannot simply shrink it.
for ( const { width, scaled } of [ { width: 320, scaled: true }, { width: 414, scaled: false } ] ) {
	test( `a 304px verifier widget ${ scaled ? "is scaled to fit" : "keeps its size" } at ${ width }px`, async ( { page } ) => {
		await page.setViewportSize( { width, height: 800 } );
		await page.goto( "/login/" );

		const result = await page.evaluate( () => {
			const form = document.querySelector( "#login-form" );
			const wrapper = document.createElement( "div" );
			wrapper.className = "login-captcha-wrapper";
			const widget = document.createElement( "div" );
			const frame = document.createElement( "div" );
			frame.style.width = "304px";
			frame.style.height = "78px";
			widget.appendChild( frame );
			wrapper.appendChild( widget );
			form.querySelector( ".login-buttons" ).before( wrapper );

			const card = document.querySelector( ".login-shell__card" ).getBoundingClientRect();
			const box = widget.getBoundingClientRect();
			return { cardLeft: card.left, cardRight: card.right, left: box.left, right: box.right, width: box.width };
		} );

		expect( result.left ).toBeGreaterThanOrEqual( result.cardLeft );
		expect( result.right ).toBeLessThanOrEqual( result.cardRight );
		if ( scaled ) {
			expect( result.width ).toBeCloseTo( 304 * 0.8, 0 );
		} else {
			expect( result.width ).toBeCloseTo( 304, 0 );
		}
	} );
}
