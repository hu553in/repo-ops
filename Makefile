.DEFAULT_GOAL := check

SHELL := /bin/bash -euo pipefail

.PHONY: lint
lint:
	bun fmt --check
	bun lint --max-warnings 0
	shfmt -d .
	shfmt -f=0 . | xargs -0 -r shellcheck --

.PHONY: lint-fix
lint-fix:
	bun lint --max-warnings 0 --fix
	bun fmt
	shfmt -w .

.PHONY: check-config
check-config:
	scripts/common-repos-metadata.sh --validate-only

.PHONY: check-actions
check-actions:
	action-validator .github/actions/*/action.yml

.PHONY: check-static
check-static: lint check-config
	lefthook validate
	actionlint

.PHONY: check-static-fix
check-static-fix: lint-fix
	$(MAKE) check-static

.PHONY: check
check: check-static check-actions
	node --test

.PHONY: check-fix
check-fix: lint-fix
	$(MAKE) check
