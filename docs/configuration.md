# Configuration and customization

All login settings live under `moduleSettings.cblogin` in
`config/ColdBox.cfc`. You can override one nested value without copying its
siblings. The module fills in any missing defaults when it loads.

```cfc
moduleSettings = {
    "cblogin": {
        "titleSuffix": " | My Application",
        "styling": {
            "accent": "#6f42c1"
        }
    }
};
```

## Service and general settings

| Setting | Default | Purpose |
| --- | --- | --- |
| `authenticationService` | `authenticationService@cbauth` | WireBox name of the cbAuth-compatible authentication service. The module calls its `login()`, `logout()`, `isLoggedIn()`, `getUser()`, `getUserId()` and `getUserService()`. It never calls its `authenticate()`: the module checks the password itself (see [cbAuth events](#cbauth-events)). |
| `rememberMeService` | Empty | WireBox name of the optional remember-me service. |
| `mailService` | `mailService@cbmailservices` | WireBox name of the outbound mail service. |
| `auditService` | Empty (required) | WireBox name of your `ILoginAuditService` implementation. The module throws `login.MissingAuditService` while this is empty. |
| `noIndex` | `true` | Adds a `noindex` robots meta tag to login pages. |
| `titleSuffix` | Empty | Text appended to each page title, such as the application name. |
| `themeProvider` | Empty | WireBox name of an optional `ILoginThemeProvider` that gives the login pages your application's theme. See [Use your application's theme](#use-your-applications-theme). |

`auditService` is the one service you must always set. The module ships no
audit backend of its own. See
[Provide an audit service](../README.md#4-provide-an-audit-service) in the
readme for a copy-paste implementation. The other service names can stay at
their defaults unless you are replacing a service with your own
implementation.

## Form and account settings

| Setting | Default | Purpose |
| --- | --- | --- |
| `login.header` | `Please Log In` | Heading above the login form. |
| `login.title` | `Login` | Login page title. |
| `username.label` | `Email Address` | Username field label. |
| `username.type` | `email` | cbValidation type for usernames. Use `string` for non-email usernames. |
| `username.maxSize` | `128` | Maximum accepted username length. |
| `username.autocomplete` | `email` | Browser autocomplete value for the username field. |
| `username.placeholder` | Empty | Username field placeholder. |
| `password.label` | `Password` | Password field label. |
| `password.minSize` | `8` | Minimum length for a new password. |
| `password.maxSize` | `128` | Maximum accepted password length. |
| `password.autocomplete` | `current-password` | Browser autocomplete value on the login form. |
| `password.placeholder` | Empty | Password field placeholder. |

The module validates password length but does not define password hashing or
complexity rules. Your User and password service own those decisions.

## Password reset and email

| Setting | Default | Purpose |
| --- | --- | --- |
| `reset.header` | `Reset Password` | Reset request form heading. |
| `reset.title` | `Reset Password` | Reset request page title. |
| `reset.event` | `login.update.` | Event used to build the link in the reset email. |
| `reset.emailSubject` | `Password Reset Request` | Reset email subject. |
| `reset.expireHours` | `24` | Number of hours before a reset key expires. |
| `update.header` | `Update Password` | New password form heading. |
| `update.title` | `Update Password` | New password page title. |
| `update.emailSubject` | `Your Password Has Been Changed` | Confirmation email subject. |
| `email.from` | `webmaster@domain.com` | Sender address. Change this before production. |
| `email.layout` | `email` | Layout used to wrap email views. Empty renders only the view. |
| `email.layoutModule` | `login` | Module containing the email layout. |
| `email.type` | `html` | Outbound email body type. |
| `email.linkBaseUrl` | Empty | Trusted origin for links in emails, such as `https://www.example.com`. Set this in production. See [Protect reset links](#protect-reset-links). |
| `email.mastheadHelper` | `/login/includes/helpers/emailMasthead.cfm` | Optional helper used by the shipped email templates. |
| `email.styleHelper` | `/login/includes/helpers/emailStyles.cfm` | Optional helper used by the shipped email templates. |

cbMailServices sends through the provider or CFML engine mail server configured
by the host application. A successful reset request does not guarantee
delivery. Failed sends are written to the application log.

The reset workflow expects `retrieveUserByUsername( emailAddress )` to locate
the account. Applications that use a non-email login name must still support
email lookup in that method.

Every reset request counts as a failed attempt for IP throttling, even when an
email is sent. This limits how many reset emails one client can trigger. See
[IP throttling and human verification](#ip-throttling-and-human-verification).

### Protect reset links

The reset email contains a link with a one-time reset key. By default,
ColdBox builds that link from the incoming request's `Host` or
`X-Forwarded-Host` header, and a visitor can forge both. An attacker could
request a reset for someone else's address with a forged host. The real
email would then point at the attacker's site, and one click would hand them
a working reset key.

Use one of these fixes in production:

1. Set `email.linkBaseUrl` to your site's origin: a scheme and host, with an
   optional port and no path. The module then ignores the request's host
   for links in emails.

   ```cfc
   "cblogin": {
       "email": {
           "linkBaseUrl": "https://www.example.com"
       }
   }
   ```

2. Or give your whole application a fixed base URL in `config/Router.cfc`.
   This also protects every other link your application builds.

   ```cfc
   function configure() {
       setMultiDomainDiscovery( false );
       setBaseUrl( "https://www.example.com" );
       // ... routes
   }
   ```

   Turning off `multiDomainDiscovery` alone is not enough. Without
   `setBaseUrl()`, ColdBox takes the base URL from the first request after
   startup, and that request's host can be forged too.

An invalid `linkBaseUrl`, such as one with a path, throws
`login.InvalidLinkBaseUrl` on the first reset request. When `linkBaseUrl` is
empty and `multiDomainDiscovery` is on, the module logs one warning per
application start.

## Redirects

| Setting | Default | When it is used |
| --- | --- | --- |
| `relocate.onLogin` | `login.` | Fallback destination after login. |
| `relocate.onLogOut` | `login.` | Destination after logout. |
| `relocate.onAlreadyLoggedIn` | `login.` | Destination when an authenticated user opens reset or update. |
| `relocate.onResetComplete` | `login.` | Destination after requesting a reset. |
| `relocate.onUpdateComplete` | `login.` | Destination after changing a password. |
| `relocate.onUpdateInvalidKey` | `login.` | Destination for an invalid or expired reset link. |
| `relocate.onAuthenticationDenied` | `login.` | Destination when `canAuthenticate()` returns false. |
| `relocate.onBlockedRequest` | `cblogin:errors.onBlockedRequest` | Event rendered for a blocked IP. |
| `relocate.honorReturnTarget` | `true` | Allows a safe explicit or cbSecurity-captured return target. |
| `relocate.allowedRedirectHosts` | `[]` | Extra hosts allowed for absolute return targets. |

Destinations may be ColdBox events, root-relative paths, or full URLs where
allowed. The module chooses a successful login destination in this order:

1. A `target` query or form value
2. cbSecurity's `_securedUrl` request or flash value
3. `relocate.onLogin`

Every value is normalized and checked before use. A same-site absolute URL is
reduced to its path. An unsafe target falls back to `onLogin` and is logged at
warn level.

To always send users to one destination:

```cfc
"cblogin": {
    "relocate": {
        "honorReturnTarget": false,
        "onLogin": "dashboard.index"
    }
}
```

To allow a trusted external destination:

```cfc
"cblogin": {
    "relocate": {
        "allowedRedirectHosts": [ "sso.example.com" ]
    }
}
```

Only add hosts that your application intentionally trusts.

## Already logged-in panel

An authenticated visitor who opens `/login/` sees a welcome panel instead of
the login form.

| Setting | Default | Purpose |
| --- | --- | --- |
| `alreadyLoggedIn.continueLabel` | `Continue` | Continue button label. |
| `alreadyLoggedIn.continueTarget` | Empty | Explicit event, path, or URL for the Continue button. |
| `alreadyLoggedIn.message` | Empty | Developer-authored HTML shown below the controls. |

When `continueTarget` is empty, the panel uses the resolved return target. The
button is hidden if it would point back to the login page.

`message` is rendered as raw HTML. Treat it like a view file and never fill it
with user-controlled content.

## IP throttling and human verification

| Setting | Default | Purpose |
| --- | --- | --- |
| `security.humanVerifier` | Empty | WireBox name of an `IHumanVerifier`. |
| `security.enableBlockedIp` | `true` | Enables temporary IP blocking. `false` turns blocking off completely, and existing blocks are ignored. |
| `security.minFailedLoginsByIp` | `5` | Failures before a configured human challenge appears. |
| `security.maxFailedLoginsByIp` | `10` | Failures before the IP is blocked. |
| `security.maxSeconds` | `1800` | Sliding window used to count failures. |
| `security.blockSeconds` | `3600` | Length of an IP block. |
| `security.trustUpstream` | `false` | Reads the client IP from a proxy header instead of the connecting address. |
| `security.upstreamIpHeader` | Empty | Header read when `trustUpstream` is true. Empty means `X-Forwarded-For`. |
| `security.rotateSessionId` | `true` | Gives the session a new id at every login and whenever a login waits on a second step. See [Session ids at login](#session-ids-at-login). |

These count as failures: wrong passwords, failed form validation, failed
human checks, denied accounts, and every password reset request.

### Behind a proxy

Leave `trustUpstream` false unless the application is behind a proxy you
control and visitors cannot reach the application directly. Otherwise, a
visitor can forge the forwarded IP header and avoid throttling.

When `trustUpstream` is true, the module reads `upstreamIpHeader` and uses its
**rightmost** entry. Most proxies (nginx, AWS load balancers, Cloudflare) add
the address they saw to the END of `X-Forwarded-For`, after whatever the
visitor sent. So the rightmost entry is the one your proxy wrote, and the
entries before it may be made up.

- **One proxy in front of the application:** leave `upstreamIpHeader` empty.
- **A CDN in front of a load balancer:** the rightmost `X-Forwarded-For` entry
  is the CDN's server, not the visitor. Name the header your CDN sets for the
  visitor, such as `"upstreamIpHeader": "CF-Connecting-IP"` for Cloudflare.
  Make sure visitors cannot reach the load balancer without going through the
  CDN, or they can send that header themselves.

### Session ids at login

Every login gives the session a new id, through the engine's
`sessionRotate()`. So does a correct password that still owes a second step
(a two-factor code, a required set-up or a device code): a login waiting on
that step is already worth stealing. Someone who planted or learned the
session id before sign-in (session fixation) is left with an empty session.
The session's data is copied to the new id, so nothing else changes for the
visitor.

- **Session events.** Lucee and BoxLang run your `onSessionEnd` for the old
  session during the rotation, and BoxLang also runs `onSessionStart` for the
  new one. Adobe runs neither. ColdBox forwards both to its `sessionStart` and
  `sessionEnd` interception points. A sign-in with a second step rotates twice.
- **Adobe with J2EE sessions.** Adobe does not rotate a `jsessionid`. The
  module notices that the id did not change and logs one error. Use ColdFusion
  sessions (CFID/CFTOKEN) instead.
- **A failed rotation never blocks a login.** It is logged at error, and the
  login goes on.
- **Cache-backed cbAuth storage.** With `CacheStorage@cbstorages`, the stored
  values are keyed by the session id, so they are left under the old id
  instead of copied. The module clears its own pending login before rotating,
  and cbAuth writes the user id after it.
- **Your own login code.** If an interceptor of yours already calls
  `sessionRotate()` on `postLogin`, you can remove it. Code that calls cbAuth's
  `login()` directly does not get a new id; call
  `LoginService@cblogin`'s `rotateSessionId()` before it.
- **Turning it off.** Set `security.rotateSessionId = false` only if your
  application writes its own session cookies (`this.setClientCookies = false`)
  and rotates the id itself.

### Add a human verifier

The module does not ship a production CAPTCHA implementation. The mocks in
`models/testing/` (`MockHumanVerifier`, `MockTwoFactorProvider`,
`MockThemeProvider`) exist only for the module's own tests. Never name them in
a real application's settings: the human-check mock always passes.

Create a
singleton that implements `cblogin.interfaces.IHumanVerifier`:

```cfc
component implements="cblogin.interfaces.IHumanVerifier" singleton {

    /**
     * Return the challenge markup inserted into the form.
     */
    string function renderChallenge() {
        return '<div class="my-human-challenge"></div>';
    }

    /**
     * Validate provider-specific values from the submitted form.
     *
     * @formScope Submitted request values.
     */
    boolean function validateResponse( required struct formScope ) {
        // Call your provider's server-side verification endpoint.
        return false;
    }

    /**
     * Return scripts or markup needed in the page head.
     */
    string function getHeadMarkup() {
        return '<script src="https://provider.example/challenge.js" async defer></script>';
    }
}
```

Map the component in WireBox and configure its alias:

```cfc
"cblogin": {
    "security": {
        "humanVerifier": "HumanVerifier@myapp"
    }
}
```

The challenge appears only after `minFailedLoginsByIp` failures. From then on,
the module calls `validateResponse()` on every login and reset submit before
the password is checked or a reset email is sent. `formScope` holds the
submitted form, so read your provider's own field from it, such as
`g-recaptcha-response` for reCAPTCHA. A failed check shows "Please prove that
you are human" and counts as a failed attempt. The hard IP block still works
when no verifier is configured.

## Two-factor authentication

Two-factor authentication (2FA) adds a second step after the password: a code
from an authenticator app, a code sent by text message or email, or a recovery
code. It is off by default.

| Setting | Default | Purpose |
| --- | --- | --- |
| `twoFactor.provider` | Empty | WireBox name of your `ITwoFactorProvider`. Empty means no second step. |
| `twoFactor.header` | `Two-Step Verification` | Heading on the code page. |
| `twoFactor.title` | `Verify` | Page title of the code page. |
| `twoFactor.pendingSeconds` | `300` | How long a correct password stays valid while the user finds their code. |
| `twoFactor.enrolment.enabled` | `false` | `true` turns required set-up at login on, with the module's own set-up page. See "Required set-up at login". |
| `twoFactor.enrolment.event` | Empty | Your own set-up page, as an event or a URL. When set, required set-up is on (whatever `enabled` says) and this page is used instead of the module's. |
| `twoFactor.enrolment.pendingSeconds` | `600` | How long the set-up page stays usable. The window is fixed and never extended. |

### Who does what

- **The login module** holds the login open after a correct password, shows the
  code page at `/login/two-factor/`, and finishes the login when the code is
  accepted. Nobody is logged in until then.
- **Your provider** creates, sends, stores, and checks the codes.
- **Your application** stores each user's 2FA settings and provides the screens
  where a user turns 2FA on (scanning a QR code, confirming a phone number).
  Those screens are part of your account pages, not the login module. The one
  exception is set-up during a login: the module can draw that page for you
  (see "Required set-up at login").

The module ships no production provider. These ForgeBox modules can do the heavy
lifting inside yours: `totp` for authenticator app codes and recovery codes,
`twilio-sdk` for text messages, and `cbmailservices` (already installed) for
email.

### Write a provider

Create a singleton that implements `cblogin.interfaces.ITwoFactorProvider`:

```cfc
component implements="cblogin.interfaces.ITwoFactorProvider" singleton {

    /**
     * List the methods this user can use, best first.
     * Return an empty array for a user who has not turned 2FA on.
     *
     * @user    The user who just entered a correct password.
     * @context How the user got this far. `via` is "password" (a passkey sign-in never asks).
     */
    array function getMethods( required any user, required struct context ) {
        if ( !arguments.user.hasTwoFactor() ) {
            return [];
        }
        return [
            { "id": "totp", "label": "Authenticator app", "prompt": "Enter the 6-digit code from your authenticator app." },
            { "id": "sms", "label": "Text to •••• 42", "prompt": "Enter the code we texted you.", "delivered": true },
            { "id": "recovery", "label": "a recovery code", "prompt": "Enter one of your recovery codes.", "numeric": false }
        ];
    }

    /**
     * Send a fresh code. Return false when the send was refused or failed.
     *
     * @user     The user to send the code to.
     * @methodId The id of one of the methods above.
     */
    boolean function sendCode( required any user, required string methodId ) {
        // Check the per-user send limit, create and store a code, send it.
        return true;
    }

    /**
     * Check a code. Return true only when it is correct, unused, not expired,
     * and the user is not locked out.
     *
     * @user     The user being verified.
     * @methodId The id of one of the methods above.
     * @code     The code the user typed.
     */
    boolean function verifyCode( required any user, required string methodId, required string code ) {
        return false;
    }
}
```

Then name it in the settings:

```cfc
"cblogin": {
    "twoFactor": {
        "provider": "TwoFactorProvider@myapp"
    }
}
```

Each method is a struct with these keys:

| Key | Default | Purpose |
| --- | --- | --- |
| `id` | Required | A short name your provider recognizes. Letters, digits, `_` and `-`. |
| `label` | The id | What the user sees when choosing a method. The page shows it as "Use (label) instead". |
| `prompt` | A generic line | The instruction above the code box. |
| `delivered` | `false` | `true` when the code has to be sent. The module calls `sendCode()` and shows a "Send a new code" button. |
| `numeric` | `true` | `true` when the code is digits only. Phones show a number pad, and spaces are removed before checking. |

The first method in the list is the one the user starts on. If it is a
delivered method, its code is sent as soon as the password is accepted.

### What your provider must do

The module keeps no per-user storage for two-factor codes, so it cannot do these
for you. They are not optional.

- **Lock a user out for a while after several wrong codes.** While locked,
  `verifyCode()` returns false even for the right code. The module only
  throttles by IP address, and someone who knows the password can always start
  again. Without a per-user lockout, a 6-digit code can be guessed.
- **Limit how many codes one user can be sent.** Without a limit, anyone who
  knows a password can make your application send text messages without end.
- **Make each code single use, give it an expiry, and cancel the old code when a
  new one is sent.**
- **Compare codes in constant time.**
- **Mask personal details in `label` and `prompt`.** Someone who only has the
  password can see them.

Copy `ITwoFactorProviderComplianceTest` from the module's test harness into your
own test suite. It checks the lockout and the send limit against your provider.

### How it behaves

- **A wrong code counts as a failed login attempt**, so the IP throttle and IP
  block apply to guessing. A correct password that is waiting for a code does
  not count as a failure. It leaves one audit row with the message "Password
  accepted, two-factor code required". That row is recorded as a success so it
  is not counted against the visitor. It does not mean anyone logged in.
- **A provider that fails refuses the login.** If your provider cannot be
  found, throws, or returns the wrong type, nobody can log in, including users
  without 2FA. This is deliberate: skipping a broken provider would silently
  turn 2FA off. To let people back in during an outage, set
  `twoFactor.provider` to an empty string and reinitialize the application.
- **A code that cannot be sent is not a failed login.** The page says so and the
  user can pick another method.
- **Remember-me skips the code.** The remember-me cookie is only saved after a
  code is accepted, so it proves this browser already passed 2FA. The user is
  asked again when the cookie expires or they log out. **Cookies saved before a
  user turned 2FA on still work**, so delete that user's remember-me tokens when
  they enroll (`rememberMeService.deleteByUserId()`).
- **Password reset does not skip the code.** A reset never logs the user in.
  Note that email as a user's only method is weak: whoever controls the mailbox
  can reset the password and read the emailed code.
- **Other ways in are yours to guard.** Code in your application that calls
  cbAuth's `login()` directly does not pass through the code page.
- **cbAuth events.** `preAuthentication` and `postAuthentication` fire when
  the password is posted, like for any other user. `preLogin` and `postLogin`
  fire only after the code is accepted. The same holds for a device code. See
  [cbAuth events](#cbauth-events).
- **Server-side sessions.** The pending login is kept in the same session
  storage cbAuth uses. Do not point cbAuth at cookie storage.
- **A passkey sign-in never asks for a code.** The module requires the passkey
  to verify the user (a PIN or biometric), so it is already two factors.
  `getMethods()` is not called for it.
- **A single sign-on asks for a code** like a password does. `getMethods()`
  receives `via: "sso"` instead of `"password"`, so your provider can skip the
  step for it (see "Single sign-on").
- **Logging out ends a pending login.** A login waiting on a code or a set-up
  page is cleared by `/login/logout/`, even when nobody is logged in yet.
- **A provider can add its own steps as methods.** The module only knows "a
  code from one of these methods". A provider can return any delivered method,
  and the code page handles it like the others. To email a code to users
  without 2FA when they use a new browser, turn on "Device verification"
  instead.

### Required set-up at login

Some applications require certain users to use 2FA. Without this feature, a
user who must use 2FA but has not set it up yet is logged in with the password
alone, and the application has to catch them afterwards. With it, the module
holds the login open while they set up a method on a page in the login layout.
Nobody is logged in until a method is on.

The steps are:

1. The user enters their password. Your provider lists a **proof method**
   for them, for example a code emailed to the account's own address. The code
   page asks for it like any other code. This stops someone who only stole
   the password from setting up their own authenticator app.
2. After the right code, the module sends the user to the set-up page.
3. The user picks a method, scans a QR code or enters a code that was sent,
   saves their recovery codes, and presses **Continue**.
4. The module asks your provider again. When set-up is done, the login ends and
   the user goes to the page they first asked for.

Turn it on with `enabled` and add two interfaces to your provider:
`ITwoFactorEnrolment` (who must set up) and `ITwoFactorEnrolmentSteps` (the
data the set-up page shows):

```cfc
"twoFactor": {
    "provider": "TwoFactorProvider@myapp",
    "enrolment": { "enabled": true }
}
```

```cfc
component
    implements="cblogin.interfaces.ITwoFactorProvider,cblogin.interfaces.ITwoFactorEnrolment,cblogin.interfaces.ITwoFactorEnrolmentSteps"
    singleton
{
    /**
     * True when this user must set up 2FA before the login can end.
     *
     * @user    The user who passed the first step.
     * @context How the user got this far. `via` is "password" or "sso".
     */
    boolean function requiresEnrolment( required any user, required struct context ) {
        // Throw if you cannot read the user's status. Never answer false then.
        return policy.mustUseTwoFactor( arguments.user ) && !hasConfirmedMethod( arguments.user );
    }

    // ... getMethods(), sendCode() and verifyCode() as above. For a user who must
    // set up 2FA, getMethods() returns the proof method.
    // ... getEnrolmentMethods(), startEnrolment() and confirmEnrolment(): see
    // "Let the module draw the set-up page" below.
}
```

Your provider must:

- **Return `true` or `false` and nothing else.** Any other value refuses the
  login. On Adobe ColdFusion, `return a && b` can return one of the operands
  (for example a number from `findNoCase()`), so write
  `return ( a && b ) ? true : false;`.
- **Throw when it cannot read the user's status.** Answering false logs the
  user in on the password alone.
- **Keep listing the proof method** while it is send-limited or locked out. If
  `getMethods()` returns nothing, the module sends the user back to the login
  form rather than skip the proof.
- **Skip the proof only when emailed codes are the only set-up you offer.**
  When `getMethods()` returns no methods and `requiresEnrolment()` returns true,
  the user goes straight to the set-up page after the password. Setting up
  email codes proves the mailbox anyway. With any other method on offer, that
  would let a stolen password add the thief's authenticator app.
- **Never count the proof code as a confirmed method.**

Copy `ITwoFactorEnrolmentComplianceTest` from the module's test harness into
your own test suite.

How it behaves:

- **Nothing is announced until the login ends.** An accepted proof code writes
  one audit row ("Two-factor code accepted (email-proof), set-up required"),
  recorded as a success so it does not count against the visitor's IP. A
  finished set-up announces a successful login: "Login Successful (two-factor
  set up)". A finish before set-up is done writes a failed audit row, which
  counts toward the IP throttle like any other failure, and is not announced.
- **Wrong set-up codes are not login attempts.** Your provider's lockout covers
  them.
- **The set-up page has a fixed time limit**
  (`twoFactor.enrolment.pendingSeconds`). Every screen says when it runs out.
  After it, the user starts again at the password form.
- **A provider that fails refuses the login**, the same as for codes.
- **Passkey sign-in and remember-me skip this step.** A passkey sign-in is
  already two factors, and a remember-me cookie logs the user straight in.
  Keep a check in your own application as a backstop for them, and for
  sessions that started before the requirement was added.

#### Let the module draw the set-up page

With `enabled` on and `event` empty, the module shows its own set-up page at
`/login/two-factor/setup/`, in the login layout and your theme. Your provider
returns plain data for it, never HTML, through
`cblogin.interfaces.ITwoFactorEnrolmentSteps`. Declaring `implements` is
optional: the module only calls the methods.

```cfc
/**
 * The methods this user can set up. `destination` is "" (nothing to ask),
 * "phone" (ask for a phone number first) or "email" (the account's address).
 * `recommended` methods are listed first; the rest sit under
 * "Use a different method".
 */
array function getEnrolmentMethods( required any user, required struct context ) {
    return [
        { "id": "totp", "label": "Authenticator app", "description": "Use an app such as 1Password.", "destination": "", "recommended": true },
        { "id": "sms", "label": "Text message", "description": "We text a code to your phone.", "destination": "phone", "recommended": false }
    ];
}

/**
 * Start setting up one method and return the step to show. Throw a type ending
 * in ".InvalidDestination" (its message is shown) for a phone number you refuse.
 */
struct function startEnrolment( required any user, required string methodId, string destination = "" ) {
    if ( arguments.methodId == "totp" ) {
        var secret = totp.generateSecret();
        // Keep the secret UNCONFIRMED until confirmEnrolment() accepts a code.
        return {
            "kind": "scan",
            "methodId": "totp",
            "secret": secret,
            "otpAuthUri": "otpauth://totp/MySite:#arguments.user.getUsername()#?secret=#secret#&issuer=MySite"
        };
    }
    // "sms": check the number, send a code, and return
    // { kind: "code", methodId: "sms", destination: "•••• 42", canResend: true, sent: true }
}

/**
 * Check the code for the method being set up. On success, turn the method on
 * and return any recovery codes to show once.
 */
struct function confirmEnrolment( required any user, required string methodId, required string code ) {
    return { "confirmed": false, "message": "", "recoveryCodes": [] };
}
```

A step has these keys:

| Key | Default | Purpose |
| --- | --- | --- |
| `kind` | Required | `scan` (show a QR code and the manual key) or `code` (a code was sent). |
| `methodId` | The method asked for | Must match the method asked for. |
| `title`, `prompt` | A generic line | The heading and the instruction above the code box. |
| `secret` | Empty | The manual key. Required for `scan`. |
| `otpAuthUri` | Empty | The `otpauth://` URI the QR code holds. Required for `scan`. |
| `destination` | Empty | Where the code went, **masked** ("•••• 42"). |
| `numeric` | `true` | Digits-only code: a number pad, and spaces are removed. |
| `canResend` | `false` | Show "Send a new code". It calls `startEnrolment()` again with the number the user typed. |
| `sent` | `false` | A code was just sent. |

How the page behaves:

- **The QR code is drawn in the browser** by a script the module serves
  itself. No outside service sees the secret, and a strict
  Content-Security-Policy (`default-src 'self'`) keeps working.
- **A wrong code shows the same QR code.** The module keeps the current step in
  the session, under the pending login's `enrolmentId`, until the code is
  confirmed, the user picks another method, logs out, or the sign-in expires.
  The typed phone number is kept there too, for "Send a new code"; only the
  masked one is shown.
- **Recovery codes are shown once**, straight from `confirmEnrolment()`, with
  Copy and Download buttons. They are never stored by the module. The user
  must tick "I have saved these codes" before Continue. With no recovery codes,
  the login ends as soon as the code is confirmed.
- **Every screen offers "Use a different account"**, a logout form that also
  ends the pending login.
- **A provider without the step methods keeps set-up off.** With `enabled` on
  and no `event`, the module checks for the three methods when the app starts
  and logs an error if any is missing. Required set-up then stays off, so
  held users are not locked out by a page that cannot work. (Set `event`, or
  add the methods.)
- **The page answers 404** when it is not the set-up page in use.
- **Change the look** by remapping `views.twoFactorSetupIndex` or shadowing
  `views/modules/cblogin/twofactorsetup/index.cfm` (see "View overrides").

Copy `ITwoFactorEnrolmentStepsComplianceTest` from the module's test harness
into your own test suite. It checks the shapes above, the `.InvalidDestination`
error, and that a method is only on once its code is confirmed.

#### Your own set-up page (optional)

Set `twoFactor.enrolment.event` to use your own page instead. It wins over the
module's page whenever it is set (this is how 4.2 worked), and your provider
then needs only `ITwoFactorEnrolment`:

```cfc
"twoFactor": {
    "provider": "TwoFactorProvider@myapp",
    "enrolment": { "event": "security.setup" }
}
```

Your set-up page runs before anyone is logged in, so it differs from your
account screens:

- **Get the user from `LoginService.getPendingEnrolment()`, never from cbAuth.**
  It returns `{}` when there is nothing to set up. Otherwise it returns
  `{ user, via, verifiedMethodId, enrolmentId, expiresAt }`. `verifiedMethodId`
  is the method whose code was accepted, and is empty when no code was asked
  for.
- **Pass `enrolmentId` back with every form**, and call
  `getPendingEnrolment( rc.enrolmentId )` on every post. That way a password
  typed in a second tab cannot switch the account between two set-up steps.
  Keep any session state of your own (a new secret, a phone number) under the
  same `enrolmentId`.
- **Do not mark the handler `secured`**, because the user is not logged in.
  Make every state-changing action POST-only.
- **Run the login security check.** Announce `onLoginSecurityCheck` at the
  start of each action, and stop when `prc.blocked` is true. Send
  `Cache-Control: no-store`, because the page can show a secret key.
- **Leave wrong set-up codes to your provider's lockout.** They are not login
  attempts.
- **Render under the login layout** with `applyLayout()` (see "Use the login
  layout from another module").
- **Make "Cancel" a logout form** (POST `/login/logout/`). Logging out ends the
  pending login.
- **End with a POST form to `/login/two-factor/finish/`** that carries
  `enrolmentId`. Finishing changes state, so it cannot be a link or a redirect.

```cfc
function index( event, rc, prc ) {
    announce( "onLoginSecurityCheck", {} );
    if ( prc.keyExists( "blocked" ) && prc.blocked ) { return; }

    prc.enrolment = loginService.getPendingEnrolment();
    if ( prc.enrolment.isEmpty() ) {
        relocate( "cblogin:main.index" );
        return;
    }

    event.setHTTPHeader( name = "Cache-Control", value = "no-store" );
    loginService.applyLayout( event, prc );
    event.setView( "security/setup" );
}
```

## Passkeys

A passkey lets a user sign in with a fingerprint, face or device PIN instead of
a password. It is off by default.

| Setting | Default | Purpose |
| --- | --- | --- |
| `passkeys.provider` | Empty | WireBox name of your `IPasskeyProvider`. Empty means no passkey button. |
| `passkeys.pendingSeconds` | `300` | How long an issued challenge stays valid. |

### Who does what

- **The login module** shows a "Sign in with a passkey" button under the login
  form, offers passkeys in the username field's autofill list, issues each
  challenge, and finishes the login at `/login/passkey/`. Throttling, audit,
  remember-me and the return target work as they do for a password.
- **Your provider** checks the passkey (the WebAuthn signature, origin and
  counter) and knows which user each passkey belongs to.
- **Your application** stores each user's passkeys and provides the account
  page where a user adds or removes one. **Nobody can sign in with a passkey
  until you build that page.** The module never registers a passkey.

The module ships no production provider. We recommend the
[cbpasskeys](https://forgebox.io/view/cbpasskeys) module as the verifier, with
the small adapter below. Use version 0.3.0 or later. It runs on Adobe 2023,
Lucee 6 and BoxLang 1 (BoxLang needs the `bx-compat-cfml` module).

### Write a provider

Create a singleton that implements `cblogin.interfaces.IPasskeyProvider`. This
adapter wraps cbpasskeys:

```cfc
component implements="cblogin.interfaces.IPasskeyProvider" singleton {

    property name="relyingParty" inject="RelyingParty@cbpasskeys";

    /**
     * Usernameless sign-in options with a fresh challenge.
     * cbLogin keeps the challenge itself, so the scratch struct is thrown away.
     */
    struct function getAuthenticationOptions() {
        return relyingParty.signInOptions( {} );
    }

    /**
     * Checks a passkey against the challenge cbLogin issued.
     *
     * @credential        The browser's PublicKeyCredential as JSON.
     * @expectedChallenge The challenge cbLogin issued (already removed from its session list).
     */
    struct function verifyAuthentication( required struct credential, required string expectedChallenge ) {

        // cbpasskeys reads the challenge from a session struct, so hand it one
        // that holds only the challenge cbLogin expects.
        var sessionData = { "passkeyChallenge" : { "sign-in" : {
            "value"   : arguments.expectedChallenge,
            "purpose" : "sign-in",
            "userId"  : "",
            "expires" : createObject( "java", "java.lang.System" ).currentTimeMillis() + 60000
        } } };

        var response = arguments.credential.response;

        try {
            var result = relyingParty.verify( sessionData, {
                "id"                : arguments.credential.id,
                "clientDataJSON"    : response.clientDataJSON,
                "authenticatorData" : response.authenticatorData,
                "signature"         : response.signature,
                "userHandle"        : response.keyExists( "userHandle" ) && !isNull( response.userHandle ) ? response.userHandle : ""
            } );
            return { "verified" : true, "userId" : result.userId, "userVerified" : result.userVerified, "reason" : "" };
        } catch ( "Passkeys.Invalid" e ) {
            // A refused passkey. The message goes to the audit log only.
            return { "verified" : false, "userId" : "", "userVerified" : false, "reason" : e.message };
        }
        // Anything else propagates: cbLogin treats it as an outage.
    }

}
```

Configure cbpasskeys for your site. Set these from configuration, never from
the request:

```cfc
moduleSettings = {
    cbpasskeys = {
        rpId             = "example.com",              // your domain; see the warning below
        rpName           = "Example",
        origins          = [ "https://example.com" ],  // list every origin explicitly
        userVerification = "required",                 // cbLogin refuses a sign-in without it
        residentKey      = "required",                 // needed for usernameless sign-in
        store            = { datasource = "myapp" }
    },
    cblogin = {
        passkeys = { provider = "PasskeyProvider@myapp" }
    }
};
```

Build your enrolment page with cbpasskeys' `registrationOptions()` and
`register()` and its `client/passkeys.js`. Protect the page like any other
account page (a cbSecurity rule, for example). The test harness has a working
example: `test-harness/handlers/Account.cfc`, its view and
`test-harness/includes/account-passkeys.js`.

### What your provider must do

- **Take `rpId` and the allowed origins from configuration.** Never derive them
  from the Host or X-Forwarded-Host header, which a client can forge.
- **Pick `rpId` once.** Every passkey is bound to it. Changing your domain later
  means every user must add their passkey again.
- **Require user verification**, both when a passkey is added and when it is
  used. cbLogin refuses a sign-in that does not report `userVerified: true`.
- **Return an empty `allowCredentials`**, so the options never name a user.
- **Return `verified: false` for a refused passkey and throw only when broken.**
  The first counts as a failed login attempt. The second refuses the login
  without counting it.

Copy `IPasskeyProviderComplianceTest` from the module's test harness into your
own test suite and override its helpers to point at your provider.

### How it behaves

- **The button appears only when it can work.** It is hidden until the browser
  shows it supports passkeys, so a visitor without JavaScript or WebAuthn just
  sees the password form.
- **Each attempt gets its own challenge.** The page asks
  `/login/passkey/options/` (POST) for one when the user clicks or when
  autofill starts. A challenge works once. Up to five can be open per session,
  so several tabs work.
- **A refused passkey counts as a failed login attempt.** The visitor sees one
  message for every reason, so nothing reveals whether an account exists. The
  reason (for example "bad signature") goes to the audit log.
- **A cancelled prompt is not an attempt.** Nothing is sent to the server.
- **A provider that fails while building options hides the button.** The
  password form keeps working. One that fails while checking a passkey refuses
  that sign-in and does not count it against the visitor.
- **No two-factor code and no human check.** A verified passkey is already two
  factors, and it cannot be guessed. The IP block still applies.
- **Remember-me works.** The checkbox on the login form applies to a passkey
  sign-in too.
- **Cross-site requests.** A forged POST cannot sign anyone in, because the
  passkey signs a challenge kept in the visitor's own session. Install
  OriginGuard to refuse such requests outright.

## Single sign-on

Single sign-on adds "Sign in with Google" (or another identity provider)
buttons under the login form. It is off by default.

| Setting | Default | Purpose |
| --- | --- | --- |
| `sso.provider` | Empty | WireBox name of your `ISsoProvider`. Empty means no buttons. |
| `sso.pendingSeconds` | `600` | How long a visitor has to finish signing in at the identity provider. |

### Who does what

- **The login module** shows one button per identity provider, sends the
  browser there from `/login/sso/start/` (POST), and finishes the login when
  the browser comes back to `/login/sso/callback/` (GET). It makes the one-time
  `state` value that ties the two together, keeps the return target in the
  session, and applies throttling, audit, the two-factor step and
  `canAuthenticate()` as it does for a password.
- **Your provider** speaks the identity provider's protocol and decides which of
  your users an outside account belongs to.

The module ships no production provider. The
[loginSso](https://forgebox.io/view/loginSso) module is one: it signs users in
with Google through OpenID Connect and links a Google account to an existing
user. Install it, configure Google, and set:

```cfc
moduleSettings = {
    cblogin = {
        sso = { provider = "SsoProvider@loginSso" }
    }
};
```

To write your own, implement `cblogin.interfaces.ISsoProvider`. Its three
methods and their rules are documented in that file. Copy
`ISsoProviderComplianceTest` from the module's test harness into your own test
suite and override its helpers to point at your provider.

### Register the callback URL

The identity provider only sends the browser back to a URL you registered with
it. Register exactly `https://<your host>/login/sso/callback/` (with your app's
path prefix, if any). It must match per host and scheme, so register each
environment separately.

The module builds that URL the same way it builds email links. **Set
`email.linkBaseUrl` in production**, especially behind a proxy. Without it the
URL is built from the request's Host header, which a client can forge (see
"Protect reset links").

### How it behaves

- **A refused sign-in counts as a failed login attempt.** That covers an
  unknown account, a cancelled sign-in, a `state` that does not match, and a
  replayed or expired callback. The visitor sees one message for every reason,
  so nothing reveals whether an account exists. The audit row names the
  provider as `sso:<id>`, with the reason as its message.
- **A broken provider refuses the sign-in without counting it.** That covers
  an identity provider outage and any unexpected error. A provider that fails
  while listing its buttons only hides them; the password form keeps working.
- **Each callback works once.** The pending sign-in is removed from the session
  before anything is checked, and `state` must match it exactly.
- **The two-factor step still applies.** A user with 2FA goes to the code page
  after the identity provider, and `getMethods()` receives `via: "sso"`. Return
  no methods for `via: "sso"` if you trust your identity provider's own second
  step.
- **No remember-me and no human check.** The identity provider runs its own
  checks. The IP block still applies.
- **The session cookie must be sent on the way back.** The identity provider
  returns the visitor with a top-level GET from its own site. A session cookie
  set to `SameSite=Strict` is not sent on that request, so every callback fails.
  Use `Lax` (the usual default).
- **Logging out is local.** It ends the session in your application only. The
  visitor stays signed in at the identity provider.
- **No device check.** Device verification applies to password sign-ins only.

## Device verification

Device verification protects users who never turn on two-factor login. After a
correct password, a user with **no second step** who signs in from a browser
they have not used before is emailed a 6-digit code. The right code finishes
the sign-in and marks the browser as known, so the next sign-in from it needs
the password only. It is off by default.

It is a device check, **not** two-factor login. A code sent by email is not a
second factor (NIST 800-63B), because whoever controls the mailbox can also
reset the password. It still stops someone who has only a leaked password.
The pages and emails never call it two-factor.

| Setting | Default | Purpose |
| --- | --- | --- |
| `deviceVerification.enabled` | `false` | Turns the check on. |
| `deviceVerification.store` | Empty | WireBox name of your `IDeviceStore`. Required when enabled. |
| `deviceVerification.rememberDays` | `365` | How long the known-device cookie lasts. |
| `deviceVerification.cookieName` | `cblogin_device` | The cookie's name: letters, digits, `_` and `-` only. |
| `deviceVerification.codeMinutes` | `10` | How long a code works. |
| `deviceVerification.maxCodesPerHour` | `5` | Codes one user can be sent per hour. Past it, the sign-in is refused until the hour passes. |
| `deviceVerification.emailSubject` | `Your sign-in code` | The code email's subject. |
| `deviceVerification.header`, `.title` | `Verify this device`, `Verify device` | The code page's heading and title. |

The code page is `/login/device/`, drawn from the `deviceChecksIndex` view key.
The email is the `emailDeviceCode` view key. Both can be overridden like any
other view (see "View overrides").

### Who does what

- **The login module** decides when to ask, makes and checks the code, emails
  it to the user's username, shows the code page and sets the known-device
  cookie.
- **Your store** keeps the known devices and counts the codes each user was
  sent. Implement `cblogin.interfaces.IDeviceStore`; its six methods and their
  rules are documented in that file. Copy `IDeviceStoreComplianceTest` from the
  module's test harness into your own test suite and point `getSubject()` at
  your store.

A database table for known devices needs these columns:

| Column | Details |
| --- | --- |
| `id` | The device id the module passes as `meta.id` (a UUID string) |
| `userId` | Your user's id |
| `tokenHash` | String, length 64 (a SHA-256 hex hash). Never the token itself. |
| `createdDate` | Timestamp |
| `lastSeenDate` | Timestamp, updated by `isKnown()` |

Index `userId` and `tokenHash` together. Code sends need a second table, or a
cache, of `( userId, sentDate )` rows. Delete devices whose `lastSeenDate` is
older than `rememberDays`, and sends older than an hour, from a scheduled task:
the browser forgets an old cookie, but the store does not.

### Revoke devices after a password change

A password reset through the module (`/login/update/`) removes every known
device of that user, so their next sign-in from any browser asks for a code.
**A password-change screen in your own application must do the same:**

```cfc
getInstance( "LoginService@cblogin" ).revokeKnownDevices( user );
```

It returns `true` when the devices were removed, and `false` (with an error
logged) when no store is set or the store failed. It never undoes the new
password. For a "Devices" screen, call your store's `list()` and `revoke()`
directly.

### How it behaves

- **Who is asked.** Only a password sign-in by a user who has no two-factor
  methods (or when no two-factor provider is set). A two-factor user gets the
  two-factor code instead. Remember-me recall, passkeys and single sign-on are
  never asked: they do not use the password.
- **Known devices.** The cookie holds a random 256-bit token; your store gets
  only its hash. It is `HttpOnly`, `Secure` and `SameSite=Lax`. It is checked
  against the user who is signing in, so another account's cookie does not
  count. A new cookie is made on every verified sign-in; a cookie already in the
  browser is never reused. On a browser shared by two accounts, the last one to
  verify is the known one. IP addresses and location are not used.
- **Codes.** A code works once, expires after `codeMinutes`, and allows five
  wrong tries before the sign-in ends and the password must be entered again.
  "Send a new code" replaces the code, with five fresh tries. Only the code's
  hash is kept, in the session. The code never appears in a log or audit row.
- **Throttling.** Every wrong code counts as a failed login attempt, so the IP
  throttle applies to guessing. Sending a code does not, so an office behind
  one IP address is not blocked on the day you turn the feature on.
  `maxCodesPerHour` limits sends per user instead, in your store, so it holds
  across sessions.
- **When the email cannot be sent, the user is let in.** The module logs an
  error and writes an audit row ("Device check skipped: ..."). A broken mailer
  must not lock every user out. This only works when your mailer reports the
  failure: **a spooled or queued mailer always reports success**, so the user
  waits for a code that never comes. The same happens, with an error logged,
  for a user whose username is not an email address.
- **Too many codes refuses the sign-in.** Past `maxCodesPerHour`, the password
  form says to try again later. Letting the user in would make the limit a way
  around the check.
- **A broken store.** If `isKnown()` fails, the browser is treated as new and
  the user is asked for a code. If `recordCodeSent()` fails, the code is sent
  without a limit. If `remember()` fails, the sign-in finishes without a cookie.
  Each is logged as an error.
- **A missing store setting** throws `login.MissingDeviceStore` on the first
  login request, like a missing audit service. At startup, an error is logged
  when the feature is on but the store, the mail service or an email username
  type is missing.
- **On the day you turn it on, every user gets a code**, because no browser is
  known yet. Make sure your mailer can take the burst.
- **Plain-HTTP hosts drop the cookie.** Browsers keep a `Secure` cookie on
  `https://` and on `http://localhost`. On any other plain-HTTP host, every
  sign-in asks for a code.
- **Logging out ends a pending sign-in**, as for two-factor.
- **A new sign-in is not announced to the user.** Listen for `onDeviceVerified`
  (see "Interception points") to send your own "new sign-in" email.

## Response security headers

These headers are sent on every page that renders the login layout.

| Setting | Default | Purpose |
| --- | --- | --- |
| `securityHeaders.contentSecurityPolicy` | Empty | Value for `Content-Security-Policy`. Empty means the module sends none. |
| `securityHeaders.frameOptions` | `SAMEORIGIN` | Value for `X-Frame-Options`. Accepts `DENY` or `SAMEORIGIN`. |
| `securityHeaders.referrerPolicy` | `strict-origin` | Value for `Referrer-Policy`. Accepts any standard policy token. |

Set a value to an empty string to stop sending that header. Do that in any
application that already sends its own security headers, such as one using
cbSecurity's `securityHeaders` feature:

```cfc
"cblogin": {
    "securityHeaders": {
        "frameOptions"   : "",
        "referrerPolicy" : ""
    }
}
```

The module ships no Content-Security-Policy because only your application knows
which script, style and frame sources its login page needs. The module serves
all of its own scripts, styles and fonts, so its pages work under
`default-src 'self'`. That includes the color-mode boot script, which is a file
served by the module and needs only `script-src 'self'` (no inline script and no
nonce). Add `style-src 'unsafe-inline'` when `styling.accent` is set, because
the accent colors are printed in an inline `<style data-login-accent>` tag.
Without it the page still works and keeps the default accent. Also add
whatever your human verifier's provider needs (usually a `script-src` and a
`frame-src` entry). A theme provider's `headMarkup` may need more sources, and
those are yours to add.

## Remember-me

Remember-me is optional and requires the separate `rememberMe` module:

```bash
box install rememberMe
```

| Setting | Default | Purpose |
| --- | --- | --- |
| `rememberMe.enabled` | `false` | Shows the checkbox and remembers selected users. |
| `rememberMe.label` | `Remember Me` | Checkbox label. |
| `rememberMeService` | Empty | WireBox name of the remember-me service. |

Configure both modules:

```cfc
moduleSettings = {
    "rememberMe": {
        "userServiceClass": "UserService",
        "tokenEncryptKey": "${REMEMBER_ME_KEY}",
        "days": 30
    },
    "cblogin": {
        "rememberMeService": "rememberMeService@rememberMe",
        "rememberMe": {
            "enabled": true,
            "label": "Remember Me"
        }
    }
};
```

Keep the encryption key in an environment variable or another secret store.
Remembered users are recalled before host security firewalls run.

### Failure behavior

Remember-me failures do not stop login, logout, or page requests. Users must log
in manually while the service is down. The module logs each error under the
`models.LoginService` category.

An invalid or expired token is removed. A storage error or missing service
registration in WireBox leaves the cookie in place. This lets the module try
recall again after the service recovers.

## Themes and branding

Out of the box, the login pages use the [Nocturne UI kit](https://github.com/homestar9/nocturne-ui)
with Inter and JetBrains Mono fonts. The module ships one stylesheet for this look
and builds it with the class prefix `login` and the token prefix `ntn`.

You have three ways to change the look. Pick the lightest one that works:

1. **Settings.** Pick a color mode, a palette or a brand color (this section).
2. **Your own CSS.** Override the kit's `--ntn-*` tokens in
   `styling.additionalStylesheet`.
3. **A theme provider.** If your application already uses Nocturne, let your own
   code hand the login pages its prefix and stylesheets. See
   [Use your application's theme](#use-your-applications-theme).

| Setting | Default | Purpose |
| --- | --- | --- |
| `styling.theme` | `auto` | Color mode: `auto`, `light`, `dark` or `unstyled`. |
| `styling.palette` | Empty | A bundled accent palette: `amber`, `emerald`, `mono` or `synthwave`. Empty keeps the kit's violet. |
| `styling.accent` | Empty | A brand color as `#rgb`, `#rrggbb` or `oklch(L C H)`. Wins over `palette`. |
| `styling.additionalStylesheet` | Empty | Loads a host stylesheet after the module CSS. |
| `styling.logo` | Empty | Displays a host logo above the form. |
| `styling.showBadge` | `false` | Shows the `Secured by ColdBox Auth` badge. |
| `themeProvider` | Empty | WireBox name of an `ILoginThemeProvider`. See below. |

The simplest branding configuration is:

```cfc
"cblogin": {
    "styling": {
        "theme": "auto",
        "accent": "#6f42c1",
        "logo": "/includes/images/logo.svg"
    }
}
```

### Color mode

| `styling.theme` | Appearance |
| --- | --- |
| `auto` | Follows the visitor's operating system and changes live when they switch. A visitor with JavaScript turned off gets light. |
| `light` | Always light. |
| `dark` | Always dark. |
| `unstyled` | The module sends no CSS at all. Your application supplies all of it. |

An unknown value falls back to `auto` and logs one warning.

These 2.x values still work, and each logs one warning:

| Old value | Now means |
| --- | --- |
| `simpleAuto`, `simpleLight`, `simpleDark` | `auto`, `light`, `dark` |
| `none` | `auto`. The `--login-*` tokens that `none` relied on are gone. Restyle with `additionalStylesheet` and the `--ntn-*` tokens, or use `unstyled`. |

### Palette and accent

`styling.palette` swaps the kit's violet accent for one of its bundled palettes.
The module checks the name against the palettes that were actually built into
its Vite manifest. An unknown name is ignored and logs a warning.

`styling.accent` is the one-line brand shortcut:

```cfc
"styling": { "accent": "#0b7285" }
// or
"styling": { "accent": "oklch(0.62 0.17 250)" }
```

The server turns your color into the kit's whole accent ramp, picks text that is
readable on top of it (it checks WCAG contrast), and prints the result in an
inline `<style data-login-accent>` tag. Your string is never copied into the
page, only the computed colors.

Things to know:

- Only `#rgb`, `#rrggbb` and `oklch(L C H)` are accepted. Other syntaxes such as
  `rgb()`, `hsl()` and named colors are ignored with a warning. (2.x accepted
  them.)
- The inline style needs `style-src 'unsafe-inline'` in your Content Security
  Policy. Without it the page still works and keeps the default accent.
- `accent` wins over `palette` when both are set.

### What loads, in order

The login layout puts these in `<head>`, and later items win over earlier ones:

1. **The color-mode boot script** (`includes/boot/mode-boot.js`). A small
   blocking script served by the module. It sets light or dark before the first
   paint so the page never flashes the wrong mode. It needs only
   `script-src 'self'`.
2. The Vite dev-client (development only).
3. The kit and module stylesheet (skipped for `unstyled`).
4. The palette stylesheet, when `styling.palette` is set.
5. The inline accent style, when `styling.accent` is set.
6. `styling.additionalStylesheet`.
7. Stylesheets that handlers queued in `prc.styles`.
8. Output from the `onLoginLayoutHead` interception point. This stays last.
9. The human verifier's head markup.

Under a theme provider, the kit, palette and accent are replaced by the
provider's own markup. See below.

### Restyle with your own CSS

Point `styling.additionalStylesheet` at a file that overrides the kit's
`--ntn-*` custom properties. The kit sets its dark values on `:root` and its
light values on `[data-theme="light"]`, so scope a color override to the mode
you mean:

```css
[data-theme="light"] {
    --ntn-bg-app: #f5f4ff;
    --ntn-text-primary: #211f2b;
}

[data-theme="dark"] {
    --ntn-bg-app: #14121c;
}
```

Values that do not change with the mode, such as fonts and radii, can go on
`:root`. The full list of tokens is in the kit's `dist/tokens.css`
(`node_modules/@homestar9/nocturne-ui/dist/tokens.css` in the module's
repository).

For a plain brand color, prefer `styling.accent`. It builds the whole ramp and
the readable text color for you.

#### If you used the 2.x `--login-*` properties

All `--login-*` custom properties are gone. These are the nearest replacements:

| Old property | Nearest replacement |
| --- | --- |
| `--login-accent` | `--ntn-accent-600`. Better: set `styling.accent`. |
| `--login-accent-ink` | `--ntn-accent-fg` |
| `--login-bg` | `--ntn-bg-app` |
| `--login-fg` | `--ntn-text-primary` |
| `--login-muted` | `--ntn-text-muted` |
| `--login-card-bg` | `--ntn-surface-1` |
| `--login-input-bg`, `--login-input-fg` | `--ntn-surface-2`, `--ntn-text-primary` |
| `--login-input-border` | `--ntn-border-default` |
| `--login-error`, `--login-success`, `--login-warning` | `--ntn-danger-500`, `--ntn-success-500`, `--ntn-warning-500` |
| `--login-accent-ring`, `--login-error-ring` | `--ntn-ring-focus` (fields), `--ntn-focus-outline` (other controls) |
| `--login-font-sans`, `--login-font-mono` | `--ntn-font-sans`, `--ntn-font-mono` |

The names are not one to one. Check the result in both color modes.

### Change the fonts

The module ships Inter for interface text and JetBrains Mono for code-style text.
Both are served by the module itself, so no request goes to Google or any other
third party.

Change either one with a custom property in your `additionalStylesheet`:

```css
:root {
    --ntn-font-sans: "Source Sans 3", system-ui, sans-serif;
    --ntn-font-mono: "IBM Plex Mono", ui-monospace, monospace;
}
```

Overriding a font costs nothing. A browser downloads a font file only when
something on the page is rendered in it, so the shipped fonts are never
requested once your own font takes over. With `unstyled`, the module ships no
CSS, so there is nothing to override.

### Browser support

The kit uses `:has()`, `color-mix()` and `oklch()`. All current versions of
Chrome, Edge, Firefox and Safari support them. Older browsers may show a
partly styled page.

### Color-mode attributes on `<html>`

The layout prints these attributes so the boot script and your own CSS can read
them:

| Attribute | Meaning |
| --- | --- |
| `data-theme` | The current mode. The server always prints `light` or `dark`, never `auto`. |
| `data-theme-name` | The theme's name (`login` standalone). |
| `data-theme-modes` | Supported modes, such as `light dark`. |
| `data-theme-default` | `auto`, `light` or `dark`: the mode used before a visitor chooses. |
| `data-theme-user` | `on` when a saved visitor choice applies, otherwise `off`. |
| `data-mode-key` | The `localStorage` key holding that choice. Empty means none. |
| `data-mode-legacy-key` | An older key the boot script migrates once. |
| `data-theme-prefix` | The class prefix (`login` standalone). |

Bootstrap's `data-bs-theme` is gone.

### Use your application's theme

If your application already uses Nocturne under its own class prefix, the login
pages can match it exactly. Write a component that implements
`cblogin.interfaces.ILoginThemeProvider` and name it in the top-level
`themeProvider` setting:

```cfc
"cblogin": {
    "themeProvider": "AppLoginTheme@myApp"
}
```

```cfc
component singleton implements="cblogin.interfaces.ILoginThemeProvider" {

    struct function getLoginTheme( required any event ) {
        return {
            "prefix"         : "app",
            "name"           : "app",
            "modes"          : "dark light",
            "modeStorageKey" : "app-mode",
            "allowUserMode"  : true,
            "headMarkup"     : '<link rel="stylesheet" href="/includes/app.css">'
        };
    }

}
```

The module calls `getLoginTheme()` once per request. Every key is optional
except `prefix`. The module checks each value and ignores keys it does not know.

| Key | Meaning |
| --- | --- |
| `prefix` | **Required.** The class prefix your CSS uses. Lowercase letters and digits, starting with a letter (`^[a-z][a-z0-9]*$`). |
| `name` | Printed as `<html data-theme-name>`. Your CSS can scope rules on it. Default: the prefix. |
| `modes` | Supported color modes, first one preferred: `"dark light"`, `"light dark"`, `"dark"` or `"light"`. Default `"light dark"`. |
| `defaultMode` | `auto`, `light` or `dark`: the mode before the visitor chooses. Default `auto`. |
| `initialMode` | The mode the server prints in `data-theme` (`light` or `dark`, one of `modes`). The boot script corrects it before paint. Default: the first of `modes`. |
| `allowUserMode` | Whether a choice saved in `localStorage` applies. Default `false`. |
| `modeStorageKey` | The `localStorage` key for that choice, such as `app-mode`. Default: none. |
| `legacyModeKey` | An older key the boot script migrates once. |
| `headMarkup` | **Trusted raw HTML** printed in `<head>` after the module CSS: your stylesheets, palette, skin and accent. It is printed as is, so build it only from your own code, never from user input. |
| `htmlAttributes` | A struct of extra `<html>` attributes. Names must look like `data-something` and values must be simple. `data-theme*`, `data-mode-*` and `data-login-*` are reserved. |
| `logo` | Logo URL for the brand area. Default: `styling.logo`. |
| `shipModuleCss` | `false` skips the module's own small stylesheet. Default `true`. |

What changes under a provider:

- The module ships `login.scss` only: its own page frame, brand and badge
  blocks. These read the kit's `--ntn-*` tokens with fallbacks. Your
  `headMarkup` follows it.
- The module ships no kit, palette or accent of its own. `styling.palette` and
  `styling.accent` have no effect.
- `styling.theme = "unstyled"` drops the module CSS, but your `headMarkup` is
  still printed, because it is your own choice.
- `styling.additionalStylesheet` still loads after `headMarkup`.

A broken provider never locks anyone out. If the component cannot be resolved,
throws, returns something other than a struct, or returns no valid `prefix`, the
module logs the problem once and renders the standalone look. An empty struct
also means "use the standalone look for this request".

To check your provider, copy
`test-harness/tests/specs/unit/interfaces/ILoginThemeProviderComplianceTest.cfc`
into your own test suite and override `getSubject()` to return your component.
The module's own tests use `MockThemeProvider@cblogin` as the example subject.

### Purge your own kit CSS

Skip this if you do not purge CSS. If your build removes unused CSS from your
own copy of the Nocturne kit, it will also remove the classes the login pages
need, because it cannot see them. The login templates are not scannable from an
installed package (no `resources/` folder, and the JavaScript is minified).

Feed it the class manifest the module ships instead:
`includes/purge/login-classes.json`. It lists the kit classes the login pages
use, the runtime attributes and the safelist entries. With PurgeCSS and the
prefix `app`:

```js
// vite.config.js (or wherever you build your PurgeCSS options)
import fs from "node:fs";

const login = JSON.parse(
    fs.readFileSync("modules/cblogin/includes/purge/login-classes.json", "utf8")
);

// Merge these into the options you pass to @fullhuman/postcss-purgecss
// (or to new PurgeCSS().purge()).
const purgeOptions = {
    content: [
        // ...your own templates...
        {
            raw: login.kitClasses.map((c) => "app-" + c).join(" "),
            extension: "html"
        }
    ],
    dynamicAttributes: [...login.attributes /* , ...your own */],
    safelist: { standard: login.safelist /* [":has", ":not", ":autofill", ":-webkit-autofill"] */ }
};
```

Two warnings:

- Keep every safelist entry. Without `:has` and `:not`, PurgeCSS drops the
  kit's button hover and invalid-field rules. Without `:autofill` and
  `:-webkit-autofill`, it drops the rule that keeps autofilled inputs clear,
  and Chrome paints its autofill colour as a small box inside the field.
- Never purge palette files with `variables: true`. The checkbox tick reads
  `--ntn-check-mark-ink`, which nothing in the bundle reads, so PurgeCSS would
  remove it.

### Login forms inside host pages

`handlers/Widgets.cfc` can render the login form inside one of your own pages.
That page must load the kit CSS itself (or the module's built `standalone.scss`
stylesheet). The form's JavaScript assumes the prefix `login` unless
`<html data-theme-prefix="...">` says otherwise, so set that attribute if your
page uses another prefix.

## View overrides

Use the lightest customization that solves the problem.

### Shadow a module view

Place a same-named view under your host application's
`views/modules/cblogin/` folder:

```text
views/modules/cblogin/main/_form.cfm
views/modules/cblogin/errors/onMissingPage.cfm
```

This is the easiest way to replace a shipped view. A plain
`views/main/_form.cfm` does not shadow the module's own copy.

### Write markup for the kit

The shipped views use Nocturne kit blocks, and they write each class with the
active prefix. Start your view with the prefix and use it in every kit class:

```cfm
<cfset p = prc.theme.prefix>

<div class="#p#-card">
    <div class="#p#-field">
        <label class="#p#-field__label" for="username">Email</label>
        <span class="#p#-field__control">
            <input type="email" id="username" name="username" placeholder=" ">
        </span>
    </div>
    <button type="submit" class="#p#-btn #p#-btn--primary">Log In</button>
</div>
```

Standalone, `#p#-card` becomes `login-card`. Under a theme provider with the
prefix `app`, it becomes `app-card`. The module's own blocks (page frame, brand,
messages) are always named `login-*`. The kit's class reference is
`node_modules/@homestar9/nocturne-ui/skill/components.md` in the module's
repository.

Keep these in mind:

- Logout must stay a POST form. A link sends a GET and gets a 405.
- The shipped CSS is trimmed to the kit classes the shipped views use. If your
  override uses a kit block the shipped views do not, such as a table or a
  badge, the standalone build has no CSS for it. Load that CSS yourself through
  `styling.additionalStylesheet`.

### Remap a view

Point a view key at another module-relative view:

```cfc
"cblogin": {
    "views": {
        "mainForm": "account/customLoginForm",
        "emailReset": "account/emails/passwordReset"
    }
}
```

Available keys and defaults:

| Key | Default |
| --- | --- |
| `views.layout` | `main` |
| `views.mainIndex` | `main/index` |
| `views.mainForm` | `main/_form` |
| `views.mainAlready` | `main/_already` |
| `views.resetIndex` | `reset/index` |
| `views.resetForm` | `reset/_form` |
| `views.updateIndex` | `update/index` |
| `views.twoFactorIndex` | `twofactor/index` |
| `views.twoFactorSetupIndex` | `twofactorsetup/index` |
| `views.mainPasskey` | `main/_passkey` |
| `views.mainSso` | `main/_sso` |
| `views.errorsOnBlockedRequest` | `errors/onBlockedRequest` |
| `views.errorsOnMissingPage` | `errors/onMissingPage` |
| `views.emailReset` | `emails/passwordReset` |
| `views.emailUpdated` | `emails/passwordUpdated` |
| `views.deviceChecksIndex` | `devicechecks/index` |
| `views.emailDeviceCode` | `emails/deviceCode` |

An unknown key passed to the module's view lookup throws
`login.UnknownViewConfigKey`.

## Audit schema reference

The module ships no audit backend, so it creates no tables. The qb reference
implementation in
[Provide an audit service](../readme.md#4-provide-an-audit-service) expects
the two tables below. A custom audit service owns its own storage and can
ignore this section.

### `loginAttempt`

| Column | Details |
| --- | --- |
| `id` | Auto-incrementing primary key |
| `createdDate` | Timestamp |
| `modifiedDate` | Timestamp |
| `ipAddress` | String, length 50 |
| `username` | String, length 255 |
| `success` | Boolean, default false |
| `event` | Nullable string, length 100 |
| `message` | Nullable string, length 1000 |

The table has separate indexes on `username` and `ipAddress`.

### `blockedIp`

| Column | Details |
| --- | --- |
| `id` | Auto-incrementing primary key |
| `createdDate` | Timestamp |
| `modifiedDate` | Timestamp |
| `unblockDate` | Timestamp |
| `ipAddress` | String, length 50 |

The table has an index on `ipAddress`.

To store audit data in a database other than the application default, pass
`options = { "datasource": "yourDatasource" }` to each qb call in your
implementation.

## Interception points

The module announces seven events. Listen for any of them in your own interceptor.

| Name | When it fires | Data | Typical use |
| --- | --- | --- | --- |
| `onLoginSecurityCheck` | Before every login, reset, update, passkey and device-code request | `{}` | Add your own request gates, such as a geo block or maintenance mode. |
| `onLoginAttempt` | After every login submit, every wrong two-factor or device code and every passkey sign-in. `username` is empty for a refused passkey | `{ username, success, message }` | Notify on suspicious activity. |
| `onDeviceVerified` | Once, after a device code is accepted and the browser is stored as known (not when the store failed) | `{ user, deviceId, ip }` | Email the user a "new sign-in" notice. |
| `onPasswordResetAttempt` | After every reset request, including one that failed validation or the human check. `success` is always `false`, so reset emails are throttled like failed logins | `{ emailAddress, success, message }` | Audit, or rate-limit by email address. |
| `onPasswordUpdateAttempt` | After a reset-key failure or a successful password update | `{ emailAddress, success, message }` | Audit, or force a fresh two-factor enrolment. |
| `onLogOut` | When a visitor logs out | `{ username, success, message }` | Clean up session-scoped state. |
| `onLoginLayoutHead` | Inside `<head>` of the login layout, after every module stylesheet | `{}` | Add meta tags, analytics or inline style overrides. |

The event data never contains a reset key or reset link.

### cbAuth events

The module checks the password itself, once, through your user service's
`isValidCredentials()`. It never calls cbAuth's `authenticate()`, so it
announces cbAuth's own events with cbAuth's names and data:

| Name | When it fires | Data |
| --- | --- | --- |
| `preAuthentication` | Every password submit that passes validation and the human check | `{ username, password }` |
| `onInvalidCredentials` | A wrong password | `{ username, password }` |
| `postAuthentication` | A right password, also when a second step follows and also for a user `canAuthenticate()` then refuses | `{ user, username, password, sessionStorage, requestStorage }` |

`postAuthentication` means "the password was right", not "logged in". cbAuth's
`login()` announces `preLogin` and `postLogin` when someone is actually logged
in, by any way in: a password, remember-me, a two-factor or device code, a
passkey or single sign-on. A user refused by `canAuthenticate()` is never logged
in, so they get no `preLogin`, `postLogin` or logout events.

## Use the login layout from another module

Another module can render its own event under the login layout, for example
email-verification screens that should look like the login page. Call
`LoginService.applyLayout( event, prc )` instead of copying the layout. Check
that the method exists first, so an older install falls back gracefully:

```cfc
// In your handler
if ( wirebox.containsInstance( "LoginService@cblogin" )
     && structKeyExists( wirebox.getInstance( "LoginService@cblogin" ), "applyLayout" ) ) {
    wirebox.getInstance( "LoginService@cblogin" ).applyLayout( event, prc );
} else {
    event.setLayout( "Main" ); // your own layout
}
```

`applyLayout()` sets the layout, asks your theme provider (if any), publishes
`prc.settings`, `prc.theme` and `prc.securityHeaders`, sends the security
headers, and sets up `prc.scripts` and `prc.styles`. Write your view with the
kit markup and `p = prc.theme.prefix` (see "Write markup for the kit").

To load your own script, append its URL to `prc.scripts`. A plain string is
loaded as a classic script. An ES module, such as your module's Vite bundle,
needs a struct:

```cfc
prc.scripts.append( { "src" : mixr( moduleName = "mymodule" ).bundle( "resources/js/setup.js" ).js, "type" : "module" } );
```

A plain `event.setLayout( "cblogin" )` does not work from another module.
`setLayout()` looks inside the calling module, and the login layout file is
named `Main.cfm`.

## Error and asset settings

| Setting | Default | Purpose |
| --- | --- | --- |
| `errors.onInvalidRoute` | `cblogin:errors.notFound` | Host-facing setting for invalid-route handling. |
| `mixr.driver` | `vite` | Asset driver used by the login layout. |
| `mixr.manifestPath` | `/includes/vite-manifest.json` | Production Vite manifest. |
| `mixr.buildPath` | `/includes` | Compiled asset root. |
| `mixr.hotFilePath` | `/includes/hot` | Vite development-server marker. |
| `mixr.devMode` | `ENVIRONMENT == development` | Enables Vite development behavior. |

Most host applications should not override the Mixr settings. The published
package already includes production assets and its Vite manifest.
