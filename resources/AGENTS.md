# AGENTS.md: resources/

Extends the root [AGENTS.md](../AGENTS.md). Also read this before changing `vite.config.js`, `package.json` or `includes/boot/mode-boot.js`.

Front-end sources. Vite (`vite.config.js`) builds them into `includes/assets/` and `includes/vite-manifest.json`, and mixr resolves entries at request time. Commit the build output (`includes/assets/`, `includes/vite-manifest.json`, `includes/purge/login-classes.json`) whenever a change rebuilds it. Overview: `docs/contributing.md` ("Front-end assets").

## Entries

- Every entry is a `build.rollupOptions.input` in `vite.config.js`. Its manifest key is its source path, and handlers and the layout pass exactly that key to `mixr()` (an exact match, else `EntryNotFound`). `ManifestGuardTest` checks every key they can request.
- The manifest goes to `includes/vite-manifest.json`, not `.vite/`, because `box.json` ignores dot-folders and the published package would lose it.
- There is no global script. Each ColdBox action that needs JS gets `js/<action>-index.js`, queued by its handler.
- JS reads the class prefix through `js/components/prefix.js` (`<html data-theme-prefix>`, default `login`). No kit JavaScript ships. Set styles through the CSSOM (`el.style.width = ...`), never a `style=""` attribute, so a strict `style-src` keeps working.

## The kit

`viteBuildKits()` generates the Nocturne kit into gitignored `kits/nocturne/` on every build and dev start, with `prefix: "login"`, `tokenPrefix: "ntn"` and `include: ["css", "themes"]`. Keep `tokenPrefix`: without it the tokens become `--login-*` and the module CSS, the palettes and `AccentPalette` break. `@homestar9/nocturne-ui` is pinned exact. After a bump run `npm run build`, then `npm test`.

## PurgeCSS rules

PurgeCSS only reads text and keeps a class only when its full name appears in a scanned file. Every rule here fails quietly, as a page that just looks broken.

1. Write a prefixed class as `#p#-name` in CFML or `cls( "name" )` in JS. `build/loginClasses.mjs` rewrites both to `login-name` before matching, and fails the build on any other composition. Only `js/components/prefix.js` may compose a prefix.
2. Write runtime classes literally. Never safelist them.
3. Add runtime attributes to `DYNAMIC_ATTRIBUTES` in `loginClasses.mjs`. Without `data-theme`, every light-mode token block disappears.
4. `SAFELIST_STANDARD` (`:has`, `:not`, `:autofill`, `:-webkit-autofill`) is load-bearing. PurgeCSS drops those alternatives inside `:is()` and `:where()`, which deletes every button hover, the invalid-field state and the autofill reset.
5. Keep `variables: false` and `fontFace: false`. Palettes point `--ntn-check-mark` at a token nothing else reads. Keyframes are purged.
6. Scan templates and JS only (`CONTENT_GLOBS`). A scanned CSS or test file keeps every class it names.
7. Keep Vite's `css.transformer` on PostCSS. `lightningcss` skips PostCSS and silently turns PurgeCSS off.
8. `includes/purge/login-classes.json` is the class list for hosts that purge their own kit build. The build rewrites it.
9. `js/test/builtCss.test.js` is the guard (build first, then `npm test`). On any PurgeCSS upgrade, also empty `SAFELIST_STANDARD`, rebuild, and confirm the guard fails.

## Fonts

`standalone.scss` loads the kit's `nocturne.nofonts.css`. `scss/login/_fonts.scss` declares Inter (the `opsz` files, because the kit sets `font-optical-sizing: auto`) and JetBrains Mono from the `@fontsource-variable/*` devDependencies. Both are SIL OFL 1.1; their notices ship in `THIRD-PARTY-NOTICES.md`.

- Sass resolves `url()` against the ENTRY file, so `_fonts.scss` paths read `../../node_modules/...`. One `../` too many shows only as a build warning and a runtime 404.
- `experimental.renderBuiltUrl` returns `{ relative: true }` for `hostType === "css"` only. CSS needs relative URLs to work under a module root. JS URLs keep their shape because mixr builds those from the manifest.

## Boot script

`includes/boot/mode-boot.js` is hand-written ES5, committed, and outside the Vite output. `js/test/modeBoot.test.js` runs its real text across the full mode matrix and checks that it is ES5. Keep its logic in step with CaffeineCMS's boot script.

## Third-party code

A new bundled library, font or icon needs an entry in `THIRD-PARTY-NOTICES.md` in the same change. The build strips license comments from the minified JS, so that file is the only notice that ships.

## npm

- `npm ci` works on npm 9 to 11. Anything that rewrites the lockfile (`npm install`, `npm audit fix`) needs npm 11 (`npx npm@11 install`); older npm crashes on Vitest 4's optional peers.
- Playwright uses the installed Edge (`channel: "msedge"`). Never run `playwright install`. Its specs live in `test-harness/browser/`, outside `resources/js`, so Vitest does not collect them and PurgeCSS does not scan them.
