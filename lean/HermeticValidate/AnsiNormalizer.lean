-- SPDX-License-Identifier: MIT
/-
  HermeticValidate.AnsiNormalizer
  Streaming ECMA-48 / VT500 escape normalizer modeling `hv_strip_ansi` (`lib/hermetic_pty.zsh`):
  expands CSI Cursor Forward (`\e[<N>C`) into `1..256` bounded ASCII spaces, strips all other
  CSI, OSC (`BEL` or `ST`), DCS/PM/APC/SOS (`BEL` or `ST`), G0..G3 charset selectors, two-byte
  escapes, and carriage returns (`\r`), with formal proofs of `ESC`/`CR` elimination, plain-text
  preservation, universal idempotence, DoS-bounded CUF expansion, and chunk-split invariance.
-/

namespace HermeticValidate

/-- Maximum spaces emitted by a single CSI Cursor Forward (`\e[<N>C`) sequence (`hv_strip_ansi` DoS cap). -/
def maxCufSpaces : Nat := 256

/-- Streaming ECMA-48 parser control states. -/
inductive NormState where
  | ground                     -- Plain UTF-8 / ASCII text mode
  | esc                        -- Saw `ESC` (`0x1b`)
  | csi (params : List UInt8)  -- Inside `ESC [` (`0x1b 0x5b`), buffering parameter/intermediate bytes
  | osc                        -- Inside `ESC ]` Operating System Command
  | oscEsc                     -- Saw `ESC` inside OSC (awaiting `\\` for ST)
  | dcs                        -- Inside `ESC P` / `ESC ^` / `ESC _` / `ESC X` control string
  | dcsEsc                     -- Saw `ESC` inside DCS/PM/APC/SOS (awaiting `\\` for ST)
  | charset                    -- Inside `ESC (` / `ESC )` / `ESC *` / `ESC +` G0..G3 designator
  deriving Repr, DecidableEq, Inhabited

/-- Tests whether a byte is an ASCII decimal digit `'0'..'9'` (`0x30..0x39`). -/
def isAsciiDigitByte (b : UInt8) : Bool :=
  decide (0x30 ≤ b.toNat ∧ b.toNat ≤ 0x39)

/-- Parses optional ECMA-48 CSI Cursor Forward (`CUF`) parameter bytes into a bounded
    space count in `1..256`:
    - Omitted parameter (`\e[C`) or zero (`\e[0C`) -> `1` space (ECMA-48 §8.3.20 default)
    - Positive integer `N` -> `min N 256` spaces
    - Non-digit private/subparameter prefixes (e.g. `\e[?4C`) -> `none` (not CUF; stripped). -/
def parseCufCount (params : List UInt8) : Option Nat :=
  match params with
  | [] => some 1
  | _ :: _ =>
    if params.all isAsciiDigitByte then
      let raw := params.foldl (fun acc b => acc * 10 + (b.toNat - 0x30)) 0
      some (if raw = 0 then 1 else min raw maxCufSpaces)
    else
      none

/-- Handles a byte immediately following `ESC` (`0x1b`), always emitting `[]`. -/
def stepAfterEsc (b : UInt8) : NormState × List UInt8 :=
  if b == 0x5b then (.csi [], [])                                         -- `'['` -> CSI
  else if b == 0x5d then (.osc, [])                                       -- `']'` -> OSC
  else if b == 0x50 || b == 0x5e || b == 0x5f || b == 0x58 then (.dcs, [])-- `'P'`, `'^'`, `'_'`, `'X'`
  else if b == 0x28 || b == 0x29 || b == 0x2a || b == 0x2b then (.charset, []) -- `'('..'+''`
  else if b == 0x1b then (.esc, [])                                       -- Repeated `ESC`
  else (.ground, [])                                                      -- Two-byte escape stripped

/-- Single-byte ECMA-48 normalizer transition `stepNorm : NormState → UInt8 → (NormState × List UInt8)`. -/
def stepNorm (s : NormState) (b : UInt8) : NormState × List UInt8 :=
  match s with
  | .ground =>
    if b == 0x1b then (.esc, [])
    else if b == 0x0d then (.ground, [])
    else (.ground, [b])
  | .esc =>
    stepAfterEsc b
  | .csi params =>
    if b == 0x1b then
      (.esc, [])
    else if decide (0x20 ≤ b.toNat ∧ b.toNat ≤ 0x3f) then
      -- Parameter (`0x30..0x3f`) and intermediate (`0x20..0x2f`) bytes (cap buffer at 32 bytes)
      let params' := if params.length < 32 then params ++ [b] else params
      (.csi params', [])
    else if decide (0x40 ≤ b.toNat ∧ b.toNat ≤ 0x7e) then
      -- ECMA-48 CSI final byte (`0x40..0x7e`)
      if b == 0x43 then -- `'C'`: Cursor Forward (CUF)
        match parseCufCount params with
        | some n => (.ground, List.replicate n (0x20 : UInt8))
        | none   => (.ground, [])
      else
        (.ground, [])
    else
      -- Control / DEL bytes inside CSI are absorbed without emission
      (.csi params, [])
  | .osc =>
    if b == 0x07 then (.ground, [])
    else if b == 0x1b then (.oscEsc, [])
    else (.osc, [])
  | .oscEsc =>
    if b == 0x5c then (.ground, [])
    else stepAfterEsc b
  | .dcs =>
    if b == 0x07 then (.ground, [])
    else if b == 0x1b then (.dcsEsc, [])
    else (.dcs, [])
  | .dcsEsc =>
    if b == 0x5c then (.ground, [])
    else stepAfterEsc b
  | .charset =>
    if b == 0x1b then (.esc, [])
    else (.ground, [])

/-- Streaming multi-byte ECMA-48 normalizer from an arbitrary starting `NormState`. -/
def normalize (s : NormState) : List UInt8 → NormState × List UInt8
  | [] => (s, [])
  | b :: bs =>
    let step := stepNorm s b
    let rest := normalize step.1 bs
    (rest.1, step.2 ++ rest.2)

/-- Top-level byte-slice normalizer starting from `NormState.ground`. -/
def normalizeBytes (xs : List UInt8) : List UInt8 :=
  (normalize .ground xs).2

/-- Convenience string normalizer for UTF-8 terminal text. -/
def normalizeString (s : String) : String :=
  String.fromUTF8! (ByteArray.mk (normalizeBytes s.toUTF8.toList).toArray)

/-- Kernel-reducible ASCII literal to `List UInt8` helper for compile-time proofs. -/
private def normLitBytes (s : String) : List UInt8 :=
  s.toList.map (fun c => UInt8.ofNat c.toNat)

/-! ## Bounds, Escape-Elimination, Preservation & Idempotence Proofs -/

/-- **CUF DoS Bound Theorem**:
    Every recognized `\e[<N>C` sequence expands to between `1` and `256` spaces inclusive. -/
theorem parseCufCount_bounds (params : List UInt8) (n : Nat)
    (h : parseCufCount params = some n) :
    1 ≤ n ∧ n ≤ maxCufSpaces := by
  cases params with
  | nil =>
    simp [parseCufCount, maxCufSpaces] at h ⊢
    omega
  | cons p ps =>
    simp only [parseCufCount, maxCufSpaces] at h ⊢
    by_cases hall : (p :: ps).all isAsciiDigitByte = true
    · simp only [hall, ↓reduceIte, Option.some.injEq] at h
      subst h
      split <;> omega
    · simp [hall] at h

/-- `stepAfterEsc` never emits any bytes. -/
private theorem stepAfterEsc_nil (b : UInt8) : (stepAfterEsc b).2 = [] := by
  unfold stepAfterEsc
  by_cases h1 : b == 0x5b
  · simp [h1]
  · by_cases h2 : b == 0x5d
    · simp [h1, h2]
    · by_cases h3 : (b == 0x50 || b == 0x5e || b == 0x5f || b == 0x58)
      · simp [h1, h2, h3]
      · by_cases h4 : (b == 0x28 || b == 0x29 || b == 0x2a || b == 0x2b)
        · simp [h1, h2, h3, h4]
        · by_cases h5 : b == 0x1b
          · simp [h1, h2, h3, h4, h5]
          · simp [h1, h2, h3, h4, h5]

/-- Single-step invariant: no transition in `stepNorm` ever emits `0x1b` (`ESC`) or `0x0d` (`CR`). -/
theorem stepNorm_esc_cr_free (s : NormState) (b y : UInt8)
    (hy : y ∈ (stepNorm s b).2) :
    y ≠ 0x1b ∧ y ≠ 0x0d := by
  cases s with
  | ground =>
    simp only [stepNorm] at hy
    by_cases h1 : b == 0x1b
    · simp [h1] at hy
    · by_cases h2 : b == 0x0d
      · simp [h1, h2] at hy
      · simp [h1, h2] at hy
        subst hy
        refine ⟨?_, ?_⟩
        · intro heq; subst heq; exact h1 rfl
        · intro heq; subst heq; exact h2 rfl
  | esc =>
    simp only [stepNorm, stepAfterEsc_nil] at hy
    nomatch hy
  | csi params =>
    simp only [stepNorm] at hy
    by_cases h1 : b == 0x1b
    · simp [h1] at hy
    · by_cases h2 : decide (0x20 ≤ b.toNat ∧ b.toNat ≤ 0x3f)
      · simp [h1, h2] at hy
      · by_cases h3 : decide (0x40 ≤ b.toNat ∧ b.toNat ≤ 0x7e)
        · by_cases h4 : b == 0x43
          · simp only [h1, h2, h3, h4, Bool.false_eq_true, ↓reduceIte] at hy
            cases hcuf : parseCufCount params with
            | none =>
              simp [hcuf] at hy
            | some n =>
              simp [hcuf] at hy
              rcases hy with ⟨_, hyEq⟩
              subst hyEq
              decide
          · simp [h1, h2, h3, h4] at hy
        · simp [h1, h2, h3] at hy
  | osc =>
    simp only [stepNorm] at hy
    by_cases h1 : b == 0x07
    · simp [h1] at hy
    · by_cases h2 : b == 0x1b <;> simp [h1, h2] at hy
  | oscEsc =>
    simp only [stepNorm] at hy
    by_cases h1 : b == 0x5c
    · simp [h1] at hy
    · simp [h1, stepAfterEsc_nil] at hy
  | dcs =>
    simp only [stepNorm] at hy
    by_cases h1 : b == 0x07
    · simp [h1] at hy
    · by_cases h2 : b == 0x1b <;> simp [h1, h2] at hy
  | dcsEsc =>
    simp only [stepNorm] at hy
    by_cases h1 : b == 0x5c
    · simp [h1] at hy
    · simp [h1, stepAfterEsc_nil] at hy
  | charset =>
    simp only [stepNorm] at hy
    by_cases h1 : b == 0x1b <;> simp [h1] at hy

/-- Generalized escape/CR elimination from any parser state `s`. -/
theorem normalize_esc_free (s : NormState) (xs : List UInt8) :
    ∀ b ∈ (normalize s xs).2, b ≠ 0x1b ∧ b ≠ 0x0d := by
  induction xs generalizing s with
  | nil =>
    intro b hb
    nomatch hb
  | cons x rest ih =>
    intro b hb
    simp only [normalize, List.mem_append] at hb
    rcases hb with hhead | htail
    · exact stepNorm_esc_cr_free s x b hhead
    · exact ih (stepNorm s x).1 b htail

/-- **Escape & Carriage-Return Elimination Theorem (`normalize_ground_esc_free`)**:
    Every byte emitted by `normalize .ground xs` contains zero `0x1b` (`\e`) and zero `0x0d` (`\r`) bytes. -/
theorem normalize_ground_esc_free (xs : List UInt8) :
    ∀ b ∈ (normalize .ground xs).2, b ≠ 0x1b ∧ b ≠ 0x0d :=
  normalize_esc_free .ground xs

/-- **Plain-Text Identity Lemma**:
    Any byte slice free of `0x1b` (`\e`) and `0x0d` (`\r`) stays in `.ground` and is preserved byte-for-byte. -/
theorem normalize_plain_preserved (plain : List UInt8)
    (hplain : ∀ b ∈ plain, b ≠ 0x1b ∧ b ≠ 0x0d) :
    normalize .ground plain = (.ground, plain) := by
  induction plain with
  | nil => rfl
  | cons b rest ih =>
    have ⟨hne1, hne2⟩ := hplain b (List.mem_cons_self ..)
    have hb1 : (b == 0x1b) = false := beq_false_of_ne hne1
    have hb2 : (b == 0x0d) = false := beq_false_of_ne hne2
    have hrest : ∀ x ∈ rest, x ≠ 0x1b ∧ x ≠ 0x0d :=
      fun x hx => hplain x (List.mem_cons_of_mem b hx)
    simp [normalize, stepNorm, hb1, hb2, ih hrest]

/-- Byte-level plain-text identity corollary (`normalizeBytes plain = plain`). -/
theorem normalizeBytes_plain (plain : List UInt8)
    (hplain : ∀ b ∈ plain, b ≠ 0x1b ∧ b ≠ 0x0d) :
    normalizeBytes plain = plain := by
  unfold normalizeBytes
  rw [normalize_plain_preserved plain hplain]

/-- **Universal Idempotence & Plain Preservation Theorem (`normalize_plain_idempotent`)**:
    Because `normalizeBytes xs` eliminates all `0x1b` and `0x0d` bytes and preserves all plain
    bytes identically in `.ground`, `normalizeBytes` is universally idempotent on all byte streams. -/
theorem normalize_plain_idempotent (xs : List UInt8) :
    normalizeBytes (normalizeBytes xs) = normalizeBytes xs := by
  apply normalizeBytes_plain
  exact normalize_ground_esc_free xs

/-- **Streaming Chunk-Split Invariance for `normalize`**:
    Splitting an ANSI byte stream across arbitrary PTY read chunks produces identical
    post-state and normalized output bytes. -/
theorem normalize_append (s : NormState) (c1 c2 : List UInt8) :
    let (s1, out1) := normalize s c1
    let (s2, out2) := normalize s1 c2
    normalize s (c1 ++ c2) = (s2, out1 ++ out2) := by
  induction c1 generalizing s with
  | nil =>
    simp [normalize]
  | cons b bs ih =>
    simp only [List.cons_append, normalize]
    have h := ih (stepNorm s b).1
    rcases hn1 : normalize (stepNorm s b).1 bs with ⟨s1, out1⟩
    rw [hn1] at h
    dsimp only at h
    rcases hn2 : normalize s1 c2 with ⟨s2, out2⟩
    rw [hn2] at h
    dsimp only at h ⊢
    simp [h, List.append_assoc]

/-! ## Concrete ECMA-48 / Lipgloss Verification Witnesses -/

/-- Symbolic CUF expansion lemma: when `parseCufCount params = some n`, finalizing CSI with
    `'C'` (`0x43`) returns to `.ground` and emits `List.replicate n 0x20` (`n` ASCII spaces). -/
theorem stepNorm_cuf_replicate (params : List UInt8) (n : Nat)
    (h : parseCufCount params = some n) :
    stepNorm (.csi params) 0x43 = (.ground, List.replicate n (0x20 : UInt8)) := by
  simp [stepNorm, h]

/-- Lipgloss styled prompt with `\e[4C` Cursor Forward expands to 4 spaces while stripping SGR & `\r`,
    and `\e[300C` is clamped to `maxCufSpaces = 256`. -/
theorem cuf_and_lipgloss_strip_verified :
    normalizeBytes (normLitBytes "\x1b[1;35m?\x1b[0m\x1b[4Cfor shortcuts\r\n") =
      normLitBytes "?    for shortcuts\n" ∧
    normalizeBytes (normLitBytes "\x1b]11;rgb:0000/0000/0000\x1b\\\x1bP1$r0m\x1b\\\x1b(B-- INSERT --\r") =
      normLitBytes "-- INSERT --" ∧
    parseCufCount (normLitBytes "300") = some 256 ∧
    ((stepNorm (.csi (normLitBytes "300")) 0x43).2).length = 256 := by
  refine ⟨by decide, by decide, by decide, ?_⟩
  have hcuf : parseCufCount (normLitBytes "300") = some 256 := by decide
  rw [stepNorm_cuf_replicate _ 256 hcuf, List.length_replicate]

end HermeticValidate
