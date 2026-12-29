-- SPDX-License-Identifier: MIT
/-
  HermeticValidate.Verdict
  Tri-state epistemic validation verdict (`REMEDIATED` = 0, `REPRODUCED` = 1,
  `CONTROL_FAIL` = 2), anti-vacuity & refutation-resistance soundness proofs,
  closure-comment gate (`hv-closure-comment`), and A/B differential transition
  soundness (`hv-diff`).
-/

namespace HermeticValidate

/-- Evidence vector collected during a single hermetic PTY validation run
    (`lib/hermetic_pty.zsh` + `validations/antigravity-cli-1579`). -/
structure RunEvidence where
  modalActiveCtrl      : Bool -- `[CTRL-1]` subsystem / Vim modal keymap verified active
  negNewlineNoExecCtrl : Bool -- `[CTRL-2]` negative control (`0x0a` / cancel) did not execute
  routingRestoredCtrl  : Bool -- `[CTRL-3]` transient mode exit restored modal keybinding scope
  targetTestsPassed    : Bool -- `[TEST-*]` target defect positive assertions passed
  sealPassed           : Bool -- `[SEAL]`   session dir removed, PTY procs dead, host tree untouched
  deriving Repr, DecidableEq, Inhabited

/-- Epistemic tri-state outcome of a hermetic validation harness. -/
inductive Verdict where
  | remediated  -- `0`: All controls & seal passed, target defect verified fixed
  | reproduced  -- `1`: All controls & seal passed, target defect cleanly reproduced
  | controlFail -- `2`: Precondition, boot, negative control, or hermetic seal failed
  deriving Repr, DecidableEq, Inhabited

/-- Canonical POSIX exit code contract (`docs/METHODOLOGY.md` §3). -/
def exitCode : Verdict → Nat
  | .remediated  => 0
  | .reproduced  => 1
  | .controlFail => 2

/-- Human-readable token matching `hv_verdict_*` / `hv_fail_ctrl` output. -/
def Verdict.token : Verdict → String
  | .remediated  => "REMEDIATED"
  | .reproduced  => "REPRODUCED"
  | .controlFail => "CONTROL_FAIL"

/-- Conjunction of all four experimental & hermeticity controls that guard any
    substantive (`REMEDIATED` / `REPRODUCED`) claim. -/
def controlsValid (e : RunEvidence) : Bool :=
  e.modalActiveCtrl && e.negNewlineNoExecCtrl && e.routingRestoredCtrl && e.sealPassed

/-- Deterministic evaluator mapping `RunEvidence` to its tri-state `Verdict`.
    Any failed precondition, negative control, routing restoration check, or
    hermetic `[SEAL]` leak dominates and forces `.controlFail` (`rc = 2`). -/
def evaluate (e : RunEvidence) : Verdict :=
  if controlsValid e then
    if e.targetTestsPassed then .remediated else .reproduced
  else
    .controlFail

/-- `hv-closure-comment` emission gate: only `rc = 0` (`REMEDIATED`) and `rc = 1`
    (`REPRODUCED`) may produce a GitHub closure/reproduction report; `rc ≥ 2` is rejected. -/
def closureGate (rc : Nat) : Bool :=
  rc == 0 || rc == 1

/-- `hv-issue-report` single-target emission gate: a new GitHub issue report is ONLY
    epistemically valid when the defect genuinely reproduced (`rc = 1`, `.reproduced`)
    under passing experimental controls and hermetic `[SEAL]`. Both `.remediated` (`rc = 0`,
    no defect observed) and `.controlFail` (`rc ≥ 2`) are rejected. -/
def issueReportGate (rc : Nat) : Bool :=
  rc == 1

/-- `hv-diff --mode report` / comparative `hv-issue-report -a -b` emission gate:
    requires working baseline `A` to pass (`rcA = 0`) and defective subject `B` to
    reproduce the defect (`rcB = 1`) under valid controls and hermetic `[SEAL]`. -/
def diffIssueReportGate (rcA rcB : Nat) : Bool :=
  rcA == 0 && rcB == 1

/-- Five-way differential A/B classification emitted by `bin/hv-diff` when comparing
    baseline binary `A` against candidate binary `B` under identical hermetic inputs. -/
inductive DiffOutcome where
  | verifiedFix    -- `REPRODUCED (1) -> REMEDIATED (0)`
  | regression     -- `REMEDIATED (0) -> REPRODUCED (1)`
  | continuity     -- `REMEDIATED (0) -> REMEDIATED (0)`
  | unresolved     -- `REPRODUCED (1) -> REPRODUCED (1)`
  | invalidControl -- Either run A or run B suffered `CONTROL_FAIL (2)`
  deriving Repr, DecidableEq, Inhabited

/-- Headline label emitted by `bin/hv-diff` for each `DiffOutcome`. -/
def DiffOutcome.headline : DiffOutcome → String
  | .verifiedFix    => "VERIFIED FIX (REPRODUCED -> REMEDIATED)"
  | .regression     => "REGRESSION DETECTED (REMEDIATED -> REPRODUCED)"
  | .continuity     => "CONTINUITY VERIFIED (REMEDIATED -> REMEDIATED)"
  | .unresolved     => "UNRESOLVED (REPRODUCED -> REPRODUCED)"
  | .invalidControl => "INVALID CONTROL (CONTROL_FAIL)"

/-- Verdict-level transition matrix underlying `evaluateDiff`. -/
def evaluateDiffVerdicts : Verdict → Verdict → DiffOutcome
  | .reproduced, .remediated => .verifiedFix
  | .remediated, .reproduced => .regression
  | .remediated, .remediated => .continuity
  | .reproduced, .reproduced => .unresolved
  | _,           _           => .invalidControl

/-- Differential A/B evaluator across two hermetic runs `(a, b)`. -/
def evaluateDiff (a b : RunEvidence) : DiffOutcome :=
  evaluateDiffVerdicts (evaluate a) (evaluate b)

/-! ## Core Epistemic & Anti-Vacuity Soundness Theorems -/

/-- **Totality & Pairwise Disjointness**:
    Every `RunEvidence` maps to exactly one of `.remediated`, `.reproduced`, or `.controlFail`. -/
theorem evaluate_total_and_disjoint (e : RunEvidence) :
    (evaluate e = .remediated ∧ evaluate e ≠ .reproduced ∧ evaluate e ≠ .controlFail) ∨
    (evaluate e = .reproduced ∧ evaluate e ≠ .remediated ∧ evaluate e ≠ .controlFail) ∨
    (evaluate e = .controlFail ∧ evaluate e ≠ .remediated ∧ evaluate e ≠ .reproduced) := by
  cases h : evaluate e <;> simp

/-- **Exit Code Injectivity**:
    Distinct epistemic verdicts never alias onto the same process exit status. -/
theorem exitCode_injective : ∀ (v1 v2 : Verdict), exitCode v1 = exitCode v2 → v1 = v2 := by
  intro v1 v2 h
  cases v1 <;> cases v2 <;> simp [exitCode] at h ⊢

/-- Exit codes are strictly bounded in `{0, 1, 2}`. -/
theorem exitCode_lt_three (v : Verdict) : exitCode v < 3 := by
  cases v <;> decide

/-- **Anti-Vacuity Soundness of `REMEDIATED` (`rc = 0`)**:
    It is impossible for `evaluate` to report `.remediated` unless `[CTRL-1]` modal routing
    was active, `[CTRL-2]` negative newline control did not execute, `[CTRL-3]` scope
    restoration succeeded, all target tests passed, AND `[SEAL]` cleanup passed. -/
theorem remediated_sound (e : RunEvidence) :
    evaluate e = .remediated →
    e.modalActiveCtrl = true ∧
    e.negNewlineNoExecCtrl = true ∧
    e.routingRestoredCtrl = true ∧
    e.targetTestsPassed = true ∧
    e.sealPassed = true := by
  rcases e with ⟨m, n, r, t, s⟩
  cases m <;> cases n <;> cases r <;> cases t <;> cases s <;> decide

/-- Exact bidirectional characterization of `.remediated`. -/
theorem remediated_iff (e : RunEvidence) :
    evaluate e = .remediated ↔
    (e.modalActiveCtrl = true ∧
     e.negNewlineNoExecCtrl = true ∧
     e.routingRestoredCtrl = true ∧
     e.targetTestsPassed = true ∧
     e.sealPassed = true) := by
  rcases e with ⟨m, n, r, t, s⟩
  cases m <;> cases n <;> cases r <;> cases t <;> cases s <;> decide

/-- **Refutation-Resistance Soundness of `REPRODUCED` (`rc = 1`)**:
    A broken TUI boot, failed negative control, broken scope restoration, or leaked
    hermetic seal NEVER masquerades as `.reproduced`; `.reproduced` requires all four
    experimental/seal controls to pass while `targetTestsPassed = false`. -/
theorem reproduced_sound (e : RunEvidence) :
    evaluate e = .reproduced →
    e.modalActiveCtrl = true ∧
    e.negNewlineNoExecCtrl = true ∧
    e.routingRestoredCtrl = true ∧
    e.targetTestsPassed = false ∧
    e.sealPassed = true := by
  rcases e with ⟨m, n, r, t, s⟩
  cases m <;> cases n <;> cases r <;> cases t <;> cases s <;> decide

/-- Exact bidirectional characterization of `.reproduced`. -/
theorem reproduced_iff (e : RunEvidence) :
    evaluate e = .reproduced ↔
    (e.modalActiveCtrl = true ∧
     e.negNewlineNoExecCtrl = true ∧
     e.routingRestoredCtrl = true ∧
     e.targetTestsPassed = false ∧
     e.sealPassed = true) := by
  rcases e with ⟨m, n, r, t, s⟩
  cases m <;> cases n <;> cases r <;> cases t <;> cases s <;> decide

/-- Explicit anti-vacuity corollaries: failure of any single control or `[SEAL]`
    unconditionally forces `.controlFail` regardless of `targetTestsPassed`. -/
theorem inactive_modal_forces_controlFail (e : RunEvidence) (h : e.modalActiveCtrl = false) :
    evaluate e = .controlFail := by
  unfold evaluate controlsValid
  simp [h]

theorem neg_ctrl_exec_forces_controlFail (e : RunEvidence) (h : e.negNewlineNoExecCtrl = false) :
    evaluate e = .controlFail := by
  unfold evaluate controlsValid
  simp [h]

theorem broken_routing_forces_controlFail (e : RunEvidence) (h : e.routingRestoredCtrl = false) :
    evaluate e = .controlFail := by
  unfold evaluate controlsValid
  simp [h]

theorem seal_leak_forces_controlFail (e : RunEvidence) (h : e.sealPassed = false) :
    evaluate e = .controlFail := by
  unfold evaluate controlsValid
  simp [h]

/-! ## Closure Gate & Differential A/B Soundness Theorems -/

/-- **Closure Gate Soundness**:
    `hv-closure-comment` accepts an evaluated run if and only if its verdict is not `.controlFail`. -/
theorem closureGate_rejects_controlFail :
    ∀ (e : RunEvidence), closureGate (exitCode (evaluate e)) = true ↔ evaluate e ≠ .controlFail := by
  intro e
  cases evaluate e <;> decide

/-- Raw exit-code corollary: any exit status `rc ≥ 2` (including `CONTROL_FAIL = 2`,
    `SIGINT = 130`, `SIGTERM = 143`) is rejected by `closureGate`. -/
theorem closureGate_rejects_ge_two (rc : Nat) (h : 2 ≤ rc) :
    closureGate rc = false := by
  unfold closureGate
  have h0 : (rc == 0) = false := beq_false_of_ne (by omega)
  have h1 : (rc == 1) = false := beq_false_of_ne (by omega)
  simp [h0, h1]

/-- **Differential `VERIFIED FIX` Soundness (`hv-diff`)**:
    `evaluateDiff a b = .verifiedFix` holds iff baseline `a` genuinely reproduced the
    defect under valid controls and candidate `b` genuinely remediated it under valid controls. -/
theorem verifiedFix_sound (a b : RunEvidence) :
    evaluateDiff a b = .verifiedFix ↔ (evaluate a = .reproduced ∧ evaluate b = .remediated) := by
  unfold evaluateDiff
  cases evaluate a <;> cases evaluate b <;> decide

/-- **Differential `REGRESSION` Soundness (`hv-diff`)**:
    `evaluateDiff a b = .regression` holds iff `a` was remediated and `b` reproduced the defect. -/
theorem regression_sound (a b : RunEvidence) :
    evaluateDiff a b = .regression ↔ (evaluate a = .remediated ∧ evaluate b = .reproduced) := by
  unfold evaluateDiff
  cases evaluate a <;> cases evaluate b <;> decide

/-- **Differential Control Rejection**:
    Any control or seal failure in either `a` or `b` yields `.invalidControl` (`hv-diff` exits `2`). -/
theorem diff_invalidControl_iff (a b : RunEvidence) :
    evaluateDiff a b = .invalidControl ↔ (evaluate a = .controlFail ∨ evaluate b = .controlFail) := by
  unfold evaluateDiff
  cases evaluate a <;> cases evaluate b <;> decide

/-- Full end-to-end evidence projection of `verifiedFix`: both runs satisfied all
    anti-vacuity & seal controls while `targetTestsPassed` flipped from `false` to `true`. -/
theorem verifiedFix_implies_valid_controls_and_flip (a b : RunEvidence)
    (h : evaluateDiff a b = .verifiedFix) :
    controlsValid a = true ∧
    controlsValid b = true ∧
    a.targetTestsPassed = false ∧
    b.targetTestsPassed = true := by
  have ⟨ha, hb⟩ := (verifiedFix_sound a b).mp h
  have ⟨ma, na, ra, ta, sa⟩ := reproduced_sound a ha
  have ⟨mb, nb, rb, tb, sb⟩ := remediated_sound b hb
  unfold controlsValid
  simp [ma, na, ra, ta, sa, mb, nb, rb, tb, sb]

/-! ## New-Issue Reporting Gate Soundness Theorems (`hv-issue-report` & `hv-diff --mode report`) -/

/-- **Single-Target Issue-Report Gate Soundness**:
    `hv-issue-report` accepts an evaluated run if and only if its verdict is `.reproduced`
    (rejecting both `.remediated` false bug reports and `.controlFail` unverified runs). -/
theorem issueReportGate_iff_reproduced :
    ∀ (e : RunEvidence), issueReportGate (exitCode (evaluate e)) = true ↔ evaluate e = .reproduced := by
  intro e
  cases evaluate e <;> decide

/-- Raw exit-code corollary: any exit status `rc ≠ 1` (including `0`, `2`, `130`, `143`)
    is rejected by `issueReportGate`. -/
theorem issueReportGate_rejects_ne_one (rc : Nat) (h : rc ≠ 1) :
    issueReportGate rc = false := by
  unfold issueReportGate
  exact beq_false_of_ne h

/-- End-to-end soundness of `hv-issue-report`: a new issue report can ONLY be emitted
    when all experimental & hermetic `[SEAL]` controls passed AND the target test failed. -/
theorem issueReportGate_implies_valid_controls_and_defect (e : RunEvidence)
    (h : issueReportGate (exitCode (evaluate e)) = true) :
    controlsValid e = true ∧ e.targetTestsPassed = false := by
  have hrep : evaluate e = .reproduced := (issueReportGate_iff_reproduced e).mp h
  have ⟨m, n, r, t, s⟩ := reproduced_sound e hrep
  unfold controlsValid
  simp [m, n, r, t, s]

/-- **Comparative Issue-Report Gate Soundness (`hv-diff --mode report`)**:
    `diffIssueReportGate` holds iff `evaluateDiff a b = .regression`
    (baseline `A` passed under valid controls while subject `B` reproduced the defect). -/
theorem diffIssueReportGate_iff_regression (a b : RunEvidence) :
    diffIssueReportGate (exitCode (evaluate a)) (exitCode (evaluate b)) = true ↔
    evaluateDiff a b = .regression := by
  unfold diffIssueReportGate evaluateDiff
  cases evaluate a <;> cases evaluate b <;> decide

/-- End-to-end evidence projection of a comparative differential issue report:
    baseline `A` passed controls + target test while subject `B` passed controls and
    genuinely reproduced the defect (`targetTestsPassed = false`). -/
theorem diffIssueReportGate_implies_baseline_passes_subject_fails (a b : RunEvidence)
    (h : diffIssueReportGate (exitCode (evaluate a)) (exitCode (evaluate b)) = true) :
    controlsValid a = true ∧
    a.targetTestsPassed = true ∧
    controlsValid b = true ∧
    b.targetTestsPassed = false := by
  have hreg : evaluateDiff a b = .regression := (diffIssueReportGate_iff_regression a b).mp h
  have ⟨ha, hb⟩ := (regression_sound a b).mp hreg
  have ⟨ma, na, ra, ta, sa⟩ := remediated_sound a ha
  have ⟨mb, nb, rb, tb, sb⟩ := reproduced_sound b hb
  unfold controlsValid
  simp [ma, na, ra, ta, sa, mb, nb, rb, tb, sb]

/-- Exhaustive enumeration of all `2^5 = 32` `RunEvidence` configurations for CLI reporting. -/
def allRunEvidences : List RunEvidence :=
  let bools := [false, true]
  bools.flatMap fun m =>
  bools.flatMap fun n =>
  bools.flatMap fun r =>
  bools.flatMap fun t =>
  bools.map fun s => {
    modalActiveCtrl      := m
    negNewlineNoExecCtrl := n
    routingRestoredCtrl  := r
    targetTestsPassed    := t
    sealPassed           := s
  }

theorem allRunEvidences_length : allRunEvidences.length = 32 := by
  decide

end HermeticValidate
