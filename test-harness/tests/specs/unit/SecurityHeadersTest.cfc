/**
 * SecurityHeadersTest
 *
 * Unit coverage for `models.SecurityHeaders`. Moved from LoginServiceTest with the code
 * (LOGIN-15); `LoginService.applyLayout()` and `resolveSecurityHeaders()`
 * delegate here. The specs that send headers through `applyLayout()` stay in
 * LoginServiceTest.
 */
component extends="tests.resources.BaseUnitSpec" {

    function run() {

        describe( "SecurityHeaders", function() {

            beforeEach( function( currentSpec ) {
                // A fresh instance per spec, so the warnOnce() and palette memos never
                // carry from one spec to the next.
                variables.model = createMock( "cblogin.models.SecurityHeaders" );
                getWireBox().autowire( variables.model );
            } );

            describe( "resolve()", function() {

                // The struct the module actually ships. Specs copy and edit it so each one
                // states only the setting it is about.
                var SHIPPED = {
                    contentSecurityPolicy : "",
                    frameOptions          : "SAMEORIGIN",
                    referrerPolicy        : "strict-origin"
                };

                it( "sends the two shipped headers and no CSP by default", function() {
                    var h = model.resolve( duplicate( SHIPPED ) );

                    expect( h ).toHaveKey( "X-Frame-Options" );
                    expect( h[ "X-Frame-Options" ] ).toBe( "SAMEORIGIN" );
                    expect( h ).toHaveKey( "Referrer-Policy" );
                    expect( h[ "Referrer-Policy" ] ).toBe( "strict-origin" );

                    // The whole point of the change: this module ships no policy, because a
                    // hard-coded frame-src blocked every captcha provider except reCAPTCHA.
                    expect( h ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "omits a header whose setting is an empty string", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions   = "";
                    config.referrerPolicy = "";

                    var h = model.resolve( config );

                    expect( h ).notToHaveKey( "X-Frame-Options" );
                    expect( h ).notToHaveKey( "Referrer-Policy" );
                    expect( h ).toBeEmpty();
                } );

                it( "sends a host-configured CSP exactly as written", function() {
                    var config = duplicate( SHIPPED );
                    config.contentSecurityPolicy = "default-src 'self'; frame-src https://challenges.cloudflare.com";

                    var h = model.resolve( config );

                    expect( h[ "Content-Security-Policy" ] ).toBe( config.contentSecurityPolicy );
                } );

                it( "drops an unknown frameOptions value instead of sending it", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions = "ALLOW-FROM https://partner.example";

                    var h = model.resolve( config );

                    // ALLOW-FROM was removed from the spec; sending it protects nobody.
                    expect( h ).notToHaveKey( "X-Frame-Options" );
                    // The other headers still resolve.
                    expect( h ).toHaveKey( "Referrer-Policy" );
                } );

                it( "drops an unknown referrerPolicy value instead of sending it", function() {
                    var config = duplicate( SHIPPED );
                    config.referrerPolicy = "strict";

                    var h = model.resolve( config );

                    expect( h ).notToHaveKey( "Referrer-Policy" );
                    expect( h ).toHaveKey( "X-Frame-Options" );
                } );

                it( "returns canonical casing when a host miscases a value", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions   = "sameorigin";
                    config.referrerPolicy = "SAME-ORIGIN";

                    var h = model.resolve( config );

                    expect( h[ "X-Frame-Options" ] ).toBe( "SAMEORIGIN" );
                    expect( h[ "Referrer-Policy" ] ).toBe( "same-origin" );
                } );

                it( "accepts DENY for frameOptions", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions = "DENY";

                    expect( model.resolve( config )[ "X-Frame-Options" ] ).toBe( "DENY" );
                } );

                it( "trims surrounding whitespace off a configured value", function() {
                    var config = duplicate( SHIPPED );
                    config.frameOptions = "  DENY  ";

                    expect( model.resolve( config )[ "X-Frame-Options" ] ).toBe( "DENY" );
                } );

                it( "refuses a CSP containing a line break", function() {
                    // Response splitting: everything after the CRLF would be read as another
                    // header. Settings can come from an environment variable, so the value is
                    // checked rather than trusted.
                    var config = duplicate( SHIPPED );
                    config.contentSecurityPolicy = "default-src 'self'#chr( 13 )##chr( 10 )#X-Evil: 1";

                    expect( model.resolve( config ) ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "refuses a CSP containing a bare line feed", function() {
                    var config = duplicate( SHIPPED );
                    config.contentSecurityPolicy = "default-src 'self'#chr( 10 )#X-Evil: 1";

                    expect( model.resolve( config ) ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "falls back to the shipped defaults when keys are missing", function() {
                    // A host may override one key, and a foreign caller may pass a partial
                    // struct. Neither should lose the other headers.
                    var h = model.resolve( { frameOptions: "DENY" } );

                    expect( h[ "X-Frame-Options" ] ).toBe( "DENY" );
                    expect( h[ "Referrer-Policy" ] ).toBe( "strict-origin" );
                    expect( h ).notToHaveKey( "Content-Security-Policy" );
                } );

                it( "returns an empty struct when every header is disabled", function() {
                    var h = model.resolve( {
                        contentSecurityPolicy : "",
                        frameOptions          : "",
                        referrerPolicy        : ""
                    } );

                    expect( h ).toBeEmpty();
                } );

            } );

            describe( "logging a bad setting", function() {

                // resolve() runs on every request and settings never change at runtime,
                // so each bad value is logged once, not on every page view.
                beforeEach( function() {
                    // Register every method before counting: $count returns -1 for a
                    // method that was never stubbed.
                    variables.mockLogger = createStub();
                    mockLogger.$( "warn" );
                    mockLogger.$( "error" );
                    model.$property( "logger", "variables", mockLogger );
                } );

                it( "warns once about an unknown frameOptions value", function() {
                    model.resolve( { frameOptions : "ALLOW-FROM x" } );
                    model.resolve( { frameOptions : "ALLOW-FROM x" } );

                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                } );

                it( "warns once about an unknown referrerPolicy value", function() {
                    model.resolve( { referrerPolicy : "nope" } );
                    model.resolve( { referrerPolicy : "nope" } );

                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                } );

                it( "warns once about a CSP with a line break", function() {
                    model.resolve( { contentSecurityPolicy : "default-src 'self'#chr( 13 )##chr( 10 )#X-Evil: 1" } );
                    model.resolve( { contentSecurityPolicy : "default-src 'self'#chr( 13 )##chr( 10 )#X-Evil: 1" } );

                    expect( mockLogger.$count( "warn" ) ).toBe( 1 );
                } );

                it( "warns again for a different bad value", function() {
                    // The memo key holds the value, so a new typo after a config change and
                    // reinit is never hidden behind the old one.
                    model.resolve( { frameOptions : "ALLOW-FROM x" } );
                    model.resolve( { frameOptions : "SAMEORGIN" } );

                    expect( mockLogger.$count( "warn" ) ).toBe( 2 );
                } );

            } );

            describe( "emit()", function() {

                it( "sends nothing when every header is disabled", function() {
                    var mockEvent = createStub();
                    // Register the method first: $count returns -1 for a method never stubbed.
                    mockEvent.$( "setHTTPHeader" );

                    model.emit( mockEvent, structNew( "ordered" ) );

                    expect( mockEvent.$count( "setHTTPHeader" ) ).toBe( 0 );
                } );

                it( "sends every header it is given", function() {
                    var mockEvent = createStub();
                    mockEvent.$( "setHTTPHeader" );

                    var headers = structNew( "ordered" );
                    headers[ "Content-Security-Policy" ] = "default-src 'self'";
                    headers[ "X-Frame-Options" ]         = "DENY";
                    headers[ "Referrer-Policy" ]         = "no-referrer";

                    model.emit( mockEvent, headers );

                    expect( mockEvent.$count( "setHTTPHeader" ) ).toBe( 3 );

                    var calls = mockEvent.$callLog().setHTTPHeader;
                    expect( calls[ 1 ].name ).toBe( "Content-Security-Policy" );
                    expect( calls[ 1 ].value ).toBe( "default-src 'self'" );
                } );

            } );

        } );

    }

}
