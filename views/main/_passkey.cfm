<cfscript>
// Kit blocks take the active class prefix. Always write them #p#-name (see views/AGENTS.md).
p = prc.theme.prefix;
</cfscript>
<cfoutput>

    <!--- Passkey sign-in. Rendered by main/index only when `passkeys.provider` is set.

          The block starts `hidden`: components/passkey.js reveals it only when the browser
          supports passkeys, so a visitor without JavaScript never sees a dead button.

          The sign-in form is its own form, OUTSIDE #login-form (forms cannot nest), with an
          explicit action: the login form has none, so under the widget it would post to the
          host page. The script fills `credential`, `challenge` and `rememberMe`, then submits. --->
    <div class="login-passkey"
        data-login-passkey
        data-login-passkey-options-url="#encodeForHtmlAttribute( event.buildLink( '#prc.entryPoint#.passkey.options.' ) )#"
        data-login-passkey-ttl="#val( prc.settings.passkeys.pendingSeconds )#"
        data-testid="login-passkey"
        hidden
    >

        <div class="#p#-divider-label">or</div>

        <div class="login-buttons">
            <button type="button"
                class="#p#-btn #p#-btn--secondary #p#-btn--block"
                data-login-passkey-button
                data-testid="login-passkey-button"
            >Sign in with a passkey</button>
        </div>

        <form method="post"
            action="#encodeForHtmlAttribute( event.buildLink( '#prc.entryPoint#.passkey.' ) )#"
            data-login-passkey-form
        >
            <input type="hidden" name="credential" value="" />
            <input type="hidden" name="challenge" value="" />
            <input type="hidden" name="rememberMe" value="" />
            <input type="hidden" name="target" value="#encodeForHtmlAttribute( rc.target )#" />
        </form>

    </div>

</cfoutput>
