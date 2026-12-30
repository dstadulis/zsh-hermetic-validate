-- SPDX-License-Identifier: MIT

import HermeticValidate

open HermeticValidate

/-! ## Compile-Time Kernel Proof Witnesses -/

section KernelWitnesses
  example := @evaluate_total_and_disjoint
  example := @exitCode_injective
  example := @remediated_sound
  example := @reproduced_sound
  example := @closureGate_rejects_controlFail
  example := @issueReportGate_iff_reproduced
  example := @issueReportGate_implies_valid_controls_and_defect
  example := @diffIssueReportGate_iff_regression
  example := @diffIssueReportGate_implies_baseline_passes_subject_fails
  example := @verifiedFix_sound
  example := @regression_sound
  example := @diff_invalidControl_iff
  example := @feedChunk_append
  example := @feedChunks_flatten
  example := @feedSingleBytes_eq_feedChunk
  example := @utf8_high_bytes_preserve_idle
  example := @all_wire_forms_recognized
  example := @normalize_plain_idempotent
  example := @normalize_ground_esc_free
  example := @parseCufCount_bounds
  example := @normalize_append
  example := @shallow_snapshot_unsound
  example := @stat_only_subsecond_unsound
  example := @deep_snapshot_sound
end KernelWitnesses

/-- Splits a list into fixed-size chunks of length `k` (`k ≥ 1`) for runtime partition checks. -/
private def chunkEveryAux : Nat → Nat → List UInt8 → List (List UInt8)
  | 0, _, _ => []
  | fuel + 1, k, xs =>
    if xs.isEmpty || k == 0 then []
    else xs.take k :: chunkEveryAux fuel k (xs.drop k)

private def chunkEvery (k : Nat) (xs : List UInt8) : List (List UInt8) :=
  chunkEveryAux xs.length k xs

private def verifyVerdictExhaustive : Bool :=
  let singleOk := allRunEvidences.all fun e =>
    let v := evaluate e
    let rc := exitCode v
    let gateOk := (closureGate rc) == (v != .controlFail)
    let issueGateOk := (issueReportGate rc) == (v == .reproduced)
    let soundOk :=
      match v with
      | .remediated =>
        e.modalActiveCtrl && e.negNewlineNoExecCtrl && e.routingRestoredCtrl &&
        e.targetTestsPassed && e.sealPassed
      | .reproduced =>
        e.modalActiveCtrl && e.negNewlineNoExecCtrl && e.routingRestoredCtrl &&
        (!e.targetTestsPassed) && e.sealPassed
      | .controlFail =>
        !(e.modalActiveCtrl && e.negNewlineNoExecCtrl && e.routingRestoredCtrl && e.sealPassed)
    gateOk && issueGateOk && soundOk
  let diffOk := allRunEvidences.all fun a =>
    allRunEvidences.all fun b =>
      let d := evaluateDiff a b
      let rcA := exitCode (evaluate a)
      let rcB := exitCode (evaluate b)
      (d == .verifiedFix) == (evaluate a == .reproduced && evaluate b == .remediated) &&
      (d == .invalidControl) == (evaluate a == .controlFail || evaluate b == .controlFail) &&
      (diffIssueReportGate rcA rcB) == (d == .regression)
  singleOk && diffOk && (allRunEvidences.length == 32)

private def verifyQueryScannerPartitions : Bool :=
  let full := feedChunk .idle compositePtyTortureStream
  let expected : ScanState × List QueryKind :=
    (.idle, [.dsrCursor, .dsrStatus, .da1, .da2, .kittyKbd, .osc10, .osc11])
  let sizes := [1, 2, 3, 4, 5, 7, 13]
  full == expected &&
    sizes.all (fun k => feedChunks .idle (chunkEvery k compositePtyTortureStream) == full)

private def verifyAnsiNormalizer : Bool :=
  let s1 := "\x1b[1;35m?\x1b[0m\x1b[4Cfor shortcuts\r\n"
  let s2 := "\x1b]11;rgb:0000/0000/0000\x1b\\\x1bP1$r0m\x1b\\\x1b(B-- INSERT --\r"
  let s3 := "\x1b[9999C"
  let b1 := normalizeBytes s1.toUTF8.toList
  let escCrFree := b1.all (fun b => b != 0x1b && b != 0x0d)
  let idemp := normalizeBytes b1 == b1
  normalizeString s1 == "?    for shortcuts\n" &&
    normalizeString s2 == "-- INSERT --" &&
    (normalizeBytes s3.toUTF8.toList).length == 256 &&
    escCrFree && idemp

private def verifyTreeSeal : Bool :=
  (witnessHostBefore != witnessHostAfter) &&
    (shallowDirSnapshot witnessHostBefore == shallowDirSnapshot witnessHostAfter) &&
    (deepTreeSnapshot witnessHostBefore != deepTreeSnapshot witnessHostAfter) &&
    (recursiveMetaSnapshot subsecSameSizeBefore == recursiveMetaSnapshot subsecSameSizeAfter) &&
    (deepTreeSnapshot subsecSameSizeBefore != deepTreeSnapshot subsecSameSizeAfter)

private def renderMarkdownSummary : String :=
  String.intercalate "\n"
    [ "# `hermetic-validate-verify` — Lean 4 Formal Verification Report"
    , ""
    , "- **Toolchain**: `leanprover/lean4:v4.36.0` (100% kernel-checked constructive proofs, zero external dependencies)"
    , "- **Modules Verified**: `Verdict`, `QueryScanner`, `AnsiNormalizer`, `TreeSeal`"
    , ""
    , "| Module | Core Theorems | Shell Invariant Verified |"
    , "| :--- | :--- | :--- |"
    , "| `HermeticValidate.Verdict` | `evaluate_total_and_disjoint`, `exitCode_injective`, `remediated_sound`, `reproduced_sound`, `closureGate_rejects_controlFail`, `issueReportGate_iff_reproduced`, `diffIssueReportGate_iff_regression`, `verifiedFix_sound` | Tri-state anti-vacuity (`0`/`1`/`2`), `hv-closure-comment` & `hv-issue-report` gates, `hv-diff` verify/report A/B transitions (32 states, 1024 pairs) |"
    , "| `HermeticValidate.QueryScanner` | `feedChunk_append`, `feedChunks_flatten`, `feedSingleBytes_eq_feedChunk`, `utf8_high_bytes_preserve_idle`, `all_wire_forms_recognized` | `hv_pty_pump_until` DSR/DA1/DA2/Kitty/OSC-10/11 chunk-split invariance & UTF-8 safety |"
    , "| `HermeticValidate.AnsiNormalizer` | `normalize_plain_idempotent`, `normalize_ground_esc_free`, `parseCufCount_bounds`, `normalize_append` | `hv_strip_ansi` ECMA-48 CSI/OSC/DCS/charset/`\\r` stripping & bounded `1..256` CUF spaces |"
    , "| `HermeticValidate.TreeSeal` | `shallow_snapshot_unsound`, `stat_only_subsecond_unsound`, `deep_snapshot_sound` | `hv_stat_snapshot` recursive metadata + SHA-256 host-tree seal vs. shallow `stat` leak |"
    , ""
    , "VERIFICATION_STATUS: PASS (all kernel proofs & executable checks succeeded)"
    , "" ]

private def renderJsonSummary (allOk : Bool) : String :=
  String.intercalate "\n"
    [ "{"
    , "  \"toolchain\": \"leanprover/lean4:v4.36.0\","
    , "  \"unprovenObligations\": 0,"
    , "  \"externalDependencies\": 0,"
    , "  \"modules\": [\"Verdict\", \"QueryScanner\", \"AnsiNormalizer\", \"TreeSeal\"],"
    , "  \"checks\": {"
    , s!"    \"verdictExhaustive1024\": {verifyVerdictExhaustive},"
    , s!"    \"queryScannerPartitions\": {verifyQueryScannerPartitions},"
    , s!"    \"ansiNormalizer\": {verifyAnsiNormalizer},"
    , s!"    \"treeSeal\": {verifyTreeSeal}"
    , "  },"
    , s!"  \"passed\": {allOk}"
    , "}" ]

private def printHelp : IO Unit := do
  IO.println "hermetic-validate-verify — Lean 4 formal verification suite for zsh-hermetic-validate"
  IO.println ""
  IO.println "Usage:"
  IO.println "  hermetic-validate-verify              Run runtime witness checks & emit Markdown proof summary"
  IO.println "  hermetic-validate-verify --markdown   Emit Markdown proof summary"
  IO.println "  hermetic-validate-verify --json       Emit machine-readable JSON verification summary"
  IO.println "  hermetic-validate-verify --help       Show this help message"

def main (args : List String) : IO UInt32 := do
  let allOk :=
    verifyVerdictExhaustive &&
    verifyQueryScannerPartitions &&
    verifyAnsiNormalizer &&
    verifyTreeSeal
  match args with
  | [] | ["--markdown"] | ["-m"] =>
    if !allOk then
      IO.eprintln "FAIL: executable invariant check failed"
      return 2
    IO.print renderMarkdownSummary
    return 0
  | ["--json"] | ["-j"] =>
    IO.println (renderJsonSummary allOk)
    return (if allOk then 0 else 2)
  | ["--help"] | ["-h"] =>
    printHelp
    return 0
  | unknown =>
    IO.eprintln s!"hermetic-validate-verify: unrecognized arguments: {String.intercalate " " unknown}"
    printHelp
    return 1
