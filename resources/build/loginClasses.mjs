// loginClasses.mjs: how the build finds the CSS classes the login screens use.
//
// PurgeCSS removes every CSS rule whose class never appears in the files it scans.
// It only reads text. It never runs CFML or JavaScript, so it cannot know that the
// view markup `#p#-card` becomes `login-card` at request time. This file closes that
// gap without changing a single template:
//
//   1. resolveClasses() rewrites the ONE allowed way of writing a prefixed class into
//      the class the standalone build ships: `#p#-card` (CFML) and `cls("card")` (JS)
//      both become `login-card`. The rewrite happens in memory, on the text PurgeCSS
//      reads.
//   2. findViolations() fails the build when a template composes a prefixed class any
//      other way (`#p#-alert--#tone#`, `p & "-x"`, `${prefix}-x`, `prefix + "-x"`).
//      PurgeCSS could not see the finished class, so it would strip its CSS and the
//      page would break quietly. Making those forms a build error means a class the
//      purge cannot see cannot be written.
//
// The one file allowed to compose a prefix is resources/js/components/prefix.js,
// which implements cls(). Every other file calls cls("literal").
//
// Used by vite.config.js (PurgeCSS content and extractors, plus the build check) and
// by the Vitest guards in resources/js/test/. Build-time only: box.json ignores
// /resources/, so none of this ships.

import fs from "node:fs";
import path from "node:path";
import postcss from "postcss";
import * as sass from "sass";

/** The class prefix the standalone kit build uses (vite.config.js viteBuildKits). */
export const STANDALONE_PREFIX = "login";

/**
 * Attributes JavaScript or the boot script set at runtime. PurgeCSS keeps selectors on
 * these names for every value (its `dynamicAttributes` option), including the
 * light-mode `[data-theme="light"]` token blocks. Shipped in the class manifest too.
 */
export const DYNAMIC_ATTRIBUTES = [
	"data-theme",
	"data-invalid",
	"aria-invalid",
	"aria-pressed",
	"aria-expanded",
	"aria-disabled",
	"data-loading",
	"hidden",
	"disabled"
];

/**
 * PurgeCSS (7 and 8) always drops `:has()` and `:not()` alternatives inside `:is()` /
 * `:where()`, even with dynamicAttributes. Without this the kit's button hover rules
 * and the field's invalid state disappear. It also drops `:autofill` / `:-webkit-autofill`
 * inside `:is()` (kit 1.20.0, NTN-60): without those two, Chrome's autofill colour paints a
 * small box inside the field again. Exact strings, for `safelist.standard`.
 */
export const SAFELIST_STANDARD = [ ":has", ":not", ":autofill", ":-webkit-autofill" ];

/** The generated, unpurged kit stylesheet the standalone bundle starts from. */
export const KIT_CSS = "resources/kits/nocturne/nocturne.nofonts.css";

/** The class manifest a host's own PurgeCSS build can read. Committed and shipped. */
export const CLASS_MANIFEST = "includes/purge/login-classes.json";

/**
 * The files PurgeCSS reads to learn which classes are used. Never add CSS (the kit
 * output, built assets) or tests here: every class named in a scanned file is kept,
 * so scanning a stylesheet keeps all of it.
 */
export const CONTENT_GLOBS = [
	"layouts/**/*.cfm",
	"views/**/*.cfm",
	"resources/js/**/*.js",
	"includes/boot/**/*.js"
];

/** The single file allowed to compose a prefixed class (it implements cls()). */
export const PREFIX_FILE = "resources/js/components/prefix.js";

const CFML_COMMENT = /<!---[\s\S]*?--->/g;
const JS_BLOCK_COMMENT = /\/\*[\s\S]*?\*\//g;
const JS_LINE_COMMENT = /^\s*\/\/.*$/gm;
const CFML_PREFIX = /#p#-/g;
const JS_CLS_CALL = /\bcls\(\s*(["'])([A-Za-z0-9_-]+)\1\s*\)/g;
const CLASS_TOKEN = /[A-Za-z0-9_-]+/g;

/**
 * Ways of composing a prefixed class that PurgeCSS cannot see. Each entry is checked
 * against comment-free source text.
 */
const CFML_RULES = [
	{ pattern: /#p#-[A-Za-z0-9_-]*#/, reason: "a variable suffix after #p#- (write the full class in each branch instead)" },
	{ pattern: /\bp\s*&\s*["']-/, reason: "string concatenation onto p (write #p#-name instead)" },
	{ pattern: /#[^#\r\n]*prefix[^#\r\n]*#-/i, reason: "a prefix expression other than #p#- (set <cfset p = prc.theme.prefix> and write #p#-name)" },
	{ pattern: /\bprefix\s*&\s*["']-/i, reason: "string concatenation onto the prefix (write #p#-name instead)" }
];

const JS_RULES = [
	{ pattern: /\$\{[^}]*\}-/, reason: "a template string ending in }- (call cls(\"name\") instead)" },
	{ pattern: /\+\s*["']-/, reason: "string concatenation with \"-\" (call cls(\"name\") instead)" }
];

/**
 * Lists every content file PurgeCSS should scan, as forward-slash paths relative to
 * the repo root. Test files are left out: a class named only in a test is not used.
 *
 * @param {string} [root] Repo root. Defaults to the current working directory.
 * @returns {string[]} Sorted relative paths.
 */
export function contentFiles( root = process.cwd() ) {
	const files = new Set();
	for ( const pattern of CONTENT_GLOBS ) {
		for ( const file of fs.globSync( pattern, { cwd: root } ) ) {
			const relative = file.split( path.sep ).join( "/" );
			if ( /\.test\.js$/.test( relative ) || relative.startsWith( "resources/js/test/" ) ) {
				continue;
			}
			files.add( relative );
		}
	}
	return [ ...files ].sort();
}

/**
 * Rewrites the scannable class forms into finished class names: `#p#-x` and
 * `cls("x")` both become `<prefix>-x`. CFML comments are removed first, so a comment
 * that mentions a class does not keep its CSS.
 *
 * @param {string} content Source text of a .cfm or .js file.
 * @param {string} [prefix] Class prefix to resolve to. Defaults to the standalone prefix.
 * @returns {string} The rewritten text.
 */
export function resolveClasses( content, prefix = STANDALONE_PREFIX ) {
	return content
		.replace( CFML_COMMENT, " " )
		.replace( CFML_PREFIX, `${ prefix }-` )
		.replace( JS_CLS_CALL, ( match, quote, name ) => ` ${ prefix }-${ name } ` );
}

/**
 * PurgeCSS extractor for .cfm and .js content: resolves the prefix, then returns
 * every word-like token as a candidate class name.
 *
 * @param {string} content Source text handed over by PurgeCSS.
 * @returns {string[]} Candidate selectors.
 */
export function extractClasses( content ) {
	return resolveClasses( content ).match( CLASS_TOKEN ) || [];
}

/**
 * Removes comments so the build check only judges code. CFML comments go for .cfm
 * files; block comments and whole-line `//` comments go for .js files.
 *
 * @param {string} content Source text.
 * @param {string} file Relative path, used to pick the comment syntax.
 * @returns {string} The text with comments blanked out (line numbers are kept).
 */
function stripComments( content, file ) {
	const blank = ( match ) => match.replace( /[^\r\n]/g, " " );
	if ( file.endsWith( ".cfm" ) ) {
		return content.replace( CFML_COMMENT, blank );
	}
	return content.replace( JS_BLOCK_COMMENT, blank ).replace( JS_LINE_COMMENT, blank );
}

/**
 * Finds every place a file composes a prefixed class in a way PurgeCSS cannot see.
 *
 * @param {string} content Source text.
 * @param {string} file Relative path (decides CFML or JS rules; PREFIX_FILE is exempt).
 * @returns {{ file: string, line: number, text: string, reason: string }[]} One entry per offending line and rule.
 */
export function findViolations( content, file ) {
	if ( file === PREFIX_FILE ) {
		return [];
	}
	const rules = file.endsWith( ".cfm" ) ? CFML_RULES : JS_RULES;
	const lines = stripComments( content, file ).split( /\r?\n/ );
	const found = [];
	lines.forEach( ( text, index ) => {
		for ( const rule of rules ) {
			if ( rule.pattern.test( text ) ) {
				found.push( { file, line: index + 1, text: text.trim(), reason: rule.reason } );
			}
		}
	} );
	return found;
}

/**
 * Runs findViolations() over every content file and throws one error listing them
 * all. Called by the Vite build before CSS is processed.
 *
 * @param {string} [root] Repo root. Defaults to the current working directory.
 * @returns {void}
 */
export function assertScannableClasses( root = process.cwd() ) {
	const found = contentFiles( root ).flatMap( ( file ) =>
		findViolations( fs.readFileSync( path.resolve( root, file ), "utf8" ), file )
	);
	if ( found.length ) {
		const list = found.map( ( v ) => `  ${ v.file }:${ v.line }  ${ v.reason }\n      ${ v.text }` ).join( "\n" );
		throw new Error(
			"login: these lines build a prefixed CSS class that PurgeCSS cannot see, so its styles "
			+ "would be removed from the build. Write #p#-name in CFML or cls(\"name\") in JS.\n" + list
		);
	}
}

/**
 * Every class name used in a stylesheet's selectors (keyframe stops ignored).
 *
 * @param {string} css Stylesheet text.
 * @returns {Set<string>} Class names without the leading dot.
 */
export function classesInCss( css ) {
	const names = new Set();
	postcss.parse( css ).walkRules( ( rule ) => {
		if ( rule.parent && rule.parent.type === "atrule" && /keyframes$/i.test( rule.parent.name ) ) {
			return;
		}
		for ( const match of rule.selector.matchAll( /\.(-?[_a-zA-Z][\w-]*)/g ) ) {
			names.add( match[ 1 ] );
		}
	} );
	return names;
}

/**
 * Every candidate class token the templates and scripts use, after the prefix rewrite.
 *
 * @param {string} [root] Repo root. Defaults to the current working directory.
 * @returns {Set<string>} Tokens PurgeCSS will match against.
 */
export function contentTokens( root = process.cwd() ) {
	return new Set(
		contentFiles( root ).flatMap( ( file ) => extractClasses( fs.readFileSync( path.resolve( root, file ), "utf8" ) ) )
	);
}

/**
 * The class manifest: which kit and module classes the login screens use, plus the
 * runtime attributes and safelist the purge needs. A host that purges its OWN copy of
 * the kit (under its own prefix) feeds `kitClasses` to its PurgeCSS content so the
 * login screens keep their styles. Worked out from the source, not from the built CSS,
 * so the post-build test (resources/js/test/builtCss.test.js) can hold the two against
 * each other.
 *
 * Requires the kit to be generated first (vite.config.js viteBuildKits).
 *
 * @param {string} [root] Repo root. Defaults to the current working directory.
 * @returns {object} The manifest.
 */
export function buildClassManifest( root = process.cwd() ) {
	const tokens = contentTokens( root );
	const pfx = STANDALONE_PREFIX + "-";
	const moduleNames = classesInCss( sass.compile( path.resolve( root, "resources/scss/login.scss" ) ).css );
	const kitNames = classesInCss( fs.readFileSync( path.resolve( root, KIT_CSS ), "utf8" ) );
	const kitPackage = JSON.parse( fs.readFileSync( path.resolve( root, "node_modules/@homestar9/nocturne-ui/package.json" ), "utf8" ) );

	return {
		kit: `${ kitPackage.name }@${ kitPackage.version }`,
		prefix: STANDALONE_PREFIX,
		kitClasses: [ ...kitNames ]
			.filter( ( name ) => name.startsWith( pfx ) && tokens.has( name ) && !moduleNames.has( name ) )
			.map( ( name ) => name.slice( pfx.length ) )
			.sort(),
		moduleClasses: [ ...moduleNames ].filter( ( name ) => tokens.has( name ) ).sort(),
		attributes: [ ...DYNAMIC_ATTRIBUTES ],
		safelist: [ ...SAFELIST_STANDARD ]
	};
}

/**
 * Writes the class manifest to includes/purge/login-classes.json.
 *
 * @param {string} [root] Repo root. Defaults to the current working directory.
 * @returns {void}
 */
export function writeClassManifest( root = process.cwd() ) {
	const file = path.resolve( root, CLASS_MANIFEST );
	fs.mkdirSync( path.dirname( file ), { recursive: true } );
	fs.writeFileSync( file, JSON.stringify( buildClassManifest( root ), null, "\t" ) + "\n" );
}
