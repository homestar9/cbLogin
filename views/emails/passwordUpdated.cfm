<cfoutput>

    <!--- getDisplayName() may be empty per the ILoginUser contract, so fall back to a generic greeting. --->
    <cfset displayName = args.user.getDisplayName()>

    <h1>Hello<cfif len( displayName )> #encodeForHtml( displayName )#</cfif>,</h1>
    <p>This is a confirmation that the password for your account was just changed.</p>

    <!-- Sub copy -->
    <table class="body-sub">
        <tr>
        <td>
            <p class="sub">If you made this change, you can safely ignore this email.</p>
            <p class="sub">If you did <strong>not</strong> make this change, please reset your password right away or contact us immediately so we can help secure your account.</p>
        </td>
        </tr>
    </table>

    <p>Thank you.</p>

</cfoutput>
