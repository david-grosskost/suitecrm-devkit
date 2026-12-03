#!/usr/bin/env bash
# Removes the copy of a client's production from the local instance: puts
# back the local state kept by the first make support@import (database and
# files), then deletes what is left of the copy on this computer. The key
# of this computer stays (make support@key).
#
# @usage make support@clean
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env support@clean
require_app_env support@clean local

app="${APP_SLUG:?APP_SLUG manquant dans .env}-app"
db="$APP_SLUG-db"
files="$SUPPORT_DIR/before-files.tar.gz"
dump="$(find .tools/dumps -maxdepth 1 -name "$APP_SLUG-*-before-support.sql.gz" 2>/dev/null | sort | tail -n 1)"
[ -f "$files" ] && [ -n "$dump" ] \
  || die "support@clean : pas d'état local gardé (aucune copie importée avec make support@import ?)"
for container in "$app" "$db"; do
  [ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" = true ] \
    || die "support@clean : conteneur $container arrêté — lancer « make app@start »"
done

info "La copie de la prod sera retirée : retour à l'état local du $(basename "$dump" | sed -E 's/^.*-([0-9]{8})-([0-9]{6})-before-support.*/\1 \2/')."
read -r -p "  Continuer ? [o/N] " answer
[[ $answer =~ ^[oOyY]$ ]] || die "support@clean : annulé."

compose stop cron
# shellcheck disable=SC2016 # expanded inside the container
run docker exec "$db" sh -c 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" mariadb -uroot -e "DROP DATABASE \`$MARIADB_DATABASE\`; CREATE DATABASE \`$MARIADB_DATABASE\` CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;"'
# shellcheck disable=SC2016 # expanded inside the container
gzip -dc "$dump" | docker exec -i "$db" sh -c 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb -uroot "$MARIADB_DATABASE"'
run docker exec "$app" sh -c 'cd /var/www/html/public/legacy && rm -rf custom upload config_override.php'
docker exec -i -u www-data "$app" tar -C /var/www/html/public/legacy -xzf - < "$files"

run docker exec "$app" sh -c 'rm -rf /var/www/html/cache/prod /var/www/html/public/legacy/cache/*'
compose restart app
compose up -d --wait --wait-timeout 300 app
run docker exec -u www-data "$app" php /usr/local/share/suitecrm/repair.php
compose start cron

# The client's data on this computer: the dumps taken while the copy was in
# place, and the kept state (back in the instance now).
find .tools/dumps -maxdepth 1 -name "$APP_SLUG-*.sql.gz" -newer "$dump" -delete 2>/dev/null || true
rm -f "$files" "$dump"
rm -rf "$SUPPORT_DIR/import"
info "Copie retirée : $APP_SLUG est revenue à son état local, plus aucune donnée du client sur cet ordinateur."
