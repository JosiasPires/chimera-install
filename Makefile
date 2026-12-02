## chimera-install
##
## check        -- static checks on every script (sh -n, mksh -n, shellcheck)
## smoke        -- boots a throwaway VM and runs the installer with -c
## e2e          -- full install in a VM with local-test/answers-2f.txt
## e2e-sb       -- the same with Secure Boot in setup mode (OWMF secboot)
## clean        -- drop the temp workspaces

PYTHON ?= python3
ANSWERS ?= local-test/answers-2f.txt
# same default as tools/qemu-test.py (CHIMERA_TEST_DIR wins there)
TESTDIR ?= $(HOME)/VMs/chimera-test

.PHONY: check smoke e2e e2e-sb clean

check:
	@sh tools/check.sh

smoke:
	$(PYTHON) tools/qemu-test.py --answers $(ANSWERS) --check-only --name chimera-smoke --keep

e2e:
	$(PYTHON) tools/qemu-test.py --answers $(ANSWERS) --phase2 --name chimera-e2e --keep

e2e-sb:
	$(PYTHON) tools/qemu-test.py --answers $(ANSWERS) --phase2 --sb --name chimera-e2e-sb --keep

clean:
	rm -rf $(TESTDIR)/chimera-test-*
