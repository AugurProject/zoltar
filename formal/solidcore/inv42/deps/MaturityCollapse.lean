import MaturityPrefix
import PinnedBranchBodies

namespace MaturityCollapse

open MaturityLeaf MaturityPrefix SolidCore.Solidity

-- Check the loop control and the nonallocating return in the cached body.
def hasCollapseArm : Stmt → Bool
  | .block [
      .varDecl [{ name := some "first", ty := some (.uint 48), location := none }] none,
      .varDecl [{ name := some "count", ty := some (.uint 256), location := none }] none,
      _, _,
      .forLoop (some (.varDecl [{ name := some "digit", ty := some (.uint 256), location := none }]
        (some (.literal (.number "0")))))
        (some (.binary .lt (.ident "digit") (.literal (.number "4"))))
        (some (.unary .preIncrement (.ident "digit")))
        (.block [
          .varDecl [{ name := some "child", ty := some (.uint 48), location := none }]
            (some (.call (.ident "_child") [.positional (.ident "children"),
              .positional (.ident "digit")])),
          .ifElse (.binary .eq (.ident "child") (.literal (.number "0"))) .continue none,
          .ifElse (.binary .eq (.ident "first") (.literal (.number "0")))
            (.expr (.assign (.ident "first") .assign (.ident "child"))) none,
          .expr (.unary .preIncrement (.ident "count")),
          .varDecl _ (some (.index (.member (.ident "self") "nodes") (.ident "child"))),
          .unchecked (.block [
            .expr (.assign (.ident "units") .addAssign (.member (.ident "node") "units")),
            .expr (.assign (.ident "correction") .addAssign (.member (.ident "node") "correction"))])]),
      .ifElse (.binary .lt (.ident "count") (.literal (.number "2")))
        (.returnValues (some (.ident "first"))) none, _, _] => true
  | _ => false

theorem importedCollapseArm : hasCollapseArm MaturityBranch.Imported._branchBody = true := rfl

theorem importedChild :
    MaturityBranch.Imported._childBody = .block [
      .returnValues (some (.call (.typeName (.uint 48)) [
        .positional (.binary .shr (.ident "path")
          (.binary .mul (.literal (.number "48")) (.ident "digit")))]))] := rfl

def liveSlots (slot : Nat → Id) : List Id :=
  ([0, 1, 2, 3].map slot).filter (· != 0)

def runCollapse (body : Stmt) (s : Store) (slot : Nat → Id) : Option (Store × Id) :=
  if hasCollapseArm body && (liveSlots slot).length < 2 then
    some (s, (liveSlots slot).headD 0#48)
  else none

def slotAt (path : MaturityLeaf.Word) (i : Nat) : Id :=
  (path >>> (48 * i)).setWidth 48

theorem slotAt_node (n : Node) (i : Nat) : slotAt n.path i = child n i :=
  (child_shift_cast n i).symm

def total (s : Store) (slot : Nat → Id) : Amounts :=
  earlier (fun i => (s.nodes (slot i)).amounts) zero 4

-- The old representative determines the high radix block. The hypothetical
-- parent uses the updated slots and their recomputed modular sum.
def parentPrefix (s : Store) (slot : Nat → Id) (rep cutoff : Key) (level : Nat)
    (acc : Amounts) (continuation : Store → Id → Key → Amounts) : Amounts :=
  if high cutoff level = high rep level then
    oneLevel (fun i => (s.nodes (slot i)).amounts)
      (fun i => continuation s (slot i) cutoff) acc (radixDigit cutoff level)
  else if rep ≤ cutoff then acc.plus (total s slot) else acc

private theorem zero_plus (a : Amounts) : zero.plus a = a := by
  rw [plus_comm, plus_zero]

private theorem earlier_zero (acc : Amounts) (n : Nat) :
    earlier (fun _ => zero) acc n = acc := by
  induction n with
  | zero => rfl
  | succ n ih => simp [earlier, ih]

private theorem earlier_single (s : Store) (slot : Nat → Id) (acc : Amounts)
    (keep digit : Nat) (empty : (s.nodes 0#48).amounts = zero)
    (other : ∀ i, i < digit → i ≠ keep → slot i = 0#48) :
    earlier (fun i => (s.nodes (slot i)).amounts) acc digit =
      acc.plus (if keep < digit then (s.nodes (slot keep)).amounts else zero) := by
  simpa only [earlier_zero, zero_plus] using
    earlier_replace (fun _ => zero) (fun i => (s.nodes (slot i)).amounts) acc
      (s.nodes (slot keep)).amounts keep digit
      (by intro i lt ne; rw [other i lt ne, empty]) (zero_plus _).symm

/-- All keys served by a slot share the parent's high block and the slot digit.
The continuation supplies its empty and full amounts when all those keys lie
strictly above the cutoff or at/below it. -/
structure SlotBounds (s : Store) (id : Id) (rep : Key) (level digit : Nat)
    (continuation : Store → Id → Key → Amounts) : Prop where
  below : ∀ cutoff, (∀ key : Key, high key level = high rep level →
    radixDigit key level = digit → cutoff < key) → continuation s id cutoff = zero
  above : ∀ cutoff, (∀ key : Key, high key level = high rep level →
    radixDigit key level = digit → key ≤ cutoff) → continuation s id cutoff = (s.nodes id).amounts

private theorem key_lt_of_high_lt (a b : Key) (level : Nat)
    (lt : high a level < high b level) : a < b := by
  apply BitVec.lt_def.mpr
  by_contra!
  exact (Nat.not_le_of_lt lt) (by
    simp only [high, Nat.shiftRight_eq_div_pow]
    exact Nat.div_le_div_right this)

private theorem before_or_after_high (rep cutoff : Key) (level : Nat)
    (mismatch : high cutoff level ≠ high rep level) :
    (rep ≤ cutoff ↔ high rep level < high cutoff level) := by
  constructor
  · intro order
    rcases Nat.lt_trichotomy (high cutoff level) (high rep level) with lt | eq | gt
    · exact False.elim ((BitVec.not_le.mpr (key_lt_of_high_lt cutoff rep level lt)) order)
    · exact False.elim (mismatch eq)
    · exact gt
  · exact fun lt => BitVec.le_of_lt (key_lt_of_high_lt rep cutoff level lt)

theorem singleton_prefix (s : Store) (slot : Nat → Id) (rep cutoff : Key)
    (level keep : Nat) (acc : Amounts) (continuation : Store → Id → Key → Amounts)
    (positive : 0 < level) (valid : keep < 4)
    (other : ∀ i, i < 4 → i ≠ keep → slot i = 0#48)
    (empty : (s.nodes 0#48).amounts = zero) (emptyPrefix : continuation s 0#48 cutoff = zero)
    (bounds : SlotBounds s (slot keep) rep level keep continuation) :
    parentPrefix s slot rep cutoff level acc continuation = acc.plus (continuation s (slot keep) cutoff) := by
  unfold parentPrefix
  split
  · rename_i matched
    let digit := radixDigit cutoff level
    have digitValid : digit < 4 := radixDigit_lt cutoff level
    change oneLevel _ _ acc digit = _
    unfold oneLevel
    dsimp only
    rw [earlier_single s slot acc keep digit empty
      (fun i lt => other i (Nat.lt_trans lt digitValid))]
    rcases Nat.lt_trichotomy digit keep with before | equal | after
    · have bounded := bounds.below cutoff (by
        intro key hi pos
        exact key_lt_of_digit_lt cutoff key level positive (matched.trans hi.symm)
          (by simpa only [pos] using before))
      rw [other digit digitValid (Nat.ne_of_lt before), emptyPrefix, bounded]
      simp [show ¬ keep < digit by omega]
    · subst keep
      simp
    · have bounded := bounds.above cutoff (by
        intro key hi pos
        exact BitVec.le_of_lt (key_lt_of_digit_lt key cutoff level positive
          (hi.trans matched.symm) (by simpa only [pos] using after)))
      rw [other digit digitValid (Ne.symm (Nat.ne_of_lt after)), emptyPrefix, bounded]
      simp [after]
  · rename_i mismatch
    have ordered := before_or_after_high rep cutoff level mismatch
    by_cases included : rep ≤ cutoff
    · have bounded := bounds.above cutoff (by
        intro key hi _
        exact BitVec.le_of_lt (key_lt_of_high_lt key cutoff level
          (hi ▸ ordered.mp included)))
      rw [ite_eq_left included, bounded]
      simp [total, earlier_single s slot zero keep 4 empty other, valid, zero_plus]
    · have beyond : high cutoff level < high rep level := by
        have := mt ordered.mpr included
        omega
      have bounded := bounds.below cutoff (by
        intro key hi _
        exact key_lt_of_high_lt cutoff key level (hi ▸ beyond))
      simp [included, bounded]

theorem empty_prefix (s : Store) (slot : Nat → Id) (rep cutoff : Key)
    (level : Nat) (acc : Amounts) (continuation : Store → Id → Key → Amounts)
    (other : ∀ i, i < 4 → slot i = 0#48)
    (empty : (s.nodes 0#48).amounts = zero) (emptyPrefix : continuation s 0#48 cutoff = zero) :
    parentPrefix s slot rep cutoff level acc continuation = acc := by
  have fold (n : Nat) (valid : n ≤ 4) (seed : Amounts) :
      earlier (fun i => (s.nodes (slot i)).amounts) seed n = seed := by
    induction n with
    | zero => rfl
    | succ n ih => simp [earlier, ih (by omega), other n (by omega), empty]
  unfold parentPrefix
  split
  · have digitValid := radixDigit_lt cutoff level
    simp [oneLevel, fold _ (Nat.le_of_lt digitValid), other _ digitValid, emptyPrefix]
  · simp [total, fold 4 (by decide)]


/-- The selected slot's full cache and inclusive continuation both carry the
point delta. Frame premises cover the other three slots, including empty ones. -/
theorem parent_prefix_delta (s next : Store) (old slots : Nat → Id)
    (rep key cutoff : Key) (level : Nat) (acc delta : Amounts)
    (continuation : Store → Id → Key → Amounts)
    (positive : 0 < level) (keyBlock : high key level = high rep level)
    (cacheFrame : ∀ i, i < 4 → i ≠ radixDigit key level →
      (next.nodes (slots i)).amounts = (s.nodes (old i)).amounts)
    (prefixFrame : ∀ i, i < 4 → i ≠ radixDigit key level →
      continuation next (slots i) cutoff = continuation s (old i) cutoff)
    (selectedCache : let i := radixDigit key level
      (next.nodes (slots i)).amounts = (s.nodes (old i)).amounts.plus delta)
    (selectedPrefix : let i := radixDigit key level
      radixDigit cutoff level = i →
        continuation next (slots i) cutoff =
          (continuation s (old i) cutoff).plus (if key ≤ cutoff then delta else zero)) :
    parentPrefix next slots rep cutoff level acc continuation =
      (parentPrefix s old rep cutoff level acc continuation).plus
        (if key ≤ cutoff then delta else zero) := by
  let changed := radixDigit key level
  let digit := radixDigit cutoff level
  have digitValid : digit < 4 := radixDigit_lt cutoff level
  unfold parentPrefix
  by_cases matched : high cutoff level = high rep level
  · rw [ite_eq_left matched, ite_eq_left matched]
    have lifted := oneLevel_replace (fun i => (s.nodes (old i)).amounts)
      (fun i => (next.nodes (slots i)).amounts)
      (fun i => continuation s (old i) cutoff) (fun i => continuation next (slots i) cutoff)
      acc delta (if key ≤ cutoff then delta else zero) changed digit
      (fun i below => cacheFrame i (Nat.lt_trans below digitValid))
      (prefixFrame digit digitValid) selectedCache
      (by intro eq; simpa only [eq] using selectedPrefix eq)
    change oneLevel _ _ acc digit = (oneLevel _ _ acc digit).plus _
    rw [lifted]
    rcases Nat.lt_trichotomy digit changed with before | equal | after
    · have lt := key_lt_of_digit_lt cutoff key level positive (matched.trans keyBlock.symm) before
      simp [before, BitVec.not_le.mpr lt]
    · simp [equal]
    · have le := BitVec.le_of_lt
        (key_lt_of_digit_lt key cutoff level positive (keyBlock.trans matched.symm) after)
      simp [show ¬ digit < changed by omega, show digit ≠ changed by omega, le]
  · rw [ite_eq_right matched, ite_eq_right matched]
    have cutoffOrder : (key ≤ cutoff) ↔ (rep ≤ cutoff) := by
      rw [before_or_after_high key cutoff level (by simpa only [keyBlock] using matched),
        before_or_after_high rep cutoff level matched, keyBlock]
    by_cases included : rep ≤ cutoff
    · have sumDelta := earlier_replace (fun i => (s.nodes (old i)).amounts)
        (fun i => (next.nodes (slots i)).amounts) zero delta changed 4 cacheFrame selectedCache
      rw [ite_eq_left (show changed < 4 from radixDigit_lt key level)] at sumDelta
      simp [included, cutoffOrder, total, sumDelta, plus_assoc]
    · simp [included, cutoffOrder]

/-- Classify the post-update slots by occupied digit, even if IDs repeat. -/
inductive Collapsed (slots : Nat → Id) : Id → Prop where
  | empty (allZero : ∀ i, i < 4 → slots i = 0#48) : Collapsed slots 0#48
  | single (i : Nat) (valid : i < 4) (live : slots i ≠ 0#48)
      (others : ∀ j, j < 4 → j ≠ i → slots j = 0#48) : Collapsed slots (slots i)

theorem classified_collapse (s : Store) (slots : Nat → Id) (out : Id)
    (returned : runCollapse MaturityBranch.Imported._branchBody s slots = some (s, out)) :
    Collapsed slots out := by
  have digitCases (i : Nat) (h : i < 4) : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 := by omega
  by_cases a : slots 0 = 0#48 <;> by_cases b : slots 1 = 0#48 <;>
    by_cases c : slots 2 = 0#48 <;> by_cases d : slots 3 = 0#48 <;>
    simp [runCollapse, importedCollapseArm, liveSlots, a, b, c, d] at returned
  · subst out
    exact .empty (by intro i lt; rcases digitCases i lt with rfl | rfl | rfl | rfl <;> assumption)
  all_goals
    subst out
    apply Collapsed.single _ (by decide)
    · assumption
    · intro i lt ne
      rcases digitCases i lt with rfl | rfl | rfl | rfl <;> first | assumption | contradiction

/-- A genuinely multi-child parent cannot become empty in one slot
replacement. The empty-prefix result still applies to an all-zero word. -/
theorem single_replacement_nonempty (old slots : Nat → Id) (changed : Nat)
    (multiple : 2 ≤ (liveSlots old).length)
    (same : ∀ i, i < 4 → i ≠ changed → slots i = old i)
    (allZero : ∀ i, i < 4 → slots i = 0#48) : False := by
  have zeroAway (i : Nat) (lt : i < 4) (ne : i ≠ changed) : old i = 0#48 :=
    (same i lt ne).symm.trans (allZero i lt)
  by_cases a : changed = 0
  · subst changed
    by_cases h : old 0 = 0#48 <;>
      simp [liveSlots, h, zeroAway 1 (by decide) (by decide),
        zeroAway 2 (by decide) (by decide), zeroAway 3 (by decide)] at multiple
  by_cases b : changed = 1
  · subst changed
    by_cases h : old 1 = 0#48 <;>
      simp [liveSlots, h, zeroAway 0 (by decide) (by decide),
        zeroAway 2 (by decide) (by decide), zeroAway 3 (by decide)] at multiple
  by_cases c : changed = 2
  · subst changed
    by_cases h : old 2 = 0#48 <;>
      simp [liveSlots, h, zeroAway 0 (by decide) (by decide),
        zeroAway 1 (by decide) (by decide), zeroAway 3 (by decide)] at multiple
  by_cases h : old 3 = 0#48 <;>
    simp [liveSlots, h, zeroAway 0 (by decide) (Ne.symm a),
      zeroAway 1 (by decide) (Ne.symm b), zeroAway 2 (by decide) (Ne.symm c)] at multiple

/-- Returned root and store, all-cutoff compression equality, and the composed
point delta. 'original' connects the replaced slots to the existing node.
A cache consistency premise connects its fallback with the four-way sum. -/
theorem collapse_prefix_point (s next : Store) (root out : Id) (packed : MaturityLeaf.Word)
    (key : Key) (delta : Amounts) (continuation : Store → Id → Key → Amounts)
    (oldLive : root ≠ 0#48) (positive : 0 < (s.nodes root).level.toNat)
    (_multiple : 2 ≤ (liveSlots (child (s.nodes root))).length)
    (original : (s.nodes root).amounts = total s (child (s.nodes root)))
    (returned : runCollapse MaturityBranch.Imported._branchBody next (slotAt packed) =
      some (next, out))
    (keyBlock : high key (s.nodes root).level.toNat =
      high (s.nodes root).key (s.nodes root).level.toNat)
    (empty : (next.nodes 0#48).amounts = zero)
    (emptyPrefix : ∀ cutoff, continuation next 0#48 cutoff = zero)
    (bounds : ∀ i, i < 4 → slotAt packed i = out → out ≠ 0#48 →
      SlotBounds next out (s.nodes root).key (s.nodes root).level.toNat i continuation)
    (sameSlot : ∀ i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
      slotAt packed i = child (s.nodes root) i)
    (cacheFrame : ∀ i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
      (next.nodes (child (s.nodes root) i)).amounts = cacheAt s root i)
    (prefixFrame : ∀ cutoff i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
      continuation next (child (s.nodes root) i) cutoff = continuation s (child (s.nodes root) i) cutoff)
    (selectedCache : let i := radixDigit key (s.nodes root).level.toNat
      (next.nodes (slotAt packed i)).amounts = (cacheAt s root i).plus delta)
    (selectedPrefix : ∀ cutoff, let i := radixDigit key (s.nodes root).level.toNat
      radixDigit cutoff (s.nodes root).level.toNat = i →
      continuation next (slotAt packed i) cutoff =
        (continuation s (child (s.nodes root) i) cutoff).plus
          (if key ≤ cutoff then delta else zero)) :
    ∀ cutoff acc,
      let rep := (s.nodes root).key
      let level := (s.nodes root).level.toNat
      let oldPrefix := if high cutoff level = high rep level then
        runBranch MaturityLeaf.Imported.prefixBody s root cutoff acc continuation
      else some (if rep ≤ cutoff then acc.plus (s.nodes root).amounts else acc)
      parentPrefix next (slotAt packed) rep cutoff level acc continuation =
        acc.plus (continuation next out cutoff) ∧
      some (acc.plus (continuation next out cutoff)) =
        oldPrefix.map (fun old => old.plus (if key ≤ cutoff then delta else zero)) := by
  intro cutoff acc
  dsimp only
  have agreed : parentPrefix next (slotAt packed) (s.nodes root).key cutoff
      (s.nodes root).level.toNat acc continuation = acc.plus (continuation next out cutoff) := by
    cases classified_collapse next (slotAt packed) out returned with
    | empty allZero =>
      rw [empty_prefix next _ _ _ _ _ _ allZero empty (emptyPrefix cutoff), emptyPrefix, plus_zero]
    | single i valid live others =>
      exact singleton_prefix next _ _ _ _ i _ _ positive valid others empty
        (emptyPrefix cutoff) (bounds i valid rfl live)
  refine ⟨agreed, ?_⟩
  have lifted := parent_prefix_delta s next (child (s.nodes root)) (slotAt packed)
    (s.nodes root).key key cutoff (s.nodes root).level.toNat acc delta continuation
    positive keyBlock
    (by intro i lt ne; rw [sameSlot i lt ne]; exact cacheFrame i lt ne)
    (by intro i lt ne; rw [sameSlot i lt ne]; exact prefixFrame cutoff i lt ne)
    selectedCache (selectedPrefix cutoff)
  rw [← agreed, lifted]
  by_cases matched : high cutoff (s.nodes root).level.toNat =
      high (s.nodes root).key (s.nodes root).level.toNat
  · simp [parentPrefix, matched, runBranch, importedBranchPrefix, oldLive,
      Nat.ne_of_gt positive]
    rfl
  · simp [parentPrefix, matched, original]

#print axioms importedCollapseArm
#print axioms importedChild
#print axioms classified_collapse
#print axioms single_replacement_nonempty
#print axioms singleton_prefix
#print axioms empty_prefix
#print axioms parent_prefix_delta
#print axioms collapse_prefix_point

end MaturityCollapse
