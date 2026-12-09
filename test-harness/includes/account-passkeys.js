// The harness enrolment page (handlers/Account.cfc). It uses cbpasskeys' own
// browser helper, served from the installed module, so this file only wires
// the button: fetch options, let the browser make the passkey, save it.
import { passkeysSupported, createPasskey } from "/modules/cbpasskeys/client/passkeys.js";

const button = document.querySelector( "[data-add-passkey]" );
const status = document.querySelector( "[data-passkey-status]" );

async function post( url, body = {} ) {
	const response = await fetch( url, {
		method: "POST",
		headers: { "Content-Type": "application/json" },
		body: JSON.stringify( body )
	} );
	const data = await response.json();
	if ( !response.ok ) {
		throw new Error( data.error || "Request failed" );
	}
	return data;
}

if ( !passkeysSupported() ) {
	button.disabled = true;
	status.textContent = "This browser has no passkeys.";
} else {
	button.addEventListener( "click", async () => {
		status.textContent = "Waiting for your device...";
		try {
			const answer = await createPasskey( await post( "/account/passkeyOptions" ) );
			if ( !answer ) {
				status.textContent = "Cancelled.";
				return;
			}
			const saved = await post( "/account/addPasskey", answer );
			status.textContent = `Passkey added: ${ saved.name }.`;
		} catch ( error ) {
			status.textContent = error.message;
		}
	} );
}
