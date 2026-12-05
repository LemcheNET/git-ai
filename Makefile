# git-ai — LLM commit messages (`git ai`), local by default.
#
#   make install     converge roles/git_ai (= make -C ../quantum git-ai)
#   make check       verify script and alias, then `git-ai-commit --check`: provider
#                    reachable and model listed. PROFILE=name checks [ai "name"]
#   make uninstall   remove the script, alias.ai, [ai] and every [ai "profile"]
#
# Install has ONE implementation: the Ansible role in the quantum repo. It installs
# the git-ai version pinned in $(QUANTUM)/roles/sources/defaults/main.yml, NOT
# this checkout: tag a release and bump that pin to ship a change. Defaults
# (model, num_ctx, alias.cm handling) live in $(QUANTUM)/roles/git_ai/defaults/
# main.yml; override them in $(QUANTUM)/inventory/host_vars/quantum.yml, not here.
# Run install from the main quantum checkout, not a worktree on another branch.

SHELL    := /bin/bash
PREFIX   ?= $(HOME)/.local/bin
BIN      := $(PREFIX)/git-ai-commit
QUANTUM  ?= ../quantum

.PHONY: install check uninstall
.DEFAULT_GOAL := install

install:
	@[[ -f $(QUANTUM)/playbooks/apps.yml ]] || { echo "no quantum checkout at $(QUANTUM) (set QUANTUM=<path>)"; exit 1; }
	$(MAKE) -C $(QUANTUM) git-ai

check:
	@ok=1; \
	cmp -s git-ai-commit $(BIN) && echo "ok   script installed and current" || { echo "FAIL $(BIN) missing or differs from src (make install)"; ok=0; }; \
	[[ "$$(git config --global --get alias.ai)" == *git-ai-commit* ]] && echo "ok   alias.ai" || { echo "FAIL alias.ai not set"; ok=0; }; \
	[[ -x $(BIN) ]] && { $(BIN) --check $(if $(PROFILE),-P $(PROFILE)) 2>&1 || ok=0; }; \
	cm=$$(git config --global --get alias.cm || true); \
	[[ "$$cm" == *copilot* && "$$cm" != *git-ai-commit* ]] && echo "WARN alias.cm sends staged diffs to GitHub Copilot (cloud egress, invariant 1)"; \
	(( ok ))

uninstall:
	rm -f $(BIN)
	-git config --global --unset alias.ai
	-git config --global --remove-section ai
	-for p in $$(git config --global --name-only --get-regexp '^ai\.[^.]+\.' | cut -d. -f2 | sort -u); do \
	  git config --global --remove-section "ai.$$p"; done
