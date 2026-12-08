// Vitest configuration for the module's JavaScript tests.
//
// `environment: "jsdom"` gives each test a fake browser (document, window,
// localStorage), which the boot-script and DOM tests need.
//
// Tests live in resources/js/**, which box.json leaves out of the published
// package, so none of them ship. Run: `npm test`.
import { defineConfig } from "vitest/config";

export default defineConfig( {
	test: {
		environment: "jsdom",
		include: [ "resources/js/**/*.test.js" ],
		// Each spec imports { describe, it, expect } explicitly, which is clearer for
		// readers new to the tooling than relying on globals.
		globals: false
	}
} );
