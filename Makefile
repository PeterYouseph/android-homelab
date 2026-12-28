.PHONY: help setup validate status backup open release

SHELL := /usr/bin/env bash

help:
	@echo "android-homelab - Available targets:"
	@echo "  make setup                  Run interactive remote deploy wizard (scripts/setup-node.sh)"
	@echo "  make open                   Open Homelab Central web dashboard in browser"
	@echo "  make status                 Run live SSH health & thermal audit"
	@echo "  make backup                 Run incremental rsync config backup"
	@echo "  make validate               Validate Bash/Python syntax, links, and secret hygiene"
	@echo "  make release VERSION=x.y.z  Bump VERSION, CHANGELOG.md, commit, and tag vX.Y.Z"

setup:
	./scripts/setup-node.sh

open:
	./scripts/cli/homelab.sh open

status:
	./scripts/cli/homelab.sh status

backup:
	./scripts/cli/homelab.sh backup

validate:
	./scripts/validate.sh

release:
	@if [ -z "$(VERSION)" ]; then \
		echo "Usage: make release VERSION=x.y.z" >&2; \
		exit 1; \
	fi
	./scripts/release.sh "$(VERSION)"
