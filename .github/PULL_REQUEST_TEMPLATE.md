## Summary

<!-- Concisely describe what changed and why. -->

## Verification Checklist

- [ ] `make check` (`lint`, `test`, `zcompile`, `clean`, `lean`) passes locally with exit code `0`
- [ ] `./bin/hv-bundle --check` confirms zero drift on bundled standalone validators
- [ ] New/modified source, build, config, completion, and `.lean` files include `SPDX-License-Identifier: MIT`
- [ ] Zsh changes preserve `env -i PATH="$PATH" zsh -f` clean-room execution, `no_bare_glob_qual` safety, and `KSH_ARRAYS`-safe completions
- [ ] Zero personal home paths, `.local` hostnames, tokens, or workstation fingerprints appear in files or commit messages
