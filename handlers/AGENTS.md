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
| `onLoginSecurityCheck` | Every login, reset, update and passkey preHandler | `{}` |
| `onLoginAttempt` | After every login submit, every wrong 2FA code and every passkey sign-in (username `""` when refused) | `{ username, success, message }` |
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

1. `Main` catches `twoFactorRequired`, saves `rc.target` and the remember-me choice on the pending login, writes one audit row and relocates to `/login/two-factor/`.
2. `TwoFactor.index` checks the code and finishes through `loginService.completeLogin()`. `TwoFactor.send` (POST-only) switches method or resends.

- A correct password waiting on a code is NOT announced through `onLoginAttempt` (`Main.handleForm`'s `announceAttempt` flag). Announcing it would throttle every honest 2FA user behind a shared IP. It writes one audit row through `createAttempt()` instead, with `success: true` and "Password accepted, two-factor code required".
- A wrong code IS announced as a failed `onLoginAttempt`. A provider error or a failed `sendCode()` is not, so an outage cannot block honest users.
- Ask the provider for methods on every code-page request. Accept a posted `methodId` only if it is in that fresh list.
- A logged-in visitor on the code page has the pending login cleared, so a stale pending login for user A cannot replace user B's session.

## Passkeys

`Passkeys.options` (POST) returns JSON options and is never an attempt. `Passkeys.index` (POST) checks the credential (16 KB cap, `type`, `id == rawId`), then `verifyPasskey()`, then `completeLogin( user, { via: "passkey" } )`. `passkeyRejected` is a failed `onLoginAttempt`; `passkeyUnavailable` is not counted. Show one generic message for every refusal. No human check on this path, on purpose. The target goes through `resolveRedirectTarget()`.

## Already-logged-in panel

An authenticated visitor to `/login/` gets `views/main/_already.cfm`, configured by `settings.alreadyLoggedIn`. The Continue button uses `continueTarget`, else `rc.target`, and hides itself when `loginService.resolveContinueUrl()` returns `""`. `message` is raw developer-authored HTML; never fill it from user input.
