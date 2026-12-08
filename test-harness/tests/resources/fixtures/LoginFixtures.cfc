/**
 * LoginFixtures
 *
 * Factory CFC returning structs/arrays used by login-module tests. Lets
 * specs drop inline literals in favor of named, intent-revealing fixtures.
 */
component singleton {

	/**
	 * A valid login payload (form params) for a known harness user.
	 */
	public struct function validLoginPayload() {
		return {
			"username": "admin@domain.com",
			"password": "adminPassword"
		};
	}

	/**
	 * A valid login payload for the second seeded harness user.
	 */
	public struct function secondaryLoginPayload() {
		return {
			"username": "user@domain.com",
			"password": "userPassword"
		};
	}

	/**
	 * Login payload that will fail credential check (bad password).
	 */
	public struct function badPasswordPayload() {
		return {
			"username": "admin@domain.com",
			"password": "wrong-password"
		};
	}

	/**
	 * Array of structs describing invalid login scenarios.
	 *
	 * Each scenario has:
	 *   payload        - the form values to POST
	 *   _expectFields  - field names the test should see in `prc.errorFields`
	 *   description    - human-readable label shown in the test title
	 */
	public array function invalidLoginPayloadScenarios() {
		return [
			{
				"description": "Missing username and password",
				"payload": {},
				"_expectFields": [ "username", "password" ]
			},
			{
				"description": "Username is not an email",
				"payload": { "username": "notanemail", "password": "somepassword" },
				"_expectFields": [ "username" ]
			},
			{
				"description": "Username exceeds maxSize",
				"payload": {
					"username": repeatString( "a", 130 ) & "@example.com",
					"password": "somepassword"
				},
				"_expectFields": [ "username" ]
			},
			{
				"description": "Password exceeds maxSize",
				"payload": {
					"username": "admin@domain.com",
					"password": repeatString( "p", 200 )
				},
				"_expectFields": [ "password" ]
			}
		];
	}

	/**
	 * A reset-key fixture that is already expired by 1 hour.
	 */
	public struct function expiredResetKeyFixture() {
		return {
			"emailAddress": "admin@domain.com",
			"key": "expired-key-#createUuid()#",
			"expirationDate": dateAdd( "h", -1, now() )
		};
	}

	/**
	 * A reset-key fixture that is fresh (expires in 1 hour).
	 */
	public struct function freshResetKeyFixture() {
		return {
			"emailAddress": "admin@domain.com",
			"key": "fresh-key-#createUuid()#",
			"expirationDate": dateAdd( "h", 1, now() )
		};
	}

	/**
	 * A blocked-ip fixture row that is currently active.
	 */
	public struct function activeBlockedIpFixture() {
		return {
			"ipAddress":   "10.0.0.99",
			"unblockDate": dateAdd( "n", 30, now() )
		};
	}

	/**
	 * A blocked-ip fixture row whose unblockDate has already passed.
	 */
	public struct function expiredBlockedIpFixture() {
		return {
			"ipAddress":   "10.0.0.99",
			"unblockDate": dateAdd( "n", -5, now() )
		};
	}

	/**
	 * A canned password update payload (matching newPassword/confirm).
	 */
	public struct function validPasswordUpdatePayload() {
		return {
			"newPassword":        "Brand-new-password-1234",
			"newPasswordConfirm": "Brand-new-password-1234"
		};
	}

	/**
	 * Password update payload whose confirm field does not match.
	 */
	public struct function mismatchedPasswordUpdatePayload() {
		return {
			"newPassword":        "Brand-new-password-1234",
			"newPasswordConfirm": "Different-password-1234"
		};
	}

}
