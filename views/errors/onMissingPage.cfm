<cfscript>
// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;
</cfscript>
<cfoutput>
    <div class="#p#-card__head login-shell__head">
        <h1 class="#p#-card__title">404: Not Found</h1>
    </div>
    <div class="#p#-card__body">
    </div>
</cfoutput>
