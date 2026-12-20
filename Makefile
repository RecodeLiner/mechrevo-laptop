# SPDX-License-Identifier: GPL-2.0-only
KDIR ?= /lib/modules/$(shell uname -r)/build
KDIRS ?= $(wildcard /lib/modules/*/build)
KBUILD = $(MAKE) -C "$(KDIR)" M="$(CURDIR)"
WITH_UNIWILL ?= 0
export KDIR

.PHONY: all modules install clean check
all: modules

modules:
	$(KBUILD) modules
ifeq ($(WITH_UNIWILL),1)
	$(MAKE) -C uniwill-laptop modules
endif

install: modules
	$(KBUILD) modules_install
ifeq ($(WITH_UNIWILL),1)
	$(MAKE) -C uniwill-laptop install
endif

clean:
	$(KBUILD) clean
	@test ! -f uniwill-laptop/Makefile || $(MAKE) -C uniwill-laptop clean

# Build from fresh sources for each kernel without installing or loading anything.
check:
	@set -eu; \
	test -n "$(strip $(KDIRS))" || { echo "No kernel build trees found. Set KDIRS." >&2; exit 1; }; \
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	status=0; \
	for dir in $(abspath $(KDIRS)); do \
		build=$$(mktemp -d "$$tmp/build.XXXXXX"); \
		cp Kbuild Makefile mechrevo-mode-key.c "$$build/"; \
		if test "$(WITH_UNIWILL)" = 1; then mkdir "$$build/uniwill-laptop"; cp uniwill-laptop/Makefile uniwill-laptop/jiaolong.patch "$$build/uniwill-laptop/"; fi; \
		if $(MAKE) -C "$$build" KDIR="$$dir" modules && test -s "$$build/mechrevo-mode-key.ko"; then \
			echo "PASS $$dir"; \
		else \
			echo "FAIL $$dir" >&2; status=1; \
		fi; \
	done; exit "$$status"

# Optional desktop integration. No service is enabled or started at install time.
PREFIX ?= /usr/local
SYSCONFDIR ?= /etc
.PHONY: install-integration install-dkms-source
install-integration:
	install -Dm644 integration/90-mechrevo.hwdb "$(DESTDIR)$(SYSCONFDIR)/udev/hwdb.d/90-mechrevo.hwdb"
	install -Dm644 integration/90-mechrevo.rules "$(DESTDIR)$(SYSCONFDIR)/udev/rules.d/90-mechrevo.rules"
	install -Dm644 integration/mechrevo-profile@.service "$(DESTDIR)$(SYSCONFDIR)/systemd/system/mechrevo-profile@.service"
	install -Dm755 integration/mechrevo-keyboard-color "$(DESTDIR)$(PREFIX)/bin/mechrevo-keyboard-color"

install-dkms-source:
	install -Dm644 -t "$(DESTDIR)/usr/src/mechrevo-mode-key-0.1.0" Kbuild Makefile dkms.conf mechrevo-mode-key.c LICENSE
ifeq ($(WITH_UNIWILL),1)
	install -Dm644 -t "$(DESTDIR)/usr/src/mechrevo-uniwill-0.1.0" uniwill-laptop/Makefile uniwill-laptop/dkms.conf uniwill-laptop/jiaolong.patch LICENSE
endif
