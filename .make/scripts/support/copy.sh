#!/usr/bin/env bash
# Takes a copy of the client's production into the local instance, through
# the project's « Copie pour le support » workflow (support-copy.yml of the
# devkit), for make app@install DATA=prod:
# 1. the age key of this computer, created once (.tools/support/age-key.txt,
#    never committed, never sent);
# 2. the workflow, run with its public part: the production is captured
#    (read only) and encrypted for this computer only, kept one day;
# 3. the copy downloaded once ready, then put in place (support/import.sh).
# Needs gh (make git@gh), signed in once: .tools/bin/gh auth login. Who can
# run the workflow (access to the client's repository) can take the copy.
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env "app@install DATA=prod"
require_app_env "app@install DATA=prod" local
workflow=support-copy.yml

gh="$(tool gh)" || die "app@install DATA=prod : gh introuvable ; l'installer avec make git@gh"
"$gh" auth status >/dev/null 2>&1 \
  || die "app@install DATA=prod : gh n'est pas connecté à GitHub ; lancer une fois $gh auth login"
"$gh" workflow view "$workflow" >/dev/null 2>&1 \
  || die "app@install DATA=prod : ce projet n'a pas le workflow « Copie pour le support » ($workflow)"

mkdir -p "$SUPPORT_DIR"
if [ ! -f "$SUPPORT_KEY" ]; then
  support_tools "age-keygen -o '$SUPPORT_KEY' 2>/dev/null && chmod 600 '$SUPPORT_KEY'"
fi
recipient="$(support_tools "age-keygen -y '$SUPPORT_KEY'")"
[[ $recipient =~ ^age1[0-9a-z]{58}$ ]] || die "app@install DATA=prod : clé de cet ordinateur illisible ($SUPPORT_KEY)"

# The run started here: the latest one of this user, created after this moment
# (a margin for the clocks).
since="$(date -u -d '-1 minute' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-1M +%Y-%m-%dT%H:%M:%SZ)"
login="$("$gh" api user --jq .login)"
info "Demande d'une copie de la prod…"
"$gh" workflow run "$workflow" -f recipient="$recipient" >/dev/null
run_id=""
for _ in $(seq 30); do
  sleep 3
  run_id="$("$gh" run list --workflow "$workflow" --user "$login" --event workflow_dispatch --limit 5 \
    --json databaseId,createdAt --jq "[.[] | select(.createdAt >= \"$since\")][0].databaseId // empty")"
  [ -z "$run_id" ] || break
done
[ -n "$run_id" ] || die "app@install DATA=prod : copie demandée, mais introuvable dans GitHub Actions"
info "Copie en cours (quelques minutes) : $("$gh" run view "$run_id" --json url --jq .url)"

# Done within 30 minutes, or something is wrong.
for _ in $(seq 180); do
  state="$("$gh" run view "$run_id" --json status,conclusion --jq '.status + " " + .conclusion')"
  case "$state" in
    "completed success") break ;;
    completed*) die "app@install DATA=prod : copie non faite (${state#completed }) ; voir le lien ci-dessus" ;;
  esac
  sleep 10
done
[ "$state" = "completed success" ] || die "app@install DATA=prod : copie trop longue ; voir le lien ci-dessus"

work="$SUPPORT_DIR/download"
rm -rf "$work"
trap 'rm -rf "$work"' EXIT
"$gh" run download "$run_id" --pattern 'support-*' --dir "$work"
copy="$(find "$work" -name '*.age' | head -n 1)"
[ -n "$copy" ] || die "app@install DATA=prod : copie absente du run $run_id"
FILE="$copy" "$SCRIPTS/support/import.sh"
