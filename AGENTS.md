# AGENTS.md

Guidance for AI coding agents working in this repository. Update it when a cross-cutting rule changes.

Keep this file under 200 lines. A rule that matters in one directory belongs in that directory's `AGENTS.md`. Anything a host developer needs belongs in `README.md` or `docs/`. State the rule and, at most, one line of why. Leave the history to `CHANGELOG.md` and git.

## What this is

cbLogin is an MIT-licensed ColdBox module (CFML) that gives a host app its login screens. cbAuth verifies credentials. This module ships everything around that check: the login UI, password reset, emails, audit logging, IP throttling, and optional remember-me, human verification and two-factor steps.

The host plugs in through small interfaces. The module ships no storage, no audit backend and no providers of its own.

## Issue Tracking

Jira: https://angrysam.atlassian.net | Project: cbLogin | Use Atlassian MCP.

For ticket-related work:

- Read the description, acceptance criteria, and relevant comments before acting.
- Move to "In Progress" when implementation starts.
- Prefix related commits with the issue key. (e.g., `ISSUE-XX: Summary`).
- When implementation and validation are complete, add one review comment briefly summarizing changes, results, remaining issues, and commit hashes; move to "Waiting" status.
- Move to "Done" only after explicit user acceptance.
- It is okay to work on on related tickets on a single branch.

## Two names, on purpose

| Uses `cblogin` | Stays `login` |
| --- | --- |
| Module name, ForgeBox slug, cfmapping, `moduleSettings.cblogin` | The URL entry point `/login` and its routes |
| WireBox namespace: `LoginService@cblogin` | Class names: `LoginService`, `ILoginUser`, `LoginSecurity` |
| Interface paths: `cblogin.interfaces.ILoginUser` | Exception types: `login.MissingAuditService`, `login.InvalidLinkBaseUrl`, `login.UnknownViewConfigKey` |
| Module events: `cblogin:main.index` | CSS class prefix `login-`, the kit build prefix, `data-login-*` attributes |
| mixr scope: `mixr( moduleName = "cblogin" )` | Interception point names (`onLoginAttempt`, ...), `includes/purge/login-classes.json` |

Both columns are correct. Leave the right-hand column alone when you see it.

## Architecture map

```
ModuleConfig.cfc            settings (settingDefaults), WireBox bindings, interception points
config/Router.cfc           /login, /login/reset, /login/update, /login/two-factor (+ /send, /finish, /setup), /login/device (+ /send), /login/passkey, /login/sso, /logout
handlers/                   BaseHandler, Main, Reset, Update, TwoFactor, TwoFactorSetup, DeviceChecks, Passkeys, Sso, Logout, Errors, Widgets
interceptors/LoginSecurity  the only interceptor: remember-me recall, throttling, audit writes
interfaces/                 ILoginUser, ILoginAuditService, IHumanVerifier, ILoginThemeProvider, ITwoFactorProvider, ITwoFactorEnrolment, ITwoFactorEnrolmentSteps, IPasskeyProvider, ISsoProvider, IDeviceStore
models/LoginService.cfc     the orchestrator; every handler delegates here
models/DeviceVerification.cfc  device verification: known-device cookie, codes, the IDeviceStore, send cap
models/PendingLogins.cfc    session state between first step and login: pending login, set-up step, device code, SSO, passkey challenges
models/LoginTheme.cfc       styling.* and the theme provider -> prc.theme (colour mode, palette, accent, prefix)
models/SecurityHeaders.cfc  securityHeaders.* -> validated response headers, and sending them
models/AccentPalette.cfc    styling.accent -> the kit's accent ramp
models/testing/             mock verifier, theme, two-factor, passkey and SSO providers, device store (specs only)
views/                      one folder per handler, one file per action, plus emails/ and shared/
layouts/Main.cfm            the layout for every login page; prints prc.theme, decides nothing
udf/                        parseRelocation, warnOnce (included by the models) and other helpers
includes/                   BUILT output (assets, vite-manifest.json, purge/) and boot/mode-boot.js
resources/                  Vite sources: scss/, js/, build/; kits/ is generated and gitignored
test-harness/               a full ColdBox app that exists only to exercise the module
docs/                       configuration.md (host settings), contributing.md (dev workflow)
```

## Read before you edit

Each directory file holds the rules for that directory. Claude Code loads one when it reads a file there. Other agents should open it first.

| Before you touch | Read |
| --- | --- |
| `models/` (redirect targets, email links, security headers, client IP, theme resolution, two-factor, pending state, leaf models) | `models/AGENTS.md` |
| `handlers/`, `interceptors/`, `config/Router.cfc` (verbs, announcements, throttling, the code page) | `handlers/AGENTS.md` |
| `views/` (kit markup, the `p` prefix, overrides, view keys) | `views/AGENTS.md` |
| `layouts/` (what the layout may do, head order) | `layouts/AGENTS.md` |
| `resources/`, `vite.config.js`, `package.json`, `includes/boot/` (Vite, PurgeCSS, kit, fonts, JS) | `resources/AGENTS.md` |
| `test-harness/` (harness startup, browser tests) | `test-harness/AGENTS.md` |
| `test-harness/tests/` (writing TestBox specs) | `test-harness/tests/AGENTS.md` |
| A setting, its default, or host-facing behavior | `docs/configuration.md` |
| Request flow, release steps, dev setup | `docs/contributing.md` |

## Host contract

A host MUST provide:

- A `cbauth.interfaces.IUserService`, named in cbAuth's `userServiceClass`. The module reads it through `getAuth().getUserService()`. cbSecurity's equivalent works too.
- A User that implements `cblogin.interfaces.ILoginUser`. Its `canAuthenticate()` is the one gate applied to every way in, including remember-me recall.
- A `cblogin.interfaces.ILoginAuditService`, named in `settings.auditService`. There is no default. `LoginService.getAuditService()` throws `login.MissingAuditService` on the first login request, not at boot.

A host MAY set `security.humanVerifier`, `security.rotateSessionId`, `twoFactor.provider`, `twoFactor.enrolment.enabled`, `twoFactor.enrolment.event`, `deviceVerification.*` (an `IDeviceStore` is then required), `themeProvider`, `email.linkBaseUrl`, `views.*` and `styling.*`. `docs/configuration.md` documents each one, including the interception points and their data shapes. Changing a data shape is a breaking change.

Every host interface has a compliance spec in `test-harness/tests/specs/unit/interfaces/`. Hosts copy these, so a new interface ships with one.

## Hard rules

These apply everywhere in the repo.

1. **The module stays thin.** It ships no CSRF or origin check, no method guard, no Content-Security-Policy, no audit backend, no human verifier, no two-factor provider, no device store and no per-user attempt counters. Each was left out on purpose. (The one session counter is the device code's five tries; see `models/AGENTS.md`.) A verb or origin problem is fixed in the separate OriginGuard module, which hosts opt into.
2. **Dependency boundaries.** Runtime: cbauth, mixr, cbmailservices, cbvalidation, cbmessagebox, and optional rememberMe. Never add to the module's `box.json`:
   - `qb` or `cbsecurity`. Both are test-only and live in `test-harness/box.json`. A host on Quick already carries qb, and a second nested copy confuses WireBox.
   - OriginGuard. Hosts opt in.
   - cbpasskeys or any other passkey verifier. The host installs its own; the harness pins one for tests.
   - loginSso or any other SSO protocol code. It depends on cblogin, never the reverse.
   - Anything for two-factor codes (TOTP, SMS). That belongs to the host's provider. The one exception is drawing a QR code on the built-in set-up page: `qrcode-generator` is an npm devDependency bundled by Vite into `includes/assets/`, never a `box.json` dependency.
3. **Every state-changing action is POST-only**, and `config/Router.cfc` stays verb-agnostic with `valuePairTranslation( false )` on every route. The one exception is `Sso.callback`: the identity provider returns the browser with a GET, so the single-use, session-bound `state` guards it instead. Details in `handlers/AGENTS.md`.
4. **One home per decision.** Call these; never re-implement the logic at the call site:

   | Decision | Home |
   | --- | --- |
   | Where a redirect may go | `LoginService.resolveRedirectTarget()` |
   | Any link placed in an email | `LoginService.buildEmailLink()` |
   | The client IP | `LoginService.getIpAddress()` |
   | Response security headers | `LoginService.resolveSecurityHeaders()` |
   | Theme, colour mode, class prefix | `LoginService.resolveTheme()` |
   | Layout setup for any page | `LoginService.applyLayout()` |
   | Finishing any login (password, recall, 2FA, device code, passkey, SSO) | `LoginService.completeLogin()` |
   | Giving the session a new id | `LoginService.rotateSessionId()` |
   | Ending all pending state (logout, every login) | `LoginService.clearPendingState()` |
   | Who a set-up page acts for during a pending login | `LoginService.getPendingEnrolment()` |
   | Which set-up page is in use (host, built-in, none) | `LoginService.getTwoFactorEnrolmentPage()` |
   | The human check | `BaseHandler.verifyHumanOrFail()` |
   | Whether this browser is a known device | `DeviceVerification.isKnownDevice()` |
   | Revoking known devices | `LoginService.revokeKnownDevices()` |

5. **The module serves all of its own assets.** No CDN tag, no third-party URL, no inline `<script>`. Hosts rely on the login pages working under `default-src 'self'`.
6. **Write a prefixed CSS class in full**: `#p#-name` in CFML, `cls( "name" )` in JS. PurgeCSS reads text, so a class built from a variable is deleted from the shipped CSS. The build fails on other forms.
7. **Failure direction is deliberate.** A broken theme provider or remember-me service is logged and skipped, so nobody is locked out. A broken two-factor provider refuses the login, because skipping it would silently turn 2FA off. Device verification lets the user in when the code email fails, asks for a code when the store fails, and refuses past the per-user send cap (details in `models/AGENTS.md`). A session id that cannot be rotated is logged and the login goes on.
8. **Everything except success is a failed attempt.** Only a successful login, password update, remember-me recall and logout count as successes. Everything else counts toward the IP throttle, including every password reset request.
9. **Never reveal whether an account exists**, and never put a reset key, a reset link, a device code or a known-device token in interception data or logs.
10. **Use PRC for internal data and RC only for user input.** Validate every value read from RC.
11. **Do not run `box run-script format` or `cfformat`.** The maintainer formats the code.

## Engines

Supported: Adobe 2023 (baseline), Lucee 6, BoxLang 1. Code must behave the same on all three.

- Adobe passes arrays by value. A helper that fills a collection takes it inside a struct.
- Use `struct.keyExists( "k" )`, not the Elvis operator, for struct access.
- BoxLang enforces declared types. Declare `any` for a Java object (`pathFromUrl( required any parsedUrl )` is the pattern) and for a component with no resolvable path (`RequestContext`, `User`).
- Decide by the shape of a string before calling `isValid( "url", ... )`. Engines disagree on scheme-less paths.
- Announce before `relocate()` and return after it. Engines differ on running `finally` after its abort.
- Exception types caught by name are bare (`twoFactorRequired`). CFML matches dotted types from the left.
- Never name a CFC method after a `java.lang.Object` method (`hashCode`, `equals`, `toString`). Adobe calls the CFC's version from Java, and WireBox fails to build it.

## Commands

All CFML commands run through CommandBox (`box`). All engines share one port, so run one server at a time (`box server list`).

```bash
box run-script install:dependencies   # module + harness dependencies
box run-script start:2023             # also start:lucee6, start:boxlang; stop:/logs:/forget: match
box run-script test:engines           # full suite on every engine in release.json (slow, stops servers)
box release check                     # find problems that would stop a release

npm ci                                # use `npx npm@11 install` for anything that rewrites the lockfile
npm run dev                           # Vite with HMR
npm run build                         # production build + PurgeCSS; commit the changed includes/ output
npm test                              # Vitest; run after a build
npm run test:browser                  # Playwright; needs a running harness and a fresh build
```

TestBox runs in the browser against a started server (the port is in `box.json` under `testbox.runner`):

```
/tests/runner.cfm?reporter=text
/tests/runner.cfm?bundles=tests.specs.unit.LoginServiceTest
/tests/runner.cfm?directory=tests.specs.integration
```

After editing a singleton such as `LoginService`, hit `?fwreinit=1` before trusting an integration result.

## Code style

- Every method, public or private, has a javadoc block with an `@param` line per argument.
- Inject with `property name="x" inject`, not `getInstance()`.
- New handlers are plural nouns. `Sso` is the exception: there is no plural of a way in.
- A new route calls `valuePairTranslation( false )`. Request values arrive by query string or form field.
- A code comment states the rule and its reason next to the code it governs. That is the first home for a tripwire.

## Documentation and tone

- `README.md` is the beginner adoption guide. `docs/` holds configuration, security and contributor detail. Update them in the same change as the behavior, and add a note under `## [Unreleased]` in `CHANGELOG.md`.
- Write docs, comments and explanations in plain English for a developer new to the codebase. Short sentences. Explain non-obvious framework behavior briefly. Avoid em dashes in docs.
- Live framework docs are available through the MCP servers in `.mcp.json` (ColdBox, WireBox, TestBox, cbAuth, cbValidation, cbSecurity and others). Query them instead of guessing an API.
