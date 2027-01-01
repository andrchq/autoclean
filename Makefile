SHELL := /bin/bash
PREFIX ?= $(if $(filter 0,$(shell id -u)),/usr/local,$(HOME)/.local)
export PREFIX
SHELLFILES := autoclean cleanup-server.sh install.sh uninstall.sh $(wildcard lib/*.sh scripts/*.sh tests/*.sh) completions/autoclean.bash
BATSFILES := $(wildcard tests/*.bats)
FORMAT := shfmt -i 2 -ci -bn

.PHONY: all lint fmt test check install uninstall dist verify
all: check

lint:
	@for file in $(SHELLFILES); do bash -n "$$file" || exit 1; done
	shellcheck -x --enable=check-sourced autoclean cleanup-server.sh install.sh uninstall.sh scripts/*.sh tests/*.sh completions/autoclean.bash $(BATSFILES)
	$(FORMAT) -d $(SHELLFILES) $(BATSFILES)
	python3 -IB -c 'from pathlib import Path; [compile(f.read_bytes(), str(f), "exec") for d in ("lib", "tests") for f in Path(d).glob("*.py")]'

fmt:
	$(FORMAT) -w $(SHELLFILES) $(BATSFILES)

test:
	bats --tap $(BATSFILES)
	python3 -IB tests/test_filesystem.py
	python3 -IB tests/terminal.py

check: lint test

install:
	./install.sh --prefix "$$PREFIX"

uninstall:
	./uninstall.sh --prefix "$$PREFIX"

dist:
	./scripts/dist.sh

verify:
	cd dist && sha256sum --strict --check SHA256SUMS
