#!/usr/bin/env bash
# Removes the demo data from the running instance, and only it: the records
# make db@seed created (register seed_records, database/README.md). What was
# typed by hand stays. Before the passage of a demo to production.
#
# @usage make db@unseed
set -euo pipefail
. "$(dirname "$0")/../lib.sh"

load_env db@unseed
container="${APP_SLUG:?APP_SLUG manquant dans .env}-app"
docker inspect "$container" >/dev/null 2>&1 \
  || die "db@unseed : conteneur $container absent — lancer « make app@start »"

run docker exec -u www-data "$container" php /usr/local/share/suitecrm/database/seeders/unseed.php
