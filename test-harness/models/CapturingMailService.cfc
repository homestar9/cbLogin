/**
 * CapturingMailService
 *
 * A harness stand-in for `mailService@cbmailservices` that sends nothing and
 * keeps every email instead. Specs and the browser helper
 * (`/main/browserDeviceCheck`) point `settings.mailService` at it to read the
 * device verification code the way a user would. Only the two calls the login
 * module makes are here: `newMail()` and `send()`.
 */
component singleton {

    /**
     * init
     *
     * Starts with no emails and sending working.
     */
    function init() {
        return reset();
    }

    /**
     * reset
     *
     * Forgets every email and makes sending work again.
     */
    function reset() {
        variables.sent    = [];
        variables.failing = false;
        return this;
    }

    /**
     * setFailing
     *
     * When true, send() reports an error, as a broken mailer would.
     *
     * @failing Whether sending should fail.
     */
    function setFailing( required boolean failing ) {
        variables.failing = arguments.failing;
        return this;
    }

    /**
     * newMail
     *
     * Returns the email's fields as a struct.
     */
    struct function newMail() {
        // Copied key by key: Adobe's arguments scope is not a plain struct.
        var mail = {};
        for ( var key in arguments ) {
            mail[ key ] = arguments[ key ];
        }
        return mail;
    }

    /**
     * send
     *
     * Keeps the email (also when failing, so a spec can see the attempt) and
     * returns a result in the shape of cbMailServices' Mail bean.
     *
     * @mail The struct newMail() returned.
     */
    any function send( required struct mail ) {
        variables.sent.append( arguments.mail );
        return new CapturingMailResult( variables.failing );
    }

    /**
     * getSent
     *
     * Returns every email kept, oldest first.
     */
    array function getSent() {
        return variables.sent;
    }

    /**
     * getLastCode
     *
     * Returns the 6-digit code in the newest email, or "".
     */
    string function getLastCode() {
        if ( !variables.sent.len() ) {
            return "";
        }
        var body  = variables.sent[ variables.sent.len() ].body;
        var found = reFind( ">\s*([0-9]{6})\s*</p>", body, 1, true );
        return found.pos[ 1 ] ? mid( body, found.pos[ 2 ], found.len[ 2 ] ) : "";
    }

}
