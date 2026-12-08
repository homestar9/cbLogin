<cfoutput>
<h1>Widget Test</h1>

<p>This should show the login form</p>

#runEvent( 
    event = "cblogin:widgets.login",
    eventArguments = {
        widget = true
    } 
)#

</cfoutput>