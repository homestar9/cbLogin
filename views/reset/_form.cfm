<cfscript>
param args.dualForm = false;

// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;
</cfscript>

<cfoutput>

    <form
        id="reset-form"
        method="post"
        action="#event.buildLink( '#prc.entryPoint#.reset.' )#"
        data-testid="reset-form"
        novalidate
    >

        <div class="#p#-card__head login-shell__head">
            <h1 class="#p#-card__title">#prc.settings.reset.header#</h1>
        </div>

        #view(
            view = "shared/messages",
            module = "cblogin"
        )#

        <div class="#p#-card__body">

            <div class="#p#-field">
                <label class="#p#-field__label" for="resetEmailAddress">Email Address</label>
                <span class="#p#-field__control">
                    <input type="email"
                        id="resetEmailAddress"
                        name="emailAddress"
                        value=""
                        placeholder=" "
                        autocomplete="email"
                        aria-describedby="resetEmailAddress-error"
                    />
                </span>
                <div class="#p#-field__error" id="resetEmailAddress-error" hidden></div>
            </div>

            <cfif prc.humanCheckRequired>
                <div class="login-captcha-wrapper">
                    #prc.humanVerifier.renderChallenge()#
                </div>
            </cfif>

            <div class="login-buttons">

                <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block">
                    Reset Password
                </button>

                <!--- A real link back to the login page; with dualForm, a swap back to the
                      login panel on the same page (components/panelSwap.js). --->
                <a href="#event.buildLink( '#prc.entryPoint#.' )#"
                    class="#p#-btn #p#-btn--subtle #p#-btn--block"
                    <cfif args.dualForm>
                        data-login-swap="login-login-panel"
                        aria-controls="login-login-panel"
                        aria-expanded="false"
                    </cfif>
                >Cancel</a>

            </div>

        </div>

    </form>

</cfoutput>
