# AGENTS.md: models/

Rules for `LoginService.cfc` and the leaf models it injects: `PendingLogins.cfc`, `DeviceVerification.cfc`, `LoginTheme.cfc`, `SecurityHeaders.cfc` and `AccentPalette.cfc`. Extends the root [AGENTS.md](../AGENTS.md). `LoginService` is a WireBox singleton, so reinit (`?fwreinit=1`) after editing it, before trusting an integration spec.

## Redirect target: `resolveRedirectTarget( target, allowedHosts, fallback )`

It returns the destination to use, not a boolean, so the string that was checked and the string that gets used can never drift apart. `Main.resolveTarget()` calls it once per request and stores the result in `rc.target`. `isSafeRedirectTarget()` is a thin wrapper kept for compatibility. Add no new callers.

The result is a path wherever possible. The authority never comes from user input.

| Input | Output |
| --- | --- |
| `/admin/pages/` | unchanged (backslashes become `/`) |
| `./admin/pages/` | `/admin/pages/` (`normalizeRedirectTarget()`) |
| `https://<this host>/admin/?x=1` | `/admin/?x=1` (`pathFromUrl()`) |
| `dashboard.index` | unchanged (an internal event) |
| a URL on a host in `relocate.allowedRedirectHosts` | the full URL |
| anything else | `fallback`, logged at warn with the reason |

A spec pins each defense below. Keep all of them:

- Refuse control characters anywhere in the string. Browsers strip tab, CR and LF before parsing, so `/<tab>/evil.com` arrives as `//evil.com`. `trim()` does not catch a mid-string one.
- `pathFromUrl()` collapses leading slashes, so `https://<this host>//evil.com` cannot come back as a protocol-relative path.
- Compare hosts with `java.net.URL.getHost()`, which sees through `http://<this host>@evil.com/`.
- Reject protocol-relative input (`//...`) and `../` outright; never repair them.
- Log every rejection at warn through `rejectRedirectTarget()`. A missing target is not a rejection and stays quiet.
- Run the path-shape checks before `isValid( "url", ... )`, here and in `udf/parseRelocation.cfm`. Engines disagree on whether `/admin/` is a URL.
- `normalizeRedirectTarget()` anchors `./x` at the site root because the browser resolves a relative `Location` against `/login/`. It is idempotent.

`resolveContinueUrl()` drives the already-logged-in panel's button. It returns `""` (hide the button) when the destination is the login page itself: the module entry event, `cblogin:main.index`, the entry-point URI, or a same-host URL to it.

## Email links: `buildEmailLink()`

ColdBox builds absolute links from `X-Forwarded-Host` or `CGI.HTTP_HOST`, and a client can forge both. When `email.linkBaseUrl` is set, `buildEmailLink()` keeps `buildLink()`'s path, so an app mapping survives, and swaps in that trusted origin.

- `buildLink()`'s `baseURL` argument is ignored by ColdBox. Passing it is not a substitute.
- An invalid `linkBaseUrl` throws `login.InvalidLinkBaseUrl`. Never fall back to the request host.
- Never put the reset link or key in `onPasswordResetAttempt` data. Every listener and audit backend would receive a live key.
- Send every email through `getMailService()`, which reads `settings.mailService` on each send. Unit specs stub `getMailService()`; integration specs point the setting at the harness's `CapturingMailService`.

## Client IP: `getIpAddress()` and `resolveClientIp()`

The interceptor and the audit service both call `getIpAddress()`, so throttling and audit use the same value. Proxy headers count only when `security.trustUpstream` is true (default false). `resolveClientIp()` takes the RIGHTMOST entry of `security.upstreamIpHeader`. Proxies append, so the leftmost entry is whatever the client typed. Never use `listFirst()`.

## Leaf models behind `LoginService`

`PendingLogins`, `DeviceVerification`, `LoginTheme` and `SecurityHeaders` are singletons that never call `LoginService`, so no two singletons need each other. Only `LoginService` injects `PendingLogins`, `LoginTheme` and `SecurityHeaders`; handlers, views and host code go through `LoginService`'s methods, which stay the hard-rule-4 homes. `LoginTheme` and `SecurityHeaders` decide and render nothing: `layouts/Main.cfm` prints what they return. A configuration problem seen on every request is logged through `warnOnce()` from `udf/warnOnce.cfm`, which each model includes: it keeps a memo per model and logs under that model's LogBox category.

## Security headers: `SecurityHeaders.cfc`

Validating, shaped like the theme; each bad value is logged once through `warnOnce()`, never per request. `LoginService.resolveSecurityHeaders()` delegates to `SecurityHeaders.resolve()`. `applyLayout()` publishes the result as `prc.securityHeaders` and sends it through `SecurityHeaders.emit()`.

- Emit from `applyLayout()`, never from a view. A host can replace the layout. `applyLayout()` runs from `BaseHandler.aroundHandler` before the action, and `Errors` extends `BaseHandler`, so the 403 and 404 pages get the headers too.
- Call `event.setHTTPHeader( name = ..., value = ... )` with named arguments. It replaces an existing header (`cfheader` appends), and a positional call sets a status code instead.
- `securityHeaders.contentSecurityPolicy` defaults to `""`. A policy covers the whole page and depends on the host's verifier, so it is the host's.

## Theme: `LoginTheme.cfc`

The only place that validates `theme` and `palette` and shapes `prc.theme`. `LoginService.resolveTheme()`, `fetchProviderTheme()`, `mergeProviderTheme()`, `getPaletteNames()` and `getBootScriptHash()` delegate here. The keys are listed in `LoginTheme.resolveTheme()`'s javadoc. `applyLayout()` calls `LoginTheme.forRequest()` once per request, which adds `bootScriptUrl` and `version`.

- Deprecated values map to current ones and log once through `warnOnce()`. Theme settings resolve on every request, so a plain `logger.warn` would flood the log.
- `palette` is checked against the built Vite manifest (`getPaletteNames()`), not a hard-coded list, so a kit upgrade cannot turn a setting into `EntryNotFound`. `violet` is the kit default and has no file.
- `initialMode` is always `light` or `dark`. The kit renders a bare `data-theme="auto"` as dark.
- `accent` goes through `AccentPalette.cfc`, which outputs computed hex only, so the host's string never reaches the page. It is a port of the CaffeineCMS original. Keep the two in step.

Theme provider (`settings.themeProvider`, `ILoginThemeProvider`):

- `fetchProviderTheme()` soft-fails. A provider that cannot be resolved, throws or returns a non-struct is logged once and the page renders standalone. A broken provider must never lock users out of the login page.
- The answer is memoised in `prc._loginProviderTheme`, because `Widgets` calls `runEvent` and `applyLayout()` can run twice in one request.
- `mergeProviderTheme()` validates every value. Without a valid `prefix` (`^[a-z][a-z0-9]*$`) the provider is ignored entirely. `htmlAttributes` keys must be `data-*`; `data-theme*`, `data-mode-*` and `data-login-*` are reserved for the module.

## `applyLayout( event, prc )` is a public seam

Other modules call it to render their own events under the login layout (recipe in `docs/configuration.md`). Keep its signature stable, and keep it in `LoginService`: it wires `LoginTheme` and `SecurityHeaders` together. It sets the layout, resolves the theme, publishes `prc.settings`, `prc.theme` and `prc.securityHeaders`, sends the headers, and params `prc.scripts` and `prc.styles`.

## Two-factor internals

The module owns the step between "password accepted" and "logged in". The host's `ITwoFactorProvider` owns codes, delivery, storage and enrolment. Host-facing behavior is in `docs/configuration.md` ("Two-factor authentication").

- `authenticate()` owns the password step and never calls the authentication service's `authenticate()` (LOGIN-13). It checks the password ONCE through `isValidCredentials()`, announces cbAuth's `preAuthentication`, `onInvalidCredentials` and `postAuthentication` with cbAuth's exact data shapes (a host contract: changing a key is breaking), then runs `challengeIfSecondStepRequired()` when a two-factor provider is set or device verification is on, and ends in `completeLogin()`. Never call `login()` for a user who still owes a code: a parallel request would be authenticated and `postLogin` would fire.
- A broken provider FAILS CLOSED (`twoFactorUnavailable`). Treating an error as "no methods" silently turns 2FA off. One malformed method also refuses the login.
- The pending login is kept by `PendingLogins` (see "Pending state"): `{ userId, via, expiresAt, stage, methodId, rememberMe, target, sendFailed }`, plus `enrolmentId` and `verifiedMethodId` in the enrol stage. Build a new one only through `storePendingLogin()`. Device verification uses it too, in stage `device` (see "Device verification").
- `updatePendingTwoFactor()` changes only the keys in `PendingLogins`' `LOGIN_EDITABLE`. Keep it an allowlist: a denylist would let a new key such as `stage` be set by a handler.
- Keep no attempt or send counters. A session counter resets when the password is posted again. Per-user lockout and send caps are provider duties, checked by `ITwoFactorProviderComplianceTest`.
- Reload the pending user with `getUserService().retrieveUserById()`. `getUserById()` declares a numeric id and throws on BoxLang for string ids.

`startTwoFactorIfRequired( user, context )` stores the pending login and returns true, or returns false (no provider, a denied user, no methods and no required set-up). `challengeIfSecondStepRequired()` and `Sso.callback` both call it; only the password path throws `twoFactorRequired`.

### Required set-up at login (stages)

A pending login is in stage `code` (`STAGE_CODE`, also when `stage` is missing or unknown, so logins stored before 4.2 still work), `enrol` (`STAGE_ENROL`) or `device` (`STAGE_DEVICE`, device verification). Read it with `getTwoFactorStage()`, and give every page that reads a stage a branch for each: a device sign-in on a two-factor page relocates to `/login/device/`, never into the provider. `beginTwoFactorEnrolment()` accepts only stage `code`.

- `getTwoFactorEnrolmentPage()` is the switch: "event" when `twoFactor.enrolment.event` is set, "builtin" when `enabled` is true and the provider has the three `ITwoFactorEnrolmentSteps` methods, else "". When on, `requiresTwoFactorEnrolment()` calls the provider's `requiresEnrolment()` unconditionally and FAILS CLOSED on a missing method, a throw, or anything but true/false. Never detect `requiresEnrolment()` by duck typing: a misnamed method would silently turn the requirement off.
- The step methods are the one duck-typed check, on purpose (LOGIN-11): a missing one can only make the built-in page unusable, so set-up stays OFF and `warnOnce()` logs an error, also at boot through `auditTwoFactorEnrolment()` (ModuleConfig `afterAspectsLoad`). A provider that cannot be built answers "builtin", so the login fails closed at its next call.
- The built-in page's step is kept by `PendingLogins` as `{ enrolmentId, destinationInput, step }`. `getEnrolmentStep()` returns it only for a matching `enrolmentId` (`compare()`). `clearPendingTwoFactor()` and `startTwoFactorIfRequired()` delete it, so finish, logout, expiry and a new password all end it. Recovery codes are never stored.
- `normaliseEnrolmentStep()` refuses (twoFactorUnavailable) a kind other than scan/code, a step for another method, and a scan step without a secret and an `otpauth://` URI. A provider throw whose type ends in `.InvalidDestination` becomes `twoFactorInvalidDestination`, the one provider message shown to the user.
- Ask `requiresEnrolment()` at each decision (no methods at the first step, after a right code, at finish). Never store the answer.
- Stage `code` with no methods goes back to the login form, never on to `enrol`. A provider that drops its proof method when send-capped or locked out must not let the proof be skipped.
- `beginTwoFactorEnrolment()` sets a fresh `enrolmentId` (`randomBase64Url()`) and a FIXED expiry from `enrolment.pendingSeconds`. Nothing extends it.
- `getPendingEnrolment()` is the host's only accessor. It clears the pending login when someone is logged in, the user is gone, or `canAuthenticate()` refuses. It compares `enrolmentId` with `compare()`.
- `finishTwoFactorEnrolment()` requires the enrol stage and a matching non-empty `enrolmentId`, checks `canAuthenticate()`, then requires `requiresEnrolment()` to be false before `completeLogin()`. It does not announce or relocate.

`completeLogin( user, context )` is the single login ending for every way in: the password form, remember-me recall, the code pages, passkeys and SSO. It is the only caller of cbAuth's `login()`. Each new way in gets its own handler, routes, `settings.<feature>.provider`, mock and compliance spec, and finishes here with its own `via` value. `ITwoFactorProvider.getMethods()` receives `via`, so a host can skip the second step for a way in that already had one. Passkeys (`via: "passkey"`) skip it in the module instead, because user verification is required. `completeLogin()` does not announce or relocate; the handler does.

## Pending state: `PendingLogins.cfc`

`PendingLogins` keeps everything between "first step passed" and "logged in" in `SessionStorage@cbauth`: the pending login, the built-in set-up step, the device code, the SSO round trip and the open passkey challenges. It owns their session keys, shapes and expiry checks, and the module's one clock (`epochSeconds()`). `LoginService` decides when to store, the order of clear, rotate and write, stages, providers and users.

- It is a leaf, like `DeviceVerification`: it never calls `LoginService`.
- Only `LoginService` injects it. `saveLogin()` writes the pending login with no allowlist and no rotation; handlers go through `LoginService`'s delegates.
- Simple values only, with expiry times in epoch seconds, so any storage backend keeps them. Every expiry is written and checked with `pendingLogins.epochSeconds()`; unit specs stub that clock through `usePendingLogins()`.
- `clearLogin()` ends the pending login with its set-up step and device code (`LOGIN_KEYS`). `clearAll()` (`LoginService.clearPendingState()`) also ends the SSO round trip, and runs in `completeLogin()` and on logout. It keeps the passkey challenges on purpose: they are anonymous, and another tab may be waiting on one. New state that belongs to a pending login goes on `LOGIN_KEYS`; `PendingLoginsTest`'s `clearAll()` tripwire fails until it does.

## Session rotation: `rotateSessionId()`

A new session id at every privilege change, against session fixation (LOGIN-14). Two call sites, nowhere else:

- `completeLogin()`: `clearPendingState()` (the pending login and the SSO round trip), `canAuthenticate()`, `rotateSessionId()`, then `login()`, so `postLogin` sees the new id. A refused user is never rotated.
- `storePendingLogin()`: clear the old pending login (`clearPendingTwoFactor()`, never `clearPendingState()`: a pending SSO round trip survives it), `rotateSessionId()`, then write. A pending login is a privilege: the enrol stage owes no code, so a planted id could otherwise enrol the attacker's authenticator.

- Order is clear, rotate, write. With `CacheStorage@cbstorages` the data is keyed by `session.sessionid` and stays under the OLD id, so anything not cleared first remains usable by whoever planted it.
- It FAILS OPEN (rule 7): a throw is logged at error every time; an id that did not change (Adobe with J2EE sessions) is logged once through `warnOnce()`. `security.rotateSessionId = false` skips it, for hosts that write their own session cookies.
- `invokeSessionRotate()` exists only so specs can make the built-in throw. Unit specs stub `rotateSessionId()`, and `BaseIntegrationSpec` stubs it on the singleton, because in-process requests share the runner's session. `MainTest`'s over-the-wire specs prove the real rotation.
- Do not add call sites: after the first rotation the old id is worthless, and every rotation runs the host's session events on Lucee and BoxLang.

## Device verification

The module owns the check, the code, the email and the known-device cookie; the host's `IDeviceStore` keeps known devices and counts code sends. Host-facing behavior is in `docs/configuration.md` ("Device verification"). It is a device check, never two-factor: no "two-factor" in page, email or audit text.

- `DeviceVerification.cfc` is a leaf: cookie, store, codes, send cap, boot check. It never calls `LoginService`, so the two singletons never need each other. `LoginService` owns the pending login and the email.
- `challengeIfSecondStepRequired()` takes the user `authenticate()` just proved, tries `startTwoFactorIfRequired()`, then `startDeviceVerificationIfRequired()`. Only `authenticate()` calls it, so recall, passkeys and SSO never get a device code.
- The pending login shares `PENDING_TWO_FACTOR_KEY` in stage `device` (`STAGE_DEVICE`), built by `storePendingLogin()`. The code's hash and try count are held apart (`PendingLogins.holdDeviceCode()`), so `getPendingTwoFactor()` never returns them. `clearPendingTwoFactor()` and `storePendingLogin()` delete it.
- Order in `startDeviceVerificationIfRequired()`: `canAuthenticate()` before any email, then the known-device check, then the send cap, then the send, and only after a successful send the pending login. A denied user is never emailed.
- The five tries are the one session counter the module keeps. It is allowed because it belongs to one code, and every new code costs a send that the STORE caps per user (`recordCodeSent()`); a session cap would reset when the password is posted again. `PendingLogins.tryDeviceCode()` writes the try BEFORE comparing, under a named lock per user, and deletes the hash on success so a code works once. The limit is its `DEVICE_CODE_ATTEMPTS`.
- Failure direction: a failed first send FAILS OPEN (`failDeviceCheckOpen()`, error log + audit row). Past the cap FAILS CLOSED (`deviceCodeLimited`). A failed resend keeps the pending login and never lets anyone in. `isKnown()` throwing means unknown (ask for a code). `recordCodeSent()` throwing allows the send. `remember()` throwing finishes the login without a cookie. An empty or unbuildable store setting throws `login.MissingDeviceStore`, from `onLoginSecurityCheck`, outside any catch.
- `rememberDevice()` always mints a new token. Never reuse the cookie already in the browser: a planted cookie, or one a reset revoked, would become trusted.
- The cookie is written exactly as rememberMe writes its own (`cfcookie( attributeCollection )`, no `path` on Adobe), with `secure = true` always: behind a TLS proxy the request looks like plain http.
- The code email has no link: anyone with the password can trigger it, and without `email.linkBaseUrl` a link would carry a forged host.
- `revokeKnownDevices()` is the one home for revocation. It runs whenever a store is set, even with the feature off, and never throws.

## Passkeys

The module owns the challenge; the host's `IPasskeyProvider` owns the WebAuthn checks and the credentials. Host-facing behavior is in `docs/configuration.md` ("Passkeys").

- Open challenges are kept by `PendingLogins` as an array of `{ challenge, expiresAt }`, capped at its `PASSKEY_CHALLENGE_LIMIT`. `verifyPasskey()` checks the challenge's shape (`isValidPasskeyChallenge()`) before `takeChallenge()` touches the session. An array, not a struct keyed by challenge: struct keys are case-insensitive and base64url is not. Compare with `compare()`.
- `verifyPasskey()` removes the challenge BEFORE calling the provider, so it is single use whatever the provider does.
- `issuePasskeyOptions()` FAILS SOFT (hide the button, keep the password form). `verifyPasskey()` FAILS CLOSED: `passkeyUnavailable`, not counted.
- Refuse unless `verified` AND `userVerified`. A passkey login skips 2FA, so it must already be two factors. Do not call `getTwoFactorMethods()` for it.
- A missing user is a `passkeyRejected`, the same as a bad signature. The reason goes to the audit message only.

## Single sign-on

The module owns the `state` value and the round trip; the host's `ISsoProvider` (for example loginSso) owns the protocol and the account linking. Host-facing behavior is in `docs/configuration.md` ("Single sign-on").

- The pending sign-in is kept by `PendingLogins`: `{ providerId, state, flow, callbackUrl, target, expiresAt }`. `flow` holds simple values only; `startSso()` refuses anything else.
- `state` is 256 random bits as base64url, compared with `compare()`. `startSso()` refuses a provider URL that is not http(s), holds whitespace, or does not carry the state.
- `takePendingSso()` deletes BEFORE it validates, so a callback is single use. `finishSso()` passes the STORED `callbackUrl` and `flow`, never values from the request, and the provider id comes from the session, never the URL.
- `getSsoButtons()` FAILS SOFT and logs once per problem through `warnOnce()` (it runs on every login page). `startSso()` and `finishSso()` FAIL CLOSED: `ssoRejected` is kept (reason prefixed "SSO rejected: "), every other exception becomes `ssoUnavailable`.
- A user from the provider goes through the two-factor step (`via: "sso"`). Unlike passkeys, the module cannot know the identity provider asked for a second factor.

## Remember-me: `attemptRememberMeRecall()`

- Check `canAuthenticate()` BEFORE `completeLogin()`. On a denial, forget the token (otherwise every request retries it and stacks IP failures) and record a failed attempt. A recall ends in `completeLogin( user, { via: "rememberMe" } )`, so it gets a new session id like any login.
- Recall asks for no 2FA code. `completeLogin()` saves the cookie only after a code, so the cookie acts as the trusted device.
- A missing or failing rememberMe service is a soft failure: log and return. Invalid tokens are removed; other errors leave the cookie in place.

## Audit service

`getAuditService()` throws `login.MissingAuditService` lazily, on the first login request, never at boot. Keep it that way, and ship no default backend.
