#!/usr/bin/env bash
# Turns a repository just created from suitecrm-client-template into the
# client's own, once, before its first pull request:
# - .env: APP_SLUG and APP_IMAGE of the client;
# - composer.json: the name of the package;
# - README.md: its title and its first lines, the rest (the description of a
#   client repository) kept;
# - the version history of the template left behind: CHANGELOG.md emptied and
#   .release-please-manifest.json reset, so that the client starts at 1.0.0
#   (initial-version of its release-please-config.json).
# The slug is the one of the demo, from the same name (deploy.yml).
#
# @usage make client@init CLIENT="LudoGeek" [ABOUT="boutique de jeux de société"]
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

[ -n "${CLIENT:-}" ] || die "client@init : indiquer le nom du client, comme pour sa démo, ex. CLIENT=\"LudoGeek\""
[ -f .env ] && [ -f composer.json ] && [ -f .release-please-manifest.json ] \
  || die "client@init : à lancer à la racine d'un dépôt client"
grep -q '^APP_SLUG=client-template$' .env \
  || die "client@init : déjà fait (APP_SLUG n'est plus client-template), ou pas un dépôt créé depuis le modèle"

slug="$(printf '%s' "$CLIENT" | LC_ALL=C.UTF-8 iconv -f UTF-8 -t ASCII//TRANSLIT \
  | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')"
[[ $slug =~ ^[a-z0-9][a-z0-9-]*$ ]] && [ "${#slug}" -le 35 ] \
  || die "client@init : nom « $CLIENT » inutilisable (slug « $slug »)"
repo="suitecrm-client-$slug"

sed -i -E "s|^APP_SLUG=.*|APP_SLUG=$slug|; s|^(APP_IMAGE=.*/)suitecrm-client-template$|\1$repo|" .env
sed -i -E "s|\"name\": \"([^/\"]+)/suitecrm-client-template\"|\"name\": \"\1/$repo\"|" composer.json

about="${ABOUT:+ ($ABOUT)}"
{
  printf '# SuiteCRM de %s\n\n' "$CLIENT"
  printf "La prod SuiteCRM de **%s**%s, née de sa démo \`demo-%s\`.\n\n" "$CLIENT" "$about" "$slug"
  printf 'Créé depuis [suitecrm-client-template](https://github.com/david-grosskost/suitecrm-client-template),\n'
  printf 'dont la suite de cette page reprend la description.\n'
  # The template's own description: everything after its title and its
  # first paragraph (both about the template itself).
  printf '\n'
  awk 'blank >= 2 { print } /^$/ { blank++ }' README.md
} > README.md.new
mv README.md.new README.md

printf '# Changelog\n' > CHANGELOG.md
printf '{}\n' > .release-please-manifest.json

info "Dépôt de $CLIENT prêt : APP_SLUG=$slug, image $repo, première version 1.0.0."
info "Ensuite : extensions du client dans composer.json, make composer@update, puis une pull request."
