#!/usr/bin/env bash
# Installs the extension in a real SuiteCRM and opens a few pages: catches what
# the other checks cannot see, an extension that breaks SuiteCRM once
# installed.
#
# 1. Builds its Module Loader package (make package@build), and those of the
#    extensions its composer.json requires.
# 2. Starts the image published by suitecrm-core (its latest version, or
#    CORE_VERSION) with an empty database: no demo data, no Mailpit.
# 3. Installs the extension with the command of the instances (server.sh
#    extensions: scripts/packages.php of the image), then a Quick Repair.
# 4. Opens the pages (install-check-pages.php), those of INSTALL_CHECK_PATHS
#    too, and looks for PHP errors in the logs.
#
# Everything it creates is named check-<slug> and removed at the end, whatever
# happens (KEEP=1 keeps it, to look inside). In the CI, a failure ends with
# the logs in the summary of the job.
# A project without extension.json (not an extension) is skipped, not failed.
#
# @usage make extension@install-check [CORE_VERSION=0.34.1] [KEEP=1]
#        make extension@install-check INSTALL_CHECK_PATHS="/legacy/index.php?module=Home&action=index"
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

if [ ! -f extension.json ]; then
  info "extension@install-check : pas de extension.json, ce projet n'est pas une extension."
  exit 0
fi

CORE_REPOSITORY="david-grosskost/suitecrm-core"
IMAGE_SCRIPTS=/usr/local/share/suitecrm
# What a broken extension leaves in the logs.
ERRORS='PHP (Fatal|Parse) error|Uncaught'
here="$(cd "$(dirname "$0")" && host_pwd)"

# Paths of the site, separated by spaces or new lines.
read -r -d '' -a paths <<< "${INSTALL_CHECK_PATHS:-}" || true
for path in "${paths[@]}"; do
  [[ $path == /* ]] || die "extension@install-check : chemin invalide « $path » (attendu : /legacy/index.php?…)"
  # What follows # never reaches the server: the page would always answer 200.
  [[ $path != *'#'* ]] || die "extension@install-check : « $path » : une adresse avec # n'est lue que par le navigateur, donner l'adresse /legacy/… ou /api/…"
done

# Latest version of the image on GHCR (public: no login).
latest_core () {
  local token
  token="$(curl -fsS --retry 3 "https://ghcr.io/token?scope=repository:$CORE_REPOSITORY:pull" | sed -E 's/.*"token":"([^"]*)".*/\1/')"
  curl -fsS --retry 3 -H "Authorization: Bearer $token" "https://ghcr.io/v2/$CORE_REPOSITORY/tags/list?n=1000" \
    | grep -oE '"[0-9]+\.[0-9]+\.[0-9]+"' | tr -d '"' | sort -V | tail -n 1
}

slug="$(sed -nE 's/^ *"slug": *"([a-z0-9-]+)".*/\1/p' extension.json | head -n 1)"
[ -n "$slug" ] || die "extension@install-check : slug absent de extension.json"
core="${CORE_VERSION:-$(latest_core)}"
[ -n "$core" ] || die "extension@install-check : dernière version de l'image de suitecrm-core introuvable sur GHCR"

work="build/install-check"
export APP_SLUG="check-$slug" APP_HOST="check-$slug.localhost" DB_NAME=suitecrm DB_USER=suitecrm ADMIN_USER=admin
DB_PASSWORD="$(secret)" DB_ROOT_PASSWORD="$(secret)" ADMIN_PASSWORD="$(secret)"
export DB_PASSWORD DB_ROOT_PASSWORD ADMIN_PASSWORD
export CHECK_IMAGE="ghcr.io/$CORE_REPOSITORY:$core" CHECK_SCRIPTS="$here"
CHECK_WORK="$(host_pwd)/$work"
export CHECK_WORK
CHECK_DB_IMAGE="$(hub_image "$(sed -nE 's/^ *image: (mariadb:.*)$/\1/p' "$(devkit_dir)/instance/compose.yaml")")"
export CHECK_DB_IMAGE
container="$APP_SLUG-app"

# @param string $@ docker compose arguments
check_compose () {
  docker compose --project-directory . \
    -f "$(devkit_dir)/instance/compose.yaml" -f "$(devkit_dir)/instance/compose.check.yaml" "$@"
}

# The logs where PHP and SuiteCRM write.
collect_logs () {
  docker logs "$container" > "$work/app.log" 2>&1 || true
  docker exec "$container" sh -c 'cat /var/www/html/logs/prod/*.log 2>/dev/null' > "$work/suitecrm-8.log" 2>/dev/null || true
  docker exec "$container" sh -c 'cat /var/www/html/logs/legacy/*.log 2>/dev/null' > "$work/suitecrm-legacy.log" 2>/dev/null || true
}

step="Démarrage"
# Called at the end, whatever happens: explains a failure, then cleans up.
finish () {
  local status=$? file
  # Backquotes of the Markdown code blocks: nothing for the shell to expand.
  # shellcheck disable=SC2016
  if [ "$status" != 0 ]; then
    collect_logs
    {
      printf '\n  ✘ %s %s ne passe pas l'\''essai d'\''installation. Étape : %s\n' "$slug" "${version:-}" "$step"
      if grep -hE "$ERRORS" "$work"/*.log 2>/dev/null | sed -E 's/^.*(PHP (Fatal|Parse) error)/\1/' | sort -u | head -n 10 > "$work/errors.txt" && [ -s "$work/errors.txt" ]; then
        printf '\n  Erreurs PHP :\n'
        cut -c1-600 "$work/errors.txt" | sed 's/^/    /'
      fi
    } >&2
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
      {
        printf '## ✘ Essai d'\''installation : %s\n\nÉtape en échec : **%s** (image suitecrm-core %s).\n' "$slug" "$step" "$core"
        if [ -s "$work/errors.txt" ]; then
          printf '\nErreurs PHP :\n\n````\n%s\n````\n' "$(cut -c1-600 "$work/errors.txt")"
        fi
        for file in console app suitecrm-8 suitecrm-legacy; do
          [ -s "$work/$file.log" ] || continue
          printf '\n<details><summary>Fin de %s.log</summary>\n\n````\n%s\n````\n\n</details>\n' "$file" "$(tail -n 60 "$work/$file.log" | cut -c1-600)"
        done
      } >> "$GITHUB_STEP_SUMMARY"
      printf '::error title=Essai d'\''installation::%s : %s. %s\n' "$slug" "$step" "$(head -n 1 "$work/errors.txt" 2>/dev/null | cut -c1-300)"
    fi
  fi
  if [ -n "${KEEP:-}" ]; then
    info "KEEP : $container gardé. Pour l'enlever : docker rm -f $container $APP_SLUG-db && docker volume rm ${APP_SLUG}_app ${APP_SLUG}_db && docker network rm $APP_SLUG-proxy ${APP_SLUG}_default"
  else
    check_compose down --volumes --remove-orphans >/dev/null 2>&1 || true
  fi
  exit "$status"
}

# Runs a command in the app container, its output kept with the logs.
#
# @param string $@ docker exec options, container and command
in_check () {
  docker exec -u www-data "$@" 2>&1 | tee -a "$work/console.log"
}

"$SCRIPTS/package/build.sh"
rm -rf "$work"
mkdir -p "$work"
trap finish EXIT
# A run cut short may have left its containers.
check_compose down --volumes --remove-orphans >/dev/null 2>&1 || true

step="préparation du catalogue (image suitecrm-core $core)"
info "Image suitecrm-core $core"
run docker pull --quiet "$CHECK_IMAGE"
docker rm -f "$APP_SLUG-catalogue" >/dev/null 2>&1 || true
docker create --name "$APP_SLUG-catalogue" "$CHECK_IMAGE" >/dev/null
docker cp "$APP_SLUG-catalogue:$IMAGE_SCRIPTS/extensions" "$work/catalogue" >/dev/null
docker rm "$APP_SLUG-catalogue" >/dev/null
php_run "$(devkit_dir)/.make/scripts/extension/install-check-catalogue.php" \
  "$work/catalogue" "$(devkit_dir)/.make/scripts/package/build.php" "$SUITECRM_VERSION" | tee "$work/packages.txt"
# php_run shows its command first: only the « slug version » lines.
mapfile -t slugs < <(sed -nE 's/^([a-z0-9][a-z0-9-]*) [0-9][^ ]*$/\1/p' "$work/packages.txt")
version="$(sed -nE "s/^$slug ([0-9][^ ]*)\$/\1/p" "$work/packages.txt")"
[ -n "$version" ] || die "extension@install-check : paquet de $slug absent du catalogue"

step="démarrage de l'image"
info "Démarrage de SuiteCRM et de sa base..."
check_compose up --detach --wait --quiet-pull app

step="installation de SuiteCRM"
info "Installation de SuiteCRM..."
in_check -e DB_NAME -e DB_USER -e DB_PASSWORD -e APP_HOST -e ADMIN_USER -e ADMIN_PASSWORD "$container" suitecrm-install

step="installation de l'extension"
in_check "$container" php "$IMAGE_SCRIPTS/packages.php" install "${slugs[@]}"
# SuiteCRM may stop on an error without saying so (die()): read back.
in_check "$container" php "$IMAGE_SCRIPTS/packages.php" list > "$work/list.txt"
grep -qE "^ +$slug +${version//./\\.} +installée\$" "$work/list.txt" \
  || { cat "$work/list.txt"; die "extension@install-check : $slug $version n'est pas installée"; }

step="réparation rapide"
in_check "$container" php "$IMAGE_SCRIPTS/repair.php"
docker exec -u www-data "$container" rm -rf /var/www/html/cache/prod

step="ouverture des pages"
info "Pages :"
in_check -e APP_HOST -e ADMIN_USER -e ADMIN_PASSWORD "$container" php /install-check-pages.php "${paths[@]}"

step="erreurs PHP dans les journaux"
collect_logs
if grep -qE "$ERRORS" "$work"/*.log; then
  exit 1
fi

info "$slug $version : installée dans SuiteCRM (image $core), pages sans erreur."
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '## ✔ Essai d'\''installation\n\n%s %s installée dans suitecrm-core %s, pages sans erreur (%s min %s s).\n' \
    "$slug" "$version" "$core" "$((SECONDS / 60))" "$((SECONDS % 60))" >> "$GITHUB_STEP_SUMMARY"
fi
