#!/usr/bin/env bash
# Creates or updates an administrator of the running instance, by login
# (scripts/user.php in the image). Its password is typed hidden, twice; left
# empty, a single-use password is generated and shown here, to change at the
# first login. (The hash of make user@password-hash is for the demo workflow.)
#
# The login is USER_NAME, or else first name dot last name (simon.cyclo).
#
# @usage make user@create USER_FIRST_NAME=Simon USER_LAST_NAME=Cyclo \
#          USER_EMAIL=simon@example.com [USER_NAME=simon]
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env user@create
container="${APP_SLUG:?APP_SLUG manquant dans .env}-app"
docker inspect "$container" >/dev/null 2>&1 \
  || die "user@create : conteneur $container absent — lancer « make app@start »"
[ -n "${USER_LAST_NAME:-}" ] && [ -n "${USER_EMAIL:-}" ] \
  || die "user@create : indiquer USER_LAST_NAME et USER_EMAIL, ex. USER_FIRST_NAME=Simon USER_LAST_NAME=Cyclo USER_EMAIL=simon@example.com"

read -rsp "  Mot de passe (12 caractères au moins), ou Entrée pour un mot de passe à usage unique : " USER_PASSWORD; echo
USER_PASSWORD_ONCE=""
if [ -z "$USER_PASSWORD" ]; then
  USER_PASSWORD="$(docker exec "$container" php -r 'echo bin2hex(random_bytes(9));')"
  USER_PASSWORD_ONCE=1
  generated=1
else
  read -rsp "  Le même, encore : " again; echo
  [ "$USER_PASSWORD" = "$again" ] || die "user@create : les deux saisies diffèrent"
  [ "${#USER_PASSWORD}" -ge 12 ] || die "user@create : 12 caractères au moins"
  generated=""
fi
export USER_PASSWORD USER_PASSWORD_ONCE USER_PASSWORD_HASH=""

# Values passed by name (-e KEY): none appears in the command shown.
run docker exec -u www-data \
  -e USER_NAME -e USER_FIRST_NAME -e USER_LAST_NAME -e USER_EMAIL \
  -e USER_PASSWORD_HASH -e USER_PASSWORD -e USER_PASSWORD_ONCE \
  "$container" php /usr/local/share/suitecrm/user.php

if [ -n "$generated" ]; then
  info "Mot de passe à usage unique : $USER_PASSWORD"
fi
