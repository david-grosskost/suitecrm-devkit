# client: a client repository, created from suitecrm-client-template.

CLIENT_SCRIPTS := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))/scripts

# Name of the client, as in its demo: make client@init CLIENT="LudoGeek"
# What it does, in a few words (README): ABOUT="boutique de jeux de société"
CLIENT ?=
ABOUT ?=
export CLIENT ABOUT

.PHONY: client@init

client@init:
	@$(CLIENT_SCRIPTS)/client/init.sh
