#!/usr/bin/env bash
# Prints the hash SuiteCRM stores for a password: bcrypt of its md5
# (User::getPasswordHash). Given to an instance (USER_PASSWORD_HASH, see
# scripts/user.php), it opens it with that password, which itself never
# leaves this computer: the salesperson keeps the same password on every demo
# (GitHub secret SALES_PASSWORD_HASH). Typed hidden, twice; nothing is stored.
# Computed by the PHP of the running app container.
#
# @usage make user@password-hash
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env user@password-hash
container="${APP_SLUG:?APP_SLUG manquant dans .env}-app"
docker inspect "$container" >/dev/null 2>&1 \
  || die "user@password-hash : conteneur $container absent — lancer « make app@start »"

read -rsp "  Mot de passe (12 caractères au moins) : " password; echo
read -rsp "  Le même, encore : " again; echo
[ "$password" = "$again" ] || die "user@password-hash : les deux saisies diffèrent"
[ "${#password}" -ge 12 ] || die "user@password-hash : 12 caractères au moins"

echo "  Empreinte à copier dans le secret GitHub (une seule ligne) :"
# The password goes through stdin: neither on a command line nor in the environment.
# shellcheck disable=SC2016 # PHP code, not shell
printf '%s' "$password" | docker exec -i "$container" \
  php -r 'echo password_hash(md5(stream_get_contents(STDIN)), PASSWORD_DEFAULT), PHP_EOL;'
