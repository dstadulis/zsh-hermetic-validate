# Changelog

All notable changes to `zsh-hermetic-validate` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Hermetic New-Issue Reporting (`bin/hv-issue-report`, `completions/_hv-issue-report`, `bin/hv-diff --mode report`)**:
  - `hv-issue-report` for generating copy-pasteable GitHub New Issue Reports with embedded standalone `zsh -f` reproducers, enforcing strict single-target (`rc == 1` only) and comparative (`0 -> 1` baseline-pass vs. subject-reproduced) epistemic gates with default host `$HOME` -> `~` redaction (`--redact-home` / `--no-redact-home`).
  - `hv-diff --mode report` (alias `--report` / `--issue-report`) plus `--title`, `--repo`, `--expected`, `--actual`, `--repro-cmd`, `--baseline`/`--subject`, and `--redact-home`/`--no-redact-home`.
- **Sourced Shell-Function Provenance & Non-PTY Seal (`lib/hermetic_pty.zsh`)**:
  - `hv_provenance_source <script_file> <symbol_name> [version_flag]` for hashing non-executable `.zsh` plugin files and querying function versions in a clean `zsh -f` subshell; bare `PATH` lookup in `hv_provenance`.
  - `hv_assert_seal --no-pty` option for non-interactive batch CLI reproducers while keeping strict PTY PID verification as default.
- **Lean 4 Issue-Report Gate Proofs (`lean/HermeticValidate/Verdict.lean`, `lean/Main.lean`)**:
  - Kernel-checked proofs of `issueReportGate_iff_reproduced`, `issueReportGate_rejects_ne_one`, `issueReportGate_implies_valid_controls_and_defect`, `diffIssueReportGate_iff_regression`, and `diffIssueReportGate_implies_baseline_passes_subject_fails` verified exhaustively across all 32 single states and 1024 A/B pairs.

### Fixed

- **`Makefile` `ZSH` fallback & `PREFIX`/`DESTDIR` staging**: Detect any non-runnable inherited `$ZSH` (including inaccessible Oh My Zsh directory paths in restricted sandboxes) via `"$(ZSH)" -f -c true` before overriding to `zsh`, and support standard `PREFIX` (default `$(HOME)/.local`) and `DESTDIR` staging in `make install` / `make uninstall` without altering pre-existing directory permissions.
- **CI & Dependabot supply-chain parity**: Added `hv-issue-report` / `_hv-issue-report` and `make install` / `make uninstall` `DESTDIR` staging checks to `.github/workflows/ci.yml`, updated `actions/checkout` pins, added `bin/hv-issue-report` to `.github/ISSUE_TEMPLATE/bug_report.yml`, and configured `cooldown.default-days: 3` in `.github/dependabot.yml`.

## [0.2.0] - 2026-12-07

### Added

- **Lean 4 Formal Verification Suite ([`lean/`](lean/))**: Kernel-checked constructive proofs on `leanprover/lean4:v4.36.0` (zero external dependencies, zero `sorry` or custom `axiom`s) plus the `hermetic-validate-verify` CLI (`--markdown`, `--json`):
  - `HermeticValidate.Verdict`: Tri-state exit-code injectivity (`0`/`1`/`2`), anti-vacuity soundness, `hv-closure-comment` `rc >= 2` gate, and `hv-diff` 5-way A/B transition soundness.
  - `HermeticValidate.QueryScanner`: 19-state byte-granular Mealy DFA for DSR, DA1, DA2, Kitty keyboard, and OSC-10/11 queries with `ESC` re-synchronization, chunk-split invariance (`feedChunks_flatten`), and UTF-8 (`0x80..0xff`) non-interference.
  - `HermeticValidate.AnsiNormalizer`: Streaming ECMA-48 escape normalizer with `1..256` bounded CUF space expansion, `ESC`/`CR` elimination, plain-text preservation, and universal idempotence.
  - `HermeticValidate.TreeSeal`: Constructive counterexamples showing shallow `stat` and metadata-only walks miss nested/sub-second in-place mutations, paired with prefix-free Polish deserialization proof of `deepTreeSnapshot` injectivity.
- **Standalone Bundler, Closure Reporter & Differential Validator ([`bin/`](bin/))**:
  - `hv-bundle` (`-o`, `--check`) for compiling modular `.src.zsh` scripts into zero-dependency standalone `zsh -f` validators with CI drift gating.
  - `hv-closure-comment` for clean-room execution (`env -i PATH="$PATH" zsh -f`), `CONTROL_FAIL` (`rc >= 2`) rejection, and self-contained GitHub Markdown closure/reproduction comments.
  - `hv-diff` for differential A/B binary validation classifying `VERIFIED FIX`, `REGRESSION DETECTED`, `CONTINUITY VERIFIED`, and `UNRESOLVED`.
- **Zsh Plugin Standard Packaging, Tab Completions & Installers**:
  - [`zsh-hermetic-validate.plugin.zsh`](zsh-hermetic-validate.plugin.zsh) supporting `PMSPEC`, `funcstack`/`funcfiletrace` fallback, and `zsh_hermetic_validate_plugin_unload`.
  - `KSH_ARRAYS`-safe tab completions (`completions/_hv-bundle`, `completions/_hv-closure-comment`, `completions/_hv-diff`).
  - Symlink-verified `install.sh` and `uninstall.sh` (`--prefix`, `--omz`, `--no-omz`, `--dry-run`).
- **Asciicast v2 (`.cast`) Session Recorder & `CONTROL_FAIL` Forensics**:
  - `HV_RECORD_CAST` pure-Zsh RFC 8259 NDJSON recorder for PTY output (`"o"`) and input (`"i"`) streams.
  - Automatic `hv_fail_ctrl` forensic dumps (`pty_tail_escaped`, `pty_normalized`, `log_tail`), `HV_ARTIFACTS_DIR` export, and `HV_KEEP_ON_FAIL=1` inspection mode.
- **FOSS Governance & Supply-Chain-Hardened CI**:
  - SHA-pinned macOS + Ubuntu Zsh CI matrix, `.zwc` compile/clean round-trip verification, nested-comment/interpolation-aware Lean proof audit, `.github/dependabot.yml`, and community health files (`CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, issue/PR templates, `.gitattributes`).

### Changed

- **Deep Recursive Host-Tree Seal (`hv_stat_snapshot` & `hv_assert_seal`)**: Upgraded from top-level directory `stat` to deterministic recursive inode metadata + batched SHA-256 content digests (`<= 1 MiB`).
- **Self-Bootstrapping Clean-Room & Parameter Scrubbing**: Added `hv_ensure_clean_env "$@"` (`HV_PRESERVED_ORIG_HOME`) and expanded `hv_scrub_env` across 40+ ambient vendor, proxy/TLS, dynamic-loader, IPC/secret-bus, and forge prefixes with `no_bare_glob_qual` protection.
- **Byte-Safe Incremental PTY Query Scanner & Cursor-Aware Normalizer**: `_hv_scan_queries` operates under `no_multibyte` with rolling `_HV_QUERY_TAIL` buffering; `hv_strip_ansi` and `hv_normalize_screen` expand `\e[<N>C` (`1..256` spaces) and replay line-clear overwrites without subshell forks.

## [0.1.0] - 2026-11-23

### Added

- Initial pure `zsh -f` (`zsh/zpty`, `zsh/zselect`) hermetic PTY validation library (`lib/hermetic_pty.zsh`), tri-state exit-code contract (`REMEDIATED` = `0`, `REPRODUCED` = `1`, `CONTROL_FAIL` = `2`), clean-room test suite (`tests/run_tests.zsh`), and reference validation suite (`validations/antigravity-cli-1579/`).

[0.2.0]: https://github.com/dstadulis/zsh-hermetic-validate/releases/tag/v0.2.0
[0.1.0]: https://github.com/dstadulis/zsh-hermetic-validate/commits/v0.2.0
