/**
 * MockDeviceStore
 *
 * Test implementation of `cblogin.interfaces.IDeviceStore`. It keeps
 * everything in memory, so it forgets every device on a restart or a reinit,
 * and it is NOT suitable for production. Specs call `reset()` to start clean.
 *
 * Auto-mapped via the module namespace as `MockDeviceStore@cblogin`.
 */
component
    implements="cblogin.interfaces.IDeviceStore"
    singleton
{

    /**
     * init
     *
     * Initializes the store empty.
     */
    function init() {
        reset();
        return this;
    }


    /**
     * reset
     *
     * Forgets every device and every code send, and switches failure
     * simulation off.
     */
    function reset() {
        variables.devices  = [];
        variables.sends    = [];
        variables.failing  = false;
        return this;
    }


    /**
     * setFailing
     *
     * When true, every method throws, to simulate a broken store.
     *
     * @failing Whether the store should fail.
     */
    function setFailing( required boolean failing ) {
        variables.failing = arguments.failing;
        return this;
    }


    /**
     * isKnown
     *
     * Returns true and updates last-seen when this user has the hash.
     *
     * @userId    The id of the user who is signing in.
     * @tokenHash The hash of the browser's token.
     */
    public boolean function isKnown( required any userId, required string tokenHash ) {
        failIfAsked();
        for ( var device in variables.devices ) {
            if ( sameUser( device.userId, arguments.userId ) && compare( device.tokenHash, arguments.tokenHash ) == 0 ) {
                device.lastSeen = now();
                return true;
            }
        }
        return false;
    }


    /**
     * remember
     *
     * Stores a new known device.
     *
     * @userId    The id of the user who verified the device.
     * @tokenHash The hash of the new token.
     * @meta      `meta.id` is the device id.
     */
    public void function remember( required any userId, required string tokenHash, required struct meta ) {
        failIfAsked();
        variables.devices.append( {
            "id"        : arguments.meta.id,
            "userId"    : toString( arguments.userId ),
            "tokenHash" : arguments.tokenHash,
            "created"   : now(),
            "lastSeen"  : now()
        } );
    }


    /**
     * revoke
     *
     * Removes one of this user's devices.
     *
     * @userId   The id of the user who owns the device.
     * @deviceId The device id.
     */
    public void function revoke( required any userId, required string deviceId ) {
        failIfAsked();
        var kept = [];
        for ( var device in variables.devices ) {
            if ( !( sameUser( device.userId, arguments.userId ) && compare( device.id, arguments.deviceId ) == 0 ) ) {
                kept.append( device );
            }
        }
        variables.devices = kept;
    }


    /**
     * revokeAll
     *
     * Removes every device of this user.
     *
     * @userId The id of the user.
     */
    public void function revokeAll( required any userId ) {
        failIfAsked();
        var kept = [];
        for ( var device in variables.devices ) {
            if ( !sameUser( device.userId, arguments.userId ) ) {
                kept.append( device );
            }
        }
        variables.devices = kept;
    }


    /**
     * list
     *
     * Returns this user's devices without their hashes.
     *
     * @userId The id of the user.
     */
    public array function list( required any userId ) {
        failIfAsked();
        var result = [];
        for ( var device in variables.devices ) {
            if ( sameUser( device.userId, arguments.userId ) ) {
                result.append( { "id" : device.id, "created" : device.created, "lastSeen" : device.lastSeen } );
            }
        }
        return result;
    }


    /**
     * recordCodeSent
     *
     * Records a send and returns this user's sends in the window.
     *
     * @userId        The id of the user.
     * @withinSeconds The window, in seconds.
     */
    public numeric function recordCodeSent( required any userId, required numeric withinSeconds ) {
        failIfAsked();
        variables.sends.append( { "userId" : toString( arguments.userId ), "sentAt" : now() } );
        var since = dateAdd( "s", -arguments.withinSeconds, now() );
        var count = 0;
        for ( var send in variables.sends ) {
            if ( sameUser( send.userId, arguments.userId ) && dateCompare( send.sentAt, since ) >= 0 ) {
                count++;
            }
        }
        return count;
    }


    /**
     * ageCodeSends
     *
     * Moves every recorded send back in time, so a spec can test the window
     * without waiting.
     *
     * @seconds How far back to move them.
     */
    function ageCodeSends( required numeric seconds ) {
        for ( var send in variables.sends ) {
            send.sentAt = dateAdd( "s", -arguments.seconds, send.sentAt );
        }
        return this;
    }


    /**
     * sameUser
     *
     * Compares two user ids as strings, so 1 and "1" match.
     *
     * @a One id.
     * @b The other id.
     */
    private boolean function sameUser( required any a, required any b ) {
        return compare( toString( arguments.a ), toString( arguments.b ) ) == 0;
    }


    /**
     * failIfAsked
     *
     * Throws when failure simulation is on.
     */
    private void function failIfAsked() {
        if ( variables.failing ) {
            throw( type = "MockDeviceStore.Failure", message = "The mock device store was told to fail." );
        }
    }

}
