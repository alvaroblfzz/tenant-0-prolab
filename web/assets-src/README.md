# Vendored web styling (air-gapped lab)

The player's Kali only reaches WEB01 (no internet), so the sites cannot load
Tailwind from `cdn.tailwindcss.com` or the fonts from Google Fonts: they would
render as unstyled HTML. Instead the styling is served locally:

- `web/<site>/src/assets/app.css`: a prebuilt Tailwind v3 bundle with only the
  classes that site's pages use, its own theme and the `@font-face` rules appended.
- `web/<site>/src/assets/fonts/*.woff2`: the self-hosted fonts of each site (latin +
  latin-ext subsets; a variable font is one file per subset).

| Site | Tailwind config | Theme |
|---|---|---|
| `portal` (Tenant 0) | `web/assets-src/tailwind.portal.config.js` | purple, Plus Jakarta Sans + Inter |
| `kronocapital` (bank) | `web/kronocapital/assets-src/tailwind.config.js` | navy + brass, Playfair Display + Inter |
| `medisync` (health) | `web/medisync/assets-src/tailwind.config.js` | white + teal, Plus Jakarta Sans + Inter |
| `aether` (industrial) | `web/aether/assets-src/tailwind.config.js` | dark steel + orange, Space Grotesk + JetBrains Mono + Inter |

## Rebuild the CSS (after editing the pages)

A class that is not in the bundle does nothing, so rebuild after adding one:

```sh
sh web/assets-src/build.sh            # all four sites; needs Node + npx tailwindcss@3
sh web/assets-src/build.sh medisync   # or just one
```

## Re-vendor the fonts (rarely needed)

Fetched from Google Fonts and trimmed to the latin/latin-ext subsets. The
`@font-face` rules (local `url(fonts/…)`, variable `font-weight`) live in each
site's `fontface.css`, which `build.sh` appends to the generated bundle.
