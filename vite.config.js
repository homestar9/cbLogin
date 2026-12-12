// vite.config.js — Front-end build for the public site.
//
// Replaces Laravel Mix. Outputs hashed assets into `includes/assets/` and a
// structured manifest at `includes/vite-manifest.json` consumed by the
// `mixr` ColdBox module. (The manifest is deliberately NOT under the default
// `includes/.vite/` dot-folder: box.json's `**/.*` ignore would strip it from
// the published package, leaving installed host apps with no manifest.)
//
// Dev:   `npm run dev`   — Vite serves modules from http://127.0.0.1:5173
// Prod:  `npm run build` — bundles JS/CSS and runs PurgeCSS via PostCSS.

import { defineConfig } from "vite";
import fullReload from "vite-plugin-full-reload";
import purgecss from "@fullhuman/postcss-purgecss";
import fs from "node:fs";
import path from "node:path";
import {
	STANDALONE_PREFIX,
	DYNAMIC_ATTRIBUTES,
	SAFELIST_STANDARD,
	contentFiles,
	extractClasses,
	assertScannableClasses,
	writeClassManifest
} from "./resources/build/loginClasses.mjs";

const HOT_FILE = path.resolve( process.cwd(), "includes/hot" );
const NODE_MODULES = path.resolve( process.cwd(), "node_modules" );
const KIT_DIR = path.resolve( process.cwd(), "resources/kits/nocturne" );

/**
 * Builds the Nocturne UI kit into gitignored `resources/kits/nocturne/` so the SCSS
 * entries can import it like any source file.
 *
 * The kit's source namespace is "ntn". `prefix` renames the markup vocabulary
 * (classes such as `login-card`, data-* hooks, and the state variables the markup
 * reads, such as `--login-progress`). `tokenPrefix: "ntn"` keeps the design tokens
 * as `--ntn-*`, which the module CSS, the palettes and AccentPalette all read.
 * Leaving tokenPrefix out would rename the tokens to `--login-*` too.
 *
 * Runs in configResolved, before Vite reads any entry, for both serve and build.
 * Only the CSS and palettes are built: the module ships none of the kit's JS.
 */
function viteBuildKits() {
	return {
		name: "login-vite-build-kits",
		apply: () => true,
		async configResolved() {
			const { build } = await import( "@homestar9/nocturne-ui/build" );
			await build( {
				prefix: STANDALONE_PREFIX,
				tokenPrefix: "ntn",
				outDir: KIT_DIR,
				include: [ "css", "themes" ]
			} );
		}
	};
}

/**
 * Nocturne's accent palettes: one Vite entry per file the kit ships in `themes/`, so
 * a palette added by a later kit release is built without touching this file. The
 * entries point at the copies viteBuildKits() writes. The manifest key of each is
 * `resources/kits/nocturne/themes/<name>.css`, and LoginService reads those keys to
 * learn which palette names are valid. Violet is the kit's built-in default and has
 * no file.
 *
 * @returns {Record<string, string>} Rollup inputs keyed by entry name.
 */
function nocturnePaletteEntries() {
	const source  = path.resolve( NODE_MODULES, "@homestar9/nocturne-ui/themes" );
	const entries = {};
	if ( !fs.existsSync( source ) ) {
		return entries;
	}
	for ( const file of fs.readdirSync( source ).sort() ) {
		const match = /^([a-z][a-z0-9-]*)\.css$/.exec( file );
		if ( match ) {
			entries[ `palette-${ match[ 1 ] }` ] = `resources/kits/nocturne/themes/${ file }`;
		}
	}
	return entries;
}

/**
 * Fails a production build when a template composes a prefixed class in a way
 * PurgeCSS cannot see (resources/build/loginClasses.mjs explains the rules).
 */
function viteScannableClasses() {
	return {
		name: "login-vite-scannable-classes",
		apply: "build",
		buildStart() {
			assertScannableClasses();
		}
	};
}

/**
 * Writes includes/purge/login-classes.json: the kit and module classes the login
 * screens use. Committed and shipped, so a host that purges its own kit build can
 * keep what the login screens need (docs/configuration.md). Runs after the kit is
 * generated, before any CSS is processed.
 */
function viteClassManifest() {
	return {
		name: "login-vite-class-manifest",
		apply: "build",
		buildStart() {
			writeClassManifest();
		}
	};
}

/**
 * Hot-file plugin (laravel-vite-plugin pattern). Writes `includes/hot`
 * containing the dev server URL when the dev server starts; removes it on
 * shutdown and at `buildStart` so a stale file can't poison a prod deploy.
 */
function viteHotFile() {
	const removeHot = () => {
		try { fs.unlinkSync( HOT_FILE ); } catch ( e ) { /* not present */ }
	};

	return {
		name: "login-vite-hot-file",
		apply: () => true,
		buildStart() {
			// Only meaningful for `vite build`; harmless during dev.
			removeHot();
		},
		configureServer( server ) {
			server.httpServer?.once( "listening", () => {
				const address = server.httpServer.address();
				const cfg     = server.config.server;
				const proto   = cfg.https ? "https" : "http";
				const host    = typeof address === "object" && address
					? ( address.address === "::" || address.address === "0.0.0.0"
						? "127.0.0.1"
						: address.address )
					: ( cfg.host || "127.0.0.1" );
				const port    = typeof address === "object" && address ? address.port : cfg.port;
				const origin  = cfg.origin || `${proto}://${host}:${port}`;

				fs.mkdirSync( path.dirname( HOT_FILE ), { recursive: true } );
				fs.writeFileSync( HOT_FILE, origin );
			} );

			const cleanup = () => { removeHot(); };
			process.on( "exit", cleanup );
			process.on( "SIGINT", () => { cleanup(); process.exit(); } );
			process.on( "SIGTERM", () => { cleanup(); process.exit(); } );
			process.on( "SIGHUP", () => { cleanup(); process.exit(); } );
		}
	};
}

/**
 * Clean build-owned subdirectories of `includes/` before each production
 * build. `emptyOutDir` is intentionally off because `includes/` mixes build
 * output with hand-authored assets (images/, helpers/, i18n/, favicon/,
 * sprites/), so we wipe only the folders Vite writes into.
 */
function viteCleanBuildOutput() {
	const targets = [
		path.resolve( process.cwd(), "includes/assets" ),
		path.resolve( process.cwd(), "includes/vite-manifest.json" ),
		// Transitional: clean up legacy output folders from older build systems
		// (the pre-Vite `js/` bundle dir and Vite's default `.vite/` dot-folder).
		// Safe to drop once no build has written these in a while.
		path.resolve( process.cwd(), "includes/.vite" ),
		path.resolve( process.cwd(), "includes/js" )
	];

	return {
		name: "login-vite-clean-build-output",
		apply: "build",
		buildStart() {
			for ( const dir of targets ) {
				fs.rmSync( dir, { recursive: true, force: true } );
			}
		}
	};
}

export default defineConfig( ( { mode } ) => {
	const isProd = mode === "production";

	return {
		base: "/",

		// Make asset URLs written INSIDE a built CSS file relative to that file.
		//
		// The @font-face rules in resources/scss/login/_fonts.scss point at woff2
		// files that Vite hashes into includes/assets/, right beside the compiled
		// CSS. With the default `base: "/"` Vite writes them as /assets/<file>,
		// which is an absolute path to the SITE root. That is wrong for a module:
		// login is mounted under a module root such as /modules/cblogin/, so the
		// browser would ask the host app for /assets/<file> and get a 404.
		//
		// Relative URLs resolve against the stylesheet's own location, so they
		// work wherever the module is mounted, with no help from the layout.
		//
		// This is scoped to hostType "css" on purpose. JavaScript URLs must keep
		// their current shape: mixr's Vite driver builds those from
		// includes/vite-manifest.json and prepends the module root itself
		// (prependModuleRoot). Changing them here would double up that prefix.
		experimental: {
			renderBuiltUrl( filename, { hostType } ) {
				if ( hostType === "css" ) {
					return { relative: true };
				}
				return { relative: false };
			}
		},

		// Project root is the workspace root so import paths read naturally.
		// `publicDir` disabled — `includes/` already holds non-build assets
		// (images, helpers, i18n) we don't want Vite copying.
		publicDir: false,

		build: {
			outDir: "includes",
			// CRITICAL: includes/ also holds images/, helpers/, i18n/.
			emptyOutDir: false,
			manifest: "vite-manifest.json", // → includes/vite-manifest.json (kept out of .vite/ so it survives packaging)
			assetsDir: "assets",
			rollupOptions: {
				input: {
					"main-index":   "resources/js/main-index.js",
					"reset-index":  "resources/js/reset-index.js",
					"update-index": "resources/js/update-index.js",
					"twofactorsetup-index": "resources/js/twofactorsetup-index.js",
					// The kit + module blocks (standalone), and the module blocks
					// alone (under a theme provider).
					"standalone":     "resources/scss/standalone.scss",
					"login":          "resources/scss/login.scss",
					...nocturnePaletteEntries()
				},
				// No Bootstrap or kit JavaScript ships. The panel swap that used
				// Bootstrap's Collapse is components/panelSwap.js, and the colour
				// mode is the plain includes/boot/mode-boot.js file.
				output: {
					// Split anything pulled from node_modules into a single
					// `vendor` chunk so first-party code can be re-deployed
					// without invalidating the (large, slow-changing) vendor
					// bundle's HTTP cache entry.
					manualChunks( id ) {
						// zxcvbn ships a large dictionary (~800 KB) and is only used —
						// lazily — by the password-update page. Give it its own named
						// chunk: since the sole edge into it is a dynamic import(), it
						// stays async (not pulled into the eagerly loaded `vendor` chunk
						// every page shares). Naming it keeps the file from being
						// auto-named after zxcvbn's internal `lib/main.js`.
						if ( /node_modules[\\/]zxcvbn[\\/]/.test( id ) ) return "zxcvbn";
						// The QR code library is only for the two-factor set-up page. Its own
						// chunk keeps it out of the `vendor` chunk every login page loads.
						if ( /node_modules[\\/]qrcode-generator[\\/]/.test( id ) ) return "qrcode";
						if ( id.includes( "node_modules" ) ) return "vendor";
					}
				}
			},
			// Surface mid-size CSS without warning noise.
			chunkSizeWarningLimit: 1000
		},

		css: {
			preprocessorOptions: {
                scss: {
                    // Hide deprecations triggered inside node_modules.
                    quietDeps: true
                }
            },
            // PurgeCSS keeps only the rules the login screens use. It reads text and never
            // runs CFML or JS, so every rule here follows from "it keeps a class only when
            // the finished name appears in a scanned file". AGENTS.md "PurgeCSS rules" has
            // the full list of tripwires.
            //
            // Never switch Vite's `css.transformer` to "lightningcss": that skips PostCSS,
            // which silently turns PurgeCSS off. (`build.cssMinify` is fine.)
            postcss: {
				plugins: isProd
					? [
						purgecss( {
							// Templates and JS only. The CSS being purged is the PostCSS input
							// Vite hands this plugin, and it must never be scanned as content too:
							// every class named in a scanned file is kept.
							content: contentFiles(),
							// `#p#-card` and `cls("card")` are resolved to `login-card` in memory
							// before matching. Extensions are matched with endsWith, so the dot
							// matters.
							extractors: [
								{ extractor: extractClasses, extensions: [ ".cfm", ".js" ] }
							],
							defaultExtractor: extractClasses,
							// Attributes that JS or the boot script set at runtime. Selectors on
							// these names are kept for every value, including the light-mode
							// `[data-theme="light"]` token blocks.
							dynamicAttributes: DYNAMIC_ATTRIBUTES,
							safelist: {
								// PurgeCSS (7 and 8) always drops `:has()` and `:not()` alternatives inside
								// `:is()` / `:where()`, even with dynamicAttributes. Without these the
								// kit's button hover rules and the field's invalid state disappear.
								standard: SAFELIST_STANDARD
							},
							// Tokens stay: palettes and the accent point --ntn-check-mark at
							// tokens nothing in this bundle reads, so purging them would break the
							// checkbox tick, and it would save only about 1 KB gzipped.
							variables: false,
							// Spinner and shimmer animation names appear literally in their rules.
							keyframes: true,
							// Fonts are named through var(--ntn-font-*), which PurgeCSS cannot
							// follow. An unused @font-face downloads nothing anyway.
							fontFace: false
						} )
					]
					: []
			}
		},

		server: {
			host: "127.0.0.1",
			port: 5172,
			strictPort: true,
			// `origin` makes Vite-generated URLs absolute so they resolve
			// across the CommandBox (:58803) and Vite (:5172) origins.
			origin: "http://127.0.0.1:5172",
			cors: true
		},

		plugins: [
			// Build the Nocturne kit and palettes into resources/kits/nocturne/
			// before any entry is read.
			viteBuildKits(),

			// Fail the build on a prefixed class PurgeCSS cannot see, then write
			// the class manifest for hosts that purge their own kit build.
			viteScannableClasses(),
			viteClassManifest(),

			// Clear stale build artifacts (assets/, vite-manifest.json,
			// legacy .vite/, critical/) before each `vite build`. No-op
			// during `vite dev`.
			viteCleanBuildOutput(),

			// Write `includes/hot` while the dev server is running so mixr's
			// ViteDriver can detect dev mode without env config.
			viteHotFile(),

			// Trigger a full browser reload when CFML view/layout files change
			// during `npm run dev`.
			fullReload( [
				"layouts/**/*.cfm",
				"views/**/*.cfm"
			] )
		].filter( Boolean )
	};
} );
