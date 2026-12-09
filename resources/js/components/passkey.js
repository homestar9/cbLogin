'use strict'

/**
 * Passkey sign-in on the /login/ page (views/main/_passkey.cfm).
 *
 * The block starts hidden and is revealed only when the browser supports passkeys.
 * Two ways in share one flow:
 *
 * - The button: a modal `navigator.credentials.get()`.
 * - Autofill (conditional UI): when the browser supports it, a `get()` with
 *   `mediation: "conditional"` waits in the background, and the browser offers the
 *   user's passkeys in the username field's autofill list. The field carries the
 *   `webauthn` autocomplete token for this.
 *
 * Each attempt first POSTs for fresh options, because the server issues a challenge
 * it will accept once. The signed result goes into the hidden form, which posts to
 * Passkeys.index; the server then logs in and relocates like any other login.
 *
 * Only one `get()` may be pending at a time, so a single AbortController guards it:
 * the button aborts a waiting autofill request before starting its own, and swapping
 * to the reset panel aborts it too. A cancelled prompt posts nothing and shows nothing.
 */

/**
 * Encodes bytes as base64url without padding, as WebAuthn JSON uses.
 *
 * @param {ArrayBuffer|Uint8Array} buffer The bytes.
 * @returns {string} The base64url text.
 */
export function toBase64Url( buffer ) {
	const bytes = buffer instanceof Uint8Array ? buffer : new Uint8Array( buffer );
	let binary = '';
	for ( let i = 0; i < bytes.length; i++ ) {
		binary += String.fromCharCode( bytes[ i ] );
	}
	return btoa( binary ).replace( /\+/g, '-' ).replace( /\//g, '_' ).replace( /=+$/, '' );
}

/**
 * Decodes base64url (padded or not) into bytes.
 *
 * @param {string} text The base64url text.
 * @returns {ArrayBuffer} The bytes.
 */
export function fromBase64Url( text ) {
	const base64 = text.replace( /-/g, '+' ).replace( /_/g, '/' );
	const padded = base64 + '='.repeat( ( 4 - ( base64.length % 4 ) ) % 4 );
	const binary = atob( padded );
	const bytes = new Uint8Array( binary.length );
	for ( let i = 0; i < binary.length; i++ ) {
		bytes[ i ] = binary.charCodeAt( i );
	}
	return bytes.buffer;
}

/**
 * Turns the server's JSON options into the `publicKey` object `get()` takes.
 * Uses the browser's own parser when it has one.
 *
 * @param {object} json PublicKeyCredentialRequestOptionsJSON from the server.
 * @param {object} [PKC] The PublicKeyCredential class (injectable for tests).
 * @returns {object} PublicKeyCredentialRequestOptions.
 */
export function parseRequestOptions( json, PKC = globalThis.PublicKeyCredential ) {
	if ( PKC && typeof PKC.parseRequestOptionsFromJSON === 'function' ) {
		return PKC.parseRequestOptionsFromJSON( json );
	}
	const options = { ...json, challenge: fromBase64Url( json.challenge ) };
	if ( Array.isArray( json.allowCredentials ) ) {
		options.allowCredentials = json.allowCredentials.map( ( item ) => ( { ...item, id: fromBase64Url( item.id ) } ) );
	}
	return options;
}

/**
 * Turns the browser's credential into JSON the server can read (the shape of
 * `PublicKeyCredential.toJSON()`). Uses the browser's own `toJSON()` when it has one.
 *
 * @param {PublicKeyCredential} credential The credential `get()` resolved with.
 * @returns {object} The JSON form.
 */
export function credentialToJSON( credential ) {
	if ( typeof credential.toJSON === 'function' ) {
		return credential.toJSON();
	}
	const response = credential.response;
	return {
		id: credential.id,
		rawId: toBase64Url( credential.rawId ),
		type: credential.type,
		authenticatorAttachment: credential.authenticatorAttachment || null,
		clientExtensionResults: typeof credential.getClientExtensionResults === 'function'
			? credential.getClientExtensionResults()
			: {},
		response: {
			clientDataJSON: toBase64Url( response.clientDataJSON ),
			authenticatorData: toBase64Url( response.authenticatorData ),
			signature: toBase64Url( response.signature ),
			userHandle: response.userHandle ? toBase64Url( response.userHandle ) : null
		}
	};
}

/**
 * Starts passkey sign-in on the page. Does nothing when the passkey block is missing
 * or the browser has no WebAuthn.
 *
 * @param {object} [env] Browser objects, injectable for tests.
 * @returns {object|null} The controller (for tests), or null when not started.
 */
export default function passkey( env = {} ) {

	const doc = env.document || document;
	const PKC = 'PublicKeyCredential' in env ? env.PublicKeyCredential : globalThis.PublicKeyCredential;
	const credentials = env.credentials || ( globalThis.navigator && navigator.credentials );
	const fetchFn = env.fetch || globalThis.fetch.bind( globalThis );

	const block = doc.querySelector( '[data-login-passkey]' );
	if ( !block || !PKC || !credentials || typeof credentials.get !== 'function' ) {
		return null;
	}

	const button = block.querySelector( '[data-login-passkey-button]' );
	const form = block.querySelector( '[data-login-passkey-form]' );
	const optionsUrl = block.getAttribute( 'data-login-passkey-options-url' );
	// The server keeps a challenge this long; autofill renews before then.
	const ttlSeconds = Number( block.getAttribute( 'data-login-passkey-ttl' ) ) || 300;

	let controller = null;
	let renewTimer = null;
	let conditionalAvailable = false;

	/** Aborts any pending get() and the autofill renewal. */
	function abort() {
		if ( renewTimer ) {
			clearTimeout( renewTimer );
			renewTimer = null;
		}
		if ( controller ) {
			controller.abort();
			controller = null;
		}
	}

	/** POSTs for fresh options. Resolves to null when the server offers none. */
	async function fetchOptions() {
		const response = await fetchFn( optionsUrl, {
			method: 'POST',
			credentials: 'same-origin',
			headers: { Accept: 'application/json' }
		} );
		if ( !response.ok ) {
			return null;
		}
		const json = await response.json();
		return json && typeof json.challenge === 'string' && json.challenge.length ? json : null;
	}

	/** Fills the hidden form and posts it. */
	function submit( credential, challenge ) {
		const remember = doc.getElementById( 'rememberMe' );
		form.elements.credential.value = JSON.stringify( credentialToJSON( credential ) );
		form.elements.challenge.value = challenge;
		form.elements.rememberMe.value = remember && remember.checked ? '1' : '';
		form.submit();
	}

	/**
	 * Runs one attempt: fetch options, ask the browser, post the result.
	 *
	 * @param {boolean} conditional True for autofill, false for the modal prompt.
	 */
	async function attempt( conditional ) {
		abort();
		const mine = new AbortController();
		controller = mine;

		let json;
		try {
			json = await fetchOptions();
		} catch ( error ) {
			json = null;
		}
		if ( !json || mine.signal.aborted ) {
			if ( !json && !conditional ) {
				block.hidden = true; // the server cannot offer passkeys right now
			}
			return;
		}

		if ( conditional ) {
			// Renew before the server forgets this challenge.
			renewTimer = setTimeout( () => attempt( true ), Math.max( 30, ttlSeconds - 30 ) * 1000 );
		}

		let credential;
		try {
			credential = await credentials.get( {
				publicKey: parseRequestOptions( json, PKC ),
				signal: mine.signal,
				...( conditional ? { mediation: 'conditional' } : {} )
			} );
		} catch ( error ) {
			// A cancel or an abort is not a failure. Any other browser error (no
			// matching passkey, a security error) never reached the server either,
			// so there is nothing to post; the password form is still there.
			return;
		}

		if ( !credential || mine.signal.aborted ) {
			return;
		}

		abort();
		submit( credential, json.challenge );
	}

	block.hidden = false;

	if ( button ) {
		button.addEventListener( 'click', () => {
			attempt( false );
		} );
	}

	// Leaving the login panel ends a waiting autofill request.
	doc.querySelectorAll( '[data-login-swap]' ).forEach( ( control ) => {
		control.addEventListener( 'click', () => {
			if ( control.getAttribute( 'data-login-swap' ) !== 'login-login-panel' ) {
				abort();
			} else if ( conditionalAvailable ) {
				attempt( true );
			}
		} );
	} );

	const ready = ( typeof PKC.isConditionalMediationAvailable === 'function'
		? PKC.isConditionalMediationAvailable().catch( () => false )
		: Promise.resolve( false )
	).then( ( available ) => {
		conditionalAvailable = !!available;
		if ( conditionalAvailable ) {
			attempt( true );
		}
	} );

	return { attempt, abort, ready };

}
