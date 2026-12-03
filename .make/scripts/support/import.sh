#!/usr/bin/env bash
# Puts a copy of the client's production (support/copy.sh) in place of the
# local instance's data, to reproduce a problem on this computer:
# 1. decrypted with the key of this computer: its database (db.sql.gz) and
#    files (custom/, upload/, config_override.php), never its secrets;
# 2. database and files replaced, extensions installed again from the local
#    image, caches emptied, quick repair. Emails stay in the local Mailpit.
# The accounts and passwords are those of the production. Real data of a
# client: removed with make app@uninstall once the problem is understood.
#
# @param FILE The encrypted copy (.age), inside the project
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env "app@install DATA=prod"
require_app_env "app@install DATA=prod" local

app="${APP_SLUG:?APP_SLUG manquant dans .env}-app"
db="$APP_SLUG-db"
for container in "$app" "$db"; do
  [ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" = true ] \
    || die "app@install DATA=prod : conteneur $container arrêté"
done
[ -f "${FILE:-}" ] || die "app@install DATA=prod : copie introuvable : ${FILE:-}"

# Decrypted inside the project (the throwaway container sees it there),
# removed at the end.
work="$SUPPORT_DIR/import"
rm -rf "$work"
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT
info "Déchiffrement de la copie…"
support_tools "age -d -i '/app/$SUPPORT_KEY' '/app/$FILE' | tar -C '/app/$work' -xf -" \
  || die "app@install DATA=prod : copie illisible avec la clé de cet ordinateur"
for part in db.sql.gz files.tar.gz; do
  [ -f "$work/$part" ] || die "app@install DATA=prod : $part absent de la copie"
  gzip -t "$work/$part" || die "app@install DATA=prod : $part abîmé"
done
source_name="$(cat "$work/source" 2>/dev/null || echo "?")"

compose stop cron
info "Import de la base…"
# shellcheck disable=SC2016 # expanded inside the container
run docker exec "$db" sh -c 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" mariadb -uroot -e "DROP DATABASE \`$MARIADB_DATABASE\`; CREATE DATABASE \`$MARIADB_DATABASE\` CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;"'
# shellcheck disable=SC2016 # expanded inside the container
gzip -dc "$work/db.sql.gz" | docker exec -i "$db" sh -c 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb -uroot "$MARIADB_DATABASE"'

info "Import des fichiers…"
run docker exec "$app" sh -c 'cd /var/www/html/public/legacy && rm -rf custom upload config_override.php'
docker exec -i -u www-data "$app" tar -C /var/www/html/public/legacy -xzf - < "$work/files.tar.gz"

# The extensions of the copy, from the local image: their SuiteCRM 8 part
# (extensions/<Name>/) is not in the copy.
slugs="$(docker exec -u www-data "$app" php /usr/local/share/suitecrm/packages.php list \
  | awk '$0 ~ /installée/ && $1 ~ /^[a-z0-9][a-z0-9-]*$/ {print $1}')"
for slug in $slugs; do
  docker exec -u www-data "$app" php /usr/local/share/suitecrm/packages.php one-install "$slug" \
    || info "⚠ extension $slug : absente de l'image locale ? (make app@update)"
done

run docker exec "$app" sh -c 'rm -rf /var/www/html/cache/prod /var/www/html/public/legacy/cache/*'
compose restart app
compose up -d --wait --wait-timeout 300 app
run docker exec -u www-data "$app" php /usr/local/share/suitecrm/repair.php
compose start cron

cat <<MSG

  Copie de la prod « $source_name » en place : https://${APP_HOST:-$APP_SLUG.dev.localhost}
  - comptes et mots de passe de la prod ; un administrateur à soi : make user@create
  - e-mails dans le Mailpit local, jamais envoyés
  - vraies données d'un client : « make app@uninstall » dès que le problème est compris

MSG
