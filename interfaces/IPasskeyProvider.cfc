/**
 * IPasskeyProvider
 *
 * Defines the service that checks a passkey sign-in (WebAuthn). The module
 * ships no production implementation. A host selects one with
 * `passkeys.provider`, usually a small adapter around a verifier module such
 * as cbpasskeys (see docs/configuration.md, "Passkeys").
 *
 * The module owns the flow: the button, the challenge, the sign-in route,
 * throttling, audit and the login itself. The provider owns the WebAuthn
 * checks and the stored credentials.
 *
 * The provider holds no per-request state. The module issues the challenge
 * through `getAuthenticationOptions()`, keeps it in the session, deletes it
 * before asking the provider to verify, and passes it back as
 * `expectedChallenge`. So a challenge is single use whatever the provider does.
 *
 * What a provider MUST do:
 *
 * - Take `rpId` and the allowed origins from its own configuration. Never
 *   derive them from the request's Host or X-Forwarded-Host header.
 * - Ask for user verification (a PIN or biometric) and report whether the
 *   authenticator did it. The module refuses a sign-in without it, because
 *   a passkey login skips the two-factor step.
 * - Leave `allowCredentials` empty, so the options never reveal a user.
 * - Check the signature, the challenge, the origin, the rpId hash, the
 *   sign count, and that the credential belongs to the user it names.
 */
interface {

    /**
     * getAuthenticationOptions
     *
     * Returns the options for `navigator.credentials.get()`, in the JSON
     * shape browsers accept (PublicKeyCredentialRequestOptionsJSON). It MUST
     * hold a fresh, random, base64url `challenge`, an empty
     * `allowCredentials`, and `userVerification: "required"`.
     */
    struct function getAuthenticationOptions();

    /**
     * verifyAuthentication
     *
     * Checks a passkey assertion. Returns a struct:
     *
     * - `verified` (boolean): true only when every check passed.
     * - `userId` (string): the id of the user the credential belongs to.
     * - `userVerified` (boolean): true when the authenticator verified the user.
     * - `reason` (string): why it failed. It goes to the audit log only, never
     *   to the visitor.
     *
     * Return `verified: false` for a credential that was rejected; the module
     * counts it as a failed login attempt. THROW only when the provider itself
     * is broken (store unreachable, misconfigured); the module refuses the
     * login but does not count it against the visitor's IP.
     *
     * @credential        The browser's PublicKeyCredential, as JSON (its `toJSON()` shape).
     * @expectedChallenge The base64url challenge the module issued for this attempt.
     */
    struct function verifyAuthentication( required struct credential, required string expectedChallenge );

}
