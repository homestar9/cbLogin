// Runs once before the browser smoke tests.
//
// It reinitialises the harness app so mixr reloads includes/vite-manifest.json. Without
// it, a server started before the last `npm run build` asks for the old hashed files,
// and every page renders without CSS.

/**
 * Reinitialises the harness, or stops the run with a message that says what to do.
 *
 * @param {import("@playwright/test").FullConfig} config The resolved Playwright config.
 */
export default async function globalSetup( config ) {
	const baseURL = config.projects[ 0 ].use.baseURL;
	let response;
	try {
		response = await fetch( baseURL + "/login/?fwreinit=1" );
	} catch ( error ) {
		throw new Error(
			`No login harness answered at ${ baseURL }. Start one with ` +
			"`box run-script start:2023`, run `npm run build`, then try again. " +
			"(Set LOGIN_BASE_URL to use another server.)"
		);
	}
	if ( !response.ok ) {
		throw new Error( `The harness answered ${ response.status } to /login/?fwreinit=1.` );
	}
}
