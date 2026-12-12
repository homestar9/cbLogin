# AGENTS.md: handlers/

Extends the root [AGENTS.md](../AGENTS.md). Also read this before changing `interceptors/LoginSecurity.cfc` or `config/Router.cfc`. Handlers validate input, delegate to `LoginService@cblogin`, announce events and relocate.

## Forms and verbs

- Detect a submit with `event.getHTTPMethod() == "POST"`. A new state-changing action also declares `this.allowedMethods` for it. `Logout.index` and `TwoFactor.send` are POST-only, so every logout control is a form.
- Both checks read ColdBox's `_method` value, which a GET can forge. The fix lives in OriginGuard. Add no guard or interceptor here.
- Routes stay verb-agnostic: no `.withVerbs()`, no action structs. Routing reads the forged verb before any interceptor can strip it.
- `BaseHandler.onInvalidHTTPMethod` is the module's only 405 producer.
- Look up every rendered view through `getViewConfig( key )`. A new view gets a new key (see `views/AGENTS.md`).
- `prc.scripts.append( "resources/js/<action>-index.js" )` queues a Vite entry KEY, not a URL. It must match a `vite.config.js` input exactly (see `resources/AGENTS.md`).

## Human check

The human check runs in `BaseHandler.verifyHumanOrFail()`, after `validateOrFail()` and before `authenticate()` or `enablePasswordReset()`. Keep it out of cbValidation: a `udf` rule is skipped when its field is empty, and no challenge widget posts a field by the module's name, so the verifier would never run. It throws a `ValidationException` in cbValidation's JSON shape, so the views show it as a `humanVerification` field error.

## Announcing attempts

| Name | Announced | Data |
| --- | --- | --- |
| `onLoginSecurityCheck` | Every login, reset, update, passkey, SSO and device-code preHandler | `{}` |
| `onLoginAttempt` | After every login submit, every wrong 2FA or device code, every finished 2FA set-up, every passkey sign-in (username `""` when refused) and every SSO sign-in (username `sso:<providerId>` when refused) | `{ username, success, message }` |
| `onDeviceVerified` | Once after a right device code, when the store kept the device | `{ user, deviceId, ip }` |
| `onPasswordResetAttempt` | After every reset request | `{ emailAddress, success: false, message }` |
| `onPasswordUpdateAttempt` | After a reset-key failure or a successful update | `{ emailAddress, success, message }` |
| `onLogOut` | On logout | `{ username, success, message }` |
| `onLoginLayoutHead` | Last in the layout's `<head>` | `{}` |

- Every outcome except a successful login, password update, recall or logout is announced as a failure. Validation failures are audited as `"Validation failed: <fields>"`.
- `Reset` always announces `success: false`, including on its success path, so reset emails are throttled like failed logins. Never put the reset key or link in its data.
- In an action that ends in `relocate()`, announce explicitly before it and return after it. Never announce from a `finally`.
- `security.enableBlockedIp = false` turns IP blocking off entirely, and `Main` then drops the "remaining before you will be blocked" warning.
- `interceptors/LoginSecurity.cfc` listens to the first five and fills `prc.failedAttemptCount`, `prc.humanCheckRequired` and friends. Its remember-me recall stays at `onRequestCapture`: host firewalls check `isLoggedIn()` at `preProcess`, and a later recall bounces a remembered user through `/login/`.

## Return target: `Main.resolveTarget()`

It runs on every `/login/` request, GET and POST, and stores the result of one `loginService.resolveRedirectTarget()` call in `rc.target`. The hidden form field round-trips it, so the posted value is re-checked on submit. Priority: an explicit `target` (query or form), then cbSecurity's `_securedUrl` (from `rc`, then flash), then `relocate.onLogin`. `relocate.honorReturnTarget = false` skips the first two. The success relocate goes through `udf/parseRelocation.cfm`. cbSecurity support only reads those keys and adds no dependency.

## Two-factor flow

1. `Main` passes `{ rememberMe, target }` to `loginService.authenticate()`, which keeps them on the pending login (or saves the token itself when there is no second step). It catches `twoFactorRequired`, writes one audit row and relocates to `/login/two-factor/`. `holdPendingLogin()` writes no pending keys.
2. `TwoFactor.index` checks the code and finishes through `loginService.completeLogin()`. `TwoFactor.send` (POST-only) switches method or resends.
3. With required set-up on (`twoFactor.enrolment.enabled` or `.event`), a right code for a user the provider says must enrol moves the pending login to stage `enrol` and relocates to the set-up page (`BaseHandler.relocateToEnrolment()`: the host's `event` when set, else `TwoFactorSetup.index`). `loadChallenge()` sends stage `enrol` there too. The set-up page posts to `TwoFactor.finish` (POST-only), which ends the login through `BaseHandler.finishEnrolment()` and `finishTwoFactorEnrolment()`.
4. `TwoFactorSetup` is the built-in page. `loadEnrolment()` runs first in every action: it stops for `prc.blocked`, sends `Cache-Control: no-store`, throws `NotFound` unless the built-in page is the one in use, and reads the pending set-up (the stored id for `index`, the posted `enrolmentId` for every POST; an empty or wrong id is "timed out"). `start`, `confirm` and `resend` are POST-only. Recovery codes are rendered from the `confirm` response and never stored; with none, `confirm` calls `finishEnrolment()` itself.

- A correct password waiting on a code is NOT announced through `onLoginAttempt` (`Main.handleForm`'s `announceAttempt` flag). Announcing it would throttle every honest 2FA user behind a shared IP. It writes one audit row through `createAttempt()` instead, with `success: true` and "Password accepted, two-factor code required".
- A wrong code IS announced as a failed `onLoginAttempt`. A provider error or a failed `sendCode()` is not, so an outage cannot block honest users.
- Ask the provider for methods on every code-page request. Accept a posted `methodId` only if it is in that fresh list.
- A logged-in visitor on the code page has the pending login cleared, so a stale pending login for user A cannot replace user B's session.
- Wrong set-up codes on the built-in page are neither announced nor audited: the provider's lockout covers them (as for a host page).
- An accepted code that leads to set-up writes one `createAttempt( success: true )` row and announces nothing. A refused `finish` writes a failed audit row and announces nothing; only a finished set-up (success) or a denied user (failure) is announced.
- `Logout.index` clears the pending 2FA and SSO state (`clearPendingState()`) even when nobody is logged in. Handlers never inject `PendingLogins`, `LoginTheme` or `SecurityHeaders`; they go through `LoginService`. Host set-up pages use a logout form as "Cancel".

## Device verification

1. `Main` catches `deviceVerificationRequired` and goes through the same `holdPendingLogin()` as `twoFactorRequired` (one `success: true` audit row, relocate to `/login/device/`). Its audit text names the device check; never build it with `twoFactorStep()`. `deviceCodeLimited` shows an error and writes one failed audit row; it is not announced.
2. `DeviceChecks.index` checks the code through `loginService.verifyDeviceCode()`, then `completeLogin()`, then `deviceVerification.rememberDevice()`, then announces `onDeviceVerified` and `onLoginAttempt`. `DeviceChecks.send` (POST-only) resends.
3. `loadPending()` runs first in both actions: `NotFound` while the feature is off, stop for `prc.blocked`, clear for a logged-in visitor, and send a pending login in another stage to its own page. `TwoFactor.loadChallenge()` and `TwoFactorSetup` send stage `device` here.

- The password step and every send are not announced: on rollout day every user is on a new device, and counting sends would block an office behind one IP. The store's per-user cap limits sends instead. Every wrong code IS a failed `onLoginAttempt`.
- `Update` calls `loginService.revokeKnownDevices()` after `updatePassword()` and writes an audit row only when devices were revoked. A store failure never undoes the password.

## Passkeys

`Passkeys.options` (POST) returns JSON options and is never an attempt. `Passkeys.index` (POST) checks the credential (16 KB cap, `type`, `id == rawId`), then `verifyPasskey()`, then `completeLogin( user, { via: "passkey" } )`. `passkeyRejected` is a failed `onLoginAttempt`; `passkeyUnavailable` is not counted. Show one generic message for every refusal. No human check on this path, on purpose. The target goes through `resolveRedirectTarget()`.

## Single sign-on

`Sso.start` (POST) checks the posted `provider` against `getSsoButtons()`, resolves the target through `resolveRedirectTarget()`, builds the callback URL with `buildEmailLink()` (never the Host header), calls `startSso()` and relocates to the identity provider with `addToken = false`. `Sso.callback` (GET, on purpose) calls `takePendingSso()` FIRST, so a callback is single use, then `finishSso()`, then `startTwoFactorIfRequired( user, { via: "sso", target } )` or `completeLogin( user, { via: "sso" } )`.

- The handler is named after the way in, not a plural noun, and its callback is a GET: the identity provider sends the browser back with one. The session-bound `state` guards it.
- `ssoRejected` is a failed `onLoginAttempt` with username `sso:<providerId>`; `ssoUnavailable` and `twoFactorUnavailable` are not counted. Show one generic message for every refusal.
- A 2FA hand-off writes one `createAttempt( success: true )` row ("SSO accepted, two-factor code required") and announces nothing, as `Main` does for a password.
- Both actions throw `NotFound` when `sso.provider` is empty, so the routes 404. No human check and no remember-me on this path.
- A logged-in visitor on the callback has the pending sign-in cleared, as on the code page.

## Already-logged-in panel

An authenticated visitor to `/login/` gets `views/main/_already.cfm`, configured by `settings.alreadyLoggedIn`. The Continue button uses `continueTarget`, else `rc.target`, and hides itself when `loginService.resolveContinueUrl()` returns `""`. `message` is raw developer-authored HTML; never fill it from user input.
