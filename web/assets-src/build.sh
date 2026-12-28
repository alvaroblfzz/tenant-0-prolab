#!/bin/sh
# Regenerate the vendored Tailwind CSS of the four sites on WEB01.
# The challenge network is air-gapped, so the pages cannot use the Tailwind CDN
# or Google Fonts; each app.css is a prebuilt bundle + self-hosted fonts instead.
# Prereqs: Node + network for `npx tailwindcss@3` (first run downloads Tailwind).
# The fonts (web/*/src/assets/fonts/*.woff2) are committed; see README.md.
# Run from anywhere:  sh web/assets-src/build.sh [portal|kronocapital|medisync|aether]
set -e
cd "$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"

build() {   # build <site> <tailwind config> <input.css> <fontface.css>
  npx -y tailwindcss@3 -c "$2" -i "$3" --minify | cat - "$4" > "web/$1/src/assets/app.css"
  echo "Rebuilt web/$1/src/assets/app.css"
}

for site in ${@:-portal kronocapital medisync aether}; do
  case "$site" in
    portal)
      S=web/assets-src
      build portal "$S/tailwind.portal.config.js" "$S/input.css" "$S/fontface.css" ;;
    kronocapital|medisync|aether)
      S="web/$site/assets-src"
      build "$site" "$S/tailwind.config.js" "$S/input.css" "$S/fontface.css" ;;
    *)
      echo "unknown site: $site" >&2; exit 2 ;;
  esac
done
