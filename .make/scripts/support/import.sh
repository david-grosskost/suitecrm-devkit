#!/usr/bin/env bash
# Puts a copy of a client's production (« Copie pour le support » workflow
# of its project, downloaded from GitHub) in place of the local instance's
# data, to reproduce a problem on this computer.
#
# 1. Decrypts the copy with the key of this computer (make support@key):
#    its database (db.sql.gz) and files (custom/, upload/,
#    config_override.php), never the production's secrets.
# 2. Keeps the local state first, once: the database (make db@dump,
#    NAME=before-support) and the files (.tools/support/before-files.tar.gz),
#    which make support@clean puts back.
# 3. Database and files replaced, extensions installed again from the local
#    image, caches emptied, quick repair. Emails stay in the local Mailpit.
#
# The accounts and passwords are those of the production: make user@create
# gives an administrator of one's own. Real data of a client: removed with
# make support@clean as soon as the problem is understood.
#
# @usage make support@import FILE=~/Downloads/support-cyclo-simon-123.zip
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env support@import
require_app_env support@import local

app="${APP_SLUG:?APP_SLUG manquant dans .env}-app"
db="$APP_SLUG-db"
for container in "$app" "$db"; do
  [ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" = true ] \
    || die "support@import : conteneur $container arrêté — lancer « make app@start »"
done
[ -f "$SUPPORT_KEY" ] || die "support@import : pas de clé sur cet ordinateur — « make support@key », puis demander une copie"
file="${FILE:-}"
[ -n "$file" ] || die "support@import : FILE=<copie téléchargée> (ex. FILE=~/Downloads/support-cyclo-simon-123.zip)"
[ -f "$file" ] || die "support@import : fichier introuvable : $file"

# The copy, inside the project (the containers see it there), cleared at the end.
work="$SUPPORT_DIR/import"
rm -rf "$work"
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT
cp "$file" "$work/"
name="$(basename "$file")"

# A GitHub artifact comes zipped: the encrypted copy is inside.
info "Déchiffrement de la copie…"
support_tools "cd '$work'
  case '$name' in *.zip) unzip -q '$name' && rm -f '$name' ;; esac
  set -- *.age
  [ -f \"\$1\" ] || { echo 'pas de fichier .age dans la copie' >&2; exit 1; }
  age -d -i '/app/$SUPPORT_KEY' \"\$1\" | tar -xf -
  rm -f ./*.age" \
  || die "support@import : copie illisible (autre ordinateur ? demander une copie pour la clé de « make support@key »)"
for part in db.sql.gz files.tar.gz; do
  [ -f "$work/$part" ] || die "support@import : $part absent de la copie"
  gzip -t "$work/$part" || die "support@import : $part abîmé"
done

source_name="$(cat "$work/source" 2>/dev/null || echo "?")"
cat <<MSG

  La base et les fichiers de $APP_SLUG (en local) seront remplacés par la copie
  de la prod « $source_name » : ses vraies données, ses comptes et ses mots de passe.

MSG
read -r -p "  Continuer ? [o/N] " answer
[[ $answer =~ ^[oOyY]$ ]] || die "support@import : annulé."

# The local state, kept once: a second import keeps the first one's.
if [ ! -f "$SUPPORT_DIR/before-files.tar.gz" ]; then
  NAME=before-support "$SCRIPTS/db/dump.sh"
  docker exec "$app" sh -c 'cd /var/www/html/public/legacy && tar -czf - custom upload $([ -f config_override.php ] && echo config_override.php)' \
    > "$SUPPORT_DIR/before-files.tar.gz"
  info "État local gardé (base : dump before-support, fichiers : $SUPPORT_DIR/before-files.tar.gz)."
fi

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

  Copie de « $source_name » en place : https://${APP_HOST:-$APP_SLUG.dev.localhost}
  - comptes et mots de passe de la prod ; un administrateur à soi : make user@create
  - e-mails dans le Mailpit local, jamais envoyés
  - vraies données d'un client : « make support@clean » dès que le problème est compris

MSG
