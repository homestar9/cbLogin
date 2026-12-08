<cfscript>
// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;
</cfscript>
<cfoutput>
    <div class="#p#-card__head login-shell__head">
        <h1 class="#p#-card__title">Forbidden</h1>
    </div>

    #view(
        view = "shared/messages",
        module = "cblogin"
    )#

    <div class="#p#-card__body">
    </div>
</cfoutput>
