-- SPDX-License-Identifier: MIT
/-
  HermeticValidate.QueryScanner
  Byte-level deterministic Mealy automaton modeling the incremental terminal query
  scanner in `hv_pty_pump_until` (`lib/hermetic_pty.zsh`), together with the
  Chunk-Split Invariance Theorem (`feedChunk_append` & `feedChunks_flatten`) and
  UTF-8 multi-byte non-interference proofs.
-/

namespace HermeticValidate

/-- Terminal capability / color / cursor query families answered by `hv_pty_pump_until`
    so Go / Bubble Tea / `termenv` / Kitty-protocol TUIs render immediately over `zpty`. -/
inductive QueryKind where
  | dsrCursor -- `\e[6n`           -> `\e[1;1R`
  | dsrStatus -- `\e[5n`           -> `\e[0n`
  | da1       -- `\e[c` | `\e[0c`  -> `\e[?62;22c`
  | da2       -- `\e[>c` | `\e[>0c`-> `\e[>0;10;1c`
  | kittyKbd  -- `\e[?u`           -> `\e[?0u`
  | osc10     -- `\e]10;?(\a|\e\\)`-> `\e]10;rgb:ffff/ffff/ffff\e\\`
  | osc11     -- `\e]11;?(\a|\e\\)`-> `\e]11;rgb:0000/0000/0000\e\\`
  deriving Repr, DecidableEq, Inhabited

/-- Exact PTY reply string written back by `zpty -w -n` for each detected `QueryKind`. -/
def QueryKind.replyString : QueryKind → String
  | .dsrCursor => "\x1b[1;1R"
  | .dsrStatus => "\x1b[0n"
  | .da1       => "\x1b[?62;22c"
  | .da2       => "\x1b[>0;10;1c"
  | .kittyKbd  => "\x1b[?0u"
  | .osc10     => "\x1b]10;rgb:ffff/ffff/ffff\x1b\\"
  | .osc11     => "\x1b]11;rgb:0000/0000/0000\x1b\\"

/-- Kernel-reducible conversion of a single-byte ASCII `String` literal to `List UInt8`. -/
def asciiBytes (s : String) : List UInt8 :=
  s.toList.map (fun c => UInt8.ofNat c.toNat)

/-- Raw ASCII byte list of each reply payload. -/
def QueryKind.replyBytes (q : QueryKind) : List UInt8 :=
  asciiBytes q.replyString

/-- Finite control states of the byte-granular query recognizer (`_HV_QUERY_TAIL`).
    Includes exact KMP-style `ESC` (`0x1b`) re-synchronization transitions so an
    aborted prefix immediately followed by a fresh `\e[...` or `\e]...` query is
    never dropped across arbitrary `zpty -r` chunk boundaries. -/
inductive ScanState where
  | idle       -- No active query prefix
  | esc        -- Matched `\e` (`0x1b`)
  | csiEntry   -- Matched `\e[`
  | csi6       -- Matched `\e[6`
  | csi5       -- Matched `\e[5`
  | csi0       -- Matched `\e[0`
  | csiGt      -- Matched `\e[>`
  | csiGt0     -- Matched `\e[>0`
  | csiQuest   -- Matched `\e[?`
  | oscEntry   -- Matched `\e]`
  | osc1       -- Matched `\e]1`
  | osc10Num   -- Matched `\e]10`
  | osc10Semi  -- Matched `\e]10;`
  | osc10Query -- Matched `\e]10;?`
  | osc10Esc   -- Matched `\e]10;?\e` (awaiting `\\` for ST, or re-sync as fresh `\e`)
  | osc11Num   -- Matched `\e]11`
  | osc11Semi  -- Matched `\e]11;`
  | osc11Query -- Matched `\e]11;?`
  | osc11Esc   -- Matched `\e]11;?\e` (awaiting `\\` for ST, or re-sync as fresh `\e`)
  deriving Repr, DecidableEq, Inhabited

/-- Fallback transition when an in-progress escape prefix encounters an unexpected byte `b`:
    if `b` is itself `ESC` (`0x1b`), re-synchronize to `.esc` rather than dropping it. -/
private def resyncEsc (b : UInt8) : ScanState × Option QueryKind :=
  if b == 0x1b then (.esc, none) else (.idle, none)

/-- Fallback transition after a trailing `ESC` inside `osc10Esc` / `osc11Esc` when `b ≠ '\\'`:
    interprets the already-buffered `ESC` as the start of a new escape sequence. -/
private def resyncAfterEsc (b : UInt8) : ScanState × Option QueryKind :=
  if b == 0x5b then (.csiEntry, none)      -- `'['`
  else if b == 0x5d then (.oscEntry, none) -- `']'`
  else if b == 0x1b then (.esc, none)      -- `'\e'`
  else (.idle, none)

/-- Single-byte deterministic Mealy transition `stepByte : ScanState → UInt8 → (ScanState × Option QueryKind)`. -/
def stepByte (s : ScanState) (b : UInt8) : ScanState × Option QueryKind :=
  match s with
  | .idle =>
    if b == 0x1b then (.esc, none) else (.idle, none)
  | .esc =>
    resyncAfterEsc b
  | .csiEntry =>
    if b == 0x36 then (.csi6, none)             -- `'6'`
    else if b == 0x35 then (.csi5, none)        -- `'5'`
    else if b == 0x63 then (.idle, some .da1)   -- `'c'` (`\e[c`)
    else if b == 0x30 then (.csi0, none)        -- `'0'`
    else if b == 0x3e then (.csiGt, none)       -- `'>'`
    else if b == 0x3f then (.csiQuest, none)    -- `'?'`
    else resyncEsc b
  | .csi6 =>
    if b == 0x6e then (.idle, some .dsrCursor)  -- `'n'` (`\e[6n`)
    else resyncEsc b
  | .csi5 =>
    if b == 0x6e then (.idle, some .dsrStatus)  -- `'n'` (`\e[5n`)
    else resyncEsc b
  | .csi0 =>
    if b == 0x63 then (.idle, some .da1)        -- `'c'` (`\e[0c`)
    else resyncEsc b
  | .csiGt =>
    if b == 0x63 then (.idle, some .da2)        -- `'c'` (`\e[>c`)
    else if b == 0x30 then (.csiGt0, none)      -- `'0'`
    else resyncEsc b
  | .csiGt0 =>
    if b == 0x63 then (.idle, some .da2)        -- `'c'` (`\e[>0c`)
    else resyncEsc b
  | .csiQuest =>
    if b == 0x75 then (.idle, some .kittyKbd)   -- `'u'` (`\e[?u`)
    else resyncEsc b
  | .oscEntry =>
    if b == 0x31 then (.osc1, none)             -- `'1'`
    else resyncEsc b
  | .osc1 =>
    if b == 0x30 then (.osc10Num, none)         -- `'0'`
    else if b == 0x31 then (.osc11Num, none)    -- `'1'`
    else resyncEsc b
  | .osc10Num =>
    if b == 0x3b then (.osc10Semi, none)        -- `';'`
    else resyncEsc b
  | .osc10Semi =>
    if b == 0x3f then (.osc10Query, none)       -- `'?'`
    else resyncEsc b
  | .osc10Query =>
    if b == 0x07 then (.idle, some .osc10)      -- `BEL` (`\e]10;?\a`)
    else if b == 0x1b then (.osc10Esc, none)    -- `ESC` (awaiting `'\\'`)
    else (.idle, none)
  | .osc10Esc =>
    if b == 0x5c then (.idle, some .osc10)      -- `'\\'` (`\e]10;?\e\\`)
    else resyncAfterEsc b
  | .osc11Num =>
    if b == 0x3b then (.osc11Semi, none)        -- `';'`
    else resyncEsc b
  | .osc11Semi =>
    if b == 0x3f then (.osc11Query, none)       -- `'?'`
    else resyncEsc b
  | .osc11Query =>
    if b == 0x07 then (.idle, some .osc11)      -- `BEL` (`\e]11;?\a`)
    else if b == 0x1b then (.osc11Esc, none)    -- `ESC` (awaiting `'\\'`)
    else (.idle, none)
  | .osc11Esc =>
    if b == 0x5c then (.idle, some .osc11)      -- `'\\'` (`\e]11;?\e\\`)
    else resyncAfterEsc b

/-- Helper converting an optional emitted query into a 0- or 1-element list. -/
def emitQueryList : Option QueryKind → List QueryKind
  | none   => []
  | some q => [q]

/-- Feeds a raw `zpty -r` byte chunk through the Mealy scanner from state `s`,
    returning the updated `ScanState` and the ordered list of recognized `QueryKind`s. -/
def feedChunk (s : ScanState) : List UInt8 → ScanState × List QueryKind
  | [] => (s, [])
  | b :: bs =>
    let step := stepByte s b
    let rest := feedChunk step.1 bs
    (rest.1, emitQueryList step.2 ++ rest.2)

/-- Feeds an arbitrary sequence of `zpty -r` byte chunks sequentially, threading `ScanState`. -/
def feedChunks (s : ScanState) : List (List UInt8) → ScanState × List QueryKind
  | [] => (s, [])
  | c :: cs =>
    let (s1, r1) := feedChunk s c
    let (s2, r2) := feedChunks s1 cs
    (s2, r1 ++ r2)

/-! ## Chunk-Split Invariance & Partition Homomorphism Theorems -/

/-- **Chunk-Split Invariance Theorem (`feedChunk_append`)**:
    Splitting any PTY byte stream `c1 ++ c2` across two `zpty -r` reads produces the
    exact same post-state `s2` and exact same reply list `r1 ++ r2` as scanning
    `c1 ++ c2` in a single read, with zero duplicate replies and zero boundary drops. -/
theorem feedChunk_append (s : ScanState) (c1 c2 : List UInt8) :
    let (s1, r1) := feedChunk s c1
    let (s2, r2) := feedChunk s1 c2
    feedChunk s (c1 ++ c2) = (s2, r1 ++ r2) := by
  induction c1 generalizing s with
  | nil =>
    simp [feedChunk]
  | cons b bs ih =>
    simp only [List.cons_append, feedChunk]
    have h := ih (stepByte s b).1
    rcases hfc : feedChunk (stepByte s b).1 bs with ⟨s1, r1⟩
    rw [hfc] at h
    dsimp only at h
    rcases hfc2 : feedChunk s1 c2 with ⟨s2, r2⟩
    rw [hfc2] at h
    dsimp only at h ⊢
    simp [h, List.append_assoc]

/-- **Multi-Chunk Partition Invariance Theorem (`feedChunks_flatten`)**:
    For every starting state `s` and every arbitrary chunking `chunks : List (List UInt8)`
    (including empty chunks, 1-byte chunks, or mid-UTF-8/mid-CSI splits), sequential
    streaming `feedChunks s chunks` is strictly identical to `feedChunk s chunks.flatten`. -/
theorem feedChunks_flatten (s : ScanState) (chunks : List (List UInt8)) :
    feedChunks s chunks = feedChunk s chunks.flatten := by
  induction chunks generalizing s with
  | nil =>
    rfl
  | cons c cs ih =>
    simp only [feedChunks, List.flatten_cons]
    have happ := feedChunk_append s c cs.flatten
    rcases hc : feedChunk s c with ⟨s1, r1⟩
    rw [hc] at happ
    dsimp only at happ
    rw [ih s1]
    rcases hcs : feedChunk s1 cs.flatten with ⟨s2, r2⟩
    rw [hcs] at happ
    dsimp only at happ ⊢
    exact happ.symm

/-- Flattening single-byte chunks recovers the original byte stream. -/
theorem flatten_singletons (bs : List UInt8) :
    (bs.map (fun b => [b])).flatten = bs := by
  induction bs with
  | nil => rfl
  | cons b rest ih => simp [ih]

/-- **Worst-Case 1-Byte PTY Fragmentation Corollary**:
    Feeding a byte stream one byte per `zpty -r` call yields the exact same final state
    and query sequence as feeding the unfragmented stream at once. -/
theorem feedSingleBytes_eq_feedChunk (s : ScanState) (bs : List UInt8) :
    feedChunks s (bs.map (fun b => [b])) = feedChunk s bs := by
  rw [feedChunks_flatten, flatten_singletons]

/-- **Reply Payload Stream Invariance**:
    Two chunk partitions with the same underlying byte concatenation `chunks1.flatten = chunks2.flatten`
    always write the exact same sequence of PTY reply payloads. -/
theorem replyStream_partition_invariant (s : ScanState) (chunks1 chunks2 : List (List UInt8))
    (heq : chunks1.flatten = chunks2.flatten) :
    (feedChunks s chunks1).2.map QueryKind.replyString =
    (feedChunks s chunks2).2.map QueryKind.replyString := by
  rw [feedChunks_flatten, feedChunks_flatten, heq]

/-! ## UTF-8 Multi-Byte Non-Interference & Concrete Wire-Protocol Verification -/

/-- Any UTF-8 leading or continuation byte (`0x80 ≤ b.toNat`) is strictly distinct from `ESC` (`0x1b`). -/
theorem high_byte_ne_esc (b : UInt8) (h : 0x80 ≤ b.toNat) : (b == 0x1b) = false := by
  apply beq_false_of_ne
  intro heq
  subst heq
  exact absurd h (by decide)

/-- **UTF-8 Multi-Byte Non-Interference Theorem**:
    Arbitrary UTF-8 non-ASCII glyph byte sequences (`0x80..0xff`, such as Bubble Tea
    status markers `●` `[0xe2, 0x97, 0x8f]` or box-drawing rules `─` `[0xe2, 0x94, 0x80]`)
    leave `.idle` invariant and emit zero spurious terminal query replies. -/
theorem utf8_high_bytes_preserve_idle (bs : List UInt8)
    (hutf8 : ∀ b ∈ bs, 0x80 ≤ b.toNat) :
    feedChunk .idle bs = (.idle, []) := by
  induction bs with
  | nil => rfl
  | cons b rest ih =>
    have hb : 0x80 ≤ b.toNat := hutf8 b (List.mem_cons_self ..)
    have hrest : ∀ x ∈ rest, 0x80 ≤ x.toNat :=
      fun x hx => hutf8 x (List.mem_cons_of_mem b hx)
    have hne : (b == 0x1b) = false := high_byte_ne_esc b hb
    simp [feedChunk, stepByte, hne, ih hrest, emitQueryList]

/-- UTF-8 encoding of `●` (`U+25CF`, `[0xe2, 0x97, 0x8f]`). -/
def utf8Bullet : List UInt8 := [0xe2, 0x97, 0x8f]

/-- UTF-8 encoding of `─` (`U+2500`, `[0xe2, 0x94, 0x80]`). -/
def utf8BoxRule : List UInt8 := [0xe2, 0x94, 0x80]

/-- **Exact Wire-Protocol Completeness**:
    All 11 terminal query wire encodings handled by `hv_pty_pump_until` transition cleanly
    from `.idle` back to `.idle` while emitting their exact singleton `QueryKind`. -/
theorem all_wire_forms_recognized :
    feedChunk .idle (asciiBytes "\x1b[6n")         = (.idle, [.dsrCursor]) ∧
    feedChunk .idle (asciiBytes "\x1b[5n")         = (.idle, [.dsrStatus]) ∧
    feedChunk .idle (asciiBytes "\x1b[c")          = (.idle, [.da1]) ∧
    feedChunk .idle (asciiBytes "\x1b[0c")         = (.idle, [.da1]) ∧
    feedChunk .idle (asciiBytes "\x1b[>c")         = (.idle, [.da2]) ∧
    feedChunk .idle (asciiBytes "\x1b[>0c")        = (.idle, [.da2]) ∧
    feedChunk .idle (asciiBytes "\x1b[?u")         = (.idle, [.kittyKbd]) ∧
    feedChunk .idle (asciiBytes "\x1b]10;?\x07")   = (.idle, [.osc10]) ∧
    feedChunk .idle (asciiBytes "\x1b]10;?\x1b\\") = (.idle, [.osc10]) ∧
    feedChunk .idle (asciiBytes "\x1b]11;?\x07")   = (.idle, [.osc11]) ∧
    feedChunk .idle (asciiBytes "\x1b]11;?\x1b\\") = (.idle, [.osc11]) := by
  decide

/-- Composite torture stream interleaving UTF-8 `●` (`\xe2\x97\x8f`) and `─` (`\xe2\x94\x80`)
    glyphs, an aborted `\e]10;?` prefix immediately re-synchronized into `\e[6n`, and all
    7 query kinds back-to-back. -/
def compositePtyTortureStream : List UInt8 :=
  utf8Bullet ++
  asciiBytes "\x1b]10;?\x1b[6n" ++
  utf8BoxRule ++
  asciiBytes "\x1b[5n\x1b[0c" ++
  utf8Bullet ++
  asciiBytes "\x1b[>0c" ++
  utf8BoxRule ++
  asciiBytes "\x1b[?u\x1b]10;?\x07" ++
  utf8Bullet ++
  asciiBytes "\x1b]11;?\x1b\\" ++
  utf8BoxRule

/-- **End-to-End 1-Byte Split Torture Theorem**:
    Feeding `compositePtyTortureStream` 1 byte at a time emits all 7 `QueryKind`s in exact
    wire order with zero duplicates, zero UTF-8 misalignment, and full `ESC` re-synchronization. -/
theorem composite_torture_single_byte_exact :
    feedChunks .idle (compositePtyTortureStream.map (fun b => [b])) =
    (.idle, [.dsrCursor, .dsrStatus, .da1, .da2, .kittyKbd, .osc10, .osc11]) := by
  decide

end HermeticValidate
