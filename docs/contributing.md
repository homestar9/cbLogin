# Contributing and development

This guide is for developers changing the login module itself. Application
developers installing or configuring the module should start with the
[main README](../README.md).

## Architecture

Login is a thin workflow layer over cbAuth. cbAuth verifies credentials. The
login module supplies the screens and related behavior around that check.

```text
ModuleConfig.cfc           Settings, bindings, dependencies, and interception points
config/Router.cfc          Module routes
handlers/                  Login, reset, update, logout, error, and widget handlers
interceptors/              Auditing, throttling, human checks, and remember-me recall
interfaces/                Host contracts for users, auditing, and verification
models/LoginService.cfc    Main workflow and integration service
views/                     Page, partial, shared, error, and email views
layouts/                   Login and email layouts
resources/                 Vite source assets (Sass, JavaScript, build helpers)
includes/                  Published assets, manifest, boot script, email helpers, purge list
test-harness/              Standalone ColdBox application and TestBox suite
test-harness/migrations/   CFMigrations definitions for the harness audit tables
```

Handlers validate request input, delegate application work to
`LoginService@cblogin`, and announce module interception points. The host owns
the User and cbAuth user service.

## Runtime dependencies

| Dependency | Role |
| --- | --- |
| `cbauth` | Credential verification, session login, and user-service access |
| `cbmailservices` | Password reset and change-confirmation emails |
| `cbvalidation` | Form validation |
| `cbmessagebox` | Flash messages |
| `mixr` | Vite asset lookup and rendering |
| `rememberMe` | Optional persistent login support |
| `@homestar9/nocturne-ui` | Build-time only (npm). The UI kit compiled into the login stylesheet. Bootstrap is no longer used |
| `qb` | Test-only. The harness audit service and spec assertions use it |
| `cbsecurity` | Test-only integration and interface coverage |
| OriginGuard | Recommended host-installed request protection, not a declared dependency |

Do not add cbSecurity or OriginGuard as hard dependencies without an explicit
architecture decision. Hosts opt into them.

## Request flow

### Login

1. The security interception point checks the client IP and challenge state.
2. The handler resolves a safe return target.
3. On POST, cbValidation checks the username and password.
4. Past the challenge threshold, `BaseHandler.verifyHumanOrFail()` calls the
   human verifier. It is not a cbValidation rule on purpose: cbValidation skips
   a `udf` rule when the field is empty, and no challenge widget posts a field
   with the module's name, so as a rule the verifier never ran.
5. cbAuth verifies credentials through the host user service.
6. The returned User's `canAuthenticate()` applies host account rules.
7. The handler announces `onLoginAttempt`. Every outcome except a successful
   login is recorded as a failure, including a validation failure.
8. The default security interceptor writes the audit record.
9. A successful attempt redirects to the resolved target.

### Password reset

1. The visitor submits an email address. Past the challenge threshold, the
   human verifier runs first.
2. The host user service looks it up through `retrieveUserByUsername()`.
3. The User creates and persists an expiring reset key.
4. The module emails a link to `login.update.`, built by
   `LoginService.buildEmailLink()` from `email.linkBaseUrl` when it is set.
5. The handler announces `onPasswordResetAttempt` with `success: false`,
   whatever happened, so reset requests count toward IP throttling.
6. The update action validates the email and key.
7. The User hashes and persists the new password and invalidates the key.
8. The module sends a best-effort password-changed confirmation email.

Unknown email addresses receive the same public response as known addresses.
Do not change this behavior in a way that reveals whether an account exists.

## Routing rules

Module routes deliberately call `valuePairTranslation( false )`. Request
values must arrive through the query string or form body.

Do not add convention-style value pairs such as:

```text
/login/update/emailAddress/user@example.com/key/abc123/
```

Do not add verb-aware routes. Routing happens before interceptors can remove a
forged `_method` value. State-changing handlers must keep their POST checks,
and logout must keep `this.allowedMethods = { index : "POST" }`.

Origin and method-spoof protection belong to OriginGuard. Do not reintroduce a
second request guard in this module.

## Remember-me timing

Remember-me recall listens at `onRequestCapture`. Keep it there.

Host security firewalls commonly run at `preProcess`. Moving recall back to
`preProcess` makes the firewall see a remembered visitor as logged out, redirect
them to `/login/`, and only then restore the user. The result is an unnecessary
login-page bounce.

## Audit and client IP

`LoginService.getIpAddress()` is the single source for client IP resolution.
Both throttling and audit writes use it so they cannot disagree.

Forwarded IP headers are trusted only when `security.trustUpstream` is true.
The default is false because a direct client can forge those headers. The
decision itself lives in the pure `LoginService.resolveClientIp()`, which reads
`security.upstreamIpHeader` (default `X-Forwarded-For`) and takes the
RIGHTMOST entry. Proxies append the address they saw, so the leftmost entry is
whatever the client sent. Do not switch it back to the first entry.

The module ships no audit backend. Hosts implement
`cblogin.interfaces.ILoginAuditService` and name it in `settings.auditService`.
The test harness's qb-backed `QbLoginAuditService` (in `test-harness/models/`)
is the reference implementation, and the readme publishes the same code for
hosts to copy.

## Front-end assets

Vite builds the module's JavaScript and Sass. Mixr resolves the generated
manifest entries at runtime.

```text
resources/js/main-index.js        Login action script
resources/js/reset-index.js       Reset request action script
resources/js/update-index.js      Password update action script
resources/js/components/          Shared behavior (form validation, panel swap, password toggle)
resources/js/test/                Vitest specs
resources/scss/standalone.scss    Entry: the kit, the fonts, then the module blocks
resources/scss/login.scss         Entry: the module blocks only (used under a theme provider)
resources/scss/login/             The module blocks (login-shell, login-brand, ...)
resources/kits/nocturne/          The generated kit (gitignored, rebuilt by every build)
resources/build/loginClasses.mjs  Finds the classes the templates use, for PurgeCSS
includes/boot/mode-boot.js        Color-mode boot script (plain file, not a Vite entry)
includes/vite-manifest.json       Production manifest
includes/assets/                  Hashed production output
includes/purge/login-classes.json Class manifest for hosts that purge their own kit CSS
includes/hot                      Development-server marker, not published
```

The login pages use the [Nocturne UI kit](https://github.com/homestar9/nocturne-ui)
(`@homestar9/nocturne-ui`). The kit is not stored in the repository. Every
`npm run build` and `npm run dev` generates it into `resources/kits/nocturne/`
with the class prefix `login` and the token prefix `ntn`. Only the module's own
blocks live in `resources/scss/login/`. Read `resources/scss/README.md` before
changing any Sass.

Install Node dependencies and choose a mode:

```bash
npm ci
npm run dev
npm run build
npm test
```

`npm ci` installs exactly what `package-lock.json` lists, and it works on npm 9,
10 and 11. `npm run dev` starts Vite with hot module replacement.
`npm run build` creates the production bundle, removes unused kit CSS with
PurgeCSS (about 128 KB down to about 25 KB, or 6 KB gzipped), and rewrites the
class manifest.

To add, remove or upgrade a package, which rewrites the lockfile, use npm 11.
On npm 9 and 10, `npm install` crashes while resolving Vitest 4's optional
peers (`Cannot read properties of null (reading 'edgesOut')`):

```bash
npx npm@11 install
```

### Commit the build output

The built files ship with the module, so commit them whenever a change
rebuilds them:

- `includes/assets/`
- `includes/vite-manifest.json`
- `includes/purge/login-classes.json`

### Class names and PurgeCSS

PurgeCSS only reads text. It cannot run CFML or JavaScript, so it cannot know
that `#p#-card` becomes `login-card` at request time. The build handles this
with one rule: write a prefixed class in the one form it can see.

- In CFML, set `<cfset p = prc.theme.prefix>` and write `#p#-name`.
- In JavaScript, call `cls( "name" )` from `resources/js/components/prefix.js`.
- Never build a prefixed class from a variable, such as `#p#-alert--#tone#`.
  Write the full class in each branch instead.

The build fails, and lists the offending lines, when a template composes a
prefixed class in any other way. Module blocks are always named `login-*` and
must never reuse a kit block name.

### Tests

`npm test` runs Vitest in jsdom. It covers the boot script matrix, the PurgeCSS
extractor, component behavior (panel swap, password toggle, validator states)
and `builtCss.test.js`, which checks the purged CSS. That last spec reads the
build output, so run `npm run build` first.

`npm run test:browser` runs the browser smoke tests in `test-harness/browser/`
with Playwright. They check what a fake browser cannot:

- the layout at 320, 375 and 414 pixels wide, including a reCAPTCHA-sized widget
- the tab order and a visible focus ring at every stop
- the password toggle and the login/reset panel swap from the keyboard
- the password strength meter on the update page
- light and dark mode following the operating system
- the page under a strict `default-src 'self'` policy

They use the Microsoft Edge already installed on your machine, so Playwright
downloads no browsers. They need a running harness server and a fresh build:

```bash
box run-script start:2023
npm run build
npm run test:browser
```

Set `LOGIN_BASE_URL` to test another server. The update page needs a real
reset key, so the harness has a loopback-only helper,
`/main/browserResetKey`, that creates one (and `?clear=1` removes it).

### Add an action script

1. Create `resources/js/<action>-index.js`.
2. Add the source path to `build.rollupOptions.input` in `vite.config.js`.
3. Append the exact entry key from the handler:

   ```cfc
   prc.scripts.append( "resources/js/<action>-index.js" );
   ```

`prc.scripts` contains Vite entry keys, not resolved URLs. The login layout
passes each key to Mixr and renders the returned script and preload URLs.

All layout-side Mixr calls must include `moduleName = "cblogin"`. The public
`applyLayout()` seam allows a foreign module's event to use this layout, so an
unscoped Mixr call could look in the wrong module manifest.

Mixr already prefixes asset URLs with the module root. Do not prepend
`prc.root` to those URLs. `prc.root` is only for module-relative view includes.

The module serves all of its own assets (scripts, styles and fonts). Do not add
a CDN or other third-party URL to the layout. That keeps the login pages working
under `default-src 'self'`.

## Theme architecture

`LoginService.resolveTheme()` is the single source of truth for the color mode,
palette, accent and class prefix. It delegates to `models/LoginTheme.cfc`, where
the logic lives; the response security headers live in
`models/SecurityHeaders.cfc` the same way. `mergeProviderTheme()` validates what a theme
provider (`settings.themeProvider`, see `ILoginThemeProvider`) returns and lays
it over the standalone theme. A provider that fails is logged once and ignored.

`BaseHandler.aroundHandler()` calls `LoginService.applyLayout()`, which
publishes the resolved theme as `prc.theme`. Keep the layout as a consumer of
that data. Do not duplicate theme selection logic inside `layouts/Main.cfm`.

The layout loads these in `<head>`, and later items win:

1. The color-mode boot script
2. The kit and module stylesheet (or, under a provider, `login.scss` only)
3. The palette, when `styling.palette` is set
4. The inline accent ramp, when `styling.accent` is set
5. A provider's `headMarkup`
6. Host `additionalStylesheet`
7. Stylesheets queued in `prc.styles`
8. `onLoginLayoutHead` output
9. Human verifier head markup

## Development setup

Clone the repository into a folder named `cbLogin`. The test harness finds the
module by that folder name.

Copy `.env.example` to `.env` and fill it in:

- The `DB_*` values point at a Microsoft SQL Server database named `coollogin`.
  The harness migrations create its tables.
- `REMEMBER_ME_KEY` is a test-only encryption key. Make one in `box repl` with
  `generateSecretKey( "AES", 256 )`. The harness will not start without it.

Install the module and harness dependencies:

```bash
box run-script install:dependencies
```

Start one test engine. Adobe ColdFusion 2023 is the baseline engine:

```bash
box run-script start:2023
```

The other supported engines are Lucee 6 and BoxLang 1 (Lucee 5 was dropped in 3.0):

```bash
box run-script start:lucee6
box run-script start:boxlang
```

All engine configurations share a port, so only one should run at a time.
Inspect active servers with:

```bash
box server list
```

Open the active server:

```bash
box server open
```

Stop, inspect logs, or forget a server with the matching engine script:

```bash
box run-script stop:2023
box run-script logs:2023
box run-script forget:2023
```

## TestBox

After starting a server, run the complete browser suite:

```text
http://localhost:{port}/tests/runner.cfm
```

Plain-text output:

```text
http://localhost:{port}/tests/runner.cfm?reporter=text
```

Run one bundle or directory:

```text
http://localhost:{port}/tests/runner.cfm?bundles=tests.specs.unit.LoginServiceTest
http://localhost:{port}/tests/runner.cfm?directory=tests.specs.integration
```

The harness registers the module under development through its `moduleroot`
mapping. Do not replace that mapping with a copied module installation.

The harness also force-loads renderer helpers after programmatic module
registration. Removing that call makes layout-side `mixr()` helpers undefined.
This is a harness startup-order issue, not a production module requirement.

### Test portability

- Adobe CF passes arrays by value. Helpers that mutate collectors should carry
  them inside a struct, which is passed by reference across supported engines.
- Prefer `struct.keyExists( "name" )` to Elvis access for cross-engine struct
  compatibility.
- A spoofing spec written with TestBox `get()` or `post()` does not exercise
  ColdBox's real `_method` lookup because those helpers mock the HTTP method.

## Code style

- Give every public and private method a Javadoc block.
- Include an `@param` line for every method argument.
- Prefer injected properties to manual `wirebox.getInstance()` calls.
- Use PRC for internal request data and RC only for user input.
- Validate every value read from RC.
- Use plural nouns for new handlers.
- Do not run the repository format script automatically. The maintainer runs
  formatting manually.

Update the main README or the relevant `docs/` page whenever behavior,
configuration, extension contracts, or contributor workflows change.

## Build and release

Releases use the `commandbox-release` CommandBox module. Its settings are in
`release.json`. Install or update it once with
`box install commandbox-release --system`.

```bash
box release help               # every command, with examples
box release check              # find problems that would stop a release
box run-script test:engines    # run the suite on every engine in release.json
box release package            # build and check the zip without publishing
```

The project uses Gitflow. Write your notes under `## [Unreleased]` in
`CHANGELOG.md` as you work, because they become the release notes. Then, from
`develop`:

```bash
box release gitflow minor      # or patch, or major
```

That creates the release branch, changes the version, merges into `develop`
and `master`, and publishes.

The ForgeBox archive is built from the repository using `box.json` ignore
patterns. It includes runtime CFML, documentation, compiled assets, the Vite
manifest, the boot script, email helpers and the class list for hosts that purge.

It excludes development dependencies, tests, source assets, npm files, server
configurations, build tooling, workspace files, plans, and AI instruction
files. Clone the repository when development sources are needed.

