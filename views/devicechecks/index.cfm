<cfscript>
// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;

// Loaded by handlers/DeviceChecks.cfc. Nobody is logged in yet.
// Device verification, not two-factor login: never call it two-factor here.
deviceCheck = prc.deviceCheck;

verifyUrl = event.buildLink( '#prc.entryPoint#.device.' );
sendUrl   = event.buildLink( '#prc.entryPoint#.device.send.' );
</cfscript>
<cfoutput>

    <div class="login-forms">

        <!--- One form for the whole page. No JavaScript: the server checks the code. --->
        <form
            id="device-check-form"
            method="post"
            action="#verifyUrl#"
            data-testid="device-check-form"
            novalidate
        >

            <div class="#p#-card__head login-shell__head">
                <div>
                    <h1 class="#p#-card__title">#encodeForHtml( prc.settings.deviceVerification.header )#</h1>
                    <p class="#p#-card__sub" data-testid="device-check-prompt">This is a new device. We sent a code to #encodeForHtml( deviceCheck.address )#.</p>
                </div>
            </div>

            #view(
                view = "shared/messages",
                module = "cblogin"
            )#

            <div class="#p#-card__body">

                <div class="#p#-field">
                    <label class="#p#-field__label" for="deviceCode">Sign-in code</label>
                    <span class="#p#-field__control">
                        <!--- one-time-code lets browsers and phones offer the code from the email. --->
                        <input type="text"
                            id="deviceCode"
                            name="code"
                            value=""
                            placeholder=" "
                            maxlength="64"
                            autocomplete="one-time-code"
                            autocapitalize="off"
                            spellcheck="false"
                            inputmode="numeric"
                            autofocus
                        />
                    </span>
                </div>

                <div class="login-buttons">

                    <!--- First submit button in the form, so pressing Enter verifies. --->
                    <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block">Verify</button>

                    <!--- Sending changes state, so this is a POST button, not a link.
                          `formaction` posts this same form to the send action. --->
                    <button type="submit"
                        formaction="#sendUrl#"
                        formnovalidate
                        class="#p#-btn #p#-btn--subtle #p#-btn--block"
                        data-testid="device-check-resend"
                    >Send a new code</button>

                    <a href="#event.buildLink( '#prc.entryPoint#.' )#"
                        class="#p#-btn #p#-btn--subtle #p#-btn--block"
                        data-testid="device-check-cancel"
                    >Back to sign in</a>

                </div>

            </div>

        </form>

    </div>

</cfoutput>
