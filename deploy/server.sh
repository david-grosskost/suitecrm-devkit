#!/usr/bin/env bash
# Deploys a SuiteCRM instance on a server, from its directory
# (/srv/suitecrm/<APP_SLUG>), where deploy.yml copies it with the project's
# compose files, .env and .env.local.example. Needs only Docker: neither Git
# nor the devkit is installed on the server.
#
# deploy:   first time, creates .env.local; at each deployment, generates the
#           passwords it lacks (kept on the server only); then runs the image of APP_VERSION, waits until
#           every service is healthy, and installs SuiteCRM if not yet done;
#           once the administrator has replaced a single-use password
#           (ADMIN_PASSWORD_ONCE), forgets it in .env.local.
# rollback: runs the previous version again (APP_PREVIOUS_VERSION). The code
#           only: a database already changed by the new version stays as is.
#           Given a version, only if it is the one running: a deployment that
#           failed before switching versions must not go one version back.
#
# seed:     loads the demo data into a running demo (database/seeders of the
#           image): the given seeders and those they depend on, all of them
#           by default, plus SEED_COUNT generated accounts. Safe to run again:
#           records are updated, never duplicated. Refused outside a demo.
#
# A demo for a client (demo-<client>, demo-configure.yml and demo-delete.yml),
# once deployed:
#
# extensions: installs extensions of the image's catalogue, as the Module
#           Loader does (scripts/packages.php of the image).
# user:     creates or updates an administrator (scripts/user.php of the
#           image), from KEY=value lines read on stdin, so that nothing shows
#           in a command line: USER_FIRST_NAME, USER_LAST_NAME, USER_EMAIL,
#           USER_NAME (optional), USER_PASSWORD_HASH (optional),
#           USER_PASSWORD_ONCE (optional). With the hash, the password of its
#           holder (the salesperson, the same on every demo); with the hash and
#           USER_PASSWORD_ONCE=1, the prospect's single-use password, shown once
#           by the suite-manager and kept nowhere. Without the hash, the
#           prospect: a single-use password generated here, kept in .env.local
#           (PROSPECT_LOGIN, PROSPECT_PASSWORD), never printed.
# prospect: prints the login and single-use password of the prospect, to hand
#           over; once the prospect has chosen his own, forgets it.
# logo:     sets the logo of the instance (scripts/logo.php of the image) from
#           an image copied next to this script (logo.png, logo.jpg or logo.gif).
# remove:   deletes the demo, data included, given its name again as a
#           confirmation. A demo or a staging only.
#
# The passage of a demo to production (promote.yml):
#
# capture:  on the demo's server, writes what makes the demo what it is into
#           capture/: db.sql.gz (its database) and files.tar.gz (custom/,
#           upload/, config_override.php). Never its secrets (config.php,
#           .env.local): the production keeps its own. A demo, or a
#           production for its staging (it only reads).
# restore:  on the production's server, puts a capture copied into capture/
#           in place of the freshly installed production: database and files,
#           then quick repair, demo data removed (unseed), administrator's
#           password set back to the production's own (single-use). Once only:
#           the production is marked (PROMOTED_AT in .env.local), and refused
#           afterwards, so that a second run never wipes what the client typed.
#
# The staging of a client (staging-<client>, staging-refresh.yml): a demo
# instance (Mailpit, no email out) holding a copy of the production.
#
# refresh:  on the staging's server, puts a capture of the production copied
#           into capture/ in place of the staging's data: database and files,
#           extensions installed again from the staging's image (perhaps
#           newer: that is what a staging tries), quick repair. The accounts
#           and passwords are the production's. Run again at will. A staging
#           only.
#
# The update of a demo to a newer version (demo-update.yml), its data kept. The
# demos are not backed up: a copy is made next to the demo before, and put
# back if anything fails (« rollback » alone puts the former code back, not
# the data nor the extensions the new version has already updated).
#
# update-prepare: checks, then copies. Refused: anything but a demo for a
#           client, a version not newer than the one running, an installed
#           extension the new image does not carry. The copy goes in update/:
#           the database, the whole application, the compose files.
# update-finish: once the new version is deployed: the extensions installed
#           again (the new code was copied over what they had patched), quick
#           repair, and a check that none is missing.
# update-cancel: after a failure, puts the copy back: the demo is what it was
#           before update-prepare. If the version was never switched, only
#           the compose files.
# update-done: forgets the copy.
#
# The move of a production to another server (move.yml), with a short cut:
#
# move-prepare: on the new server, next to the .env.local of the old one
#           (copied by move.yml, secrets included): marks the incoming move
#           (MOVE_FROM), then deploys the same version with the same
#           passwords. Its administrator gets a random password until the
#           data arrives: the copied one may be a known marker.
# move-out: on the old server, the cut: stops the instance (the database
#           last, once dumped), and writes into capture/ its database and its
#           files (custom/, upload/, config_override.php).
# move-in:  on the new server, puts that capture in place: database and
#           files, extensions again, quick repair. Nothing removed, no
#           password changed: a new mode, unlike restore. Only on an instance
#           prepared by move-prepare, once (MOVED_IN_AT).
# move-cancel: on the old server, after a failure before the address
#           switched: starts the instance again, as before.
# move-done: on the old server, once the address leads to the new one: keeps
#           the instance stopped, never deleted, marked MOVED_TO; deploy then
#           refuses it.
# move-discard: on the new server, after a failure before the address
#           switched: deletes the unfinished copy (MOVE_FROM without
#           MOVED_IN_AT), given its name again.
# close:    the end of a client (retire.yml): stops its production, then
#           deletes it, data included, given its name again. Never a moved
#           one (MOVED_TO: retire).
# retire:   on the old server, later: deletes the stopped instance of a
#           finished move (MOVED_TO), data included, given its name again.
#
# @usage APP_ENV=demo APP_SLUG=demo-core APP_HOST=demo-core.example.com \
#          APP_VERSION=0.2.0 bash server.sh deploy
# @usage bash server.sh rollback [0.2.0]
# @usage SEED_COUNT=200 bash server.sh seed [core/accounts core/volume …]
# @usage bash server.sh extensions pwa login-background
# @usage printf 'USER_FIRST_NAME=Simon\nUSER_LAST_NAME=Cyclo\nUSER_EMAIL=simon@example.com\n' \
#          | bash server.sh user
# @usage bash server.sh prospect
# @usage bash server.sh logo logo.png
# @usage bash server.sh remove demo-cyclo-simon
# @usage bash server.sh capture
# @usage bash server.sh restore
# @usage bash server.sh refresh
# @usage bash server.sh update-prepare 0.35.0
# @usage bash server.sh update-finish
# @usage bash server.sh update-cancel
# @usage bash server.sh update-done
# @usage MOVE_FROM=vps-ovh.example.com bash server.sh move-prepare
# @usage bash server.sh move-out
# @usage bash server.sh move-in
# @usage bash server.sh move-cancel
# @usage MOVE_TO=vps-hostinger.example.com bash server.sh move-done
# @usage bash server.sh move-discard cyclo-simon
# @usage bash server.sh retire cyclo-simon
# @usage bash server.sh close cyclo-simon
set -euo pipefail
cd "$(dirname "$0")"

LOCAL_ENV_FILE=".env.local"
# Seed runner of the image (suitecrm-core, and the projects built from it).
SEED_SCRIPT="/usr/local/share/suitecrm/database/seeders/seed.php"
# Generated accounts at most (seeder core/volume).
SEED_MAX_COUNT=1500
# Written in place of a single-use admin password, once replaced: neither
# empty nor change-me, so never generated again.
ADMIN_PASSWORD_REPLACED="replaced-at-first-login"
# Written in place of the prospect's single-use password when only its hash
# came (the suite-manager showed it once): it is kept nowhere.
PROSPECT_PASSWORD_ELSEWHERE="shown-by-the-suite-manager"
# Scripts of the image (suitecrm-core 0.29.0 and later for user.php and logo.php).
IMAGE_SCRIPTS="/usr/local/share/suitecrm"

# Prints an error and exits.
#
# @param string $* Message
die () { printf 'server : %s\n' "$*" >&2; exit 1; }

# Prints an indented message.
#
# @param string $* Message
info () { printf '  %s\n' "$*"; }

# Value of a key in an env file, empty if absent.
#
# @param string $1 File
# @param string $2 Key
env_value () { sed -n "s/^$2=//p" "$1" | tail -n 1; }

# Sets KEY=value in an env file: replaces the line, or adds it.
#
# @param string $1 File
# @param string $2 Key
# @param string $3 Value
set_env_value () {
  if grep -q "^$2=" "$1"; then
    awk -v k="$2" -v v="$3" 'index($0, k "=") == 1 { $0 = k "=" v } { print }' \
      "$1" > "$1.tmp"
    cat "$1.tmp" > "$1"
    rm -f "$1.tmp"
  else
    printf '%s=%s\n' "$2" "$3" >> "$1"
  fi
}

# Removes KEY= from an env file, if there.
#
# @param string $1 File
# @param string $2 Key
unset_env_value () {
  grep -v "^$2=" "$1" > "$1.tmp" || true
  cat "$1.tmp" > "$1"
  rm -f "$1.tmp"
}

# Tells whether this instance is the new copy of a move not yet finished
# (move-prepare done, move-in not yet).
incoming_move () {
  [ -n "$(env_value "$LOCAL_ENV_FILE" MOVE_FROM)" ] && [ -z "$(env_value "$LOCAL_ENV_FILE" MOVED_IN_AT)" ]
}

# Generates the secrets of .env.local: every key whose value is change-me in
# .env.local.example, when absent, empty or still change-me in .env.local.
# Runs at each deployment: a secret added to a new version of the project is
# generated on its first deployment, an existing one is never changed.
generate_secrets () {
  local key value
  while IFS='=' read -r key value || [ -n "$key" ]; do
    [[ $key =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] && [ "$value" = change-me ] || continue
    case "$(env_value "$LOCAL_ENV_FILE" "$key")" in
      ''|change-me)
        set_env_value "$LOCAL_ENV_FILE" "$key" "$(openssl rand -hex 24)"
        info "$key généré dans $LOCAL_ENV_FILE."
        ;;
    esac
  done < .env.local.example
}

# Reads a KEY=value file into the environment, without executing it.
#
# @param string $1 File
read_env_file () {
  local key value
  while IFS='=' read -r key value || [ -n "$key" ]; do
    [[ $key =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    export "$key=$value"
  done < "$1"
}

# Runs docker compose with both env files, the base file and the APP_ENV overlay.
#
# @param string $@ docker compose arguments
compose () {
  docker compose --env-file .env --env-file "$LOCAL_ENV_FILE" \
    -f compose.yaml -f "compose.$APP_ENV.yaml" "$@"
}

# Writes mailpit.auth, the inbox's password file (compose.demo.yaml): the hash
# given by the suite-manager (MAILPIT_PASSWORD_HASH, bcrypt), else, when the
# file is missing, an APR1 hash of MAILPIT_PASSWORD from .env.local. Kept from
# one deployment to the next otherwise. Hashes only: the file can be read by
# the Mailpit container.
mailpit_auth () {
  local user hash
  [ "$APP_ENV" != prod ] || return 0
  user="$(env_value "$LOCAL_ENV_FILE" MAILPIT_USER)"
  user="${user:-demo}"
  if [ -n "${MAILPIT_PASSWORD_HASH:-}" ]; then
    hash="$MAILPIT_PASSWORD_HASH"
  elif [ ! -s mailpit.auth ]; then
    hash="$(env_value "$LOCAL_ENV_FILE" MAILPIT_PASSWORD | openssl passwd -apr1 -stdin)"
  else
    return 0
  fi
  printf '%s:%s\n' "$user" "$hash" > mailpit.auth.tmp
  chmod 644 mailpit.auth.tmp
  mv mailpit.auth.tmp mailpit.auth
}

# Keeps the messages of an inbox created before devkit 0.47, whose Mailpit
# held them inside its container: copied into data/mailpit before the
# container is replaced. Once only. A failure is told, never blocking: the
# inbox starts empty, the demo itself is untouched.
keep_mailbox () {
  local container="$APP_SLUG-mailpit" image files file
  grep -q 'MP_DATABASE' "compose.$APP_ENV.yaml" || return 0
  [ ! -e data/mailpit ] || return 0
  [ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" = true ] || return 0
  image="$(docker inspect -f '{{.Config.Image}}' "$APP_SLUG-app" 2>/dev/null)" || return 0
  files="$(docker exec "$container" sh -c 'cd /tmp && ls -d mailpit-*' 2>/dev/null || true)"
  [ -n "$files" ] || return 0

  # Paused, so that the database and its journal are copied together. In
  # data/ as root: Docker created that directory.
  docker pause "$container" >/dev/null || return 0
  for file in $files; do
    docker cp "$container:/tmp/$file" - \
      | docker run --rm -i -v "$(pwd)/data/mailpit:/data" --entrypoint tar "$image" \
        -C /data --transform 's/^mailpit-[0-9]*/mailpit/' -xf - \
      || info "⚠ e-mails de la boîte non repris ($file)"
  done
  docker unpause "$container" >/dev/null
  info "E-mails de la boîte gardés dans data/mailpit."
}

# Starts the version written in .env.local and waits until it is healthy.
start () {
  info "Version $(env_value "$LOCAL_ENV_FILE" APP_VERSION)"
  compose pull --quiet app
  compose up -d --wait --wait-timeout 300 --remove-orphans
}

deploy () {
  local key current
  for key in APP_ENV APP_SLUG APP_HOST APP_VERSION; do
    [ -n "${!key:-}" ] || die "$key manquant"
  done
  [[ $APP_SLUG =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "APP_SLUG invalide : $APP_SLUG"
  # A production moved to another server stays stopped here: deploying it
  # would run it twice (DEPLOY_HOST not changed yet?).
  if [ -f "$LOCAL_ENV_FILE" ] && [ -n "$(env_value "$LOCAL_ENV_FILE" MOVED_TO)" ]; then
    die "$APP_SLUG a déménagé vers $(env_value "$LOCAL_ENV_FILE" MOVED_TO) le $(env_value "$LOCAL_ENV_FILE" MOVED_AT) : refusé ici (DEPLOY_HOST à mettre à jour)"
  fi

  if [ ! -f "$LOCAL_ENV_FILE" ]; then
    # Created unreadable by others: it holds the passwords.
    ( umask 077 && cp .env.local.example "$LOCAL_ENV_FILE" )
    info "Premier déploiement : $LOCAL_ENV_FILE créé."
  fi
  generate_secrets

  # Settings given by the workflow: they may change from one deployment to the next.
  for key in APP_ENV APP_SLUG APP_HOST; do
    set_env_value "$LOCAL_ENV_FILE" "$key" "${!key}"
  done
  # Mail server of a production, from the deployment (deploy.yml): one
  # KEY=base64(value) line each on standard input, written to .env.local and
  # applied by SuiteCRM at each start (scripts/smtp.php of the core). The
  # password stays in base64, so that no character of it is read by Docker
  # Compose. Without them (no SMTP_HOST in GitHub): unchanged.
  if [ "$APP_ENV" = prod ] && [ "${SMTP_SETTINGS:-}" = stdin ]; then
    local line value
    while IFS= read -r line; do
      key="${line%%=*}" value="$(printf '%s' "${line#*=}" | base64 -d)"
      case "$key" in
        SMTP_PASSWORD) set_env_value "$LOCAL_ENV_FILE" SMTP_PASSWORD_B64 "${line#*=}" ;;
        SMTP_HOST|SMTP_PORT|SMTP_SECURITY|SMTP_USER|SMTP_FROM_ADDRESS|SMTP_FROM_NAME)
          if [[ $value == *'$'* || $value == *$'\n'* ]]; then
            die "$key : caractère refusé (\$ ou retour à la ligne)"
          fi
          set_env_value "$LOCAL_ENV_FILE" "$key" "$value" ;;
      esac
    done
    info "Serveur d'envoi des e-mails : $(env_value "$LOCAL_ENV_FILE" SMTP_HOST):$(env_value "$LOCAL_ENV_FILE" SMTP_PORT), expéditeur $(env_value "$LOCAL_ENV_FILE" SMTP_FROM_ADDRESS)."
  fi

  # Public key of the suite-manager (phpMyAdmin sign-in), when the project has one.
  if [ -n "${PHPMYADMIN_SIGNON_KEY:-}" ]; then
    set_env_value "$LOCAL_ENV_FILE" PHPMYADMIN_SIGNON_KEY "$PHPMYADMIN_SIGNON_KEY"
  fi

  current="$(env_value "$LOCAL_ENV_FILE" APP_VERSION)"
  if [ -n "$current" ] && [ "$current" != "$APP_VERSION" ]; then
    set_env_value "$LOCAL_ENV_FILE" APP_PREVIOUS_VERSION "$current"
  fi
  set_env_value "$LOCAL_ENV_FILE" APP_VERSION "$APP_VERSION"

  mailpit_auth
  keep_mailbox
  start

  # SuiteCRM itself, installed once in the app volume (does nothing afterwards).
  # Values are passed by name (-e KEY): nothing is printed.
  read_env_file .env
  read_env_file "$LOCAL_ENV_FILE"
  # The new copy of a moving production is installed only to receive its
  # data: the copied ADMIN_PASSWORD may be the known replaced-at-first-login,
  # so its administrator gets a random one meanwhile (gone with move-in).
  if incoming_move; then
    ADMIN_PASSWORD="$(openssl rand -hex 24)"
    export ADMIN_PASSWORD
  fi
  docker exec -u www-data \
    -e DB_NAME -e DB_USER -e DB_PASSWORD -e APP_HOST -e ADMIN_USER -e ADMIN_PASSWORD \
    "$APP_SLUG-app" suitecrm-install

  incoming_move || forget_admin_password
  info "Déployé : https://$APP_HOST ($APP_VERSION)"
}

# With ADMIN_PASSWORD_ONCE (suitecrm-core: demo and prod), the admin password
# of .env.local opens one session only, then SuiteCRM asks for a new one: once
# done (the admin no longer has a system generated password), the old one is
# worthless and misleading, so it is replaced by $ADMIN_PASSWORD_REPLACED. Until
# then it stays: it is the only way to read the first password. Only at a
# deployment: a few days of delay at most.
forget_admin_password () {
  local generated
  [ "$(env_value "$LOCAL_ENV_FILE" ADMIN_PASSWORD)" != "$ADMIN_PASSWORD_REPLACED" ] || return 0
  [ "$(docker exec "$APP_SLUG-app" printenv ADMIN_PASSWORD_ONCE 2>/dev/null)" = 1 ] || return 0
  # Credentials read inside the database container: nothing is printed.
  generated="$(docker exec "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb -N -u"$MARIADB_USER" "$MARIADB_DATABASE" -e "SELECT system_generated_password FROM users WHERE id = '\''1'\''"')" \
    || { info "ADMIN_PASSWORD : état de l'administrateur illisible, gardé."; return 0; }
  if [ "$generated" = 0 ]; then
    set_env_value "$LOCAL_ENV_FILE" ADMIN_PASSWORD "$ADMIN_PASSWORD_REPLACED"
    info "ADMIN_PASSWORD retiré de $LOCAL_ENV_FILE : l'administrateur a choisi le sien."
  fi
}

rollback () {
  local current previous
  [ -f "$LOCAL_ENV_FILE" ] || die "$LOCAL_ENV_FILE absent : rien à restaurer"
  read_env_file "$LOCAL_ENV_FILE"
  current="$(env_value "$LOCAL_ENV_FILE" APP_VERSION)"
  previous="$(env_value "$LOCAL_ENV_FILE" APP_PREVIOUS_VERSION)"
  [ -n "$previous" ] || die "aucune version précédente : rien à restaurer"
  if [ -n "${1:-}" ] && [ "$1" != "$current" ]; then
    info "Version en place : $current, pas $1 : rien à restaurer."
    return 0
  fi

  set_env_value "$LOCAL_ENV_FILE" APP_VERSION "$previous"
  set_env_value "$LOCAL_ENV_FILE" APP_PREVIOUS_VERSION "$current"
  info "Retour arrière : $current → $previous"
  start
}

seed () {
  local seeder count="${SEED_COUNT:-0}"
  [ -f "$LOCAL_ENV_FILE" ] || die "$LOCAL_ENV_FILE absent : instance jamais déployée"
  read_env_file .env
  read_env_file "$LOCAL_ENV_FILE"
  # Demo data has nothing to do in prod, nor anywhere but a demo.
  [ "${APP_ENV:-}" = demo ] || die "seed : réservé aux démos (APP_ENV=${APP_ENV:-vide})"

  [[ $count =~ ^[0-9]+$ ]] && [ "$count" -le "$SEED_MAX_COUNT" ] \
    || die "seed : SEED_COUNT doit être un nombre de 0 à $SEED_MAX_COUNT (reçu « $count »)"
  for seeder in "$@"; do
    [[ $seeder =~ ^[a-z0-9-]+/[a-z0-9-]+$ ]] \
      || die "seed : nom de seeder invalide « $seeder » (attendu : paquet/données, ex. core/accounts)"
  done
  [ "$(docker inspect -f '{{.State.Running}}' "$APP_SLUG-app" 2>/dev/null)" = true ] \
    || die "seed : conteneur $APP_SLUG-app arrêté ou absent"

  info "Seed de $APP_SLUG : ${*:-tous les seeders}, $count compte(s) généré(s)"
  docker exec -u www-data -e SEED_COUNT="$count" "$APP_SLUG-app" php "$SEED_SCRIPT" "$@"
}

# Loads .env and .env.local, and checks that the app container runs.
#
# @param string $1 Command name, for error messages
load_instance () {
  [ -f "$LOCAL_ENV_FILE" ] || die "$1 : $LOCAL_ENV_FILE absent : instance jamais déployée"
  read_env_file .env
  read_env_file "$LOCAL_ENV_FILE"
  [ "$(docker inspect -f '{{.State.Running}}' "$APP_SLUG-app" 2>/dev/null)" = true ] \
    || die "$1 : conteneur $APP_SLUG-app arrêté ou absent"
}

# Fails unless the image of the instance carries a script (older versions of
# the project lack the newest ones).
#
# @param string $1 Command name, for error messages
# @param string $2 Script name, in $IMAGE_SCRIPTS
require_image_script () {
  docker exec "$APP_SLUG-app" test -f "$IMAGE_SCRIPTS/$2" \
    || die "$1 : $2 absent de l'image $APP_VERSION (version du projet trop ancienne)"
}

# Fails outside a demo: these commands make or delete demos only.
#
# @param string $1 Command name, for error messages
require_demo () {
  [ "${APP_ENV:-}" = demo ] && [[ $APP_SLUG =~ ^demo- ]] \
    || die "$1 : réservé aux démos (APP_ENV=${APP_ENV:-vide}, APP_SLUG=$APP_SLUG)"
}

# Fails outside a staging: a demo instance named staging-<client>.
#
# @param string $1 Command name, for error messages
require_staging () {
  [ "${APP_ENV:-}" = demo ] && [[ $APP_SLUG =~ ^staging- ]] \
    || die "$1 : réservé aux stagings (APP_ENV=${APP_ENV:-vide}, APP_SLUG=$APP_SLUG)"
}

extensions () {
  local slug
  [ "$#" -gt 0 ] || die "extensions : indiquer au moins une extension"
  for slug in "$@"; do
    [[ $slug =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "extensions : nom invalide « $slug »"
  done
  load_instance extensions
  docker exec -u www-data "$APP_SLUG-app" php "$IMAGE_SCRIPTS/packages.php" install "$@"
}

user () {
  local key value output login once=""
  load_instance user
  require_image_script user user.php

  # Only these keys, read from stdin: names, address and hash never appear in
  # a command line (ps, logs).
  USER_NAME="" USER_FIRST_NAME="" USER_LAST_NAME="" USER_EMAIL="" USER_PASSWORD_HASH="" USER_PASSWORD_ONCE=""
  while IFS='=' read -r key value || [ -n "$key" ]; do
    case "$key" in
      USER_NAME|USER_FIRST_NAME|USER_LAST_NAME|USER_EMAIL|USER_PASSWORD_HASH|USER_PASSWORD_ONCE) printf -v "$key" '%s' "$value" ;;
      '') ;;
      *) die "user : clé inconnue « $key »" ;;
    esac
  done
  USER_PASSWORD=""
  if [ -z "$USER_PASSWORD_HASH" ]; then
    # The prospect: a password that opens one session, then SuiteCRM asks
    # for his own.
    USER_PASSWORD="$(openssl rand -hex 9)"
    once=1
  elif [ "$USER_PASSWORD_ONCE" = 1 ]; then
    once=1
  fi
  export USER_NAME USER_FIRST_NAME USER_LAST_NAME USER_EMAIL USER_PASSWORD_HASH USER_PASSWORD
  export USER_PASSWORD_ONCE="$once"

  output="$(docker exec -u www-data \
    -e USER_NAME -e USER_FIRST_NAME -e USER_LAST_NAME -e USER_EMAIL \
    -e USER_PASSWORD_HASH -e USER_PASSWORD -e USER_PASSWORD_ONCE \
    "$APP_SLUG-app" php "$IMAGE_SCRIPTS/user.php")"
  printf '%s\n' "$output"

  if [ -n "$once" ]; then
    login="$(printf '%s\n' "$output" | sed -n 's/^ *Administrateur \([a-z0-9._-]*\) .*/\1/p' | tail -n 1)"
    [ -n "$login" ] || die "user : identifiant introuvable dans la sortie de user.php"
    set_env_value "$LOCAL_ENV_FILE" PROSPECT_LOGIN "$login"
    if [ -n "$USER_PASSWORD" ]; then
      set_env_value "$LOCAL_ENV_FILE" PROSPECT_PASSWORD "$USER_PASSWORD"
      info "Mot de passe à usage unique de $login gardé dans $LOCAL_ENV_FILE (server.sh prospect)."
    else
      set_env_value "$LOCAL_ENV_FILE" PROSPECT_PASSWORD "$PROSPECT_PASSWORD_ELSEWHERE"
      info "Mot de passe à usage unique de $login : affiché par le suite-manager, gardé nulle part."
    fi
  fi
}

prospect () {
  local login password generated
  [ -f "$LOCAL_ENV_FILE" ] || die "prospect : $LOCAL_ENV_FILE absent : instance jamais déployée"
  read_env_file "$LOCAL_ENV_FILE"
  login="$(env_value "$LOCAL_ENV_FILE" PROSPECT_LOGIN)"
  password="$(env_value "$LOCAL_ENV_FILE" PROSPECT_PASSWORD)"
  [ -n "$login" ] || die "prospect : aucun prospect sur $APP_SLUG"

  if [ "$password" != "$ADMIN_PASSWORD_REPLACED" ]; then
    # Login checked by user.php: lowercase letters, digits, dot, hyphen, underscore.
    generated="$(docker exec "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb -N -u"$MARIADB_USER" "$MARIADB_DATABASE" -e "SELECT system_generated_password FROM users WHERE deleted = 0 AND user_name = '\'"$login"\''"' 2>/dev/null || true)"
    if [ "$generated" = 0 ]; then
      set_env_value "$LOCAL_ENV_FILE" PROSPECT_PASSWORD "$ADMIN_PASSWORD_REPLACED"
      password="$ADMIN_PASSWORD_REPLACED"
    fi
  fi

  info "Adresse : https://$APP_HOST"
  info "Identifiant : $login"
  if [ "$password" = "$ADMIN_PASSWORD_REPLACED" ]; then
    info "Mot de passe : déjà choisi par le prospect (le premier n'ouvre plus rien)."
  elif [ "$password" = "$PROSPECT_PASSWORD_ELSEWHERE" ]; then
    info "Mot de passe à usage unique : affiché une seule fois par le suite-manager, gardé nulle part."
  else
    info "Mot de passe à usage unique : $password"
  fi
}

logo () {
  local file="${1:-}" target
  [[ $file =~ ^logo\.(png|jpe?g|gif)$ ]] \
    || die "logo : attendu logo.png, logo.jpg ou logo.gif à côté de server.sh (reçu « $file »)"
  [ -f "$file" ] || die "logo : $file absent"
  load_instance logo
  require_image_script logo logo.php

  target="/tmp/$file"
  docker cp "$file" "$APP_SLUG-app:$target" >/dev/null
  # docker cp leaves it to root; SuiteCRM (www-data) rewrites it to clean it.
  docker exec "$APP_SLUG-app" chown www-data "$target"
  if ! docker exec -u www-data "$APP_SLUG-app" php "$IMAGE_SCRIPTS/logo.php" "$target"; then
    docker exec "$APP_SLUG-app" rm -f "$target"
    rm -f "$file"
    die "logo : image refusée"
  fi
  docker exec "$APP_SLUG-app" rm -f "$target"
  rm -f "$file"
}

# Deletes this instance, data included: its containers, its volumes and its
# directory. The callers check what may be deleted.
#
# @param string $1 Command name, for error messages
# @param string $2 Name given again as a confirmation
delete_instance () {
  local dir
  dir="$(pwd)"
  [ "$2" = "$APP_SLUG" ] \
    || die "$1 : confirmer en redonnant le nom de l'instance, $APP_SLUG (reçu « $2 »)"
  [ "$dir" = "/srv/suitecrm/$APP_SLUG" ] \
    || die "$1 : dossier inattendu $dir (attendu /srv/suitecrm/$APP_SLUG)"

  info "Suppression de $APP_SLUG ($APP_HOST)"
  compose down --remove-orphans --volumes
  # The data belongs to the users of the containers (www-data, mysql), not to
  # the deploy user: removed by a container, as root, with the same image.
  if [ -d data ]; then
    docker run --rm -v "$dir/data:/data" --entrypoint find \
      "$APP_IMAGE:$APP_VERSION" /data -mindepth 1 -delete
  fi
  cd /
  rm -rf "$dir"
  info "$APP_SLUG supprimée."
}

remove () {
  [ -f "$LOCAL_ENV_FILE" ] || die "remove : $LOCAL_ENV_FILE absent : rien à supprimer ici"
  read_env_file .env
  read_env_file "$LOCAL_ENV_FILE"
  [ "${APP_ENV:-}" = demo ] && [[ $APP_SLUG =~ ^(demo|staging)- ]] \
    || die "remove : réservé aux démos et aux stagings (APP_ENV=${APP_ENV:-vide}, APP_SLUG=$APP_SLUG)"
  delete_instance remove "${1:-}"
}

capture () {
  load_instance capture
  # A demo for its passage to production, a production for its staging:
  # nothing is changed, the capture is only read.
  case "${APP_ENV:-}" in
    demo) require_demo capture ;;
    prod) ;;
    *) die "capture : une démo ou une prod (APP_ENV=${APP_ENV:-vide})" ;;
  esac
  rm -rf capture
  ( umask 077 && mkdir capture )
  info "Capture de $APP_SLUG ($APP_HOST)"
  # Credentials read inside the database container: nothing is printed.
  docker exec "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb-dump --single-transaction --quick --routines --triggers --no-tablespaces -u"$MARIADB_USER" "$MARIADB_DATABASE"' \
    | gzip > capture/db.sql.gz
  # config_override.php: only once something was changed in the admin screens.
  docker exec "$APP_SLUG-app" sh -c 'cd /var/www/html/public/legacy && tar -czf - custom upload $([ -f config_override.php ] && echo config_override.php)' \
    > capture/files.tar.gz
  info "Base : $(du -h capture/db.sql.gz | cut -f1), fichiers : $(du -h capture/files.tar.gz | cut -f1)."
}

# The extensions the demo had installed, as its database says, installed again
# from the production's image: a package writes outside public/legacy/custom/
# too (extensions/<Name>/, the SuiteCRM 8 part: the theme, the screens), which
# the capture does not hold. Installed over what the database records, as an
# update: their data stays, and the version is that of the production's image.
#
# RESTORE_FAILED: those that could not be, for the caller.
restore_extensions () {
  local slugs slug
  RESTORE_FAILED=()
  # « slug version installée… » in the list of packages.php, from the
  # restored database.
  slugs="$(docker exec -u www-data "$APP_SLUG-app" php "$IMAGE_SCRIPTS/packages.php" list \
    | awk '$0 ~ /installée/ && $1 ~ /^[a-z0-9][a-z0-9-]*$/ {print $1}')"
  if [ -z "$slugs" ]; then
    info "Aucune extension installée d'après la base."
    return 0
  fi
  for slug in $slugs; do
    docker exec -u www-data "$APP_SLUG-app" php "$IMAGE_SCRIPTS/packages.php" one-install "$slug" \
      || {
        RESTORE_FAILED+=("$slug")
        info "⚠ extension $slug : non réinstallée (absente de l'image ?), à reprendre dans Administration › Chargeur de module"
      }
  done
}

# Fails unless a capture copied into capture/ is there and readable.
#
# @param string $1 Command name, for error messages
require_capture () {
  [ -f capture/db.sql.gz ] && [ -f capture/files.tar.gz ] \
    || die "$1 : capture/db.sql.gz et capture/files.tar.gz attendus à côté de server.sh"
  if ! gzip -t capture/db.sql.gz || ! gzip -t capture/files.tar.gz; then
    die "$1 : capture abîmée (archive illisible)"
  fi
  require_image_script "$1" repair.php
}

# Puts the capture in place of this instance's database and files (restore,
# refresh). The schedulers stay stopped: the caller starts them again.
import_capture () {
  # The schedulers would write meanwhile: stopped first.
  compose stop cron

  # The database, in place of this one (root, read inside the container).
  docker exec "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" mariadb -uroot -e "DROP DATABASE \`$MARIADB_DATABASE\`; CREATE DATABASE \`$MARIADB_DATABASE\` CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;"'
  gunzip -c capture/db.sql.gz \
    | docker exec -i "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb -u"$MARIADB_USER" "$MARIADB_DATABASE"'

  # The files: those of the capture replace these.
  docker exec "$APP_SLUG-app" sh -c 'cd /var/www/html/public/legacy && rm -rf custom upload config_override.php'
  docker exec -i -u www-data "$APP_SLUG-app" tar -C /var/www/html/public/legacy -xzf - < capture/files.tar.gz
}

# After import_capture: the extensions again, the caches rebuilt, a quick
# repair.
rebuild_after_import () {
  # Before the caches go: SuiteCRM 8 then reads the extensions/ just written.
  restore_extensions

  # Caches built on the former data: rebuilt from the restored code and data.
  docker exec "$APP_SLUG-app" sh -c 'rm -rf /var/www/html/cache/prod /var/www/html/public/legacy/cache/*'
  compose restart app
  compose up -d --wait --wait-timeout 300 app
  docker exec -u www-data "$APP_SLUG-app" php "$IMAGE_SCRIPTS/repair.php"
}

restore () {
  local promoted hash
  load_instance restore
  [ "${APP_ENV:-}" = prod ] || die "restore : réservé à une prod (APP_ENV=${APP_ENV:-vide})"
  promoted="$(env_value "$LOCAL_ENV_FILE" PROMOTED_AT)"
  [ -z "$promoted" ] \
    || die "restore : $APP_SLUG est déjà passée en prod le $promoted : refusé, pour ne jamais écraser les saisies du client"
  require_capture restore

  info "Restauration de la capture dans $APP_SLUG ($APP_HOST)"
  import_capture

  # The administrator of the demo's database gets the production's password
  # back, single-use as after a fresh install (forget_admin_password).
  if [ "$(env_value "$LOCAL_ENV_FILE" ADMIN_PASSWORD)" != "$ADMIN_PASSWORD_REPLACED" ]; then
    hash="$(docker exec -e ADMIN_PASSWORD "$APP_SLUG-app" php -r 'echo password_hash(strtolower(md5((string) getenv("ADMIN_PASSWORD"))), PASSWORD_DEFAULT);')"
    [[ $hash =~ ^\$2[aby]\$ ]] || die "restore : empreinte du mot de passe administrateur non calculée"
    docker exec -e HASH="$hash" "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb -u"$MARIADB_USER" "$MARIADB_DATABASE" -e "UPDATE users SET user_hash = '\''$HASH'\'', system_generated_password = '\''1'\'' WHERE id = '\''1'\''"'
  fi

  rebuild_after_import
  if docker exec "$APP_SLUG-app" test -f "$IMAGE_SCRIPTS/database/seeders/unseed.php"; then
    docker exec -u www-data "$APP_SLUG-app" php "$IMAGE_SCRIPTS/database/seeders/unseed.php"
  else
    info "unseed.php absent de l'image $APP_VERSION : données de démo gardées."
  fi
  compose start cron

  set_env_value "$LOCAL_ENV_FILE" PROMOTED_AT "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  rm -rf capture
  info "Démo restaurée dans $APP_SLUG : https://$APP_HOST"
}

refresh () {
  load_instance refresh
  require_staging refresh
  require_capture refresh

  info "Copie de la prod dans $APP_SLUG ($APP_HOST)"
  import_capture
  rebuild_after_import
  # Restarted with the app: its emails go to Mailpit (scripts/mail.php of the
  # image, at each start of a demo instance), whatever the production had.
  compose start cron
  rm -rf capture
  info "Staging à jour : https://$APP_HOST (comptes et mots de passe de la prod, e-mails dans Mailpit)"
}

# Runs a query on the instance's database, as its user: one line per row.
# Credentials read inside the container: nothing is printed.
#
# @param string $1 Query
query () {
  printf '%s\n' "$1" \
    | docker exec -i "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb -N -u"$MARIADB_USER" "$MARIADB_DATABASE"'
}

# Loads a demo for a client, for the update commands. demo-core is the
# project's own, deployed by its releases (PROJECT_DEMO: another name).
#
# @param string $1 Command name, for error messages
load_client_demo () {
  [ -f "$LOCAL_ENV_FILE" ] || die "$1 : $LOCAL_ENV_FILE absent : instance jamais déployée"
  read_env_file .env
  read_env_file "$LOCAL_ENV_FILE"
  require_demo "$1"
  if [ "$APP_SLUG" = demo-core ] || [ "$APP_SLUG" = "${PROJECT_DEMO:-}" ]; then
    die "$1 : $APP_SLUG est la démo du projet lui-même : refusé"
  fi
}

update_prepare () {
  local version="${1:-}" catalogue installed slug missing=() needed free
  load_client_demo update-prepare
  [ "$(docker inspect -f '{{.State.Running}}' "$APP_SLUG-app" 2>/dev/null)" = true ] \
    || die "update-prepare : conteneur $APP_SLUG-app arrêté ou absent"
  [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "update-prepare : version invalide « $version »"
  [[ ${APP_VERSION:-} =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || die "update-prepare : version en place illisible (« ${APP_VERSION:-vide} »)"

  # Only forward. The same version again: to finish an update stopped halfway
  # (UPDATE_TO, never forgotten by update-done).
  if [ "$version" = "$APP_VERSION" ]; then
    [ "$(env_value "$LOCAL_ENV_FILE" UPDATE_TO)" = "$version" ] \
      || die "$APP_SLUG est déjà en $APP_VERSION : rien à mettre à jour"
  elif [ "$(printf '%s\n' "$version" "$APP_VERSION" | sort -V | tail -n 1)" != "$version" ]; then
    die "$APP_SLUG est en $APP_VERSION, plus récente que $version : une démo ne revient pas à une version plus ancienne"
  fi

  # Every extension installed, by its image or by hand, must be in the new
  # catalogue.
  docker pull --quiet "$APP_IMAGE:$version" >/dev/null \
    || die "update-prepare : image $APP_IMAGE:$version introuvable"
  catalogue="$(docker run --rm --entrypoint php "$APP_IMAGE:$version" -r '
    $index = json_decode((string) @file_get_contents("/usr/local/share/suitecrm/extensions/index.json"), true);
    is_array($index) || exit(1);
    foreach ($index as $entry) { echo $entry["slug"], "\n"; }')" \
    || die "update-prepare : catalogue de l'image $version illisible"
  installed="$(query "SELECT DISTINCT id_name FROM upgrade_history WHERE id_name <> '' ORDER BY id_name")" \
    || die "update-prepare : extensions installées illisibles"
  while IFS= read -r slug; do
    [ -n "$slug" ] || continue
    grep -qxF -- "$slug" <<< "$catalogue" || missing+=("$slug")
  done <<< "$installed"
  if [ "${#missing[@]}" -gt 0 ]; then
    die "extensions installées dans $APP_SLUG mais absentes de la version $version : ${missing[*]}. Mise à jour refusée"
  fi

  # Room for the copy, and 1 GB left to the other instances of the server.
  needed="$(( $(docker exec "$APP_SLUG-app" du -sk /var/www/html | cut -f1) + $(docker exec "$APP_SLUG-db" du -sk /var/lib/mysql | cut -f1) + 1048576 ))"
  free="$(df -Pk . | awk 'NR == 2 {print $4}')"
  [ "$free" -gt "$needed" ] \
    || die "update-prepare : pas assez de place sur le serveur ($((free / 1024)) Mo libres, $((needed / 1024)) Mo nécessaires)"

  info "Copie de $APP_SLUG ($APP_VERSION) avant sa mise à jour"
  rm -rf update
  ( umask 077 && mkdir update )
  cp -p compose.yaml "compose.$APP_ENV.yaml" .env .env.local.example update/
  printf '%s\n' "$installed" > update/extensions
  docker exec "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb-dump --single-transaction --quick --routines --triggers --no-tablespaces -u"$MARIADB_USER" "$MARIADB_DATABASE"' \
    | gzip > update/db.sql.gz
  # 1: a file changed meanwhile (a log, a cache: the demo is running).
  docker run --rm -v "$(pwd)/data/app:/app:ro" --entrypoint tar "$APP_IMAGE:$APP_VERSION" \
    -C /app --numeric-owner -cf - . > update/app.tar || [ "$?" = 1 ]
  if ! gzip -t update/db.sql.gz || ! tar -tf update/app.tar > /dev/null; then
    die "update-prepare : copie illisible"
  fi

  # Tells update-cancel whether the new version has started since.
  if [ "$(env_value "$LOCAL_ENV_FILE" APP_PREVIOUS_VERSION)" = "$version" ]; then
    unset_env_value "$LOCAL_ENV_FILE" APP_PREVIOUS_VERSION
  fi
  set_env_value "$LOCAL_ENV_FILE" UPDATE_FROM "$APP_VERSION"
  set_env_value "$LOCAL_ENV_FILE" UPDATE_TO "$version"
  info "Base : $(du -h update/db.sql.gz | cut -f1), application : $(du -h update/app.tar | cut -f1)."
  info "Prête à passer de $APP_VERSION à $version."
}

update_finish () {
  local slug listed failed=()
  load_client_demo update-finish
  [ -f update/extensions ] && [ "$(env_value "$LOCAL_ENV_FILE" UPDATE_TO)" = "$APP_VERSION" ] \
    || die "update-finish : aucune mise à jour en cours vers ${APP_VERSION:-?}"

  compose stop cron
  rebuild_after_import
  [ "${#RESTORE_FAILED[@]}" = 0 ] || die "extensions non réinstallées : ${RESTORE_FAILED[*]}"
  listed="$(query "SELECT DISTINCT id_name FROM upgrade_history WHERE id_name <> ''")"
  while IFS= read -r slug; do
    [ -n "$slug" ] || continue
    grep -qxF -- "$slug" <<< "$listed" || failed+=("$slug")
  done < update/extensions
  [ "${#failed[@]}" = 0 ] || die "extensions perdues par la mise à jour : ${failed[*]}"
  compose start cron
  info "$APP_SLUG en $APP_VERSION, avec ses extensions : $(tr '\n' ' ' < update/extensions)"
}

update_cancel () {
  local from to file
  load_client_demo update-cancel
  from="$(env_value "$LOCAL_ENV_FILE" UPDATE_FROM)"
  to="$(env_value "$LOCAL_ENV_FILE" UPDATE_TO)"
  if [ -z "$to" ] || [ ! -f update/app.tar ]; then
    info "Aucune mise à jour à annuler : $APP_SLUG reste en $APP_VERSION."
    return 0
  fi
  # The new version may have just moved the emails to data/mailpit
  # (keep_mailbox), which the former compose files do not know: the new ones
  # stay then, as « rollback » always does. The image is still the former one.
  if [ -e data/mailpit ] && ! grep -q 'MP_DATABASE' "update/compose.$APP_ENV.yaml" \
    && grep -q 'MP_DATABASE' "compose.$APP_ENV.yaml" && compose config --quiet; then
    info "Fichiers Compose de la version $to gardés, pour la boîte des e-mails."
  else
    for file in compose.yaml "compose.$APP_ENV.yaml" .env .env.local.example; do
      cp -p "update/$file" "$file"
    done
  fi

  if [ "$from" != "$to" ] && [ "$APP_VERSION" = "$from" ] \
    && [ "$(env_value "$LOCAL_ENV_FILE" APP_PREVIOUS_VERSION)" != "$to" ]; then
    info "La version $to n'a pas démarré : $APP_SLUG n'a pas changé."
    update_done
    return 0
  fi

  info "Retour de $APP_SLUG à la version $from, telle qu'avant la mise à jour"
  set_env_value "$LOCAL_ENV_FILE" APP_VERSION "$from"
  set_env_value "$LOCAL_ENV_FILE" APP_PREVIOUS_VERSION "$to"
  export APP_VERSION="$from"
  # The app may not even start: nothing here goes through it.
  compose stop app cron
  compose up -d --wait --wait-timeout 300 db
  docker exec "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" mariadb -uroot -e "DROP DATABASE \`$MARIADB_DATABASE\`; CREATE DATABASE \`$MARIADB_DATABASE\` CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;"'
  gunzip -c update/db.sql.gz \
    | docker exec -i "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb -u"$MARIADB_USER" "$MARIADB_DATABASE"'
  docker run --rm -i -v "$(pwd)/data/app:/app" --entrypoint sh "$APP_IMAGE:$from" \
    -c 'find /app -mindepth 1 -delete && tar -C /app --numeric-owner -xpf -' < update/app.tar
  # The image is already here: no pull, which could fail and keep it down.
  compose up -d --wait --wait-timeout 300 --remove-orphans
  update_done
  info "$APP_SLUG est de nouveau en $from : https://$APP_HOST"
}

update_done () {
  load_client_demo update-done
  rm -rf update
  unset_env_value "$LOCAL_ENV_FILE" UPDATE_FROM
  unset_env_value "$LOCAL_ENV_FILE" UPDATE_TO
}

# Loads .env and .env.local of a production, for the move commands.
#
# @param string $1 Command name, for error messages
load_production () {
  [ -f "$LOCAL_ENV_FILE" ] || die "$1 : $LOCAL_ENV_FILE absent : instance jamais déployée"
  read_env_file .env
  read_env_file "$LOCAL_ENV_FILE"
  [ "${APP_ENV:-}" = prod ] || die "$1 : réservé à une prod (APP_ENV=${APP_ENV:-vide})"
}

# Fails unless a server name is one: a DNS name or an IPv4 address.
#
# @param string $1 Command name, for error messages
# @param string $2 Variable name
# @param string $3 Value
require_host () {
  [[ $3 =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]] || die "$1 : $2 invalide : « $3 »"
}

move_prepare () {
  load_production move-prepare
  require_host move-prepare MOVE_FROM "${MOVE_FROM:-}"
  [ -z "$(env_value "$LOCAL_ENV_FILE" MOVED_TO)" ] \
    || die "move-prepare : $LOCAL_ENV_FILE d'une instance déjà déménagée (MOVED_TO)"
  [ -n "${APP_VERSION:-}" ] || die "move-prepare : APP_VERSION absent de $LOCAL_ENV_FILE"
  # From a server it may have moved to before: this move only counts.
  set_env_value "$LOCAL_ENV_FILE" MOVE_FROM "$MOVE_FROM"
  unset_env_value "$LOCAL_ENV_FILE" MOVED_IN_AT
  info "Déménagement de $APP_SLUG depuis $MOVE_FROM : installation de $APP_VERSION ici, pas encore exposée."
  export APP_ENV APP_SLUG APP_HOST APP_VERSION
  deploy
}

move_out () {
  load_production move-out
  [ -z "$(env_value "$LOCAL_ENV_FILE" MOVED_TO)" ] \
    || die "move-out : $APP_SLUG a déjà déménagé vers $(env_value "$LOCAL_ENV_FILE" MOVED_TO)"
  [ "$(docker inspect -f '{{.State.Running}}' "$APP_SLUG-db" 2>/dev/null)" = true ] \
    || die "move-out : base $APP_SLUG-db arrêtée ou absente"
  rm -rf capture
  ( umask 077 && mkdir capture )

  # The cut: nobody writes any more (users, schedulers, phpMyAdmin).
  info "Arrêt de $APP_SLUG ($APP_HOST) pour son déménagement"
  compose stop app cron phpmyadmin
  # Credentials read inside the database container: nothing is printed.
  docker exec "$APP_SLUG-db" sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb-dump --single-transaction --quick --routines --triggers --no-tablespaces -u"$MARIADB_USER" "$MARIADB_DATABASE"' \
    | gzip > capture/db.sql.gz
  # The files, read by a container of the same image (the app is stopped).
  docker run --rm -v "$(pwd)/data/app:/var/www/html:ro" --entrypoint sh "$APP_IMAGE:$APP_VERSION" \
    -c 'cd /var/www/html/public/legacy && tar -czf - custom upload $([ -f config_override.php ] && echo config_override.php)' \
    > capture/files.tar.gz
  compose stop db
  if ! gzip -t capture/db.sql.gz || ! gzip -t capture/files.tar.gz; then
    die "move-out : capture abîmée ; redémarrer l'instance avec move-cancel"
  fi
  info "Base : $(du -h capture/db.sql.gz | cut -f1), fichiers : $(du -h capture/files.tar.gz | cut -f1). $APP_SLUG arrêtée."
}

move_cancel () {
  load_production move-cancel
  [ -z "$(env_value "$LOCAL_ENV_FILE" MOVED_TO)" ] \
    || die "move-cancel : $APP_SLUG a déjà déménagé vers $(env_value "$LOCAL_ENV_FILE" MOVED_TO) : la redémarrer ici ferait tourner deux prods"
  rm -rf capture
  info "Redémarrage de $APP_SLUG ici, comme avant le déménagement"
  # The image is already here: no pull, which could fail and keep it down.
  compose up -d --wait --wait-timeout 300 --remove-orphans
  info "$APP_SLUG tourne de nouveau ici : https://$APP_HOST"
}

move_in () {
  load_instance move-in
  [ "${APP_ENV:-}" = prod ] || die "move-in : réservé à une prod (APP_ENV=${APP_ENV:-vide})"
  incoming_move \
    || die "move-in : $APP_SLUG n'attend pas de déménagement (MOVE_FROM absent, ou MOVED_IN_AT déjà posé) : refusé, pour ne jamais écraser une prod en service"
  require_capture move-in

  info "Arrivée de $APP_SLUG depuis $(env_value "$LOCAL_ENV_FILE" MOVE_FROM)"
  import_capture
  rebuild_after_import
  compose start cron
  set_env_value "$LOCAL_ENV_FILE" MOVED_IN_AT "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  rm -rf capture
  info "$APP_SLUG en place ici (données, comptes et mots de passe d'avant)."
}

move_done () {
  load_production move-done
  require_host move-done MOVE_TO "${MOVE_TO:-}"
  # Stopped already (move-out); again, in case.
  compose stop
  set_env_value "$LOCAL_ENV_FILE" MOVED_TO "$MOVE_TO"
  set_env_value "$LOCAL_ENV_FILE" MOVED_AT "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  rm -rf capture
  info "$APP_SLUG arrêtée ici, gardée (MOVED_TO=$MOVE_TO) : à supprimer plus tard avec « server.sh retire $APP_SLUG »."
}

move_discard () {
  local dir
  dir="$(pwd)"
  if [ ! -f "$LOCAL_ENV_FILE" ]; then
    # Stopped before its .env.local arrived: files of the release only.
    [ ! -e data ] || die "move-discard : $LOCAL_ENV_FILE absent mais données présentes : à examiner à la main"
    [ "${1:-}" = "$(basename "$dir")" ] && [ "$dir" = "/srv/suitecrm/${1:-}" ] \
      || die "move-discard : confirmer en redonnant le nom de l'instance, $(basename "$dir")"
    cd /
    rm -rf "$dir"
    info "${1:-} : copie inachevée retirée."
    return 0
  fi
  load_production move-discard
  incoming_move \
    || die "move-discard : $APP_SLUG n'est pas un déménagement inachevé (MOVE_FROM sans MOVED_IN_AT) : refusé"
  delete_instance move-discard "${1:-}"
}

retire () {
  load_production retire
  [ -n "$(env_value "$LOCAL_ENV_FILE" MOVED_TO)" ] \
    || die "retire : $APP_SLUG n'a pas déménagé (MOVED_TO absent) : refusé"
  if [ "$(docker inspect -f '{{.State.Running}}' "$APP_SLUG-app" 2>/dev/null)" = true ]; then
    die "retire : $APP_SLUG tourne ici : refusé"
  fi
  info "$APP_SLUG a déménagé vers $(env_value "$LOCAL_ENV_FILE" MOVED_TO) le $(env_value "$LOCAL_ENV_FILE" MOVED_AT)."
  delete_instance retire "${1:-}"
}

# The end of a client (retire.yml): its production stops, then goes with its
# data. The backups are forgotten apart (make instance@forget, server
# repository).
close () {
  load_production close
  [ -z "$(env_value "$LOCAL_ENV_FILE" MOVED_TO)" ] \
    || die "close : $APP_SLUG a déménagé vers $(env_value "$LOCAL_ENV_FILE" MOVED_TO) : server.sh retire"
  [ "${1:-}" = "$APP_SLUG" ] \
    || die "close : confirmer en redonnant le nom de l'instance, $APP_SLUG (reçu « ${1:-} »)"
  info "Arrêt de $APP_SLUG ($APP_HOST)"
  compose stop
  delete_instance close "$1"
}

case "${1:-}" in
  deploy) deploy ;;
  rollback) rollback "${2:-}" ;;
  seed) shift; seed "$@" ;;
  extensions) shift; extensions "$@" ;;
  user) user ;;
  prospect) prospect ;;
  logo) logo "${2:-}" ;;
  remove) remove "${2:-}" ;;
  capture) capture ;;
  restore) restore ;;
  refresh) refresh ;;
  update-prepare) update_prepare "${2:-}" ;;
  update-finish) update_finish ;;
  update-cancel) update_cancel ;;
  update-done) update_done ;;
  move-prepare) move_prepare ;;
  move-out) move_out ;;
  move-in) move_in ;;
  move-cancel) move_cancel ;;
  move-done) move_done ;;
  move-discard) move_discard "${2:-}" ;;
  retire) retire "${2:-}" ;;
  close) close "${2:-}" ;;
  *) die "usage : server.sh deploy|rollback [version]|seed [seeder …]|extensions <slug …>|user|prospect|logo <fichier>|remove <démo>|capture|restore|refresh|update-prepare <version>|update-finish|update-cancel|update-done|move-prepare|move-out|move-in|move-cancel|move-done|move-discard <instance>|retire <instance>|close <instance>" ;;
esac
