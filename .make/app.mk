# app: SuiteCRM stack lifecycle.

APP_SCRIPTS := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))/scripts

# Defaults to .env.local, then local. Override: make app@start APP_ENV=demo
APP_ENV ?=

# Service followed by app@logs: make app@logs SERVICE=db
SERVICE ?= app
# make app@install DATA=prod: the local instance with a copy of the client's
# production (« Copie pour le support » workflow of the project).
# make app@install DATA=demo DEMO=atelier-martin, in the core: with a copy of
# that demo (« Copie d'une démo pour le support »); DEMO_HOST and DEMO_HOST_KEY,
# its server when it is not the environment demo's (given by the suite-manager).
DATA ?=
DEMO ?=
DEMO_HOST ?=
DEMO_HOST_KEY ?=
export APP_ENV SERVICE DATA DEMO DEMO_HOST DEMO_HOST_KEY

.PHONY: app@check app@install app@start app@stop app@restart app@status app@logs app@update app@repair app@config app@uninstall

app@check:
	@$(APP_SCRIPTS)/app/check.sh

app@install:
	@$(APP_SCRIPTS)/app/install.sh

app@start:
	@$(APP_SCRIPTS)/app/start.sh

app@stop:
	@$(APP_SCRIPTS)/app/stop.sh

app@restart:
	@$(APP_SCRIPTS)/app/restart.sh

app@status:
	@$(APP_SCRIPTS)/app/status.sh

app@logs:
	@$(APP_SCRIPTS)/app/logs.sh

app@update:
	@$(APP_SCRIPTS)/app/update.sh

app@repair:
	@$(APP_SCRIPTS)/app/repair.sh

app@config:
	@$(APP_SCRIPTS)/app/config.sh

app@uninstall:
	@$(APP_SCRIPTS)/app/uninstall.sh
