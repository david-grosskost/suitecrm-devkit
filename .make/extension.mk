# extension: SuiteCRM extensions (projects with an extension.json), see the
# architecture decisions, "Format des extensions".

EXTENSION_SCRIPTS := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))/scripts

.PHONY: extension@install-check extension@validate

# Installs the extension in the published image of suitecrm-core and opens pages.
extension@install-check:
	@$(EXTENSION_SCRIPTS)/extension/install-check.sh

extension@validate:
	@$(EXTENSION_SCRIPTS)/extension/validate.sh
