#!/usr/bin/env bash
# Sets the logo of the running instance from an image of this computer: PNG,
# JPEG or GIF, 2 MB at most (checked again by scripts/logo.php).
#
# @usage make logo@set FILE=/c/Users/David/Pictures/logo.png
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env logo@set
container="${APP_SLUG:?APP_SLUG manquant dans .env}-app"
docker inspect "$container" >/dev/null 2>&1 \
  || die "logo@set : conteneur $container absent — lancer « make app@start »"
[ -n "${FILE:-}" ] || die "logo@set : indiquer l'image, ex. FILE=/c/Users/David/Pictures/logo.png"
[ -f "$FILE" ] || die "logo@set : image introuvable « $FILE »"

extension="$(printf '%s' "${FILE##*.}" | tr '[:upper:]' '[:lower:]')"
case "$extension" in
  png|jpg|jpeg|gif) ;;
  *) die "logo@set : image PNG, JPEG ou GIF attendue (reçu « .$extension »)" ;;
esac

# Under Git Bash, docker.exe needs the Windows form of the path of this
# computer (lib.sh turns off the automatic conversion).
source="$FILE"
if command -v cygpath >/dev/null 2>&1; then
  source="$(cygpath -w "$FILE")"
fi
target="/tmp/logo.$extension"

run docker cp "$source" "$container:$target"
# docker cp leaves it to root; SuiteCRM (www-data) rewrites it to clean it.
docker exec "$container" chown www-data "$target"
run docker exec -u www-data "$container" php /usr/local/share/suitecrm/logo.php "$target"
docker exec "$container" rm -f "$target"
