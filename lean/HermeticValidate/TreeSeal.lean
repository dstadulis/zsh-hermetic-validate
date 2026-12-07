-- SPDX-License-Identifier: MIT
/-
  HermeticValidate.TreeSeal
  Formal filesystem tree model comparing legacy shallow directory `stat` snapshots
  (`stat -f '%m:%c:%z:%N' "$HOME/.config"`) against recursive metadata + SHA-256 content
  digest snapshots (`hv_stat_snapshot` in `lib/hermetic_pty.zsh` v0.2).

  Proves:
  1. `shallow_snapshot_unsound`: explicit witness host trees `t1 ≠ t2` where an in-place
     edit to `.config/tui-client/settings.json` leaves parent directory metadata
     unchanged (`shallowDirSnapshot t1 = shallowDirSnapshot t2`), proving shallow `stat`
     fails to detect real host configuration leaks.
  2. `stat_only_subsecond_unsound`: explicit witness trees `t1 ≠ t2` where a same-length
     sub-second overwrite preserves recursive `StatMeta` (`recursiveMetaSnapshot t1 =
     recursiveMetaSnapshot t2`), justifying per-file SHA-256 hashing.
  3. `deep_snapshot_sound`: full injectivity & completeness (`deepTreeSnapshot t1 =
     deepTreeSnapshot t2 ↔ t1 = t2`) via prefix-free Polish pre-order deserialization.
-/

namespace HermeticValidate

/-- POSIX / BSD inode metadata recorded by `stat` (`mtime:ctime:size:mode:ino`). -/
structure StatMeta where
  mtime : Nat
  ctime : Nat
  size  : Nat
  mode  : Nat
  ino   : Nat
  deriving Repr, DecidableEq, Inhabited

/-- Host filesystem tree node (`FsNode`):
    - `regFile`: regular file with inode `StatMeta` and SHA-256 content digest
    - `dir`: directory with directory inode `StatMeta` and ordered `(name, child)` entries. -/
inductive FsNode where
  | regFile (stat : StatMeta) (contentSha256 : String)
  | dir     (stat : StatMeta) (entries : List (String × FsNode))
  deriving Repr

instance : Inhabited FsNode :=
  ⟨.regFile default ""⟩

/-! ## Constructive `DecidableEq` for `FsNode` -/

mutual
  def fsNodeDecEq (a b : FsNode) : Decidable (a = b) :=
    match a, b with
    | .regFile s1 h1, .regFile s2 h2 =>
      match decEq s1 s2, decEq h1 h2 with
      | isTrue hs, isTrue hh => isTrue (by rw [hs, hh])
      | isFalse hs, _        => isFalse (fun h => by injection h with hs'; exact hs hs')
      | _, isFalse hh        => isFalse (fun h => by injection h with _ hh'; exact hh hh')
    | .regFile _ _, .dir _ _ =>
      isFalse (fun h => by nomatch h)
    | .dir _ _, .regFile _ _ =>
      isFalse (fun h => by nomatch h)
    | .dir s1 es1, .dir s2 es2 =>
      match decEq s1 s2, fsEntriesDecEq es1 es2 with
      | isTrue hs, isTrue hes => isTrue (by rw [hs, hes])
      | isFalse hs, _         => isFalse (fun h => by injection h with hs'; exact hs hs')
      | _, isFalse hes        => isFalse (fun h => by injection h with _ hes'; exact hes hes')

  def fsEntriesDecEq (xs ys : List (String × FsNode)) : Decidable (xs = ys) :=
    match xs, ys with
    | [], [] => isTrue rfl
    | [], _ :: _ => isFalse (fun h => by nomatch h)
    | _ :: _, [] => isFalse (fun h => by nomatch h)
    | (n1, c1) :: r1, (n2, c2) :: r2 =>
      match decEq n1 n2, fsNodeDecEq c1 c2, fsEntriesDecEq r1 r2 with
      | isTrue hn, isTrue hc, isTrue hr =>
        isTrue (by rw [hn, hc, hr])
      | isFalse hn, _, _ =>
        isFalse (fun h => by injection h with hhd _; injection hhd with hn' _; exact hn hn')
      | _, isFalse hc, _ =>
        isFalse (fun h => by injection h with hhd _; injection hhd with _ hc'; exact hc hc')
      | _, _, isFalse hr =>
        isFalse (fun h => by injection h with _ hr'; exact hr hr')
end

instance : DecidableEq FsNode := fsNodeDecEq

/-! ## Shallow vs. Recursive Metadata-Only vs. Deep Content-Hashed Snapshots -/

/-- Extracts top-level inode metadata of a filesystem node. -/
def FsNode.topStat : FsNode → StatMeta
  | .regFile stat _ => stat
  | .dir stat _     => stat

/-- Legacy shallow `stat` snapshot (`stat -f '%m:%c:%z:%N' "$HOME/.config"`), inspecting
    ONLY the watched root directory's own `StatMeta` without traversing descendants. -/
def shallowDirSnapshot (t : FsNode) : StatMeta :=
  t.topStat

/-- Flat line record emitted by recursive metadata-only `stat` (without file content hashing). -/
inductive MetaOnlyLine where
  | fileMeta (relPath : List String) (stat : StatMeta)
  | dirMeta  (relPath : List String) (stat : StatMeta) (entryNames : List String)
  deriving Repr, DecidableEq, Inhabited

mutual
  def recursiveMetaSnapshotAt (prefixPath : List String) : FsNode → List MetaOnlyLine
    | .regFile stat _ =>
      [.fileMeta prefixPath stat]
    | .dir stat entries =>
      (.dirMeta prefixPath stat (entries.map Prod.fst)) ::
        recursiveMetaEntries prefixPath entries

  def recursiveMetaEntries (prefixPath : List String) : List (String × FsNode) → List MetaOnlyLine
    | [] => []
    | (name, child) :: rest =>
      recursiveMetaSnapshotAt (prefixPath ++ [name]) child ++
        recursiveMetaEntries prefixPath rest
end

/-- Recursive `stat`-only snapshot (walks descendants, omits SHA-256 content digests). -/
def recursiveMetaSnapshot (t : FsNode) : List MetaOnlyLine :=
  recursiveMetaSnapshotAt [] t

/-- Flat line record emitted by `hv_stat_snapshot` v0.2: records relative path, `StatMeta`,
    and either regular-file SHA-256 content digest or directory entry manifest. -/
inductive DeepSnapshotLine where
  | fileRecord (relPath : List String) (stat : StatMeta) (contentSha256 : String)
  | dirRecord  (relPath : List String) (stat : StatMeta) (entryNames : List String)
  deriving Repr, DecidableEq, Inhabited

mutual
  /-- Pre-order recursive tree serializer producing flat `DeepSnapshotLine` records. -/
  def deepTreeSnapshotAt (prefixPath : List String) : FsNode → List DeepSnapshotLine
    | .regFile stat sha =>
      [.fileRecord prefixPath stat sha]
    | .dir stat entries =>
      (.dirRecord prefixPath stat (entries.map Prod.fst)) ::
        deepTreeSnapshotEntries prefixPath entries

  def deepTreeSnapshotEntries (prefixPath : List String) : List (String × FsNode) → List DeepSnapshotLine
    | [] => []
    | (name, child) :: rest =>
      deepTreeSnapshotAt (prefixPath ++ [name]) child ++
        deepTreeSnapshotEntries prefixPath rest
end

/-- Complete recursive metadata + SHA-256 content digest snapshot of a host watched tree. -/
def deepTreeSnapshot (t : FsNode) : List DeepSnapshotLine :=
  deepTreeSnapshotAt [] t

/-! ## Counterexample 1: Shallow `stat` Unsoundness on Nested In-Place File Mutation -/

/-- Realistic directory metadata for `~/.config` (`0700` dir) and `~/.config/tui-client`. -/
def configRootMeta : StatMeta :=
  { mtime := 1763850000, ctime := 1763850000, size := 128, mode := 0o40700, ino := 900100 }

def clientSubdirMeta : StatMeta :=
  { mtime := 1763850000, ctime := 1763850000, size := 96, mode := 0o40700, ino := 900101 }

/-- Pre-run `~/.config/tui-client/settings.json` (`"editorMode": "default"`). -/
def settingsBeforeMeta : StatMeta :=
  { mtime := 1763850000, ctime := 1763850000, size := 42, mode := 0o100600, ino := 900102 }

/-- Post-leak `~/.config/tui-client/settings.json` mutated in place: file `mtime`, `size`,
    and SHA-256 changed, while parent directories `~/.config` and `~/.config/tui-client`
    had zero directory-entry additions/removals so their directory `StatMeta` stayed identical! -/
def settingsLeakedMeta : StatMeta :=
  { mtime := 1763850009, ctime := 1763850009, size := 38, mode := 0o100600, ino := 900102 }

/-- Witness tree `t1`: clean host `~/.config` tree prior to validation run. -/
def witnessHostBefore : FsNode :=
  .dir configRootMeta
    [ ( "tui-client"
      , .dir clientSubdirMeta
          [ ( "settings.json"
            , .regFile settingsBeforeMeta
                "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" ) ] ) ]

/-- Witness tree `t2`: leaked host `~/.config` tree where nested
    `.config/tui-client/settings.json` was overwritten in place without mutating
    parent directory metadata. -/
def witnessHostAfter : FsNode :=
  .dir configRootMeta
    [ ( "tui-client"
      , .dir clientSubdirMeta
          [ ( "settings.json"
            , .regFile settingsLeakedMeta
                "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08" ) ] ) ]

/-- Explicit verification on the concrete `.config/tui-client/settings.json` witnesses:
    `witnessHostBefore ≠ witnessHostAfter`, yet `shallowDirSnapshot` collides while
    `deepTreeSnapshot` distinguishes them! -/
theorem witness_shallow_collision :
    witnessHostBefore ≠ witnessHostAfter ∧
    shallowDirSnapshot witnessHostBefore = shallowDirSnapshot witnessHostAfter ∧
    deepTreeSnapshot witnessHostBefore ≠ deepTreeSnapshot witnessHostAfter := by
  decide

/-- **Shallow `stat` Unsoundness Theorem (`shallow_snapshot_unsound`)**:
    There exist distinct host trees `t1 ≠ t2` (specifically modeling an in-place mutation
    to nested `.config/tui-client/settings.json`) whose top-level `shallowDirSnapshot`s
    are identical (`shallowDirSnapshot t1 = shallowDirSnapshot t2`), whereas `deepTreeSnapshot`
    detects the leak (`deepTreeSnapshot t1 ≠ deepTreeSnapshot t2`). -/
theorem shallow_snapshot_unsound :
    ∃ (t1 t2 : FsNode),
      t1 ≠ t2 ∧
      shallowDirSnapshot t1 = shallowDirSnapshot t2 ∧
      deepTreeSnapshot t1 ≠ deepTreeSnapshot t2 :=
  ⟨witnessHostBefore, witnessHostAfter, witness_shallow_collision⟩

/-! ## Counterexample 2: Sub-Second Same-Size Overwrite Collides Metadata-Only Walk -/

def subsecSameSizeBefore : FsNode :=
  .dir configRootMeta
    [ ( "settings.json"
      , .regFile settingsBeforeMeta "1111111111111111111111111111111111111111111111111111111111111111" ) ]

def subsecSameSizeAfter : FsNode :=
  .dir configRootMeta
    [ ( "settings.json"
      , .regFile settingsBeforeMeta "2222222222222222222222222222222222222222222222222222222222222222" ) ]

/-- **Recursive `stat`-Only Unsoundness Under Coarse Timestamp Coalescing**:
    Even walking every descendant fails if an in-place overwrite preserves byte length within
    the same 1-second `mtime`/`ctime` quantum; `deepTreeSnapshot` catches it via SHA-256. -/
theorem stat_only_subsecond_unsound :
    subsecSameSizeBefore ≠ subsecSameSizeAfter ∧
    recursiveMetaSnapshot subsecSameSizeBefore = recursiveMetaSnapshot subsecSameSizeAfter ∧
    deepTreeSnapshot subsecSameSizeBefore ≠ deepTreeSnapshot subsecSameSizeAfter := by
  decide

/-! ## Deep Recursive Tree Seal Soundness & Injectivity (`deep_snapshot_sound`) -/

mutual
  /-- **Prefix-Free Polish Deserialization Lemma (Node)**:
      Because every `.dirRecord` commits to the exact ordered list of child names (`entries.map Prod.fst`)
      and every `.fileRecord` has arity `0`, `deepTreeSnapshotAt p` is a prefix-free injective
      encoding on arbitrary stream suffixes `tail1`, `tail2`. -/
  theorem deepTreeSnapshotAt_append_inj (p : List String)
      (t1 t2 : FsNode) (tail1 tail2 : List DeepSnapshotLine)
      (heq : deepTreeSnapshotAt p t1 ++ tail1 = deepTreeSnapshotAt p t2 ++ tail2) :
      t1 = t2 ∧ tail1 = tail2 := by
    cases t1 with
    | regFile s1 h1 =>
      cases t2 with
      | regFile s2 h2 =>
        simp [deepTreeSnapshotAt] at heq
        rcases heq with ⟨⟨hs, hh⟩, htail⟩
        subst hs; subst hh
        exact ⟨rfl, htail⟩
      | dir s2 es2 =>
        simp [deepTreeSnapshotAt] at heq
    | dir s1 es1 =>
      cases t2 with
      | regFile s2 h2 =>
        simp [deepTreeSnapshotAt] at heq
      | dir s2 es2 =>
        simp [deepTreeSnapshotAt] at heq
        rcases heq with ⟨⟨hs, hnames⟩, hrest⟩
        subst hs
        have ⟨hes, htail⟩ := deepTreeSnapshotEntries_append_inj p es1 es2 tail1 tail2 hnames hrest
        subst hes
        exact ⟨rfl, htail⟩

  /-- **Prefix-Free Polish Deserialization Lemma (Directory Entries)**:
      Given matching entry-name manifests `es1.map Prod.fst = es2.map Prod.fst`, equal
      serialized entry streams uniquely determine both `es1 = es2` and `tail1 = tail2`. -/
  theorem deepTreeSnapshotEntries_append_inj (p : List String)
      (es1 es2 : List (String × FsNode)) (tail1 tail2 : List DeepSnapshotLine)
      (hnames : es1.map Prod.fst = es2.map Prod.fst)
      (heq : deepTreeSnapshotEntries p es1 ++ tail1 = deepTreeSnapshotEntries p es2 ++ tail2) :
      es1 = es2 ∧ tail1 = tail2 := by
    cases es1 with
    | nil =>
      cases es2 with
      | nil =>
        simp [deepTreeSnapshotEntries] at heq
        exact ⟨rfl, heq⟩
      | cons e2 r2 =>
        simp at hnames
    | cons e1 r1 =>
      cases es2 with
      | nil =>
        simp at hnames
      | cons e2 r2 =>
        rcases e1 with ⟨n1, c1⟩
        rcases e2 with ⟨n2, c2⟩
        simp at hnames
        rcases hnames with ⟨hn, hrnames⟩
        subst hn
        simp only [deepTreeSnapshotEntries, List.append_assoc] at heq
        have ⟨hc, hrem⟩ :=
          deepTreeSnapshotAt_append_inj (p ++ [n1]) c1 c2
            (deepTreeSnapshotEntries p r1 ++ tail1)
            (deepTreeSnapshotEntries p r2 ++ tail2)
            heq
        subst hc
        have ⟨hr, htail⟩ :=
          deepTreeSnapshotEntries_append_inj p r1 r2 tail1 tail2 hrnames hrem
        subst hr
        exact ⟨rfl, htail⟩
end

/-- Injectivity of `deepTreeSnapshot` on `FsNode`. -/
theorem deepTreeSnapshot_injective (t1 t2 : FsNode)
    (h : deepTreeSnapshot t1 = deepTreeSnapshot t2) :
    t1 = t2 := by
  unfold deepTreeSnapshot at h
  have happ : deepTreeSnapshotAt [] t1 ++ [] = deepTreeSnapshotAt [] t2 ++ [] := by
    simp [h]
  exact (deepTreeSnapshotAt_append_inj [] t1 t2 [] [] happ).1

/-- **Deep Recursive Tree Seal Soundness & Completeness (`deep_snapshot_sound`)**:
    Pre- and post-run deep snapshots (`hv_stat_snapshot` v0.2) match if and only if the
    entire watched host filesystem tree (every directory entry, inode `StatMeta`, and
    regular file SHA-256 digest at arbitrary nesting depth) is strictly identical. -/
theorem deep_snapshot_sound (t1 t2 : FsNode) :
    deepTreeSnapshot t1 = deepTreeSnapshot t2 ↔ t1 = t2 :=
  ⟨deepTreeSnapshot_injective t1 t2, fun h => congrArg deepTreeSnapshot h⟩

end HermeticValidate
