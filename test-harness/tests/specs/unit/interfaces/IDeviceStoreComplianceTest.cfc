component extends="tests.resources.BaseUnitSpec" {

    /**
     * getSubject
     * Override in subclass / host harness to point at the host's
     * `IDeviceStore` implementation. The harness runs the spec against the
     * module's in-memory `MockDeviceStore@cblogin`, reset before each spec.
     *
     * Note for hosts: these specs write real rows through the subject. Run your
     * copy inside a transaction, or against a scratch store.
     */
    private any function getSubject() {
        return getInstance( "MockDeviceStore@cblogin" );
    }

    function run() {

        describe( "IDeviceStore compliance", function() {

            // Ids no real account uses, as a string and a number: hosts use both.
            var userA = "compliance-user-a";
            var userB = 990002;

            beforeEach( function( currentSpec ) {
                var subject = getSubject();
                if ( structKeyExists( subject, "reset" ) ) {
                    subject.reset();
                }
                subject.revokeAll( userA );
                subject.revokeAll( userB );
            } );

            it( "implements cblogin.interfaces.IDeviceStore", function() {
                expect( isInstanceOf( getSubject(), "cblogin.interfaces.IDeviceStore" ) )
                    .toBeTrue( "Subject must implement cblogin.interfaces.IDeviceStore" );
            } );

            it( "isKnown() is false for a hash it was never given", function() {
                expect( getSubject().isKnown( userA, "hash-never-stored" ) ).toBeFalse();
            } );

            it( "isKnown() is true for a remembered hash of the same user", function() {
                var subject = getSubject();
                subject.remember( userA, "hash-a1", { id: createUUID() } );

                expect( subject.isKnown( userA, "hash-a1" ) ).toBeTrue();
            } );

            it( "isKnown() is false for another user's hash", function() {
                var subject = getSubject();
                subject.remember( userA, "hash-a1", { id: createUUID() } );

                expect( subject.isKnown( userB, "hash-a1" ) ).toBeFalse();
            } );

            it( "list() returns id, created and lastSeen, and never the hash", function() {
                var subject  = getSubject();
                var deviceId = createUUID();
                subject.remember( userA, "hash-secret-a1", { id: deviceId } );

                var devices = subject.list( userA );
                expect( devices ).toHaveLength( 1 );
                expect( devices[ 1 ].id ).toBe( deviceId );
                expect( devices[ 1 ] ).toHaveKey( "created" );
                expect( devices[ 1 ] ).toHaveKey( "lastSeen" );
                expect( serializeJSON( devices ) ).notToInclude( "hash-secret-a1" );
            } );

            it( "list() returns only this user's devices", function() {
                var subject = getSubject();
                subject.remember( userA, "hash-a1", { id: createUUID() } );
                subject.remember( userB, "hash-b1", { id: createUUID() } );

                expect( subject.list( userA ) ).toHaveLength( 1 );
                expect( subject.list( userB ) ).toHaveLength( 1 );
            } );

            it( "revoke() removes one device of this user", function() {
                var subject = getSubject();
                var keep    = createUUID();
                var drop    = createUUID();
                subject.remember( userA, "hash-a1", { id: keep } );
                subject.remember( userA, "hash-a2", { id: drop } );

                subject.revoke( userA, drop );

                expect( subject.isKnown( userA, "hash-a2" ) ).toBeFalse();
                expect( subject.isKnown( userA, "hash-a1" ) ).toBeTrue();
            } );

            it( "revoke() does nothing to another user's device", function() {
                var subject  = getSubject();
                var deviceId = createUUID();
                subject.remember( userA, "hash-a1", { id: deviceId } );

                subject.revoke( userB, deviceId );

                expect( subject.isKnown( userA, "hash-a1" ) ).toBeTrue();
            } );

            it( "revokeAll() removes every device of this user and no one else's", function() {
                var subject = getSubject();
                subject.remember( userA, "hash-a1", { id: createUUID() } );
                subject.remember( userA, "hash-a2", { id: createUUID() } );
                subject.remember( userB, "hash-b1", { id: createUUID() } );

                subject.revokeAll( userA );

                expect( subject.list( userA ) ).toBeEmpty();
                expect( subject.isKnown( userB, "hash-b1" ) ).toBeTrue();
            } );

            it( "recordCodeSent() counts this user's sends, this one included", function() {
                var subject = getSubject();
                var before  = subject.recordCodeSent( userA, 3600 );

                expect( subject.recordCodeSent( userA, 3600 ) ).toBe( before + 1 );
                expect( subject.recordCodeSent( userA, 3600 ) ).toBe( before + 2 );
            } );

            it( "recordCodeSent() counts each user separately", function() {
                var subject = getSubject();
                var beforeB = subject.recordCodeSent( userB, 3600 );
                subject.recordCodeSent( userA, 3600 );
                subject.recordCodeSent( userA, 3600 );

                expect( subject.recordCodeSent( userB, 3600 ) ).toBe( beforeB + 1 );
            } );

        } );

    }

}
