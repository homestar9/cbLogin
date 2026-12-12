# AGENTS.md

> Context file for AI coding agents working in this codebase.
> Extends the root [AGENTS.md](../../AGENTS.md) with information specific to writing tests for the cblogin module. Harness wiring is in [../AGENTS.md](../AGENTS.md).

## Test Types

This module uses three layers of tests:

**Unit Tests** (`tests/specs/unit/`) — Extend `tests.resources.BaseUnitSpec` (which extends `coldbox.system.testing.BaseTestCase`). Use `createMock()` and `createStub()` for dependencies. Wrapped in `wrapInTransaction()` for automatic rollback. Use `makePublic()` to test private methods. Use `$getProperty()` to inspect internal state.

**Integration Tests** (`tests/specs/integration/`) — Extend `tests.resources.BaseIntegrationSpec`. Full ColdBox request cycle via `execute()` / `request()` / `post()` / `get()`. Form/cookie/session-based auth (this is a login UI module, not a REST API). Login in tests is performed by submitting the actual form: `post( route = "/login/", params = { username, password } )`. Wrapped in transactions.

**Interface Compliance Specs** (`tests/specs/unit/interfaces/`) — Extend `BaseUnitSpec`. Verify that an implementation satisfies one of the module's published interfaces (`ILoginUser`, cbAuth's `IUserService` or cbSecurity's equivalent, `IHumanVerifier`, `ILoginAuditService`, `ILoginThemeProvider`, `ITwoFactorProvider`, `ITwoFactorEnrolment`, `ITwoFactorEnrolmentSteps`, `IPasskeyProvider`, `ISsoProvider`, `IDeviceStore`). The harness's own implementations run against these specs; host applications can copy them and point at their own implementations to verify compliance with the module's expected contract.

## Test Fixtures

- **CFC Fixtures:** `tests/resources/fixtures/{Name}Fixtures.cfc` — Factory CFCs returning structs/arrays for test data. Example: `LoginFixtures.cfc` provides `validLoginPayload()`, `invalidLoginPayloadScenarios()`, `expiredResetKeyFixture()`, `activeBlockedIpFixture()`.

### Shared instance fixtures: `duplicate()` before mutating

Fixtures declared as instance state (e.g. `variables.VALID_USERS` in `BaseIntegrationSpec.cfc`)
are shared across every spec in the file. Structs are by reference on both Lucee and Adobe CF,
so `var user = variables.VALID_USERS[ 1 ]` aliases the struct rather than copying it. Any
mutation on the local — `.delete()`, `.append()`, or a property assignment — persists for every
spec that runs afterward.

Symptom: a spec defined later in the file fails with cryptic errors (invalid credentials,
missing keys) that vanish when you run that spec in isolation. The order-dependence is the tell.

Rule: whenever you read a shared fixture into a local, wrap it with `duplicate()`. Apply the
rule even to "read-only" grabs, because a future edit may add a mutation.

```cfml
// SAFE — local copy, mutations stay scoped to this spec
var user = duplicate( variables.VALID_USERS[ 1 ] );
user.password = "wrongPassword";
```

```cfml
// UNSAFE — mutates the fixture for every spec that runs after this one
var user = variables.VALID_USERS[ 1 ];
user.password = "wrongPassword";
```

`LoginFixtures.cfc` factory methods (`validLoginPayload()`, `secondaryLoginPayload()`, etc.)
are safe by design: each call returns a fresh struct literal, so there is nothing to alias.
Prefer these when a spec only needs a one-shot payload.

## Unit Tests

Unit tests verify the behavior of individual units in isolation. Extend `tests.resources.BaseUnitSpec`.

### Example by Convention

```cfml
component extends="tests.resources.BaseUnitSpec" {

    // Test data needed for the below tests
    variables._data = {
        "validKey": "validValue",
        "invalidKey": "invalidValue"
    };

    function run() {
        describe( "MyComponent", function() {
            beforeEach( function() {
                // Singleton: instantiate via createMock to avoid state leak between tests
                variables.model = createMock( "models.path.MyComponent" );
                variables.model.init();
                getWireBox().autowire( variables.model ); // triggers onDiComplete()
            } );
            it( "does something", function() {
                expect( model.doThing() ).toBe( expectedValue );
            } );
        } );
    }
}
```

### Instantiating Singletons for Unit Tests

We mess with internals of singletons in tests, so prefer `createMock()` over `getInstance()` — this returns a fresh instance per test, preventing state leak.

```cfml
beforeEach( function( currentSpec ) {
    variables.model = createMock( "models.path.to.model" );
    variables.model.init(); // important: init before autowire so onDiComplete() fires correctly
    getWireBox().autowire( variables.model );
} );
```

### Pending state in `LoginService` specs

Wire it with `usePendingLogins( model, storage, now )` from `BaseUnitSpec`. It gives the model its own `PendingLogins` over your storage stand-in and returns it, so a spec can move the clock (`pendingLogins.$( "epochSeconds", n )`) or swap the storage mid-spec. Never stub `epochSeconds` on `LoginService`: it has no clock of its own, and MockBox stubs a missing method without an error.

### Stubbing Collaborators

When a unit calls into a collaborator interface (e.g., `ILoginAuditService`, `IHumanVerifier`, cbsecurity's `IUserService`), use a plain `createStub()` and mock just the methods the spec exercises:

```cfml
variables.mockAudit = createStub();
variables.mockAudit.$( "countRecentFailures", 0 );
variables.model.$property( "auditService", "variables", variables.mockAudit );
```

This avoids depending on the harness's concrete implementations and lets you assert call counts (`$count`, `$once`).

> **Do NOT bind the stub to the interface** (`createStub( extends = "...interface..." )` or `implements = "..."`). It is not cross-engine: on Adobe CF, `extends` throws "component cannot extend interface", and `implements` makes MockBox generate a stub that fails to compile (a `cfargument` parse error). A plain `createStub()` plus `$()` mocks works on both Lucee and Adobe, and the specs never rely on formal interface conformance anyway.
>
> **`$count( "method" )` returns -1 for a method that was never stubbed**, not 0 — so asserting a no-op with `expect( mock.$count( "foo" ) ).toBe( 0 )` fails unless you first register the method with `mock.$( "foo" )`. (`$never()` has the same trap, since it just checks `$count == 0`.) Register the method before asserting it was called zero times.
>
> **Do not use `$throws()` on a method with a `void` return type.** MockBox skips the throw callback for these methods, so the test may pass without throwing anything. Make a called dependency throw instead. For example, stub the audit service's `recordAttempt()` method instead of `createAttempt()`.

## Integration Tests

Integration tests exercise the full request lifecycle of the login module's handlers. Extend `BaseIntegrationSpec` for HTTP-style helpers, transaction rollback, and the `VALID_USERS` fixture array.

### Picking the right request helper

`BaseTestCase` gives you `execute()`, `get()`, `post()`, `put()`, `patch()`, etc. Two traps:

- **Never call `request(...)`.** On Adobe CF `request` is a reserved scope, so the inherited `request()` helper throws "...the symbol you provided request is not the name of a function". Use `execute()` (event/route only), or `get()`/`post()` when you need to send params or set the HTTP method.
- **`execute()` ignores `params` and does not set the HTTP method.** Only `get()`/`post()`/`request()` populate the `rc` scope from `params` and mock `getHTTPMethod()`. To submit a form (so the handler's `if ( event.getHTTPMethod() == "POST" )` branch runs and `rc.*` is set), use `post( route = "...", params = { ... } )`. `execute( route, params )` silently drops the params and runs as a GET.

### Method-spoofing specs

`get()` and `post()` hard-mock `getHTTPMethod()` to the verb you pass, so they never read `_method`, and a spoof spec written with them passes whether or not a guard exists. `execute()` leaves `getHTTPMethod()` real, but TestBox pins `cgi.request_method` to `GET`. Real spoof coverage lives in OriginGuard's own suite. Never use a spoof spec here as proof of protection.

### Header specs assert shape, not values

The harness's cbsecurity replaces the module's `X-Frame-Options` and `Referrer-Policy` on the wire. Integration specs in `MainTest` therefore assert the shape of the response (one header per name, no CSP). The module's own values are pinned by `SecurityHeadersTest` (`SecurityHeaders.resolve()`), and their sending by the `applyLayout` specs in `LoginServiceTest`.

### Specs that must keep their inputs

`MainTest`'s "Refuses VALID credentials" spec proves the password is never tried after a failed human check. Keep its credentials valid, or it proves nothing.

### Critical: setup() per test

Each test must run `setup()` in its `beforeEach`, otherwise every request looks like the same request to ColdBox.

```cfml
beforeEach( function( currentSpec ) {
    setup(); // VERY IMPORTANT
    // Force log out from previous test if needed
    getInstance( "authenticationService@cbauth" ).logout();
} );
```

### Logging in during a test

Submit the actual form rather than poking auth state directly — this is what users do, and it exercises the full flow:

```cfml
var event = post(
    route = "/login/",
    params = {
        username = variables.VALID_USERS[ 1 ].emailAddress,
        password = variables.VALID_USERS[ 1 ].password
    }
);
expect( getInstance( "authenticationService@cbauth" ).isLoggedIn() ).toBeTrue();
setup(); // start a fresh request after logging in
```

### Parsing rendered HTML: use `parseHtml()`, never `jsoup.parse()`

To run CSS selectors over a rendered page, call `parseHtml()` from `BaseIntegrationSpec`:

```cfml
var event = get( route = baseUrl, renderResults = true );
var doc   = parseHtml( event.getRenderedContent() );

expect( doc.select( '[data-testid="login-form"]' ).len() ).toBe( 1 );
```

**Do not call `getInstance( "jsoup@cbjsoup" ).parse( ... )` directly.** cbjsoup declares it as returning a `string` but returns an `org.jsoup.nodes.Document`, and BoxLang enforces the declared type. `parseHtml()` goes through `getJsoup()`, which is declared `any`.

### Validation assertions helper

`BaseIntegrationSpec` provides `runValidationExpectations( fields, event )` which checks that `prc.errorFields` contains every field name in `fields`. Useful when looping through invalid-data scenarios.

### `relocate()` is mocked, so redirects are only half-tested

`BaseTestCase` replaces `relocate()` with `rc.relocate_URI` / `rc.relocate_event` / `rc.relocate_URL`
keys. That is fine for asserting what a handler DECIDED, but no integration spec using
`get()`/`post()`/`execute()` can see the `Location` header a browser would actually receive — which is
exactly where an open redirect happens.

`MainTest`'s "the real Location header (no mocked relocate)" block closes that gap by `cfhttp`-ing back
into the running harness (`http://127.0.0.1:#cgi.server_port#/login/`) and reading the header off the
response. Copy that pattern when a spec's whole point is the response itself. Two consequences to know:

- Those requests run **outside** the spec transaction, so their writes commit. In this case that means
  stray successful `loginAttempt` rows, which is harmless (only failures count toward IP throttling).
  Check that before using the pattern for something that writes more.
- They need the server running, which is already true for the browser runner.

### Editing a singleton mid-session? Reinit before you trust the result

`LoginService` and friends are WireBox **singletons**. Lucee recompiles a changed CFC, but the instance
already in WireBox keeps running the old code, so an integration spec (or a hand-rolled `curl`) can
happily report a passing result for code that is no longer on disk. Unit specs are immune because
`createMock()` builds a fresh instance from the file — which makes the mismatch extra confusing: the
unit spec fails and the integration spec passes.

Hit `?fwreinit=1` after editing a singleton and before re-running anything integration-level.

## Interface Compliance Specs

When the module ships a host-implementable interface, ship a matching compliance spec under `tests/specs/unit/interfaces/{InterfaceName}ComplianceTest.cfc`. The spec runs against a concrete implementation supplied via a `getSubject()` method, so different consumers can point it at their own classes:

```cfml
component extends="tests.resources.BaseUnitSpec" {

    /**
     * Override in subclass / harness test to point at the host implementation.
     */
    private any function getSubject() {
        return getInstance( "User" ); // harness User
    }

    function run() {
        describe( "ILoginUser compliance", function() {
            it( "returns a non-empty username", function() {
                expect( getSubject().getUsername() ).notToBeEmpty();
            } );
            // ... one spec per contract assertion
        } );
    }
}
```

Hosts integrating this module can copy the file into their own test suite and override `getSubject()` to point at their User class to verify compliance.

## Mocking Notes

- `createStub()` — creates a bare stub; mock the methods you need with `$()`. Prefer this over binding to an interface (`extends`/`implements` is not cross-engine; see Stubbing Collaborators above).
- `$( "methodName", returnValue )` — stub a method to return a fixed value.
- `$once( "methodName" )` / `$count( "methodName" )` / `$callLog()` — assert call patterns.
- `prepareMock()` around an existing instance — adds mocking superpowers without re-instantiating.

## Looping over collections in tests

When generating specs from a collection (e.g., invalid-data scenarios), a closure inside the loop does not reliably capture the loop variable per iteration. Always pass loop data via the `data` argument to `it()` so each iteration captures its own copy.

### WRONG

```cfml
for ( var item in variables.collection ) {
    it( "works with #item#", function() {
        expect( item ).toBe( "something" ); // resolves to LAST item, not the one at iteration time
    } );
}
```

### CORRECT

```cfml
for ( var item in variables.collection ) {
    it(
        title = "works with #item#",
        data  = { "item": item },
        body  = function( data ) {
            expect( data.item ).toBe( "something" );
        }
    );
}
```
