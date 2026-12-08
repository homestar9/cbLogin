<cfoutput>

    <h1>Hello,</h1>
    <p>You recently requested to reset your password on our website. Use the button below to reset it. <strong>For your security, this password reset request will expire in #args.expireHours# hours.</strong></p>

    <!-- Action -->
    <table class="body-action" align="center" width="100%" cellpadding="0" cellspacing="0">
        <tr>
        <td align="center">
            <!--- 
                Border based button
                https://litmus.com/blog/a-guide-to-bulletproof-buttons-in-email-design 
            --->
            <table width="100%" border="0" cellspacing="0" cellpadding="0">
            <tr>
                <td align="center">
                <table border="0" cellspacing="0" cellpadding="0">
                    <tr>
                    <td>
                        <a href="#args.link#" class="button button--green" target="_blank">Reset your password</a>
                    </td>
                    </tr>
                </table>
                </td>
            </tr>
            </table>
        </td>
        </tr>
    </table>

    <p>If you did not request a password reset, please ignore this email or contact us if you have questions.</p>
    <p>Thank you.</p>

    <!-- Sub copy -->
    <table class="body-sub">
        <tr>
        <td>
            <p class="sub">If have trouble with the button above, copy and paste the URL below into your favorite web browser's address bar.</p>
            <p class="sub">#args.link#</p>
        </td>
        </tr>
    </table>

</cfoutput>