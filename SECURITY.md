# Security Policy

## Supported Versions

| Version | Supported |
| :--- | :---: |
| `0.2.x` | Yes |
| `< 0.2.0` | No |

## Reporting a Vulnerability

Please **do not** report security vulnerabilities through public GitHub issues or pull requests.

Instead, report suspected vulnerabilities privately through
[GitHub Private Vulnerability Reporting](https://github.com/dstadulis/zsh-hermetic-validate/security/advisories/new).

Please include:

1. Affected component(s) (`lib/hermetic_pty.zsh`, `bin/hv-*`, `completions/_hv-*`, `install.sh` / `uninstall.sh`, `zsh-hermetic-validate.plugin.zsh`, or `Makefile` / CI workflows).
2. Operating system, Zsh version (`zsh --version`), and minimal clean-room reproduction (`env -i PATH="$PATH" zsh -f ...`).
3. Security impact (e.g., arbitrary code execution via glob qualifiers or arithmetic expansion, TOCTOU temp-file/symlink race, host filesystem seal bypass, or process leak).

We aim to acknowledge reports within **72 hours** and provide a remediation plan or coordinated release within **14 days**.

## Security Architecture & Hardening Baseline

`zsh-hermetic-validate` enforces defence-in-depth across its shell runtime, installers, and CI pipeline:

- **Isolated `0700` Session Workspaces & `0600` Temp Files**: Sessions allocate `0700` `mktemp -d` workspaces with canonical `:A` path resolution, redirect `HOME`, `ZDOTDIR`, `TMPDIR`, and `XDG_*`, and create temporary files exclusively with `0600` permissions (never predictable `*.tmp.$$` paths).
- **Zsh Metacharacter & Glob-Qualifier ACE Protection**: All dynamic glob expansions disable `bare_glob_qual` and `brace_ccl`, dynamic associative lookups avoid arithmetic evaluation contexts, and `zpty` launches target argv through a zero-argument launcher function rather than `eval`.
- **Symlink-Verified Install & Uninstall**: `install.sh` never weakens permissions on pre-existing user directories, and `uninstall.sh` verifies `-L` symlink status plus canonical `:A` target ownership inside the repository before unlinking.
- **Recursive SHA-256 Host-Tree Seal**: `hv_stat_snapshot` and `hv_assert_seal` verify both recursive inode metadata and regular-file SHA-256 digests (`<= 1 MiB`), backed by Lean 4 formal proofs in [`lean/`](lean/).
- **Supply-Chain-Hardened CI**: GitHub Actions workflows pin external actions to full 40-character commit SHAs, enforce `permissions: { contents: read }` and `persist-credentials: false`, and prohibit `${{ ... }}` interpolation inside `run:` shell blocks.
