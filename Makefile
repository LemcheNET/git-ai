# git-ai — LLM commit messages (`git ai`), local by default.
#
#   make install [MODEL=<tag>]   copy git-ai-commit to $(PREFIX), set alias.ai (and ai.model)
#   make check [PROFILE=<name>]  script current, alias set, then `git-ai-commit --check`
#   make uninstall               remove the script, alias.ai, [ai] and every [ai "profile"]
#   make test                    the offline tests, then shellcheck
#   make deb                     build dist/git-ai_<VERSION>_all.deb with nfpm (packaging/nfpm.yaml)
#
# Needs only git, bash, curl, jq and perl. Nothing outside this repository.

SHELL  := /bin/bash
PREFIX ?= $(HOME)/.local/bin
BIN    := $(PREFIX)/git-ai-commit
# The alias keeps $HOME for git's shell to expand, unless PREFIX is somewhere else.
ALIAS  := $(if $(filter $(HOME)/.local/bin,$(PREFIX)),$$HOME/.local/bin/git-ai-commit,$(BIN))

.PHONY: help install check uninstall test deb
.DEFAULT_GOAL := help

help:
	@sed -n '3,7s/^#   //p' Makefile

install:
	@for b in git curl jq perl; do command -v $$b >/dev/null || { echo "missing dependency: $$b"; exit 1; }; done
	@# mkdir + install, not install -D: macOS's BSD install has no -D
	mkdir -p $(PREFIX)
	install -m 0755 git-ai-commit $(BIN)
	git config --global alias.ai '!"$(ALIAS)"'
	$(if $(MODEL),git config --global ai.model '$(MODEL)')
	@echo "installed: git ai. Next: git ai --check$(if $(MODEL),, (set a model first: make install MODEL=<tag>, or git config --global ai.model <tag>))"

check:
	@ok=1; \
	cmp -s git-ai-commit $(BIN) && echo "ok   script installed and current" || { echo "FAIL $(BIN) missing or differs from this checkout (make install)"; ok=0; }; \
	[[ "$$(git config --global --get alias.ai)" == *git-ai-commit* ]] && echo "ok   alias.ai" || { echo "FAIL alias.ai not set (make install)"; ok=0; }; \
	[[ -x $(BIN) ]] && { $(BIN) --check $(if $(PROFILE),-P $(PROFILE)) 2>&1 || ok=0; }; \
	(( ok ))

uninstall:
	rm -f $(BIN)
	-git config --global --unset alias.ai
	-git config --global --remove-section ai
	-for p in $$(git config --global --name-only --get-regexp '^ai\.[^.]+\.' | cut -d. -f2 | sort -u); do \
	  git config --global --remove-section "ai.$$p"; done

test:
	bash test/test-git-ai-commit.sh
	@if command -v shellcheck >/dev/null; then shellcheck -S warning git-ai-commit test/*.sh && echo "shellcheck clean"; \
	 else echo "shellcheck not installed: sudo apt install shellcheck"; fi

deb:
	@command -v nfpm >/dev/null || { echo "nfpm not installed: go install github.com/goreleaser/nfpm/v2/cmd/nfpm@latest"; exit 1; }
	mkdir -p dist
	VERSION=$$(cat VERSION) nfpm package --config packaging/nfpm.yaml --packager deb --target dist/
