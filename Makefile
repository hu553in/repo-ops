.DEFAULT_GOAL := check

SHELL := /bin/bash -euo pipefail

SHELL_FILES := $(wildcard scripts/*.sh .github/actions/*/*.sh)

.PHONY: lint
lint:
	bun fmt --check
	bun lint --max-warnings 0
	shfmt -d $(SHELL_FILES)
	shellcheck $(SHELL_FILES)

.PHONY: lint-fix
lint-fix:
	bun lint --max-warnings 0 --fix
	bun fmt
	shfmt -w $(SHELL_FILES)

.PHONY: check-config
check-config:
	scripts/common-repos-metadata.sh --validate-only

.PHONY: check-actions
check-actions:
	printf '%s\0' .github/actions/*/action.yml | xargs -0 -n 1 bunx --minimum-release-age 3d --package @action-validator/cli action-validator

.PHONY: check-vulns
check-vulns:
	cd .github/actions/release-notes && bun audit --prod --audit-level=high

.PHONY: check-static
check-static: lint check-config
	lefthook validate
	actionlint

.PHONY: check-static-fix
check-static-fix: lint-fix
	$(MAKE) check-static

.PHONY: check
check: check-static check-actions check-vulns

.PHONY: check-fix
check-fix: lint-fix
	$(MAKE) check
