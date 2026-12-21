#!/usr/bin/env bash
# Takes a copy for the support into the local instance, for make app@install:
# - DATA=prod (a client's project): its production, through the project's
#   « Copie pour le support » workflow (support-copy.yml of the devkit);
# - DATA=demo DEMO=<demo> (the core): that demo, through « Copie d'une démo
#   pour le support » (support-copy-demo.yml of the devkit); DEMO_HOST and
#   DEMO_HOST_KEY, its server when it is not the environment demo's.
# 1. the age key of this computer, created once (.tools/support/age-key.txt,
#    never committed, never sent);
# 2. the workflow, run with its public part: the instance is captured (read
#    only) and encrypted for this computer only, kept one day;
# 3. the copy downloaded once ready, then put in place (support/import.sh).
# Needs gh, signed in once (gh auth login --web). Who can run the workflow
# (access to the repository) can take the copy; each one stays in GitHub.
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

label="app@install DATA=${DATA:-}"
load_env "$label"
require_app_env "$label" local
workflow="$(support_workflow)"
gh="$(support_gh)"

mkdir -p "$SUPPORT_DIR"
if [ ! -f "$SUPPORT_KEY" ]; then
  support_tools "age-keygen -o '$SUPPORT_KEY' 2>/dev/null && chmod 600 '$SUPPORT_KEY'"
fi
recipient="$(support_tools "age-keygen -y '$SUPPORT_KEY'")"
[[ $recipient =~ ^age1[0-9a-z]{58}$ ]] || die "$label : clé de cet ordinateur illisible ($SUPPORT_KEY)"

inputs=(-f recipient="$recipient")
what="de la prod"
if [ "$DATA" = demo ]; then
  inputs+=(-f demo="$DEMO" -f server_host="${DEMO_HOST:-}" -f server_host_key="${DEMO_HOST_KEY:-}")
  what="de la démo $DEMO"
fi

# The run started here: the latest one of this user, created after this moment
# (a margin for the clocks).
since="$(date -u -d '-1 minute' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-1M +%Y-%m-%dT%H:%M:%SZ)"
login="$("$gh" api user --jq .login)"
info "Demande d'une copie $what…"
"$gh" workflow run "$workflow" "${inputs[@]}" >/dev/null
run_id=""
for _ in $(seq 30); do
  sleep 3
  run_id="$("$gh" run list --workflow "$workflow" --user "$login" --event workflow_dispatch --limit 5 \
    --json databaseId,createdAt --jq "[.[] | select(.createdAt >= \"$since\")][0].databaseId // empty")"
  [ -z "$run_id" ] || break
done
[ -n "$run_id" ] || die "$label : copie demandée, mais introuvable dans GitHub Actions"
info "Copie en cours (quelques minutes) : $("$gh" run view "$run_id" --json url --jq .url)"

# Done within 30 minutes, or something is wrong.
for _ in $(seq 180); do
  state="$("$gh" run view "$run_id" --json status,conclusion --jq '.status + " " + .conclusion')"
  case "$state" in
    "completed success") break ;;
    completed*) die "$label : copie non faite (${state#completed }) ; voir le lien ci-dessus" ;;
  esac
  sleep 10
done
[ "$state" = "completed success" ] || die "$label : copie trop longue ; voir le lien ci-dessus"

work="$SUPPORT_DIR/download"
rm -rf "$work"
trap 'rm -rf "$work"' EXIT
"$gh" run download "$run_id" --pattern 'support-*' --dir "$work"
copy="$(find "$work" -name '*.age' | head -n 1)"
[ -n "$copy" ] || die "$label : copie absente du run $run_id"
FILE="$copy" "$SCRIPTS/support/import.sh"
