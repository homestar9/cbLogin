// Behaviour tests for the small browser components the login screens use. The
// CFML specs check the markup the server renders; these check what happens once a
// visitor clicks, types and submits.

import { describe, it, expect, beforeEach } from "vitest";
import JustValidate from "just-validate";

import { cls } from "../components/prefix.js";
import panelSwap from "../components/panelSwap.js";
import TogglePassword from "../components/toggle-password.js";
import { defaults, errorsIn, trackFieldStates } from "../components/validatorDefaults.js";

/** Lets JustValidate's promise chain settle. */
const settle = () => new Promise( ( resolve ) => setTimeout( resolve, 0 ) );

describe( "cls()", () => {
	it( "prefixes a kit class with the page's prefix (login by default)", () => {
		expect( cls( "field__error" ) ).toBe( "login-field__error" );
	} );
} );

describe( "panelSwap()", () => {

	beforeEach( () => {
		document.body.innerHTML = `
			<div id="login-login-panel" data-login-panel>
				<input id="username">
				<a href="/login/reset/" id="to-reset" data-login-swap="login-reset-panel" aria-expanded="false">Reset</a>
			</div>
			<div id="login-reset-panel" data-login-panel hidden>
				<input type="hidden" name="x">
				<input id="resetEmailAddress">
				<a href="/login/" id="to-login" data-login-swap="login-login-panel" aria-expanded="false">Cancel</a>
			</div>`;
		panelSwap();
	} );

	it( "shows the target panel, hides the other and moves focus into it", () => {
		document.getElementById( "to-reset" ).click();

		expect( document.getElementById( "login-reset-panel" ).hidden ).toBe( false );
		expect( document.getElementById( "login-login-panel" ).hidden ).toBe( true );
		expect( document.activeElement.id ).toBe( "resetEmailAddress" );
		expect( document.getElementById( "to-reset" ).getAttribute( "aria-expanded" ) ).toBe( "true" );
		expect( document.getElementById( "to-login" ).getAttribute( "aria-expanded" ) ).toBe( "false" );
	} );

	it( "swaps back", () => {
		document.getElementById( "to-reset" ).click();
		document.getElementById( "to-login" ).click();

		expect( document.getElementById( "login-login-panel" ).hidden ).toBe( false );
		expect( document.getElementById( "login-reset-panel" ).hidden ).toBe( true );
		expect( document.activeElement.id ).toBe( "username" );
	} );

	it( "cancels the link's navigation only when the panel exists", () => {
		const swap = new MouseEvent( "click", { bubbles: true, cancelable: true } );
		document.getElementById( "to-reset" ).dispatchEvent( swap );
		expect( swap.defaultPrevented ).toBe( true );

		document.getElementById( "login-reset-panel" ).remove();
		// Record whether panelSwap cancelled it, then stop jsdom (which cannot
		// navigate) from trying to follow the link.
		let cancelledBySwap;
		window.addEventListener( "click", ( event ) => {
			cancelledBySwap = event.defaultPrevented;
			event.preventDefault();
		}, { once: true } );
		document.getElementById( "to-reset" ).click();
		expect( cancelledBySwap ).toBe( false );
	} );

} );

describe( "TogglePassword", () => {

	beforeEach( () => {
		document.body.innerHTML = `
			<input type="password" id="password">
			<button type="button" id="togglePassword" aria-label="Show password" aria-pressed="false">
				<svg data-login-eye="show"></svg>
				<svg data-login-eye="hide" hidden></svg>
			</button>`;
		new TogglePassword( "#togglePassword", "#password" );
	} );

	it( "shows the password, presses the button and swaps the icon", () => {
		document.getElementById( "togglePassword" ).click();

		const button = document.getElementById( "togglePassword" );
		expect( document.getElementById( "password" ).type ).toBe( "text" );
		expect( button.getAttribute( "aria-pressed" ) ).toBe( "true" );
		// The label stays fixed; aria-pressed carries the state.
		expect( button.getAttribute( "aria-label" ) ).toBe( "Show password" );
		expect( button.querySelector( '[data-login-eye="show"]' ).hasAttribute( "hidden" ) ).toBe( true );
		expect( button.querySelector( '[data-login-eye="hide"]' ).hasAttribute( "hidden" ) ).toBe( false );
	} );

	it( "hides it again on a second click", () => {
		document.getElementById( "togglePassword" ).click();
		document.getElementById( "togglePassword" ).click();

		expect( document.getElementById( "password" ).type ).toBe( "password" );
		expect( document.getElementById( "togglePassword" ).getAttribute( "aria-pressed" ) ).toBe( "false" );
		expect( document.querySelector( '[data-login-eye="show"]' ).hasAttribute( "hidden" ) ).toBe( false );
	} );

	it( "does nothing when the markup is missing", () => {
		document.body.innerHTML = "";
		expect( () => new TogglePassword( "#togglePassword", "#password" ) ).not.toThrow();
	} );

} );

describe( "validator field states", () => {

	let form;

	beforeEach( () => {
		document.body.innerHTML = `
			<form id="f" novalidate>
				<div class="login-field">
					<span class="login-field__control"><input id="email" type="email" aria-describedby="email-error"></span>
					<div class="login-field__error" id="email-error" hidden></div>
				</div>
				<button type="submit">Go</button>
			</form>`;
		form = document.getElementById( "f" );
		const validator = new JustValidate( form, defaults );
		validator.addField( "#email", [ { rule: "required" }, { rule: "email" } ], errorsIn( "#email" ) );
		trackFieldStates( validator, form );
	} );

	it( "stays quiet before the first submit", () => {
		expect( document.getElementById( "email-error" ).hidden ).toBe( true );
		expect( document.getElementById( "email" ).hasAttribute( "aria-invalid" ) ).toBe( false );
	} );

	it( "marks the field invalid and shows the message in its error slot on submit", async () => {
		form.requestSubmit();
		await settle();

		const slot = document.getElementById( "email-error" );
		expect( slot.hidden ).toBe( false );
		expect( slot.textContent.trim().length ).toBeGreaterThan( 0 );
		expect( document.getElementById( "email" ).getAttribute( "aria-invalid" ) ).toBe( "true" );
		expect( document.querySelector( ".login-field" ).hasAttribute( "data-invalid" ) ).toBe( true );
		// No classes of its own on the input: the kit styles the attributes.
		expect( document.getElementById( "email" ).className ).toBe( "" );
	} );

	it( "clears the state once the value is fixed", async () => {
		form.requestSubmit();
		await settle();

		const input = document.getElementById( "email" );
		input.value = "someone@example.com";
		input.dispatchEvent( new Event( "input", { bubbles: true } ) );
		await settle();

		expect( document.getElementById( "email-error" ).hidden ).toBe( true );
		expect( input.hasAttribute( "aria-invalid" ) ).toBe( false );
		expect( document.querySelector( ".login-field" ).hasAttribute( "data-invalid" ) ).toBe( false );
	} );

} );
