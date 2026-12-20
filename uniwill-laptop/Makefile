# SPDX-License-Identifier: GPL-2.0-only
KVER ?= $(or $(strip $(shell cat "$(KDIR)/include/config/kernel.release" 2>/dev/null)),$(shell uname -r))
KDIR ?= /lib/modules/$(shell uname -r)/build
driver := drivers/platform/x86/uniwill
KSRC ?= $(firstword $(foreach dir,$(dir $(patsubst %/,%,$(KDIR)))source $(KDIR) /usr/src/linux-$(KVER),$(if $(wildcard $(dir)/$(driver)/uniwill-acpi.c),$(dir))))
KBUILD = $(MAKE) -C "$(KDIR)" M="$(CURDIR)/build" CONFIG_UNIWILL_LAPTOP=m

.PHONY: modules install clean
modules:
	@test -f "$(KSRC)/$(driver)/uniwill-acpi.c" || { echo "Missing Uniwill sources for $(KVER). Set KSRC to the matching Linux source tree." >&2; exit 1; }
	@if grep -qs '^CONFIG_UNIWILL_LAPTOP=y' "$(KDIR)/.config"; then echo "Uniwill is built into this kernel. Cannot replace it with a module." >&2; exit 1; fi
	rm -rf build
	mkdir build
	cd "$(KSRC)/$(driver)" && cp Makefile *.c *.h "$(CURDIR)/build/"
	@if ! grep -q 'JIAOLONG Series-X6xR55xK' build/uniwill-acpi.c; then patch --batch --forward -d build -p1 < jiaolong.patch; fi
	$(KBUILD) modules
	test -s build/uniwill-laptop.ko

install:
	$(KBUILD) INSTALL_MOD_DIR=updates modules_install

clean:
	rm -rf build
