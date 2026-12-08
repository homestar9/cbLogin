// Playwright configuration for the browser smoke tests (test-harness/browser/).
//
// These cover what Vitest's jsdom cannot: real layout at phone widths, focus rings,
// the strength meter, keyboard panel swaps, colour mode and a strict CSP. They drive
// the Microsoft Edge already installed on the machine (`channel: "msedge"`), so
// Playwright downloads no browsers.
//
// They run against a live harness server, not a Vite dev server:
//
//   box run-script start:2023
//   npm run build
//   npm run test:browser
//
// Point them at another server with LOGIN_BASE_URL. The specs live outside
// resources/js, so Vitest never collects them and PurgeCSS never scans them.
import { defineConfig } from "@playwright/test";

export default defineConfig( {
	testDir: "test-harness/browser",
	globalSetup: "./test-harness/browser/globalSetup.js",
	// One worker: the specs share one harness server, and the update spec primes a
	// reset key on a shared in-memory user.
	workers: 1,
	fullyParallel: false,
	reporter: [ [ "list" ] ],
	use: {
		baseURL: process.env.LOGIN_BASE_URL || "http://localhost:55725",
		channel: "msedge",
		headless: true
	}
} );
