import MaturityPersistence
import MaturityPath

namespace MaturityRetained

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityCollapse MaturityPersistence

private theorem earlier_add (cache : Nat → Amounts) (extra acc : Amounts) (n : Nat) :
    earlier cache (extra.plus acc) n = extra.plus (earlier cache acc n) := by
  induction n with
  | zero => rfl
  | succ n ih => rw [earlier, earlier, ih, plus_assoc]

private theorem eval_extend (s : Store) (cutoff : Key) (extra : Amounts)
    {fuel larger : Nat} {id : Id} {acc value : Amounts}
    (le : fuel ≤ larger) (ok : evalPrefix s cutoff fuel id acc = some value) :
    evalPrefix s cutoff larger id (extra.plus acc) = some (extra.plus value) := by
  induction fuel generalizing larger id acc value with
  | zero => simp [evalPrefix] at ok
  | succ fuel ih =>
    cases larger with
    | zero => omega
    | succ larger =>
      by_cases endId : id = 0
      · simp [evalPrefix, endId] at ok ⊢
        rw [ok]
      by_cases stop : (s.nodes id).level.toNat = 0 ∨
          high cutoff (s.nodes id).level.toNat ≠ high (s.nodes id).key (s.nodes id).level.toNat
      · by_cases included : (s.nodes id).key ≤ cutoff
        · simp only [evalPrefix, ite_eq_right endId, ite_eq_left stop, ite_eq_left included,
            Option.some.injEq] at ok ⊢
          rw [plus_assoc, ok]
        · simp only [evalPrefix, ite_eq_right endId, ite_eq_left stop, ite_eq_right included,
            Option.some.injEq] at ok ⊢
          rw [ok]
      · simp only [evalPrefix, ite_eq_right endId, ite_eq_right stop] at ok ⊢
        rw [earlier_add]
        exact ih (by omega) ok

private theorem eval_agrees {s : Store} {cutoff : Key} {a b : Nat} {id : Id}
    {acc x y : Amounts}
    (left : evalPrefix s cutoff a id acc = some x)
    (right : evalPrefix s cutoff b id acc = some y) : x = y := by
  have step {fuel : Nat} {result : Amounts} (le : fuel ≤ max a b)
      (ok : evalPrefix s cutoff fuel id acc = some result) :
      evalPrefix s cutoff (max a b) id acc = some result := by
    simpa only [plus_comm zero, plus_zero] using eval_extend s cutoff zero le ok
  exact Option.some.inj ((step (Nat.le_max_left _ _) left).symm.trans
    (step (Nat.le_max_right _ _) right))

/-- The path query reads the pinned evaluator at a finite witness depth.
    The fallback outside the finite domain is never used by the adapter laws. -/
noncomputable def query : MaturityPath.Query := fun s id cutoff =>
  open Classical in
  if finite : ∃ depth, FiniteRoot s depth id then
    (pinnedPrefix s cutoff (Classical.choose finite) id).getD zero
  else zero

/-- At any finite witness depth the option-valued evaluator returns
    exactly the path query. In particular the fallback is unreachable. -/
theorem pinned_eq_query {s : Store} {depth : Nat} {id : Id}
    (finite : FiniteRoot s depth id) (cutoff : Key) :
    pinnedPrefix s cutoff depth id = some (query s id cutoff) := by
  have hasDepth : ∃ d, FiniteRoot s d id := ⟨depth, finite⟩
  obtain ⟨x, hx, _⟩ := ((Frame.refl s).prefix_preserved finite).2 cutoff zero
  obtain ⟨y, hy, _⟩ :=
    ((Frame.refl s).prefix_preserved (Classical.choose_spec hasDepth)).2 cutoff zero
  have eq := eval_agrees hx hy
  simp [query, dite_eq_left hasDepth, pinnedPrefix, importedMismatchArm, hx, hy, eq]

private theorem eval_eq_query {s : Store} {depth : Nat} {id : Id}
    (finite : FiniteRoot s depth id) (cutoff : Key) (acc : Amounts) :
    evalPrefix s cutoff depth id acc = some (acc.plus (query s id cutoff)) := by
  have atZero : evalPrefix s cutoff depth id zero = some (query s id cutoff) := by
    simpa only [pinnedPrefix, importedMismatchArm, ite_true] using pinned_eq_query finite cutoff
  simpa only [plus_zero] using eval_extend s cutoff acc (Nat.le_refl depth) atZero

/-- The pinned one-step arms agree with the same evaluator used for
    persistence, including the branch continuation with its incoming sum. -/
theorem reads {s : Store} {depth : Nat} {id : Id} (finite : FiniteRoot s depth id) :
    MaturityPath.Reads query s id := by
  constructor
  · intro cutoff value terminal
    cases depth with
    | zero => cases finite
    | succ depth =>
      have q := eval_eq_query finite cutoff zero
      rw [plus_comm zero, plus_zero] at q
      simp only [runTerminal, importedMismatchArm, ite_true] at terminal
      by_cases absent : id = 0
      · rw [ite_eq_left absent] at terminal
        rw [evalPrefix, ite_eq_left absent] at q
        exact Option.some.inj (q.symm.trans terminal)
      · rw [ite_eq_right absent] at terminal
        rw [evalPrefix, ite_eq_right absent] at q
        split at terminal
        · rw [ite_eq_left ‹_›] at q
          exact Option.some.inj (q.symm.trans terminal)
        · simp at terminal
  · intro cutoff value branchRead
    simp only [runBranch, importedBranchPrefix, true_and] at branchRead
    split at branchRead
    next matched =>
      obtain ⟨live, positive, block⟩ := matched
      cases finite with
      | sentinel => exact (live rfl).elim
      | leaf _ _ level => exact (positive (by rw [level]; rfl)).elim
      | @branch depth id oldLive bounded nonterminal children =>
        let digit := radixDigit cutoff (s.nodes id).level.toNat
        have sub := eval_eq_query (children digit (radixDigit_lt _ _)) cutoff
          (earlier (cacheAt s id) zero digit)
        have q := eval_eq_query (.branch oldLive bounded nonterminal children) cutoff zero
        simp only [plus_comm zero, plus_zero, evalPrefix, ite_eq_right oldLive,
          ite_eq_right (not_or.mpr ⟨positive, not_not_intro block⟩)] at q
        rw [sub] at q
        exact Option.some.inj (q.symm.trans branchRead)
    next => simp at branchRead

/-- An old finite root supplies both fields of the path stability premise. -/
theorem stable {s next : Store} {depth : Nat} {id : Id}
    (trace : AllocationTrace s next) (finite : FiniteRoot s depth id) :
    MaturityPath.Stable query s next id := by
  refine ⟨congrArg Node.amounts (trace.frame.rows id finite.bounded), ?_⟩
  intro cutoff
  obtain ⟨preserved, sameRead⟩ := trace.inclusive_prefix.2 finite
  obtain ⟨value, oldEq, newEq⟩ := sameRead cutoff
  rw [pinned_eq_query finite cutoff] at oldEq
  rw [pinned_eq_query preserved cutoff] at newEq
  exact Option.some.inj (newEq.trans oldEq.symm)

/-- Unchanged packed slots and finite old siblings provide exactly the
    sibling premise of the path lift. Slot zero is included. -/
theorem sibling_stable {s next : Store} {root : Id} {packed : Word} {changed : Nat}
    (trace : AllocationTrace s next)
    (oldRoots : ∀ i, i < 4 → i ≠ changed →
      ∃ depth, FiniteRoot s depth (child (s.nodes root) i))
    (sameSlot : ∀ i, i < 4 → i ≠ changed →
      slotAt packed i = child (s.nodes root) i) :
    (∀ i, i < 4 → i ≠ changed → MaturityPath.Stable query s next (child (s.nodes root) i)) ∧
    (∀ i, i < 4 → i ≠ changed →
      (next.nodes (slotAt packed i)).amounts = (s.nodes (child (s.nodes root) i)).amounts ∧
      ∀ cutoff, query next (slotAt packed i) cutoff = query s (child (s.nodes root) i) cutoff) := by
  have siblings i valid other := stable trace (Classical.choose_spec (oldRoots i valid other))
  exact ⟨siblings, fun i valid other => by
    rw [sameSlot i valid other]
    exact ⟨(siblings i valid other).cache, (siblings i valid other).query⟩⟩

/-- A retained parent reads the same sibling IDs through its rebuilt slots. -/
theorem retained_sibling_frame {s next : Store} {root out : Id}
    {packed : Word} {changed : Nat} (trace : AllocationTrace s next)
    (oldRoots : ∀ i, i < 4 → i ≠ changed →
      ∃ depth, FiniteRoot s depth (child (s.nodes root) i))
    (sameSlot : ∀ i, i < 4 → i ≠ changed →
      slotAt packed i = child (s.nodes root) i)
    (retainedSlots : ∀ i, i < 4 → child (next.nodes out) i = slotAt packed i)
    (cutoff : Key) : SiblingFrame s next root out changed cutoff query := by
  have siblings := (sibling_stable trace oldRoots sameSlot).1
  exact ⟨fun i valid other => (retainedSlots i valid).trans (sameSlot i valid other),
    fun i valid other => (siblings i valid other).cache,
    fun i valid other => (siblings i valid other).query cutoff⟩

#print axioms pinned_eq_query
#print axioms reads
#print axioms sibling_stable
#print axioms retained_sibling_frame

end MaturityRetained
