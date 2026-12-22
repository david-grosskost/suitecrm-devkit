#!/usr/bin/env bash
# Builds an extension's Angular module, inside the Node.js container of
# make front@build (build.sh): SuiteCRM's sources in /suitecrm (a Docker
# volume, cloned once), their dependencies and SuiteCRM's own Angular library
# (built once), then the module from /project/app, copied to /project/public.
# The sources are always at the same path: the build is then the same on
# every machine (the minified code depends on it).
#
# @usage NAME=<Name> VERSION=<suitecrm-version> HOST_UID=<uid> HOST_GID=<gid> build-in-node.sh
set -euo pipefail

src=/suitecrm/source

if [ ! -f "$src/package.json" ]; then
  echo "  Sources de SuiteCRM $VERSION (une fois)..."
  rm -rf "$src"
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "v$VERSION" \
    https://github.com/SuiteCRM/SuiteCRM-Core.git "$src"
fi
cd "$src"

# Stops with code 65 when the dependencies kept in the volume are damaged: a
# package yarn installed (its own list, .yarn-state.yml) has no readable
# package.json any more. build.sh then says how to create the volume again.
check_dependencies () {
  # Single quotes: JavaScript, nothing for the shell to expand.
  # shellcheck disable=SC2016
  node -e '
    const fs = require("fs");
    const state = fs.readFileSync("node_modules/.yarn-state.yml", "utf8");
    const dirs = [...state.matchAll(/^ {4}- "(node_modules\/[^"]+)"$/gm)].map((match) => match[1]);
    const damaged = dirs.filter((dir) => {
      try { JSON.parse(fs.readFileSync(`${dir}/package.json`, "utf8")); return false; } catch { return true; }
    });
    if (dirs.length === 0) damaged.push("node_modules/.yarn-state.yml");
    if (damaged.length > 0) {
      console.error(`  Dépendances abîmées (${damaged.length}) : ${damaged.slice(0, 5).join(", ")}`);
      process.exit(1);
    }' || exit 65
}

# A step failed: its log, then code 65 if Node.js could not load its own
# tools (files missing or unreadable inside a package). The errors of the
# module itself (TS2307 "Cannot find module" of TypeScript) are not that.
#
# @param string $1 Log of the step
failed () {
  cat "$1"
  if grep -qE "MODULE_NOT_FOUND|command not found: ng|node_modules state file|YN0018|EIO: |Unexpected end of JSON input" "$1"; then
    exit 65
  fi
  exit 1
}

echo "  Dépendances (yarn install)..."
corepack yarn install --immutable > yarn-install.log 2>&1 || failed yarn-install.log
check_dependencies
# angular.json: SuiteCRM's, merged with those of extensions/*/app/.
corepack yarn merge-angular-json > /dev/null
if [ ! -f dist/core/package.json ]; then
  echo "  Bibliothèque core de SuiteCRM (une fois)..."
  corepack yarn build:core > build-core.log 2>&1 || failed build-core.log
fi

rm -rf "extensions/$NAME"
mkdir -p "extensions/$NAME"
cp -r /project/app "extensions/$NAME/app"
corepack yarn merge-angular-json > /dev/null

echo "  Module $NAME..."
corepack yarn build:extension "$NAME" > build.log 2>&1 || failed build.log
rm -rf /project/public
cp -r "extensions/$NAME/public" /project/public
# Built as root (the volume's owner): the module goes back to the user.
chown -R "$HOST_UID:$HOST_GID" /project/public
