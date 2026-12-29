#!/usr/bin/env zsh
# uninstall.sh — Cleanly remove symlinks created by ./install.sh.
# SPDX-License-Identifier: MIT

emulate -L zsh
setopt errexit nounset pipefail extended_glob

export PATH="${PATH:+$PATH:}/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

readonly REPO_DIR="${0:A:h}"
readonly -a HV_BINS=(hv-bundle hv-closure-comment hv-diff hv-issue-report)
readonly -a HV_COMPS=(_hv-bundle _hv-closure-comment _hv-diff _hv-issue-report)

usage() {
  cat <<'EOF'
Usage: ./uninstall.sh [options]

Cleanly removes `zsh-hermetic-validate` symlinks pointing into this repository:
  - With `--prefix <dir>`: removes `<dir>/bin/{hv-bundle,hv-closure-comment,hv-diff,hv-issue-report}`
    and `<dir>/share/zsh/site-functions/{_hv-bundle,_hv-closure-comment,_hv-diff,_hv-issue-report}`
  - With `--omz`: removes `$ZSH_CUSTOM/plugins/zsh-hermetic-validate`
  - Without `--prefix` or `--omz`: removes repository symlinks from Oh My Zsh
    (`$ZSH_CUSTOM`) and/or `~/.local/{bin,share/zsh/site-functions}`

Options:
      --prefix <dir>   Remove CLI and completion symlinks under <dir>
      --omz            Remove $ZSH_CUSTOM/plugins/zsh-hermetic-validate symlink
      --no-omz         Skip Oh My Zsh symlink removal
  -n, --dry-run        Print planned actions without modifying the filesystem
  -h, --help           Show this help message and exit
EOF
}

resolve_omz_root() {
  local home_dir="$1"
  if [[ -n "${ZSH:-}" && -d "$ZSH" ]]; then
    print -r -- "$ZSH"
  else
    print -r -- "$home_dir/.oh-my-zsh"
  fi
}

integer dry_run=0
integer explicit_omz=0
integer no_omz=0
prefix_override=""

while (( $# > 0 )); do
  case "$1" in
    --prefix)
      shift
      (( $# > 0 )) && [[ -n "$1" ]] || { print -u2 -r -- "uninstall.sh: --prefix requires a directory argument"; exit 2; }
      prefix_override="$1"
      ;;
    --prefix=*)
      prefix_override="${1#--prefix=}"
      [[ -n "$prefix_override" ]] || { print -u2 -r -- "uninstall.sh: --prefix requires a directory argument"; exit 2; }
      ;;
    --omz)
      explicit_omz=1
      ;;
    --no-omz)
      no_omz=1
      ;;
    -n|--dry-run)
      dry_run=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      print -u2 -r -- "uninstall.sh: unknown option: $1"
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if (( explicit_omz && no_omz )); then
  print -u2 -r -- "uninstall.sh: --omz and --no-omz are mutually exclusive"
  exit 2
fi

remove_if_ours() {
  local target_path="$1"
  if [[ -L "$target_path" ]]; then
    local resolved="${target_path:A}"
    if [[ "$resolved" == "$REPO_DIR" || "$resolved" == "$REPO_DIR"/* ]]; then
      if (( dry_run )); then
        print -r -- "[dry-run] rm -f -- $target_path"
      else
        rm -f -- "$target_path"
        print -r -- "==> Removed $target_path"
      fi
    fi
  fi
}

prune_empty_dir() {
  local dir_path="$1"
  [[ -d "$dir_path" && ! -L "$dir_path" ]] || return 0
  if (( dry_run )); then
    return 0
  fi
  rmdir -- "$dir_path" 2>/dev/null || true
}

uninstall_prefix_layout() {
  local prefix_dir="${1:a}"
  local bin_dir="$prefix_dir/bin"
  local comp_dir="$prefix_dir/share/zsh/site-functions"
  local item

  for item in "${HV_BINS[@]}"; do
    remove_if_ours "$bin_dir/$item"
  done

  for item in "${HV_COMPS[@]}"; do
    remove_if_ours "$comp_dir/$item"
  done

  prune_empty_dir "$bin_dir"
  prune_empty_dir "$comp_dir"
  prune_empty_dir "$prefix_dir/share/zsh"
  prune_empty_dir "$prefix_dir/share"
}

uninstall_omz_plugin() {
  local home_dir="${HOME:-~}"
  local omz_root
  omz_root="$(resolve_omz_root "$home_dir")"
  local omz_custom="${ZSH_CUSTOM:-$omz_root/custom}"
  local plugin_dst="$omz_custom/plugins/zsh-hermetic-validate"

  remove_if_ours "$plugin_dst"
  prune_empty_dir "$omz_custom/plugins"
}

if [[ -n "$prefix_override" ]]; then
  (( explicit_omz )) && uninstall_omz_plugin
  uninstall_prefix_layout "$prefix_override"
elif (( explicit_omz )); then
  uninstall_omz_plugin
else
  if (( ! no_omz )); then
    uninstall_omz_plugin
  fi
  if [[ -z "${ZSH_CUSTOM:-}" ]]; then
    home_dir="${HOME:-~}"
    uninstall_prefix_layout "$home_dir/.local"
  fi
fi

print -r -- "==> zsh-hermetic-validate uninstallation complete."
