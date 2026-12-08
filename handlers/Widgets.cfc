
component 
    extends="BaseHandler"
    hint="I handle rendering widgets"
{

    /**
     * login
     *
     * Runs the main login action and optionally returns only the login form view.
     *
     * @event  The current request context.
     * @rc     The request collection.
     * @prc    The private request collection.
     * @widget Whether to return the form view as a widget.
     */
    function login( event, rc, prc, widget=false ) {

        runEvent( "cblogin:main.index" );

        if ( arguments.widget ) {
            return view(
                view = settings.views.mainForm,
                module = "cblogin"
            );
        }

    }

}
