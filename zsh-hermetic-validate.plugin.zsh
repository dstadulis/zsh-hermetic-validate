# zsh-hermetic-validate.plugin.zsh — Hermetic CLI/TUI validation toolkit for Zsh
# Compatible with Oh My Zsh, Antidote, Zinit, Sheldon, Znap, Zgenom, and direct `source`.
# SPDX-License-Identifier: MIT
#
# Zsh Plugin Standard compliance (`ZERO`, `PMSPEC`, `*_plugin_unload`):
# https://wiki.zshell.dev/community/zsh_plugin_standard

() {
  emulate -L zsh
  setopt extended_glob warn_create_global typeset_silent no_short_loops

  local src="${ZERO:-}"
  [[ -n "$src" && -f "$src" ]] || src="${(%):-%x}"
  [[ -n "$src" && -f "$src" ]] || src="${${funcsourcetrace[1]:-}%:[0-9]*}"
  [[ -n "$src" && -f "$src" ]] || src="${${funcfiletrace[1]:-}%:[0-9]*}"
  [[ -n "$src" && -f "$src" ]] || src="${funcstack[2]:-$0}"
  [[ "$src" == /* ]] || src="$PWD/$src"

  typeset -gx HV_ROOT_DIR="${src:A:h}"
  typeset -gx HV_LIB_PATH="$HV_ROOT_DIR/lib/hermetic_pty.zsh"
  typeset -gU path fpath

  local bin_dir="$HV_ROOT_DIR/bin"
  local comp_dir="$HV_ROOT_DIR/completions"

  if [[ "${path[(Ie)$bin_dir]}" == 0 ]]; then
    path=("$bin_dir" "${path[@]}")
  fi

  if [[ "${PMSPEC:-}" != *f* && "${fpath[(Ie)$comp_dir]}" == 0 ]]; then
    fpath=("$comp_dir" "${fpath[@]}")
  fi

  autoload -Uz \
    _hv-bundle \
    _hv-closure-comment \
    _hv-diff \
    _hv-issue-report

  # Register tab completions without forcing compinit if not yet initialized.
  if (( $+functions[compdef] )); then
    compdef _hv-bundle hv-bundle
    compdef _hv-closure-comment hv-closure-comment
    compdef _hv-diff hv-diff
    compdef _hv-issue-report hv-issue-report
  elif (( $+parameters[_comps] )); then
    _comps[hv-bundle]=_hv-bundle
    _comps[hv-closure-comment]=_hv-closure-comment
    _comps[hv-diff]=_hv-diff
    _comps[hv-issue-report]=_hv-issue-report
  fi
}

zsh_hermetic_validate_plugin_unload() {
  emulate -L zsh
  setopt extended_glob warn_create_global typeset_silent no_short_loops

  if [[ -n "${HV_ROOT_DIR:-}" ]]; then
    local bin_dir="$HV_ROOT_DIR/bin"
    local comp_dir="$HV_ROOT_DIR/completions"
    path=("${(@)path:#$bin_dir}")
    fpath=("${(@)fpath:#$comp_dir}")
  fi

  local cmd fn body
  for cmd in hv-bundle hv-closure-comment hv-diff hv-issue-report; do
    fn="_${cmd}"
    if (( $+parameters[_comps] )) && [[ "${_comps[$cmd]:-}" == "$fn" ]]; then
      unset "_comps[$cmd]"
    fi
    if (( $+functions[$fn] )); then
      body="${functions[$fn]}"
      if [[ "$body" == *"autoload"* || "$body" == *"_arguments"* ]]; then
        unfunction -- "$fn" 2>/dev/null || true
      fi
    fi
  done

  if (( $+functions[_hv_diff_bin_target] )) && [[ "${functions[_hv_diff_bin_target]}" == *"_alternative"* ]]; then
    unfunction -- _hv_diff_bin_target 2>/dev/null || true
  fi
  if (( $+functions[_hv_issue_report_target] )) && [[ "${functions[_hv_issue_report_target]}" == *"_alternative"* ]]; then
    unfunction -- _hv_issue_report_target 2>/dev/null || true
  fi

  unset HV_ROOT_DIR HV_LIB_PATH
  unfunction -- zsh_hermetic_validate_plugin_unload 2>/dev/null || true
}
