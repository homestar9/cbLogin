<cfscript>
param args.dualForm = true; // when true, the reset link swaps to the reset panel on this page
param prc.passkeysEnabled = false; // set by Main.index; adds the `webauthn` autofill token

// Kit blocks take the active class prefix (login- standalone, the host's under a theme
// provider). Always write them #p#-name: it is the one form the PurgeCSS build can see.
p = prc.theme.prefix;
</cfscript>
<cfoutput>

    <form
        id="login-form"
        method="post"
        data-testid="login-form"
        novalidate
    >

        <div class="#p#-card__head login-shell__head">
            <h1 class="#p#-card__title">#prc.settings.login.header#</h1>
        </div>

        #view(
            view = "shared/messages",
            module = "cblogin"
        )#

        <div class="#p#-card__body">

            <div class="#p#-stack">

                <div class="#p#-field">
                    <label class="#p#-field__label" for="username">#prc.settings.username.label#</label>
                    <span class="#p#-field__control">
                        <!--- The kit floats labels with :placeholder-shown, so every input
                              carries a placeholder; " " when none is configured. --->
                        <input type="email"
                            id="username"
                            name="username"
                            value="#encodeForHtmlAttribute( rc.username )#"
                            placeholder="#len( prc.settings.username.placeholder ) ? encodeForHtmlAttribute( prc.settings.username.placeholder ) : ' '#"
                            autocomplete="#encodeForHtmlAttribute( prc.passkeysEnabled ? trim( prc.settings.username.autocomplete & ' webauthn' ) : prc.settings.username.autocomplete )#"
                            data-type="#encodeForHtmlAttribute( prc.settings.username.type )#"
                            aria-describedby="username-error"
                        />
                    </span>
                    <!--- Filled by JustValidate (components/validatorDefaults.js). Hidden
                          until it holds a message: the kit always shows __error. --->
                    <div class="#p#-field__error" id="username-error" hidden></div>
                </div>

                <div class="#p#-field">
                    <label class="#p#-field__label" for="password">#prc.settings.password.label#</label>
                    <span class="#p#-field__control">
                        <input
                            type="password"
                            id="password"
                            name="password"
                            placeholder="#len( prc.settings.password.placeholder ) ? encodeForHtmlAttribute( prc.settings.password.placeholder ) : ' '#"
                            value=""
                            autocomplete="#encodeForHtmlAttribute( prc.settings.password.autocomplete )#"
                            aria-describedby="password-error"
                        />
                        <!--- Show/hide toggle. The label stays fixed and aria-pressed carries
                              the state (components/toggle-password.js). --->
                        <button type="button"
                            class="#p#-field__action"
                            id="togglePassword"
                            aria-label="Show password"
                            aria-pressed="false"
                            aria-controls="password"
                        >
                            #view( view = "shared/_eyeIcons", module = "cblogin" )#
                        </button>
                    </span>
                    <div class="#p#-field__error" id="password-error" hidden></div>
                </div>

                <cfif prc.settings.rememberMe.enabled>
                    <label class="#p#-check">
                        <input type="checkbox"
                            id="rememberMe"
                            name="rememberMe"
                            value="1"
                        />
                        <span class="#p#-check__label">#prc.settings.rememberMe.label#</span>
                    </label>
                </cfif>

            </div>

            <cfif prc.humanCheckRequired>
                <div class="login-captcha-wrapper">
                    #prc.humanVerifier.renderChallenge()#
                </div>
            </cfif>

            <div class="login-buttons">

                <button type="submit"
                    name="submit2"
                    class="#p#-btn #p#-btn--primary #p#-btn--block"
                    value="Log In"
                >Log In</button>

                <!--- A real link to the reset page, so it works without JavaScript. With
                      dualForm, components/panelSwap.js turns it into a swap to the reset
                      panel on this page. --->
                <a href="#event.buildLink( '#prc.entryPoint#.reset.' )#"
                    class="#p#-btn #p#-btn--subtle #p#-btn--block"
                    data-testid="login-recover"
                    <cfif args.dualForm>
                        data-login-swap="login-reset-panel"
                        aria-controls="login-reset-panel"
                        aria-expanded="false"
                    </cfif>
                    >Reset your password?</a>

            </div>

            <input type="hidden" name="target" value="#encodeForHtmlAttribute( rc.target )#" />

        </div>

    </form>

</cfoutput>
