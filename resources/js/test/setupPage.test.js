// Behaviour tests for the built-in two-factor set-up page (components/setupPage.js):
// the QR code is drawn locally as an SVG built from DOM nodes, and the recovery codes'
// Copy and Download buttons appear only once wired.

import { describe, it, expect, beforeEach, vi } from "vitest";

import setupPage, { buildQrSvg, recoveryCodesText } from "../components/setupPage.js";

const URI = "otpauth://totp/cbLogin%20harness:enrol%40domain.com?secret=JBSWY3DPEHPK3PXP&issuer=cbLogin%20harness";

describe( "buildQrSvg()", () => {
	it( "draws dark modules on a white quiet zone, with no style attribute", () => {
		const svg = buildQrSvg( URI );

		expect( svg.tagName.toLowerCase() ).toBe( "svg" );
		expect( svg.getAttribute( "viewBox" ) ).toMatch( /^0 0 \d+ \d+$/ );
		expect( svg.querySelector( "rect" ).getAttribute( "fill" ) ).toBe( "#ffffff" );
		expect( svg.querySelector( "path" ).getAttribute( "d" ) ).toMatch( /^M\d+ \d+h1v1h-1z/ );
		expect( svg.outerHTML ).not.toContain( "style=" );
	} );

	it( "draws the same code for the same text", () => {
		expect( buildQrSvg( URI ).outerHTML ).toBe( buildQrSvg( URI ).outerHTML );
	} );
} );

describe( "setupPage()", () => {
	beforeEach( () => {
		document.body.innerHTML = "";
	} );

	it( "replaces the QR placeholder with the drawn code", () => {
		document.body.innerHTML = `<div data-login-qr="${ URI }"></div>`;

		setupPage();

		expect( document.querySelector( "[data-login-qr] svg" ) ).not.toBeNull();
	} );

	it( "does nothing on a screen without a QR code or recovery codes", () => {
		document.body.innerHTML = "<form></form>";

		expect( () => setupPage() ).not.toThrow();
	} );

	describe( "recovery codes", () => {
		beforeEach( () => {
			document.body.innerHTML = `
				<div data-login-recovery>
					<ol data-login-recovery-codes><li> ABCD-EFGH </li><li>IJKL-MNOP</li></ol>
					<div data-login-recovery-actions hidden>
						<button type="button" data-login-recovery-copy>Copy</button>
						<button type="button" data-login-recovery-download>Download</button>
					</div>
				</div>`;
		} );

		it( "reads the codes as one per line", () => {
			expect( recoveryCodesText( document.querySelector( "[data-login-recovery-codes]" ) ) ).toBe( "ABCD-EFGH\nIJKL-MNOP\n" );
		} );

		it( "reveals Copy and Download, and Copy writes the codes to the clipboard", async () => {
			const writeText = vi.fn().mockResolvedValue( undefined );
			Object.defineProperty( navigator, "clipboard", { value: { writeText }, configurable: true } );

			setupPage();

			expect( document.querySelector( "[data-login-recovery-actions]" ).hidden ).toBe( false );

			document.querySelector( "[data-login-recovery-copy]" ).click();
			await Promise.resolve();

			expect( writeText ).toHaveBeenCalledWith( "ABCD-EFGH\nIJKL-MNOP\n" );
		} );

		it( "drops Copy when the browser has no clipboard, and keeps Download", () => {
			Object.defineProperty( navigator, "clipboard", { value: undefined, configurable: true } );

			setupPage();

			expect( document.querySelector( "[data-login-recovery-copy]" ) ).toBeNull();
			expect( document.querySelector( "[data-login-recovery-download]" ) ).not.toBeNull();
		} );
	} );
} );
