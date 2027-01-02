## chimera-install
##
## check        -- static checks on every script + behavioural tests (key pinning,
##                 autologin/FDE gating, trap exit codes)
## site         -- render the VitePress site into build/site
## smoke        -- boots a throwaway VM and runs the installer with -c
## e2e          -- full install in a VM with $(ANSWERS)
## e2e-sb       -- the same with Secure Boot in setup mode (OWMF secboot)
## clean        -- drop the temp workspaces

PYTHON ?= python3
ANSWERS ?= examples/answers-desktop.txt
# same default as tools/qemu-test.py (CHIMERA_TEST_DIR wins there)
TESTDIR ?= $(HOME)/VMs/chimera-test

.PHONY: installer check smoke e2e e2e-sb site clean

installer:
	@sh tools/build-installer.sh

check:
	@sh tools/build-installer.sh --check
	@sh tools/check.sh
	@sh tests/test-installer.sh

smoke:
	$(PYTHON) tools/qemu-test.py --answers $(ANSWERS) --check-only --name chimera-smoke --keep

e2e:
	$(PYTHON) tools/qemu-test.py --answers $(ANSWERS) --phase2 --name chimera-e2e --keep

e2e-sb:
	$(PYTHON) tools/qemu-test.py --answers $(ANSWERS) --phase2 --sb --name chimera-e2e-sb --keep

site:
	$(PYTHON) tools/gen-packages.py
	npm run build

clean:
	rm -rf $(TESTDIR)/chimera-test-* build/site
