# SPDX-License-Identifier: GPL-2.0-only
KDIR ?= /lib/modules/$(shell uname -r)/build
KDIRS ?= $(wildcard /lib/modules/*/build)
KBUILD = $(MAKE) -C "$(KDIR)" M="$(CURDIR)"

.PHONY: all modules install clean check
all: modules

modules:
	$(KBUILD) modules

install: modules
	$(KBUILD) modules_install

clean:
	$(KBUILD) clean

# Build from fresh sources for each kernel without installing or loading anything.
check:
	@set -eu; \
	test -n "$(strip $(KDIRS))" || { echo "No kernel build trees found. Set KDIRS." >&2; exit 1; }; \
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	status=0; \
	for dir in $(abspath $(KDIRS)); do \
		build=$$(mktemp -d "$$tmp/build.XXXXXX"); \
		cp Kbuild Makefile mechrevo-mode-key.c "$$build/"; \
		if $(MAKE) -C "$$build" KDIR="$$dir" modules && test -s "$$build/mechrevo-mode-key.ko"; then \
			echo "PASS $$dir"; \
		else \
			echo "FAIL $$dir" >&2; status=1; \
		fi; \
	done; exit "$$status"
