# support: a copy of a client's production in the local instance, to
# reproduce a problem (docs/support.md). The copy comes from the project's
# « Copie pour le support » workflow, encrypted for this computer only.

SUPPORT_SCRIPTS := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))/scripts

# The copy downloaded from GitHub: make support@import FILE=~/Downloads/support-….zip
FILE ?=
export FILE

.PHONY: support@key support@import support@clean

support@key:
	@$(SUPPORT_SCRIPTS)/support/key.sh

support@import:
	@$(SUPPORT_SCRIPTS)/support/import.sh

support@clean:
	@$(SUPPORT_SCRIPTS)/support/clean.sh
