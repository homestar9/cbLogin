// Behaviour tests for passkey sign-in (components/passkey.js). WebAuthn itself is
// faked: these check the encoding, the flow and the abort rules around it.

import { describe, it, expect, beforeEach, vi } from "vitest";

import passkey, { toBase64Url, fromBase64Url, parseRequestOptions, credentialToJSON } from "../components/passkey.js";

const bytes = ( ...values ) => new Uint8Array( values ).buffer;
const settle = () => new Promise( ( resolve ) => setTimeout( resolve, 0 ) );

describe( "base64url", () => {
	it( "round-trips bytes, including the characters that differ from base64", () => {
		const data = bytes( 0xfb, 0xff, 0xfe, 0x00, 0x3e );
		const text = toBase64Url( data );

		expect( text ).toBe( "-__-AD4" );
		expect( new Uint8Array( fromBase64Url( text ) ) ).toEqual( new Uint8Array( data ) );
	} );
} );

describe( "parseRequestOptions()", () => {
	it( "decodes the challenge and allowCredentials ids when the browser has no parser", () => {
		const options = parseRequestOptions(
			{ challenge: "AQID", allowCredentials: [ { id: "BAU", type: "public-key" } ], userVerification: "required" },
			{}
		);

		expect( new Uint8Array( options.challenge ) ).toEqual( new Uint8Array( [ 1, 2, 3 ] ) );
		expect( new Uint8Array( options.allowCredentials[ 0 ].id ) ).toEqual( new Uint8Array( [ 4, 5 ] ) );
		expect( options.userVerification ).toBe( "required" );
	} );

	it( "uses the browser's parser when it has one", () => {
		const PKC = { parseRequestOptionsFromJSON: vi.fn( () => "parsed" ) };
		expect( parseRequestOptions( { challenge: "AQID" }, PKC ) ).toBe( "parsed" );
	} );
} );

describe( "credentialToJSON()", () => {
	it( "encodes every binary field as base64url", () => {
		const json = credentialToJSON( {
			id: "AQ",
			rawId: bytes( 1 ),
			type: "public-key",
			response: {
				clientDataJSON: bytes( 2 ),
				authenticatorData: bytes( 3 ),
				signature: bytes( 4 ),
				userHandle: bytes( 5 )
			},
			getClientExtensionResults: () => ( {} )
		} );

		expect( json ).toMatchObject( {
			id: "AQ",
			rawId: "AQ",
			type: "public-key",
			response: { clientDataJSON: "Ag", authenticatorData: "Aw", signature: "BA", userHandle: "BQ" }
		} );
	} );

	it( "prefers the browser's own toJSON()", () => {
		expect( credentialToJSON( { toJSON: () => ( { id: "x" } ) } ) ).toEqual( { id: "x" } );
	} );
} );

describe( "passkey()", () => {

	let submitted;

	beforeEach( () => {
		document.body.innerHTML = `
			<input type="checkbox" id="rememberMe" checked>
			<a href="#reset" id="to-reset" data-login-swap="login-reset-panel">Reset</a>
			<div data-login-passkey data-login-passkey-options-url="/login/passkey/options/" hidden>
				<button type="button" data-login-passkey-button>Sign in with a passkey</button>
				<form method="post" action="/login/passkey/" data-login-passkey-form>
					<input type="hidden" name="credential">
					<input type="hidden" name="challenge">
					<input type="hidden" name="rememberMe">
				</form>
			</div>`;
		submitted = false;
		document.querySelector( "[data-login-passkey-form]" ).submit = () => { submitted = true; };
	} );

	const credential = { toJSON: () => ( { id: "AQ", rawId: "AQ", type: "public-key", response: {} } ) };
	const okFetch = () => vi.fn( async () => ( { ok: true, json: async () => ( { challenge: "Y2hhbGxlbmdlLTAxMjM0NTY3" } ) } ) );

	it( "does nothing without WebAuthn, and the block stays hidden", () => {
		expect( passkey( { PublicKeyCredential: undefined, credentials: undefined } ) ).toBeNull();
		expect( document.querySelector( "[data-login-passkey]" ).hidden ).toBe( true );
	} );

	it( "reveals the block, and the button signs in through the hidden form", async () => {
		const get = vi.fn( async () => credential );
		const fetch = okFetch();
		const ctl = passkey( { PublicKeyCredential: {}, credentials: { get }, fetch } );
		await ctl.ready;

		expect( document.querySelector( "[data-login-passkey]" ).hidden ).toBe( false );

		document.querySelector( "[data-login-passkey-button]" ).click();
		await settle(); await settle();

		expect( fetch ).toHaveBeenCalledWith( "/login/passkey/options/", expect.objectContaining( { method: "POST" } ) );
		expect( get.mock.calls[ 0 ][ 0 ].mediation ).toBeUndefined();
		const form = document.querySelector( "[data-login-passkey-form]" );
		expect( submitted ).toBe( true );
		expect( form.elements.challenge.value ).toBe( "Y2hhbGxlbmdlLTAxMjM0NTY3" );
		expect( JSON.parse( form.elements.credential.value ).id ).toBe( "AQ" );
		expect( form.elements.rememberMe.value ).toBe( "1" );
	} );

	it( "posts nothing when the user cancels", async () => {
		const get = vi.fn( async () => { throw Object.assign( new Error( "cancel" ), { name: "NotAllowedError" } ); } );
		passkey( { PublicKeyCredential: {}, credentials: { get }, fetch: okFetch() } );

		document.querySelector( "[data-login-passkey-button]" ).click();
		await settle(); await settle();

		expect( submitted ).toBe( false );
	} );

	it( "hides the block when the server offers no passkeys", async () => {
		const fetch = vi.fn( async () => ( { ok: true, json: async () => ( {} ) } ) );
		passkey( { PublicKeyCredential: {}, credentials: { get: vi.fn() }, fetch } );

		document.querySelector( "[data-login-passkey-button]" ).click();
		await settle(); await settle();

		expect( document.querySelector( "[data-login-passkey]" ).hidden ).toBe( true );
	} );

	it( "starts autofill, then aborts it when the button starts a modal request", async () => {
		const signals = [];
		const get = vi.fn( ( options ) => {
			signals.push( options.signal );
			return options.mediation === "conditional" ? new Promise( () => {} ) : Promise.resolve( credential );
		} );
		const ctl = passkey( {
			PublicKeyCredential: { isConditionalMediationAvailable: async () => true },
			credentials: { get },
			fetch: okFetch()
		} );
		await ctl.ready; await settle(); await settle();

		expect( get.mock.calls[ 0 ][ 0 ].mediation ).toBe( "conditional" );

		document.querySelector( "[data-login-passkey-button]" ).click();
		await settle(); await settle();

		expect( signals[ 0 ].aborted ).toBe( true );
		expect( submitted ).toBe( true );
		ctl.abort();
	} );

	it( "aborts a waiting autofill request when the reset panel opens", async () => {
		let signal;
		const get = vi.fn( ( options ) => { signal = options.signal; return new Promise( () => {} ); } );
		const ctl = passkey( {
			PublicKeyCredential: { isConditionalMediationAvailable: async () => true },
			credentials: { get },
			fetch: okFetch()
		} );
		await ctl.ready; await settle(); await settle();

		document.getElementById( "to-reset" ).click();

		expect( signal.aborted ).toBe( true );
	} );

} );
