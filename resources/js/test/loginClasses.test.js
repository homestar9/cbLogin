// resources/build/loginClasses.mjs tells PurgeCSS which classes the templates use.
// These specs pin the two halves: the in-memory rewrite of `#p#-x` / `cls("x")`, and
// the build check that rejects every other way of composing a prefixed class.

import { describe, it, expect } from "vitest";

import {
	PREFIX_FILE,
	contentFiles,
	extractClasses,
	findViolations,
	resolveClasses
} from "../../build/loginClasses.mjs";

describe( "resolveClasses()", () => {
	it( "rewrites #p#- to the standalone prefix", () => {
		expect( resolveClasses( '<div class="#p#-card #p#-card__body">' ) ).toBe( '<div class="login-card login-card__body">' );
	} );

	it( "rewrites cls() calls with either quote style", () => {
		expect( resolveClasses( 'cls("progress--danger"); cls( \'field\' )' ) ).toContain( "login-progress--danger" );
		expect( resolveClasses( 'cls( \'field\' )' ) ).toContain( "login-field" );
	} );

	it( "resolves to another prefix on request", () => {
		expect( resolveClasses( "#p#-card", "cms" ) ).toBe( "cms-card" );
	} );

	it( "drops CFML comments so a class named only in a comment is not kept", () => {
		expect( extractClasses( '<!--- old: login-gone ---><i class="#p#-kept">' ) ).not.toContain( "login-gone" );
		expect( extractClasses( '<!--- old: login-gone ---><i class="#p#-kept">' ) ).toContain( "login-kept" );
	} );
} );

describe( "findViolations()", () => {
	const cfm = ( text ) => findViolations( text, "views/example.cfm" );
	const js = ( text ) => findViolations( text, "resources/js/example.js" );

	it( "accepts the one CFML form", () => {
		expect( cfm( '<div class="#p#-alert #p#-alert--danger">' ) ).toEqual( [] );
	} );

	it( "rejects a variable suffix after #p#-", () => {
		expect( cfm( '<div class="#p#-alert--#tone#">' ) ).toHaveLength( 1 );
	} );

	it( "rejects concatenation onto p or the prefix", () => {
		expect( cfm( '<cfset c = p & "-card">' ) ).toHaveLength( 1 );
		expect( cfm( "<cfset c = prc.theme.prefix & '-card'>" ) ).toHaveLength( 1 );
	} );

	it( "rejects a prefix expression other than #p#", () => {
		expect( cfm( '<div class="#prc.theme.prefix#-card">' ) ).toHaveLength( 1 );
	} );

	it( "ignores CFML comments", () => {
		expect( cfm( "<!--- never write #p#-alert--#tone# --->" ) ).toEqual( [] );
	} );

	it( "accepts cls() in JS", () => {
		expect( js( 'el.classList.add( cls( "field" ) );' ) ).toEqual( [] );
	} );

	it( "rejects template strings and concatenation in JS", () => {
		expect( js( "el.className = `${ prefix }-card`;" ) ).toHaveLength( 1 );
		expect( js( 'el.className = prefix + "-card";' ) ).toHaveLength( 1 );
		expect( js( "el.className = p + '-card';" ) ).toHaveLength( 1 );
	} );

	it( "ignores JS comments", () => {
		expect( js( "// never `${ p }-card`\n/* or p + \"-card\" */" ) ).toEqual( [] );
	} );

	it( "exempts the one file that implements cls()", () => {
		expect( findViolations( 'return prefix + "-" + name;', PREFIX_FILE ) ).toEqual( [] );
	} );

	it( "reports the line number", () => {
		expect( cfm( 'ok\n<div class="#p#-alert--#tone#">' )[ 0 ].line ).toBe( 2 );
	} );
} );

describe( "contentFiles()", () => {
	const files = contentFiles();

	it( "scans layouts, views and JS", () => {
		expect( files ).toContain( "layouts/Main.cfm" );
		expect( files.some( ( f ) => f.startsWith( "views/" ) ) ).toBe( true );
		expect( files.some( ( f ) => f.startsWith( "resources/js/" ) ) ).toBe( true );
		expect( files ).toContain( "includes/boot/mode-boot.js" );
	} );

	it( "never scans tests or CSS", () => {
		expect( files.some( ( f ) => f.endsWith( ".test.js" ) || f.startsWith( "resources/js/test/" ) ) ).toBe( false );
		expect( files.some( ( f ) => f.endsWith( ".css" ) || f.endsWith( ".scss" ) ) ).toBe( false );
	} );

	it( "finds no violations in the current templates", () => {
		// The same check the production build runs (viteScannableClasses in vite.config.js).
		return import( "../../build/loginClasses.mjs" ).then( ( m ) => {
			expect( () => m.assertScannableClasses() ).not.toThrow();
		} );
	} );
} );
