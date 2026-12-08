// The post-build guard for the purged standalone stylesheet.
//
// PurgeCSS removes every kit rule the login screens do not use. That keeps the CSS
// small, but a mistake removes a rule the screens DO need, and nothing else notices:
// the page just looks broken. These specs hold the build output against the source:
//
//   - every kit selector made only of classes, tags and attributes the templates use
//     is still in the built CSS (nothing needed was removed);
//   - no kit class the templates do not use survived (the purge really prunes);
//   - every var() without a fallback, in the bundle, the palettes and the accent
//     CSS, has a declaration (purging rules never strands a token);
//   - the palettes kept all their tokens;
//   - includes/purge/login-classes.json matches the source;
//   - the bundle stays under its size budget.
//
// Reads the committed build output plus the generated kit in resources/kits/, so run
// `npm run build` first.

import { describe, it, expect } from "vitest";
import { readFileSync, existsSync } from "node:fs";
import { resolve } from "node:path";
import { gzipSync } from "node:zlib";
import postcss from "postcss";
import selectorParser from "postcss-selector-parser";

import {
	CLASS_MANIFEST,
	DYNAMIC_ATTRIBUTES,
	KIT_CSS,
	STANDALONE_PREFIX,
	buildClassManifest,
	contentTokens
} from "../../build/loginClasses.mjs";

const root = process.cwd();
const read = ( file ) => readFileSync( resolve( root, file ), "utf8" );

// The first purged build (3.0) was 25.4 KB / 6.0 KB gzipped, from 128 KB / 19.2 KB
// unpurged. The budget leaves room for a little growth; a jump past it means the
// purge stopped pruning.
const GZIP_BUDGET = 8 * 1024;

// Attributes PurgeCSS always keeps, whatever the content (purgecss.js "value",
// "checked", "selected", "open"), plus the module's dynamic ones.
const ALWAYS_KEPT_ATTRIBUTES = new Set( [ ...DYNAMIC_ATTRIBUTES, "value", "checked", "selected", "open" ] );

// What the AccentPalette output points at besides plain hex (models/AccentPalette.cfc).
const ACCENT_SAMPLE = ":root[data-theme-name][data-theme]{--ntn-accent-600:#f5c542;--ntn-accent-fg:#1d1500;"
	+ "--ntn-check-mark:var(--ntn-check-mark-ink);--ntn-check-dash:var(--ntn-check-dash-ink)}";

const viteManifest = JSON.parse( read( "includes/vite-manifest.json" ) );
const built = read( "includes/" + viteManifest[ "resources/scss/standalone.scss" ].file );
const kitBuilt = existsSync( resolve( root, KIT_CSS ) );
const kit = kitBuilt ? read( KIT_CSS ) : "";
const paletteKeys = Object.keys( viteManifest ).filter( ( key ) => key.startsWith( "resources/kits/nocturne/themes/" ) );
const classManifest = JSON.parse( read( CLASS_MANIFEST ) );

/**
 * One selector in a comparable form: no quotes around simple attribute values, no
 * spaces around combinators, commas or parentheses. The minifier rewrites both.
 *
 * @param {string} selector A single selector.
 * @returns {string} The normalised selector.
 */
function normalise( selector ) {
	return selector
		.replace( /\[([^\]=~|^$*\s]+)\s*([~|^$*]?=)\s*(["'])([-\w]+)\3\s*\]/g, "[$1$2$4]" )
		// The minifier writes the four CSS2 pseudo-elements with one colon.
		.replace( /::(before|after|first-line|first-letter)\b/g, ":$1" )
		.replace( /\s*([>+~,])\s*/g, "$1" )
		.replace( /\(\s+/g, "(" )
		.replace( /\s+\)/g, ")" )
		.replace( /\s+/g, " " )
		.trim();
}

/**
 * Every individual selector in a stylesheet, normalised, outside keyframes.
 *
 * @param {string} css Stylesheet text.
 * @returns {string[]} The selectors.
 */
function selectorsIn( css ) {
	const list = [];
	postcss.parse( css ).walkRules( ( rule ) => {
		if ( rule.parent && rule.parent.type === "atrule" && /keyframes$/i.test( rule.parent.name ) ) {
			return;
		}
		rule.selectors.forEach( ( selector ) => list.push( normalise( selector ) ) );
	} );
	return list;
}

/**
 * Whether PurgeCSS must keep this selector, by its own rules: every class, tag and
 * attribute in it (including inside :is(), :where(), :has() and :not()) appears in
 * the scanned content or is always kept. A selector this cannot judge is skipped.
 *
 * @param {string} selector A single selector.
 * @param {Set<string>} used Classes the templates use.
 * @param {Set<string>} tokens Every content token.
 * @returns {boolean} True when the selector must survive.
 */
function mustSurvive( selector, used, tokens ) {
	let keep = true;
	let classes = 0;
	selectorParser( ( nodes ) => {
		nodes.walk( ( node ) => {
			if ( node.type === "class" ) {
				classes++;
				keep = keep && used.has( node.value );
			} else if ( node.type === "tag" ) {
				keep = keep && tokens.has( node.value.toLowerCase() );
			} else if ( node.type === "attribute" ) {
				if ( ALWAYS_KEPT_ATTRIBUTES.has( node.attribute ) ) {
					return;
				}
				const valueOk = node.value === undefined || ( node.operator === "=" && tokens.has( node.value ) );
				keep = keep && tokens.has( node.attribute ) && valueOk;
			} else if ( node.type === "id" || node.type === "nesting" ) {
				keep = false;
			}
		} );
	} ).processSync( selector );
	return keep && classes > 0;
}

describe( "the purged standalone stylesheet", () => {

	it( "has the generated kit to compare against (run `npm run build` first)", () => {
		expect( kitBuilt ).toBe( true );
	} );

	const pfx = STANDALONE_PREFIX + "-";
	const used = new Set( [
		...classManifest.kitClasses.map( ( name ) => pfx + name ),
		...classManifest.moduleClasses
	] );
	const tokens = contentTokens( root );
	const builtSelectors = new Set( selectorsIn( built ) );

	it( "keeps every kit selector the login screens use", () => {
		const missing = selectorsIn( kit ).filter( ( selector ) => mustSurvive( selector, used, tokens ) && !builtSelectors.has( selector ) );
		expect( missing ).toEqual( [] );
	} );

	it( "keeps no kit class the login screens do not use", () => {
		// The :has/:not safelist keeps a rule like `.login-check:has(.login-check__desc)`
		// even when the class inside :has() is unused. Those rules never match, cost a
		// few bytes, and are the price of keeping the hover and invalid states, so a
		// class seen ONLY inside :has()/:not() is allowed. Any other extra is a leak.
		const extra = new Set();
		selectorsIn( built ).forEach( ( selector ) => {
			selectorParser( ( nodes ) => {
				nodes.walkClasses( ( node ) => {
					if ( !node.value.startsWith( pfx ) || used.has( node.value ) ) {
						return;
					}
					let parent = node.parent;
					while ( parent && !( parent.type === "pseudo" && [ ":has", ":not" ].includes( parent.value ) ) ) {
						parent = parent.parent;
					}
					if ( !parent ) {
						extra.add( node.value );
					}
				} );
			} ).processSync( selector );
		} );
		expect( [ ...extra ].sort() ).toEqual( [] );
	} );

	it( "keeps the light-mode token blocks the boot script switches on", () => {
		expect( built ).toMatch( /\[data-theme=light\]/ );
	} );

	it( "keeps the button hover and invalid-field rules that sit inside :where()/:is()", () => {
		expect( builtSelectors.has( normalise( ".login-btn:hover:where(:not(:disabled, [aria-disabled=true]))" ) ) ).toBe( true );
		expect( built ).toMatch( /aria-invalid=true/ );
	} );

	it( "resolves every var() without a fallback", () => {
		const palettes = paletteKeys.map( ( key ) => read( "includes/" + viteManifest[ key ].file ) );
		const declared = new Set();
		[ built, ...palettes ].forEach( ( css ) => {
			for ( const m of css.matchAll( /(--[\w-]+)\s*:/g ) ) {
				declared.add( m[ 1 ] );
			}
		} );
		const unresolved = new Set();
		[ built, ...palettes, ACCENT_SAMPLE ].forEach( ( css ) => {
			for ( const m of css.matchAll( /var\(\s*(--[\w-]+)\s*\)/g ) ) {
				if ( !declared.has( m[ 1 ] ) ) {
					unresolved.add( m[ 1 ] );
				}
			}
		} );
		expect( [ ...unresolved ].sort() ).toEqual( [] );
	} );

	it( "keeps every token in every palette", () => {
		const declarations = ( css ) => {
			const list = [];
			postcss.parse( css ).walkDecls( ( decl ) => list.push( decl.parent.selector + " " + decl.prop ) );
			return list;
		};
		for ( const key of paletteKeys ) {
			const output = new Set( declarations( read( "includes/" + viteManifest[ key ].file ) ).map( normalise ) );
			const lost = declarations( read( key ) ).map( normalise ).filter( ( decl ) => !output.has( decl ) );
			expect( lost, key ).toEqual( [] );
		}
	} );

	it( "matches the committed class manifest", () => {
		expect( buildClassManifest( root ) ).toEqual( classManifest );
	} );

	it( `stays under ${ GZIP_BUDGET / 1024 } KB gzipped`, () => {
		expect( gzipSync( built ).length ).toBeLessThan( GZIP_BUDGET );
	} );

} );
