/**
 * StepslessTwoFactorProvider
 *
 * A two-factor provider WITHOUT the `ITwoFactorEnrolmentSteps` methods: it
 * passes every other call to `MockTwoFactorProvider@cblogin`. TwoFactorSetupTest
 * names it to prove that `twoFactor.enrolment.enabled` with such a provider
 * keeps required set-up off (and logs an error) instead of breaking logins.
 */
component singleton {

    property name="mock" inject="MockTwoFactorProvider@cblogin";

    /**
     * getMethods
     *
     * @user    The user who passed the first step.
     * @context How the user got this far.
     */
    array function getMethods( required any user, required struct context ) {
        return variables.mock.getMethods( argumentCollection = arguments );
    }

    /**
     * sendCode
     *
     * @user     The user to send the code to.
     * @methodId The method to send with.
     */
    boolean function sendCode( required any user, required string methodId ) {
        return variables.mock.sendCode( argumentCollection = arguments );
    }

    /**
     * verifyCode
     *
     * @user     The user being verified.
     * @methodId The method the code belongs to.
     * @code     The submitted code.
     */
    boolean function verifyCode( required any user, required string methodId, required string code ) {
        return variables.mock.verifyCode( argumentCollection = arguments );
    }

    /**
     * requiresEnrolment
     *
     * @user    The user who passed the first step.
     * @context How the user got this far.
     */
    boolean function requiresEnrolment( required any user, required struct context ) {
        return variables.mock.requiresEnrolment( argumentCollection = arguments );
    }

}
