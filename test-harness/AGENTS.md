# AGENTS.md: test-harness/

Extends the root [AGENTS.md](../AGENTS.md). A ColdBox 8 app whose only job is to run the module. Spec-writing rules are in `tests/AGENTS.md`.

- The server aliases `/moduleroot/cblogin` to the repo root, and `config/Coldbox.cfc` registers the module from it (`invocationPath = "moduleroot"`). Keep that alias; never install a copy.
- `Application.cfc` finds the module path from the folder name, so the repo must be cloned into a folder named `cbLogin`.
- `config/Coldbox.cfc`'s `afterAspectsLoad` calls `controller.getRenderer().loadApplicationHelpers( force = true )` after registering the module. Keep it: the module registers after the Renderer has loaded its helpers, so without it `mixr()` is undefined in views and layouts. Real hosts do not need it.
- The remember-me key comes from `REMEMBER_ME_KEY` in `.env`. Never commit a key.
- `modules/` is gitignored and wiped by `box install`. Never patch a dependency there.
- `qb` and `cbsecurity` are declared in this folder's `box.json` only. `models/QbLoginAuditService.cfc` is the harness audit service and the reference code the README publishes; keep the two in step. `migrations/` holds its `loginAttempt` and `blockedIp` tables.
- Passkeys use the real verifier: `cbpasskeys` is pinned to an exact version in this folder's `box.json` (test-only), and `models/CbPasskeysProvider.cfc` is the adapter `docs/configuration.md` publishes; keep the two in step. Its memory store forgets every passkey on a restart or a reinit. The only allowed origin is `http://localhost:55725`, so open the harness on `localhost`, not `127.0.0.1`, to try passkeys. `PasskeysTest` switches to `MockPasskeyProvider@cblogin` and puts the setting back after each spec.
- `tests/resources/FakeAuthenticator.cfc` is a copy of cbpasskeys' spec helper (its install leaves out its test harness). It signs real assertions for `CbPasskeysProviderComplianceTest` and `PasskeysTest`.
- `/account/passkeys` (`handlers/Account.cfc`) is the reference passkey enrolment page, and the browser round-trip spec uses it.
- cbsecurity's own `SecurityHeaders` interceptor (not the module's `SecurityHeaders@cblogin` model) replaces the module's `X-Frame-Options` and `Referrer-Policy` at `postProcess`. Integration specs therefore assert the header shape (one per name, no CSP), and `SecurityHeadersTest` pins the module's own values.
- SSO is on by default with `MockSsoProvider@cblogin`, so the login page shows a "Sign in with Mock ID SSO" button. The mock sends the browser to the fake host `idp.example.test`. To finish, open `/login/sso/callback/?state=<state>&code=good` by hand.
- `/main/browserResetKey` (loopback only) creates a real reset key for the browser specs; `?clear=1` removes it.
- Device verification is off, with `MockDeviceStore@cblogin` (in memory) as its store. `DeviceChecksTest` switches it on, points `mailService` at `models/CapturingMailService.cfc` (keeps every email, sends none) and puts both back after each spec. `/main/browserDeviceCheck` (loopback only) does the same in the running app for the browser spec and the over-the-wire cookie spec; `?code=1` returns the newest code, `?clear=1` switches back. Integration specs run in their own ColdBox instance, so only that endpoint changes what a `cfhttp` request or a browser sees.
- Required 2FA set-up at login is on (`twoFactor.enrolment.event = "enrol.index"`). `TwoFactorSetupTest` switches to the built-in page (`enabled` true, `event` empty) and puts the settings back after each spec; `/main/browserEnrolUser?builtin=1` does the same for the browser specs (`?clear=1` switches back). `models/StepslessTwoFactorProvider.cfc` wraps the mock without the step methods, for the "set-up stays off" specs. `handlers/Enrol.cfc` is the reference host set-up page that `docs/configuration.md` describes; keep the two in step. The mock's `mustEnrolUsernames` is empty by default, so no harness user is held. `/main/browserEnrolUser` (loopback only) makes `enrol@domain.com` a must-enrol user for the browser spec; `?clear=1` resets the mock.

## Browser specs (`browser/`)

They run with no transaction, so every write commits. Submit only correct passwords and 2FA codes from them: a failure counts against 127.0.0.1 for 30 minutes and breaks `MainTest`'s throttling specs. Run them against a fresh `npm run build`. `LOGIN_BASE_URL` overrides the default server.

A passkey spec that clicks the passkey button must first make `PublicKeyCredential.isConditionalMediationAvailable` resolve false (an init script). The virtual authenticator's `automaticPresenceSimulation` completes the page's autofill request with no user action, so autofill would otherwise sign in under the click; how warm the server is decides which wins (LOGIN-8).
