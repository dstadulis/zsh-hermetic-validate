# Hermetic `zsh -f` / `zsh/zpty` TUI Validation Methodology (v0.2.0)

This document codifies the clean-room architecture, streaming PTY automata, forensic recorders, CLI closure workflows, and Lean 4 formal proofs implemented in [`lib/hermetic_pty.zsh`](../lib/hermetic_pty.zsh), [`bin/`](../bin/), and [`lean/`](../lean/). Every runtime harness executes in pure `env -i PATH="$PATH" zsh -f` with zero Python, Expect, tmux, or external test-runner dependencies.

---

## 1. Hermetic Session Sealing under `env -i zsh -f`

Invoking `env -i PATH="$PATH" zsh -f` (`--no-rcs`) skips `~/.zshenv`, `~/.zprofile`, `~/.zshrc`, and `~/.zlogin`, preventing user aliases, hooks, and prompt plugins from contaminating interactive client tests. Six subtle host-contamination vectors must still be sealed explicitly:

### 1.1 Self-Re-Exec Clean-Room Bootstrap (`hv_ensure_clean_env "$@"`)
Validation scripts invoked directly from an interactive developer or CI shell (`./validate_foo.zsh`) inherit dozens of ambient variables (`DBUS_SESSION_BUS_ADDRESS`, `SSH_AUTH_SOCK`, `HTTP_PROXY`, `DYLD_*`, `GH_TOKEN`, ...).
- **Rule**: Call `hv_ensure_clean_env "$@"` immediately after sourcing `lib/hermetic_pty.zsh`. When `_HV_CLEAN_ENV_BOOTSTRAPPED` is unset (and `HV_SKIP_REEXEC != 1`), it captures `HV_PRESERVED_ORIG_HOME="${HV_PRESERVED_ORIG_HOME:-${HOME:-}}"` and `exec`s `env -i` passing through **only** `PATH`, `TMPDIR`, `HV_PRESERVED_ORIG_HOME`, `HV_RECORD_CAST`, `HV_ARTIFACTS_DIR`, `HV_KEEP_ON_FAIL`, `HV_EXTRA_SCRUB_GLOB`, and `_HV_CLEAN_ENV_BOOTSTRAPPED=1` into `${ZSH:-zsh} -f "$script_path" "$@"`.

### 1.2 The `getpwuid()` `HOME` Reset Gotcha
When `HOME` is absent from `environ` (`env -i`), `zsh` queries `getpwuid(getuid())` during startup and **auto-populates `HOME` from the system account `pw_dir` entry**. Any child binary launched without explicitly re-exporting `HOME` will read and mutate the real host home directory (`~/.config`, application dotfile directories, SQLite state databases, or Keychain/OAuth caches).
- **Rule**: `hv_init_session` resolves `HV_ORIG_HOME="${HV_PRESERVED_ORIG_HOME:-${HOME:-}}"` *first* so watched host paths under `$HV_ORIG_HOME` are snapshotted accurately even after `env -i` re-exec, then explicitly exports `HOME="$HV_SESSION_REAL"`.

### 1.3 Canonical Path Resolution (`:A`), `0700` Workspaces & `0600` Temp Files
On macOS, `/tmp` is a symbolic link to `/private/tmp`. Go CLI binaries commonly canonicalize workspace paths via `filepath.EvalSymlinks` before comparing against workspace trust allowlists.
- **Rule**: Create `HV_SESSION_DIR="$(mktemp -d "${HV_ORIG_TMP}/${prefix}.XXXXXXXXXX")"` (with `0600` race-free `mktemp` under `umask 077` for all standalone temporary files—never predictable `*.tmp.$$` names), immediately resolve `HV_SESSION_REAL="${HV_SESSION_DIR:A}"`, enforce `chmod 700` on `$HV_SESSION_REAL`, `$HV_SESSION_REAL/tmp`, and `$HV_SESSION_REAL/run`, and redirect every path variable into `$HV_SESSION_REAL`:
  - `HOME`, `ZDOTDIR` (prevents subshells spawned by TUI `! <cmd>` features from sourcing host `~/.zshenv` or `~/.zshrc`), and `TMPDIR`
  - `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`, `XDG_RUNTIME_DIR`
  - `NO_BROWSER=1`, `BROWSER=/usr/bin/false`, plus client auto-update disable flags.

### 1.4 Expanded Parameter Scrubbing under `nounset` & `no_bare_glob_qual` (`hv_scrub_env`)
When `hv_init_session` runs inside a non-`env -i` subshell, inherited environment variables can hijack config discovery, TLS roots, dynamic linkers, IPC secret buses, or forge authentication.
- **Rule**: Load `zmodload zsh/parameter` before referencing `$parameters` under `setopt nounset`, enforce `setopt local_options no_bare_glob_qual no_brace_ccl` before expanding any dynamic pattern, and scrub `HV_DEFAULT_SCRUB_GLOB` (plus optional `HV_EXTRA_SCRUB_GLOB` or positional globs) via `${(k)parameters[(I)${~_pat}]}`, skipping `readonly` parameters:
  - **Vendor / AI / Cloud**: `ANTIGRAVITY_*`, `AGY_*`, `GEMINI_*`, `GOOGLE_*`, `JETSKI_*`, `GCLOUD_*`, `CLOUDSDK_*`, `CLAUDE_*`, `ANTHROPIC_*`, `OPENAI_*`
  - **Proxy & Custom TLS**: `HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY`, `NO_PROXY` (and lowercase), `SSL_CERT_*`, `CURL_CA_BUNDLE`, `NODE_EXTRA_CA_CERTS`, `REQUESTS_CA_BUNDLE`
  - **Dynamic Loader & Runtime**: `DYLD_*`, `LD_*`, `PYTHONPATH`, `NODE_OPTIONS`, `GODEBUG`, `GOPATH`, `GOMODCACHE`, `CARGO_HOME`, `RUSTUP_HOME`
  - **Terminal / IPC / Secret Buses**: `TMUX*`, `STY`, `ITERM_*`, `TERM_PROGRAM*`, `KITTY_*`, `WEZTERM_*`, `GHOSTTY_*`, `COLORTERM`, `SSH_*`, `DISPLAY`, `WAYLAND_DISPLAY`, `DBUS_SESSION_BUS_ADDRESS`, `GNOME_KEYRING_*`
  - **Git & Forges**: `GIT_*`, `GH_*`, `GITHUB_*`

### 1.5 Deep Recursive Host-Tree Seal (`hv_stat_snapshot`) vs. Shallow `stat`
A shallow directory `stat` (`stat -f '%m:%c:%z:%N' "$HOME/.config"`) inspects **only** the directory inode itself. If a buggy client mutates an existing nested file in place (e.g. overwriting `~/.config/tui-client/settings.json` without creating or unlinking directory entries), the parent directories' `mtime`, `ctime`, and `size` never change—leaving shallow `stat` completely blind to the host leak. Furthermore, a same-size overwrite within the same 1-second timestamp quantum leaves even recursive `stat` metadata unchanged.
- **Rule**: `hv_stat_snapshot` recursively enumerates watched roots (`"$p"/**/*(DN)` plus `"$p"`, sorted deterministically with `LC_ALL=C`), batches BSD/GNU `stat` (`mtime:ctime:size:mode:ino:path`), **and** computes batched `SHA-256` digests (`shasum -a 256` / `sha256sum`) for all readable regular files `<= 1 MiB` (skipping symlinks, sockets, and FIFOs). `hv_assert_seal` compares pre- and post-run snapshots byte-for-byte and triggers `CONTROL_FAIL` (`exit 2`) on any divergence.

### 1.6 Zero-Wizard Pre-Seeding & Sandbox-Safe Process-Group Teardown
- Pre-seed minimal local config inside `$HV_SESSION_REAL` (e.g. `onboarding.json` + local API-key enum in `settings.json`) so startup lands directly at the interactive prompt offline without Keychain or OAuth prompts.
- Enable `setopt no_bg_nice` and avoid `pgrep`/`pkill` (which fail in restricted macOS sandboxes). Capture `$$` to `$HV_SESSION_REAL/client.pid` and `CLIENT_PID=$$` before `exec`, register `EXIT`/`INT` (`130`)/`TERM` (`143`) traps at **top-level source scope**, close the PTY (`zpty -d`), signal `-$HV_CLIENT_PID` and `$HV_CLIENT_PID`, escalate to `SIGKILL` if needed, and verify `[SEAL]`.

---

## 2. Driving Go / Bubble Tea / Kitty-Protocol TUIs via `zsh/zpty`

### 2.1 Bypassing `zpty -b` `eval` Quoting via `_hv_pty_launcher`
`zpty -b <name> <cmd ...>` passes concatenated arguments through `eval`, mangling spaces and metacharacters. Store target arguments in `_HV_LAUNCH_ARGV=( "$@" )` and launch the zero-argument shell function `_hv_pty_launcher`, which sets `stty rows $HV_PTY_ROWS cols $HV_PTY_COLS`, `cd`s into `$HV_PTY_WORKDIR`, writes `client.pid`, and `exec`s `"${_HV_LAUNCH_ARGV[@]}"`.

### 2.2 Byte-Safe Incremental Terminal Query Responder (`_hv_scan_queries`)
Modern TUIs built on Bubble Tea, `termenv`, and Kitty keyboard protocol query terminal capabilities over the PTY before rendering. Two classic shell bugs break naive `zpty` responders:
1. Under Zsh's default `MULTIBYTE` option, slicing `$HV_PTY_BUF[-5,-1]` adjacent to 3-byte UTF-8 glyphs (`●` `0xe2 0x97 0x8f` or `─` `0xe2 0x94 0x80`) shifts character indices relative to raw byte offsets, splitting or re-matching escape sequences.
2. Checking only the end of each `zpty -r` chunk drops earlier queries when multiple queries arrive back-to-back in a single read (`\e[6n\e]11;?\e\\`), or re-fires duplicates when a query straddles chunk boundaries.

- **Rule**: `_hv_scan_queries` runs under `setopt localoptions no_multibyte extendedglob`, prepending any incomplete prefix in `_HV_QUERY_TAIL` to the new raw chunk, consuming recognized prefixes left-to-right (with automatic `ESC` `0x1b` re-synchronization on aborted prefixes), and buffering only genuine trailing partial prefixes back into `_HV_QUERY_TAIL`:

| Incoming PTY Query Wire Form(s) | Protocol Meaning | Auto-Written `zpty -w -n` Reply |
| :--- | :--- | :--- |
| `\e[6n` | DSR Cursor Position Report | `\e[1;1R` |
| `\e[5n` | DSR Device Status Report | `\e[0n` |
| `\e[c` or `\e[0c` | Primary Device Attributes (DA1) | `\e[?62;22c` |
| `\e[>c` or `\e[>0c` | Secondary Device Attributes (DA2) | `\e[>0;10;1c` |
| `\e[?u` | Kitty Keyboard Protocol Flags Query | `\e[?0u` |
| `\e]10;?\a` or `\e]10;?\e\\` | OSC-10 Foreground Color Query | `\e]10;rgb:ffff/ffff/ffff\e\\` |
| `\e]11;?\a` or `\e]11;?\e\\` | OSC-11 Background Color Query | `\e]11;rgb:0000/0000/0000\e\\` |

### 2.3 `zselect` Return Codes under `setopt errexit`
`zselect -t 2` (20ms poll sleep) returns exit status `1` on normal timer expiration; always guard poll waits as `zselect -t 2 || true`.

### 2.4 Cursor-Aware ANSI Stripping (`hv_strip_ansi`) & Screen Replay (`hv_normalize_screen`)
Lipgloss diff-renderers frequently position tokens using CSI Cursor Forward (`\e[<N>C`) instead of literal spaces and redraw status lines in place via `\r\e[2K` or `\r\e[K`. Naive CSI deletion turns `?\e[4Cfor shortcuts` into `?for shortcuts`, breaking substring assertions.
- **`hv_strip_ansi`**: Strips OSC (`BEL`/`ST`) and DCS/SOS/PM/APC (`ST`), expands `\e[<N>C` into `1..256` ASCII spaces (`1` when `N` is omitted or `0`, clamped at `256` to prevent memory amplification DoS), and strips remaining CSI, charset (`\e(B`), and `\r` bytes.
- **`hv_normalize_screen`**: Additionally replays line-level Erase-in-Line (`\e[2K`, `\r\e[K`, `\e[0K`, `\e[1K`), Cursor Horizontal Absolute col-1 (`\e[G`, `\e[1G`), carriage-return overwrite (`\r`), and backspace (`\b`). `hv_pty_pump_until` checks raw, `hv_strip_ansi`, and `hv_normalize_screen` projections on every newly read chunk without forking subshells (`_hv_strip_ansi_var` / `_hv_normalize_screen_var`).

---

## 3. Refutation-Hardened Validation Traces & Forensics

Every validation trace enforces five layers of experimental control:
1. **`hv_provenance` / `hv_provenance_source`**: For executables, `hv_provenance` resolves bare `PATH` commands and unwraps `exec "..."` package-manager wrappers to record SHA-256 digests of both the entrypoint and underlying Mach-O/ELF binary alongside `--version`, `uname -srm`, `zsh --version`, and UTC timestamp. For sourced Zsh plugins and shell functions (non-executable `.zsh` files), `hv_provenance_source <file> <symbol> [version_flag]` hashes the source file directly and queries `<symbol> <version_flag>` inside a clean `zsh -f` subshell.
2. **`[CTRL-1]` Anti-Vacuity Subsystem Check**: Proves pre-seeded configuration activated the target mode (e.g. Vim `NORMAL` -> `'i'` -> `-- INSERT --` -> `Esc` -> `NORMAL`, or a clean-fixture baseline operation succeeding).
3. **`[CTRL-2]` Negative Control**: Proves non-submitting or invalid inputs do **not** bypass expected guards.
4. **`[CTRL-3]` Scope / Routing Restoration**: Proves exiting a transient mode restores prior keybinding or state scope (when applicable).
5. **`[TEST-*]` + `[SEAL]`**: Asserts observable defect/fix evidence, followed by `hv_assert_seal` (or `hv_assert_seal --no-pty` for non-interactive batch CLI reproducers that never spawn `hv_pty_start`).

### Tri-State Exit Code Contract

| Exit Code | Token | Meaning |
| :---: | :--- | :--- |
| `0` | `REMEDIATED` | All experimental controls and `[SEAL]` passed; target defect is verified fixed. |
| `1` | `REPRODUCED` | All experimental controls and `[SEAL]` passed; target defect reproduced cleanly. |
| `2` | `CONTROL_FAIL` | Precondition, binary lookup, TUI boot, negative control, or `[SEAL]` check failed. |
| `130` / `143` | `INT` / `TERM` | Interrupted by signal after completing hermetic process-group & temp-dir teardown. |

### Asciicast v2 (`.cast`) Recording & `CONTROL_FAIL` Forensics
- **Session Recording (`HV_RECORD_CAST=<path.cast>`)**: Writes an asciicast v2 header (`{"version":2,"width":120,"height":35,...}`) on `hv_pty_start` and appends RFC 8259 JSON-escaped `[elapsed, "o", "..."]` and `[elapsed, "i", "..."]` events (escaping all control bytes `0x00..0x1f` and validating UTF-8 sequences byte-for-byte under `no_multibyte` so arbitrary binary bytes serialize safely as `\u00XX`).
- **Failure Diagnostics (`hv_fail_ctrl`)**: Automatically dumps `pty_tail_escaped` (last 512 raw bytes formatted via `hv_escape_bytes`), `pty_normalized` (last 10 normalized screen lines), and `log_tail` (last 20 lines of each `$HV_SESSION_REAL/*.log`) to `stderr` before cleanup. Setting `HV_ARTIFACTS_DIR=<dir>` preserves `pty.raw` and `*.log` after session removal; setting `HV_KEEP_ON_FAIL=1` retains `$HV_SESSION_REAL` (`KEPT_SESSION_DIR=...`) while still terminating child processes.

---

## 4. Modular Bundling, New-Issue Reporting, Closure Comments & Differential Validation

1. **Modular Source + Standalone Bundle ([`bin/hv-bundle`](../bin/hv-bundle))**:
   Author concise `.src.zsh` scripts sourcing `lib/hermetic_pty.zsh` (e.g. [`validate_issue_1579.src.zsh`](../validations/antigravity-cli-1579/validate_issue_1579.src.zsh)), then compile standalone zero-dependency scripts with `hv-bundle -o <out.zsh> <in.src.zsh>`. `hv-bundle --check` verifies byte-for-byte parity in `make lint` and CI.
2. **Hermetic New-Issue Reporting ([`bin/hv-issue-report`](../bin/hv-issue-report))**:
   Covers the **discovery & disclosure** stage of the issue lifecycle before any fix or issue number exists. Bundles the reproducer once, runs it in clean-room `env -i PATH="$PATH" zsh -f`, redacts host `$HOME` to `~` by default (`--redact-home` / `--no-redact-home`), and enforces the formally verified issue-report gates:
   - **Single-target mode**: accepts **only** `rc == 1` (`REPRODUCED` under passing controls + `[SEAL]`), rejecting both `rc == 0` (false bug reports, `exit 1`) and `rc >= 2` (`CONTROL_FAIL`, `exit 2`).
   - **Comparative mode (`-a` + `-b`)**: delegates to `hv-diff --mode report`, requiring passing baseline `A` (`rc_a == 0`) and failing subject `B` (`rc_b == 1`) before emitting a copy-pasteable GitHub issue body with replication commands and the verbatim standalone `<details>` script.
3. **Closure / Reproduction Issue Comments ([`bin/hv-closure-comment`](../bin/hv-closure-comment))**:
   Automatically bundles modular `.src.zsh` inputs into an ephemeral standalone `.zsh` script, runs that exact standalone artifact under `env -i PATH="$PATH" HV_PRESERVED_ORIG_HOME=... zsh -f`, aborts with `exit 2` if `rc >= 2` (`CONTROL_FAIL`), and emits a GFM report whose `<details>` block embeds the standalone script verbatim so anyone can copy-paste and run it outside the repository.
4. **Differential A/B Validation & Comparative Reporting ([`bin/hv-diff`](../bin/hv-diff))**:
   Bundles the script once and executes it identically against `-a <[label=]target_a>` and `-b <[label=]target_b>`, rejecting `rc_a >= 2 || rc_b >= 2` (`exit 2`). Default `--mode verify` classifies `1 -> 0` (`VERIFIED FIX`), `0 -> 1` (`REGRESSION DETECTED`), `0 -> 0` (`CONTINUITY VERIFIED`), or `1 -> 1` (`UNRESOLVED`); `--mode report` enforces `0 -> 1` (`BASELINE PASS -> SUBJECT REPRODUCED`) and emits a ready-to-file GitHub Differential Issue Report (`exit 0`).

---

## 5. Lean 4 Formal Verification Suite ([`lean/`](../lean/))

All four core invariants of `zsh-hermetic-validate` are formalized and 100% kernel-verified in Lean 4 (`leanprover/lean4:v4.36.0`, zero external dependencies, zero `sorry`, `admit`, `unsafe`, `partial`, or custom `axiom` declarations):

| Lean 4 File | Primary Definitions & Theorems | Shell Invariant Verified (`lib/hermetic_pty.zsh` & `bin/*`) |
| :--- | :--- | :--- |
| [`lean/HermeticValidate/Verdict.lean`](../lean/HermeticValidate/Verdict.lean) | `RunEvidence`, `Verdict`, `DiffOutcome`, `evaluate_total_and_disjoint`, `exitCode_injective`, `remediated_sound`, `reproduced_sound`, `closureGate_rejects_controlFail`, `closureGate_rejects_ge_two`, `issueReportGate_iff_reproduced`, `issueReportGate_implies_valid_controls_and_defect`, `diffIssueReportGate_iff_regression`, `diffIssueReportGate_implies_baseline_passes_subject_fails`, `verifiedFix_sound`, `regression_sound`, `diff_invalidControl_iff`, `verifiedFix_implies_valid_controls_and_flip` | Proves `REMEDIATED` (`0`) and `REPRODUCED` (`1`) both require all experimental controls and `[SEAL]` to hold; `hv-issue-report` emits iff `REPRODUCED` (`1`); `hv-diff --mode report` emits iff baseline passes (`0`) and subject reproduces (`1`); any broken control or seal leak forces `CONTROL_FAIL` (`2`), unconditionally rejected across all CLI gates |
| [`lean/HermeticValidate/QueryScanner.lean`](../lean/HermeticValidate/QueryScanner.lean) | `QueryKind`, `ScanState` (19 states), `stepByte`, `feedChunk_append`, `feedChunks_flatten`, `feedSingleBytes_eq_feedChunk`, `replyStream_partition_invariant`, `utf8_high_bytes_preserve_idle`, `all_wire_forms_recognized`, `composite_torture_single_byte_exact` | Proves `_hv_scan_queries` in `hv_pty_pump_until` is a chunk-split homomorphism (`feedChunks s chunks = feedChunk s chunks.flatten`): arbitrary `zpty -r` 1-byte splits, back-to-back bursts, aborted prefixes (`\e]10;?\e[6n`), and UTF-8 `0x80..0xff` glyphs (`●`, `─`) produce exact 1-to-1 replies with zero duplicates |
| [`lean/HermeticValidate/AnsiNormalizer.lean`](../lean/HermeticValidate/AnsiNormalizer.lean) | `NormState`, `parseCufCount_bounds`, `stepNorm_esc_cr_free`, `normalize_ground_esc_free`, `normalize_plain_preserved`, `normalize_plain_idempotent`, `normalize_append`, `cuf_and_lipgloss_strip_verified` | Proves `hv_strip_ansi` eliminates all `0x1b` (`\e`) and `0x0d` (`\r`) bytes, expands `\e[<N>C` strictly within `1..256` spaces (DoS bound), preserves plain UTF-8/ASCII text identically, and satisfies `normalizeBytes (normalizeBytes xs) = normalizeBytes xs` |
| [`lean/HermeticValidate/TreeSeal.lean`](../lean/HermeticValidate/TreeSeal.lean) | `StatMeta`, `FsNode`, `shallow_snapshot_unsound`, `stat_only_subsecond_unsound`, `deepTreeSnapshotAt_append_inj`, `deep_snapshot_sound` | Exhibits concrete `.config/tui-client/settings.json` witness trees proving `shallowDirSnapshot` and metadata-only walks miss in-place/sub-second leaks, and proves via prefix-free Polish deserialization that `deepTreeSnapshot t1 = deepTreeSnapshot t2 <-> t1 = t2` |
