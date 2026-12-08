<cfscript>
// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;

// Loaded by handlers/TwoFactor.cfc: the method in use, and every method the user has.
method  = prc.twoFactor.method;
methods = prc.twoFactor.methods;
pending = prc.twoFactor.pending;

verifyUrl = event.buildLink( '#prc.entryPoint#.two-factor.' );
sendUrl   = event.buildLink( '#prc.entryPoint#.two-factor.send.' );
</cfscript>
<cfoutput>

    <div class="login-forms">

        <!--- One form for the whole page. No JavaScript: the server checks the code. --->
        <form
            id="two-factor-form"
            method="post"
            action="#verifyUrl#"
            data-testid="two-factor-form"
            novalidate
        >

            <div class="#p#-card__head login-shell__head">
                <div>
                    <h1 class="#p#-card__title">#encodeForHtml( prc.settings.twoFactor.header )#</h1>
                    <!--- Provider text. Encoded: a provider may build it from user data. --->
                    <p class="#p#-card__sub" data-testid="two-factor-prompt">#encodeForHtml( method.prompt )#</p>
                </div>
            </div>

            #view(
                view = "shared/messages",
                module = "cblogin"
            )#

            <div class="#p#-card__body">

                <cfif method.delivered && pending.sendFailed>
                    <p class="#p#-card__sub" data-testid="two-factor-send-failed">We could not send a code. Try again in a moment, or choose another method.</p>
                </cfif>

                <div class="#p#-field">
                    <label class="#p#-field__label" for="twoFactorCode">Verification code</label>
                    <span class="#p#-field__control">
                        <!--- one-time-code lets phones offer the code from a text message. --->
                        <input type="text"
                            id="twoFactorCode"
                            name="code"
                            value=""
                            placeholder=" "
                            maxlength="64"
                            autocomplete="one-time-code"
                            autocapitalize="off"
                            spellcheck="false"
                            <cfif method.numeric>inputmode="numeric"</cfif>
                            autofocus
                        />
                    </span>
                </div>

                <div class="login-buttons">

                    <!--- First submit button in the form, so pressing Enter verifies. --->
                    <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block">Verify</button>

                    <!--- Resending or switching method changes state, so these are POST
                          buttons, not links. `formaction` posts this same form to the send
                          action, and the button's own name/value says which method. --->
                    <cfif method.delivered>
                        <button type="submit"
                            formaction="#sendUrl#"
                            formnovalidate
                            name="methodId"
                            value="#encodeForHtmlAttribute( method.id )#"
                            class="#p#-btn #p#-btn--subtle #p#-btn--block"
                            data-testid="two-factor-resend"
                        >Send a new code</button>
                    </cfif>

                    <cfloop array="#methods#" item="other">
                        <cfif compare( other.id, method.id ) != 0>
                            <button type="submit"
                                formaction="#sendUrl#"
                                formnovalidate
                                name="methodId"
                                value="#encodeForHtmlAttribute( other.id )#"
                                class="#p#-btn #p#-btn--subtle #p#-btn--block"
                                data-testid="two-factor-switch"
                            >Use #encodeForHtml( other.label )# instead</button>
                        </cfif>
                    </cfloop>

                    <a href="#event.buildLink( '#prc.entryPoint#.' )#"
                        class="#p#-btn #p#-btn--subtle #p#-btn--block"
                        data-testid="two-factor-cancel"
                    >Back to log in</a>

                </div>

            </div>

        </form>

    </div>

</cfoutput>
