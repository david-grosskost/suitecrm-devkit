# Shared helpers for every make script. Sourced, never executed.
# shellcheck shell=bash
# Variables below are used by the scripts that source this file.
# shellcheck disable=SC2034

ENV_FILE=".env"             # versioned: project identity
LOCAL_ENV_FILE=".env.local" # never versioned: environment and secrets
NETWORK="proxy"
SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Registry the Docker Hub images are pulled from: empty (Docker Hub itself) on a
# developer machine; mirror.gcr.io/ in the workflows (env DOCKER_HUB_MIRROR).
# GitHub's machines share their addresses, and Docker Hub limits anonymous
# pulls per address: "429 Too Many Requests" at random. Google's mirror serves
# the same images, digests included, without that limit.
DOCKER_HUB_MIRROR="${DOCKER_HUB_MIRROR:-}"

# Name of a Docker Hub image, through DOCKER_HUB_MIRROR when it is set. On a
# mirror, the official images (php, composer…) are under library/.
#
# @param string $1 Image as Docker Hub names it, e.g. php:8.4-cli
hub_image () {
  local image=$1
  if [ -z "$DOCKER_HUB_MIRROR" ]; then
    printf '%s\n' "$image"
    return
  fi
  case ${image%%[:@]*} in
    */*) ;;
    *) image="library/$image" ;;
  esac
  printf '%s/%s\n' "${DOCKER_HUB_MIRROR%/}" "$image"
}

# Images of the tools: run in Docker, same versions everywhere. Every one of
# them is on mirror.gcr.io (check a new one: docker manifest inspect
# mirror.gcr.io/library/php:8.4-cli).
PHP_IMAGE="$(hub_image php:8.4-cli)"
COMPOSER_IMAGE="$(hub_image composer:2)"
# Builds the Angular module of an extension (make front@build), with the
# Node.js version SuiteCRM 8.10 is built with.
NODE_IMAGE="$(hub_image node:22-bookworm)"
# SuiteCRM whose sources an extension's Angular module is built against: the
# version of suitecrm-core's image. A module built against another version
# may not load (shared Angular libraries).
SUITECRM_VERSION="8.10.2"
HADOLINT_IMAGE="$(hub_image hadolint/hadolint:v2.12.0)"
PLAYWRIGHT_VERSION="1.61.1"
PLAYWRIGHT_IMAGE="mcr.microsoft.com/playwright:v$PLAYWRIGHT_VERSION-noble"
# Image scanner (make security@image). Pinned: never a floating tag, as the
# Trivy release channels were briefly compromised in March 2026.
# Pinned by digest too: a tag can be moved, a digest cannot.
TRIVY_IMAGE="$(hub_image aquasec/trivy:0.76.2@sha256:8f6bb947dbc528902e11f2f5be52f7b519f6a39d5d148f41166f2040499768fb)"
# Passive scanner of a running instance (make security@zap). Pinned version.
ZAP_IMAGE="$(hub_image zaproxy/zap-stable:2.17.0@sha256:9624669db72f54d86c4b46a7064518bd9bf79d8c61a4c31befa9923489f328af)"

# Git Bash would turn the /app of docker commands into a Windows path.
export MSYS_NO_PATHCONV=1

# Prints an error and exits.
#
# @param string $* Message
die () { printf '%s\n' "$*" >&2; exit 1; }

# Prints an indented message.
#
# @param string $* Message
info () { printf '  %s\n' "$*"; }

# Prints a command, then runs it.
#
# @param string $@ Command and arguments
run () {
  local arg shown=()
  for arg in "$@"; do
    case $arg in *[[:space:]]*) shown+=("\"$arg\"") ;; *) shown+=("$arg") ;; esac
  done
  printf '  \033[2m%s\033[0m\n' "${shown[*]}"
  "$@"
}

# Root of the devkit, relative to the project root (the current directory):
# "." in the devkit itself, vendor/david-grosskost/suitecrm-devkit in a project.
# Relative on purpose: the project folder can be moved. Both paths come from
# pwd -P: under Git Bash, $PWD may be F:/... while cd gives /f/....
devkit_dir () {
  local root here
  root="$(cd "$SCRIPTS/../.." && pwd -P)"
  here="$(pwd -P)"
  if [ "$root" = "$here" ]; then echo "."; else echo "${root#"$here"/}"; fi
}

# Reads a KEY=value file into the environment, without executing it.
# A variable already set (command line, or a file read before) is kept.
#
# @param string $1 File (skipped if missing)
read_env_file () {
  local key value
  [ -f "$1" ] || return 0
  while IFS='=' read -r key value || [ -n "$key" ]; do
    key="${key%$'\r'}"; value="${value%$'\r'}"
    [[ $key =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    value="${value#\"}"; value="${value%\"}"
    [ -n "${!key:-}" ] || export "$key=$value"
  done < "$1"
}

# Resolves the settings: command-line parameters, then .env.local, then .env.
# APP_ENV defaults to local.
#
# @param string $1 Command name, for error messages
load_env () {
  read_env_file "$LOCAL_ENV_FILE"
  read_env_file "$ENV_FILE"

  export APP_ENV="${APP_ENV:-local}"

  case "$APP_ENV" in
    local|demo|prod) ;;
    *) die "$1 : APP_ENV doit valoir local, demo ou prod (actuellement « $APP_ENV »)" ;;
  esac
}

# Exits unless APP_ENV matches.
#
# @param string $1 Command name, for error messages
# @param string $2 Required environment (local|demo|prod)
require_app_env () {
  [ "$APP_ENV" = "$2" ] \
    || die "$1 : commande réservée à l'environnement $2 (APP_ENV=$APP_ENV)"
}

# Sets KEY=value in an env file, replacing the existing line.
#
# @param string $1 File
# @param string $2 Key
# @param string $3 Value
set_env_value () {
  awk -v k="$2" -v v="$3" 'index($0, k "=") == 1 { $0 = k "=" v } { print }' \
    "$1" > "$1.tmp"
  mv "$1.tmp" "$1"
}

# A file describing a SuiteCRM instance (compose.yaml, compose.<env>.yaml,
# .env.local.example): the project's own if it has one, at its root, else the
# devkit's (instance/), shared by suitecrm-core and the client projects.
# Prints nothing when neither exists.
#
# @param string $1 File name, e.g. compose.yaml
instance_file () {
  if [ -f "$1" ]; then
    echo "$1"
  elif [ -f "$(devkit_dir)/instance/$1" ]; then
    echo "$(devkit_dir)/instance/$1"
  fi
}

# Runs docker compose with both env files, the base file and the APP_ENV
# overlay if any (instance_file). Relative paths of the compose files (build
# context, data) are those of the project, wherever the files are.
#
# @param string $@ docker compose arguments
compose () {
  local args=(--project-directory . --env-file "$ENV_FILE") overlay
  if [ -f "$LOCAL_ENV_FILE" ]; then args+=(--env-file "$LOCAL_ENV_FILE"); fi
  args+=(-f "$(instance_file compose.yaml)")
  overlay="$(instance_file "compose.$APP_ENV.yaml")"
  if [ -n "$overlay" ]; then args+=(-f "$overlay"); fi
  run docker compose "${args[@]}" "$@"
}

# Project directory as Docker Desktop understands it: F:/projects/... under Git Bash.
host_pwd () { pwd -W 2>/dev/null || pwd; }

# Copies for the support (make app@install DATA=prod, or DATA=demo DEMO=<demo>): the age key of
# this computer, and the working files of an import, in .tools/ (never committed).
SUPPORT_DIR=".tools/support"
SUPPORT_KEY="$SUPPORT_DIR/age-key.txt"
# Small image with the tools of the support copies, installed on the fly.
SUPPORT_IMAGE="$(hub_image alpine:3.22)"

# Runs a shell command in a throwaway container with age and unzip, the
# project mounted on /app (works the same from Git Bash and Linux). As root,
# to install them; what it writes in .tools/support/ is then given back to
# the current user.
#
# @param string $1 Shell command, run in /app
support_tools () {
  MSYS_NO_PATHCONV=1 docker run --rm -i -v "$(host_pwd):/app" -w /app "$SUPPORT_IMAGE" \
    sh -ec "apk add -q --no-cache age unzip >/dev/null; $1; chown -R $(id -u):$(id -g) /app/$SUPPORT_DIR 2>/dev/null || true"
}

# The workflow of a support copy: DATA=prod, the client's production
# (« Copie pour le support »); DATA=demo, a demo of the core (« Copie d'une
# démo pour le support »).
support_workflow () {
  case "${DATA:-}" in
    prod) echo support-copy.yml ;;
    demo) echo support-copy-demo.yml ;;
    *) die "app@install : DATA=${DATA:-} inconnu (DATA=prod ou DATA=demo DEMO=<démo>)" ;;
  esac
}

# Checks, before anything is installed, that a support copy can be asked:
# gh installed, signed in, and the project's workflow reachable (access to the
# repository). Prints the gh command to use.
support_gh () {
  local gh workflow label="app@install DATA=${DATA:-}"
  workflow="$(support_workflow)" || exit 1
  gh="$(tool gh)" \
    || die "$label : gh (GitHub CLI) introuvable. L'installer : winget install --id GitHub.cli (Windows), ou make git@gh ; puis rouvrir le terminal"
  "$gh" auth status >/dev/null 2>&1 \
    || die "$label : gh n'est pas connecté à GitHub. Lancer une fois : $gh auth login --web"
  "$gh" repo view --json name >/dev/null 2>&1 \
    || die "$label : pas d'accès à ce dépôt dans GitHub avec le compte de gh ($("$gh" api user --jq .login 2>/dev/null || echo '?'))"
  "$gh" workflow view "$workflow" >/dev/null 2>&1 \
    || die "$label : ce projet n'a pas le workflow $workflow (devkit à jour ? pour une démo : dans suitecrm-core)"
  echo "$gh"
}

# Runs a PHP command of the project (vendor/bin/...) in a throwaway container.
#
# @param string $@ Command and arguments, e.g. vendor/bin/phpstan analyse
php_run () {
  run docker run --rm --user "$(id -u):$(id -g)" \
    -v "$(host_pwd):/app" -w /app "$PHP_IMAGE" php "$@"
}

# Runs Composer in a throwaway container: no PHP needed on the machine.
# COMPOSER_ROOT_VERSION: Composer does not need to ask Git for the project version.
#
# @param string $@ Composer command and arguments, e.g. update
composer_run () {
  run docker run --rm --user "$(id -u):$(id -g)" -e COMPOSER_ROOT_VERSION=dev-main \
    -v "$(host_pwd):/app" -w /app "$COMPOSER_IMAGE" "$@"
}

# IP of the reverse proxy (Traefik) on the shared network, empty if not running.
# No network on this machine (e.g. the CI): empty, never an error, as the
# callers run with set -e and pipefail.
traefik_ip () {
  { docker network inspect "$NETWORK" \
      -f '{{range .Containers}}{{.Name}} {{.IPv4Address}}{{"\n"}}{{end}}' 2>/dev/null || true; } \
    | awk '/traefik/ { sub(/\/.*/, "", $2); print $2; exit }'
}

# @return 0 if the reverse proxy's shared network exists
network_exists () { docker network inspect "$NETWORK" >/dev/null 2>&1; }

# Generates a random secret: hexadecimal only, safe inside URLs.
secret () { openssl rand -hex 24; }

# Path of a tool: the project's pinned copy in .tools/bin/, else the system one.
#
# @param string $1 Tool name
# @return 1 if the tool is not found
tool () {
  if [ -x ".tools/bin/$1.exe" ]; then
    echo ".tools/bin/$1.exe"
  elif [ -x ".tools/bin/$1" ]; then
    echo ".tools/bin/$1"
  elif command -v "$1" >/dev/null; then
    echo "$1"
  else
    return 1
  fi
}

# Runs a Playwright suite of the devkit (tests/<suite>/) against the instance,
# in the Playwright image: nothing is written to the project folder, but the
# report when a folder is given for it. When the
# reverse proxy runs on this machine, the browser goes straight to Traefik on
# the shared network: Chromium resolves every *.localhost name to itself and
# ignores /etc/hosts, so the address is forced with --host-resolver-rules
# (HOST_RESOLVER_RULES, read by playwright.config.ts). In local, the mkcert
# certificate is not trusted inside the container: HTTPS errors are ignored
# there only. Credentials are passed by name (-e KEY): never printed.
#
# @param string $1 Suite: folder of tests/ (smoke, regression)
# @param string $2 Folder of the project for the report (optional), e.g. .tools/regression
playwright_run () {
  local ip tests args=(-e "BASE_URL=https://$APP_HOST" -e ADMIN_USER -e ADMIN_PASSWORD)
  # Absolute path, as Docker Desktop understands it: works from vendor/ as
  # from a devkit checkout next to the project.
  tests="$(cd "$SCRIPTS/../../tests/$1" && { pwd -W 2>/dev/null || pwd; })"
  ip="$(traefik_ip)"
  if [ -n "${SMOKE_IP:-}" ]; then
    # A given server, whatever the address says (move.yml: the new server,
    # before the address switches to it).
    [[ $SMOKE_IP =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || die "SMOKE_IP invalide : $SMOKE_IP"
    args+=(-e "HOST_RESOLVER_RULES=MAP $APP_HOST $SMOKE_IP")
  elif [ -n "$ip" ]; then
    args+=(--network "$NETWORK" -e "HOST_RESOLVER_RULES=MAP $APP_HOST $ip")
  fi
  if [ "$APP_ENV" = local ]; then
    args+=(-e IGNORE_HTTPS_ERRORS=1)
  fi
  if [ -n "${2:-}" ]; then
    args+=(-e REPORT_DIR=/report -v "$(host_pwd)/$2:/report")
  fi

  run docker run --rm --ipc=host "${args[@]}" \
    -v "$tests:/tests:ro" \
    -v playwright-npm-cache:/root/.npm \
    "$PLAYWRIGHT_IMAGE" bash -c "
      cp -r /tests /tmp/$1 && cd /tmp/$1 \
      && npm install --silent --no-save --no-audit --no-fund @playwright/test@$PLAYWRIGHT_VERSION \
      || exit 1
      npx playwright test; code=\$?
      # The container runs as root: the report must stay readable, and deletable.
      [ ! -d /report ] || chmod -R a+rwX /report
      exit \$code"
}
