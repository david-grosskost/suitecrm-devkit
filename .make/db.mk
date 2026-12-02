# db: the database of the instance: dumps on this machine, and the demo data
# of the image (database/seeders/ of suitecrm-core, and of its extensions).

DB_DUMP_SCRIPTS := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))/scripts

# Label added to the dump name: make db@dump NAME=before-import
# Dump to restore (default: the latest): make db@restore FILE=.tools/dumps/...
NAME ?=
FILE ?=
# Seeders to run (with their dependencies): make db@seed SEEDERS="core/contacts"
# Generated volume on top: make db@seed SEEDERS="core/volume" COUNT=200
SEEDERS ?=
COUNT ?=
export NAME FILE SEEDERS COUNT

.PHONY: db@dump db@restore db@seed db@unseed

db@dump:
	@$(DB_DUMP_SCRIPTS)/db/dump.sh

db@restore:
	@$(DB_DUMP_SCRIPTS)/db/restore.sh

db@seed:
	@$(DB_DUMP_SCRIPTS)/db/seed.sh

# Removes the demo data, and only it (what db@seed created).
db@unseed:
	@$(DB_DUMP_SCRIPTS)/db/unseed.sh
