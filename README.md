# `zsh-hermetic-validate` — Formally Verified Hermetic PTY CLI/TUI Validation Toolkit

Pure `zsh -f` (`zsh/zpty`, `zsh/zselect`, `zsh/parameter`, `zsh/datetime`, `zsh/system`) library, CLI toolchain, Zsh plugin, and **Lean 4 formally verified** specification ([`lean/`](lean/), zero `sorry` or custom `axiom`s) for **hermetic, refutation-hardened interactive CLI/TUI validation** with zero Python, Expect, tmux, or external test-runner runtime dependencies.

Built for **hermetically reporting new issues (`hv-issue-report`)**, differentially comparing baselines against subjects or candidate builds (`hv-diff`), and predicating issue closure (`hv-closure-comment`) across interactive CLI/TUI apps (including Go / Charmbracelet Bubble Tea, Lipgloss, `termenv`, and Kitty-protocol TUIs) as well as sourced Zsh plugins and shell functions—inside a sealed `0700` workspace without touching the host's `$HOME`, dotfiles, Keychain, secret buses, or running processes.

```mermaid
flowchart LR
    A["Modular Script (*.src.zsh)"] --> B["hv-bundle (--check)"]
    B --> C["Standalone zsh -f Script"]
    C --> D["env -i Sealed 0700 Session / zpty"]
    D --> E["hv-issue-report / hv-diff / hv-closure-comment + .cast"]
```

---

## System Requirements

| Requirement | Minimum Supported Version | Notes |
| :--- | :--- | :--- |
| **Zsh** | `>= 5.8` (`5.9` recommended) | Uses standard built-in modules `zsh/zpty`, `zsh/zselect`, `zsh/parameter`, `zsh/datetime`, `zsh/system` |
| **Operating System** | macOS `12+` (Monterey+) or Linux | Tested on macOS (`arm64` / `x86_64`) and Linux (`Ubuntu 22.04+`, `Debian 12+`, `Fedora`, `NixOS`) with BSD/GNU `stat` and `shasum` / `sha256sum` |
| **Lean 4** *(optional)* | `leanprover/lean4:v4.36.0` | Required only to rebuild the [`lean/`](lean/) formal proof suite (`make lean`) via [`elan`](https://github.com/leanprover/elan) |

---

## Core Capabilities (v0.2.0)

1. **Self-Bootstrapping Clean-Room & Deep Recursive Tree Seal ([`lib/hermetic_pty.zsh`](lib/hermetic_pty.zsh))**:
   - **`hv_ensure_clean_env "$@"`**: Optional top-of-script `exec env -i ... zsh -f` bootstrapper that strips ambient process state while preserving `HV_PRESERVED_ORIG_HOME` so watched host paths remain sealed across re-exec.
   - **Expanded Parameter Scrubbing (`hv_scrub_env`)**: Scrubs 40+ ambient vendor/auth (`ANTIGRAVITY_*`, `AGY_*`, `GEMINI_*`, `GOOGLE_*`, `CLAUDE_*`, `ANTHROPIC_*`, `OPENAI_*`), proxy/TLS (`HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY`, `SSL_CERT_*`, `CURL_CA_BUNDLE`, `NODE_EXTRA_CA_CERTS`), loader/runtime (`DYLD_*`, `LD_*`, `PYTHONPATH`, `NODE_OPTIONS`, `GODEBUG`), terminal/IPC/secret-bus (`TMUX*`, `ITERM_*`, `KITTY_*`, `WEZTERM_*`, `GHOSTTY_*`, `SSH_*`, `DBUS_SESSION_BUS_ADDRESS`, `GNOME_KEYRING_*`), and forge (`GIT_*`, `GH_*`, `GITHUB_*`) prefixes under `no_bare_glob_qual` protection.
   - **Deep Recursive Host-Tree Snapshot (`hv_stat_snapshot` & `hv_assert_seal`)**: Walks watched host directories recursively (`**/*(DN)` sorted under `LC_ALL=C`), recording BSD/GNU `stat` metadata (`mtime:ctime:size:mode:ino:path`) **plus** batched `SHA-256` content digests for regular files `<= 1 MiB`—catching nested in-place file mutations even when parent directory `mtime` or coarse 1-second timestamps are unchanged.
2. **Byte-Safe Incremental Terminal Query Responder & Cursor-Aware Normalizer**:
   - **Chunk-Split Invariant Query Scanner (`_hv_scan_queries` in `hv_pty_pump_until`)**: Scans incoming raw PTY bytes under `no_multibyte` with a rolling `_HV_QUERY_TAIL` buffer, answering back-to-back or 1-byte-fragmented queries alongside multi-byte UTF-8 glyphs (`●`, `─`) with exact 1-to-1 replies and zero duplicates:
     - `\e[6n` -> `\e[1;1R` (DSR cursor position) & `\e[5n` -> `\e[0n` (DSR device status)
     - `\e[c` / `\e[0c` -> `\e[?62;22c` (DA1) & `\e[>c` / `\e[>0c` -> `\e[>0;10;1c` (DA2)
     - `\e[?u` -> `\e[?0u` (Kitty keyboard protocol query)
     - `\e]10;?(\a|\e\\)` -> `rgb:ffff/ffff/ffff` & `\e]11;?(\a|\e\\)` -> `rgb:0000/0000/0000` (OSC-10/11 luminance)
   - **Cursor-Aware ANSI Stripping & Screen Replay (`hv_strip_ansi` & `hv_normalize_screen`)**: Expands CSI Cursor Forward `\e[<N>C` into `1..256` spaces (preventing Lipgloss token concatenation and unbounded DoS padding), strips OSC/DCS/PM/APC/CSI/charset escapes, and replays line-clear overwrites (`\r\e[2K`, `\r\e[K`, `\e[G`, `\r`, `\b`).
3. **Asciicast v2 (`.cast`) Recording & `CONTROL_FAIL` Forensics**:
   - **`HV_RECORD_CAST=<file.cast>`**: Pure-Zsh RFC 8259 JSON escaper writing standard asciicast v2 headers and microsecond-timestamped `"o"` (PTY output) / `"i"` (keystroke input) NDJSON events.
   - **Automatic Failure Forensics (`hv_fail_ctrl`)**: Dumps hex/ASCII-escaped tail of the last 512 PTY bytes (`hv_escape_bytes`), last 10 normalized screen lines, and tails of `$HV_SESSION_REAL/*.log` to `stderr`, exports logs + `pty.raw` to `HV_ARTIFACTS_DIR`, and supports `HV_KEEP_ON_FAIL=1` directory inspection while still reaping child process groups.
4. **Standalone Bundler, New-Issue Reporter, Closure Reporter & Differential A/B Validator ([`bin/`](bin/))**:
   - **[`bin/hv-bundle`](bin/hv-bundle)**: Compiles modular `.src.zsh` reproducers/validators that `source` `lib/hermetic_pty.zsh` into 100% self-contained standalone `zsh -f` scripts with `zsh -f -n` verification and `--check` CI drift gating.
   - **[`bin/hv-issue-report`](bin/hv-issue-report)**: Executes a reproducer in clean-room `env -i PATH="$PATH" zsh -f`, enforces the strict new-issue gate (`rc == 1` in single-target mode, or `0 -> 1` via `-a`/`-b` comparative mode — rejecting both false `rc == 0` reports and `CONTROL_FAIL` `rc >= 2`), redacts host `$HOME` to `~` by default (`--redact-home` / `--no-redact-home`), and emits a ready-to-file GitHub New Issue Report embedding the standalone script inside `<details>`.
   - **[`bin/hv-closure-comment`](bin/hv-closure-comment)**: Auto-bundles any `.src.zsh` or standalone validator, executes it in `env -i PATH="$PATH" zsh -f`, rejects `CONTROL_FAIL` (`rc >= 2`), and emits a closure/reproduction GitHub Markdown comment embedding the standalone script inside `<details>`.
   - **[`bin/hv-diff`](bin/hv-diff)**: Runs a bundled script hermetically against Target `A` and Target `B` (supporting both executables via `hv_provenance` and sourced Zsh plugins/functions via `hv_provenance_source`), rejecting `CONTROL_FAIL` (`rc >= 2`). In default `--mode verify`, classifies transitions into `VERIFIED FIX`, `REGRESSION DETECTED`, `CONTINUITY VERIFIED`, or `UNRESOLVED`; in `--mode report`, enforces baseline pass (`0`) vs. subject reproduction (`1`) and emits a comparative GitHub New Issue Report.

---

## Installation & Multi-Manager Setup

[`zsh-hermetic-validate.plugin.zsh`](zsh-hermetic-validate.plugin.zsh) conforms to the [Zsh Plugin Standard](https://wiki.zshell.dev/community/zsh_plugin_standard) (`PMSPEC` `f`/`b` capability checks, `funcstack`/`funcfiletrace` `$0` resolution under `no_function_argzero`, and `zsh_hermetic_validate_plugin_unload`), exporting `HV_ROOT_DIR` and `HV_LIB_PATH`, prepending `bin/` to `$PATH` and `completions/` to `$fpath`, and registering tab completions (`_hv-bundle`, `_hv-closure-comment`, `_hv-diff`, `_hv-issue-report`).

### Zsh Plugin Managers

- **Oh My Zsh**:
  ```sh
  git clone https://github.com/dstadulis/zsh-hermetic-validate.git \
    "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/zsh-hermetic-validate"
  # Or from an existing checkout: ./install.sh --omz
  # Then add zsh-hermetic-validate to plugins=(...) in ~/.zshrc
  ```
- **Antidote** (`~/.zsh_plugins.txt`):
  ```text
  dstadulis/zsh-hermetic-validate
  ```
- **Zinit** (`~/.zshrc`):
  ```zsh
  zinit light dstadulis/zsh-hermetic-validate
  ```
- **Sheldon** (`~/.config/sheldon/plugins.toml`):
  ```toml
  [plugins.zsh-hermetic-validate]
  github = "dstadulis/zsh-hermetic-validate"
  ```
- **Znap** (`~/.zshrc`):
  ```zsh
  znap source dstadulis/zsh-hermetic-validate
  ```
- **Zimfw** (`~/.zimrc`):
  ```zsh
  # Pass --fpath completions explicitly because Zimfw auto-adds functions/ rather than completions/
  zmodule dstadulis/zsh-hermetic-validate --source zsh-hermetic-validate.plugin.zsh --fpath completions
  ```
- **Direct `source`** (`~/.zshrc`):
  ```zsh
  source /path/to/zsh-hermetic-validate/zsh-hermetic-validate.plugin.zsh
  # Optional session teardown: zsh_hermetic_validate_plugin_unload
  ```

### System & Declarative Package Managers

- **Standard `Makefile` Install (`PREFIX` / `DESTDIR`)**:
  ```sh
  # Install CLI tools (0755), lib/hermetic_pty.zsh (0644), and completions (0644) into ~/.local (default PREFIX)
  make install

  # Staged package-manager install & clean uninstall
  make install DESTDIR=/tmp/stage PREFIX=/usr/local
  make uninstall DESTDIR=/tmp/stage PREFIX=/usr/local
  ```
- **Local Symlink Installer (`./install.sh` / `./uninstall.sh`)**:
  ```sh
  git clone https://github.com/dstadulis/zsh-hermetic-validate.git
  cd zsh-hermetic-validate

  # Preview planned symlinks without modifying the filesystem
  ./install.sh --dry-run

  # Install CLI tools & completions into ~/.local/{bin,share/zsh/site-functions} (skipping OMZ auto-detect)
  ./install.sh --no-omz --prefix "$HOME/.local"

  # Cleanly unlink repository-owned symlinks
  ./uninstall.sh --prefix "$HOME/.local"
  ```
- **Homebrew**:
  ```sh
  # Non-mutating prefix symlink install into Homebrew's site-functions & bin prefix:
  ./install.sh --no-omz --prefix "$(brew --prefix)"
  ```
  *(In a custom Homebrew tap formula, install `bin/*` into `libexec/bin` with `bin.install_symlink`, `lib/hermetic_pty.zsh` into `libexec/lib`, `zsh-hermetic-validate.plugin.zsh` into `pkgshare`, and `completions/_hv-*` into `zsh_completion` without mutating user `$HOME`.)*
- **Nix / Home Manager (Read-Only `/nix/store` Safe)**:
  ```nix
  programs.zsh.plugins = [
    {
      name = "zsh-hermetic-validate";
      file = "zsh-hermetic-validate.plugin.zsh";
      src = pkgs.fetchFromGitHub {
        owner = "dstadulis";
        repo = "zsh-hermetic-validate";
        rev = "v0.2.0";
        hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
      };
    }
  ];
  ```
  > **Read-only store guarantee**: Sourcing `zsh-hermetic-validate.plugin.zsh` and running `bin/hv-*` never writes `.zwc` wordcode or state files into `$HV_ROOT_DIR`, so immutable `/nix/store` derivations work out of the box without permission errors (`make zcompile` is strictly an optional build-time target).

---

## Quick Start & CLI Toolchain

```sh
# Full verification gate: lint, clean-room Zsh tests (<5s), .zwc compile/clean round-trip, and Lean 4 proofs
make check

# Run single-file zsh -n syntax lint, shadow-Makefile check, +x check, and bundle parity check
make lint

# Run lint + clean-room Zsh test suite (zero external runtime dependencies)
make test

# Optional Zsh wordcode (.zwc) compile and cleanup round-trip
make zcompile && make clean

# Build Lean 4 formal proofs & run the executable verification report
make lean

# Re-bundle validations/antigravity-cli-1579/validate_issue_1579.src.zsh -> validate_issue_1579.zsh
make bundle

# Run live hermetic validation for google-antigravity/antigravity-cli#1579
make validate-1579
```

### 1. `hv-bundle` — Standalone Script Bundler

```sh
# Compile modular .src.zsh into a standalone chmod +x validator (-o/--output, --check, -h/--help)
./bin/hv-bundle \
  -o validations/antigravity-cli-1579/validate_issue_1579.zsh \
  validations/antigravity-cli-1579/validate_issue_1579.src.zsh

# Verify zero drift between .src.zsh + lib/hermetic_pty.zsh and committed standalone .zsh (CI gate)
./bin/hv-bundle --check validations/antigravity-cli-1579/validate_issue_1579.src.zsh
```

### 2. `hv-issue-report` — Hermetic New-Issue Reporter (Single-Target & Comparative)

```sh
# Single-target new issue report (strictly requires rc=1 REPRODUCED under valid controls & [SEAL]):
./bin/hv-issue-report \
  --title "CLI fails on legacy fixture" \
  --repo "owner/repo" \
  --repro-cmd 'mytool clone https://example.com/legacy' \
  --expected "Cloning legacy fixture succeeds." \
  --actual "Fails with exit code 1." \
  --output /tmp/new_issue_report.md \
  repro_defect.src.zsh -- /path/to/mytool

# Comparative new issue report (baseline passes rc=0 vs. subject reproduces defect rc=1):
./bin/hv-issue-report \
  -a baseline=/usr/bin/git \
  -b subject=/path/to/plugin.zsh \
  --title "plugin diverges from stock git on legacy tree modes" \
  --repo "owner/plugin" \
  --output /tmp/diff_issue_report.md \
  repro_defect.src.zsh
```

| Mode | Epistemic Gate | Behavior on Gate Pass | Behavior on Gate Fail |
| :--- | :--- | :--- | :--- |
| **Single-target** | `rc == 1` (`REPRODUCED`) | Emits GitHub New Issue Report & exits `0` | Refuses false `rc=0` report (`exit 1`) or `CONTROL_FAIL` (`exit 2`) |
| **Comparative (`-a` / `-b`)** | `rc_a == 0 && rc_b == 1` | Emits Comparative New Issue Report & exits `0` | Refuses non-divergent runs (`exit 1`) or `CONTROL_FAIL` (`exit 2`) |

### 3. `hv-closure-comment` — Self-Contained GitHub Closure / Reproduction Comment

```sh
# Supports -i/--issue, -s/--summary, -o/--output, --record-cast, --artifacts-dir, -h/--help
./bin/hv-closure-comment \
  --issue "#1579" \
  --summary 'Under `"editorMode": "vim"`, bare `Enter` (`0x0d`) executes `!` shell commands from both `ScopeVimInsert` and `ScopeVimNormal`.' \
  --record-cast /tmp/issue_1579.cast \
  --output /tmp/issue_1579_comment.md \
  validations/antigravity-cli-1579/validate_issue_1579.src.zsh
```

### 4. `hv-diff` — Differential A/B Validator & Comparative Issue Reporter

```sh
# Verification mode (default: --mode verify) — track fixes & regressions across versions:
./bin/hv-diff \
  --issue "#1579" \
  -a agy-1.5.13="$HOME/.local/bin/agy-1.5.13" \
  -b agy-1.5.15="/opt/homebrew/bin/agy" \
  --record-cast-dir /tmp/agy-1579-casts \
  --output /tmp/agy_1579_diff.md \
  validations/antigravity-cli-1579/validate_issue_1579.src.zsh

# Comparative issue-report mode (--mode report / --issue-report) — contrast passing baseline vs. failing subject:
./bin/hv-diff --mode report \
  -a git=/usr/bin/git \
  -b plugin=/path/to/plugin.zsh \
  --title "Plugin fails where stock git succeeds" \
  --repo "owner/plugin" \
  repro_defect.src.zsh
```

| Baseline `A` (`rc_a`) | Candidate `B` (`rc_b`) | `hv-diff --mode verify` (Exit) | `hv-diff --mode report` (Exit) |
| :---: | :---: | :--- | :--- |
| `1` (`REPRODUCED`) | `0` (`REMEDIATED`) | **`VERIFIED FIX (REPRODUCED -> REMEDIATED)`** (`0`) | Rejected — baseline failed & subject passed (`1`) |
| `0` (`REMEDIATED`) | `1` (`REPRODUCED`) | **`REGRESSION DETECTED (REMEDIATED -> REPRODUCED)`** (`1`) | **`NEW ISSUE REPRODUCED vs. BASELINE`** (`0`) |
| `0` (`REMEDIATED`) | `0` (`REMEDIATED`) | **`CONTINUITY VERIFIED (REMEDIATED -> REMEDIATED)`** (`0`) | Rejected — subject did not reproduce defect (`1`) |
| `1` (`REPRODUCED`) | `1` (`REPRODUCED`) | **`UNRESOLVED (REPRODUCED -> REPRODUCED)`** (`1`) | Rejected — baseline failed (`1`) |
| `>= 2` or `rc_b >= 2` | `any` | **Rejected (`CONTROL_FAIL` guardrail)** (`2`) | **Rejected (`CONTROL_FAIL` guardrail)** (`2`) |

### Diagnostic & Control Environment Variables

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `HV_RECORD_CAST` | *(unset)* | Path to write asciicast v2 (`.cast`) NDJSON session recording (`"o"` + `"i"` events) |
| `HV_ARTIFACTS_DIR` | *(unset)* | Directory where session `*.log` and `pty.raw` are copied before cleanup |
| `HV_KEEP_ON_FAIL` | `0` | When `1`, retains `$HV_SESSION_REAL` on failure (`KEPT_SESSION_DIR=...` on stderr) after reaping processes |
| `HV_EXTRA_SCRUB_GLOB` | *(unset)* | Additional Zsh glob pattern scrubbed by `hv_scrub_env` alongside `HV_DEFAULT_SCRUB_GLOB` |
| `HV_PRESERVED_ORIG_HOME` | `$HOME` | Preserves real host `$HOME` across `env -i` so `hv_init_session` snapshots host watch paths |
| `HV_SKIP_REEXEC` | `0` | When `1`, skips `hv_ensure_clean_env` self-re-exec |
| `HV_PTY_ROWS` / `HV_PTY_COLS` | `35` / `120` | Terminal geometry applied via `stty` inside `_hv_pty_launcher` and `.cast` header |

---

## Formal Methods: Lean 4 Proof Suite ([`lean/`](lean/))

[`lean/`](lean/) contains a standalone, dependency-free **Lean 4 formal verification package (`leanprover/lean4:v4.36.0`)** with **zero `sorry`, `admit`, `unsafe`, `partial`, or custom `axiom` declarations**. Every core epistemic gate, streaming parser, and filesystem seal invariant in [`lib/hermetic_pty.zsh`](lib/hermetic_pty.zsh) and [`bin/`](bin/) is machine-checked:

| Lean 4 Module | Key Kernel-Checked Theorems | Mapped Shell Implementation & Verified Invariant |
| :--- | :--- | :--- |
| [`lean/HermeticValidate/Verdict.lean`](lean/HermeticValidate/Verdict.lean) | `evaluate_total_and_disjoint`, `exitCode_injective`, `remediated_sound`, `reproduced_sound`, `inactive_modal_forces_controlFail`, `neg_ctrl_exec_forces_controlFail`, `broken_routing_forces_controlFail`, `seal_leak_forces_controlFail`, `closureGate_rejects_controlFail`, `issueReportGate_iff_reproduced`, `issueReportGate_implies_valid_controls_and_defect`, `diffIssueReportGate_iff_regression`, `diffIssueReportGate_implies_baseline_passes_subject_fails`, `verifiedFix_sound`, `regression_sound`, `diff_invalidControl_iff` | `hv_verdict_remediated`, `hv_verdict_reproduced`, `hv_fail_ctrl`, [`bin/hv-issue-report`](bin/hv-issue-report), [`bin/hv-closure-comment`](bin/hv-closure-comment), [`bin/hv-diff`](bin/hv-diff): Tri-state (`0`/`1`/`2`) injectivity; anti-vacuity; `hv-issue-report` emits iff `REPRODUCED` (`rc=1`) under valid controls + `[SEAL]`; `hv-diff --mode report` emits iff baseline passed (`0`) and subject reproduced (`1`); `rc >= 2` rejected across all gates |
| [`lean/HermeticValidate/QueryScanner.lean`](lean/HermeticValidate/QueryScanner.lean) | `feedChunk_append`, `feedChunks_flatten`, `feedSingleBytes_eq_feedChunk`, `replyStream_partition_invariant`, `utf8_high_bytes_preserve_idle`, `all_wire_forms_recognized`, `composite_torture_single_byte_exact` | `_hv_scan_queries` & `hv_pty_pump_until` ([`lib/hermetic_pty.zsh`](lib/hermetic_pty.zsh)): Byte-granular Mealy DFA over all 7 query kinds (11 wire encodings: DSR `\e[6n`/`\e[5n`, DA1, DA2, Kitty `\e[?u`, OSC-10/11 `BEL`/`ST`) with `ESC` re-sync; chunk-split homomorphism across arbitrary `zpty -r` fragmentation (down to 1 byte) and UTF-8 (`0x80..0xff`) non-interference |
| [`lean/HermeticValidate/AnsiNormalizer.lean`](lean/HermeticValidate/AnsiNormalizer.lean) | `parseCufCount_bounds`, `normalize_ground_esc_free`, `normalize_plain_preserved`, `normalize_plain_idempotent`, `normalize_append`, `cuf_and_lipgloss_strip_verified` | `_hv_strip_ansi_var` & `hv_strip_ansi` ([`lib/hermetic_pty.zsh`](lib/hermetic_pty.zsh)): CUF `\e[<N>C` space expansion strictly bounded in `1..256` (DoS cap); complete elimination of `0x1b` (`ESC`) and `0x0d` (`CR`); byte-for-byte plain-text identity; universal idempotence `normalizeBytes (normalizeBytes xs) = normalizeBytes xs` |
| [`lean/HermeticValidate/TreeSeal.lean`](lean/HermeticValidate/TreeSeal.lean) | `shallow_snapshot_unsound`, `stat_only_subsecond_unsound`, `deepTreeSnapshotAt_append_inj`, `deep_snapshot_sound` | `hv_stat_snapshot` & `hv_assert_seal` ([`lib/hermetic_pty.zsh`](lib/hermetic_pty.zsh)): Constructive counterexamples proving shallow directory `stat` misses nested `.config/tui-client/settings.json` in-place writes and metadata-only walks miss same-size sub-second overwrites; prefix-free Polish deserialization proof that `deepTreeSnapshot t1 = deepTreeSnapshot t2 <-> t1 = t2` |

Inspect and run the verifier CLI directly:

```sh
cd lean && lake build && lake exe hermetic-validate-verify
cd lean && lake exe hermetic-validate-verify --json
```

See [`docs/METHODOLOGY.md`](docs/METHODOLOGY.md) for the complete architectural reference and TUI validation design guide.

---

## Repository Structure

```text
zsh-hermetic-validate/
├── .editorconfig                     # UTF-8 / LF / indentation settings
├── .gitattributes                    # LF normalization & GitHub Linguist Shell/Lean mappings
├── .github/
│   ├── ISSUE_TEMPLATE/
│   │   ├── bug_report.yml            # Structured bug report form
│   │   ├── config.yml                # Issue template config & private security advisory link
│   │   └── feature_request.yml       # Structured feature request form
│   ├── PULL_REQUEST_TEMPLATE.md      # PR verification & OPSEC checklist
│   ├── dependabot.yml                # Weekly SHA-pinned GitHub Actions update checks
│   └── workflows/
│       └── ci.yml                    # SHA-pinned macOS + Ubuntu Zsh matrix & Lean 4 proof audit
├── .gitignore                        # Excludes .zwc, .zcompdump*, *.cast, *.tmp*, lean/.lake/
├── CHANGELOG.md                      # Release history aligned to v0.2.0
├── CODE_OF_CONDUCT.md                # Contributor Covenant v2.1
├── CONTRIBUTING.md                   # Clean-room architecture, verification & PR guide
├── LICENSE                           # MIT License
├── Makefile                          # Single-file zsh -n lint, test, zcompile, clean, lean & check
├── README.md                         # Project overview, multi-manager install & CLI documentation
├── SECURITY.md                       # Supported versions, private disclosure & hardening invariants
├── bin/
│   ├── hv-bundle                     # Inlines lib/hermetic_pty.zsh into standalone validators (--check)
│   ├── hv-closure-comment            # Bundles, runs in env -i zsh -f & emits GFM closure comments
│   ├── hv-diff                       # Differential A/B validator (--mode verify) & issue reporter (--mode report)
│   └── hv-issue-report               # Hermetic new-issue reporter (single-target rc=1 & comparative 0->1 gates)
├── completions/
│   ├── _hv-bundle                    # KSH_ARRAYS-safe Zsh tab completion for hv-bundle
│   ├── _hv-closure-comment           # KSH_ARRAYS-safe Zsh tab completion for hv-closure-comment
│   ├── _hv-diff                      # KSH_ARRAYS-safe Zsh tab completion for hv-diff
│   └── _hv-issue-report              # KSH_ARRAYS-safe Zsh tab completion for hv-issue-report
├── docs/
│   └── METHODOLOGY.md                # Technical reference: sealing, PTY query DFA, forensics & proofs
├── install.sh                        # Idempotent symlink installer (--prefix, --omz, --no-omz, --dry-run)
├── lean-toolchain                    # Root-pinned Lean 4 toolchain (leanprover/lean4:v4.36.0)
├── lean/
│   ├── HermeticValidate/
│   │   ├── AnsiNormalizer.lean       # ECMA-48 normalizer ESC/CR elimination, CUF cap & idempotence
│   │   ├── QueryScanner.lean         # Byte-safe PTY query Mealy DFA & chunk-split invariance proofs
│   │   ├── TreeSeal.lean             # Recursive SHA-256 tree seal soundness vs. shallow stat leak
│   │   └── Verdict.lean              # Tri-state epistemic anti-vacuity & A/B diff proofs
│   ├── HermeticValidate.lean         # Root Lean library module
│   ├── Main.lean                     # hermetic-validate-verify CLI (--markdown, --json, --help)
│   ├── lakefile.toml                 # Lake package manifest (v0.2.0, zero external dependencies)
│   └── lean-toolchain                # Package-pinned Lean 4 toolchain (leanprover/lean4:v4.36.0)
├── lib/
│   └── hermetic_pty.zsh              # Pure zsh -f hermetic session, recursive seal, zpty & cast library
├── tests/
│   └── run_tests.zsh                 # Fast (<5s) clean-room test suite across all v0.2.0 subsystems
├── uninstall.sh                      # Ownership-verified symlink uninstaller & empty-dir pruner
├── validations/
│   └── antigravity-cli-1579/
│       ├── issue_1579_comment.md     # Generated GFM closure report & standalone <details> script
│       ├── validate_issue_1579.src.zsh  # Concise modular #1579 validator sourcing lib/hermetic_pty.zsh
│       └── validate_issue_1579.zsh   # Standalone bundled #1579 validator (verified via --check)
└── zsh-hermetic-validate.plugin.zsh  # Zsh Plugin Standard entrypoint (PMSPEC, PATH, fpath, unload)
```

## Contributing & Security

- Contributions are welcome! Please review [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md).
- To report a security vulnerability privately, follow [`SECURITY.md`](SECURITY.md).

## License

[MIT](LICENSE)
