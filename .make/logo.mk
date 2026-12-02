# logo: the logo of the running instance, as Administration → Paramètres
# système sets it, through the image of suitecrm-core (scripts/logo.php).

LOGO_SCRIPTS := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))/scripts

# make logo@set FILE=/c/Users/David/Pictures/logo.png (FILE: exported by db.mk)

.PHONY: logo@set

logo@set:
	@$(LOGO_SCRIPTS)/logo/set.sh
