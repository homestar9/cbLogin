component 
    implements="cbsecurity.interfaces.IUserService"
    hint="I am a dummy user service for testing."
    singleton
{

    variables.users = [
        { id: 1, emailAddress: "admin@domain.com", password: "adminPassword" },
        { id: 2, emailAddress: "user@domain.com", password: "userPassword" },
        // Enrolled in MockTwoFactorProvider@cblogin: the only harness user with a second login step.
        { id: 3, emailAddress: "twofactor@domain.com", password: "twoFactorPassword" },
        // Has no 2FA yet. The browser specs name it in the mock's mustEnrolUsernames
        // (/main/browserEnrolUser) to walk through required set-up at login.
        { id: 4, emailAddress: "enrol@domain.com", password: "enrolPassword" }
    ];
    
    
    /**
     * constructor
     */
    UserService function init() {
        
        variables.users = variables.users.map( function( item, index ) {
            var user = new User();
            user.setId( item.id );
            user.setEmailAddress( item.emailAddress );
            user.setPassword( item.password );
            return user;
        } );
        
        return this;
    }



    /**
	 * Verify if the incoming username/password are valid credentials.
	 *
	 * @username The username
	 * @password The password
	 */
	boolean function isValidCredentials( required username, required password ) {
        return variables.users.filter( function( item, index ) {
            return item.getEmailAddress() == username && item.getPassword() == password;
        } ).len() > 0;
    };

	/**
	 * Retrieve a user by username
	 *
	 * @return User that implements IAuthUser and IUser
	 */
	function retrieveUserByUsername( required username ) {
        var match = variables.users.filter( function( item, index ) {
            return item.getEmailAddress() == username;
        } );

        if ( match.len() ) {
            return match[ 1 ];
        }
        return new User();
    };


    function retrieveUsernameById( required id ) {
        var match = variables.users.filter( function( item, index ) {
            return item.getId() == id;
        } );

        if ( match.len() ) {
            return match[ 1 ].getEmailAddress();
        }
        return "";
    };

	/**
	 * Retrieve a user by unique identifier
	 *
	 * @id The unique identifier
	 *
	 * @return User that implements IAuthUser
	 */
	function retrieveUserById( required id ) {
        var match = variables.users.filter( function( item, index ) {
            return item.getId() == id;
        } );

        if ( match.len() ) {
            return match[ 1 ];
        }
        return new User();
    };

}