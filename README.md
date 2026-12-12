# cbLogin

![cbLogin Logo](https://github.com/homestar9/cblogin/blob/master/cblogin-logo.webp?raw=true)

cbLogin is a ColdBox module that adds a ready-to-use login screen and password
reset flow to an existing application. It uses
[cbAuth](https://forgebox.io/view/cbauth) to verify credentials while your
application remains in control of users, passwords, and account rules.

The module gives you:

- A login form at `/login/`
- Password reset request and update screens
- Reset and password-changed emails
- Login attempt auditing and IP-based throttling
- Safe return-to-page redirects after login
- Optional remember-me and human verification
- An optional two-factor step (authenticator app, text message, or email codes
  from a provider you supply), with optional required set-up before the first
  login ends
- Optional passkey sign-in (fingerprint, face or device PIN), checked by a
  provider you supply
- Optional single sign-on ("Sign in with Google"), through a provider you
  supply or the companion `loginSso` module
- A ready-made look built on the Nocturne UI kit, in light, dark, or automatic
  color mode, with palettes, a brand color, and room for your own theme

## What your application provides

Login does not create or manage your users. Your host application provides:

- A cbAuth user service that verifies credentials and retrieves users
- A User CFC that implements the login module's user contract
- An audit service that records login attempts and IP blocks. The module
  ships the interface plus copy-paste reference code, but no implementation.
- A password hashing service
- An outbound mail server for password reset emails

The module installs cbAuth, cbMailServices, Mixr, cbValidation, and
cbMessageBox as dependencies. You configure these modules inside your host
application.

For a basic login, the User, user service, audit service, and password service
are required. Password reset also needs working mail delivery and persistent
reset fields on the User. Remember-me, human verification, cbSecurity
integration, and custom themes are optional.

## Before you begin

You should have:

- An existing ColdBox application on Adobe ColdFusion 2023, Lucee 6, or
  BoxLang 1 (Lucee 5 is no longer supported)
- CommandBox installed
- A configured application datasource
- A users table or another user store
- A secure password hashing and comparison service
- SMTP or another cbMailServices provider if you want password resets

## Install

Run these commands from the root of your ColdBox application:

```bash
box install cblogin
box install originguard
```

[OriginGuard](https://github.com/homestar9/originguard) is strongly
recommended. It protects the module's POST-only actions from forged HTTP
method values and adds cross-origin request protection. Login does not install
it automatically.

## How login fits into your application

The login module does not replace cbAuth. It gives cbAuth a user interface and
coordinates the work around authentication.

When a visitor submits the login form:

1. The module validates the submitted username and password.
2. cbAuth asks your user service whether the credentials are valid.
3. cbAuth retrieves the matching User and starts the authenticated session.
4. Login calls `user.canAuthenticate()` to apply your account rules.
5. The attempt is written to the audit service.
6. A successful user is redirected to the requested page or your configured
   landing event.

`canAuthenticate()` is deliberately separate from password checking. For
example, a user can enter the correct password but still be denied because
their email is unverified or their account is suspended. When that happens,
the module immediately ends the cbAuth session and sends the visitor to
`relocate.onAuthenticationDenied`.

Password reset uses the same User and user service, but it does not ask cbAuth
to verify the old password. The expiring, single-use reset key authorizes the
change. Your User must persist the key, hash the new password, and invalidate
the key after it is used.

## Quick start

### 1. Configure the modules

Add the following settings to `config/ColdBox.cfc`. Replace the example service
name, email address, and landing event with values from your application.

```cfc
moduleSettings = {
    "cbauth": {
        "userServiceClass": "UserService"
    },
    "quick": {
        "defaultGrammar": "AutoDiscover@qb"
    },
    "qb": {
        "defaultGrammar": "AutoDiscover@qb"
    },
    "cblogin": {
        "auditService": "LoginAuditService",
        "email": {
            "from": "support@example.com"
        },
        "relocate": {
            "onLogin":  "dashboard.index",
            "onLogOut": "login."
        }
    }
};
```

Partial setting groups are supported. You only need to include values that
differ from the defaults.

Two notes on this example:

- The `quick` and `qb` blocks belong to this example application, which uses
  Quick ORM. The login module itself does not install or require qb.
- `auditService` names the audit component you will create in step 4. It is
  required. Without it the login page throws a `login.MissingAuditService`
  error.

### 2. Connect your User

The following example uses Quick. Adjust the table and column names to match
your application.

`PasswordService` is a placeholder for your application's password hashing
service. It must hash new passwords and compare a plain-text login attempt with
a stored hash. Never store the submitted password directly.

```cfc
component
    extends="quick.models.BaseEntity"
    table="users"
    implements="cbauth.interfaces.IAuthUser,cblogin.interfaces.ILoginUser"
    accessors="true"
{
    property name="id";
    property name="emailAddress";
    property name="passwordHash";
    property name="firstName";
    property name="emailVerified" type="boolean";
    property name="isSuspended" type="boolean";
    property name="passwordResetKey";
    property name="passwordResetExpirationDate";

    property name="passwordService" inject="PasswordService" persistent="false";

    /**
     * Return the identifier entered on the login form.
     */
    string function getUsername() {
        return getEmailAddress();
    }

    /**
     * Return the name shown in the logged-in panel and emails.
     */
    string function getDisplayName() {
        return len( getFirstName() ) ? getFirstName() : getUsername();
    }

    /**
     * Apply application-specific account rules after credentials pass.
     */
    boolean function canAuthenticate() {
        return getEmailVerified() && !getIsSuspended();
    }

    /**
     * Report whether the email address is verified.
     */
    boolean function isEmailVerified() {
        return getEmailVerified();
    }

    /**
     * Create and persist a single-use reset key.
     *
     * @expirationDate Date and time when the key expires.
     */
    string function createPasswordResetKey( required date expirationDate ) {
        var key = lCase( hash( generateSecretKey( "AES", 256 ), "SHA-256" ) );
        setPasswordResetKey( key );
        setPasswordResetExpirationDate( arguments.expirationDate );
        save();
        return key;
    }

    /**
     * Accept only a matching, unexpired reset key.
     *
     * @key Key supplied by the reset link.
     */
    boolean function isValidPasswordResetKey( required string key ) {
        return (
            len( getPasswordResetKey() ) &&
            isDate( getPasswordResetExpirationDate() ) &&
            getPasswordResetExpirationDate() > now() &&
            compare( arguments.key, getPasswordResetKey() ) == 0
        );
    }

    /**
     * Hash and save the new password, then invalidate the reset link.
     *
     * @newPassword Plain-text password submitted by the user.
     */
    void function updatePassword( required string newPassword ) {
        setPasswordHash( passwordService.hashPassword( arguments.newPassword ) );
        setPasswordResetKey( "" );
        setPasswordResetExpirationDate( javacast( "null", "" ) );
        save();
    }
}
```

Quick supplies `getId()` and `isLoaded()`. The login module uses
`isLoaded()` to distinguish a real user from an unloaded user returned after a
failed lookup.

If your application uses cbSecurity, your User may implement
`cbsecurity.interfaces.IAuthUser` instead. That interface also adds role and
permission methods.

The complete User contract is:

| Method | What your User must do |
| --- | --- |
| `getId()` | Return the stable identifier cbAuth stores in the session. |
| `isLoaded()` | Return true for a database-backed user and false for an unsuccessful lookup. |
| `getUsername()` | Return the identifier shown in messages and audit records. |
| `getDisplayName()` | Return a friendly name for the welcome panel and emails. |
| `canAuthenticate()` | Enforce account rules after the password passes. |
| `isEmailVerified()` | Report the current email-verification state. |
| `createPasswordResetKey()` | Create and persist an expiring reset key. |
| `isValidPasswordResetKey()` | Match the key and enforce its expiration date. |
| `updatePassword()` | Hash and persist the password, then invalidate the reset key. |

`isLoaded()` is a runtime requirement even though it is not currently listed
in `cblogin.interfaces.ILoginUser`. Quick supplies it automatically. A User built
without Quick must provide the method itself.

### 3. Connect your user service

cbAuth calls three methods on your user service. The service must return an
unloaded User when no record matches, rather than throwing an exception.

```cfc
component implements="cbauth.interfaces.IUserService" singleton {

    property name="users" inject="User";
    property name="passwordService" inject="PasswordService";

    /**
     * Verify the submitted password against the stored hash.
     *
     * @username Username or email submitted by the visitor.
     * @password Plain-text password submitted by the visitor.
     */
    boolean function isValidCredentials(
        required username,
        required password
    ) {
        var user = retrieveUserByUsername( arguments.username );
        return user.isLoaded() &&
            passwordService.matches( arguments.password, user.getPasswordHash() );
    }

    /**
     * Find a user by username, or return an unloaded Quick entity.
     *
     * @username Username or email to find.
     */
    any function retrieveUserByUsername( required username ) {
        return users.firstOrNew( { "emailAddress": arguments.username } );
    }

    /**
     * Find a user by id, or return an unloaded Quick entity.
     *
     * @id User identifier to find.
     */
    any function retrieveUserById( required id ) {
        return users.firstOrNew( { "id": arguments.id } );
    }
}
```

Password reset sends the submitted email address to
`retrieveUserByUsername()`. If your login identifier is not an email address,
make sure this method can still find a user by email.

### 4. Provide an audit service

The module records every login attempt and enforces IP throttling through an
audit service that your application provides. Login ships the contract
(`cblogin.interfaces.ILoginAuditService`) but no implementation, so the module
adds no database dependency to your application. Until you configure a
service, the first request to `/login/` throws `login.MissingAuditService`.

Create `models/LoginAuditService.cfc` in your application. The version below
uses the qb query builder, so it works as-is in applications that already
carry qb (for example through Quick ORM). It stores data in two tables,
`loginAttempt` and `blockedIp`, described in the next section.

```cfc
/**
 * LoginAuditService
 *
 * The login module's audit backend for this application. Stores audit data
 * in the `loginAttempt` and `blockedIp` tables using the qb query builder.
 */
component
    implements="cblogin.interfaces.ILoginAuditService"
    singleton
    accessors="true"
{

    property name="qb" inject="provider:QueryBuilder@qb";

    // friendlyDate() ships with the login module and formats the
    // "time remaining" text shown on the blocked page. Replace this include
    // with your own date formatting if you prefer.
    include "/cblogin/udf/friendlyDate.cfm";

    /**
     * getActiveBlock
     *
     * Returns information about the active block on the given IP, if any.
     *
     * @ipAddress The IP address to check.
     */
    public struct function getActiveBlock( required string ipAddress ) {
        var row = variables.qb
            .from( "blockedIp" )
            .where( "ipAddress", arguments.ipAddress )
            .where( "unblockDate", ">", now() )
            .first();

        return toBlockStruct( row );
    }

    /**
     * countRecentFailures
     *
     * Counts failed login attempts for the given IP within a sliding window.
     *
     * @ipAddress     The IP address to count failures for.
     * @withinSeconds Window size in seconds.
     */
    public numeric function countRecentFailures(
        required string ipAddress,
        required numeric withinSeconds
    ) {
        return variables.qb
            .from( "loginAttempt" )
            .where( "ipAddress", arguments.ipAddress )
            .where( "success", 0 )
            .where( "createdDate", ">=", dateAdd( "s", -arguments.withinSeconds, now() ) )
            .count();
    }

    /**
     * recordAttempt
     *
     * Records a single login attempt.
     *
     * @username  The submitted username or email address.
     * @ipAddress The source IP address.
     * @success   Whether authentication succeeded.
     * @event     The ColdBox event for the attempt.
     * @message   A short description of the result.
     */
    public void function recordAttempt(
        required string username,
        required string ipAddress,
        required boolean success,
        required string event,
        required string message
    ) {
        variables.qb.from( "loginAttempt" ).insert(
            values = {
                "ipAddress":    left( arguments.ipAddress, 50 ),
                "username":     left( arguments.username, 128 ),
                "success":      ( arguments.success ? 1 : 0 ),
                "event":        left( arguments.event, 50 ),
                "message":      left( arguments.message, 255 ),
                "createdDate":  now(),
                "modifiedDate": now()
            }
        );
    }

    /**
     * blockIp
     *
     * Places the given IP on a block list for `durationSeconds` seconds.
     *
     * @ipAddress       The IP address to block.
     * @durationSeconds How long the block should last, in seconds.
     */
    public struct function blockIp(
        required string ipAddress,
        required numeric durationSeconds
    ) {
        var unblockDate = dateAdd( "s", arguments.durationSeconds, now() );

        variables.qb.from( "blockedIp" ).insert(
            values = {
                "ipAddress":    arguments.ipAddress,
                "unblockDate":  unblockDate,
                "createdDate":  now(),
                "modifiedDate": now()
            }
        );

        return toBlockStruct( { "unblockDate": unblockDate } );
    }

    /**
     * toBlockStruct
     *
     * Converts a `blockedIp` row into the struct returned by this service. An
     * empty struct (no matching row) reports an inactive block.
     *
     * @row A `blockedIp` row, or an empty struct when there is no block.
     */
    private struct function toBlockStruct( required struct row ) {
        if ( structIsEmpty( arguments.row ) ) {
            return { "active": false, "unblockDate": "", "timeRemaining": "0 Seconds" };
        }

        var unblockDate = arguments.row.unblockDate;
        return {
            "active":        unblockDate > now(),
            "unblockDate":   unblockDate,
            "timeRemaining": ( unblockDate > now() ? friendlyDate( unblockDate ) : "0 Seconds" )
        };
    }

}
```

ColdBox finds `models/LoginAuditService.cfc` by convention, so the
`"auditService": "LoginAuditService"` setting from step 1 is all the wiring
you need. If you place or name the component differently, set `auditService`
to its WireBox name.

To write audit data to a database other than the application default, pass
`options = { "datasource": "yourDatasource" }` to each qb call.

#### Create the audit tables

The implementation above needs these two tables:

`loginAttempt`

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

`blockedIp`

| Column | Details |
| --- | --- |
| `id` | Auto-incrementing primary key |
| `createdDate` | Timestamp |
| `modifiedDate` | Timestamp |
| `unblockDate` | Timestamp |
| `ipAddress` | String, length 50 |

The table has an index on `ipAddress`.

If you use [cfmigrations](https://forgebox.io/view/commandbox-migrations),
these two migration bodies create the tables:

```cfc
// migration 1: create loginAttempt
function up( schema, qb ) {
    schema.create( "loginAttempt", function( table ) {
        table.increments( "id" );
        table.timestamp( "createdDate" );
        table.timestamp( "modifiedDate" );
        table.string( "ipAddress", 50 );
        table.string( "username", 255 );
        table.boolean( "success" ).default( 0 );
        table.string( "event", 100 ).nullable();
        table.string( "message", 1000 ).nullable();
        table.index( [ "username" ], "idx_loginAttempt_username" );
        table.index( [ "ipAddress" ], "idx_loginAttempt_ipAddress" );
    } );
}

// migration 2: create blockedIp
function up( schema, qb ) {
    schema.create( "blockedIp", function( table ) {
        table.increments( "id" );
        table.timestamp( "createdDate" );
        table.timestamp( "modifiedDate" );
        table.timestamp( "unblockDate" );
        table.string( "ipAddress", 50 );
        table.index( [ "ipAddress" ], "idx_blockedIp_ipAddress" );
    } );
}
```

If your application uses another migration system, create the columns from
the tables above instead of copying vendor-specific SQL.

#### How the module uses the audit service

The module consults the audit service before processing login, reset, and
update requests. A broken audit backend (for example, a missing table) can
therefore stop the page before a form is shown. Each attempt records the
submitted username or email, the client IP, the event, the outcome, and a
short message.

Recent failures are counted by IP inside `security.maxSeconds`. If a human
verifier is configured, the challenge appears after the soft threshold. The
hard threshold can create a temporary block through `blockIp()`. Successful
logins, password updates, and logouts are recorded as successes and do not
count as failed attempts. Password reset requests are always recorded as
failures, even when an email is sent, so one visitor cannot trigger an
unlimited number of reset emails.

You do not have to store audit data in a database. Any backend works, such as
Redis, a SIEM, or a hosted logging service, as long as the four interface
methods behave as described in `interfaces/ILoginAuditService.cfc`. The module's
test suite ships `ILoginAuditServiceComplianceTest`, which you can copy into
your own suite to verify your implementation.

### 5. Configure outbound email

Password reset uses cbMailServices and the mail server configured for your CFML
engine. At minimum:

- Configure SMTP or another cbMailServices provider.
- Set `moduleSettings.cblogin.email.from` to a valid sender.
- Set `moduleSettings.cblogin.email.linkBaseUrl` to your site's origin, such as
  `https://www.example.com`. Without it, the reset link is built from the
  request's host header, which a visitor can forge. See
  [Protect reset links](docs/configuration.md#protect-reset-links).
- Make sure your User persists reset keys and expiry dates.

The reset request deliberately shows the same success message whether an email
exists or not.

### 6. Reinitialize and test

Reinitialize ColdBox, then open `/login/`:

```text
https://your-app.example/login/
```

Check the following:

- Valid credentials reach `relocate.onLogin`.
- Invalid credentials show an error and create a `loginAttempt` row.
- `/login/reset/` sends a reset email for a known user.
- The reset link opens `/login/update/` and can be used only once.
- A POST to `/login/logout/` ends the session.

## Routes

| Route | Purpose | Submit method |
| --- | --- | --- |
| `/login/` | Log in | POST |
| `/login/reset/` | Request a password reset | POST |
| `/login/update/` | Choose a new password | POST |
| `/login/two-factor/` | Enter a two-factor code (only when a provider is configured) | POST |
| `/login/two-factor/send/` | Send a new code or switch method | POST only |
| `/login/two-factor/setup/` | The built-in two-factor set-up page (only when `twoFactor.enrolment.enabled` is on and `twoFactor.enrolment.event` is empty) | GET |
| `/login/two-factor/setup/start/`, `/confirm/`, `/resend/` | Start setting up a method, confirm its code, send a new code | POST only |
| `/login/two-factor/finish/` | Finish a login after required two-factor set-up | POST only |
| `/login/device/` | Enter the code emailed for a new browser (only when `deviceVerification.enabled` is on) | POST |
| `/login/device/send/` | Send a new device code | POST only |
| `/login/passkey/options/` | Get a passkey challenge (only when a provider is configured) | POST only |
| `/login/passkey/` | Sign in with a passkey | POST only |
| `/login/sso/start/` | Leave for an identity provider (only when a provider is configured) | POST only |
| `/login/sso/callback/` | Where the identity provider sends the browser back | GET |
| `/login/logout/` | Log out | POST only |

Extra path segments are rejected. Send request values through query parameters
or form fields.

## Common recipes

### Send users to a dashboard

```cfc
"cblogin": {
    "relocate": {
        "onLogin": "dashboard.index"
    }
}
```

The module also honors a safe `target` query parameter and cbSecurity's
captured `_securedUrl`. For example, `/login/?target=/admin/` returns the user
to `/admin/` after a successful login.

### Return users from cbSecurity

cbSecurity can redirect an unauthenticated visitor to the login event and
store the URL they originally requested in `_securedUrl`. Login reads that
value automatically, validates it, and returns the user after authentication.
There is no additional service binding between the modules.

Configure the cbSecurity firewall to use `login.` as its authentication
failure event. Keep `relocate.honorReturnTarget` enabled, which is the default.
If no captured URL exists, the module uses `relocate.onLogin`.

Hosts that already use cbSecurity may implement
`cbsecurity.interfaces.IUserService` and
`cbsecurity.interfaces.IAuthUser`. They provide the same credential and user
lookup methods cbAuth needs, while the auth-user interface adds role and
permission checks.

### Add your logo and brand color

```cfc
"cblogin": {
    "styling": {
        "theme":  "auto",
        "accent": "#6f42c1",
        "logo":   "/includes/images/my-logo.svg"
    }
}
```

`theme` is the color mode: `auto` (follows the visitor's operating system),
`light`, `dark`, or `unstyled` (the module sends no CSS). `accent` takes a hex
color (`#6f42c1`) or an `oklch(L C H)` color. If you would rather pick a ready
made accent, set `palette` to `amber`, `emerald`, `mono`, or `synthwave`
instead. `accent` wins if both are set.

The accent is printed in a small inline style, so a strict Content Security
Policy needs `style-src 'unsafe-inline'` for it. Without that the page still
works and keeps the default accent.

To change the fonts or any other color, point `styling.additionalStylesheet` at
a file that overrides the kit's `--ntn-*` custom properties:

```css
:root {
    --ntn-font-sans: "Source Sans 3", system-ui, sans-serif;
    --ntn-font-mono: "IBM Plex Mono", ui-monospace, monospace;
}
```

The module's own fonts (Inter and JetBrains Mono) are then never downloaded. The
module makes no third-party requests either way. See
[Change the fonts](docs/configuration.md#change-the-fonts).

Upgrading from 2.x? The `--login-*` custom properties and the Bootstrap
styling are gone, and the `simple*` and `none` theme values are deprecated. See
[Themes and branding](docs/configuration.md#themes-and-branding) for the
replacements.

### Match your application's own theme

If your application already uses the Nocturne kit under its own class prefix,
set `themeProvider` to a component that implements
`cblogin.interfaces.ILoginThemeProvider`. It tells the login pages which prefix,
stylesheets, and color-mode rules to use, so they match the rest of your UI. A
provider that fails is logged and the standard look is used instead. See
[Use your application's theme](docs/configuration.md#use-your-applications-theme).

### Add a logout control

Logout must use a POST form:

```html
<form method="post" action="/login/logout/">
    <button type="submit">Log out</button>
</form>
```

A normal link sends a GET request and receives `405 Method Not Allowed`.

### Enable remember-me

Install the optional module and configure both services:

```bash
box install rememberMe
```

```cfc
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
```

Use a strong encryption key stored outside source control.

If the remember-me service fails, login and logout still work. The module writes
the failure to the error log.

### Add two-factor authentication

Two-factor authentication (2FA) asks for a code after the password. The module
runs that second step and shows the code page. Your application supplies a
provider that creates, sends, and checks the codes, plus the account screens
where a user turns 2FA on.

```cfc
"cblogin": {
    "twoFactor": {
        "provider": "TwoFactorProvider@myapp"
    }
}
```

The provider implements `cblogin.interfaces.ITwoFactorProvider`, which has three
methods: list a user's methods, send a code, and check a code. Users with no
methods log in with a password as before. A remembered user is not asked for a
code again until their remember-me cookie expires.

To make some users set up 2FA before their first login ends, set
`twoFactor.enrolment.enabled` to `true` and add
`cblogin.interfaces.ITwoFactorEnrolment` and
`cblogin.interfaces.ITwoFactorEnrolmentSteps` to your provider. The module then
draws the set-up page itself (method picker, QR code, recovery codes). You can
still use your own page instead with `twoFactor.enrolment.event`. See
[Required set-up at login](docs/configuration.md#required-set-up-at-login).

Your provider must lock a user out after repeated wrong codes and limit how many
codes it sends. See
[Two-factor authentication](docs/configuration.md#two-factor-authentication)
for the full contract and a starting example.

### Ask for a code on new browsers

Device verification protects users who never turn on 2FA. When one of them
signs in with the right password from a browser they have not used before, the
module emails them a 6-digit code and remembers the browser once they enter it.
Your application supplies a store for the known browsers:

```cfc
"cblogin": {
    "deviceVerification": {
        "enabled": true,
        "store": "DeviceStore@myapp"
    }
}
```

The store implements `cblogin.interfaces.IDeviceStore`. Users with 2FA,
remember-me, passkeys and single sign-on are never asked. If the code email
cannot be sent, the user is let in and an error is logged. A password reset
forgets every known browser of that user; call
`LoginService.revokeKnownDevices( user )` from your own password-change screen
too. See [Device verification](docs/configuration.md#device-verification) for
the store's table, the limits and how it behaves.

### Add passkey sign-in

A passkey lets a user sign in with a fingerprint, face or device PIN. The module
shows the button, issues the challenge and finishes the login. Your application
supplies a provider that checks the passkey, plus the account page where a user
adds one.

```cfc
"cblogin": {
    "passkeys": {
        "provider": "PasskeyProvider@myapp"
    }
}
```

The provider implements `cblogin.interfaces.IPasskeyProvider`, which has two
methods: build sign-in options and check a passkey. We recommend the
`cbpasskeys` module for the checking, with a short adapter. **Nobody can sign in
with a passkey until you build the page where users add one.** See
[Passkeys](docs/configuration.md#passkeys) for the adapter, the settings and
the provider's duties.

### Add "Sign in with Google"

Install the companion `loginSso` module, create a Google OAuth client, and
point the module at its provider:

```cfc
"cblogin": {
    "sso": {
        "provider": "SsoProvider@loginSso"
    }
}
```

Register `https://<your host>/login/sso/callback/` with Google, and set
`email.linkBaseUrl` so that URL never comes from the request's Host header.
loginSso's README covers the Google setup and how a Google account is linked to
an existing user. See [Single sign-on](docs/configuration.md#single-sign-on)
for the settings and how the module behaves.

## Troubleshooting

| Problem | What to check |
| --- | --- |
| `/login/` throws `login.MissingAuditService` | Set `auditService` to your `ILoginAuditService` implementation. See [Provide an audit service](#4-provide-an-audit-service). |
| Valid credentials are rejected | Confirm `userServiceClass`, password comparison, and `canAuthenticate()`. |
| Unknown user causes an exception | Return an unloaded User whose `isLoaded()` is false. |
| Audit table is missing | Create the `loginAttempt` and `blockedIp` tables from the schema in [Provide an audit service](#4-provide-an-audit-service). |
| Reset email does not arrive | Check the mail server, `email.from`, and the application log. |
| Reset link is rejected | Confirm the key was persisted, has not expired, and was not already used. |
| Logout returns 405 | Submit a POST form instead of following a link. |
| Redirect target is ignored | Check the application log for the redirect rejection reason. |
| Client IP is always the proxy | Set `security.trustUpstream` only when the proxy is trusted. Behind a CDN plus a load balancer, also set `security.upstreamIpHeader`. See [Behind a proxy](docs/configuration.md#behind-a-proxy). |
| Reset emails link to the wrong host | Set `email.linkBaseUrl`. See [Protect reset links](docs/configuration.md#protect-reset-links). |
| Remember-me stopped working | Check the error log for `login: remember-me` entries. Other module features keep working while the service is down. |
| Nobody can log in after adding a two-factor provider | The provider is failing, and a failing provider refuses every login on purpose. Check the error log for `login: the two-factor provider` entries. Set `twoFactor.provider` to an empty string to let people in while you fix it. |
| The passkey button never appears | `passkeys.provider` is empty, the browser does not support passkeys, or the provider fails while building options. Check the error log for `login: the passkey provider` entries. |
| The "Sign in with ..." buttons never appear | `sso.provider` is empty, or the provider fails while listing its buttons. Check the error log for `login: the SSO provider` entries. |
| Every single sign-on fails | The callback URL registered with the identity provider must match exactly, and the session cookie must not be `SameSite=Strict`. See [Single sign-on](docs/configuration.md#single-sign-on). |
| The code page sends users back to the login form | The password step expired (`twoFactor.pendingSeconds`, 5 minutes by default) or the session was lost. The user logs in again. |
| Captcha widget never appears | Your application's `Content-Security-Policy` needs a `frame-src` entry for your provider. See [Response security headers](docs/configuration.md#response-security-headers). |
| Two security headers with the same name | Your application and the login module are both sending it. Set the matching `securityHeaders` value to an empty string. |

## More documentation

- [Configuration and customization](docs/configuration.md)
- [Contributing and development](docs/contributing.md)

## License

cbLogin is released under the [MIT License](LICENSE). Bundled fonts, icons and
libraries keep their own licenses, listed in
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

cbLogin is a community module. It is not affiliated with or endorsed by Ortus
Solutions.

Found a security problem? Please report it privately as described in
[SECURITY.md](SECURITY.md).
