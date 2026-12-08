/**
 * IHumanVerifier
 *
 * Defines a service that validates a human-verification challenge, such as
 * reCAPTCHA, hCaptcha, or Turnstile. The module ships no production
 * implementation. A host selects one with `security.humanVerifier`.
 *
 * When the setting is empty, the module skips this challenge. IP throttling
 * uses its own security settings.
 */
interface {

    /**
     * renderChallenge
     *
     * Returns HTML to insert into the login and reset forms. May return an
     * empty string when the verifier has no visible widget.
     */
    string function renderChallenge();

    /**
     * validateResponse
     *
     * Validates provider-specific values from the submitted form.
     *
     * @formScope The submitted request values.
     */
    boolean function validateResponse( required struct formScope );

    /**
     * getHeadMarkup
     *
     * Returns markup to insert into the page's `<head>`. May return an empty
     * string when no additional markup is required.
     */
    string function getHeadMarkup();

}
