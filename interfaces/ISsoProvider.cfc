/**
 * ISsoProvider
 *
 * Defines the service behind "Sign in with ..." buttons (single sign-on through
 * an outside identity provider such as Google). The module ships no production
 * implementation. A host selects one with `sso.provider`, for example the
 * `loginSso` module's `SsoProvider@loginSso` (see docs/configuration.md,
 * "Single sign-on").
 *
 * The module owns the flow: the buttons, the one-time `state` value, the
 * pending sign-in kept in the session, throttling, audit, the hand-off to the
 * two-factor step and the login itself. The provider owns the protocol (PKCE,
 * nonce, the token exchange and its checks) and decides which of the host's
 * users an outside account belongs to.
 *
 * The provider holds no per-request state. Anything it needs between start()
 * and finish() goes in `flow`, which the module keeps in the session and
 * hands back once. The module deletes the pending sign-in and checks `state`
 * BEFORE it calls finish(), so a callback is single use whatever the provider does.
 *
 * What a provider MUST do:
 *
 * - Put the module's `state` in the authorization URL unchanged.
 * - Use the `callbackUrl` it is given, in start() and finish(). Never build one
 *   from the request's Host or X-Forwarded-Host header.
 * - Read an id_token only from its own server-to-server token response, never
 *   from a request parameter.
 * - Link an outside account to an existing user by email address only when the
 *   identity provider controls that mailbox AND the host has verified it.
 *   Otherwise an attacker who controls the address at the provider takes over
 *   the account.
 * - Keep codes, tokens, secrets and email addresses out of exception messages.
 *   The module writes `ssoRejected` messages to the audit log.
 */
interface {

    /**
     * getProviders
     *
     * Returns one `{ id, label }` struct per button, in display order. `id` is
     * 1 to 50 characters of `a-z`, `0-9`, `_` or `-`; `label` is the button
     * text after "Sign in with". It runs on every login page, so it MUST NOT
     * reach the network.
     *
     * @context Reserved for later use; empty today.
     */
    array function getProviders( struct context );

    /**
     * start
     *
     * Returns `{ url, flow }`: `url` is the identity provider's authorization
     * URL (http or https) carrying `context.state`; `flow` is a struct of
     * simple values (such as a PKCE verifier and a nonce) the module hands
     * back to finish().
     *
     * @providerId One of the ids getProviders() returned.
     * @context    `{ state, callbackUrl }`.
     */
    struct function start( required string providerId, required struct context );

    /**
     * finish
     *
     * Checks the identity provider's answer and returns the host's user (an
     * `ILoginUser`) it belongs to. Nobody is logged in here.
     *
     * Throw `ssoRejected` for a sign-in that is refused: an unknown account, a
     * bad code, a failed check. The module counts it as a failed login
     * attempt; the message is the reason, for the audit log only. Throw
     * `ssoUnavailable` when the identity provider or the configuration is
     * broken; the module refuses the sign-in but does not count it. The module
     * treats any other exception as `ssoUnavailable`.
     *
     * @providerId The provider the sign-in started with (from the session, never the URL).
     * @params     The callback's query string values (`code`, `state`, `error`, ...).
     * @context    `{ callbackUrl, flow }`: the same callback URL start() was given, and its `flow`.
     */
    any function finish( required string providerId, required struct params, required struct context );

}
