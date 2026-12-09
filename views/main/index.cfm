<cfscript>
param args.dualForm = true; // whether we show password reset and login on the same form
param prc.passkeysEnabled = false; // set by Main.index when `passkeys.provider` is set
param prc.ssoButtons = []; // set by Main.index from the SSO provider's list
</cfscript>
<cfoutput>

    <cfif auth().isLoggedIn()>
        #view( prc.viewConfig.mainAlready )#
    <cfelse>

        <!--- With dualForm, both forms render and components/panelSwap.js swaps between
              them with the `hidden` attribute. Without JavaScript the reset panel stays
              hidden and the reset link goes to its own page. --->
        <div class="login-forms" id="login-login-panel" data-login-panel>
            #view(
                view = prc.viewConfig.mainForm,
                args = {
                    "dualForm": args.dualForm
                }
            )#
            <!--- Outside mainForm, so a host that shadows the form keeps the passkey button. --->
            <cfif prc.passkeysEnabled>
                #view( view = prc.viewConfig.mainPasskey )#
            </cfif>
            <cfif prc.ssoButtons.len()>
                #view( view = prc.viewConfig.mainSso )#
            </cfif>
        </div>

        <cfif args.dualForm>
            <div class="login-forms" id="login-reset-panel" data-login-panel hidden>
                #view(
                    view = prc.viewConfig.resetForm,
                    args = {
                        "dualForm": args.dualForm
                    }
                )#
            </div>
        </cfif>

    </cfif>

</cfoutput>
