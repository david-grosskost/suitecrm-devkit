#!/usr/bin/env bash
# Installs SuiteCRM from scratch. Safe to re-run: done steps are skipped.
# Settings and generated passwords are saved to .env.local, so later commands reuse them.
#
# With DATA=prod (local only, a client's project), then takes a copy of the
# client's production (scripts/support/copy.sh): its real data, to reproduce a
# problem. With DATA=demo DEMO=<demo> (local only, the core), a copy of that
# demo: what the prospect typed. gh is checked first, before anything is
# installed.
#
# @usage make app@install [APP_ENV=local|demo|prod] [APP_HOST=crm.example.com] [DATA=prod | DATA=demo DEMO=atelier-martin [DEMO_HOST=… DEMO_HOST_KEY="ssh-ed25519 …"]]
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env app@install
case "${DATA:-}" in
  '') ;;
  prod) require_app_env "app@install DATA=prod" local ;;
  demo)
    require_app_env "app@install DATA=demo" local
    [[ ${DEMO:-} =~ ^[a-z0-9][a-z0-9-]*$ ]] \
      || die "app@install DATA=demo : DEMO=<démo> attendu, comme dans son adresse (ex. DEMO=atelier-martin)"
    if [ -n "${DEMO_HOST:-}${DEMO_HOST_KEY:-}" ]; then
      [[ ${DEMO_HOST:-} =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]] \
        || die "app@install DATA=demo : DEMO_HOST invalide : « ${DEMO_HOST:-} »"
      [[ ${DEMO_HOST_KEY:-} =~ ^(ssh-ed25519|ecdsa-sha2-nistp(256|384|521)|ssh-rsa)\ [A-Za-z0-9+/]+={0,3}$ ]] \
        || die "app@install DATA=demo : DEMO_HOST_KEY invalide (attendu : ssh-ed25519 AAAA…, avec DEMO_HOST)"
    fi
    ;;
  *) die "app@install : DATA=$DATA inconnu (DATA=prod ou DATA=demo DEMO=<démo>)" ;;
esac
# Before installing anything: a copy that cannot be asked stops here.
[ -z "${DATA:-}" ] || support_gh >/dev/null
"$SCRIPTS/app/check.sh"

if [ ! -f "$LOCAL_ENV_FILE" ]; then
  if [ "$APP_ENV" != local ] && [ -z "${APP_HOST:-}" ]; then
    die "app@install : APP_HOST obligatoire hors local (make app@install APP_ENV=$APP_ENV APP_HOST=…)"
  fi

  example="$(instance_file .env.local.example)"
  [ -n "$example" ] || die "app@install : .env.local.example introuvable (projet ou devkit)"
  # In local, the address follows the project: <slug>.dev.localhost.
  if [ "$APP_ENV" = local ] && [ -z "${APP_HOST:-}" ]; then
    export APP_HOST="${APP_SLUG:?APP_SLUG manquant dans .env}.dev.localhost"
  fi
  run cp "$example" "$LOCAL_ENV_FILE"

  # Every setting of .env.local.example given as a parameter is written to .env.local:
  #   make app@install APP_ENV=prod APP_HOST=crm.example.com
  while IFS='=' read -r key _; do
    [[ $key =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] && [ -n "${!key:-}" ] || continue
    set_env_value "$LOCAL_ENV_FILE" "$key" "${!key}"
  done < "$example"

  # Passwords not given as parameters are generated: every key whose value
  # is change-me in .env.local.example.
  while IFS='=' read -r key _; do
    if [[ $key =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] && grep -q "^$key=change-me\$" "$LOCAL_ENV_FILE"; then
      set_env_value "$LOCAL_ENV_FILE" "$key" "$(secret)"
    fi
  done < "$example"

  info "$LOCAL_ENV_FILE créé avec APP_ENV=$APP_ENV : les prochaines commandes l'utiliseront."
  read_env_file "$LOCAL_ENV_FILE"
fi

if [ "$APP_ENV" = local ]; then
  "$SCRIPTS/git/hooks.sh"
else
  # No commits on a server: only post-merge is useful, gitleaks is not needed.
  run git config core.hooksPath "$(devkit_dir)/.githooks"
fi

"$SCRIPTS/app/start.sh"

# SuiteCRM itself, installed once in the app volume. Values are passed by name
# (-e KEY): docker reads them from this script's environment, nothing is printed.
run docker exec -u www-data \
  -e DB_NAME -e DB_USER -e DB_PASSWORD -e APP_HOST -e ADMIN_USER -e ADMIN_PASSWORD \
  "$APP_SLUG-app" suitecrm-install

info "Administrateur : $ADMIN_USER (mot de passe dans $LOCAL_ENV_FILE)"

if [ -n "${DATA:-}" ]; then
  "$SCRIPTS/support/copy.sh"
fi
