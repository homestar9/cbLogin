<cfoutput>

    <!--- getDisplayName() may be empty per the ILoginUser contract, so fall back to a generic greeting. --->
    <cfset displayName = args.user.getDisplayName()>

    <!---
        Device verification, not two-factor login: never call it two-factor here.
        No link on purpose. Anyone with the password can make us send this email,
        and without email.linkBaseUrl a link would be built from a Host header
        they control.
    --->
    <h1>Hello<cfif len( displayName )> #encodeForHtml( displayName )#</cfif>,</h1>
    <p>Someone signed in to your account with your password from a browser we have not seen before. Enter this code to finish signing in:</p>

    <p style="font-size: 28px; font-weight: bold; letter-spacing: 6px; text-align: center;">#encodeForHtml( args.code )#</p>

    <p>The code works once and expires in #encodeForHtml( args.minutes )# minutes.</p>

    <!-- Sub copy -->
    <table class="body-sub">
        <tr>
        <td>
            <p class="sub">If this was you, you can safely ignore the rest of this email.</p>
            <p class="sub">If this was <strong>not</strong> you, do not share this code. Someone knows your password: reset it right away from the sign-in page.</p>
        </td>
        </tr>
    </table>

    <p>Thank you.</p>

</cfoutput>
