#!/usr/bin/env bash
# Removes the local instance entirely, to start again from scratch or once
# the copy of a production (make app@install DATA=prod) is no longer needed:
# containers, database and files (Docker volumes), .env.local and its
# passwords, the dumps of the instance (.tools/dumps/<slug>-*), what remains
# of a copy. Kept: the code, the images, the key of this computer. Local only.
#
# @usage make app@uninstall
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env app@uninstall
require_app_env app@uninstall local
slug="${APP_SLUG:?APP_SLUG manquant dans .env}"

cat <<MSG

  L'instance locale $slug sera supprimée : sa base, ses fichiers, ses dumps
  (.tools/dumps/$slug-*) et $LOCAL_ENV_FILE. Le code du projet reste.

MSG
read -r -p "  Supprimer ? [o/N] " answer
[[ $answer =~ ^[oOyY]$ ]] || die "app@uninstall : annulé."

compose down --volumes --remove-orphans
rm -rf "$SUPPORT_DIR/import" "$SUPPORT_DIR/download"
rm -f .tools/dumps/"$slug"-*.sql.gz "$LOCAL_ENV_FILE"
info "Instance $slug supprimée. Pour la réinstaller : make app@install"
