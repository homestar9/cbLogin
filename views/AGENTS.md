# AGENTS.md: views/

Extends the root [AGENTS.md](../AGENTS.md). Views use the Nocturne UI kit's markup. Class reference: `node_modules/@homestar9/nocturne-ui/skill/components.md`. Naming and module-CSS rules are in `resources/scss/README.md`.

## The `p` prefix

Every view starts with `<cfset p = prc.theme.prefix>` (or `p = prc.theme.prefix` in cfscript). The prefix is `login` standalone and the host's own (for example `cms`) under a theme provider.

- Kit blocks: `#p#-card`, `#p#-field__error`, `#p#-btn #p#-btn--primary #p#-btn--block`.
- Module blocks are plain `login-*` in every mode: `login-shell`, `login-brand`, `login-meta`, `login-messages`, `login-buttons`, `login-captcha-wrapper`, `login-passkey`, `login-sso`, `login-svg`, `login-forms`.
- Write each class in full as `#p#-name`. A composed class such as `#p#-alert--#tone#` fails the build; write one literal class per branch, as `shared/messageBox.cfm` does.
- A new module block must not reuse a kit block name, because both share `login-` standalone. Check `components.md` first.
- Size inline SVGs with `login-svg` (`--xs`, `--sm`, `--lg`). The kit sizes only `<i>` icons.
- Render `__error` slots with `hidden`; `resources/js/components/validatorDefaults.js` toggles it.
- The kit styles invalid fields from `aria-invalid` and `data-invalid`, which the JS keeps in sync. There is no `.is-invalid` class.
- A kit block that no shipped view uses has no CSS, because the shipped CSS is purged to what the views use. After adding one, run `npm run build` and commit the output.

## Overrides a host can make

- Shadow a view at `views/modules/cblogin/<folder>/<file>.cfm` in the host app (`viewParentLookup`). The plain `views/<path>` location only wins when the module ships no such view, which it always does here. `test-harness/views/modules/cblogin/errors/onMissingPage.cfm` is the demo, asserted by `ViewOverrideTest`. Renaming or moving a view is a breaking change.
- Remap through `settings.views.<key>`. Keys mirror handler plus action: `layout`, `mainIndex`, `mainForm`, `mainAlready`, `resetIndex`, `resetForm`, `updateIndex`, `twoFactorIndex`, `twoFactorSetupIndex`, `mainPasskey`, `mainSso`, `deviceChecksIndex`, `errorsOnBlockedRequest`, `errorsOnMissingPage`, `emailReset`, `emailUpdated`, `emailDeviceCode`. An unknown key throws `login.UnknownViewConfigKey`. `LoginService` reads the three email keys directly.

A new view gets folder and file names that mirror its handler and action, a key above, and a row in `docs/configuration.md` ("Remap a view").

## The built-in set-up page

`twofactorsetup/index.cfm` draws every screen (`prc.setup.screen`: pick, destination, step, codes, done) and encodes every provider value. The QR code is a `data-login-qr` holder that `components/setupPage.js` fills with an SVG built from DOM nodes; never print provider HTML or a QR image from an outside service.

## Logout is a form

Logout is POST-only, so every logout control, including the one in `main/_already.cfm`, is a `<form method="post">`. An anchor gets a 405.

## Emails

Links in `emails/` come from `LoginService.buildEmailLink()`. Never build an absolute link in an email view (see `models/AGENTS.md`). `emails/deviceCode.cfm` has no link at all: anyone with the password can trigger it. Encode every value from the user in an email, as in a page.
