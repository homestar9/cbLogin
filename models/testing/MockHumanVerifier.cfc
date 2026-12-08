/**
 * MockHumanVerifier
 *
 * Test implementation of `cblogin.interfaces.IHumanVerifier`. Verification
 * succeeds by default and can be changed with `setPasses()`.
 *
 * Auto-mapped via the `login` module namespace as `MockHumanVerifier@cblogin`.
 */
component
    implements="cblogin.interfaces.IHumanVerifier"
    singleton
    accessors="true"
{

    /**
     * Controls the result returned by `validateResponse()`.
     */
    property name="passes" type="boolean" default="true";

    /**
     * Counts `validateResponse()` calls so specs can prove the check really ran.
     */
    property name="calls" type="numeric" default="0";

    /**
     * init
     *
     * Initializes the mock with passes = true and no recorded calls.
     */
    function init() {
        variables.passes = true;
        variables.calls = 0;
        return this;
    }

    /**
     * resetCalls
     *
     * Sets the `validateResponse()` call count back to zero.
     */
    function resetCalls() {
        variables.calls = 0;
        return this;
    }

    /**
     * setPasses
     *
     * Sets the result for later `validateResponse()` calls.
     *
     * @passes True for success, false for failure.
     */
    function setPasses( required boolean passes ) {
        variables.passes = arguments.passes;
        return this;
    }

    /**
     * renderChallenge
     *
     * Returns a tiny marker so tests can assert the widget rendered.
     */
    string function renderChallenge() {
        return "<!-- mock-human-verifier-challenge -->";
    }

    /**
     * validateResponse
     *
     * Records the call and returns the current `passes` value regardless of
     * submitted form data.
     *
     * @formScope The current request collection.
     */
    boolean function validateResponse( required struct formScope ) {
        variables.calls++;
        return variables.passes;
    }

    /**
     * getHeadMarkup
     *
     * Returns an empty string because the mock needs no client script.
     */
    string function getHeadMarkup() {
        return "";
    }

}
