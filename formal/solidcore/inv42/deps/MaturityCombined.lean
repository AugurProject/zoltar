import MaturityPath
import MaturitySplit

/-!
Successful reached-arm composition for SecurityPoolMaturityMap.sol at 348eed4c77.

`Reached` records the execution choices of the private recursive update for a
nonzero delta. For a public add, the caller also supplies the nonzero key.
It uses decoded leaf returns, branch-return witnesses, the split guard, and the
packed replacement at each ancestor. `Frame` provides the structural view
of each rebuild, stability across writes, and the surviving child's slot
model when a branch collapses. `SplitResult` gives the structural fields of
the new branch and the retained subtree's entry and prefix models.
`Reads` ties the query to the applicable pinned prefix arms. Deriving these
witnesses from the full Solidity execution and proving a global store
invariant are separate obligations.
-/

namespace MaturityCombined

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityCollapse MaturityPath MaturitySplit

private theorem zero_left (a : Amounts) : zero.plus a = a := by
  rw [plus_comm, plus_zero]

private theorem empty_read (q : Query) (s : Store) (reads : Reads q s 0) (cutoff : Key) :
    q s 0 cutoff = zero := by
  apply reads.terminal
  simp [runTerminal, importedMismatchArm]

private theorem leaf_install (q : Query) (s next : Store) (key : Key) (delta : Amounts)
    (out : Id) (nonzero : delta ≠ zero)
    (returned : leaf s key delta = .returned next out) (reads : Reads q next out) :
    out ≠ 0 ∧ (next.nodes out).amounts = delta ∧
      ∀ cutoff, q next out cutoff = effect key cutoff delta := by
  by_cases full : s.lastId = 281474976710655#48
  · simp [leaf, nonzero, full] at returned
  · simp only [leaf, ite_eq_right nonzero, ite_eq_right full, Outcome.returned.injEq] at returned
    obtain ⟨rfl, rfl⟩ := returned
    have live : s.lastId + 1#48 ≠ 0#48 := by
      have spare := full
      clear full reads
      generalize s.lastId = id at spare ⊢
      bv_decide
    have readback : (allocate s key delta).nodes (allocate s key delta).lastId =
        packLeaf key delta := by simp [allocate]
    refine ⟨live, by rw [readback, packLeaf_amounts], ?_⟩
    intro cutoff
    apply reads.terminal
    have nonempty : (allocate s key delta).lastId ≠ 0#48 := live
    simp [runTerminal, importedMismatchArm, nonempty, readback, effect, zero_left]

private def allocateBranch (s : Store) (level : Nat) (packed : Word) : Store :=
  let id := s.lastId + 1
  let first := (liveSlots (slotAt packed)).headD 0
  let path := packed ||| (BitVec.ofNat 256 level <<< 192) |||
    ((s.nodes first).key.setWidth 256 <<< 200)
  let node : Node := ⟨path, total s (slotAt packed)⟩
  ⟨id, fun i => if i = id then node else s.nodes i⟩

/-- Successful branch return in the leaf-model store. Collapse is the pinned
projection. The allocating case records the first live child, packed node,
modular cache, and the fresh write. -/
inductive BranchReturn (s : Store) (level : Nat) (packed : Word) : Store → Id → Prop where
  | collapse (out : Id)
      (returned : runCollapse MaturityBranch.Imported._branchBody s (slotAt packed) =
        some (s, out)) :
      BranchReturn s level packed s out
  | allocate
      (emptyCache : (s.nodes 0).amounts = zero)
      (multiple : 2 ≤ (liveSlots (slotAt packed)).length)
      (room : s.lastId ≠ 281474976710655#48) :
      BranchReturn s level packed (allocateBranch s level packed) (s.lastId + 1)

def replaceSlot (path : Word) (digit : Nat) (id : Id) : Word :=
  let shift := 48 * digit
  ((path &&& BitVec.ofNat 256 (2^192 - 1)) &&& ~~~((BitVec.ofNat 256 (2^48 - 1)) <<< shift)) |||
    (id.setWidth 256 <<< shift)

structure SplitResult (q : Query) (s leafStore next : Store) (root fresh out : Id)
    (key : Key) (entries : List Entry) : Prop where
  oldLive : root ≠ 0
  oldNode : next.nodes root = s.nodes root
  oldQuery : ∀ cutoff, q next root cutoff = q s root cutoff
  represents : Represents next root entries
  oldPrefix : ∀ cutoff, q next root cutoff = inclusive entries cutoff
  mismatch : ((s.nodes root).key ^^^ key).toNat >>> (2 * (s.nodes root).level.toNat) ≠ 0
  emptyCache : (next.nodes 0).amounts = zero
  emptyRead : Reads q next 0
  freshStable : Stable q leafStore next fresh
  outLive : out ≠ 0
  returned : BranchReturn leafStore (splitLevel (s.nodes root).key key)
    (splitChildren root fresh (s.nodes root).key key) next out
  level : (next.nodes out).level.toNat = splitLevel (s.nodes root).key key
  representative : (next.nodes out).key = (s.nodes root).key ∨ (next.nodes out).key = key
  slots : ∀ i, i < 4 → child (next.nodes out) i =
    slotAt (splitChildren root fresh (s.nodes root).key key) i
  cache : (next.nodes out).amounts = total next (child (next.nodes out))
  reads : Reads q next out

private theorem split_point (q : Query) (s leafStore next : Store) (root fresh out : Id)
    (key : Key) (delta : Amounts) (entries : List Entry) (nonzero : delta ≠ zero)
    (leafReturn : leaf s key delta = .returned leafStore fresh)
    (leafRead : Reads q leafStore fresh)
    (split : SplitResult q s leafStore next root fresh out key entries) :
    Point q key delta s root next out := by
  obtain ⟨_, freshCache, freshQuery⟩ := leaf_install q s leafStore key delta fresh nonzero
    leafReturn leafRead
  have mismatch := split.mismatch
  rw [← split.oldNode] at mismatch
  let rep := (next.nodes root).key
  let level := splitLevel rep key
  let keep := radixDigit rep level
  let added := radixDigit key level
  obtain ⟨_, _, _, distinct, _, _⟩ :=
    split_geometry rep key (next.nodes root).level.toNat mismatch
  have different : keep ≠ added := distinct
  have cacheNew : (next.nodes fresh).amounts = delta := split.freshStable.cache.trans freshCache
  let oldCache : Nat → Amounts := fun i => if i = keep then (next.nodes root).amounts else zero
  let newCache : Nat → Amounts := fun i => (next.nodes (child (next.nodes out) i)).amounts
  have slot (i : Nat) (valid : i < 4) :
      child (next.nodes out) i = if i = keep then root else if i = added then fresh else 0 := by
    rw [split.slots i valid, ← split.oldNode]
    exact packed_split_slots root fresh rep key _ i mismatch valid
  have oldFold : earlier oldCache zero 4 = (next.nodes root).amounts := by
    have fold := earlier_replace (fun _ => zero) oldCache zero (next.nodes root).amounts keep 4
      (fun i _ ne => ite_eq_right ne) (by simp [oldCache, zero_left])
    have valid : keep < 4 := radixDigit_lt rep level
    simpa [valid, earlier, zero_left] using fold
  have changes := earlier_replace oldCache newCache zero delta added 4
    (fun i valid ne => by
      dsimp only [newCache, oldCache]
      rw [slot i valid, ite_eq_right ne]
      split
      · rfl
      · exact split.emptyCache)
    (by
      dsimp only [newCache, oldCache]
      rw [slot added (radixDigit_lt key level), ite_eq_right different.symm, ite_eq_left rfl,
        cacheNew, ite_eq_right different.symm, zero_left])
  refine ⟨?_, ?_⟩
  · rw [split.cache, total]
    change earlier newCache zero 4 = _
    rw [changes, oldFold, ite_eq_left (radixDigit_lt key level), split.oldNode]
  · intro cutoff
    have read := built_split_prefix next root fresh out entries key cutoff zero delta q
      split.oldLive split.outLive split.represents mismatch split.emptyCache
      (empty_read q next split.emptyRead cutoff) split.oldPrefix cacheNew
      ((split.freshStable.query cutoff).trans (freshQuery cutoff))
      (by rw [split.level, split.oldNode])
      (by rw [split.oldNode]; exact split.representative)
      (by rw [split.oldNode]; exact split.slots)
      split.cache
    rw [zero_left, ← split.oldPrefix cutoff, split.oldQuery cutoff] at read
    cases terminal : runTerminal Imported.prefixBody next out cutoff zero with
    | none =>
      rw [terminal, Option.none_or] at read
      exact split.reads.branch cutoff _ read
    | some value =>
      rw [terminal] at read
      change some value = some _ at read
      exact (split.reads.terminal cutoff value terminal).trans (Option.some.inj read)

/-- Bottom-up witnesses for a single update. The three stopping arms may occur
at the top or below any number of selected-child frames. -/
inductive Reached (q : Query) (key : Key) (delta : Amounts) (s : Store) :
    Nat → Id → Store → Id → Prop where
  | empty (next : Store) (out : Id)
      (returned : leaf s key delta = .returned next out)
      (emptyCache : (s.nodes 0).amounts = zero)
      (emptyLevel : (s.nodes 0).level = 0)
      (oldRead : Reads q s 0) (newRead : Reads q next out) :
      Reached q key delta s 0 0 next out
  | sameKey (root : Id) (next : Store) (out : Id)
      (reached : Path q key delta s 0 root next out) :
      Reached q key delta s 0 root next out
  | mismatch (root fresh out : Id) (leafStore next : Store) (entries : List Entry)
      (leafReturn : leaf s key delta = .returned leafStore fresh)
      (leafRead : Reads q leafStore fresh)
      (split : SplitResult q s leafStore next root fresh out key entries) :
      Reached q key delta s 0 root next out
  | ancestor (depth : Nat) (oldChild : Id) (mid : Store) (newChild root : Id)
      (next : Store) (out : Id)
      (below : Reached q key delta s depth oldChild mid newChild)
      (frame : Frame q key s mid next oldChild newChild root out)
      (packed : frame.packed = replaceSlot (s.nodes root).path
        (radixDigit key (s.nodes root).level.toNat) newChild)
      (returned : BranchReturn mid (s.nodes root).level.toNat frame.packed next out) :
      Reached q key delta s (depth + 1) root next out

/-- At the top of a witnessed successful update, the cache changes by the
whole modular delta and the prefix changes by that delta exactly for cutoffs
at or above the updated key. The accumulator law applies even when the final
frame returns the surviving child as the new root. -/
theorem inclusive_update (q : Query) (key : Key) (delta : Amounts) (s : Store)
    (depth : Nat) (root : Id) (next : Store) (out : Id)
    (nonzero : delta ≠ zero) (reached : Reached q key delta s depth root next out) :
    Point q key delta s root next out ∧
      depth ≤ (s.nodes root).level.toNat ∧ (s.nodes root).level.toNat ≤ 24 ∧
      ∀ (cutoff : Key) (acc : Amounts), acc.plus (q next out cutoff) =
        (acc.plus (q s root cutoff)).plus (effect key cutoff delta) := by
  have localPoint : Point q key delta s root next out ∧
      depth ≤ (s.nodes root).level.toNat ∧ (s.nodes root).level.toNat ≤ 24 := by
    induction reached with
    | empty next out returned emptyCache emptyLevel oldRead newRead =>
      obtain ⟨_, cache, query⟩ := leaf_install q s next key delta out nonzero returned newRead
      exact ⟨⟨by rw [cache, emptyCache, zero_left],
        fun cutoff => by rw [query, empty_read q s oldRead cutoff, zero_left]⟩,
        Nat.zero_le _, by rw [emptyLevel]; decide⟩
    | sameKey root next out path =>
      exact reached_path q key delta s 0 root next out path
    | mismatch root fresh out leafStore next entries leafReturn leafRead split =>
      have geometry := split_geometry (s.nodes root).key key (s.nodes root).level.toNat split.mismatch
      exact ⟨split_point q s leafStore next root fresh out key delta entries nonzero
        leafReturn leafRead split, Nat.zero_le _, by omega⟩
    | ancestor depth oldChild mid newChild root next out _ frame _ _ ih =>
      have lower := frame.childLower
      have below := ih.2.1
      exact ⟨frame.lift q key delta s mid next oldChild newChild root out ih.1,
        by omega, frame.parent.bounded⟩
  exact ⟨localPoint.1, localPoint.2.1, localPoint.2.2, fun cutoff acc => by
    rw [localPoint.1.query, plus_assoc]⟩

#print axioms inclusive_update

end MaturityCombined
