<cfoutput>

    <cfif auth().isLoggedIn()>
        #view( "main/_already" )#
    <cfelse>

        <div class="login-forms">
            #view( prc.viewConfig.resetForm )#
        </div>

    </cfif>

</cfoutput>
