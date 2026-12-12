<cfscript>
// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;
enrolmentId = prc.enrolment.enrolmentId;
</cfscript>
<cfoutput>
<div class="login-forms" data-testid="enrol-page">

    <div class="#p#-card__head login-shell__head">
        <div>
            <h1 class="#p#-card__title">Set up two-factor login</h1>
            <p class="#p#-card__sub" data-testid="enrol-user">#encodeForHtml( prc.enrolment.user.getUsername() )#</p>
        </div>
    </div>

    #view( view = "shared/messages", module = "cblogin" )#

    <div class="#p#-card__body">

        <cfif prc.enrolled>
            <p class="#p#-card__sub" data-testid="enrol-done">Two-factor login is set up.</p>
        <cfelse>
            <form method="post" action="#event.buildLink( 'enrol.confirm' )#" data-testid="enrol-setup-form">
                <input type="hidden" name="enrolmentId" value="#encodeForHtmlAttribute( enrolmentId )#" />
                <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block" data-testid="enrol-setup">Set up</button>
            </form>
        </cfif>

        <div class="login-buttons">
            <form method="post" action="/login/two-factor/finish/" data-testid="enrol-finish-form">
                <input type="hidden" name="enrolmentId" value="#encodeForHtmlAttribute( enrolmentId )#" />
                <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block" data-testid="enrol-continue">Continue</button>
            </form>
            <form method="post" action="/login/logout/" data-testid="enrol-cancel-form">
                <button type="submit" class="#p#-btn #p#-btn--subtle #p#-btn--block" data-testid="enrol-cancel">Cancel</button>
            </form>
        </div>

    </div>

</div>
</cfoutput>
