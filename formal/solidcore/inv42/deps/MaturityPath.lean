import MaturityCollapse
import MaturityMismatch

/-!
Conditional composition for SecurityPoolMaturityMap.sol at 348eed4c77.

To obtain these path witnesses from actual execution, the remaining store
invariant is on the roots and descendants the read/update can reach:

* ID zero has the zero pair and denotes the empty tree. A nonzero ID is
  allocated, and allocation without overflow writes a fresh ID only.
* A leaf has level zero and a scheduled key. A branch has level 1..24 and
  at least two occupied slots. Every live child has smaller level and
  matches the branch block and its own digit at the parent level.
* A branch cache is the componentwise modular fold of all four slot
  caches. Its entry list is the concatenation of the child lists, and its
  representative shares the branch block. The prefix continuation realizes
  the inclusive filter sum and unfolds by the pinned read arms.
* Packed replacement changes just the selected 48-bit slot. Unchanged
  sibling subtrees and the already-returned selected child retain their
  reachable nodes across fresh writes, which supplies both Stable fields.
  A retained branch has the original level and block, its replaced slots,
  and their recomputed cache. A collapsed branch returns its sole
  surviving child without allocating. The survivor still fits the old
  parent slot even when its own level skips levels.

The path proof consumes these facts at the leaf and the visited frames.
Extraction of all these witnesses from the full Solidity execution and
initialization/preservation of the store invariant are separate obligations.

An update-side prefix mismatch at the initial root takes the split arm of
_add before same-key descent. It requires the fresh singleton and the old
subtree to fit distinct slots at the highest differing radix digit, with a
shared block above the split, both child levels below it, and a fresh
branch with their exact modular cache. root_insert_entries supplies the
entry algebra once that separate split construction is established. A
read-side cutoff mismatch during this path is already handled by Branch.view.
-/

namespace MaturityPath

open MaturityLeaf MaturityPrefix MaturityCollapse MaturityMismatch

abbrev Query := Store → Id → Key → Amounts

def effect (key cutoff : Key) (delta : Amounts) : Amounts :=
  if key ≤ cutoff then delta else zero

/-- The zero-accumulator continuation agrees with each applicable pinned
prefix arm. This is a local unfolding law at the relevant roots. -/
structure Reads (q : Query) (s : Store) (root : Id) : Prop where
  terminal : ∀ cutoff value,
    runTerminal Imported.prefixBody s root cutoff zero = some value →
    q s root cutoff = value
  branch : ∀ cutoff value,
    runBranch Imported.prefixBody s root cutoff zero q = some value →
    q s root cutoff = value

structure Point (q : Query) (key : Key) (delta : Amounts)
    (s : Store) (root : Id) (next : Store) (out : Id) : Prop where
  cache : (next.nodes out).amounts = (s.nodes root).amounts.plus delta
  query : ∀ cutoff, q next out cutoff = (q s root cutoff).plus (effect key cutoff delta)

/-- Cache and continuation framing for a subtree that survives by ID. -/
structure Stable (q : Query) (s next : Store) (id : Id) : Prop where
  cache : (next.nodes id).amounts = (s.nodes id).amounts
  query : ∀ cutoff, q next id cutoff = q s id cutoff

theorem leaf_point (q : Query) (s next : Store) (root out : Id) (key : Key)
    (delta : Amounts) (live : root ≠ 0) (level : (s.nodes root).level = 0)
    (same : (s.nodes root).key = key) (empty : (next.nodes 0).amounts = zero)
    (oldRead : Reads q s root) (newRead : Reads q next out)
    (result : LeafResult s root key delta next out) :
    Point q key delta s root next out := by
  refine ⟨(leaf_child_premises s next root out key key delta live level same empty result).1, ?_⟩
  intro cutoff
  obtain ⟨before, after, oldPrefix, newPrefix, change⟩ :=
    (leaf_child_premises s next root out key cutoff delta live level same empty result).2
  have terminal (t : Store) (id : Id) (isTerminal : id = 0 ∨ (t.nodes id).level = 0) :
      runTerminal Imported.prefixBody t id cutoff zero = terminalPrefix t id cutoff zero := by
    rcases isTerminal with h | h
    · simp [runTerminal, terminalPrefix, importedMismatchArm, importedTerminalPrefix, h]
    · simp [runTerminal, terminalPrefix, importedMismatchArm, importedTerminalPrefix, h]
  have newTerminal : out = 0 ∨ (next.nodes out).level = 0 := by
    by_cases vanished : out = 0
    · exact Or.inl vanished
    · exact Or.inr (result.allocated vanished).2.2.2.1
  rw [newRead.terminal cutoff after ((terminal next out newTerminal).trans newPrefix),
    oldRead.terminal cutoff before ((terminal s root (.inr level)).trans oldPrefix)]
  exact change

/-- A surviving compressed child has the inherited slot placement. Its
projected entries supply the empty/full shortcuts at every cutoff. -/
structure SlotModel (q : Query) (s : Store) (id : Id) (rep : Key)
    (level digit : Nat) where
  entries : List Entry
  represents : Represents s id entries
  lower : (s.nodes id).level.toNat < level
  placement : high (s.nodes id).key (level - 1) = high rep level * 4 + digit
  query : ∀ cutoff, q s id cutoff = sum (through entries cutoff)

theorem SlotModel.bounds (q : Query) (s : Store) (id : Id) (rep : Key)
    (level digit : Nat) (live : id ≠ 0) (valid : digit < 4)
    (slot : SlotModel q s id rep level digit) :
    SlotBounds s id rep level digit q := by
  have placed (e : Entry) (member : e ∈ slot.entries) :=
    child_entry_slot s id slot.entries slot.represents rep level digit valid live
      slot.lower slot.placement e member
  constructor
  · intro cutoff below
    rw [slot.query]
    have none : through slot.entries cutoff = [] := by
      apply List.filter_eq_nil_iff.mpr
      intro entry member
      exact fun h => BitVec.not_le.mpr (below _ (placed entry member).1 (placed entry member).2) (of_decide_eq_true h)
    rw [none, sum]
  · intro cutoff above
    rw [slot.query, slot.represents.cached live]
    congr 1
    apply List.filter_eq_self.mpr
    intro entry member
    exact decide_eq_true (above _ (placed entry member).1 (placed entry member).2)

structure Branch (q : Query) (s : Store) (root : Id) : Prop where
  live : root ≠ 0
  positive : 0 < (s.nodes root).level.toNat
  bounded : (s.nodes root).level.toNat ≤ 24
  multiple : 2 ≤ (liveSlots (child (s.nodes root))).length
  cache : (s.nodes root).amounts = total s (child (s.nodes root))
  reads : Reads q s root

theorem Branch.view (q : Query) (s : Store) (root : Id) (b : Branch q s root)
    (rep : Key) (same : high rep (s.nodes root).level.toNat =
      high (s.nodes root).key (s.nodes root).level.toNat) (cutoff : Key) :
    q s root cutoff =
      parentPrefix s (child (s.nodes root)) rep cutoff (s.nodes root).level.toNat zero q := by
  have live : root ≠ 0#48 := b.live
  unfold parentPrefix
  by_cases matched : high cutoff (s.nodes root).level.toNat = high rep (s.nodes root).level.toNat
  · rw [if_pos matched]
    apply b.reads.branch
    simp [runBranch, importedBranchPrefix, live, Nat.ne_of_gt b.positive, matched.trans same]
    rfl
  · rw [if_neg matched, ← b.cache]
    have mismatch : high cutoff (s.nodes root).level.toNat ≠
        high (s.nodes root).key (s.nodes root).level.toNat := by rwa [same] at matched
    have order := (mismatch_side rep (s.nodes root).key cutoff _ same mismatch).2.2
    rw [if_congr order rfl rfl]
    apply b.reads.terminal
    simp [runTerminal, importedMismatchArm, live, mismatch]

/-- Result of rebuilding the old parent after the selected slot is replaced.
A retained branch has the old level and block, with the replacement slots.
A collapse is the cached zero/single-child projection at the final store. -/
inductive Rebuild (q : Query) (s next : Store) (root out : Id) (packed : Word) : Prop where
  | retained (b : Branch q next out)
      (level : (next.nodes out).level = (s.nodes root).level)
      (block : high (next.nodes out).key (s.nodes root).level.toNat =
        high (s.nodes root).key (s.nodes root).level.toNat)
      (slots : ∀ i, i < 4 → child (next.nodes out) i = slotAt packed i)
  | collapsed (returned : runCollapse MaturityBranch.Imported._branchBody next (slotAt packed) =
      some (next, out))
      (model : ∀ i, i < 4 → slotAt packed i = out → out ≠ 0 →
        Nonempty (SlotModel q next out (s.nodes root).key (s.nodes root).level.toNat i))

structure Frame (q : Query) (key : Key) (s mid next : Store)
    (oldChild newChild root out : Id) where
  packed : Word
  parent : Branch q s root
  keyBlock : high key (s.nodes root).level.toNat = high (s.nodes root).key (s.nodes root).level.toNat
  childLower : (s.nodes oldChild).level.toNat < (s.nodes root).level.toNat
  oldSelected : child (s.nodes root) (radixDigit key (s.nodes root).level.toNat) = oldChild
  newSelected : slotAt packed (radixDigit key (s.nodes root).level.toNat) = newChild
  sameSlot : ∀ i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
    slotAt packed i = child (s.nodes root) i
  sibling : ∀ i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
    Stable q s next (child (s.nodes root) i)
  selected : Stable q mid next newChild
  emptyCache : (next.nodes 0).amounts = zero
  emptyQuery : ∀ cutoff, q next 0 cutoff = zero
  rebuilt : Rebuild q s next root out packed

private theorem earlier_congr_local (a b : Nat → Amounts) (acc : Amounts) (n : Nat)
    (same : ∀ i, i < n → a i = b i) : earlier a acc n = earlier b acc n := by
  induction n with
  | zero => rfl
  | succ n ih =>
    rw [earlier, earlier, ih (fun i lt => same i (by omega)), same n (by omega)]

private theorem collapse_cache (s : Store) (slots : Nat → Id) (out : Id)
    (empty : (s.nodes 0).amounts = zero) (h : Collapsed slots out) :
    (s.nodes out).amounts = total s slots := by
  have zeroFold (n : Nat) : earlier (fun _ => zero) zero n = zero := by
    induction n with
    | zero => rfl
    | succ n ih => simp [earlier, ih]
  cases h with
  | empty allZero =>
    unfold total
    rw [earlier_congr_local _ (fun _ => zero) zero 4 (fun i lt => by rw [allZero i lt]; exact empty),
      zeroFold]
    exact empty
  | single keep valid live others =>
    unfold total
    have lifted := earlier_replace (fun _ => zero) (fun i => (s.nodes (slots i)).amounts)
      zero (s.nodes (slots keep)).amounts keep 4
      (fun i lt ne => by dsimp only; rw [others i lt ne]; exact empty)
      (by dsimp only; rw [plus_comm, plus_zero])
    rw [if_pos valid, zeroFold, plus_comm, plus_zero] at lifted
    exact lifted.symm

theorem Frame.lift (q : Query) (key : Key) (delta : Amounts)
    (s mid next : Store) (oldChild newChild root out : Id)
    (frame : Frame q key s mid next oldChild newChild root out)
    (point : Point q key delta s oldChild mid newChild) :
    Point q key delta s root next out := by
  let old := child (s.nodes root)
  let slots := slotAt frame.packed
  let level := (s.nodes root).level.toNat
  let changed := radixDigit key level
  have cacheFrame (i : Nat) (valid : i < 4) (other : i ≠ changed) :
      (next.nodes (slots i)).amounts = (s.nodes (old i)).amounts := by
    dsimp only [slots, old]
    rw [frame.sameSlot i valid other]
    exact (frame.sibling i valid other).cache
  have prefixFrame (cutoff : Key) (i : Nat) (valid : i < 4) (other : i ≠ changed) :
      q next (slots i) cutoff = q s (old i) cutoff := by
    dsimp only [slots, old]
    rw [frame.sameSlot i valid other]
    exact (frame.sibling i valid other).query cutoff
  have selectedCache :
      (next.nodes (slots changed)).amounts = (s.nodes (old changed)).amounts.plus delta := by
    change (next.nodes (slotAt frame.packed changed)).amounts =
      (s.nodes (child (s.nodes root) changed)).amounts.plus delta
    rw [frame.newSelected, frame.oldSelected, frame.selected.cache, point.cache]
  have selectedPrefix (cutoff : Key) :
      q next (slots changed) cutoff = (q s (old changed) cutoff).plus (effect key cutoff delta) := by
    change q next (slotAt frame.packed changed) cutoff =
      (q s (child (s.nodes root) changed) cutoff).plus (effect key cutoff delta)
    rw [frame.newSelected, frame.oldSelected, frame.selected.query, point.query]
  have totalDelta : total next slots = (total s old).plus delta := by
    unfold total
    rw [earlier_replace _ _ zero delta changed 4 cacheFrame selectedCache,
      if_pos (radixDigit_lt key level)]
  have cacheOut : (next.nodes out).amounts = total next slots := by
    cases frame.rebuilt with
    | retained branch _ _ same =>
      rw [branch.cache]
      exact earlier_congr_local _ _ zero 4 (fun i valid => by rw [same i valid])
    | collapsed returned _ =>
      exact collapse_cache next _ out frame.emptyCache (classified_collapse next _ out returned)
  refine ⟨cacheOut.trans (totalDelta.trans (congrArg (fun a => a.plus delta) frame.parent.cache.symm)), ?_⟩
  intro cutoff
  have oldView := frame.parent.view q s root (s.nodes root).key rfl cutoff
  have lifted := parent_prefix_delta s next old slots (s.nodes root).key key cutoff level zero delta q
    frame.parent.positive frame.keyBlock cacheFrame (prefixFrame cutoff)
    selectedCache (fun _ => selectedPrefix cutoff)
  cases frame.rebuilt with
  | retained branch levelEq block same =>
    have newView := branch.view q next out (s.nodes root).key
      (by rw [levelEq]; exact block.symm) cutoff
    rw [levelEq] at newView
    have sameTotal : parentPrefix next (child (next.nodes out)) (s.nodes root).key cutoff level zero q =
        parentPrefix next slots (s.nodes root).key cutoff level zero q := by
      unfold parentPrefix
      split
      · rename_i matched
        have digit := radixDigit_lt cutoff level
        unfold oneLevel
        dsimp only
        rw [same _ digit]
        congr 1
        exact earlier_congr_local _ _ zero _ (fun i lt => by rw [same i (Nat.lt_trans lt digit)])
      · have summed : total next (child (next.nodes out)) = total next slots :=
          earlier_congr_local _ _ zero 4 (fun i valid => by rw [same i valid])
        rw [summed]
    rw [newView, sameTotal, oldView]
    exact lifted
  | collapsed returned model =>
    have collapsed := collapse_prefix_point s next root out frame.packed key delta q
      frame.parent.live frame.parent.positive frame.parent.multiple frame.parent.cache returned
      frame.keyBlock frame.emptyCache frame.emptyQuery
      (fun i valid eq live => (model i valid eq live).elim fun slot =>
        slot.bounds q next out _ level i live valid)
      frame.sameSlot (fun i lt ne => (frame.sibling i lt ne).cache)
      (fun c i lt ne => (frame.sibling i lt ne).query c) selectedCache
      (fun c _ => selectedPrefix c) cutoff zero
    have agreed : parentPrefix next slots (s.nodes root).key cutoff level zero q = q next out cutoff := by
      simpa only [plus_comm zero, plus_zero] using collapsed.1
    rw [← agreed, oldView]
    exact lifted

private theorem collapsed_zero_slots (slots : Nat → Id) (out : Id)
    (classified : Collapsed slots out) (vanished : out = 0) :
    ∀ i, i < 4 → slots i = 0 := by
  cases classified with
  | empty emptySlots => exact emptySlots
  | single _ _ live _ => exact False.elim (live vanished)

theorem Frame.collapse_has_survivor (q : Query) (key : Key)
    (s mid next : Store) (oldChild newChild root out : Id)
    (frame : Frame q key s mid next oldChild newChild root out)
    (returned : runCollapse MaturityBranch.Imported._branchBody next (slotAt frame.packed) =
      some (next, out)) : out ≠ 0 := by
  intro vanished
  exact single_replacement_nonempty _ _ _ frame.parent.multiple frame.sameSlot
    (collapsed_zero_slots _ _ (classified_collapse next _ out returned) vanished)

/-- A bottom-up path of a single reached same-key update. Every frame compares
the same initial store with its own post-store, and transports the selected
child from the previous post-store through any additional branch allocation. -/
inductive Path (q : Query) (key : Key) (delta : Amounts) (s : Store) :
    Nat → Id → Store → Id → Prop where
  | leaf (root : Id) (next : Store) (out : Id)
      (live : root ≠ 0) (level : (s.nodes root).level = 0)
      (same : (s.nodes root).key = key)
      (returned : update s root key delta = .returned next out)
      (result : LeafResult s root key delta next out)
      (empty : (next.nodes 0).amounts = zero)
      (oldRead : Reads q s root) (newRead : Reads q next out) :
      Path q key delta s 0 root next out
  | ancestor (depth : Nat) (oldChild : Id) (mid : Store) (newChild root : Id)
      (next : Store) (out : Id)
      (below : Path q key delta s depth oldChild mid newChild)
      (frame : Frame q key s mid next oldChild newChild root out) :
      Path q key delta s (depth + 1) root next out

theorem reached_path (q : Query) (key : Key) (delta : Amounts) (s : Store)
    (depth : Nat) (root : Id) (next : Store) (out : Id)
    (path : Path q key delta s depth root next out) :
    Point q key delta s root next out ∧
      depth ≤ (s.nodes root).level.toNat ∧ (s.nodes root).level.toNat ≤ 24 := by
  induction path with
  | leaf root next out live level same _ result empty oldRead newRead =>
    exact ⟨leaf_point q s next root out key delta live level same empty oldRead newRead result,
      Nat.zero_le _, by rw [level]; decide⟩
  | ancestor depth oldChild mid newChild root next out _ frame ih =>
    have lower := frame.childLower
    have depthBound := ih.2.1
    exact ⟨frame.lift q key delta s mid next oldChild newChild root out ih.1,
      by omega, frame.parent.bounded⟩

theorem reached_path_acc (q : Query) (key : Key) (delta : Amounts) (s : Store)
    (depth : Nat) (root : Id) (next : Store) (out : Id)
    (path : Path q key delta s depth root next out) (cutoff : Key) (acc : Amounts) :
    acc.plus (q next out cutoff) =
      (acc.plus (q s root cutoff)).plus (effect key cutoff delta) := by
  rw [(reached_path q key delta s depth root next out path).1.query, plus_assoc]

/-- Entry-list algebra for the separate insertion arm. A successful root
split must realize the old entries and one singleton in distinct slots.
Either concatenation order yields the same modular prefix and total. -/
theorem root_insert_entries (old : List Entry) (entry : Entry) (cutoff : Key) :
    sum (old ++ [entry]) = (sum old).plus entry.amounts ∧
    sum ([entry] ++ old) = (sum old).plus entry.amounts ∧
    sum (through (old ++ [entry]) cutoff) =
      (sum (through old cutoff)).plus (effect entry.deadline cutoff entry.amounts) ∧
    sum (through ([entry] ++ old) cutoff) =
      (sum (through old cutoff)).plus (effect entry.deadline cutoff entry.amounts) := by
  have single : sum (through [entry] cutoff) = effect entry.deadline cutoff entry.amounts := by
    by_cases included : entry.deadline ≤ cutoff <;> simp [through, sum, effect, included]
  refine ⟨by simp [sum_append, sum], by simp [sum, plus_comm], ?_, ?_⟩
  · rw [through, List.filter_append, sum_append]
    exact congrArg ((sum (through old cutoff)).plus) single
  · rw [through, List.filter_append, sum_append, plus_comm]
    exact congrArg ((sum (through old cutoff)).plus) single

#print axioms leaf_point
#print axioms SlotModel.bounds
#print axioms Frame.lift
#print axioms Frame.collapse_has_survivor
#print axioms reached_path
#print axioms reached_path_acc
#print axioms root_insert_entries

end MaturityPath
