component extends="tests.resources.BaseUnitSpec" {

    /**
     * getSubject
     * Override in subclass / host harness to point at the host's
     * `ILoginAuditService` implementation. The harness runs the spec against
     * its own qb-backed `QbLoginAuditService` (test-harness/models/).
     *
     * Note for hosts: the write specs below insert real rows through the
     * subject. The harness rolls them back via `wrapInTransaction`; make sure
     * your copied spec runs inside a transaction (or against a scratch store)
     * too.
     */
    private any function getSubject() {
        return getInstance( "QbLoginAuditService" );
    }

    function run() {

        describe( "ILoginAuditService compliance", function() {

            // TEST-NET-3 addresses (RFC 5737): never routable, so a spec that
            // fails mid-run can't leave a block or failure count on a real IP.
            var unknownIp = "203.0.113.99";
            var failureIp = "203.0.113.42";
            var blockIp   = "203.0.113.43";

            it( "implements cblogin.interfaces.ILoginAuditService", function() {
                expect( isInstanceOf( getSubject(), "cblogin.interfaces.ILoginAuditService" ) )
                    .toBeTrue( "Subject must implement cblogin.interfaces.ILoginAuditService" );
            } );

            it( "getActiveBlock() returns the inactive shape for an unknown IP", function() {
                var block = getSubject().getActiveBlock( unknownIp );
                expect( block ).toHaveKey( "active" );
                expect( block ).toHaveKey( "unblockDate" );
                expect( block ).toHaveKey( "timeRemaining" );
                expect( block.active ).toBeFalse();
            } );

            it( "recordAttempt() failures are counted by countRecentFailures()", function() {
                var subject = getSubject();
                var before  = subject.countRecentFailures( failureIp, 300 );

                subject.recordAttempt(
                    username  = "compliance@example.com",
                    ipAddress = failureIp,
                    success   = false,
                    event     = "cblogin:main.index",
                    message   = "bad password"
                );

                expect( subject.countRecentFailures( failureIp, 300 ) ).toBe( before + 1 );
            } );

            it( "successful attempts do not count as failures", function() {
                var subject = getSubject();
                var before  = subject.countRecentFailures( failureIp, 300 );

                subject.recordAttempt(
                    username  = "compliance@example.com",
                    ipAddress = failureIp,
                    success   = true,
                    event     = "cblogin:main.index",
                    message   = "ok"
                );

                expect( subject.countRecentFailures( failureIp, 300 ) ).toBe( before );
            } );

            it( "countRecentFailures() honors the withinSeconds sliding window", function() {
                var subject = getSubject();

                subject.recordAttempt(
                    username  = "compliance@example.com",
                    ipAddress = failureIp,
                    success   = false,
                    event     = "cblogin:main.index",
                    message   = "bad password"
                );

                // The failure just recorded sits inside a wide window but
                // outside a zero-width one. The short sleep keeps the
                // zero-width check deterministic: without it, the insert and
                // the query can land on the same rounded timestamp.
                expect( subject.countRecentFailures( failureIp, 300 ) ).toBeGTE( 1 );
                sleep( 50 );
                expect( subject.countRecentFailures( failureIp, 0 ) ).toBe( 0 );
            } );

            it( "blockIp() returns an active block and getActiveBlock() then reports it", function() {
                var subject = getSubject();
                var result  = subject.blockIp( blockIp, 600 );

                expect( result.active ).toBeTrue();
                expect( result.unblockDate ).toBeDate();

                var block = subject.getActiveBlock( blockIp );
                expect( block.active ).toBeTrue();
                expect( block.timeRemaining ).toBeString();
                expect( block.timeRemaining ).notToBe( "0 Seconds" );
            } );

        } );

    }

}
