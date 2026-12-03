#!/usr/bin/env bash
# Creates the age key of this computer (once), and prints its public part:
# the « Copie pour le support » workflow encrypts the copy of a production
# for it, so that only this computer can read it. The private part stays in
# .tools/support/age-key.txt (never committed, never sent); losing it only
# means asking for a new copy.
#
# @usage make support@key
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

mkdir -p "$SUPPORT_DIR"
if [ -f "$SUPPORT_KEY" ]; then
  info "Clé déjà présente ($SUPPORT_KEY)."
else
  support_tools "age-keygen -o '$SUPPORT_KEY' 2>/dev/null && chmod 600 '$SUPPORT_KEY'"
  info "Clé créée ($SUPPORT_KEY)."
fi
public="$(support_tools "age-keygen -y '$SUPPORT_KEY'")"
[[ $public =~ ^age1[0-9a-z]{58}$ ]] || die "support@key : clé publique illisible"
cat <<MSG

  Clé publique de cet ordinateur, à coller dans le workflow « Copie pour le
  support » (elle n'est pas secrète) :

    $public

MSG
