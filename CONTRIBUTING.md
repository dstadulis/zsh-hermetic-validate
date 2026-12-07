# Contributing to `zsh-hermetic-validate`

Thank you for contributing to `zsh-hermetic-validate`! Every contribution helps keep interactive CLI/TUI validation deterministic, self-contained, and hermetically isolated.

## Prerequisites

- **Zsh**: `>= 5.8` with standard modules (`zsh/zpty`, `zsh/zselect`, `zsh/parameter`, `zsh/datetime`, `zsh/system`)
- **OS**: macOS `12+` or Linux (`Ubuntu 22.04+`, `Debian 12+`, `Fedora`, `NixOS`)
- **Python 3**: Used only by `make lint` and CI checks (zero runtime dependency in `lib/` or `bin/`)
- **Lean 4 (optional, for formal proofs)**: `leanprover/lean4:v4.36.0` via [`elan`](https://github.com/leanprover/elan) (pinned in [`lean-toolchain`](lean-toolchain) and [`lean/lean-toolchain`](lean/lean-toolchain))

## Design & Security Invariants

1. **Zero External Runtime Dependencies**: Runtime library code ([`lib/hermetic_pty.zsh`](lib/hermetic_pty.zsh)) and CLI utilities ([`bin/`](bin/)) must execute cleanly under `env -i PATH="$PATH" zsh -f` without Python, Expect, tmux, or Node.js.
2. **Hermetic Host Isolation**: Tests and validators must operate strictly inside `0700` temporary session directories (`mktemp -d`), create temporary files with `0600` permissions, clean up process groups on `EXIT`/`INT`/`TERM`, and pass recursive SHA-256 `[SEAL]` checks.
3. **Zsh Option & Glob Safety**:
   - Guard any `$~var` / `${~var}` glob pattern expansion with `setopt local_options no_bare_glob_qual no_brace_ccl`.
   - Never evaluate dynamic subscripts inside arithmetic contexts (`(( assoc[$key] ))`).
   - Guard completion functions (`completions/_*`) against `KSH_ARRAYS` (`emulate -L zsh; setopt local_options "${_comp_options[@]}"` or `setopt local_options no_ksh_arrays`).
4. **SPDX & Privacy Hygiene**:
   - Include `# SPDX-License-Identifier: MIT` (or `-- SPDX-License-Identifier: MIT` in `.lean` files) in every code, build, config, and completion file.
   - Never commit real workstation home paths, local hostnames, personal credentials, or unredacted environment dumps.
5. **Single-File `zsh -n` Linting**: Always invoke `zsh -n` one file per process (`for f in ...; do zsh -f -o no_bg_nice -n "$f" || exit 1; done`), because multi-file `zsh -n f1 f2` parses only `f1`.

## Local Verification Workflow

Before opening a pull request, run the full verification gate from the repository root:

```sh
# Run single-file syntax lint, executable bit checks, bundle parity, unit tests,
# .zwc compile/clean round-trip, and Lean 4 formal proof verification
make check

# If modifying lib/hermetic_pty.zsh or a modular *.src.zsh validator, re-bundle:
make bundle
./bin/hv-bundle --check validations/antigravity-cli-1579/validate_issue_1579.src.zsh
```

Ensure `git status --porcelain` is empty after `make check`.

## Commit & Pull Request Guidelines

- Write clear, imperative commit subjects (`<= 72` chars) followed by a concise multi-line body explaining *why* the change is needed and how it was verified.
- Keep each commit independently buildable and bisect-safe (`make lint && make test` must pass at every commit in a series).
- If modifying core tri-state verdict logic, streaming terminal query scanning, ANSI normalization, or recursive tree sealing, update the corresponding Lean 4 proofs under [`lean/HermeticValidate/`](lean/HermeticValidate/) and tests in [`tests/run_tests.zsh`](tests/run_tests.zsh).

## License

By contributing to `zsh-hermetic-validate`, you agree that your contributions will be licensed under the [MIT License](LICENSE).
