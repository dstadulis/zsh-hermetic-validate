#!/usr/bin/env zsh
# SPDX-License-Identifier: MIT
# Clean-room test suite (`env -i PATH="$PATH" zsh -f tests/run_tests.zsh`).
emulate -LR zsh
setopt errexit nounset pipefail no_aliases extendedglob no_bg_nice
zmodload zsh/parameter zsh/zpty zsh/zselect zsh/datetime

export PATH="${PATH:+$PATH:}/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

REPO_ROOT="${0:A:h:h}"
LIB_PATH="$REPO_ROOT/lib/hermetic_pty.zsh"
BUNDLE_BIN="$REPO_ROOT/bin/hv-bundle"
COMMENT_BIN="$REPO_ROOT/bin/hv-closure-comment"
DIFF_BIN="$REPO_ROOT/bin/hv-diff"
REPORT_BIN="$REPO_ROOT/bin/hv-issue-report"
INSTALL_BIN="$REPO_ROOT/install.sh"
UNINSTALL_BIN="$REPO_ROOT/uninstall.sh"
PLUGIN_FILE="$REPO_ROOT/zsh-hermetic-validate.plugin.zsh"

SUITE_TMP="$(umask 077 && mktemp -d "${TMPDIR:-/tmp}/hv-suite.XXXXXXXXXX")"
chmod 700 "$SUITE_TMP"
SUITE_REAL="${SUITE_TMP:A}"
trap 'rm -rf -- "$SUITE_TMP" "$SUITE_REAL"' EXIT INT TERM

PASS_COUNT=0
assert_eq() {
  local actual="$1" expected="$2" msg="$3"
  if [[ "$actual" != "$expected" ]]; then
    print -u2 -r -- "FAIL: $msg (expected='$expected', actual='$actual')"
    exit 1
  fi
}

assert_match() {
  setopt local_options extended_glob no_bare_glob_qual no_brace_ccl
  local haystack="$1" pattern="$2" msg="$3"
  if [[ "$haystack" != ${~pattern} ]]; then
    print -u2 -r -- "FAIL: $msg (pattern='$pattern' did not match '$haystack')"
    exit 1
  fi
}

slurp_regular() {
  local target="$1"
  if [[ ! -f "$target" || -L "$target" ]]; then
    print -u2 -r -- "FAIL: expected regular non-symlink file: $target"
    exit 1
  fi
  print -rn -- "$(<"$target")"
}

record_pass() {
  (( PASS_COUNT += 1 ))
  printf '[PASS %d] %s\n' "$PASS_COUNT" "$1"
}

# Create mock TUI binaries + exec wrapper in SUITE_REAL/bin for clean-room tests.
mkdir -p "$SUITE_REAL/bin" "$SUITE_REAL/fake_host/.gemini/config"
print -r -- '{"host":true}' > "$SUITE_REAL/fake_host/.gemini/config/settings.json"

resolve_test_zsh() {
  local cand
  for cand in "${ZSH_BIN:-}" "${ZSH:-}"; do
    [[ -n "$cand" ]] || continue
    if [[ "$cand" == */* ]]; then
      [[ -f "$cand" && -x "$cand" ]] && { print -r -- "${cand:A}"; return 0; }
    elif whence -p "$cand" >/dev/null 2>&1; then
      print -r -- "${$(whence -p "$cand"):A}"
      return 0
    fi
  done
  print -r -- "${$(whence -p zsh):A}"
}
REAL_ZSH="$(resolve_test_zsh)"

cat > "$SUITE_REAL/bin/mock-tui-core" <<'EOF'
#!/usr/bin/env zsh
emulate -LR zsh
setopt no_aliases no_bg_nice
zmodload zsh/zselect zsh/system

if [[ "${1:-}" == "--version" ]]; then
  print -r -- "mock-tui 0.9.0-test"
  exit 0
fi

# Spawn a background child in the same process group to verify group teardown.
( while true; do zselect -t 10 || true; done ) &
BG_CHILD=$!
print -r -- "$BG_CHILD" > "${HOME}/bg_child.pid"
print -r -- "booting mock-tui pid=$$ bg=$BG_CHILD" > "${HOME}/app.log"

# Configure raw non-canonical input without touching OPOST, preserving \r (0x0d) vs \n (0x0a).
stty -icanon -icrnl -inlcr -ixon -echo min 1 time 0 2>/dev/null || true

# Emit DSR (\e[6n) and OSC-11 (\e]11;?) queries and require replies from zpty pump.
printf '\e[6n\e]11;?\e\\'
reply_buf=""
got_dsr=0
got_osc=0
for _tick in {1..150}; do
  chunk=""
  if sysread -i 0 -t 0.05 chunk 2>/dev/null; then
    reply_buf+="$chunk"
  fi
  [[ "$reply_buf" == *$'\e[1;1R'* ]] && got_dsr=1
  [[ "$reply_buf" == *$'\e]11;rgb:0000/0000/0000\e\\'* ]] && got_osc=1
  (( got_dsr && got_osc )) && break
done
(( got_dsr && got_osc )) || { print -r -- "HANDSHAKE_TIMEOUT"; exit 3; }

# Render initial NORMAL footer with split ANSI spans & CUF spacing.
printf '\e[38;5;245m?\e[0m\e[1Cfor shortcuts\r\n'

mode="NORMAL"
cmd_buf=""
while true; do
  ch=""
  if ! sysread -i 0 -s 1 -t 0.1 ch 2>/dev/null; then
    continue
  fi
  case "$mode" in
    NORMAL)
      if [[ "$ch" == "i" ]]; then
        mode="INSERT"
        printf '\e[1;32m-- INSERT --\e[0m\r\n'
      elif [[ "$ch" == "!" ]]; then
        mode="SHELL"
        cmd_buf=""
        printf 'activated bash mode · esc to cancel\r\n!'
      fi
      ;;
    INSERT)
      if [[ "$ch" == $'\e' ]]; then
        mode="NORMAL"
        printf '\e[38;5;245m?\e[0m for shortcuts\r\n'
      elif [[ "$ch" == "!" && -z "$cmd_buf" ]]; then
        mode="SHELL"
        cmd_buf=""
        printf 'activated bash mode · esc to cancel\r\n!'
      fi
      ;;
    SHELL)
      if [[ "$ch" == $'\e' ]]; then
        cmd_buf=""
        mode="NORMAL"
        printf '\r\n\e[38;5;245m?\e[0m for shortcuts\r\n'
      elif [[ "$ch" == $'\n' ]]; then
        # Negative control: 0x0a inserts newline in buffer without executing.
        cmd_buf+=$'\n'
        printf '\r\n... '
      elif [[ "$ch" == $'\r' ]]; then
        eval "$cmd_buf"
        cmd_buf=""
        mode="NORMAL"
        printf '\r\n\e[32m●\e[0m command complete\r\n\e[38;5;245m?\e[0m for shortcuts\r\n'
      else
        cmd_buf+="$ch"
        printf '%s' "$ch"
      fi
      ;;
  esac
done
EOF
chmod +x "$SUITE_REAL/bin/mock-tui-core"

# Wrapper script exercising `exec "..."` binary unwrapping when pointing at Mach-O/ELF zsh
cat > "$SUITE_REAL/bin/mock-zsh-wrapper" <<EOF
#!/bin/sh
AGY_CLI_DISABLE_AUTO_UPDATE="true" exec "$REAL_ZSH" "\$@"
EOF
chmod +x "$SUITE_REAL/bin/mock-zsh-wrapper"

# --- Test 1: Expanded env scrubbing, getpwuid() HOME override, 0700 perms, wrapper provenance ---
(
  export HOME="$SUITE_REAL/fake_host"
  export ANTIGRAVITY_GEMINI_DIR="/should/be/scrubbed"
  export GEMINI_API_KEY="secret-to-scrub"
  export GOOGLE_CLOUD_PROJECT="scrub-me"
  export HTTP_PROXY="http://127.0.0.1:8888"
  export https_proxy="http://127.0.0.1:8889"
  export SSL_CERT_FILE="/tmp/fake-ca.pem"
  export DYLD_INSERT_LIBRARIES="/tmp/inject.dylib"
  export LD_PRELOAD="/tmp/inject.so"
  export DBUS_SESSION_BUS_ADDRESS="unix:path=/tmp/fake-dbus"
  export SSH_AUTH_SOCK="/tmp/fake-ssh.sock"
  export TMUX="/tmp/tmux-1000/default,123,0"
  export KITTY_WINDOW_ID="9"
  export GH_TOKEN="ghp_scrub_me"
  export GITHUB_TOKEN="ghs_scrub_me"
  export GIT_CONFIG_GLOBAL="/tmp/fake-gitconfig"
  export CUSTOM_SECRET_VAR="scrub-custom"
  export HV_EXTRA_SCRUB_GLOB='(EXTRA_SCRUB_*)'
  export EXTRA_SCRUB_TOKEN="scrub-extra"

  source "$LIB_PATH"
  # Idempotent double-source check
  source "$LIB_PATH"

  hv_init_session "hv-unit" "$SUITE_REAL/fake_host/.gemini" "$SUITE_REAL/fake_host/.gemini/config"
  hv_scrub_env '(CUSTOM_SECRET_*)'

  assert_eq "$HV_ORIG_HOME" "$SUITE_REAL/fake_host" "HV_ORIG_HOME captured before override"
  assert_eq "$HOME" "$HV_SESSION_REAL" "HOME overridden to canonical session dir"
  assert_eq "$ZDOTDIR" "$HV_SESSION_REAL" "ZDOTDIR isolated"
  assert_eq "${ANTIGRAVITY_GEMINI_DIR:-UNSET}" "UNSET" "ANTIGRAVITY_* scrubbed"
  assert_eq "${GEMINI_API_KEY:-UNSET}" "UNSET" "GEMINI_* scrubbed"
  assert_eq "${GOOGLE_CLOUD_PROJECT:-UNSET}" "UNSET" "GOOGLE_* scrubbed"
  assert_eq "${HTTP_PROXY:-UNSET}" "UNSET" "HTTP_PROXY scrubbed"
  assert_eq "${https_proxy:-UNSET}" "UNSET" "https_proxy scrubbed"
  assert_eq "${SSL_CERT_FILE:-UNSET}" "UNSET" "SSL_CERT_* scrubbed"
  assert_eq "${DYLD_INSERT_LIBRARIES:-UNSET}" "UNSET" "DYLD_* scrubbed"
  assert_eq "${LD_PRELOAD:-UNSET}" "UNSET" "LD_* scrubbed"
  assert_eq "${DBUS_SESSION_BUS_ADDRESS:-UNSET}" "UNSET" "DBUS_SESSION_BUS_ADDRESS scrubbed"
  assert_eq "${SSH_AUTH_SOCK:-UNSET}" "UNSET" "SSH_* scrubbed"
  assert_eq "${TMUX:-UNSET}" "UNSET" "TMUX* scrubbed"
  assert_eq "${KITTY_WINDOW_ID:-UNSET}" "UNSET" "KITTY_* scrubbed"
  assert_eq "${GH_TOKEN:-UNSET}" "UNSET" "GH_* scrubbed"
  assert_eq "${GITHUB_TOKEN:-UNSET}" "UNSET" "GITHUB_* scrubbed"
  assert_eq "${GIT_CONFIG_GLOBAL:-UNSET}" "UNSET" "GIT_* scrubbed"
  assert_eq "${EXTRA_SCRUB_TOKEN:-UNSET}" "UNSET" "HV_EXTRA_SCRUB_GLOB scrubbed"
  assert_eq "${CUSTOM_SECRET_VAR:-UNSET}" "UNSET" "extra arg glob scrubbed"

  if stat -f '%Lp' "$HV_SESSION_REAL" >/dev/null 2>&1; then
    perms="$(stat -f '%Lp' "$HV_SESSION_REAL")"
  else
    perms="$(stat -c '%a' "$HV_SESSION_REAL")"
  fi
  assert_eq "$perms" "700" "session dir mode is 0700"

  hv_provenance "$SUITE_REAL/bin/mock-zsh-wrapper" "--version" >/dev/null
  assert_eq "$HV_CLIENT_BINARY" "$REAL_ZSH" "hv_provenance unwraps exec wrapper to real binary"
  assert_match "$HV_BINARY_SHA256" '[0-9a-f](#c64)' "hv_provenance computes 64-hex SHA-256"
)
record_pass "expanded_env_scrub_home_override_0700_and_wrapper_provenance"

# --- Test 2: Cursor-aware ANSI normalizer (CUF \e[4C, \r\e[2K overwrite, OSC/DCS stripping) ---
(
  source "$LIB_PATH"

  cuf_out="$(hv_strip_ansi $'\e[1;35m?\e[0m\e[4Cfor \e[1mshortcuts\e[0m\r')"
  assert_eq "$cuf_out" "?    for shortcuts" "hv_strip_ansi expands \\e[4C to 4 spaces and strips SGR/CR"

  cuf_default="$(hv_strip_ansi $'A\e[CB\e[0CC')"
  assert_eq "$cuf_default" "A B C" "hv_strip_ansi expands \\e[C and \\e[0C to 1 space"

  cuf_capped="$(hv_strip_ansi $'\e[9999C')"
  assert_eq "${#cuf_capped}" "256" "hv_strip_ansi caps CUF space expansion at 256"

  osc_dcs_out="$(hv_strip_ansi $'\e]10;rgb:ffff/ffff/ffff\e\\\e]0;window-title\a\eP1$r0m\e\\\e^pm-secret\e\\\e_apc-data\e\\\e(B-- INSERT --\r')"
  assert_eq "$osc_dcs_out" "-- INSERT --" "hv_strip_ansi strips OSC (BEL/ST), DCS, PM, APC, and G0 charset"

  norm_out="$(hv_normalize_screen $'spinner frame 1...\r\e[2K\e[32m●\e[0m\e[4Cready\r\ndraft_line\r\e[Kfinal_line!\b\r')"
  assert_eq "$norm_out" $'●    ready\nfinal_line' "hv_normalize_screen resolves \\r\\e[2K, \\r\\e[K, \\b, and \\e[4C"
)
record_pass "cursor_aware_ansi_normalizer_cuf_erase_line_and_osc_dcs"

# --- Test 3: Deep recursive tree seal catches nested in-place mutation (even preserving dir mtime) ---
SEAL_HOST="$SUITE_REAL/seal_host"
mkdir -p "$SEAL_HOST/.gemini/config"
SETTINGS_NESTED="$SEAL_HOST/.gemini/config/settings.json"
print -rn -- '{"host":true,"mode":"orig"}' > "$SETTINGS_NESTED"
touch -r "$SETTINGS_NESTED" "$SUITE_REAL/ref_settings"
touch -r "$SEAL_HOST/.gemini/config" "$SUITE_REAL/ref_dir_cfg"
touch -r "$SEAL_HOST/.gemini" "$SUITE_REAL/ref_dir_gem"

if stat -f '%m:%z:%N' "$SEAL_HOST/.gemini" >/dev/null 2>&1; then
  SHALLOW_BEFORE="$(stat -f '%m:%z:%N' "$SEAL_HOST/.gemini" "$SEAL_HOST/.gemini/config")"
else
  SHALLOW_BEFORE="$(stat -c '%Y:%s:%n' "$SEAL_HOST/.gemini" "$SEAL_HOST/.gemini/config")"
fi

DEEP_SEAL_SCRIPT="$SUITE_REAL/test_deep_seal.zsh"
cat > "$DEEP_SEAL_SCRIPT" <<EOF
#!/usr/bin/env zsh
emulate -LR zsh
setopt errexit nounset pipefail no_aliases extendedglob no_bg_nice
source "$LIB_PATH"
hv_init_session "hv-deep-seal" "$SEAL_HOST/.gemini" "$SEAL_HOST/.gemini/config"
hv_pty_start "$REAL_ZSH" -f -c 'zmodload zsh/zselect; print -r -- "SEAL_CHILD_OK"; while true; do zselect -t 10 || true; done'
hv_pty_pump_until "SEAL_CHILD_OK" 150 || hv_fail_ctrl "child failed"

# Mutate existing nested file in-place with identical byte length & restore mtimes!
print -rn -- '{"host":true,"mode":"LEAK"}' > "$SETTINGS_NESTED"
touch -r "$SUITE_REAL/ref_settings" "$SETTINGS_NESTED"
touch -r "$SUITE_REAL/ref_dir_cfg" "$SEAL_HOST/.gemini/config"
touch -r "$SUITE_REAL/ref_dir_gem" "$SEAL_HOST/.gemini"

hv_assert_seal
hv_verdict_remediated "should never reach here"
EOF
chmod +x "$DEEP_SEAL_SCRIPT"

RC_DEEP=0
env -i PATH="$PATH" zsh -f "$DEEP_SEAL_SCRIPT" >"$SUITE_REAL/deep.out" 2>&1 || RC_DEEP=$?
DEEP_ERR="$(cat -- "$SUITE_REAL/deep.out")"
if stat -f '%m:%z:%N' "$SEAL_HOST/.gemini" >/dev/null 2>&1; then
  SHALLOW_AFTER="$(stat -f '%m:%z:%N' "$SEAL_HOST/.gemini" "$SEAL_HOST/.gemini/config")"
else
  SHALLOW_AFTER="$(stat -c '%Y:%s:%n' "$SEAL_HOST/.gemini" "$SEAL_HOST/.gemini/config")"
fi
assert_eq "$SHALLOW_AFTER" "$SHALLOW_BEFORE" "parent directory mtime/size stayed unchanged during in-place nested edit"
assert_eq "$RC_DEEP" "2" "hv_assert_seal exits 2 (CONTROL_FAIL) on nested in-place mutation"
assert_match "$DEEP_ERR" '*CONTROL_FAIL: watched host state changed during validation*' "deep seal reports watched host state violation"
record_pass "deep_recursive_tree_seal_catches_inplace_nested_mutation"

# --- Test 4: Byte-safe multi-query & 1-byte chunk-split responder (with UTF-8 ● / ─) ---
(
  source "$LIB_PATH"
  setopt localoptions no_multibyte

  bullet=$'\xe2\x97\x8f'
  rule=$'\xe2\x94\x80'
  # Interleave UTF-8 glyphs, aborted \e]10;? re-synced into \e[6n, and all 11 wire forms back-to-back
  torture="${bullet}"$'\e]10;?\e[6n'"${rule}"$'\e[5n\e[c\e[0c'"${bullet}"$'\e[>c\e[>0c'"${rule}"$'\e[?u\e]10;?\a\e]10;?\e\\'"${bullet}"$'\e]11;?\a\e]11;?\e\\'"${rule}"

  expected_joined=$'\e[1;1R|\e[0n|\e[?62;22c|\e[?62;22c|\e[>0;10;1c|\e[>0;10;1c|\e[?0u|\e]10;rgb:ffff/ffff/ffff\e\\|\e]10;rgb:ffff/ffff/ffff\e\\|\e]11;rgb:0000/0000/0000\e\\|\e]11;rgb:0000/0000/0000\e\\'

  # 4a: Single contiguous burst
  _HV_QUERY_TAIL=""
  _hv_scan_queries "$torture"
  assert_eq "${#_HV_QUERY_REPLIES[@]}" "11" "single-chunk multi-query count"
  assert_eq "${(pj:|:)_HV_QUERY_REPLIES}" "$expected_joined" "single-chunk exact reply sequence"
  assert_eq "$_HV_QUERY_TAIL" "" "single-chunk leaves empty tail"

  # 4b: 1-byte-at-a-time split across every UTF-8 and escape boundary
  _HV_QUERY_TAIL=""
  typeset -a accum_1b=()
  integer idx len=${#torture}
  for (( idx = 1; idx <= len; idx++ )); do
    _hv_scan_queries "${torture[idx]}"
    (( ${#_HV_QUERY_REPLIES[@]} > 0 )) && accum_1b+=( "${_HV_QUERY_REPLIES[@]}" )
  done
  assert_eq "${#accum_1b[@]}" "11" "1-byte split multi-query count (zero duplicates)"
  assert_eq "${(pj:|:)accum_1b}" "$expected_joined" "1-byte split exact reply parity"
  assert_eq "$_HV_QUERY_TAIL" "" "1-byte split leaves empty tail"
)

# 4c: End-to-end live zpty 1-byte split + back-to-back burst responder
QUERY_CHILD="$SUITE_REAL/bin/mock-query-torture"
cat > "$QUERY_CHILD" <<'EOF'
#!/usr/bin/env zsh
emulate -LR zsh
setopt no_aliases no_bg_nice no_multibyte
zmodload zsh/zselect zsh/system

stty -icanon -icrnl -inlcr -ixon -echo min 1 time 0 2>/dev/null || true

# Stream 1: 1-byte-at-a-time across UTF-8 ●/─ and \e[6n, \e[5n, \e[c, \e[>c, \e[?u, \e]10;?, \e]11;?
stream1=$'\xe2\x97\x8f\e[6n\xe2\x94\x80\e[5n\e[c\e[>c\e[?u\e]10;?\a\e]11;?\e\\\xe2\x97\x8f'
integer i n=${#stream1}
for (( i = 1; i <= n; i++ )); do
  syswrite -o 1 -- "${stream1[i]}" 2>/dev/null || printf '%s' "${stream1[i]}"
  (( i % 7 == 0 )) && { zselect -t 1 || true; }
done

# Stream 2: Back-to-back burst in a single write
stream2=$'\e[0c\e[>0c\e]10;?\e\\\e]11;?\a'
syswrite -o 1 -- "$stream2" 2>/dev/null || printf '%s' "$stream2"

expected=$'\e[1;1R\e[0n\e[?62;22c\e[>0;10;1c\e[?0u\e]10;rgb:ffff/ffff/ffff\e\\\e]11;rgb:0000/0000/0000\e\\\e[?62;22c\e[>0;10;1c\e]10;rgb:ffff/ffff/ffff\e\\\e]11;rgb:0000/0000/0000\e\\'

got=""
for _t in {1..150}; do
  chunk=""
  if sysread -i 0 -t 0.03 chunk 2>/dev/null; then
    got+="$chunk"
  fi
  if (( ${#got} >= ${#expected} )); then
    # Drain one extra short tick to catch any spurious duplicate reply
    extra=""
    if sysread -i 0 -t 0.03 extra 2>/dev/null; then
      got+="$extra"
    fi
    break
  fi
done

if [[ "$got" == "$expected" ]]; then
  print -r -- "QUERY_TORTURE_EXACT_11_TO_11"
else
  print -r -- "QUERY_TORTURE_MISMATCH got_len=${#got} exp_len=${#expected}"
fi
while true; do
  zselect -t 10 || true
done
EOF
chmod +x "$QUERY_CHILD"

(
  source "$LIB_PATH"
  hv_init_session "hv-qsplit" "$SUITE_REAL/fake_host/.gemini"
  hv_pty_start "$QUERY_CHILD"
  hv_pty_pump_until "QUERY_TORTURE_EXACT_11_TO_11" 200 || hv_fail_ctrl "live PTY 1-byte split query torture failed: $HV_PTY_BUF"
  hv_assert_seal >/dev/null
)
record_pass "byte_safe_multi_query_and_1byte_chunk_split_responder"

# --- Test 5: Auto `env -i` re-exec (`hv_ensure_clean_env`) preserving HV_ORIG_HOME ---
REEXEC_SCRIPT="$SUITE_REAL/test_reexec.zsh"
cat > "$REEXEC_SCRIPT" <<EOF
#!/usr/bin/env zsh
emulate -LR zsh
setopt errexit nounset pipefail no_aliases extendedglob no_bg_nice
source "$LIB_PATH"
hv_ensure_clean_env "\$@"
hv_init_session "hv-reexec"

print -r -- "BOOT=\${_HV_CLEAN_ENV_BOOTSTRAPPED:-0}"
print -r -- "ORIG_HOME=\$HV_ORIG_HOME"
print -r -- "DBUS=\${DBUS_SESSION_BUS_ADDRESS:-UNSET}"
print -r -- "PROXY=\${HTTP_PROXY:-UNSET}"
print -r -- "DYLD=\${DYLD_INSERT_LIBRARIES:-UNSET}"
print -r -- "GH=\${GH_TOKEN:-UNSET}"
print -r -- "POLLUTED=\${UNLISTED_AMBIENT_FOO:-UNSET}"
print -r -- "ARG1=\${1:-NONE}"
print -r -- "WATCH1=\${HV_HOST_WATCH_PATHS[1]:-NONE}"
hv_cleanup_session
EOF
chmod +x "$REEXEC_SCRIPT"

REEXEC_OUT="$(
  HOME="$SUITE_REAL/fake_host" \
  DBUS_SESSION_BUS_ADDRESS="unix:path=/tmp/polluted-dbus" \
  HTTP_PROXY="http://polluted.proxy:3128" \
  DYLD_INSERT_LIBRARIES="/tmp/polluted.dylib" \
  GH_TOKEN="ghp_polluted_token" \
  UNLISTED_AMBIENT_FOO="ambient_bar" \
  "$REAL_ZSH" -f "$REEXEC_SCRIPT" "--passthrough-arg"
)"
assert_match "$REEXEC_OUT" '*BOOT=1*' "hv_ensure_clean_env sets _HV_CLEAN_ENV_BOOTSTRAPPED=1"
assert_match "$REEXEC_OUT" "*ORIG_HOME=$SUITE_REAL/fake_host*" "hv_ensure_clean_env preserves HV_ORIG_HOME across env -i"
assert_match "$REEXEC_OUT" '*DBUS=UNSET*PROXY=UNSET*DYLD=UNSET*GH=UNSET*POLLUTED=UNSET*' "hv_ensure_clean_env scrubs polluted & ambient env vars via env -i"
assert_match "$REEXEC_OUT" '*ARG1=--passthrough-arg*' "hv_ensure_clean_env preserves CLI arguments"
assert_match "$REEXEC_OUT" "*WATCH1=$SUITE_REAL/fake_host/.gemini*" "hv_init_session seals real host .gemini after env -i re-exec"
record_pass "hv_ensure_clean_env_reexec_and_orig_home_preservation"

# --- Test 6: Full mock TUI validation + Asciicast v2 (.cast) + CONTROL_FAIL forensics ---
MOCK_VALIDATOR="$SUITE_REAL/validate_mock.src.zsh"
cat > "$MOCK_VALIDATOR" <<EOF
#!/usr/bin/env zsh
emulate -LR zsh
setopt errexit nounset pipefail no_aliases extendedglob no_bg_nice
source "$LIB_PATH"

MODE="\${1:-remediated}"
hv_init_session "hv-mock" "$SUITE_REAL/fake_host/.gemini" "$SUITE_REAL/fake_host/.gemini/config"
hv_provenance "$SUITE_REAL/bin/mock-tui-core" "--version"
print -r -- ""
print -r -- "=== EXECUTION TRACE ==="

hv_pty_start "$SUITE_REAL/bin/mock-tui-core"

hv_pty_pump_until "? for shortcuts" 150 || hv_fail_ctrl "mock TUI failed DSR/OSC-11 handshake or CUF prompt"
[[ "\$HV_PTY_BUF" != *"-- INSERT --"* ]] || hv_fail_ctrl "unexpected INSERT at startup"

if [[ "\$MODE" == "ctrl_fail" ]]; then
  print -r -- "fataldiagnostic: simulated subsystem fault" >> "\$HV_SESSION_REAL/app.log"
  hv_fail_ctrl "simulated control failure"
fi
if [[ "\$MODE" == "reproduced" ]]; then
  hv_log_ctrl "1" "vim_modal_active" "PASS" "handshake verified"
  hv_log_test "1" "enter_exec" "FAIL" "simulated reproduction"
  hv_assert_seal
  hv_verdict_reproduced "mock defect reproduced"
fi

hv_pty_send "i"
hv_pty_pump_until "-- INSERT --" 100 || hv_fail_ctrl "'i' failed to enter INSERT"
hv_pty_send \$'\e'
hv_pty_pump_until "for shortcuts" 100 || hv_fail_ctrl "Esc failed to return to NORMAL"
hv_log_ctrl "1" "vim_modal_active" "PASS" "NORMAL -> 'i' -> INSERT -> Esc -> NORMAL"

hv_pty_send "! printf 'NEG:%s' \"\$HV_NONCE\" > ../neg.out"
hv_pty_pump_until "activated bash mode" 100 || hv_fail_ctrl "'!' failed to enter shell mode"
hv_pty_pump_until "../neg.out" 100 || hv_fail_ctrl "neg command not echoed"
hv_pty_send \$'\n'
hv_pty_pump_until "..." 100 || hv_fail_ctrl "0x0a did not splice continuation prompt"
[[ ! -e "\$HV_SESSION_REAL/neg.out" ]] || hv_fail_ctrl "0x0a executed command unexpectedly"
hv_pty_send \$'\e'
hv_pty_pump_until "for shortcuts" 100 || hv_fail_ctrl "Esc cancel failed"
[[ ! -e "\$HV_SESSION_REAL/neg.out" ]] || hv_fail_ctrl "Esc cancel executed command"
hv_log_ctrl "2" "neg_newline_noexec" "PASS" "0x0a spliced newline without executing"
hv_log_ctrl "3" "reset_vim_routing" "PASS" "Esc restored NORMAL mode"

[[ -f "\$HV_SESSION_REAL/bg_child.pid" && ! -L "\$HV_SESSION_REAL/bg_child.pid" ]] || hv_fail_ctrl "unsafe bg_child.pid"
BG_PID="\$(<"\$HV_SESSION_REAL/bg_child.pid")"
print -r -- "\$BG_PID" > "$SUITE_REAL/observed_bg.pid"
print -r -- "\$HV_SESSION_REAL" > "$SUITE_REAL/observed_session.path"

hv_pty_send "! printf 'POS:%s:%s' \"\$HV_NONCE\" \"\\\$HOME\" > ../pos.out"
hv_pty_pump_until "activated bash mode" 100 || hv_fail_ctrl "'!' failed"
hv_pty_pump_until "../pos.out" 100 || hv_fail_ctrl "pos command not echoed"
hv_pty_send \$'\r'
hv_pty_pump_until "●" 100 || hv_fail_ctrl "missing execution bullet"
[[ -f "\$HV_SESSION_REAL/pos.out" && ! -L "\$HV_SESSION_REAL/pos.out" && -s "\$HV_SESSION_REAL/pos.out" ]] || hv_fail_ctrl "pos.out not written"
assert_payload="\$(<"\$HV_SESSION_REAL/pos.out")"
[[ "\$assert_payload" == "POS:\$HV_NONCE:\$HV_SESSION_REAL" ]] || hv_fail_ctrl "bad payload: \$assert_payload"
hv_log_test "1" "enter_exec" "PASS" "pos.out=\$assert_payload"

hv_assert_seal
hv_verdict_remediated "mock TUI validation passed"
EOF
chmod +x "$MOCK_VALIDATOR"

CAST_FILE="$SUITE_REAL/mock_session.cast"
MOCK_OUT="$(env -i PATH="$PATH" HV_RECORD_CAST="$CAST_FILE" "$REAL_ZSH" -f "$MOCK_VALIDATOR" remediated)"
OBS_BG_PID="$(slurp_regular "$SUITE_REAL/observed_bg.pid")"
OBS_SESS="$(slurp_regular "$SUITE_REAL/observed_session.path")"
assert_match "$MOCK_OUT" '*\[CTRL-1\]*PASS*\[CTRL-2\]*PASS*\[CTRL-3\]*PASS*\[TEST-1\]*PASS*\[SEAL\]*PASS*VERDICT: PASS \(REMEDIATED\)*' "mock validator trace complete"
[[ ! -e "$OBS_SESS" ]] || { print -u2 -r -- "FAIL: session dir leaked: $OBS_SESS"; exit 1; }
! kill -0 "$OBS_BG_PID" 2>/dev/null || { print -u2 -r -- "FAIL: background process-group child survived: $OBS_BG_PID"; exit 1; }

# Verify asciicast v2 header, 0600 permissions, & "i"/"o" NDJSON events
[[ -f "$CAST_FILE" && ! -L "$CAST_FILE" && -s "$CAST_FILE" ]] || { print -u2 -r -- "FAIL: HV_RECORD_CAST file not written"; exit 1; }
if stat -f '%Lp' "$CAST_FILE" >/dev/null 2>&1; then
  cast_perms="$(stat -f '%Lp' "$CAST_FILE")"
else
  cast_perms="$(stat -c '%a' "$CAST_FILE")"
fi
assert_eq "$cast_perms" "600" "HV_RECORD_CAST mode is 0600"
CAST_RAW="$(slurp_regular "$CAST_FILE")"
CAST_LINES=( "${(@f)CAST_RAW}" )
assert_match "${CAST_LINES[1]}" '{"version":2,"width":120,"height":35,"timestamp":[0-9]##,"env":{"TERM":"*","SHELL":"*"}}' "asciicast v2 header valid"
integer has_cast_i=0 has_cast_o=0 lidx
for (( lidx = 2; lidx <= ${#CAST_LINES[@]}; lidx++ )); do
  assert_match "${CAST_LINES[lidx]}" '\[[0-9]##.[0-9](#c6), "(i|o)", "*"\]' "asciicast v2 event line $lidx valid JSON tuple"
  [[ "${CAST_LINES[lidx]}" == *', "i", '* ]] && has_cast_i=1
  [[ "${CAST_LINES[lidx]}" == *', "o", '* ]] && has_cast_o=1
done
assert_eq "$has_cast_i" "1" "asciicast recorded 'i' keystroke events"
assert_eq "$has_cast_o" "1" "asciicast recorded 'o' PTY output events"

# Verify tri-state exit codes & CONTROL_FAIL stderr forensics + HV_ARTIFACTS_DIR + HV_KEEP_ON_FAIL
RC_REPRO=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$MOCK_VALIDATOR" reproduced >/dev/null 2>&1 || RC_REPRO=$?
assert_eq "$RC_REPRO" "1" "reproduced verdict exits 1"

ART_DIR="$SUITE_REAL/forensic_artifacts"
mkdir -p "$SUITE_REAL/keep_tmp"
RC_CTRL=0
env -i PATH="$PATH" TMPDIR="$SUITE_REAL/keep_tmp" HV_ARTIFACTS_DIR="$ART_DIR" HV_KEEP_ON_FAIL=1 "$REAL_ZSH" -f "$MOCK_VALIDATOR" ctrl_fail >/dev/null 2>"$SUITE_REAL/ctrl.err" || RC_CTRL=$?
CTRL_ERR="$(slurp_regular "$SUITE_REAL/ctrl.err")"
assert_eq "$RC_CTRL" "2" "control failure exits 2"
assert_match "$CTRL_ERR" '*CONTROL_FAIL: simulated control failure*--- FORENSICS \(CONTROL_FAIL\) ---*pty_tail_escaped  :*\\e\[*pty_normalized    :*log_tail \(app.log\) :*fataldiagnostic: simulated subsystem fault*KEPT_SESSION_DIR=*' "hv_fail_ctrl dumps escaped tail, normalized screen, *.log tail, and KEPT_SESSION_DIR"
[[ -s "$ART_DIR/app.log" ]] || { print -u2 -r -- "FAIL: HV_ARTIFACTS_DIR missing app.log"; exit 1; }
[[ -s "$ART_DIR/pty.raw" ]] || { print -u2 -r -- "FAIL: HV_ARTIFACTS_DIR missing pty.raw"; exit 1; }
KEPT_DIR="${${CTRL_ERR#*KEPT_SESSION_DIR=}%%$'\n'*}"
[[ -d "$KEPT_DIR" ]] || { print -u2 -r -- "FAIL: HV_KEEP_ON_FAIL did not retain $KEPT_DIR"; exit 1; }
KEPT_BG="$(slurp_regular "$KEPT_DIR/bg_child.pid")"
! kill -0 "$KEPT_BG" 2>/dev/null || { print -u2 -r -- "FAIL: HV_KEEP_ON_FAIL left child process alive"; exit 1; }
rm -rf -- "$KEPT_DIR"
record_pass "asciicast_v2_recorder_forensics_artifacts_and_tri_state_verdicts"

# --- Test 7: SIGTERM (143) & SIGINT (130) trap cleanup (parallel) ---
SIG_HARNESS="$SUITE_REAL/sig_harness.zsh"
cat > "$SIG_HARNESS" <<EOF
#!/usr/bin/env zsh
emulate -LR zsh
setopt errexit nounset pipefail no_aliases extendedglob no_bg_nice
source "$LIB_PATH"
OUT_META="\$1"
hv_init_session "hv-sig" "$SUITE_REAL/fake_host/.gemini"
hv_pty_start "$SUITE_REAL/bin/mock-tui-core"
hv_pty_pump_until "for shortcuts" 150
[[ -f "\$HV_SESSION_REAL/bg_child.pid" && ! -L "\$HV_SESSION_REAL/bg_child.pid" ]] || hv_fail_ctrl "unsafe bg_child.pid"
print -r -- "\$HV_SESSION_REAL|\$HV_CLIENT_PID|\$(<"\$HV_SESSION_REAL/bg_child.pid")" > "\$OUT_META"
while true; do
  zselect -t 5 || true
done
EOF
chmod +x "$SIG_HARNESS"

META_TERM="$SUITE_REAL/meta_TERM.txt"
META_INT="$SUITE_REAL/meta_INT.txt"
env -i PATH="$PATH" "$REAL_ZSH" -f "$SIG_HARNESS" "$META_TERM" >/dev/null 2>&1 &
PID_TERM=$!
env -i PATH="$PATH" "$REAL_ZSH" -f "$SIG_HARNESS" "$META_INT" >/dev/null 2>&1 &
PID_INT=$!

for (( _si = 0; _si < 300; _si++ )); do
  [[ -s "$META_TERM" && -s "$META_INT" ]] && break
  zselect -t 2 || true
done
[[ -s "$META_TERM" && -s "$META_INT" ]] || {
  kill -KILL "$PID_TERM" "$PID_INT" 2>/dev/null || true
  print -u2 -r -- "FAIL: signal harnesses did not start"
  exit 1
}

kill -TERM "$PID_TERM"
kill -INT "$PID_INT"

RC_SIG_TERM=0; wait "$PID_TERM" || RC_SIG_TERM=$?
RC_SIG_INT=0;  wait "$PID_INT"  || RC_SIG_INT=$?
assert_eq "$RC_SIG_TERM" "143" "SIGTERM exit code"
assert_eq "$RC_SIG_INT" "130" "SIGINT exit code"

verify_sig_meta() {
  local sig="$1" meta
  meta="$(slurp_regular "$2")"
  local sess_dir="${meta%%|*}"
  local rest="${meta#*|}"
  local client_pid="${rest%%|*}"
  local bg_pid="${rest#*|}"
  [[ ! -e "$sess_dir" ]] || { print -u2 -r -- "FAIL: SIG${sig} leaked session dir $sess_dir"; exit 1; }
  ! kill -0 "$client_pid" 2>/dev/null || { print -u2 -r -- "FAIL: SIG${sig} leaked client_pid $client_pid"; exit 1; }
  ! kill -0 "$bg_pid" 2>/dev/null || { print -u2 -r -- "FAIL: SIG${sig} leaked bg_pid $bg_pid"; exit 1; }
}
verify_sig_meta TERM "$META_TERM"
verify_sig_meta INT "$META_INT"
record_pass "sigterm_143_and_sigint_130_hermetic_cleanup"

# --- Test 8: hv-bundle, hv-closure-comment, hv-diff A/B, install/uninstall --prefix & plugin ---
# Create fast mock client binaries (buggy v1.0.0 vs fixed v1.0.1 vs broken v0.0.0) for A/B diff
make_ab_client() {
  local dest="$1" ver="$2" behavior="$3"
  cat > "$dest" <<EOF
#!/usr/bin/env zsh
emulate -LR zsh
setopt no_aliases no_bg_nice
zmodload zsh/zselect zsh/system
[[ "\${1:-}" == "--version" ]] && { print -r -- "$ver"; exit 0; }
stty -icanon -icrnl -inlcr -ixon -echo min 1 time 0 2>/dev/null || true
print -r -- "READY_PROMPT"
ch=""
for _w in {1..150}; do
  if sysread -i 0 -s 1 -t 0.05 ch 2>/dev/null; then
    break
  fi
done
if [[ "$behavior" == "fixed" ]]; then
  print -r -- "EXEC_OK:\$HOME" > "\$HOME/ab.out"
  print -r -- "● DONE"
else
  print -r -- "● IGNORED_ENTER"
fi
while true; do
  zselect -t 5 || true
done
EOF
  chmod +x "$dest"
}

make_ab_client "$SUITE_REAL/bin/client-buggy" "1.0.0-buggy" "buggy"
make_ab_client "$SUITE_REAL/bin/client-fixed" "1.0.1-fixed" "fixed"
CLIENT_MISSING="$SUITE_REAL/bin/client-missing-nonexistent"

AB_SRC="$SUITE_REAL/validate_ab.src.zsh"
AB_BUNDLED="$SUITE_REAL/validate_ab.zsh"
cat > "$AB_SRC" <<EOF
#!/usr/bin/env zsh
emulate -LR zsh
setopt errexit nounset pipefail no_aliases extendedglob no_bg_nice
source "$LIB_PATH"

TARGET_BIN="\${1:-$SUITE_REAL/bin/client-fixed}"
hv_init_session "hv-ab" "$SUITE_REAL/fake_host/.gemini"
hv_provenance "\$TARGET_BIN" "--version"
hv_pty_start "\$TARGET_BIN"
hv_pty_pump_until "READY_PROMPT" 150 || hv_fail_ctrl "client failed to reach READY_PROMPT"
hv_log_ctrl "1" "boot_ctrl" "PASS" "reached READY_PROMPT"
hv_pty_send \$'\r'
hv_pty_pump_until "●" 150 || hv_fail_ctrl "missing ● response"
if [[ ! -s "\$HV_SESSION_REAL/ab.out" ]]; then
  hv_log_test "1" "enter_submit" "FAIL" "ab.out not created"
  hv_assert_seal
  hv_verdict_reproduced "bug reproduced in \$HV_CLIENT_VERSION"
fi
hv_log_test "1" "enter_submit" "PASS" "ab.out written"
hv_assert_seal
hv_verdict_remediated "fixed in \$HV_CLIENT_VERSION"
EOF
chmod +x "$AB_SRC"

# 8a: hv-bundle & --check parity + drift detection
env -i PATH="$PATH" "$REAL_ZSH" -f "$BUNDLE_BIN" -o "$AB_BUNDLED" "$AB_SRC"
[[ -x "$AB_BUNDLED" ]] || { print -u2 -r -- "FAIL: bundled script not +x"; exit 1; }
BUNDLED_TEXT="$(slurp_regular "$AB_BUNDLED")"
assert_match "$BUNDLED_TEXT" '*\# --- BEGIN INLINED lib/hermetic_pty.zsh*\# === BEGIN HERMETIC_PTY_LIB ===*' "hv-bundle inlines library"
env -i PATH="$PATH" "$REAL_ZSH" -f "$BUNDLE_BIN" --check "$AB_SRC"
cp -- "$AB_BUNDLED" "$SUITE_REAL/validate_ab_drift.zsh"
print -r -- "# drift" >> "$SUITE_REAL/validate_ab_drift.zsh"
RC_DRIFT=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$BUNDLE_BIN" --check -o "$SUITE_REAL/validate_ab_drift.zsh" "$AB_SRC" >/dev/null 2>&1 || RC_DRIFT=$?
assert_eq "$RC_DRIFT" "1" "hv-bundle --check exits 1 on drift"

# 8b: hv-closure-comment on modular .src.zsh + standalone <details> script extraction outside repo
COMMENT_MD="$SUITE_REAL/closure_comment.md"
COMMENT_CAST="$SUITE_REAL/closure.cast"
env -i PATH="$PATH" "$REAL_ZSH" -f "$COMMENT_BIN" \
  --issue "#9999" \
  --summary "Modular closure summary paragraph." \
  --record-cast "$COMMENT_CAST" \
  --output "$COMMENT_MD" \
  "$AB_SRC" -- "$SUITE_REAL/bin/client-fixed"

COMMENT_CONTENT="$(slurp_regular "$COMMENT_MD")"
assert_match "$COMMENT_CONTENT" '*Verified fixed \(`REMEDIATED`\)*1.0.1-fixed*\#9999 is ready to close.*' "closure comment headline"
assert_match "$COMMENT_CONTENT" '*Modular closure summary paragraph.*validate_ab.zsh*\# --- BEGIN INLINED lib/hermetic_pty.zsh*' "closure comment embeds bundled standalone script"
[[ -s "$COMMENT_CAST" ]] || { print -u2 -r -- "FAIL: hv-closure-comment --record-cast missing"; exit 1; }

# Extract ```zsh ... ``` block from <details> and run in an outside temp directory
mkdir -p "$SUITE_REAL/isolated_run"
EXTRACTED_ZSH="$SUITE_REAL/isolated_run/extracted_validator.zsh"
() {
  local line in_zsh=0
  for line in "${(@f)COMMENT_CONTENT}"; do
    if [[ "$line" == '```zsh' ]]; then
      in_zsh=1
      continue
    elif (( in_zsh )) && [[ "$line" == '```' ]]; then
      break
    elif (( in_zsh )); then
      print -r -- "$line"
    fi
  done > "$EXTRACTED_ZSH"
}
EXTRACTED_OUT="$(cd "$SUITE_REAL/isolated_run" && env -i PATH="$PATH" "$REAL_ZSH" -f "$EXTRACTED_ZSH" "$SUITE_REAL/bin/client-fixed")"
assert_match "$EXTRACTED_OUT" '*VERDICT: PASS \(REMEDIATED\)*' "extracted <details> script runs 100% standalone outside repo"

RC_BAD_COMMENT=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$COMMENT_BIN" "$AB_BUNDLED" -- "$CLIENT_MISSING" >/dev/null 2>&1 || RC_BAD_COMMENT=$?
assert_eq "$RC_BAD_COMMENT" "2" "hv-closure-comment rejects CONTROL_FAIL runs"

# 8c: hv-diff A/B (VERIFIED FIX rc=0, REGRESSION rc=1, CONTROL_FAIL rc=2)
DIFF_MD="$SUITE_REAL/diff_report.md"
DIFF_CAST_DIR="$SUITE_REAL/diff_casts"
env -i PATH="$PATH" "$REAL_ZSH" -f "$DIFF_BIN" \
  -a "v1.0.0=$SUITE_REAL/bin/client-buggy" \
  -b "v1.0.1=$SUITE_REAL/bin/client-fixed" \
  --issue "#9999" \
  --record-cast-dir "$DIFF_CAST_DIR" \
  --output "$DIFF_MD" \
  "$AB_SRC"

DIFF_CONTENT="$(slurp_regular "$DIFF_MD")"
assert_match "$DIFF_CONTENT" '*VERIFIED FIX \(`REPRODUCED -> REMEDIATED`\)*v1.0.0*v1.0.1*\| Target \| Binary \| Version \|*1/1 PASS + SEAL*' "hv-diff emits VERIFIED FIX headline and comparison table"
[[ -s "$DIFF_CAST_DIR/a-v1.0.0.cast" && -s "$DIFF_CAST_DIR/b-v1.0.1.cast" ]] || { print -u2 -r -- "FAIL: hv-diff --record-cast-dir missing cast files"; exit 1; }

RC_REG=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$DIFF_BIN" -a "v1.0.1=$SUITE_REAL/bin/client-fixed" -b "v1.0.0=$SUITE_REAL/bin/client-buggy" "$AB_BUNDLED" >"$SUITE_REAL/reg.out" 2>&1 || RC_REG=$?
REG_OUT="$(slurp_regular "$SUITE_REAL/reg.out")"
assert_eq "$RC_REG" "1" "hv-diff exits 1 on REGRESSION DETECTED"
assert_match "$REG_OUT" '*REGRESSION DETECTED \(`REMEDIATED -> REPRODUCED`\)*' "hv-diff classifies regression"

RC_DIFF_CTRL=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$DIFF_BIN" -a "$CLIENT_MISSING" -b "$CLIENT_MISSING" "$AB_BUNDLED" >/dev/null 2>&1 || RC_DIFF_CTRL=$?
assert_eq "$RC_DIFF_CTRL" "2" "hv-diff exits 2 when either binary suffers CONTROL_FAIL"

# 8d: install.sh --prefix / uninstall.sh --prefix + zsh-hermetic-validate.plugin.zsh sourcing
PREFIX_DIR="$SUITE_REAL/install_prefix"
mkdir -p "$PREFIX_DIR"
env -i PATH="$PATH" "$REAL_ZSH" -f "$INSTALL_BIN" --dry-run --prefix "$PREFIX_DIR" >/dev/null
[[ ! -e "$PREFIX_DIR/bin" ]] || { print -u2 -r -- "FAIL: install.sh --dry-run modified filesystem"; exit 1; }

env -i PATH="$PATH" "$REAL_ZSH" -f "$INSTALL_BIN" --prefix "$PREFIX_DIR" >/dev/null
env -i PATH="$PATH" "$REAL_ZSH" -f "$INSTALL_BIN" --prefix "$PREFIX_DIR" >/dev/null
for _b in hv-bundle hv-closure-comment hv-diff hv-issue-report; do
  [[ -L "$PREFIX_DIR/bin/$_b" && -x "$PREFIX_DIR/bin/$_b" ]] || { print -u2 -r -- "FAIL: missing installed binary symlink $_b"; exit 1; }
done
for _c in _hv-bundle _hv-closure-comment _hv-diff _hv-issue-report; do
  [[ -L "$PREFIX_DIR/share/zsh/site-functions/$_c" ]] || { print -u2 -r -- "FAIL: missing installed completion symlink $_c"; exit 1; }
done

env -i PATH="$PATH" "$REAL_ZSH" -f "$UNINSTALL_BIN" --prefix "$PREFIX_DIR" >/dev/null
LEFTOVERS=( "$PREFIX_DIR"/**/*(DN) )
assert_eq "${#LEFTOVERS[@]}" "0" "uninstall.sh --prefix removes symlinks and prunes empty dirs"

PLUGIN_CHECK="$(env -i PATH="$PATH" "$REAL_ZSH" -f -c '
  source "$1"
  print -r -- "ROOT=$HV_ROOT_DIR"
  print -r -- "LIB=$HV_LIB_PATH"
  print -r -- "BUNDLE=$(whence -p hv-bundle)"
  print -r -- "DIFF=$(whence -p hv-diff)"
  print -r -- "REPORT=$(whence -p hv-issue-report)"
  print -r -- "FUNCS=${+functions[_hv-bundle]}:${+functions[_hv-closure-comment]}:${+functions[_hv-diff]}:${+functions[_hv-issue-report]}:${+functions[zsh_hermetic_validate_plugin_unload]}"
' _ "$PLUGIN_FILE")"
assert_match "$PLUGIN_CHECK" "*ROOT=$REPO_ROOT*LIB=$REPO_ROOT/lib/hermetic_pty.zsh*BUNDLE=$REPO_ROOT/bin/hv-bundle*DIFF=$REPO_ROOT/bin/hv-diff*REPORT=$REPO_ROOT/bin/hv-issue-report*FUNCS=1:1:1:1:1*" "plugin exports HV_ROOT_DIR/HV_LIB_PATH, PATH, autoloaded completions, and unload function"

record_pass "cli_toolchain_bundle_closure_diff_installer_and_plugin"

# --- Test 9: Zsh security hardening (ACE #2, RFC 8259 0x00..0x1f, strict options, PATH="", PMSPEC/unload, symlink & installer safety) ---
# 9a: ACE #2 bare-glob-qualifier defense in hv_scrub_env + RFC 8259 full control-char JSON escaping
(
  cd "$SUITE_REAL"
  touch "$SUITE_REAL/dummy_glob_target"
  ACE_MARKER="$SUITE_REAL/ace_glob_pwned"
  export HV_EXTRA_SCRUB_GLOB="*(e:touch $ACE_MARKER:)"
  source "$LIB_PATH"
  hv_scrub_env "*(e:touch $ACE_MARKER:)" "[unclosed_bad_pattern"
  [[ ! -e "$ACE_MARKER" ]] || { print -u2 -r -- "FAIL: bare glob qualifier executed in hv_scrub_env"; exit 1; }

  # Verify all RFC 8259 control bytes 0x00..0x1f + quotes + backslashes + UTF-8
  local ctrl_in=$'A\x00\x01\x07\x08\x09\x0a\x0b\x0c\x0d\x1b\x1f"\\●Z'
  local REPLY=""
  _hv_json_escape "$ctrl_in"
  assert_eq "$REPLY" 'A\u0000\u0001\u0007\b\t\n\u000b\f\r\u001b\u001f\"\\●Z' "RFC 8259 U+0000..U+001F control-char JSON escaping"
)

# 9b: Strict Zsh options (nounset, ksh_arrays, sh_word_split, err_exit, no_aliases, no_function_argzero) + PATH="" + PMSPEC + plugin_unload
STRICT_CHECK="$(env -i "$REAL_ZSH" -f -c '
  setopt nounset ksh_arrays sh_word_split err_exit no_aliases no_function_argzero
  PATH=""

  plugin_loader() { source "$1"; }
  plugin_loader "$1"

  _hv-diff() { print -r -- "USER_CUSTOM_COMP"; }
  root_loaded="$HV_ROOT_DIR"
  has_unload="${+functions[zsh_hermetic_validate_plugin_unload]}"
  zsh_hermetic_validate_plugin_unload
  after_unload_root="${HV_ROOT_DIR:-UNSET}"
  after_unload_fn="${+functions[zsh_hermetic_validate_plugin_unload]}"
  preserved_custom="${+functions[_hv-diff]}:${+functions[_hv-bundle]}"

  PMSPEC="0f"
  fpath_before="${#fpath[@]}"
  plugin_loader "$1"
  fpath_after="${#fpath[@]}"
  zsh_hermetic_validate_plugin_unload

  PATH=""
  source "$2"
  s1="$(hv_strip_ansi $'\''\e[32mOK\e[0m\e[2CEND\r'\'')"
  s2="$(hv_normalize_screen $'\''old\r\e[2Knew!\b'\'')"
  hv_init_session "hv-strict-opt" "$3"
  sess_created="$HV_SESSION_REAL"
  PATH=""
  hv_cleanup_session
  [[ ! -e "$sess_created" ]] || exit 9

  print -r -- "STRICT_OK|root=$root_loaded|unload=$has_unload->$after_unload_fn|env=$after_unload_root|custom=$preserved_custom|pmspec=$(( fpath_after - fpath_before ))|s1=$s1|s2=$s2"
' _ "$PLUGIN_FILE" "$LIB_PATH" "$SUITE_REAL/fake_host/.gemini")"
assert_eq "$STRICT_CHECK" "STRICT_OK|root=$REPO_ROOT|unload=1->0|env=UNSET|custom=1:0|pmspec=0|s1=OK  END|s2=new" "strict options, PATH='', no_function_argzero, PMSPEC=0f, and safe plugin_unload"

# 9c: Symlink-clobber rejection on hv-bundle -o & HV_RECORD_CAST
INNOCENT_FILE="$SUITE_REAL/innocent_target.txt"
print -r -- "DO_NOT_CLOBBER" > "$INNOCENT_FILE"
EVIL_LINK="$SUITE_REAL/evil_out.zsh"
ln -s "$INNOCENT_FILE" "$EVIL_LINK"
RC_SYM_BUNDLE=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$BUNDLE_BIN" -o "$EVIL_LINK" "$AB_SRC" >/dev/null 2>&1 || RC_SYM_BUNDLE=$?
assert_eq "$RC_SYM_BUNDLE" "2" "hv-bundle refuses to clobber symlink output path"
assert_eq "$(slurp_regular "$INNOCENT_FILE")" "DO_NOT_CLOBBER" "symlink target untouched by hv-bundle"

EVIL_CAST="$SUITE_REAL/evil.cast"
ln -s "$INNOCENT_FILE" "$EVIL_CAST"
RC_SYM_CAST=0
env -i PATH="$PATH" HV_RECORD_CAST="$EVIL_CAST" "$REAL_ZSH" -f "$AB_BUNDLED" "$SUITE_REAL/bin/client-fixed" >/dev/null 2>&1 || RC_SYM_CAST=$?
assert_eq "$RC_SYM_CAST" "2" "HV_RECORD_CAST refuses to write through symlink"
assert_eq "$(slurp_regular "$INNOCENT_FILE")" "DO_NOT_CLOBBER" "symlink target untouched by HV_RECORD_CAST"

# 9d: Safe install.sh / uninstall.sh (0700 parent dir preserved, foreign symlink untouched, ZSH=/path/to/zsh binary guard)
PRIV_PREFIX="$SUITE_REAL/priv_prefix_700"
mkdir -p "$PRIV_PREFIX"
chmod 700 "$PRIV_PREFIX"
env -i ZSH="$REAL_ZSH" PATH="" "$REAL_ZSH" -f "$INSTALL_BIN" --no-omz --prefix "$PRIV_PREFIX" >/dev/null
if stat -f '%Lp' "$PRIV_PREFIX" >/dev/null 2>&1; then
  priv_perms="$(stat -f '%Lp' "$PRIV_PREFIX")"
else
  priv_perms="$(stat -c '%a' "$PRIV_PREFIX")"
fi
assert_eq "$priv_perms" "700" "install.sh preserves 0700 permissions on pre-existing user directory"

# Replace hv-diff symlink with a foreign symlink and add a user regular file
rm -f -- "$PRIV_PREFIX/bin/hv-diff"
ln -s "$INNOCENT_FILE" "$PRIV_PREFIX/bin/hv-diff"
print -r -- "USER_BIN" > "$PRIV_PREFIX/bin/custom-user-tool"

RC_FOREIGN_INSTALL=0
env -i ZSH="$REAL_ZSH" PATH="" "$REAL_ZSH" -f "$INSTALL_BIN" --no-omz --prefix "$PRIV_PREFIX" >/dev/null 2>&1 || RC_FOREIGN_INSTALL=$?
assert_eq "$RC_FOREIGN_INSTALL" "1" "install.sh refuses to clobber foreign symlink"

env -i ZSH="$REAL_ZSH" PATH="" "$REAL_ZSH" -f "$UNINSTALL_BIN" --no-omz --prefix "$PRIV_PREFIX" >/dev/null
[[ ! -e "$PRIV_PREFIX/bin/hv-bundle" && ! -L "$PRIV_PREFIX/bin/hv-bundle" ]] || { print -u2 -r -- "FAIL: uninstall.sh left repo symlink"; exit 1; }
[[ -L "$PRIV_PREFIX/bin/hv-diff" ]] || { print -u2 -r -- "FAIL: uninstall.sh deleted foreign symlink"; exit 1; }
[[ -f "$PRIV_PREFIX/bin/custom-user-tool" ]] || { print -u2 -r -- "FAIL: uninstall.sh deleted user file"; exit 1; }

# 9e: Hermetic `make install` / `make uninstall` with DESTDIR + PREFIX staging & 0700 dir preservation
if whence -p make >/dev/null 2>&1; then
  MAKE_STAGE="$SUITE_REAL/make_destdir"
  MAKE_PRIV="$SUITE_REAL/make_priv_700"
  mkdir -p "$MAKE_STAGE" "$MAKE_PRIV"
  chmod 700 "$MAKE_PRIV"

  env -i PATH="$PATH" make -C "$REPO_ROOT" install DESTDIR="$MAKE_STAGE" PREFIX="/usr/local" >/dev/null
  for _b in hv-bundle hv-closure-comment hv-diff hv-issue-report; do
    [[ -f "$MAKE_STAGE/usr/local/bin/$_b" && ! -L "$MAKE_STAGE/usr/local/bin/$_b" && -x "$MAKE_STAGE/usr/local/bin/$_b" ]] || { print -u2 -r -- "FAIL: make install missing executable $_b"; exit 1; }
  done
  [[ -f "$MAKE_STAGE/usr/local/lib/hermetic_pty.zsh" && ! -L "$MAKE_STAGE/usr/local/lib/hermetic_pty.zsh" ]] || { print -u2 -r -- "FAIL: make install missing lib/hermetic_pty.zsh"; exit 1; }
  for _c in _hv-bundle _hv-closure-comment _hv-diff _hv-issue-report; do
    [[ -f "$MAKE_STAGE/usr/local/share/zsh/site-functions/$_c" && ! -L "$MAKE_STAGE/usr/local/share/zsh/site-functions/$_c" ]] || { print -u2 -r -- "FAIL: make install missing completion $_c"; exit 1; }
  done
  # Verify staged `hv-bundle` resolves its installed sibling `lib/hermetic_pty.zsh` standalone
  STAGED_OUT="$SUITE_REAL/staged_bundled.zsh"
  env -i PATH="$PATH" "$REAL_ZSH" -f "$MAKE_STAGE/usr/local/bin/hv-bundle" -o "$STAGED_OUT" "$AB_SRC"
  [[ -s "$STAGED_OUT" && -x "$STAGED_OUT" ]] || { print -u2 -r -- "FAIL: staged hv-bundle failed to bundle standalone"; exit 1; }

  print -r -- "KEEP_ME" > "$MAKE_STAGE/usr/local/bin/sibling-user-bin"
  env -i PATH="$PATH" make -C "$REPO_ROOT" uninstall DESTDIR="$MAKE_STAGE" PREFIX="/usr/local" >/dev/null
  [[ ! -e "$MAKE_STAGE/usr/local/bin/hv-bundle" && ! -e "$MAKE_STAGE/usr/local/bin/hv-issue-report" && ! -e "$MAKE_STAGE/usr/local/lib/hermetic_pty.zsh" && ! -e "$MAKE_STAGE/usr/local/share/zsh/site-functions/_hv-issue-report" ]] || { print -u2 -r -- "FAIL: make uninstall left installed files behind"; exit 1; }
  [[ -f "$MAKE_STAGE/usr/local/bin/sibling-user-bin" ]] || { print -u2 -r -- "FAIL: make uninstall removed unrelated sibling file"; exit 1; }

  env -i PATH="$PATH" make -C "$REPO_ROOT" install PREFIX="$MAKE_PRIV" >/dev/null
  if stat -f '%Lp' "$MAKE_PRIV" >/dev/null 2>&1; then
    make_priv_perms="$(stat -f '%Lp' "$MAKE_PRIV")"
  else
    make_priv_perms="$(stat -c '%a' "$MAKE_PRIV")"
  fi
  assert_eq "$make_priv_perms" "700" "make install preserves 0700 permissions on pre-existing PREFIX directory"
  env -i PATH="$PATH" make -C "$REPO_ROOT" uninstall PREFIX="$MAKE_PRIV" >/dev/null
  MAKE_LEFTOVERS=( "$MAKE_PRIV"/**/*(DN) )
  assert_eq "${#MAKE_LEFTOVERS[@]}" "0" "make uninstall cleans installed tree without leaving empty dirs"
fi

record_pass "zsh_security_hardening_strict_options_empty_path_plugin_standard_and_symlink_safety"

# --- Test 10: Hermetic new-issue reporting (`hv-issue-report`, `hv-diff --mode report`, `hv_provenance_source`, `hv_assert_seal --no-pty`) ---
# Create a non-executable sourced Zsh plugin function (mode 0644) and a passing baseline binary inside fake_host.
mkdir -p "$SUITE_REAL/fake_host/plugins"
MOCK_PLUGIN_BUGGY="$SUITE_REAL/fake_host/plugins/mock-fn.zsh"
cat > "$MOCK_PLUGIN_BUGGY" <<'EOF'
# Non-executable Zsh shell function plugin (mode 0644)
mock_fn() {
  emulate -L zsh
  if [[ "${1:-}" == "--version" ]]; then
    print -r -- "mock-fn 1.0.0"
    return 0
  fi
  if [[ "${1:-}" == "clean" ]]; then
    print -r -- "CLEAN_OK"
    return 0
  fi
  print -u2 -r -- "mock_fn: error: zeroPaddedFilemode failure"
  return 1
}
EOF
chmod 644 "$MOCK_PLUGIN_BUGGY"

MOCK_BASELINE_BIN="$SUITE_REAL/fake_host/plugins/mock-baseline"
cat > "$MOCK_BASELINE_BIN" <<'EOF'
#!/usr/bin/env zsh
emulate -LR zsh
if [[ "${1:-}" == "--version" ]]; then
  print -r -- "mock-baseline 2.0.0"
  exit 0
fi
print -r -- "OK:$1"
exit 0
EOF
chmod 755 "$MOCK_BASELINE_BIN"

REPRO_SRC="$SUITE_REAL/repro_plugin_defect.src.zsh"
cat > "$REPRO_SRC" <<EOF
#!/usr/bin/env zsh
emulate -LR zsh
setopt errexit nounset pipefail no_aliases extendedglob no_bg_nice
source "$LIB_PATH"

TARGET="\${1:-}"
ORIG_HOST_HOME="\${HV_PRESERVED_ORIG_HOME:-\${HOME:-}}"
if [[ -n "\$ORIG_HOST_HOME" ]]; then
  hv_init_session "hv-repro" "\$ORIG_HOST_HOME/.gemini"
else
  hv_init_session "hv-repro"
fi

if [[ "\$TARGET" == *.zsh ]]; then
  hv_provenance_source "\$TARGET" "mock_fn" "--version"
  print -r -- ""
  print -r -- "=== EXECUTION TRACE ==="
  source -- "\$HV_CLIENT_ENTRY"
  out_ctrl="\$(mock_fn clean 2>&1)" || hv_fail_ctrl "clean control failed"
  [[ "\$out_ctrl" == "CLEAN_OK" ]] || hv_fail_ctrl "unexpected clean output: \$out_ctrl"
  hv_log_ctrl "1" "clean_control" "PASS" "mock_fn clean succeeded"
  rc_t=0
  out_t="\$(mock_fn legacy 2>&1)" || rc_t=\$?
  if (( rc_t != 0 )); then
    hv_log_test "1" "legacy_case" "FAIL" "exit=\$rc_t | \$out_t"
    hv_assert_seal --no-pty
    hv_verdict_reproduced "mock_fn failed on legacy fixture: \$out_t"
  fi
  hv_log_test "1" "legacy_case" "PASS" "\$out_t"
  hv_assert_seal --no-pty
  hv_verdict_remediated "mock_fn handled legacy fixture"
else
  hv_provenance "\$TARGET" "--version"
  print -r -- ""
  print -r -- "=== EXECUTION TRACE ==="
  out_ctrl="\$("\$HV_CLIENT_CMD" clean 2>&1)" || hv_fail_ctrl "baseline clean control failed"
  [[ "\$out_ctrl" == "OK:clean" ]] || hv_fail_ctrl "unexpected baseline clean output: \$out_ctrl"
  hv_log_ctrl "1" "clean_control" "PASS" "baseline clean succeeded"
  out_t="\$("\$HV_CLIENT_CMD" legacy 2>&1)" || {
    hv_log_test "1" "legacy_case" "FAIL" "\$out_t"
    hv_assert_seal --no-pty
    hv_verdict_reproduced "baseline failed on legacy fixture"
  }
  hv_log_test "1" "legacy_case" "PASS" "\$out_t"
  hv_assert_seal --no-pty
  hv_verdict_remediated "baseline handled legacy fixture"
fi
EOF
chmod +x "$REPRO_SRC"

# 10a: Verify default hv_assert_seal STILL fails without PTY PID, while --no-pty passes
RC_NOPTY_STRICT=0
env -i PATH="$PATH" "$REAL_ZSH" -f -c '
  source "$1"
  hv_init_session "hv-strict-seal" "$2"
  hv_assert_seal
' _ "$LIB_PATH" "$SUITE_REAL/fake_host/.gemini" >/dev/null 2>&1 || RC_NOPTY_STRICT=$?
assert_eq "$RC_NOPTY_STRICT" "2" "default hv_assert_seal still enforces observed PTY client PID"

# 10b: Single-target hv-issue-report (rc=1 -> exit 0 + Markdown + $HOME redaction + standalone extraction)
ISSUE_MD="$SUITE_REAL/new_issue_report.md"
env -i PATH="$PATH" HOME="$SUITE_REAL/fake_host" "$REAL_ZSH" -f "$REPORT_BIN" \
  --title "mock_fn fails on legacy fixture" \
  --repo "example/mock-plugin" \
  --summary "Sourced shell function fails on legacy input." \
  --repro-cmd "mock_fn legacy" \
  --expected "mock_fn legacy succeeds." \
  --actual "mock_fn exits 1 with zeroPaddedFilemode error." \
  --output "$ISSUE_MD" \
  "$REPRO_SRC" -- "$MOCK_PLUGIN_BUGGY"

ISSUE_CONTENT="$(slurp_regular "$ISSUE_MD")"
assert_match "$ISSUE_CONTENT" '*\# mock_fn fails on legacy fixture*Hermetic Issue Report \(`DEFECT REPRODUCED`\)*mock-fn 1.0.0*example/mock-plugin*' "hv-issue-report emits structured GitHub issue Markdown"
assert_match "$ISSUE_CONTENT" '*~/plugins/mock-fn.zsh*' "hv-issue-report redacts host HOME to ~ by default"
[[ "$ISSUE_CONTENT" != *"$SUITE_REAL/fake_host"* ]] || { print -u2 -r -- "FAIL: hv-issue-report leaked unredacted host HOME"; exit 1; }
assert_match "$ISSUE_CONTENT" '*\| Symbol \| `mock_fn` \|*1/1 PASS + SEAL*How to Replicate Hermetically*' "hv-issue-report records sourced symbol, controls, and replication snippet"

# Extract standalone reproducer from hv-issue-report <details> and verify it runs outside repo with rc=1
mkdir -p "$SUITE_REAL/isolated_repro"
EXTRACTED_REPRO="$SUITE_REAL/isolated_repro/extracted_repro.zsh"
() {
  local line in_zsh=0
  for line in "${(@f)ISSUE_CONTENT}"; do
    if [[ "$line" == '```zsh' ]]; then
      in_zsh=1
      continue
    elif (( in_zsh )) && [[ "$line" == '```' ]]; then
      break
    elif (( in_zsh )); then
      print -r -- "$line"
    fi
  done > "$EXTRACTED_REPRO"
}
RC_EXT_REPRO=0
(cd "$SUITE_REAL/isolated_repro" && env -i PATH="$PATH" "$REAL_ZSH" -f "$EXTRACTED_REPRO" "$MOCK_PLUGIN_BUGGY") >"$SUITE_REAL/ext_repro.out" 2>&1 || RC_EXT_REPRO=$?
assert_eq "$RC_EXT_REPRO" "1" "extracted hv-issue-report standalone script reproduces defect (rc=1) outside repo"
assert_match "$(slurp_regular "$SUITE_REAL/ext_repro.out")" '*\[CTRL-1\]*PASS*\[TEST-1\]*FAIL*\[SEAL\]*PASS*VERDICT: FAIL \(REPRODUCED\)*' "extracted standalone reproducer preserves full trace and seal"

# 10c: --no-redact-home preserves full path; rc=0 refuses false report (exit 1); rc=2 refuses CONTROL_FAIL (exit 2); symlink rejected
ISSUE_UNREDACTED="$(env -i PATH="$PATH" HOME="$SUITE_REAL/fake_host" "$REAL_ZSH" -f "$REPORT_BIN" --no-redact-home "$REPRO_SRC" -- "$MOCK_PLUGIN_BUGGY")"
assert_match "$ISSUE_UNREDACTED" "*$MOCK_PLUGIN_BUGGY*" "hv-issue-report --no-redact-home preserves full host path"

RC_FALSE_REPORT=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$REPORT_BIN" "$REPRO_SRC" -- "$MOCK_BASELINE_BIN" >/dev/null 2>&1 || RC_FALSE_REPORT=$?
assert_eq "$RC_FALSE_REPORT" "1" "hv-issue-report refuses false bug report when reproducer exits 0"

RC_CTRL_REPORT=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$REPORT_BIN" "$REPRO_SRC" -- "$CLIENT_MISSING" >/dev/null 2>&1 || RC_CTRL_REPORT=$?
assert_eq "$RC_CTRL_REPORT" "2" "hv-issue-report rejects CONTROL_FAIL (rc=2)"

EVIL_REPORT="$SUITE_REAL/evil_report.md"
ln -s "$INNOCENT_FILE" "$EVIL_REPORT"
RC_SYM_REPORT=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$REPORT_BIN" -o "$EVIL_REPORT" "$REPRO_SRC" -- "$MOCK_PLUGIN_BUGGY" >/dev/null 2>&1 || RC_SYM_REPORT=$?
assert_eq "$RC_SYM_REPORT" "2" "hv-issue-report refuses to clobber symlink output path"
assert_eq "$(slurp_regular "$INNOCENT_FILE")" "DO_NOT_CLOBBER" "symlink target untouched by hv-issue-report"

# 10d: Comparative baseline-vs-subject issue reporting (`hv-diff --mode report` & `hv-issue-report -a -b`)
DIFF_REPORT_MD="$SUITE_REAL/diff_issue_report.md"
env -i PATH="$PATH" HOME="$SUITE_REAL/fake_host" "$REAL_ZSH" -f "$DIFF_BIN" \
  --mode report \
  -a "baseline=$MOCK_BASELINE_BIN" \
  -b "mock-fn=$MOCK_PLUGIN_BUGGY" \
  --title "mock_fn diverges from baseline on legacy fixture" \
  --repo "example/mock-plugin" \
  --repro-cmd "mock_fn legacy" \
  --expected "Matches baseline success." \
  --actual "Fails with zeroPaddedFilemode." \
  --output "$DIFF_REPORT_MD" \
  "$REPRO_SRC"

DIFF_REPORT_CONTENT="$(slurp_regular "$DIFF_REPORT_MD")"
assert_match "$DIFF_REPORT_CONTENT" '*NEW ISSUE REPRODUCED vs. BASELINE \(`BASELINE PASS -> SUBJECT REPRODUCED`\)*Baseline \(`A`\)*`PASS`*Subject \(`B`\)*`REPRODUCED`*~/plugins/mock-fn.zsh*' "hv-diff --mode report emits comparative GitHub issue report with HOME redaction"
[[ "$DIFF_REPORT_CONTENT" != *"$SUITE_REAL/fake_host"* ]] || { print -u2 -r -- "FAIL: hv-diff --mode report leaked unredacted host HOME"; exit 1; }

# Verify `hv-issue-report -a ... -b ...` delegates cleanly to `hv-diff --mode report`
DELEG_REPORT="$(env -i PATH="$PATH" HOME="$SUITE_REAL/fake_host" "$REAL_ZSH" -f "$REPORT_BIN" -a "baseline=$MOCK_BASELINE_BIN" -b "mock-fn=$MOCK_PLUGIN_BUGGY" "$REPRO_SRC")"
assert_match "$DELEG_REPORT" '*NEW ISSUE REPRODUCED vs. BASELINE \(`BASELINE PASS -> SUBJECT REPRODUCED`\)*' "hv-issue-report -a -b delegates to comparative report mode"

# Reject non-(0->1) outcomes in report mode: 0->0, 1->0, 1->1 all exit 1; CONTROL_FAIL exits 2
RC_REP_00=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$DIFF_BIN" --mode report -a "$MOCK_BASELINE_BIN" -b "$MOCK_BASELINE_BIN" "$REPRO_SRC" >/dev/null 2>&1 || RC_REP_00=$?
assert_eq "$RC_REP_00" "1" "hv-diff --mode report exits 1 when subject does not reproduce (0->0)"

RC_REP_10=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$DIFF_BIN" --mode report -a "$MOCK_PLUGIN_BUGGY" -b "$MOCK_BASELINE_BIN" "$REPRO_SRC" >/dev/null 2>&1 || RC_REP_10=$?
assert_eq "$RC_REP_10" "1" "hv-diff --mode report exits 1 when baseline fails and subject passes (1->0)"

RC_REP_11=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$DIFF_BIN" --mode report -a "$MOCK_PLUGIN_BUGGY" -b "$MOCK_PLUGIN_BUGGY" "$REPRO_SRC" >/dev/null 2>&1 || RC_REP_11=$?
assert_eq "$RC_REP_11" "1" "hv-diff --mode report exits 1 when baseline fails (1->1)"

RC_REP_CTRL=0
env -i PATH="$PATH" "$REAL_ZSH" -f "$DIFF_BIN" --mode report -a "$CLIENT_MISSING" -b "$MOCK_PLUGIN_BUGGY" "$REPRO_SRC" >/dev/null 2>&1 || RC_REP_CTRL=$?
assert_eq "$RC_REP_CTRL" "2" "hv-diff --mode report exits 2 on CONTROL_FAIL"

record_pass "hermetic_new_issue_reporting_source_provenance_no_pty_seal_and_comparative_gates"

print -r -- "ALL $PASS_COUNT TEST GROUPS PASSED"
