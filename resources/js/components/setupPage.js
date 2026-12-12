'use strict'

import qrcode from 'qrcode-generator';

/**
 * The built-in two-factor set-up page (views/twofactorsetup/index.cfm).
 *
 * - The QR code: the server prints the provider's `otpauth://` URI on
 *   `[data-login-qr]`, and this draws it as an SVG with a bundled library
 *   (qrcode-generator, MIT). Nothing leaves the page: no outside QR service ever
 *   sees the secret. The manual key under it works without JavaScript.
 * - The recovery codes: reveals the Copy and Download buttons, which need
 *   JavaScript. The codes themselves are plain text in the page.
 *
 * Only DOM APIs build the SVG (no innerHTML, no style attribute), so a strict
 * Content-Security-Policy keeps working.
 */

const SVG_NS = 'http://www.w3.org/2000/svg';

/**
 * Builds the SVG for a QR code: one path of dark modules on a quiet zone.
 *
 * @param {string} text The text to encode, here an otpauth:// URI.
 * @returns {SVGSVGElement} The QR code, sized by CSS.
 */
export function buildQrSvg( text ) {
	// Type 0 picks the smallest size that fits; "M" corrects about 15% damage.
	const qr = qrcode( 0, 'M' );
	qr.addData( text );
	qr.make();

	const count = qr.getModuleCount();
	const quiet = 4;
	const size = count + quiet * 2;

	let d = '';
	for ( let row = 0; row < count; row++ ) {
		for ( let col = 0; col < count; col++ ) {
			if ( qr.isDark( row, col ) ) {
				d += 'M' + ( col + quiet ) + ' ' + ( row + quiet ) + 'h1v1h-1z';
			}
		}
	}

	const svg = document.createElementNS( SVG_NS, 'svg' );
	svg.setAttribute( 'viewBox', '0 0 ' + size + ' ' + size );
	svg.setAttribute( 'shape-rendering', 'crispEdges' );
	svg.setAttribute( 'aria-hidden', 'true' );
	svg.setAttribute( 'focusable', 'false' );

	const background = document.createElementNS( SVG_NS, 'rect' );
	background.setAttribute( 'width', String( size ) );
	background.setAttribute( 'height', String( size ) );
	background.setAttribute( 'fill', '#ffffff' );

	const modules = document.createElementNS( SVG_NS, 'path' );
	modules.setAttribute( 'd', d );
	modules.setAttribute( 'fill', '#000000' );

	svg.appendChild( background );
	svg.appendChild( modules );
	return svg;
}

/**
 * Draws every `[data-login-qr]` on the page.
 *
 * @param {ParentNode} root Where to look.
 */
function drawQrCodes( root ) {
	root.querySelectorAll( '[data-login-qr]' ).forEach( ( holder ) => {
		const text = holder.getAttribute( 'data-login-qr' );
		if ( !text ) {
			return;
		}
		try {
			holder.replaceChildren( buildQrSvg( text ) );
		} catch ( error ) {
			// Too long to encode: the manual key below still works.
			holder.hidden = true;
		}
	} );
}

/**
 * The recovery codes as plain text, one per line.
 *
 * @param {Element} list The `[data-login-recovery-codes]` list.
 * @returns {string} The codes.
 */
export function recoveryCodesText( list ) {
	return Array.from( list.querySelectorAll( 'li' ) )
		.map( ( item ) => item.textContent.trim() )
		.filter( ( code ) => code.length )
		.join( '\n' ) + '\n';
}

/**
 * Wires Copy and Download for the recovery codes, and reveals them.
 *
 * @param {ParentNode} root Where to look.
 */
function wireRecoveryCodes( root ) {
	const block = root.querySelector( '[data-login-recovery]' );
	if ( !block ) {
		return;
	}
	const list = block.querySelector( '[data-login-recovery-codes]' );
	const actions = block.querySelector( '[data-login-recovery-actions]' );
	const copy = block.querySelector( '[data-login-recovery-copy]' );
	const download = block.querySelector( '[data-login-recovery-download]' );
	if ( !list || !actions ) {
		return;
	}

	if ( copy ) {
		if ( navigator.clipboard && typeof navigator.clipboard.writeText === 'function' ) {
			copy.addEventListener( 'click', () => {
				navigator.clipboard.writeText( recoveryCodesText( list ) ).then(
					() => { copy.textContent = 'Copied'; },
					() => { copy.textContent = 'Copy failed: select the codes instead'; }
				);
			} );
		} else {
			// No clipboard (an http page other than localhost): leave the codes to select by hand.
			copy.remove();
		}
	}

	if ( download ) {
		download.addEventListener( 'click', () => {
			const blob = new Blob( [ recoveryCodesText( list ) ], { type: 'text/plain' } );
			const url = URL.createObjectURL( blob );
			const link = document.createElement( 'a' );
			link.href = url;
			link.download = 'recovery-codes.txt';
			document.body.appendChild( link );
			link.click();
			link.remove();
			setTimeout( () => URL.revokeObjectURL( url ), 0 );
		} );
	}

	actions.hidden = false;
}

/**
 * Runs everything the set-up page needs.
 *
 * @param {ParentNode} [root] Where to look (the document by default).
 */
export default function setupPage( root = document ) {
	drawQrCodes( root );
	wireRecoveryCodes( root );
}
