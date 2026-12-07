#!/usr/bin/env zsh
# SPDX-License-Identifier: MIT
# Hermetic zsh -f validation & trace for google-antigravity/antigravity-cli#1579
emulate -LR zsh
setopt errexit nounset pipefail no_aliases extendedglob no_bg_nice

source "${0:A:h}/../../lib/hermetic_pty.zsh"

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
