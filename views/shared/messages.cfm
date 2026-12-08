<cfoutput>
    <cfif !cbMessageBox().isEmptyMessage()>
        <!--- The flash message slot between the card head and body (module block). --->
        <div class="login-messages">
            #view(
                view   = "shared/messageBox",
                module = "cblogin",
                args   = { msgStruct: cbMessageBox().getMessage() }
            )#
        </div>
        <cfset cbMessageBox().clearMessage()>
    </cfif>
</cfoutput>
