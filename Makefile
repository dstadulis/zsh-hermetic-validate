# SPDX-License-Identifier: MIT

ZSH ?= zsh
ifeq ($(shell test -d "$(ZSH)" && printf dir),dir)
override ZSH := zsh
endif

CORE_ZSH_FILES := \
	lib/hermetic_pty.zsh \
	zsh-hermetic-validate.plugin.zsh \
	install.sh \
	uninstall.sh \
	bin/hv-bundle \
	bin/hv-closure-comment \
	bin/hv-diff \
	completions/_hv-bundle \
	completions/_hv-closure-comment \
	completions/_hv-diff \
	tests/run_tests.zsh

ZCOMPILE_FILES := \
	lib/hermetic_pty.zsh \
	zsh-hermetic-validate.plugin.zsh \
	bin/hv-bundle \
	bin/hv-closure-comment \
	bin/hv-diff \
	completions/_hv-bundle \
	completions/_hv-closure-comment \
	completions/_hv-diff

CORE_EXEC_FILES := \
	install.sh \
	uninstall.sh \
	bin/hv-bundle \
	bin/hv-closure-comment \
	bin/hv-diff \
	tests/run_tests.zsh

ISSUE_1579_SRC := validations/antigravity-cli-1579/validate_issue_1579.src.zsh
ISSUE_1579_BIN := validations/antigravity-cli-1579/validate_issue_1579.zsh

.PHONY: all lint test zcompile clean lean check bundle validate-1579 diff-1579 install uninstall

all: test

lint:
	@python3 -B -c 'import os, sys; entries = set(os.listdir(".")); shadows = sorted(entries & {"GNUmakefile", "makefile"}); sys.exit("ERROR: shadow makefile(s) present: " + ", ".join(shadows) if shadows else 0)'
	@for f in $(CORE_ZSH_FILES); do \
		env -i PATH="$$PATH" $(ZSH) -f -o no_bg_nice -n "$$f" || exit 1; \
	done
	@for f in $(CORE_EXEC_FILES); do \
		test -x "$$f" || { printf 'ERROR: missing +x permission on %s\n' "$$f" >&2; exit 1; }; \
	done
	@if [ -d validations ] || [ -e "$(ISSUE_1579_SRC)" ] || [ -e "$(ISSUE_1579_BIN)" ]; then \
		for f in "$(ISSUE_1579_SRC)" "$(ISSUE_1579_BIN)"; do \
			env -i PATH="$$PATH" $(ZSH) -f -o no_bg_nice -n "$$f" || exit 1; \
			test -x "$$f" || { printf 'ERROR: missing +x permission on %s\n' "$$f" >&2; exit 1; }; \
		done; \
		env -i PATH="$$PATH" $(ZSH) -f bin/hv-bundle --check -o "$(ISSUE_1579_BIN)" "$(ISSUE_1579_SRC)"; \
	fi
	@if [ -f lean-toolchain ] && [ -f lean/lean-toolchain ]; then \
		cmp -s lean-toolchain lean/lean-toolchain || { printf 'ERROR: lean-toolchain and lean/lean-toolchain differ\n' >&2; exit 1; }; \
	fi

test: lint
	env -i PATH="$$PATH" $(ZSH) -f tests/run_tests.zsh

zcompile:
	@for f in $(ZCOMPILE_FILES); do \
		dir="$$(dirname "$$f")"; \
		test -w "$$dir" || { printf 'ERROR: directory not writable for zcompile: %s\n' "$$dir" >&2; exit 1; }; \
		env -i PATH="$$PATH" $(ZSH) -f -c 'zcompile -U -R -- "$$1"' zsh "$$f" || exit 1; \
		test -s "$$f.zwc" || { printf 'ERROR: expected compiled wordcode %s.zwc\n' "$$f" >&2; exit 1; }; \
	done

clean:
	find . -path './.git' -prune -o \( -name '*.zwc' -o -name '*.zwc.old' -o -name '.zcompdump*' \) -exec rm -f -- {} +
	rm -rf -- lean/.lake/build

lean:
	cd lean && lake build && lake exe hermetic-validate-verify

check:
	$(MAKE) ZSH="$(ZSH)" lint
	$(MAKE) ZSH="$(ZSH)" test
	$(MAKE) ZSH="$(ZSH)" zcompile
	$(MAKE) ZSH="$(ZSH)" clean
	@if [ -f lean/lakefile.toml ]; then $(MAKE) ZSH="$(ZSH)" lean; fi

bundle:
	env -i PATH="$$PATH" $(ZSH) -f bin/hv-bundle -o "$(ISSUE_1579_BIN)" "$(ISSUE_1579_SRC)"

validate-1579:
	env -i PATH="$$PATH" HV_PRESERVED_ORIG_HOME="$${HV_PRESERVED_ORIG_HOME:-$$HOME}" $(ZSH) -f "$(ISSUE_1579_BIN)"

diff-1579:
	@bin_a="$${BIN_A:-}"; bin_b="$${BIN_B:-}"; \
	if [ -z "$$bin_a" ]; then bin_a="agy-a=$$(command -v agy 2>/dev/null || printf '/opt/homebrew/bin/agy')"; fi; \
	if [ -z "$$bin_b" ]; then bin_b="agy-b=$$(command -v agy 2>/dev/null || printf '/opt/homebrew/bin/agy')"; fi; \
	env -i PATH="$$PATH" HV_PRESERVED_ORIG_HOME="$${HV_PRESERVED_ORIG_HOME:-$$HOME}" $(ZSH) -f bin/hv-diff \
		--issue "#1579" \
		-a "$$bin_a" \
		-b "$$bin_b" \
		"$(ISSUE_1579_SRC)"

install:
	./install.sh

uninstall:
	./uninstall.sh
