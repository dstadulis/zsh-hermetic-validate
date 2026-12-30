#!/usr/bin/env zsh
# install.sh — Idempotent symlink installer for zsh-hermetic-validate.
# SPDX-License-Identifier: MIT

emulate -L zsh
setopt errexit nounset pipefail extended_glob

export PATH="${PATH:+$PATH:}/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

readonly REPO_DIR="${0:A:h}"
readonly -a HV_BINS=(hv-bundle hv-closure-comment hv-diff hv-issue-report)
readonly -a HV_COMPS=(_hv-bundle _hv-closure-comment _hv-diff _hv-issue-report)

usage() {
  cat <<'EOF'
Usage: ./install.sh [options]

Idempotently symlinks `zsh-hermetic-validate` CLI tools, Zsh completions,
or the Oh My Zsh custom plugin from this repository:
  - With `--prefix <dir>`: links `<dir>/bin/{hv-bundle,hv-closure-comment,hv-diff,hv-issue-report}`
    and `<dir>/share/zsh/site-functions/{_hv-bundle,_hv-closure-comment,_hv-diff,_hv-issue-report}`
  - With `--omz` or when Oh My Zsh (`$ZSH_CUSTOM`) is present (and `--prefix` is
    not set): links `$ZSH_CUSTOM/plugins/zsh-hermetic-validate`
  - Otherwise falls back to `~/.local/bin` and `~/.local/share/zsh/site-functions`

Options:
      --prefix <dir>   Install CLI and completion symlinks under <dir>
      --omz            Link repository into $ZSH_CUSTOM/plugins/zsh-hermetic-validate
      --no-omz         Skip Oh My Zsh auto-detection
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
      (( $# > 0 )) && [[ -n "$1" ]] || { print -u2 -r -- "install.sh: --prefix requires a directory argument"; exit 2; }
      prefix_override="$1"
      ;;
    --prefix=*)
      prefix_override="${1#--prefix=}"
      [[ -n "$prefix_override" ]] || { print -u2 -r -- "install.sh: --prefix requires a directory argument"; exit 2; }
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
      print -u2 -r -- "install.sh: unknown option: $1"
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if (( explicit_omz && no_omz )); then
  print -u2 -r -- "install.sh: --omz and --no-omz are mutually exclusive"
  exit 2
fi

link_item() {
  local src="$1" dst="$2"
  if [[ -L "$dst" ]]; then
    local existing_target="${dst:A}"
    local existing_raw=""
    existing_raw="$(readlink "$dst" 2>/dev/null || true)"
    if [[ "$existing_target" != "$REPO_DIR" && "$existing_target" != "$REPO_DIR"/* && "$existing_raw" != "$REPO_DIR" && "$existing_raw" != "$REPO_DIR"/* ]]; then
      print -u2 -r -- "install.sh: refusing to overwrite foreign symlink: $dst"
      exit 1
    fi
  elif [[ -e "$dst" ]]; then
    print -u2 -r -- "install.sh: refusing to overwrite non-symlink path: $dst"
    exit 1
  fi
  if (( dry_run )); then
    print -r -- "[dry-run] mkdir -p ${dst:h}"
    print -r -- "[dry-run] ln -sfn $src $dst"
    return 0
  fi
  # Create missing leaf directories without altering permissions on pre-existing user directories.
  mkdir -p -- "${dst:h}"
  ln -sfn -- "$src" "$dst"
  print -r -- "==> Linked $dst -> $src"
}

install_prefix_layout() {
  local prefix_dir="${1:a}"
  local bin_dir="$prefix_dir/bin"
  local comp_dir="$prefix_dir/share/zsh/site-functions"
  local item

  for item in "${HV_BINS[@]}"; do
    link_item "$REPO_DIR/bin/$item" "$bin_dir/$item"
  done

  for item in "${HV_COMPS[@]}"; do
    link_item "$REPO_DIR/completions/$item" "$comp_dir/$item"
  done
}

install_omz_plugin() {
  local home_dir="${HOME:-~}"
  local omz_root
  omz_root="$(resolve_omz_root "$home_dir")"
  local omz_custom="${ZSH_CUSTOM:-$omz_root/custom}"
  local plugin_dst="$omz_custom/plugins/zsh-hermetic-validate"

  link_item "$REPO_DIR" "$plugin_dst"
  print -r -- "==> Ensure 'zsh-hermetic-validate' is enabled in plugins=(...) in ~/.zshrc"
}

integer do_prefix=0
integer do_omz=0
target_prefix=""

if [[ -n "$prefix_override" ]]; then
  do_prefix=1
  target_prefix="$prefix_override"
  (( explicit_omz )) && do_omz=1
elif (( explicit_omz )); then
  do_omz=1
else
  home_dir="${HOME:-~}"
  omz_root="$(resolve_omz_root "$home_dir")"
  omz_custom="${ZSH_CUSTOM:-$omz_root/custom}"
  if (( ! no_omz )) && [[ -n "${ZSH_CUSTOM:-}" || -d "$omz_custom" || -d "$omz_root" ]]; then
    do_omz=1
  else
    do_prefix=1
    target_prefix="$home_dir/.local"
  fi
fi

if (( do_omz )); then
  install_omz_plugin
fi

if (( do_prefix )); then
  install_prefix_layout "$target_prefix"
fi

print -r -- "==> zsh-hermetic-validate installation complete."
