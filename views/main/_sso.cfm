<cfscript>
// Kit blocks take the active class prefix. Always write them #p#-name (see views/AGENTS.md).
p = prc.theme.prefix;
</cfscript>
<cfoutput>

    <!--- "Sign in with ..." buttons. Rendered by main/index only when the SSO provider
          lists at least one (prc.ssoButtons, set by Main.index).

          Its own form, OUTSIDE #login-form (forms cannot nest), with an explicit action.
          It cannot be a `formaction` button inside the login form: the login form's
          validation script re-submits with form.submit(), which drops `formaction`.
          It needs no JavaScript. Labels are text only: hosts that want a logo shadow
          this view and serve the image themselves. --->
    <div class="login-sso" data-testid="login-sso">

        <div class="#p#-divider-label">or</div>

        <form method="post"
            action="#encodeForHtmlAttribute( event.buildLink( '#prc.entryPoint#.sso.start.' ) )#"
            data-login-sso-form
        >
            <div class="login-buttons">
                <cfloop array="#prc.ssoButtons#" item="button">
                    <button type="submit"
                        name="provider"
                        value="#encodeForHtmlAttribute( button.id )#"
                        class="#p#-btn #p#-btn--secondary #p#-btn--block"
                        data-testid="login-sso-#encodeForHtmlAttribute( button.id )#"
                    >Sign in with #encodeForHtml( button.label )#</button>
                </cfloop>
            </div>
            <input type="hidden" name="target" value="#encodeForHtmlAttribute( rc.target )#" />
        </form>

    </div>

</cfoutput>
