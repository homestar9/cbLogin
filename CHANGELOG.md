# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [5.0.0] - 2026-12-12

### Added

- **Device verification (LOGIN-12).** Set `deviceVerification.enabled = true`
  and name an `IDeviceStore` in `deviceVerification.store`. After a correct
  password, a user with no two-factor methods who signs in from a browser they
  have not used before is emailed a 6-digit code at `/login/device/`. The right
  code logs them in and sets a `HttpOnly; Secure; SameSite=Lax` known-device
  cookie for `rememberDays` (365), so the next sign-in from that browser needs
  the password only. Codes last `codeMinutes` (10), work once, allow five wrong
  tries, and are capped at `maxCodesPerHour` (5) per user through the store.
  Remember-me, passkeys and single sign-on are never asked. If the code email
  cannot be sent, the user is let in and an error is logged. A password reset
  revokes every known device; hosts call the new
  `LoginService.revokeKnownDevices( user )` from their own password-change
  screens. New interface `cblogin.interfaces.IDeviceStore` with
  `IDeviceStoreComplianceTest`, new interception point `onDeviceVerified`
  (`{ user, deviceId, ip }`), new view keys `views.deviceChecksIndex` and
  `views.emailDeviceCode`, and a missing store throws
  `login.MissingDeviceStore` on the first login request. It is a device check,
  not two-factor login, and is never called two-factor. See "Device
  verification" in `docs/configuration.md`.

### Changed

- **Pending login state has one home (LOGIN-10).** The pending login, the
  built-in set-up step, the device code, the single sign-on round trip and the
  open passkey challenges moved out of `LoginService` into a new internal model,
  `PendingLogins`. Nothing changes for hosts: every `LoginService` method keeps
  its name and behavior. The new `LoginService.clearPendingState()` ends the
  pending login and any single sign-on round trip in one call; the logout page
  and every finished login use it. Open passkey challenges are kept, as before.

- **Theme and security-header code has its own home (LOGIN-15).** The theme
  (colour mode, palette, accent, prefix and the theme provider) moved into a new
  internal model, `LoginTheme`, and the response security headers into
  `SecurityHeaders`. Every `LoginService` method keeps its name and behavior,
  including `applyLayout()`, `resolveTheme()`, `mergeProviderTheme()` and
  `resolveSecurityHeaders()`. One visible difference: their log lines now use
  those models' LogBox categories (`cblogin.models.LoginTheme` and
  `cblogin.models.SecurityHeaders`). If you filter LogBox on the `LoginService`
  category to see theme or header warnings, add these two.

- **Breaking: the password is checked once (LOGIN-13).** The module now checks
  the password itself, once, through your user service's
  `isValidCredentials()`. It no longer calls the `authenticate()` of the
  service named in `authenticationService`. If you replaced that service and
  put work in its `authenticate()` (lockout counting, rehashing), move it to
  `isValidCredentials()` or a `postAuthentication` listener. Before, the
  password was checked twice on every sign-in while a two-factor provider was
  set or device verification was on.
- The module announces cbAuth's `preAuthentication`, `onInvalidCredentials`
  and `postAuthentication` itself, with cbAuth's data. A user who owes a
  two-factor or device code now gets `preAuthentication` and
  `postAuthentication` when the password is posted (before: neither). A user
  refused by `canAuthenticate()` now gets `postAuthentication` but is never
  logged in, so `preLogin`, `postLogin`, `preLogout` and `postLogout` no longer
  fire for them. See "cbAuth events" in `docs/configuration.md`.
- Every login now ends in `LoginService.completeLogin()`, including a plain
  password and remember-me recall. A password login therefore also ends a
  half-finished single sign-on.
- `LoginService.authenticate()` takes an optional third argument,
  `context`, with `rememberMe` and `target`. `LoginService.updatePendingTwoFactor()`
  now changes only `methodId` and `sendFailed`.

### Fixed

- **A bad security-header setting is logged once (LOGIN-15).** An unknown
  `securityHeaders.frameOptions` or `referrerPolicy`, or a
  `contentSecurityPolicy` with a line break, was logged on every page view.
  It is now logged once per value until the next reinit. The headers that are
  sent do not change.
- The `mailService` setting is now honored. The module used
  `mailService@cbmailservices` whatever the setting said.
- The password-changed email encodes the user's display name.

### Security

- **New session id at login (LOGIN-14).** Every login, and every correct
  password that still owes a second step, gives the session a new id through
  `sessionRotate()`, so a session id planted before sign-in (session fixation)
  is left with an empty session. A rotation that fails is logged and never
  blocks a login. Adobe does not rotate J2EE (`jsessionid`) sessions; the
  module logs one error when the id does not change. New setting
  `security.rotateSessionId` (default `true`) for hosts that write their own
  session cookies. See "Session ids at login" in `docs/configuration.md`.


### Upgrading from 4.x

Most hosts need no code change. Check these four things before you deploy.

1. **Move work out of `authenticate()`.** The module no longer calls the
   `authenticate()` of the service named in `authenticationService`; it checks
   the password once through your user service's `isValidCredentials()`. If you
   replaced the authentication service and put work in its `authenticate()`
   (lockout counting, password rehashing, logging), move that work to
   `isValidCredentials()` or to a `postAuthentication` listener. Nothing fails
   if you skip this: the work just stops running.
2. **Review your cbAuth event listeners.** A user who still owes a two-factor
   or device code now gets `preAuthentication` and `postAuthentication` when
   the password is posted, before they are logged in. `postAuthentication`
   means "the password was right", not "logged in": listen to `postLogin` for
   that. A user refused by `canAuthenticate()` no longer triggers `preLogin`,
   `postLogin`, `preLogout` or `postLogout`. See "cbAuth events" in
   `docs/configuration.md`.
3. **Check your session events.** Every login now gives the session a new id.
   On Lucee and BoxLang that runs your `onSessionEnd()` for the old session at
   each login, and BoxLang also runs `onSessionStart()` for the new one. Make
   sure those handlers do not log the user out or clear data the login needs.
   On Adobe with J2EE sessions (`jsessionid`) the id cannot change, and the
   module logs one error at the first login: switch to ColdFusion sessions, or
   set `security.rotateSessionId = false` if you rotate the id yourself. See
   "Session ids at login" in `docs/configuration.md`.
4. **Update LogBox filters, if you have any.** Theme and security-header
   warnings now log under `cblogin.models.LoginTheme` and
   `cblogin.models.SecurityHeaders` instead of `cblogin.models.LoginService`.

If you call `LoginService.updatePendingTwoFactor()` yourself, it now changes
only `methodId` and `sendFailed`. Device verification is new and off by
default; turn it on when you are ready (see "Device verification" in
`docs/configuration.md`).

## [4.3.0] - 2026-12-11

### Added

- **A built-in two-factor set-up page (LOGIN-11).** Set
  `twoFactor.enrolment.enabled = true` and the module draws the set-up page of
  required set-up at login itself, at `/login/two-factor/setup/`, in the login
  layout and your theme: a method picker (recommended first), a phone number
  step, a QR code with the manual key, code entry with Resend, and the recovery
  codes with Copy, Download and an "I have saved these codes" check before
  Continue. Every screen says when the sign-in expires and offers "Use a
  different account". Your provider returns plain data through the new
  optional `cblogin.interfaces.ITwoFactorEnrolmentSteps`
  (`getEnrolmentMethods()`, `startEnrolment()`, `confirmEnrolment()`). The QR
  code is drawn in the browser by a bundled script (qrcode-generator, MIT), so
  no outside service sees the secret. New routes
  `/login/two-factor/setup/` (GET) and `/setup/start/`, `/setup/confirm/`,
  `/setup/resend/` (POST only), a new view key `views.twoFactorSetupIndex`, a
  new `ITwoFactorEnrolmentStepsComplianceTest`, and `MockTwoFactorProvider`
  support. See "Let the module draw the set-up page" in
  `docs/configuration.md`.

### Changed

- Required set-up at login is on when `twoFactor.enrolment.enabled` is true OR
  `twoFactor.enrolment.event` is set. A set `event` still wins and still sends
  users to your own page, so 4.2 hosts need no change. With `enabled` on, no
  `event`, and a provider without the step methods, set-up stays off and an
  error is logged when the app starts.
- Logging out, finishing, expiring or starting a new login also forgets the
  set-up step the built-in page was showing.

## [4.2.0] - 2026-12-11

### Added

- **Required two-factor set-up at login (LOGIN-9).** Set
  `twoFactor.enrolment.event` to your own set-up page and add the new
  `cblogin.interfaces.ITwoFactorEnrolment` to your two-factor provider. A user
  your provider says must set up 2FA first is held in the pending login: the
  code page asks for any proof code your provider lists (for example a code
  emailed to the account), then sends the user to your page in the login
  layout. Nobody is logged in until your page posts to the new route
  `/login/two-factor/finish/` (POST only) and your provider confirms set-up is
  done. New settings `twoFactor.enrolment.event` (empty = off) and
  `twoFactor.enrolment.pendingSeconds` (600, a fixed window). New
  `LoginService.getPendingEnrolment()` for your set-up page, a new
  `ITwoFactorEnrolmentComplianceTest`, and `MockTwoFactorProvider` support.
  See "Required set-up at login" in `docs/configuration.md`.
- `prc.scripts` in the login layout also takes `{ src, type: "module" }`, so a
  module that borrows the layout can load its own ES module bundle.

### Changed

- Logging out (`/login/logout/`) now also ends a login still waiting on a
  two-factor code or a single sign-on round trip, even when nobody is logged in.
- `LoginService.updatePendingTwoFactor()` only changes `methodId`,
  `sendFailed`, `target` and `rememberMe`. It ignored only `userId` and
  `expiresAt` before.

## [4.1.0] - 2026-12-09

### Added

- **Passkey sign-in (LOGIN-5).** Set `passkeys.provider` to a host component
  that implements the new `cblogin.interfaces.IPasskeyProvider`. The login page
  then shows a "Sign in with a passkey" button and offers passkeys in the
  username field's autofill. New routes `/login/passkey/options/` and
  `/login/passkey/` (both POST only), a new view key `views.mainPasskey`, a
  `MockPasskeyProvider` and an `IPasskeyProviderComplianceTest`. A refused
  passkey counts as a failed login attempt. A passkey sign-in never asks for a
  two-factor code, because the provider must require user verification. See
  "Passkeys" in `docs/configuration.md`.
- The test harness runs passkeys through the real
  [cbpasskeys](https://github.com/robertz/cbpasskeys) verifier (test-only,
  pinned exactly to 0.3.0), with the published adapter, a reference enrolment page at
  `/account/passkeys`, a `CbPasskeysProviderComplianceTest` with real
  signatures, and a browser round trip on a virtual authenticator.
- **Single sign-on (LOGIN-6).** Set `sso.provider` to a host component that
  implements the new `cblogin.interfaces.ISsoProvider`, such as the companion
  `loginSso` module's `SsoProvider@loginSso` ("Sign in with Google"). The login
  page then shows one "Sign in with ..." button per identity provider. New
  routes `/login/sso/start/` (POST only) and `/login/sso/callback/` (GET), new
  settings `sso.provider` and `sso.pendingSeconds`, a new view key
  `views.mainSso`, a `MockSsoProvider` and an `ISsoProviderComplianceTest`. A
  refused sign-in counts as a failed login attempt; a broken identity provider
  does not. A user with 2FA still gets the code page, and `getMethods()`
  receives `via: "sso"`. See "Single sign-on" in `docs/configuration.md`.
- `LoginService.startTwoFactorIfRequired( user, context )` starts the second
  login step for any way in. The password path now uses it too.

### Changed

- The default logo above the login card is now the cbLogin logo, in a light and
  a dark version (`includes/images/cblogin-logo-light.webp`, `-dark.webp`) that
  follow the colour mode, instead of the shield on an accent tile.
  `styling.logo` still replaces it.
- The login page's username field gets the `webauthn` autocomplete token after
  the configured one while passkeys are on.

### Fixed

- A handler that throws `NotFound`, `EntityNotFound` or `BadRequest` now shows
  the module's error page. It used to fail because the error event was looked
  up without the `cblogin:` prefix.

## [4.0.0] - 2026-12-08

The module is now open source under the MIT License and is published on
ForgeBox as `cblogin`. The old private package, `login@homestar9`, gets no
further releases. This is a breaking release: the module's name changed from
`login` to `cblogin`.

### Changed

- **Renamed to `cblogin`.** The ForgeBox slug, module name, cfmapping, WireBox
  namespace and settings key all changed. See "Upgrading from 3.x" below.
- The test harness reads its remember-me key from `REMEMBER_ME_KEY` in `.env`
  instead of a key in the source.
- `udf/friendlyDate.cfm` was rewritten. Its output is unchanged.
- The agent guidance in `AGENTS.md` was trimmed and split into per-folder files.

### Added

- `LICENSE` (MIT), `THIRD-PARTY-NOTICES.md` (licenses for the bundled fonts,
  libraries and adapted templates) and `SECURITY.md` (private vulnerability
  reporting).
- `docs/configuration.md` sections "Interception points" and "Use the login
  layout from another module".

### Removed

- The unused `includes/images/shield.svg`, `shield-logo-dark.svg` and
  `shield-logo-light.svg`. Nothing in the module used them. If your app linked
  to them directly, copy them into your own app from the 3.x package.

### Upgrading from 3.x

1. **Change the dependency.** In your app's `box.json`, replace
   `login@homestar9` with `cblogin`, then run `box uninstall login@homestar9`
   and `box install cblogin`. The module now installs to `modules/cblogin/`.
2. **Rename the settings key.** `moduleSettings.login` becomes
   `moduleSettings.cblogin` in `config/ColdBox.cfc`. Rename
   `config/modules/login.cfc` to `cblogin.cfc` if you use one.
3. **Update interface paths.** `implements="login.interfaces.ILoginUser"`
   becomes `implements="cblogin.interfaces.ILoginUser"`. The same goes for
   `ILoginAuditService`, `IHumanVerifier`, `ILoginThemeProvider` and
   `ITwoFactorProvider`.
4. **Update WireBox names.** `LoginService@login` becomes
   `LoginService@cblogin`, and so on for every module model. Injection DSL such
   as `coldbox:modulesettings:login` becomes `coldbox:modulesettings:cblogin`.
5. **Move view overrides.** Shadowed views move from `views/modules/login/` to
   `views/modules/cblogin/` in your app.
6. **Update module event strings.** Events written with the module prefix, such
   as `login:main.index` or `login:errors.onBlockedRequest`, become
   `cblogin:main.index` and `cblogin:errors.onBlockedRequest`. Plain route
   events such as `login.` and `login.update.` do not change.
7. **Update includes.** `include "/login/udf/friendlyDate.cfm"` becomes
   `include "/cblogin/udf/friendlyDate.cfm"`.

What did NOT change: the `/login/` URLs, the class and interface names
(`LoginService`, `ILoginUser`), the exception types (`login.MissingAuditService`
and friends), the interception point names, the CSS class prefix `login-`, the
`data-login-*` attributes, and the saved colour-mode preference.

## [3.3.0] - 2026-12-05

### Added

- **Two-factor authentication (optional).** Set `twoFactor.provider` to a
  component that implements the new `login.interfaces.ITwoFactorProvider`, and
  users who have a second step are sent to a code page at `/login/two-factor/`
  after a correct password. Nobody is logged in until the code is accepted. The
  module runs the step; your provider creates, sends, and checks the codes
  (authenticator app, text message, email, recovery codes). With the setting
  empty, which is the default, nothing changes. See "Two-factor authentication"
  in `docs/configuration.md`.
- `LoginService.completeLogin( user, context )`, the shared way to finish a
  login that was proven some other way than a password alone.
- New view key `views.twoFactorIndex` and a compliance spec,
  `ITwoFactorProviderComplianceTest`, for hosts to copy.

## [3.2.0] - 2026-12-04

### Fixed

- **Browser autofill now fills the whole field.** Chrome and Edge painted
  their autofill colour as a small box inside the username and password
  fields. Nocturne UI 1.20.0 (was 1.19.0) keeps the input clear and tints the
  whole field instead. A host that purges its own kit build with
  `includes/purge/login-classes.json` gets two new safelist entries,
  `:autofill` and `:-webkit-autofill`. Keep them, or the small box comes back.

## [3.1.0] - 2026-12-04

### Changed

- **Nocturne UI 1.19.0** (was 1.12.1). Inputs and buttons now share one height
  scale: 38px at the default size, borders included. Before, a field was 30px
  and a button 34px. The kit's newer look comes with it: raised control faces,
  near-neutral greys, and in light mode a border around the login card and a
  shaded card head. Check the login pages in both colour modes if your
  `additionalStylesheet` overrides `--ntn-*` tokens.
- **Fonts: Inter and JetBrains Mono replace Geist and Geist Mono**, following
  the kit. The module still serves both itself, so a strict
  Content-Security-Policy needs no change. A host that overrides
  `--ntn-font-sans` or `--ntn-font-mono` is not affected.

## [3.0.1] - 2026-10-22

- Clean up box.json scripts.

## [3.0.0] - 2026-10-22

Login 3.0.0. The login screens now use the Nocturne UI kit instead of Bootstrap,
and a host can hand them its own look through a theme provider. This is a
breaking release for anyone who restyled or overrode the 2.x screens.

### Upgrading from 2.x

Work through this list in order. Most installs that only set `styling.theme`
and `styling.accent` need nothing beyond the first two checks.

1. **A layout override must drop the 2.x assets, or it throws.** If your app
   shadows `layouts/Main.cfm` (or re-points `settings.views.layout`), remove its
   `mixr().bundle( "resources/js/app.js" )` call and its
   `mixr().tags( "resources/scss/app.scss" )` / `"resources/scss/theme.scss"`
   calls. Those entries no longer exist, so mixr throws `EntryNotFound`. Start
   from the new `layouts/Main.cfm`: it loads `includes/boot/mode-boot.js`
   (through `prc.theme.bootScriptUrl`) and `resources/scss/standalone.scss`.
2. **Bootstrap is gone**, both its CSS and its JavaScript. Any Bootstrap class
   in a view override, an `additionalStylesheet` or an `onLoginLayoutHead`
   interceptor no longer has styles behind it.
3. **Every `--login-*` custom property is gone.** Override the kit's `--ntn-*`
   tokens from `styling.additionalStylesheet` instead. The nearest replacements:

   | 2.x token | 3.0 token |
   | --- | --- |
   | `--login-accent`, `--login-primary` | `--ntn-accent-600` (better: set `styling.accent`, which builds the whole ramp) |
   | `--login-accent-strong` | `--ntn-accent-700` |
   | `--login-accent-ink`, `--login-primary-fg` | `--ntn-accent-fg` |
   | `--login-accent-soft` | `--ntn-accent-soft` |
   | `--login-accent-ring`, `--login-input-focus` | `--ntn-ring-focus` (fields), `--ntn-focus-outline` (other controls) |
   | `--login-bg` / `--login-bg-subtle` | `--ntn-bg-app` / `--ntn-bg-sunken` |
   | `--login-fg` / `--login-muted` | `--ntn-text-primary` / `--ntn-text-muted` |
   | `--login-link` / `--login-link-hover` | `--ntn-text-accent` / `--ntn-accent-200` |
   | `--login-card-bg` / `--login-card-border` / `--login-card-shadow` | `--ntn-surface-1` / `--ntn-border-default` / `--ntn-shadow-md` |
   | `--login-input-bg` / `--login-input-border` / `--login-input-fg` | `--ntn-surface-2` / `--ntn-border-default` / `--ntn-text-primary` |
   | `--login-hairline` | `--ntn-border-subtle` |
   | `--login-error` / `--login-error-ring` | `--ntn-danger-400` (text), `--ntn-danger-500` |
   | `--login-success` / `--login-warning` | `--ntn-success-500` / `--ntn-warning-500` |
   | `--login-radius-sm`/`md`/`lg`/`xl`/`2xl`/`pill` | `--ntn-radius-sm`/`md`/`lg`/`xl`/`2xl`/`full` |
   | `--login-shadow-sm`/`md`/`lg` | `--ntn-shadow-sm`/`md`/`lg` |
   | `--login-glass-*`, `--login-shadow-glass` | `--ntn-glass-*` (only under a glass skin) |
   | `--login-font-sans` / `--login-font-mono` | `--ntn-font-sans` / `--ntn-font-mono` |

4. **`prc.theme` has a new shape.** Removed: `key`, `bodyClass`, `bsColorMode`,
   `shipStructural`, `shipTheme`. New: `provider`, `prefix`, `name`, `mode`,
   `modes`, `defaultMode`, `initialMode`, `allowUserMode`, `modeStorageKey`,
   `legacyModeKey`, `shipKit`, `shipModuleCss`, `palette`, `paletteEntry`,
   `accentCss`, `headMarkup`, `htmlAttributes`, `logo`, `bootScriptUrl`,
   `version`. `accent` now holds the accepted accent colour, or `""`.
5. **Markup hooks changed.** `<html data-bs-theme>` is now
   `<html data-theme>` (always `light` or `dark`) plus `data-theme-name`,
   `data-theme-modes`, `data-theme-default`, `data-theme-user`,
   `data-mode-key`, `data-mode-legacy-key` and `data-theme-prefix`. The body
   class is just `login-theme` (no `main`, `login-theme--<key>`,
   `login-theme--glass` or `--flat`). `main__head`/`main__brand`/`main__logo`/
   `main__mark` became `login-brand`, `login-brand__logo` and
   `login-brand__mark`. `card__messages` became `login-messages`.
   `login-linkbutton` and `login-label` are gone.
6. **View overrides use the kit's markup.** Set `<cfset p = prc.theme.prefix>`
   and write kit classes as `#p#-card`, `#p#-field`, `#p#-btn #p#-btn--primary`
   (see the kit's `skill/components.md`). Write each class in full; the build
   purges any kit CSS the shipped views do not use, so a kit block only your
   override uses must bring its CSS through `additionalStylesheet`. The logout
   control must still be a POST form.
7. **Client-side validation no longer adds classes.** JustValidate used to set
   `.is-invalid` on the input and `text-danger` on the message. It now writes the
   message into the field's `__error` slot and sets `aria-invalid="true"` on the
   input and `data-invalid` on the field block.
8. **`onLoginLayoutHead` runs after more CSS.** It still prints last in
   `<head>`, now after the kit, the palette, the module CSS and the accent. Any
   colour-mode script an interceptor added for 2.x should go: the boot script
   owns the mode.
9. **Widgets embed.** `Widgets.login( widget = true )` returns the form markup
   only. The host page must load the kit CSS (or the module's standalone
   stylesheet), and the form's script assumes the prefix `login` unless the
   page's `<html data-theme-prefix>` says otherwise.
10. **Fonts:** Geist Mono replaces IBM Plex Mono. Both families still ship with
    the module.
11. **Browser floor:** the kit uses `:has()`, `color-mix()` and `oklch()`.
12. **CSP:** the colour-mode boot script is a file served by the module, so it
    needs only `script-src 'self'`. The inline accent style still needs
    `style-src 'unsafe-inline'`.
13. **Deprecated `styling.theme` values still work** and log one warning each:
    `simpleAuto`, `simpleLight` and `simpleDark` become `auto`, `light` and
    `dark`; `none` becomes `auto` (restyle with `additionalStylesheet` over the
    `--ntn-*` tokens, or use `unstyled`).
14. **`styling.accent` accepts hex (`#rgb`, `#rrggbb`) and `oklch()` only.**
    `rgb()`, `hsl()` and named colours are ignored with a warning.
15. **Lucee 5 is no longer supported.** Tested engines: Adobe ColdFusion 2023,
    Lucee 6 and BoxLang 1.
16. **Visitors without JavaScript** on `theme = "auto"` now get the light mode.

### Added

- The Nocturne UI kit (`@homestar9/nocturne-ui` 1.12.1) as the standalone look,
  built with the class prefix `login`. One stylesheet, purged to the rules the
  screens use: about 25 KB (6 KB gzipped), down from about 128 KB (19 KB) for the
  whole kit.
- `styling.palette`: the kit's `amber`, `emerald`, `mono` or `synthwave` accent.
- `styling.accent` builds the kit's full accent ramp on the server
  (`models/AccentPalette.cfc`, mapped as `AccentPalette@login`), with readable
  ink chosen by WCAG contrast. Only computed hex values reach the page.
- `themeProvider` setting and `login.interfaces.ILoginThemeProvider`: a host
  can render the login screens under its own class prefix, stylesheets and
  colour-mode rules. A provider that fails is logged once and the standalone
  look is used. Ships with `MockThemeProvider@login` and a compliance spec hosts
  can copy.
- `includes/boot/mode-boot.js`: paints light or dark before the first paint and
  follows the operating system live while `theme = "auto"`. This fixes the 2.x
  page not following an OS change.
- `includes/purge/login-classes.json`: the kit and module classes the screens
  use, for a host that purges its own copy of the kit.
- Vitest (`npm test`): the boot script, the PurgeCSS rules and the purged output,
  and the form components.

### Changed

- The reset and cancel links are real links that work without JavaScript; with
  JavaScript they swap panels in place and move focus into the new form.
- The password show/hide control is a real button with `aria-pressed`.
- The password strength meter is a kit progress bar with `aria-valuetext`.
- Field labels lost their trailing colon; the minimum password length moved
  into a hint under the field.
- Stylesheet URLs queued in `prc.styles` are cache-busted with the module
  version. In 2.x this referenced an undefined variable.
- `styling.logo` and `styling.additionalStylesheet` are HTML-attribute encoded.

### Removed

- Bootstrap (CSS and JS), the `--login-*` theme layer, IBM Plex Mono, the
  global `app.js` script, and Lucee 5 support.

## [2.4.2] - 2026-10-18

### Fixed

- Removed border + padding styles around reCaptcha.

## [2.4.1] - 2026-10-16

### Fixed

- Relesaes should go to forgebox. `release.json` updated.

## [2.4.0] - 2026-10-16

### Security

- **The human verification check now runs.** It used to be a cbValidation rule
  on a form field named `humanVerification`. No challenge widget posts that
  field, and cbValidation skips the rule when the field is empty, so
  `IHumanVerifier.validateResponse()` was never called. Past
  `minFailedLoginsByIp`, the widget appeared, but a POST without an answer went
  straight to the password check. The check now runs before the password is
  tried and before a reset email is sent. A failed check counts as a failed
  attempt. If your application set `rc.humanVerification` as a workaround, you
  can remove it.
- **Reset links can use a trusted origin.** By default, ColdBox builds links
  from the request's `Host` or `X-Forwarded-Host` header, which a visitor can
  forge. A forged host on a reset request put the attacker's site in the
  victim's real reset email. Set the new `email.linkBaseUrl` setting, or give
  your application a fixed base URL in `config/Router.cfc`. The module logs a
  warning once when neither is in place. See "Protect reset links" in
  `docs/configuration.md`.
- **Password reset requests now count toward IP throttling.** A request for
  an address that matched an account was recorded as a success, so one visitor
  could trigger unlimited reset emails. Every reset request is now recorded
  with `success = false`. The audit message still says whether a match was
  found.
- **Remember-me recall applies `canAuthenticate()`.** A user who was later
  suspended or denied by your account rules stayed signed in for as long as
  their remember-me cookie lasted. The recall now refuses that user, removes
  their remember-me token, and records a failed attempt.
- **The client IP from a trusted proxy can no longer be chosen by the
  visitor.** With `security.trustUpstream` on, the module trusted
  `x-cluster-client-ip` first and then the leftmost `X-Forwarded-For` entry.
  Most proxies add to the end of that header, so the leftmost entry is
  whatever the visitor sent, and a bot could change it on every request to
  avoid throttling. The module now uses the rightmost entry. See "Changed".

### Changed

- With `security.trustUpstream` on, the client IP is the **rightmost** entry
  of `X-Forwarded-For` (or of the header named in the new
  `security.upstreamIpHeader`). `x-cluster-client-ip` is no longer read unless
  you name it there. Applications behind two proxies, such as a CDN in front
  of a load balancer, should set `upstreamIpHeader` to the CDN's visitor
  header (for example `CF-Connecting-IP`). Otherwise every visitor shares the
  CDN's address.
- `security.enableBlockedIp = false` now turns IP blocking off completely.
  Before, the setting was ignored. Existing block records are ignored while it
  is off, and the "remaining before you will be blocked" message is not shown.
- Login form validation failures are now audited with a message naming the
  failed fields, instead of an empty message.
- The login, reset, and password update forms no longer throw "Cannot read
  properties of null" when submitted by script, such as `requestSubmit()` or
  a password manager.

### Added

- `email.linkBaseUrl` setting and `LoginService.buildEmailLink()`.
- `security.upstreamIpHeader` setting and `LoginService.resolveClientIp()`.
- `MockHumanVerifier` counts its `validateResponse()` calls (`getCalls()`,
  `resetCalls()`).

## [2.3.1] - 2026-08-26

### Fixed

- Focus ring around input group instead of input for more visual clarity.

## [2.3.0] - 2026-08-17

### Fixed

- Remember-me service failures no longer stop a login, logout, or page request.
  The module logs the error and continues. It still removes invalid or expired
  tokens. The module keeps the cookie after other service errors so recall can
  work again after the service recovers.
- A recalled user now stays logged in if the audit write fails. The module logs
  the audit error instead of failing the request.

## [2.2.0] - 2026-08-11

### Changed

- **The login pages no longer load anything from a third party.** Bootstrap's
  JavaScript came from `https://cdn.jsdelivr.net` and the two typefaces came
  from Google Fonts, so every application that sends a Content-Security-Policy
  had to allow three extra origins before its login page worked. Both now ship
  with the module, and the login routes run under `default-src 'self'` with
  nothing added.

  This also stops sending every login visitor's IP address to Google.

  The module bundles only Bootstrap's Collapse component, which is the single
  piece of Bootstrap JavaScript the views use. That is about 17 KB, rather than
  the whole framework plus Popper that the CDN tag delivered.

  The fonts add about 75 KB to the published package, and a browser downloads
  only the files a page actually uses.

### Added

- `--login-font-sans` and `--login-font-mono` CSS custom properties. Change
  either one from `styling.additionalStylesheet`, the same way you already
  change the `--login-*` colors:

  ```css
  :root {
      --login-font-sans: "Inter", system-ui, sans-serif;
  }
  ```

  This was not possible before. The font stacks were Sass variables, which are
  compiled away at build time, so no host stylesheet could reach them.

  Overriding a font costs nothing. A browser downloads a font file only when
  something on the page is rendered in it, so the shipped fonts are never
  requested once your own font takes over. The old Google Fonts stylesheet was
  fetched on every login page whether its fonts were used or not.

  Both properties are part of the structural stylesheet, so they still work when
  `styling.theme` is `none`.

### Removed

- The `rollup-plugin-external-globals` build dependency and the unused
  `resources/js/bootstrap.js` file. Neither is needed now that Bootstrap is
  bundled rather than loaded from a CDN.

## [2.1.0] - 2026-08-11

### Added

- `settings.securityHeaders`, a new block with one setting per response security
  header: `contentSecurityPolicy` (default empty), `frameOptions` (default
  `SAMEORIGIN`) and `referrerPolicy` (default `strict-origin`). Set any of them
  to an empty string to stop sending that header, which is what an application
  that already sends its own security headers should do. cbSecurity's
  `securityHeaders` feature is on by default and sends two of these three.
- `LoginService.resolveSecurityHeaders()`, the single source of truth for which
  headers are sent and what they contain. An unrecognized `frameOptions` or
  `referrerPolicy` value is now dropped and logged instead of sent, and a value
  containing a line break is refused so a configured header cannot split the
  response.

### Changed

- **The module no longer sends a Content-Security-Policy.** The old fixed policy
  allowed iframes only from `'self'`, `google.com` and `www.google.com`, which
  silently blocked hCaptcha and Cloudflare Turnstile. Those are two of the three
  providers the `IHumanVerifier` extension point exists to support, and the
  module ships no verifier of its own, so the policy could only ever be correct
  for reCAPTCHA. A policy applies to the whole page, so it belongs to the host
  application, which is the only party that knows what its login page loads.

  Nothing that mattered is lost. The old policy set no `script-src` and no
  `default-src`, so it never restricted scripts. Its only real effect was
  `frame-ancestors 'self'`, and `X-Frame-Options: SAMEORIGIN` still ships by
  default and gives the same protection in every current browser.

  If your application sends no policy of its own and you want one on the login
  pages, set `securityHeaders.contentSecurityPolicy`. The readme and
  `docs/configuration.md` ("Response security headers") list the sources the login page needs.

- The security headers are now sent from `LoginService.applyLayout()` instead of
  from `layouts/Main.cfm`. The layout is replaceable, both through
  `layoutParentLookup` and through `settings.views.layout`, so a host that
  re-skinned the module silently lost all of its security headers. They are now
  sent before the action runs and apply to the 403 and 404 pages too.

- Headers are sent with `setHTTPHeader()`, which replaces, instead of `cfheader`,
  which appends. An application that sends its own header now ends up with
  exactly one header of that name rather than two. Two
  `Content-Security-Policy` headers are enforced as their intersection, and
  nothing reports that it happened.

### Fixed

- Corrected the 2.0.2 changelog entry below, which named the wrong header.

## [2.0.2] - 2026-08-07

### Security

- Add a `Referrer-Policy: strict-origin` header to the layout template. Login
  URLs carry password-reset and email-verification tokens in the query string,
  and the browser default sends the full path on same-origin navigations, which
  would leak those tokens to the next page the user opens.

  (This entry originally said the change stopped the browser from sending the
  `Origin` header. That was wrong: `Referrer-Policy` controls the `Referer`
  header, not `Origin`.)

## [2.0.1] - 2026-08-05

### Updated

- Updated `rememberMe` dependency to 2.0.0.

## [2.0.0] - 2026-08-01

### Changed

- **Breaking:** the module no longer ships an audit backend. Host apps must
  now provide a component that implements `login.interfaces.ILoginAuditService`
  and name it in `settings.auditService` (the setting now defaults to empty).
  Until it is set, the first login-related request throws a
  `login.MissingAuditService` error.

  Upgrading from 1.x: paste the qb reference implementation from the readme's
  "Provide an audit service" section into your app to keep the previous
  behavior. It is the old `DefaultLoginAuditService` unchanged, so existing
  `loginAttempt` and `blockedIp` tables keep working as-is. Also delete any
  leftover `modules/login/modules/qb/` folder; CommandBox does not remove it
  on update.

### Removed

- The `qb` dependency. The module installed its own copy of qb, which
  duplicated the copy hosts already carry through Quick ORM and confused
  WireBox with two registrations of the same module. qb remains a test-only
  dependency of the test harness.
- `DefaultLoginAuditService`. The same code now lives in the test harness as
  `QbLoginAuditService` and is published in the readme as copy-paste
  reference code.
- The `settings.datasource` setting. It only configured the removed default
  audit service. A host implementation that needs a dedicated datasource can
  pass `options = { "datasource": "..." }` to its own queries.
- The shipped `migrations/` folder. The two migration definitions moved to
  `test-harness/migrations/`, and the readme documents the audit table schema
  in a database-neutral form.

### Added

- `ILoginAuditServiceComplianceTest`, a compliance spec hosts can copy into
  their own test suite to verify their audit service implementation.

## [1.0.0] - 2026-07-23

First stable release.

### Added

- Login, logout, password reset, and password update flows built on cbAuth.
- Host integration contracts: `ILoginUser` for the host's User object,
  `ILoginAuditService` for swappable audit storage, and `IHumanVerifier`
  for pluggable human verification (reCAPTCHA, hCaptcha, Turnstile).
  Compliance test specs ship with the module so hosts can verify their
  implementations.
- Audit logging and IP throttling backed by qb, with cfmigrations
  definitions for the `loginAttempt` and `blockedIp` tables and an
  optional dedicated datasource (`settings.datasource`).
- Optional remember-me support through the separate `rememberMe` module.
- Safe redirect-after-login: return targets are validated and reduced to
  same-host paths, with an operator allowlist for external hosts
  (`settings.relocate.allowedRedirectHosts`).
- POST-only state changes, including logout. Verb and origin enforcement
  is delegated to the standalone OriginGuard module.
- Theming: bundled light, dark, and auto themes with an accent-color
  shortcut, per-key view remapping, drop-in view overrides, and a layout
  seam other modules can borrow (`LoginService.applyLayout()`).
- Vite asset pipeline with hashed bundles resolved through mixr.
- Interception points for host apps: `onLoginSecurityCheck`,
  `onLoginAttempt`, `onPasswordResetAttempt`, `onPasswordUpdateAttempt`,
  `onLogOut`, and `onLoginLayoutHead`.

### Security

- The authentication-denied redirect now URL-encodes the username so it
  cannot inject extra query parameters.
