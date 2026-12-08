// includes/boot/mode-boot.js picks the colour mode before the first paint. This runs
// the file's REAL text against a fresh <html> for every combination of inputs and
// compares the result with resolveMode() below, the plain statement of the rules.
//
// CaffeineCMS runs the same matrix against its own boot script, so the two products
// agree on which mode a visitor sees.

import { describe, it, expect, beforeEach } from "vitest";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";

// Vitest runs from the repo root (import.meta.url is not a file: URL under jsdom).
const source = readFileSync( resolve( process.cwd(), "includes/boot/mode-boot.js" ), "utf8" );

const KEY = "login-mode";
const LEGACY_KEY = "login-theme";

/**
 * The rules, stated plainly: "auto" follows the OS; a mode the theme does not
 * support falls back to the first one it lists.
 *
 * @param {string} pref auto | light | dark
 * @param {string[]} modes Supported modes, in order.
 * @param {boolean} prefersLight Whether the OS prefers light.
 * @returns {string} The concrete mode.
 */
function resolveMode( pref, modes, prefersLight ) {
	const mode = pref === "auto" ? ( prefersLight ? "light" : "dark" ) : pref;
	return modes.includes( mode ) ? mode : modes[ 0 ];
}

/**
 * A stand-in for the MediaQueryList matchMedia returns. Records listeners so a test
 * can fire an OS change.
 *
 * @param {boolean} matches Whether the OS prefers light.
 * @param {"modern"|"legacy"|"none"} api Which listener API the stub offers.
 * @returns {object} The stub.
 */
function mediaQuery( matches, api = "modern" ) {
	const query = { matches, listeners: [] };
	if ( api === "modern" ) {
		query.addEventListener = ( type, fn ) => query.listeners.push( fn );
	} else if ( api === "legacy" ) {
		query.addListener = ( fn ) => query.listeners.push( fn );
	}
	query.change = ( nowLight ) => {
		query.matches = nowLight;
		query.listeners.forEach( ( fn ) => fn( { matches: nowLight } ) );
	};
	return query;
}

/**
 * Sets up <html> and storage, runs the boot script, and returns what it painted.
 *
 * @param {object} options Inputs for one run.
 * @returns {{ painted: string|null, query: object }} The data-theme it set, and the media query stub.
 */
function boot( {
	modes = [ "dark", "light" ],
	defaultMode = "auto",
	userMode = true,
	saved = null,
	legacy = null,
	prefersLight = false,
	serverMode = "dark",
	key = KEY,
	legacyKey = LEGACY_KEY,
	api = "modern",
	matchMedia = true
} = {} ) {
	const root = document.documentElement;
	root.setAttribute( "data-theme", serverMode );
	root.setAttribute( "data-theme-modes", modes.join( " " ) );
	root.setAttribute( "data-theme-default", defaultMode );
	root.setAttribute( "data-theme-user", userMode ? "on" : "off" );
	root.setAttribute( "data-mode-key", key );
	root.setAttribute( "data-mode-legacy-key", legacyKey );
	if ( saved !== null ) localStorage.setItem( KEY, saved );
	if ( legacy !== null ) localStorage.setItem( LEGACY_KEY, legacy );
	const query = mediaQuery( prefersLight, api );
	if ( matchMedia ) {
		window.matchMedia = () => query;
	}
	new Function( source )();
	return { painted: root.getAttribute( "data-theme" ), query };
}

beforeEach( () => {
	localStorage.clear();
	delete window.matchMedia;
	delete window.__loginModeBoot;
} );

describe( "includes/boot/mode-boot.js", () => {
	it( "is plain ES5 (no arrow functions, let/const or template strings)", () => {
		const code = source.replace( /\/\*[\s\S]*?\*\//g, "" ).replace( /\/\/.*$/gm, "" );
		expect( code ).not.toMatch( /=>|\blet\b|\bconst\b|`/ );
	} );

	describe( "agrees with resolveMode() for every input", () => {
		const MODES = [ [ "dark", "light" ], [ "light", "dark" ], [ "dark" ], [ "light" ] ];
		const PREFS = [ "auto", "light", "dark" ];
		const SAVED = [ null, "auto", "light", "dark", "bogus" ];

		for ( const modes of MODES ) {
			for ( const defaultMode of PREFS ) {
				for ( const userMode of [ true, false ] ) {
					for ( const saved of SAVED ) {
						for ( const prefersLight of [ true, false ] ) {
							const label = `modes=${ modes } default=${ defaultMode } user=${ userMode } saved=${ saved } osLight=${ prefersLight }`;
							it( label, () => {
								const { painted } = boot( { modes, defaultMode, userMode, saved, prefersLight } );
								const pref = userMode && PREFS.includes( saved ) ? saved : defaultMode;
								expect( painted ).toBe( resolveMode( pref, modes, prefersLight ) );
							} );
						}
					}
				}
			}
		}
	} );

	describe( "legacy key migration", () => {
		it( "moves a saved mode to the new key before painting", () => {
			const { painted } = boot( { defaultMode: "dark", legacy: "light" } );
			expect( painted ).toBe( "light" );
			expect( localStorage.getItem( KEY ) ).toBe( "light" );
			expect( localStorage.getItem( LEGACY_KEY ) ).toBeNull();
		} );

		it( "maps the old 'system' value to auto", () => {
			const { painted } = boot( { defaultMode: "dark", legacy: "system", prefersLight: true } );
			expect( painted ).toBe( "light" );
			expect( localStorage.getItem( KEY ) ).toBe( "auto" );
		} );

		it( "drops an unknown legacy value and uses the default", () => {
			const { painted } = boot( { defaultMode: "light", legacy: "bogus" } );
			expect( painted ).toBe( "light" );
			expect( localStorage.getItem( KEY ) ).toBeNull();
			expect( localStorage.getItem( LEGACY_KEY ) ).toBeNull();
		} );

		it( "leaves the legacy key alone when a new-key value exists", () => {
			const { painted } = boot( { saved: "dark", legacy: "light" } );
			expect( painted ).toBe( "dark" );
			expect( localStorage.getItem( LEGACY_KEY ) ).toBe( "light" );
		} );

		it( "does not migrate when the user choice is off", () => {
			const { painted } = boot( { userMode: false, defaultMode: "dark", legacy: "light" } );
			expect( painted ).toBe( "dark" );
			expect( localStorage.getItem( LEGACY_KEY ) ).toBe( "light" );
		} );

		it( "does not migrate when no legacy key is configured", () => {
			const { painted } = boot( { legacyKey: "", defaultMode: "dark", legacy: "light" } );
			expect( painted ).toBe( "dark" );
			expect( localStorage.getItem( LEGACY_KEY ) ).toBe( "light" );
		} );
	} );

	describe( "storage", () => {
		it( "skips storage entirely when the key is empty", () => {
			const { painted } = boot( { key: "", defaultMode: "dark", saved: "light" } );
			expect( painted ).toBe( "dark" );
		} );

		it( "falls back to the default when storage throws", () => {
			const real = window.localStorage;
			// A saved "dark" the script must not be able to read.
			real.setItem( KEY, "dark" );
			Object.defineProperty( window, "localStorage", {
				configurable: true,
				get() { throw new Error( "SecurityError" ); }
			} );
			try {
				const { painted } = boot( { defaultMode: "light", key: KEY } );
				expect( painted ).toBe( "light" );
			} finally {
				Object.defineProperty( window, "localStorage", { configurable: true, value: real } );
			}
		} );
	} );

	describe( "following the OS", () => {
		it( "updates the mode when the OS changes while on auto", () => {
			const { painted, query } = boot( { prefersLight: false } );
			expect( painted ).toBe( "dark" );
			query.change( true );
			expect( document.documentElement.getAttribute( "data-theme" ) ).toBe( "light" );
			query.change( false );
			expect( document.documentElement.getAttribute( "data-theme" ) ).toBe( "dark" );
		} );

		it( "uses the older addListener API when addEventListener is missing", () => {
			const { query } = boot( { api: "legacy" } );
			expect( query.listeners ).toHaveLength( 1 );
			query.change( true );
			expect( document.documentElement.getAttribute( "data-theme" ) ).toBe( "light" );
		} );

		it( "still paints when the media query has no listener API", () => {
			const { painted, query } = boot( { api: "none", prefersLight: true } );
			expect( painted ).toBe( "light" );
			expect( query.listeners ).toHaveLength( 0 );
		} );

		it( "ignores the OS when the visitor chose a fixed mode", () => {
			const { painted, query } = boot( { saved: "dark" } );
			expect( painted ).toBe( "dark" );
			expect( query.listeners ).toHaveLength( 0 );
		} );

		it( "ignores the OS when the theme supports one mode", () => {
			const { query } = boot( { modes: [ "dark" ] } );
			expect( query.listeners ).toHaveLength( 0 );
		} );

		it( "stops following once host JS saves a fixed mode", () => {
			const { query } = boot( { prefersLight: false } );
			localStorage.setItem( KEY, "dark" );
			query.change( true );
			expect( document.documentElement.getAttribute( "data-theme" ) ).toBe( "dark" );
		} );

		it( "adds only one listener when the script runs twice", () => {
			const { query } = boot();
			new Function( source )();
			expect( query.listeners ).toHaveLength( 1 );
		} );
	} );

	describe( "without matchMedia", () => {
		it( "keeps the server's mode when the visitor is on auto", () => {
			const { painted } = boot( { matchMedia: false, serverMode: "light" } );
			expect( painted ).toBe( "light" );
		} );

		it( "still paints a saved fixed mode", () => {
			const { painted } = boot( { matchMedia: false, serverMode: "dark", saved: "light" } );
			expect( painted ).toBe( "light" );
		} );
	} );
} );
