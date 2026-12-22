#!/usr/bin/env bash
# Regression test of a local instance, with every extension it has installed:
# a Quick Repair first (as after any change of extension), then Playwright
# goes through the main screens as the administrator and fails on a
# JavaScript error, a server error (HTTP 5xx), a PHP error shown in the page
# or a raw label key (LBL_…, LNK_…). The tests are the devkit's
# tests/regression/, shared by every SuiteCRM project.
#
# The report is in .tools/regression/: resume.md (one line per screen), and
# for a failed screen, its screenshot and its Playwright trace (essais/).
#
# Local only (and the CI, which runs a local instance): the test opens
# creation forms, saves an account and a lead (deleted at the end), and needs
# the administrator's password.
#
# @usage make test@regression
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env test@regression
require_app_env test@regression local
[ -n "${APP_HOST:-}" ] \
  || die "test@regression : APP_HOST inconnu — lancer « make app@install »"
[ -n "${ADMIN_PASSWORD:-}" ] && [ "$ADMIN_PASSWORD" != change-me ] \
  || die "test@regression : ADMIN_PASSWORD absent de .env.local"

"$SCRIPTS/app/repair.sh"
report=.tools/regression
rm -rf "$report"
mkdir -p "$report"
playwright_run regression "$report" || {
  info "Résumé : $report/resume.md ; captures et traces : $report/essais/"
  info "Une trace s'ouvre par glisser-déposer sur https://trace.playwright.dev"
  exit 1
}
