<cfscript>
user = auth().getUser();

// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;
</cfscript>
<cfoutput>

    <div class="#p#-card__head login-shell__head">
        <div>
            <h1 class="#p#-card__title">You are Logged In</h1>
            <p class="#p#-card__sub" data-testid="user-already">Welcome #encodeForHtml( user.getDisplayName() )#</p>
        </div>
    </div>

    #view(
        view = "shared/messages",
        module = "cblogin"
    )#

    <div class="#p#-card__body">

        <div class="login-buttons">

            <!--- Continue button: the handler resolves the destination (explicit
                  alreadyLoggedIn.continueTarget, else the return target) and hands us an
                  empty string when there is nowhere useful to go -- e.g. the destination
                  would be this login page again. See LoginService.resolveContinueUrl(). --->
            <cfif structKeyExists( prc, "continueUrl" ) && len( prc.continueUrl )>
                <a href="#encodeForHtmlAttribute( prc.continueUrl )#"
                   class="#p#-btn #p#-btn--primary #p#-btn--block"
                   data-testid="already-continue">#encodeForHtml( prc.settings.alreadyLoggedIn.continueLabel )#</a>
            </cfif>

            <!--- Logout must POST: handlers/Logout.cfc answers 405 to a GET (login 2.0),
                  so a plain anchor here would be a dead link. --->
            <form method="post" action="#event.buildLink( 'cblogin:logout.' )#" data-testid="already-logout">
                <button type="submit" class="#p#-btn #p#-btn--subtle #p#-btn--block">Not #encodeForHtml( user.getDisplayName() )#? Log out</button>
            </form>

        </div>

    </div>

    <cfif len( trim( prc.settings.alreadyLoggedIn.message ) )>
        <div class="#p#-card__foot">
            <!--- RAW HTML BY DESIGN: alreadyLoggedIn.message is developer-authored
                  module config, the same trust level as this view's own markup
                  (hosts want to render links here). Never populate it from user
                  input. --->
            #prc.settings.alreadyLoggedIn.message#
        </div>
    </cfif>

</cfoutput>
