# SCSS

The login screens use the [Nocturne UI kit](https://github.com/homestar9/nocturne-ui)
(`@homestar9/nocturne-ui`). This folder holds only what the kit does not provide.

## Files

| File | What it is |
| --- | --- |
| `standalone.scss` | The stylesheet a standalone install ships: the kit, its fonts, then the module blocks. |
| `login.scss` | The module blocks only, for a host that brings the kit itself (`settings.themeProvider`). |
| `login/_fonts.scss` | Inter and JetBrains Mono `@font-face` rules, served by the module. |
| `login/_*.scss` | The module blocks: `login-theme`, `login-backdrop`, `login-shell`, `login-brand`, `login-meta`, `login-messages`, `login-buttons`, `login-captcha-wrapper`, `login-passkey`, `login-sso`, `login-svg`. |

The kit itself is generated, not stored here. `vite.config.js` builds it into the gitignored
`resources/kits/nocturne/` on every `npm run build` or `npm run dev`, with class prefix `login`
and token prefix `ntn`.

## The naming rule

There are two kinds of class, and the difference matters:

- **Kit blocks** (`card`, `field`, `btn`, `alert`, `progress`, `check`, ...) take the active class
  prefix. Views write them `#p#-card`, where `p = prc.theme.prefix`. That is `login-card`
  standalone and, for example, `cms-card` under the CaffeineCMS theme provider. The kit's class
  reference is `node_modules/@homestar9/nocturne-ui/skill/components.md`.
- **Module blocks** always start with `login-`, in every mode. They live in `login/`.

Standalone, both kinds share the `login-` prefix, so **a module block must never reuse a kit block
name**. That is why the badge is `login-meta` (the kit has `badge`) and the SVG sizing block is
`login-svg` (the kit has `icon`).

## Rules for module CSS

- Read only the kit's semantic `--ntn-*` tokens, each with a plain fallback, so the frame still
  lays out under a provider whose CSS is not Nocturne.
- No raw theme colours and no `[data-theme]` selectors. Light and dark come from the tokens.
  The one exception is the default logo swap in `login/_brand.scss`: tokens cannot choose
  between two image files.
- Use `@use`, never `@import`.
- `url()` paths resolve relative to the entry file (`standalone.scss`), not the partial. See the
  note at the top of `login/_fonts.scss`.

## PurgeCSS

The production build removes every kit rule the screens do not use (about 128 KB down to 25 KB).
It can only see classes written in full, so:

- In CFML, write `#p#-name`. Never build a class from a variable (`#p#-alert--#tone#`).
- In JavaScript, call `cls( "name" )` from `resources/js/components/prefix.js`.
- The build fails on any other way of composing a prefixed class
  (`resources/build/loginClasses.mjs`).
- `npm test` includes `resources/js/test/builtCss.test.js`, which checks the purged output after
  a build.

`resources/AGENTS.md` ("PurgeCSS rules") has the full list.
