component{

	function configure(){
		setFullRewrites( true );
        route( "/widget/", "main.widget" );
        route( ":handler/:action?" ).end();
	}

}