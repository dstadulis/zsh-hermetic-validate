**Verified fixed (`REMEDIATED`)** in `1.5.15` (`Darwin 25.5.0 arm64`, binary SHA-256 `8097b24de18aba93324ee24d0d3f060906c58ba58562f4f1bd66f380906056a2`, entrypoint SHA-256 `a477d834149ce5b8`, `zsh 5.9`, script SHA-256 `909ec1863170c7c7`) — #1579 is ready to close.

Under `"editorMode": "vim"` inside a hermetically sealed `zsh/zpty` TUI session, bare `Enter` (`0x0d`) immediately executes `!` shell commands entered from both `ScopeVimInsert` and `ScopeVimNormal`, while `Ctrl+J` (`0x0a`, `KeyInsertNewline`) negatively-controlled inserts a newline without executing and `ResetVimRouting()` restores Vim modal scope after both `Esc`-cancel and command completion.

### Captured Trace (`env -i PATH="$PATH" zsh -f validate_issue_1579.zsh`)

```text
=== PROVENANCE ===
timestamp_utc     : 2026-12-07T23:19:00Z
os_arch           : Darwin 25.5.0 arm64
zsh_version       : zsh 5.9 (arm64-apple-darwin25.0)
client_entrypoint : /opt/homebrew/bin/agy -> /opt/homebrew/Caskroom/antigravity-cli/1.5.15,5514532022517760/.homebrew-command-wrappers/agy
entrypoint_sha256 : a477d834149ce5b8e93c981b8cc2eef7b56175d2b09c5dadb5347559b8bb83d1
client_binary     : /opt/homebrew/Caskroom/antigravity-cli/1.5.15,5514532022517760/antigravity
client_sha256     : 8097b24de18aba93324ee24d0d3f060906c58ba58562f4f1bd66f380906056a2
client_version    : 1.5.15
session_dir       : /private/tmp/agy-1579.BD6kfmXZQL

=== EXECUTION TRACE (editorMode="vim", vimInsertFirst=false) ===
[CTRL-1] vim_modal_active   : PASS | startup="? for shortcuts" (NORMAL) -> 'i' (0x69) -> "-- INSERT --" -> Esc (0x1b) -> NORMAL
[CTRL-2] neg_newline_noexec : PASS | '!' -> "activated bash mode" -> Ctrl+J (0x0a KeyInsertNewline) -> neg.out absent -> Esc (0x1b) cancel -> neg.out absent
[CTRL-3] reset_vim_routing  : PASS | post-cancel 'i' (0x69) -> "-- INSERT --" (ScopeVimInsert restored)
[TEST-1] enter_from_insert  : PASS | '!' in ScopeVimInsert -> bare Enter (0x0d) -> pty_exec_bullet=true | ins.out="INS:agy-1579.BD6kfmXZQL:/private/tmp/agy-1579.BD6kfmXZQL"
[TEST-2] enter_from_normal  : PASS | '!' in ScopeVimNormal -> bare Enter (0x0d) -> pty_exec_bullet=true | nrm.out="NRM:agy-1579.BD6kfmXZQL:/private/tmp/agy-1579.BD6kfmXZQL" | post-exec 'i' -> "-- INSERT --"
[SEAL]   hermetic_cleanup   : PASS | session_removed=true pty_procs_alive=false host_state_untouched=true

VERDICT: PASS (REMEDIATED) — google-antigravity/antigravity-cli#1579 verified fixed in agy 1.5.15 (bare Enter 0x0d executes ! shell commands under editorMode="vim").
```

<details>
<summary>Hermetic <code>zsh -f</code> validation script (<code>env -i PATH="$PATH" zsh -f validate_issue_1579.zsh</code> · SHA-256 <code>909ec1863170c7c7ed096e7036f43eeeaf72c88e796d763a0f56d363c8fa46c7</code>)</summary>

```zsh
#!/usr/bin/env zsh
# SPDX-License-Identifier: MIT
# Hermetic zsh -f validation & trace for google-antigravity/antigravity-cli#1579
emulate -LR zsh
setopt errexit nounset pipefail no_aliases extendedglob no_bg_nice

# --- BEGIN INLINED lib/hermetic_pty.zsh (SHA-256: 00f62d84b1a30cad50685164f0d38060090d9eebffea3d3d0c80b5bce64afe20) ---
# SPDX-License-Identifier: MIT
# lib/hermetic_pty.zsh — Pure `zsh -f` hermetic PTY TUI validation library.
#
# Designed to be sourced inside `env -i PATH="$PATH" zsh -f` scripts (or bundled
# standalone via `hv-bundle`) with zero Python, Expect, or external harness
# dependencies. Relies exclusively on built-in `zsh/parameter`, `zsh/zpty`,
# `zsh/zselect`, `zsh/datetime`, and `zsh/system` modules.

# === BEGIN HERMETIC_PTY_LIB ===
(( ${_HV_LIB_LOADED:-0} )) && return 0
typeset -g _HV_LIB_LOADED=1

setopt extendedglob no_bg_nice
zmodload zsh/parameter zsh/zpty zsh/zselect zsh/datetime zsh/system

typeset -g _HV_STD_PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export PATH="${PATH:+$PATH:}$_HV_STD_PATH"

typeset -g HV_DEFAULT_SCRUB_GLOB='(ANTIGRAVITY_*|AGY_*|GEMINI_*|GOOGLE_*|JETSKI_*|GCLOUD_*|CLOUDSDK_*|CLAUDE_*|ANTHROPIC_*|OPENAI_*|XDG_*|ZDOTDIR|BROWSER|NO_BROWSER|HTTP_PROXY|HTTPS_PROXY|ALL_PROXY|NO_PROXY|http_proxy|https_proxy|all_proxy|no_proxy|SSL_CERT_*|CURL_CA_BUNDLE|NODE_EXTRA_CA_CERTS|REQUESTS_CA_BUNDLE|DYLD_*|LD_*|PYTHONPATH|NODE_OPTIONS|GODEBUG|GOPATH|GOMODCACHE|CARGO_HOME|RUSTUP_HOME|TMUX*|STY|ITERM_*|TERM_PROGRAM*|KITTY_*|WEZTERM_*|GHOSTTY_*|COLORTERM|SSH_*|DISPLAY|WAYLAND_DISPLAY|DBUS_SESSION_BUS_ADDRESS|GNOME_KEYRING_*|GIT_*|GH_*|GITHUB_*)'

typeset -g HV_ORIG_HOME=""
typeset -g HV_ORIG_TMP=""
typeset -ga HV_HOST_WATCH_PATHS=()
typeset -g HV_HOST_SNAP_BEFORE=""
typeset -g _HV_STAT_STYLE=""

typeset -g HV_SESSION_DIR=""
typeset -g HV_SESSION_REAL=""
typeset -g HV_NONCE=""
typeset -g HV_CLEANED_UP=0
typeset -g HV_TRAP_ARMED=0
typeset -g _HV_FAILED=0
typeset -g _HV_ARTIFACTS_EXPORTED=0
typeset -gi _hv_exit_rc=0
typeset -gi _hv_sealing=0

typeset -g HV_RECORD_CAST="${HV_RECORD_CAST:-}"
typeset -g HV_ARTIFACTS_DIR="${HV_ARTIFACTS_DIR:-}"
typeset -g HV_KEEP_ON_FAIL="${HV_KEEP_ON_FAIL:-0}"
typeset -gF 6 _HV_CAST_T0=0

typeset -g HV_PTY_NAME="${HV_PTY_NAME:-hv_pty}"
typeset -g HV_PTY_ROWS="${HV_PTY_ROWS:-35}"
typeset -g HV_PTY_COLS="${HV_PTY_COLS:-120}"
typeset -g HV_PTY_WORKDIR=""
typeset -g HV_PTY_BUF=""
typeset -g _HV_PTY_LAST_RAW=""
typeset -g _HV_QUERY_TAIL=""
typeset -ga _HV_QUERY_REPLIES=()
typeset -g HV_CLIENT_PID=""
typeset -ga _HV_LAUNCH_ARGV=()

typeset -g HV_CLIENT_CMD=""
typeset -g HV_CLIENT_ENTRY=""
typeset -g HV_CLIENT_BINARY=""
typeset -g HV_ENTRY_SHA256=""
typeset -g HV_BINARY_SHA256=""
typeset -g HV_CLIENT_VERSION=""
typeset -g HV_TS_UTC=""
typeset -g HV_OS_ARCH=""
typeset -g HV_ZSH_VERSION=""

typeset -gA _HV_JSON_BYTE_MAP=()
typeset -gA _HV_ESC_BYTE_MAP=()
() {
  emulate -L zsh
  setopt local_options no_multibyte
  integer _i
  local _ch _jhex _xhex
  for (( _i = 0; _i < 256; _i++ )); do
    _ch="${(#)_i}"
    printf -v _jhex "\\\\u00%02x" "$_i"
    _HV_JSON_BYTE_MAP[$_ch]="$_jhex"
    if (( _i == 7 )); then
      _HV_ESC_BYTE_MAP[$_ch]='\a'
    elif (( _i == 8 )); then
      _HV_ESC_BYTE_MAP[$_ch]='\b'
    elif (( _i == 9 )); then
      _HV_ESC_BYTE_MAP[$_ch]='\t'
    elif (( _i == 10 )); then
      _HV_ESC_BYTE_MAP[$_ch]='\n'
    elif (( _i == 13 )); then
      _HV_ESC_BYTE_MAP[$_ch]='\r'
    elif (( _i == 27 )); then
      _HV_ESC_BYTE_MAP[$_ch]='\e'
    elif (( _i == 92 )); then
      _HV_ESC_BYTE_MAP[$_ch]='\\'
    elif (( _i >= 32 && _i <= 126 )); then
      _HV_ESC_BYTE_MAP[$_ch]="$_ch"
    else
      printf -v _xhex "\\\\x%02x" "$_i"
      _HV_ESC_BYTE_MAP[$_ch]="$_xhex"
    fi
  done
}

# Resolve a runnable Zsh executable path safely (ignoring directory-valued $ZSH such as Oh My Zsh).
_hv_resolve_zsh() {
  emulate -L zsh
  local PATH="${PATH:+$PATH:}$_HV_STD_PATH" cand
  for cand in "${ZSH_BIN:-}" "${ZSH:-}"; do
    [[ -n "$cand" ]] || continue
    if [[ "$cand" == */* ]]; then
      if [[ -f "$cand" && -x "$cand" ]]; then
        REPLY="$cand"
        return 0
      fi
    elif whence -p "$cand" >/dev/null 2>&1; then
      REPLY="$(whence -p "$cand")"
      return 0
    fi
  done
  if (( $+commands[zsh] )); then
    REPLY="${commands[zsh]}"
  else
    REPLY="$(whence -p zsh 2>/dev/null || true)"
    [[ -n "$REPLY" ]] || REPLY="zsh"
  fi
}

# Escape arbitrary raw byte strings into readable ASCII (\e, \r, \n, \t, \xXX).
hv_escape_bytes() {
  emulate -L zsh
  setopt local_options no_multibyte extended_glob
  local LC_ALL=C s="${1:-}"
  if [[ -z "$s" ]]; then
    print -r -- ""
    return 0
  fi
  local MATCH _c0=$'\x00' _c1f=$'\x1f' _c7f=$'\x7f' _cff=$'\xff'
  integer MBEGIN MEND
  s="${s//\\/\\\\}"
  s="${s//(#m)[${_c0}-${_c1f}${_c7f}-${_cff}]/${_HV_ESC_BYTE_MAP[$MATCH]}}"
  print -r -- "$s"
}

# Internal pure-zsh RFC 8259 JSON string escaper (populates REPLY; escapes all U+0000..U+001F control chars, UTF-8 & raw-byte safe).
_hv_json_escape() {
  emulate -L zsh
  setopt local_options no_multibyte extended_glob
  local LC_ALL=C s="${1:-}"
  if [[ -z "$s" ]]; then
    REPLY=""
    return 0
  fi
  local MATCH _b=$'\b' _f=$'\f' _n=$'\n' _r=$'\r' _t=$'\t' _e=$'\e'
  local _c0=$'\x00' _c1f=$'\x1f' _c7f=$'\x7f' _c80=$'\x80' _cff=$'\xff'
  integer MBEGIN MEND
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$_b/\\b}"
  s="${s//$_f/\\f}"
  s="${s//$_n/\\n}"
  s="${s//$_r/\\r}"
  s="${s//$_t/\\t}"
  s="${s//$_e/\\u001b}"
  # Escape all remaining bytes < 0x20 (U+0000..U+001F) and 0x7f as \u00XX per RFC 8259.
  if [[ "$s" == *[${_c0}-${_c1f}${_c7f}]* ]]; then
    s="${s//(#m)[${_c0}-${_c1f}${_c7f}]/${_HV_JSON_BYTE_MAP[$MATCH]}}"
  fi
  if [[ "$s" == *[${_c80}-${_cff}]* ]]; then
    local _xbf=$'\xbf' _xc2=$'\xc2' _xdf=$'\xdf' _xe0=$'\xe0' _xa0=$'\xa0'
    local _xe1=$'\xe1' _xec=$'\xec' _xed=$'\xed' _x9f=$'\x9f' _xee=$'\xee' _xef=$'\xef'
    local _xf0=$'\xf0' _x90=$'\x90' _xf1=$'\xf1' _xf3=$'\xf3' _xf4=$'\xf4' _x8f=$'\x8f'
    if [[ "$s" != ([${_c0}-${_c7f}]|[${_xc2}-${_xdf}][${_c80}-${_xbf}]|(${_xe0}[${_xa0}-${_xbf}]|[${_xe1}-${_xec}${_xee}-${_xef}][${_c80}-${_xbf}]|${_xed}[${_c80}-${_x9f}])[${_c80}-${_xbf}]|(${_xf0}[${_x90}-${_xbf}]|[${_xf1}-${_xf3}][${_c80}-${_xbf}]|${_xf4}[${_c80}-${_x8f}])[${_c80}-${_xbf}][${_c80}-${_xbf}])# ]]; then
      s="${s//(#m)[${_c80}-${_cff}]/${_HV_JSON_BYTE_MAP[$MATCH]}}"
    fi
  fi
  REPLY="$s"
}

# Internal asciicast v2 NDJSON event writer.
_hv_cast_event() {
  emulate -L zsh
  [[ -n "${HV_RECORD_CAST:-}" && -f "$HV_RECORD_CAST" && ! -L "$HV_RECORD_CAST" ]] || return 0
  local ev_type="$1" payload="$2" LC_NUMERIC=C
  local -F 6 now="$EPOCHREALTIME"
  (( ${_HV_CAST_T0:-0} == 0 )) && _HV_CAST_T0="$now"
  local -F 6 elapsed=$(( now - _HV_CAST_T0 ))
  (( elapsed < 0 )) && elapsed=0
  local REPLY=""
  _hv_json_escape "$payload"
  printf '[%.6f, "%s", "%s"]\n' "$elapsed" "$ev_type" "$REPLY" >> "$HV_RECORD_CAST"
}

# Optional clean-room self-re-exec bootstrap. Strips ambient process environment via
# `env -i` while preserving HV_PRESERVED_ORIG_HOME for host watch-path sealing and
# safe HV_* diagnostic controls.
#
# Usage (at top of validation script): hv_ensure_clean_env "$@"
hv_ensure_clean_env() {
  emulate -L zsh
  if (( ${_HV_CLEAN_ENV_BOOTSTRAPPED:-0} || ${HV_SKIP_REEXEC:-0} )); then
    return 0
  fi
  local PATH="${PATH:+$PATH:}$_HV_STD_PATH"
  local orig_home="${HV_PRESERVED_ORIG_HOME:-${HOME:-}}"
  local script_path="${ZSH_SCRIPT:-}"
  if [[ -z "$script_path" && ${#funcfiletrace[@]} -gt 0 ]]; then
    script_path="${funcfiletrace[-1]%:[0-9]*}"
  fi
  if [[ -z "$script_path" || ! -f "$script_path" ]]; then
    hv_fail_ctrl "hv_ensure_clean_env requires a re-executable script file (got '${script_path:-}')"
  fi
  [[ "$script_path" == /* ]] || script_path="$PWD/$script_path"

  local -a _env_args=(
    "PATH=$PATH"
  )
  [[ -n "${TMPDIR:-}" ]] && _env_args+=( "TMPDIR=$TMPDIR" )
  [[ -n "$orig_home" ]] && _env_args+=( "HV_PRESERVED_ORIG_HOME=$orig_home" )
  [[ -n "${HV_RECORD_CAST:-}" ]] && _env_args+=( "HV_RECORD_CAST=$HV_RECORD_CAST" )
  [[ -n "${HV_ARTIFACTS_DIR:-}" ]] && _env_args+=( "HV_ARTIFACTS_DIR=$HV_ARTIFACTS_DIR" )
  [[ -n "${HV_KEEP_ON_FAIL:-}" ]] && _env_args+=( "HV_KEEP_ON_FAIL=$HV_KEEP_ON_FAIL" )
  [[ -n "${HV_EXTRA_SCRUB_GLOB:-}" ]] && _env_args+=( "HV_EXTRA_SCRUB_GLOB=$HV_EXTRA_SCRUB_GLOB" )
  _env_args+=( "_HV_CLEAN_ENV_BOOTSTRAPPED=1" )

  local REPLY=""
  _hv_resolve_zsh
  exec env -i "${_env_args[@]}" "$REPLY" -f "$script_path" "$@"
}

# Compute SHA-256 digest of a file using shasum or sha256sum.
hv_sha256() {
  emulate -L zsh
  local PATH="${PATH:+$PATH:}$_HV_STD_PATH"
  local target="$1" out=""
  if whence -p shasum >/dev/null 2>&1; then
    out="$(shasum -a 256 -- "$target")"
  elif whence -p sha256sum >/dev/null 2>&1; then
    out="$(sha256sum -- "$target")"
  else
    print -u2 -r -- "CONTROL_FAIL: neither shasum nor sha256sum found on PATH"
    exit 2
  fi
  print -r -- "${out%% *}"
}

# Capture deep recursive metadata + SHA-256 content digest snapshot across watched
# host paths (`mtime:ctime:size:mode:ino:path` + regular-file digests <= 1 MiB)
# sorted deterministically under LC_ALL=C to detect nested in-place mutations.
hv_stat_snapshot() {
  emulate -L zsh
  setopt local_options extended_glob null_glob
  (( ${#HV_HOST_WATCH_PATHS[@]} == 0 )) && return 0

  local PATH="${PATH:+$PATH:}$_HV_STD_PATH"
  local -a entries=() reg_files=() _sub=() _rsub=() _dirs=() _bad_dirs=()
  local p _d _rf
  for p in "${HV_HOST_WATCH_PATHS[@]}"; do
    [[ -e "$p" || -L "$p" ]] || continue
    if [[ -d "$p" && ! -L "$p" ]]; then
      [[ -r "$p" ]] || continue
      entries+=( "$p" )
      _dirs=(); _dirs=( "$p"/**/*(DN/) ) 2>/dev/null || true
      _bad_dirs=()
      for _d in "${_dirs[@]}"; do
        [[ -r "$_d" ]] || _bad_dirs+=( "$_d" )
      done
      _sub=(); _sub=( "$p"/**/*(DN) ) 2>/dev/null || true
      (( ${#_bad_dirs[@]} > 0 )) && _sub=( "${_sub:|_bad_dirs}" )
      entries+=( "${_sub[@]}" )
      _rsub=(); _rsub=( "$p"/**/*(DN.L-1048577) ) 2>/dev/null || true
      for _rf in "${_rsub[@]}"; do
        [[ -r "$_rf" ]] && reg_files+=( "$_rf" )
      done
    else
      entries+=( "$p" )
      _rsub=(); _rsub=( "$p"(N.L-1048577) ) 2>/dev/null || true
      for _rf in "${_rsub[@]}"; do
        [[ -r "$_rf" ]] && reg_files+=( "$_rf" )
      done
    fi
  done

  (( ${#entries[@]} == 0 )) && return 0
  LC_ALL=C entries=( "${(@ou)entries}" )
  (( ${#reg_files[@]} > 0 )) && LC_ALL=C reg_files=( "${(@ou)reg_files}" )

  if [[ -z "${_HV_STAT_STYLE:-}" ]]; then
    if stat -f '%m' / >/dev/null 2>&1; then
      _HV_STAT_STYLE="bsd"
    else
      _HV_STAT_STYLE="gnu"
    fi
  fi

  integer i n=${#entries[@]}
  for (( i = 1; i <= n; i += 500 )); do
    if [[ "$_HV_STAT_STYLE" == "bsd" ]]; then
      stat -f '%m:%c:%z:%p:%i:%N' -- "${entries[@]:$((i-1)):500}" 2>/dev/null || true
    else
      stat -c '%Y:%Z:%s:%f:%i:%n' -- "${entries[@]:$((i-1)):500}" 2>/dev/null || true
    fi
  done

  integer rn=${#reg_files[@]}
  if (( rn > 0 )); then
    if whence -p shasum >/dev/null 2>&1; then
      for (( i = 1; i <= rn; i += 500 )); do
        shasum -a 256 -- "${reg_files[@]:$((i-1)):500}" 2>/dev/null || true
      done
    elif whence -p sha256sum >/dev/null 2>&1; then
      for (( i = 1; i <= rn; i += 500 )); do
        sha256sum -- "${reg_files[@]:$((i-1)):500}" 2>/dev/null || true
      done
    else
      print -u2 -r -- "CONTROL_FAIL: neither shasum nor sha256sum found on PATH"
      exit 2
    fi
  fi
}

# Scrub ambient vendor, auth, proxy/TLS, loader/runtime, terminal/IPC, forge, XDG,
# and dotfile environment variables by glob. Additional patterns may be passed as
# arguments or via HV_EXTRA_SCRUB_GLOB.
hv_scrub_env() {
  emulate -L zsh
  setopt local_options extended_glob no_bare_glob_qual no_brace_ccl no_bad_pattern null_glob
  local _pat _v
  local -a _globs=()
  if [[ -z "${HV_SESSION_REAL:-}" || $# -eq 0 ]]; then
    _globs+=( "$HV_DEFAULT_SCRUB_GLOB" )
    [[ -n "${HV_EXTRA_SCRUB_GLOB:-}" ]] && _globs+=( "$HV_EXTRA_SCRUB_GLOB" )
  fi
  (( $# > 0 )) && _globs+=( "$@" )
  for _pat in "${_globs[@]}"; do
    for _v in ${(k)parameters[(I)${~_pat}]}; do
      [[ "${parameters[$_v]:-}" == *readonly* ]] && continue
      unset "$_v" 2>/dev/null || true
    done
  done
}

# Copy session *.log and raw pty.raw into HV_ARTIFACTS_DIR when configured.
_hv_export_artifacts() {
  emulate -L zsh
  setopt local_options no_errexit extended_glob null_glob
  (( _HV_ARTIFACTS_EXPORTED )) && return 0
  [[ -n "${HV_ARTIFACTS_DIR:-}" && -n "${HV_SESSION_REAL:-}" && -d "$HV_SESSION_REAL" ]] || return 0
  local PATH="${PATH:+$PATH:}$_HV_STD_PATH"
  _HV_ARTIFACTS_EXPORTED=1
  mkdir -p -- "$HV_ARTIFACTS_DIR" 2>/dev/null || return 0
  if [[ ! -e "$HV_SESSION_REAL/pty.raw" && ! -L "$HV_SESSION_REAL/pty.raw" ]]; then
    ( umask 077 && print -rn -- "${HV_PTY_BUF:-${_HV_PTY_LAST_RAW:-}}" > "$HV_SESSION_REAL/pty.raw" ) 2>/dev/null || true
  fi
  if [[ -f "$HV_SESSION_REAL/pty.raw" && ! -L "$HV_SESSION_REAL/pty.raw" && ! -L "$HV_ARTIFACTS_DIR/pty.raw" ]]; then
    cp -f -- "$HV_SESSION_REAL/pty.raw" "$HV_ARTIFACTS_DIR/pty.raw" 2>/dev/null || true
  fi
  local _lf
  for _lf in "$HV_SESSION_REAL"/*.log(N); do
    if [[ -f "$_lf" && ! -L "$_lf" && ! -L "$HV_ARTIFACTS_DIR/${_lf:t}" ]]; then
      cp -f -- "$_lf" "$HV_ARTIFACTS_DIR/${_lf:t}" 2>/dev/null || true
    fi
  done
}

# Idempotent process-group & filesystem teardown (no pgrep/pkill; safe in sandboxes).
hv_cleanup_session() {
  emulate -L zsh
  setopt local_options no_errexit no_bg_nice
  (( HV_CLEANED_UP )) && return 0
  HV_CLEANED_UP=1

  local PATH="${PATH:+$PATH:}$_HV_STD_PATH"
  if [[ -z "${HV_CLIENT_PID:-}" && -n "${HV_SESSION_REAL:-}" && -f "$HV_SESSION_REAL/client.pid" && ! -L "$HV_SESSION_REAL/client.pid" && -s "$HV_SESSION_REAL/client.pid" ]]; then
    HV_CLIENT_PID="$(<"$HV_SESSION_REAL/client.pid")"
    [[ "$HV_CLIENT_PID" == <-> ]] || HV_CLIENT_PID=""
  fi

  [[ -n "${HV_PTY_NAME:-}" ]] && { zpty -d "$HV_PTY_NAME" 2>/dev/null || true; }

  if [[ -n "${HV_CLIENT_PID:-}" ]]; then
    kill -TERM -- "-$HV_CLIENT_PID" "$HV_CLIENT_PID" 2>/dev/null || true
    local _i
    for (( _i = 0; _i < 30; _i++ )); do
      ! kill -0 "$HV_CLIENT_PID" 2>/dev/null && ! kill -0 -- "-$HV_CLIENT_PID" 2>/dev/null && break
      zselect -t 5 || true
    done
    if kill -0 "$HV_CLIENT_PID" 2>/dev/null || kill -0 -- "-$HV_CLIENT_PID" 2>/dev/null; then
      kill -KILL -- "-$HV_CLIENT_PID" "$HV_CLIENT_PID" 2>/dev/null || true
      for (( _i = 0; _i < 10; _i++ )); do
        ! kill -0 "$HV_CLIENT_PID" 2>/dev/null && ! kill -0 -- "-$HV_CLIENT_PID" 2>/dev/null && break
        zselect -t 5 || true
      done
    fi
  fi

  _hv_export_artifacts

  if (( ${HV_KEEP_ON_FAIL:-0} && ( ${_HV_FAILED:-0} || ! ${_hv_sealing:-0} ) )); then
    [[ -n "${HV_SESSION_REAL:-}" ]] && print -u2 -r -- "KEPT_SESSION_DIR=$HV_SESSION_REAL"
  else
    [[ -n "${HV_SESSION_DIR:-}" ]] && rm -rf -- "$HV_SESSION_DIR"
    [[ -n "${HV_SESSION_REAL:-}" ]] && rm -rf -- "$HV_SESSION_REAL"
  fi
  return 0
}

# Initialize a 0700 hermetic session directory, snapshot host state, scrub env,
# override getpwuid()-derived HOME/ZDOTDIR/TMPDIR/XDG_*, and arm EXIT/INT/TERM traps.
#
# Usage: hv_init_session [prefix] [watch_path ...]
hv_init_session() {
  emulate -L zsh
  setopt local_options extended_glob no_bg_nice
  export PATH="${PATH:+$PATH:}$_HV_STD_PATH"
  local prefix="${1:-hv-session}"
  (( $# > 0 )) && shift

  local _saved_cast="${HV_RECORD_CAST:-}"
  local _saved_artifacts="${HV_ARTIFACTS_DIR:-}"
  local _saved_keep="${HV_KEEP_ON_FAIL:-0}"
  local _saved_orig_home="${HV_PRESERVED_ORIG_HOME:-}"

  [[ -n "$_saved_cast" && "$_saved_cast" != /* ]] && _saved_cast="$PWD/$_saved_cast"
  [[ -n "$_saved_artifacts" && "$_saved_artifacts" != /* ]] && _saved_artifacts="$PWD/$_saved_artifacts"

  HV_ORIG_HOME="${_saved_orig_home:-${HOME:-}}"
  HV_ORIG_TMP="${${TMPDIR:-/tmp}%/}"
  HV_HOST_WATCH_PATHS=()

  if (( $# > 0 )); then
    HV_HOST_WATCH_PATHS=( "$@" )
  elif [[ -n "$HV_ORIG_HOME" ]]; then
    # Watch static host config & shell startup paths without scanning live daemon DB/log subtrees.
    HV_HOST_WATCH_PATHS=(
      "$HV_ORIG_HOME/.gemini/config"
      "$HV_ORIG_HOME/.gemini/settings.json"
      "$HV_ORIG_HOME/.zshrc"
      "$HV_ORIG_HOME/.zshenv"
    )
  fi
  HV_HOST_SNAP_BEFORE="$(hv_stat_snapshot)"

  hv_scrub_env

  typeset -g HV_RECORD_CAST="$_saved_cast"
  typeset -g HV_ARTIFACTS_DIR="$_saved_artifacts"
  typeset -g HV_KEEP_ON_FAIL="$_saved_keep"
  [[ -n "$_saved_orig_home" ]] && typeset -g HV_PRESERVED_ORIG_HOME="$_saved_orig_home"

  HV_SESSION_DIR="$(umask 077 && mktemp -d "${HV_ORIG_TMP}/${prefix}.XXXXXXXXXX")"
  HV_SESSION_REAL="${HV_SESSION_DIR:A}"
  HV_NONCE="${HV_SESSION_REAL:t}"
  HV_CLIENT_PID=""
  HV_PTY_BUF=""
  _HV_PTY_LAST_RAW=""
  _HV_QUERY_TAIL=""
  HV_CLEANED_UP=0
  _HV_FAILED=0
  _HV_ARTIFACTS_EXPORTED=0
  HV_TRAP_ARMED=1

  ( umask 077 && mkdir -p "$HV_SESSION_REAL"/{tmp,run,.config,.cache,.local/share,.local/state,work} )
  chmod 700 "$HV_SESSION_REAL" "$HV_SESSION_REAL/tmp" "$HV_SESSION_REAL/run"
  HV_PTY_WORKDIR="$HV_SESSION_REAL/work"

  local REPLY=""
  _hv_resolve_zsh

  # Explicitly export HOME: under `env -i zsh -f`, zsh populates HOME from getpwuid().
  export HOME="$HV_SESSION_REAL"
  export ZDOTDIR="$HV_SESSION_REAL"
  export TMPDIR="$HV_SESSION_REAL/tmp"
  export XDG_CONFIG_HOME="$HV_SESSION_REAL/.config"
  export XDG_CACHE_HOME="$HV_SESSION_REAL/.cache"
  export XDG_DATA_HOME="$HV_SESSION_REAL/.local/share"
  export XDG_STATE_HOME="$HV_SESSION_REAL/.local/state"
  export XDG_RUNTIME_DIR="$HV_SESSION_REAL/run"
  export TERM="xterm-256color"
  export LANG="en_US.UTF-8"
  export SHELL="$REPLY"
  export NO_BROWSER="1"
  export BROWSER="/usr/bin/false"
}

# Record & print provenance block, unwrapping `exec "..."` wrapper scripts to hash
# both the entrypoint and the underlying Mach-O/ELF binary.
#
# Usage: hv_provenance <client_cmd> [version_flag]
hv_provenance() {
  emulate -L zsh
  setopt local_options extended_glob
  local PATH="${PATH:+$PATH:}$_HV_STD_PATH"
  local cmd="$1" ver_flag="${2---version}"
  [[ -x "$cmd" ]] || hv_fail_ctrl "executable client not found: $cmd"

  HV_CLIENT_CMD="$cmd"
  HV_CLIENT_ENTRY="${cmd:A}"
  HV_CLIENT_BINARY="$HV_CLIENT_ENTRY"

  local file_desc=""
  file_desc="$(file -b "$HV_CLIENT_ENTRY" 2>/dev/null || true)"
  if [[ "$file_desc" != *(Mach-O|ELF)* && -f "$HV_CLIENT_ENTRY" && ! -L "$HV_CLIENT_ENTRY" && -r "$HV_CLIENT_ENTRY" ]]; then
    local _wb="" _eb=""
    _wb="$(<"$HV_CLIENT_ENTRY")" 2>/dev/null || true
    if [[ "$_wb" == *'exec "'*'"'* ]]; then
      _eb="${${_wb#*exec \"}%%\"*}"
      [[ -x "${_eb:-}" ]] && HV_CLIENT_BINARY="${_eb:A}"
    fi
  fi

  local REPLY=""
  _hv_resolve_zsh
  TZ=UTC strftime -s HV_TS_UTC '%Y-%m-%dT%H:%M:%SZ' "$EPOCHSECONDS"
  HV_OS_ARCH="$(uname -srm)"
  HV_ZSH_VERSION="$("$REPLY" --version)"
  HV_ENTRY_SHA256="$(hv_sha256 "$HV_CLIENT_ENTRY")"
  HV_BINARY_SHA256="$(hv_sha256 "$HV_CLIENT_BINARY")"
  if [[ -n "$ver_flag" ]]; then
    HV_CLIENT_VERSION="$("$HV_CLIENT_CMD" "$ver_flag" 2>&1)"
  else
    HV_CLIENT_VERSION="n/a"
  fi

  print -r -- "=== PROVENANCE ==="
  print -r -- "timestamp_utc     : $HV_TS_UTC"
  print -r -- "os_arch           : $HV_OS_ARCH"
  print -r -- "zsh_version       : $HV_ZSH_VERSION"
  print -r -- "client_entrypoint : $HV_CLIENT_CMD -> $HV_CLIENT_ENTRY"
  print -r -- "entrypoint_sha256 : $HV_ENTRY_SHA256"
  print -r -- "client_binary     : $HV_CLIENT_BINARY"
  print -r -- "client_sha256     : $HV_BINARY_SHA256"
  print -r -- "client_version    : $HV_CLIENT_VERSION"
  print -r -- "session_dir       : $HV_SESSION_REAL"
}

# Internal non-subshell ECMA-48 stripper & CUF expander (populates REPLY).
_hv_strip_ansi_var() {
  emulate -L zsh
  setopt local_options extended_glob
  local s="${1:-}"
  if [[ -z "$s" ]]; then
    REPLY=""
    return 0
  fi
  local -a match mbegin mend
  local _e=$'\e' _a=$'\a' _r=$'\r'
  # Strip OSC (\e]...(\a|\e\\)) and DCS/SOS/PM/APC (\e[PX^_]...\e\\)
  s="${s//${_e}]([^${_a}${_e}]|${_e}[^\\])#(${_a}|${_e}\\)/}"
  s="${s//${_e}[PX\^_]([^${_e}]|${_e}[^\\])#${_e}\\/}"
  # Expand CSI Cursor Forward \e[<N>C -> N spaces (1 when omitted/0, capped at 256)
  if [[ "$s" == *${_e}\[[0-9]#C* ]]; then
    s="${s//(#b)${_e}\[([0-9]#)C/${(l|$(( 10#${${match[1]##0#}[1,4]:-1} > 256 ? 256 : 10#${${match[1]##0#}[1,4]:-1} ))|| |):-}}"
  fi
  # Strip remaining CSI sequences, charset designations, single-char escapes, and CR
  s="${s//${_e}\[[0-9:;<=>\? ]#[a-zA-Z@\[\\\]\^_\`\{\|\}~]/}"
  s="${s//${_e}[\(\)\*\+\-\.\/][a-zA-Z0-9]/}"
  s="${s//${_e}[78DEHMZc=>]/}"
  REPLY="${s//$_r/}"
}

# Expand CUF (\e[<N>C -> bounded spaces) and strip ECMA-48 CSI, OSC, DCS/PM/APC,
# charset escapes, and CRs.
hv_strip_ansi() {
  emulate -L zsh
  local REPLY=""
  _hv_strip_ansi_var "${1:-}"
  print -r -- "$REPLY"
}

# Internal non-subshell cursor-aware screen normalizer (populates REPLY).
_hv_normalize_screen_var() {
  emulate -L zsh
  setopt local_options extended_glob multibyte
  local s="${1:-}"
  if [[ -z "$s" ]]; then
    REPLY=""
    return 0
  fi
  local -a match mbegin mend
  local _e=$'\e' _a=$'\a' _r=$'\r' _b=$'\b' _n=$'\n'
  local _e0="${_e}0" _e1="${_e}1" _e2="${_e}2"

  # Strip OSC and DCS/SOS/PM/APC
  s="${s//${_e}]([^${_a}${_e}]|${_e}[^\\])#(${_a}|${_e}\\)/}"
  s="${s//${_e}[PX\^_]([^${_e}]|${_e}[^\\])#${_e}\\/}"
  # Expand CSI Cursor Forward \e[<N>C -> spaces (capped at 256)
  if [[ "$s" == *${_e}\[[0-9]#C* ]]; then
    s="${s//(#b)${_e}\[([0-9]#)C/${(l|$(( 10#${${match[1]##0#}[1,4]:-1} > 256 ? 256 : 10#${${match[1]##0#}[1,4]:-1} ))|| |):-}}"
  fi
  # Normalize CHA col-1 (\e[G, \e[1G) to \r and preserve Erase-in-Line (\e[2K, \e[0K, \e[K, \e[1K)
  s="${s//${_e}\[G/$_r}"
  s="${s//${_e}\[1G/$_r}"
  s="${s//${_e}\[2K/$_e2}"
  s="${s//${_e}\[0K/$_e0}"
  s="${s//${_e}\[K/$_e0}"
  s="${s//${_e}\[1K/$_e1}"
  # Strip all remaining CSI, charset, and single-char escapes
  s="${s//${_e}\[[0-9:;<=>\? ]#[a-zA-Z@\[\\\]\^_\`\{\|\}~]/}"
  s="${s//${_e}[\(\)\*\+\-\.\/][a-zA-Z0-9]/}"
  s="${s//${_e}[78DEHMZc=>]/}"
  s="${s//${_e}[^012]/}"
  s="${s%$_e}"

  local _work="${s}${_n}_"
  local -a raw_lines=( "${(@f)_work}" )
  raw_lines[-1]=()
  local -a out_lines=()

  local line buf ch nxt
  integer i len pos
  for line in "${raw_lines[@]}"; do
    [[ "$line" == *"$_e2"* ]] && line="${line##*$_e2}"
    [[ "$line" == *"${_r}${_e0}"* ]] && line="${line##*${_r}${_e0}}"
    line="${line%%${_r}#}"
    line="${line##${_r}#}"
    if [[ "$line" != *[${_r}${_b}${_e}]* ]]; then
      out_lines+=( "$line" )
      continue
    fi
    buf=""
    pos=0
    len=${#line}
    for (( i = 1; i <= len; i++ )); do
      ch="${line[i]}"
      if [[ "$ch" == "$_r" ]]; then
        pos=0
      elif [[ "$ch" == "$_b" ]]; then
        if (( pos > 0 )); then
          (( pos == ${#buf} )) && buf="${buf[1,-2]}"
          (( pos -= 1 ))
        fi
      elif [[ "$ch" == "$_e" ]]; then
        nxt="${line[i+1]:-}"
        (( i += 1 ))
        if [[ "$nxt" == "0" ]]; then
          buf="${buf[1,pos]}"
        elif [[ "$nxt" == "1" && $pos -gt 0 ]]; then
          buf="${(l|pos|| |):-}${buf[pos+1,-1]}"
        fi
      else
        if (( pos == ${#buf} )); then
          buf+="$ch"
        else
          buf="${buf[1,pos]}${ch}${buf[pos+2,-1]}"
        fi
        (( pos += 1 ))
      fi
    done
    out_lines+=( "$buf" )
  done
  REPLY="${(pj:\n:)out_lines}"
}

# Normalize TUI screen output across line-clears (\r\e[2K, \r\e[K, \e[2K), carriage
# overwrites, backspaces (\b), CUF (\e[<N>C), and ECMA-48 escapes.
hv_normalize_screen() {
  emulate -L zsh
  local REPLY=""
  _hv_normalize_screen_var "${1:-}"
  print -r -- "$REPLY"
}

# Byte-safe incremental terminal query scanner (chunk-split invariant under no_multibyte).
# Consumes matched prefixes left-to-right from _HV_QUERY_TAIL + chunk and appends exact
# replies to _HV_QUERY_REPLIES without re-firing or multibyte offset corruption.
_hv_scan_queries() {
  emulate -L zsh
  setopt local_options no_multibyte extended_glob
  local chunk="$1"
  _HV_QUERY_REPLIES=()
  if [[ -z "$_HV_QUERY_TAIL" && "$chunk" != *$'\e'* ]]; then
    return 0
  fi
  local buf="${_HV_QUERY_TAIL}${chunk}"
  _HV_QUERY_TAIL=""
  while [[ -n "$buf" ]]; do
    if [[ "$buf" != $'\e'* ]]; then
      if [[ "$buf" == *$'\e'* ]]; then
        buf=$'\e'"${buf#*$'\e'}"
      else
        buf=""
        break
      fi
    fi
    case "$buf" in
      $'\e[6n'*)     _HV_QUERY_REPLIES+=( $'\e[1;1R' ); buf="${buf:4}" ;;
      $'\e[5n'*)     _HV_QUERY_REPLIES+=( $'\e[0n' ); buf="${buf:4}" ;;
      $'\e[c'*)      _HV_QUERY_REPLIES+=( $'\e[?62;22c' ); buf="${buf:3}" ;;
      $'\e[0c'*)     _HV_QUERY_REPLIES+=( $'\e[?62;22c' ); buf="${buf:4}" ;;
      $'\e[>c'*)     _HV_QUERY_REPLIES+=( $'\e[>0;10;1c' ); buf="${buf:4}" ;;
      $'\e[>0c'*)    _HV_QUERY_REPLIES+=( $'\e[>0;10;1c' ); buf="${buf:5}" ;;
      $'\e[?u'*)     _HV_QUERY_REPLIES+=( $'\e[?0u' ); buf="${buf:4}" ;;
      $'\e]10;?\a'*) _HV_QUERY_REPLIES+=( $'\e]10;rgb:ffff/ffff/ffff\e\\' ); buf="${buf:7}" ;;
      $'\e]10;?\e\\'*) _HV_QUERY_REPLIES+=( $'\e]10;rgb:ffff/ffff/ffff\e\\' ); buf="${buf:8}" ;;
      $'\e]11;?\a'*) _HV_QUERY_REPLIES+=( $'\e]11;rgb:0000/0000/0000\e\\' ); buf="${buf:7}" ;;
      $'\e]11;?\e\\'*) _HV_QUERY_REPLIES+=( $'\e]11;rgb:0000/0000/0000\e\\' ); buf="${buf:8}" ;;
      $'\e'|$'\e['|$'\e[6'|$'\e[5'|$'\e[0'|$'\e[>'|$'\e[>0'|$'\e[?'|$'\e]'|$'\e]1'|$'\e]10'|$'\e]10;'|$'\e]10;?'|$'\e]10;?\e'|$'\e]11'|$'\e]11;'|$'\e]11;?'|$'\e]11;?\e')
        _HV_QUERY_TAIL="$buf"
        break
        ;;
      *)
        buf="${buf:1}"
        ;;
    esac
  done
}

# Internal shell function invoked by `zpty -b` so arguments bypass eval mangling.
_hv_pty_launcher() {
  emulate -L zsh
  local _pid_file="$HV_SESSION_REAL/client.pid"
  if [[ ! -L "$_pid_file" ]]; then
    ( umask 077 && print -r -- "$$" > "$_pid_file" )
  fi
  PATH="${PATH:+$PATH:}$_HV_STD_PATH" stty rows "${HV_PTY_ROWS:-35}" cols "${HV_PTY_COLS:-120}" 2>/dev/null || true
  cd "${HV_PTY_WORKDIR:-$HV_SESSION_REAL/work}"
  print -r -- "CLIENT_PID=$$"
  exec "${_HV_LAUNCH_ARGV[@]}"
}

# Spawn target command in a background zpty session, capturing $$ before exec and
# writing a race-free 0600 asciicast v2 header when HV_RECORD_CAST is set.
#
# Usage: hv_pty_start <cmd> [args ...]
hv_pty_start() {
  emulate -L zsh
  (( $# > 0 )) || hv_fail_ctrl "hv_pty_start requires a command"
  local PATH="${PATH:+$PATH:}$_HV_STD_PATH"
  _HV_LAUNCH_ARGV=( "$@" )
  HV_PTY_BUF=""
  _HV_PTY_LAST_RAW=""
  _HV_QUERY_TAIL=""
  HV_CLIENT_PID=""

  if [[ -n "${HV_RECORD_CAST:-}" ]]; then
    [[ "$HV_RECORD_CAST" == /* ]] || HV_RECORD_CAST="$PWD/$HV_RECORD_CAST"
    [[ ! -L "$HV_RECORD_CAST" ]] || hv_fail_ctrl "refusing to write HV_RECORD_CAST through symlink: $HV_RECORD_CAST"
    _HV_CAST_T0="$EPOCHREALTIME"
    mkdir -p -- "${HV_RECORD_CAST:h}"
    rm -f -- "$HV_RECORD_CAST"
    local REPLY="" _term_j="" _shell_j="" _default_zsh=""
    _hv_resolve_zsh
    _default_zsh="$REPLY"
    _hv_json_escape "${TERM:-xterm-256color}"; _term_j="$REPLY"
    _hv_json_escape "${SHELL:-$_default_zsh}"; _shell_j="$REPLY"
    integer _cast_fd=-1
    sysopen -w -o creat,excl,nofollow -m 600 -u _cast_fd -- "$HV_RECORD_CAST" || hv_fail_ctrl "failed to create 0600 HV_RECORD_CAST: $HV_RECORD_CAST"
    printf '{"version":2,"width":%d,"height":%d,"timestamp":%d,"env":{"TERM":"%s","SHELL":"%s"}}\n' \
      "${HV_PTY_COLS:-120}" "${HV_PTY_ROWS:-35}" "$EPOCHSECONDS" "$_term_j" "$_shell_j" >&$_cast_fd
    exec {_cast_fd}>&-
  fi

  zpty -b "$HV_PTY_NAME" _hv_pty_launcher
}

# Clear accumulation buffer (unless --keep-buf), log asciicast "i" event when
# enabled, and send raw keystrokes to PTY.
#
# Usage: hv_pty_send [--keep-buf] <bytes>
hv_pty_send() {
  emulate -L zsh
  if [[ "${1:-}" == "--keep-buf" ]]; then
    shift
  else
    [[ -n "$HV_PTY_BUF" ]] && _HV_PTY_LAST_RAW="$HV_PTY_BUF"
    HV_PTY_BUF=""
  fi
  local payload="${1:-}"
  [[ -n "${HV_RECORD_CAST:-}" ]] && _hv_cast_event "i" "$payload"
  zpty -w -n "$HV_PTY_NAME" "$payload"
}

# Drain PTY output up to `ticks` * 20ms until `needle` matches raw, ANSI-stripped,
# or cursor-normalized text, auto-answering DSR, DA1, DA2, Kitty keyboard, and
# OSC-10/11 queries across arbitrary byte boundaries. Safe under `setopt errexit`.
#
# Usage: hv_pty_pump_until <needle> [ticks]
hv_pty_pump_until() {
  emulate -L zsh
  setopt local_options extended_glob
  local needle="$1" ticks="${2:-250}" chunk="" _rep REPLY=""
  integer _i got_chunk
  for (( _i = 0; _i < ticks; _i++ )); do
    got_chunk=0
    while zpty -r -t "$HV_PTY_NAME" chunk 2>/dev/null; do
      if [[ -n "$chunk" ]]; then
        got_chunk=1
        if [[ -n "${HV_SESSION_REAL:-}" && -d "$HV_SESSION_REAL" && ! -L "$HV_SESSION_REAL/pty.raw" ]]; then
          ( umask 077 && print -rn -- "$chunk" >> "$HV_SESSION_REAL/pty.raw" ) 2>/dev/null || true
        fi
        [[ -n "${HV_RECORD_CAST:-}" ]] && _hv_cast_event "o" "$chunk"
        _hv_scan_queries "$chunk"
        for _rep in "${_HV_QUERY_REPLIES[@]}"; do
          zpty -w -n "$HV_PTY_NAME" "$_rep"
        done
        HV_PTY_BUF+="$chunk"
        _HV_PTY_LAST_RAW="$HV_PTY_BUF"
      fi
    done
    if (( _i == 0 || got_chunk )); then
      if [[ -z "$HV_CLIENT_PID" && "$HV_PTY_BUF" == *CLIENT_PID=[0-9]* ]]; then
        HV_CLIENT_PID="${${HV_PTY_BUF#*CLIENT_PID=}%%[$'\r\n']*}"
      fi
      if [[ -n "$needle" ]]; then
        if [[ "$HV_PTY_BUF" == *"$needle"* ]]; then
          return 0
        fi
        _hv_strip_ansi_var "$HV_PTY_BUF"
        if [[ "$REPLY" == *"$needle"* ]]; then
          return 0
        fi
        _hv_normalize_screen_var "$HV_PTY_BUF"
        if [[ "$REPLY" == *"$needle"* ]]; then
          return 0
        fi
      fi
    fi
    zselect -t 2 || true
  done
  [[ -z "$needle" ]]
}

# Dump concise PTY & log forensics to stderr, export artifacts if configured, tear
# down session, and abort immediately with exit code 2 (CONTROL_FAIL).
hv_fail_ctrl() {
  emulate -L zsh
  setopt local_options no_errexit extended_glob null_glob
  local PATH="${PATH:+$PATH:}$_HV_STD_PATH"
  local msg="${1:-unspecified control failure}"
  _HV_FAILED=1
  print -u2 -r -- "CONTROL_FAIL: $msg"

  local _raw_src="${HV_PTY_BUF:-${_HV_PTY_LAST_RAW:-}}"
  local _tail512=""
  () {
    emulate -L zsh
    setopt local_options no_multibyte
    if (( $#_raw_src > 512 )); then
      _tail512="${_raw_src[-512,-1]}"
    else
      _tail512="$_raw_src"
    fi
  }
  print -u2 -r -- "--- FORENSICS (CONTROL_FAIL) ---"
  print -u2 -r -- "pty_tail_escaped  : $(hv_escape_bytes "$_tail512")"

  if [[ -n "$_raw_src" ]]; then
    local REPLY=""
    _hv_normalize_screen_var "$_raw_src"
    local -a _nlines=( "${(@f)REPLY}" )
    (( ${#_nlines[@]} > 10 )) && _nlines=( "${_nlines[-10,-1]}" )
    print -u2 -r -- "pty_normalized    :"
    local _nl
    for _nl in "${_nlines[@]}"; do
      print -u2 -r -- "  | $_nl"
    done
  fi

  if [[ -n "${HV_SESSION_REAL:-}" && -d "$HV_SESSION_REAL" ]]; then
    local _lf
    for _lf in "$HV_SESSION_REAL"/*.log(N); do
      [[ -f "$_lf" && ! -L "$_lf" ]] || continue
      print -u2 -r -- "log_tail (${_lf:t}) :"
      tail -n 20 -- "$_lf" >&2 2>/dev/null || true
    done
  fi

  hv_cleanup_session
  exit 2
}

hv_log_ctrl() {
  emulate -L zsh
  local id="$1" label="$2" state="$3" detail="$4"
  printf '[CTRL-%s] %-18s : %s | %s\n' "$id" "$label" "$state" "$detail"
}

hv_log_test() {
  emulate -L zsh
  local id="$1" label="$2" state="$3" detail="$4"
  printf '[TEST-%s] %-18s : %s | %s\n' "$id" "$label" "$state" "$detail"
}

# Tear down session and verify zero leaked temp dirs, zero surviving PTY/child
# processes, and untouched host watch paths.
hv_assert_seal() {
  emulate -L zsh
  setopt local_options extended_glob
  local saved_pid="${HV_CLIENT_PID:-}"
  if [[ -z "$saved_pid" && -n "${HV_SESSION_REAL:-}" && -f "$HV_SESSION_REAL/client.pid" && ! -L "$HV_SESSION_REAL/client.pid" && -s "$HV_SESSION_REAL/client.pid" ]]; then
    saved_pid="$(<"$HV_SESSION_REAL/client.pid")"
    [[ "$saved_pid" == <-> ]] || saved_pid=""
  fi
  _hv_sealing=1
  hv_cleanup_session
  _hv_sealing=0
  [[ ! -e "$HV_SESSION_DIR" && ! -e "$HV_SESSION_REAL" ]] || hv_fail_ctrl "session directory leaked: $HV_SESSION_REAL"
  [[ -n "$saved_pid" ]] || hv_fail_ctrl "client PID never observed"
  ! kill -0 "$saved_pid" 2>/dev/null && ! kill -0 -- "-$saved_pid" 2>/dev/null || hv_fail_ctrl "client process survived: $saved_pid"
  if (( ${#HV_HOST_WATCH_PATHS[@]} > 0 )); then
    local snap_after
    snap_after="$(hv_stat_snapshot)"
    [[ "$HV_HOST_SNAP_BEFORE" == "$snap_after" ]] || hv_fail_ctrl "watched host state changed during validation"
  fi
  print -r -- "[SEAL]   hermetic_cleanup   : PASS | session_removed=true pty_procs_alive=false host_state_untouched=true"
}

hv_verdict_remediated() {
  emulate -L zsh
  print -r -- ""
  print -r -- "VERDICT: PASS (REMEDIATED) — $1"
  exit 0
}

hv_verdict_reproduced() {
  emulate -L zsh
  print -r -- ""
  print -r -- "VERDICT: FAIL (REPRODUCED) — $1"
  exit 1
}

# Register EXIT/INT/TERM traps at top-level source scope (in zsh, `trap ... EXIT`
# executed inside a function body fires on function return rather than shell exit).
trap '_hv_exit_rc=$?; (( _hv_exit_rc != 0 )) && _HV_FAILED=1; _hv_sealing=$(( _hv_exit_rc == 0 ? 1 : 0 )); (( HV_TRAP_ARMED )) && hv_cleanup_session' EXIT
trap '_HV_FAILED=1; _hv_sealing=0; (( HV_TRAP_ARMED )) && hv_cleanup_session; exit 130' INT
trap '_HV_FAILED=1; _hv_sealing=0; (( HV_TRAP_ARMED )) && hv_cleanup_session; exit 143' TERM
# === END HERMETIC_PTY_LIB ===
# --- END INLINED lib/hermetic_pty.zsh ---

CLIENT_CMD="${1:-$(whence -p agy 2>/dev/null || print -r -- /opt/homebrew/bin/agy)}"

CLI_VENDOR_DIR=".gemini"
CLI_APP_SUBDIR="antigravity-cli"
ORIG_HOST_HOME="${HV_PRESERVED_ORIG_HOME:-${HOME:-}}"
if [[ -n "$ORIG_HOST_HOME" ]]; then
  hv_init_session "agy-1579" \
    "$ORIG_HOST_HOME/$CLI_VENDOR_DIR/config" \
    "$ORIG_HOST_HOME/$CLI_VENDOR_DIR/settings.json" \
    "$ORIG_HOST_HOME/$CLI_VENDOR_DIR/$CLI_APP_SUBDIR/settings.json" \
    "$ORIG_HOST_HOME/$CLI_VENDOR_DIR/$CLI_APP_SUBDIR/cache/onboarding.json"
else
  hv_init_session "agy-1579"
fi
export AGY_CLI_DISABLE_AUTO_UPDATE="true"
export GEMINI_API_KEY="AIzaSyDummyKeyForHermeticShellValidation000"

CLI_STATE_DIR="$HV_SESSION_REAL/$CLI_VENDOR_DIR/$CLI_APP_SUBDIR"

(
  umask 077
  mkdir -p -- "$CLI_STATE_DIR/cache"
  print -r -- '{"consumerOnboardingComplete":true,"enterpriseOnboardingComplete":false,"onboardingComplete":true}' \
    > "$CLI_STATE_DIR/cache/onboarding.json"
  print -r -- "{\"editorMode\":\"vim\",\"vimInsertFirst\":false,\"modelProvider\":\"gemini\",\"trustedWorkspaces\":[\"$HV_SESSION_REAL/work\"]}" \
    > "$CLI_STATE_DIR/settings.json"
)

hv_provenance "$CLIENT_CMD" "--version"
print -r -- ""
print -r -- '=== EXECUTION TRACE (editorMode="vim", vimInsertFirst=false) ==='

hv_pty_start "$CLIENT_CMD" --log-file "$HV_SESSION_REAL/agy.log"

# Control 1: Anti-vacuity — Vim modal engine active
hv_pty_pump_until "for shortcuts" 400 || hv_fail_ctrl "TUI failed to reach ready prompt"
[[ "$HV_PTY_BUF" != *"-- INSERT --"* ]] || hv_fail_ctrl "expected Vim NORMAL at startup"
hv_pty_send "i"
hv_pty_pump_until "-- INSERT --" 150 || hv_fail_ctrl "'i' did not enter Vim INSERT mode"
hv_pty_send $'\e'
hv_pty_pump_until "for shortcuts" 150 || hv_fail_ctrl "Esc did not redraw NORMAL footer"
[[ "$HV_PTY_BUF" != *"-- INSERT --"* ]] || hv_fail_ctrl "Esc left -- INSERT -- active"
hv_log_ctrl "1" "vim_modal_active" "PASS" 'startup="? for shortcuts" (NORMAL) -> '\''i'\'' (0x69) -> "-- INSERT --" -> Esc (0x1b) -> NORMAL'

# Control 2: Negative control — KeyInsertNewline (0x0a / Ctrl+J) splices newline without executing
hv_pty_send "! printf 'NEG:%s' \"$HV_NONCE\" > ../neg.out"
hv_pty_pump_until "activated bash mode" 150 || hv_fail_ctrl "'!' did not activate bash mode"
hv_pty_pump_until "../neg.out" 150 || hv_fail_ctrl "NEG command text not echoed"
hv_pty_send $'\n'
hv_pty_pump_until "" 20
[[ ! -e "$HV_SESSION_REAL/neg.out" ]] || hv_fail_ctrl "KeyInsertNewline (0x0a) executed ! command unexpectedly"
hv_pty_send $'\e'
hv_pty_pump_until "for shortcuts" 150 || hv_fail_ctrl "Esc did not cancel ! bash mode"
[[ ! -e "$HV_SESSION_REAL/neg.out" ]] || hv_fail_ctrl "Esc cancel executed ! command unexpectedly"
hv_log_ctrl "2" "neg_newline_noexec" "PASS" "'!' -> \"activated bash mode\" -> Ctrl+J (0x0a KeyInsertNewline) -> neg.out absent -> Esc (0x1b) cancel -> neg.out absent"

# Control 3: ResetVimRouting — Esc-cancelling ! bash mode restores Vim modal keybinding scope
hv_pty_send "i"
if ! hv_pty_pump_until "-- INSERT --" 150; then
  hv_log_ctrl "3" "reset_vim_routing" "FAIL" "post-cancel 'i' did not enter -- INSERT --"
  hv_assert_seal
  hv_verdict_reproduced "ResetVimRouting failed to restore Vim scope in agy $HV_CLIENT_VERSION."
fi
hv_log_ctrl "3" "reset_vim_routing" "PASS" 'post-cancel '\''i'\'' (0x69) -> "-- INSERT --" (ScopeVimInsert restored)'

run_target_check() {
  local num="$1" label="$2" scope="$3" tag="$4" out="$5" suffix="${6:-}" actual="" _t
  local out_path="$HV_SESSION_REAL/$out"
  hv_pty_send "! printf '$tag:%s:%s' \"$HV_NONCE\" \"\$HOME\" > ../$out"
  hv_pty_pump_until "activated bash mode" 150 || hv_fail_ctrl "'!' from $scope did not activate bash mode"
  hv_pty_pump_until "../$out" 150 || hv_fail_ctrl "$tag command text not echoed"
  hv_pty_send $'\r'
  for (( _t = 0; _t < 150; _t++ )); do
    hv_pty_pump_until "" 1
    [[ -s "$out_path" && "$HV_PTY_BUF" == *"●"* ]] && break
  done
  if [[ ! -s "$out_path" ]]; then
    hv_log_test "$num" "$label" "FAIL" "bare Enter (0x0d) from $scope did NOT execute ! command"
    hv_assert_seal
    hv_verdict_reproduced "google-antigravity/antigravity-cli#1579 reproduced in agy $HV_CLIENT_VERSION."
  fi
  hv_pty_pump_until "●" 150 || hv_fail_ctrl "missing rendered '●' shell execution marker for $tag"
  [[ -f "$out_path" && ! -L "$out_path" ]] || hv_fail_ctrl "expected regular non-symlink output file: $out"
  actual="$(<"$out_path")"
  [[ "$actual" == "$tag:$HV_NONCE:$HV_SESSION_REAL" ]] || hv_fail_ctrl "unexpected $out payload: $actual"
  hv_pty_pump_until "for shortcuts" 150 || true
  if [[ -n "$suffix" ]]; then
    hv_pty_send "i"
    hv_pty_pump_until "-- INSERT --" 150 || hv_fail_ctrl "post-exec 'i' did not enter -- INSERT --"
  fi
  hv_log_test "$num" "$label" "PASS" "'!' in $scope -> bare Enter (0x0d) -> pty_exec_bullet=true | $out=\"$actual\"$suffix"
}

run_target_check "1" "enter_from_insert" "ScopeVimInsert" "INS" "ins.out"
run_target_check "2" "enter_from_normal" "ScopeVimNormal" "NRM" "nrm.out" ' | post-exec '\''i'\'' -> "-- INSERT --"'

hv_assert_seal
hv_verdict_remediated "google-antigravity/antigravity-cli#1579 verified fixed in agy $HV_CLIENT_VERSION (bare Enter 0x0d executes ! shell commands under editorMode=\"vim\")."
```

</details>
