# AGENTS.md: layouts/

Extends the root [AGENTS.md](../AGENTS.md). `Main.cfm` prints what `prc.theme` says. Theme decisions live in `LoginService.resolveTheme()`.

- Send no response headers from here. Hosts replace this file (`layoutParentLookup`, `settings.views.layout`), and headers set here would vanish with it. `applyLayout()` sends them.
- Scope every `mixr()` call to `moduleName = "cblogin"`. Other modules borrow this layout through `applyLayout()`, and there a bare `mixr()` reads the wrong module's manifest.
- Use mixr's URLs as returned; mixr already prepends the module root. `prc.root` is only for module-relative view includes. `event.getModuleRoot( "cblogin" )` pins those includes and the boot script URL for borrowed layouts.
- `prc.scripts` entries are a Vite entry key (resolved through mixr), a raw URL or `/` path (classic script), or a struct `{ src, type: "module" }` for another module's ES bundle. Keep all three working: hosts that borrow the layout rely on them.
- Load `includes/boot/mode-boot.js` as a classic, blocking `<script src>` before every stylesheet. Keep it out of inline script and out of Vite (Vite modules are deferred, so the page would flash the wrong mode).
- Add no third-party URL (root "Hard rules").
- The only inline markup a host's CSP must allow is `<style data-login-accent>`, and only when `styling.accent` is set. Keep it that way, and keep `docs/configuration.md` ("Response security headers") in step with this file.

## Head order

charset, viewport, `color-scheme`, `<base>`, robots, title, the boot script, `viteClient()`, then the CSS (standalone: `standalone.scss`, the palette, the accent `<style>`; provider: `login.scss` then `headMarkup`; `unstyled`: none), `additionalStylesheet`, `prc.styles` (cache-busted with `prc.theme.version`), `announce( "onLoginLayoutHead" )`, then the human verifier's head markup. `onLoginLayoutHead` comes after every module stylesheet so a host interceptor wins. `ViewOverrideTest` Tier 3 pins this order.

`Email.cfm` is the email layout, adapted from the Postmark transactional templates (see `THIRD-PARTY-NOTICES.md`).
