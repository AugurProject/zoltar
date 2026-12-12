import SplitModel
import MaturityParentPlacement

namespace SameModel

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityCollapse MaturityPath
  MaturityCombined MaturityPersistence MaturitySplit MaturityParentReturn RetainedRebuild
open MaturityParentPlacement (Fits ValidChild DeadlinePoint)

private theorem mem_join (lists : Fin 4 → List Entry) (e : Entry) :
    e ∈ join lists ↔ ∃ i, e ∈ lists i := by
  simp only [join, List.mem_append]
  constructor
  · rintro (((h | h) | h) | h)
    · exact ⟨0, h⟩
    · exact ⟨1, h⟩
    · exact ⟨2, h⟩
    · exact ⟨3, h⟩
  · rintro ⟨i, h⟩
    have cases : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 := by
      have valid := i.isLt
      have digits : i.val = 0 ∨ i.val = 1 ∨ i.val = 2 ∨ i.val = 3 := by omega
      rcases digits with h | h | h | h
      · exact .inl (Fin.ext h)
      · exact .inr (.inl (Fin.ext h))
      · exact .inr (.inr (.inl (Fin.ext h)))
      · exact .inr (.inr (.inr (Fin.ext h)))
    rcases cases with rfl | rfl | rfl | rfl <;> tauto

private theorem two_slots (slots : Nat → Id) (many : 2 ≤ (liveSlots slots).length) :
    ∃ i j : Fin 4, i.val ≠ j.val ∧ slots i.val ≠ 0 ∧ slots j.val ≠ 0 := by
  by_cases a : slots 0 = 0#48 <;> by_cases b : slots 1 = 0#48 <;>
    by_cases c : slots 2 = 0#48 <;> by_cases d : slots 3 = 0#48 <;>
    simp [liveSlots, a, b, c, d] at many <;>
    first
    | refine ⟨0, 1, by decide, ?_, ?_⟩ <;> assumption
    | refine ⟨0, 2, by decide, ?_, ?_⟩ <;> assumption
    | refine ⟨0, 3, by decide, ?_, ?_⟩ <;> assumption
    | refine ⟨1, 2, by decide, ?_, ?_⟩ <;> assumption
    | refine ⟨1, 3, by decide, ?_, ?_⟩ <;> assumption
    | refine ⟨2, 3, by decide, ?_, ?_⟩ <;> assumption

private theorem model_nonempty {s : Store} {depth : Nat} {id : Id} {entries : List Entry}
    (model : Model s depth id entries) : id ≠ 0 → entries ≠ [] := by
  induction model with
  | terminal _ stop repr =>
    intro live
    rw [repr.leaf live (stop.resolve_left live)]
    simp
  | @branch depth id lists _ _ _ _ many _ _ _ ih =>
    intro _ nil
    obtain ⟨i, _, _, live, _⟩ := two_slots _ many
    obtain ⟨e, mem⟩ := List.exists_mem_of_ne_nil _ (ih i live)
    have := (mem_join lists e).mpr ⟨i, mem⟩
    simp [nil] at this

theorem validChild {s : Store} {depth : Nat} {id : Id} {entries : List Entry}
    (model : Model s depth id entries) (empty : (s.nodes 0).amounts = zero) :
    ValidChild s id entries := by
  refine ⟨(model.sound empty).2.1, model_nonempty model, ?_⟩
  · intro live pos
    cases model with
    | terminal _ stop _ => have := stop.resolve_left live; omega
    | @branch depth id lists _ _ _ _ many fits _ children =>
      obtain ⟨i, j, distinct, hi, hj⟩ := two_slots _ many
      have witness (i : Fin 4) (hi : child (s.nodes id) i.val ≠ 0) :
          ∃ e ∈ join lists, radixDigit e.deadline (s.nodes id).level.toNat = i.val := by
        have sub := (children i).sound empty
        obtain ⟨e, mem⟩ := List.exists_mem_of_ne_nil _ (model_nonempty (children i) hi)
        have fit := fits i hi
        exact ⟨e, (mem_join lists e).mpr ⟨i, mem⟩,
          (child_entry_slot s _ _ sub.2.1 _ _ _ i.isLt hi fit.lower fit.placement e mem).2⟩
      obtain ⟨a, ha, da⟩ := witness i hi
      obtain ⟨b, hb, db⟩ := witness j hj
      exact ⟨a, ha, b, hb, by rwa [da, db]⟩

/-- Successful decoded helper trace, with the selected input taken directly
    from the branch row. The cases carry guards and actual helper returns. -/
inductive Decoded (key : Key) (delta : Amounts) (s : Store) : Id → Store → Id → Prop where
  | empty {next out} :
      leaf s key delta = .returned next out → Decoded key delta s 0 next out
  | sameKey {root next out} :
      update s root key delta = .returned next out → Decoded key delta s root next out
  | split {root mid next fresh out} :
      root ≠ 0 →
      ((s.nodes root).key ^^^ key).toNat >>> (2 * (s.nodes root).level.toNat) ≠ 0 →
      leaf s key delta = .returned mid fresh →
      branch mid (BitVec.ofNat 256 (splitLevel (s.nodes root).key key))
        (splitChildren root fresh (s.nodes root).key key) = .returned next out →
      Decoded key delta s root next out
  | descend {root mid next updated out} :
      root ≠ 0 →
      0 < (s.nodes root).level.toNat →
      high key (s.nodes root).level.toNat = high (s.nodes root).key (s.nodes root).level.toNat →
      Decoded key delta s (child (s.nodes root) (radixDigit key (s.nodes root).level.toNat))
        mid updated →
      reachedBranch mid (s.nodes root).path (s.nodes root).level.toNat key updated =
        .returned next out →
      Decoded key delta s root next out

private theorem joined_point {key : Key} {before after : Fin 4 → List Entry}
    (points : ∀ i, DeadlinePoint key (before i) (after i)) :
    DeadlinePoint key (join before) (join after) := by
  intro d other
  constructor
  · rintro ⟨e, mem, eq⟩
    obtain ⟨i, hi⟩ := (mem_join before e).mp mem
    obtain ⟨e', mem', eq'⟩ := (points i d other).mp ⟨e, hi, eq⟩
    exact ⟨e', (mem_join after e').mpr ⟨i, mem'⟩, eq'⟩
  · rintro ⟨e, mem, eq⟩
    obtain ⟨i, hi⟩ := (mem_join after e).mp mem
    obtain ⟨e', mem', eq'⟩ := (points i d other).mpr ⟨e, hi, eq⟩
    exact ⟨e', (mem_join before e').mpr ⟨i, mem'⟩, eq'⟩

private theorem join_survivor (lists : Fin 4 → List Entry) (i : Fin 4)
    (others : ∀ j, j ≠ i → lists j = []) : join lists = lists i := by
  have valid := i.isLt
  have digits : i.val = 0 ∨ i.val = 1 ∨ i.val = 2 ∨ i.val = 3 := by omega
  rcases digits with h | h | h | h
  · rw [show i = 0 from Fin.ext h]
    simp [join, others 1 (by intro eq; have := congrArg Fin.val eq; omega),
      others 2 (by intro eq; have := congrArg Fin.val eq; omega),
      others 3 (by intro eq; have := congrArg Fin.val eq; omega)]
  · rw [show i = 1 from Fin.ext h]
    simp [join, others 0 (by intro eq; have := congrArg Fin.val eq; omega),
      others 2 (by intro eq; have := congrArg Fin.val eq; omega),
      others 3 (by intro eq; have := congrArg Fin.val eq; omega)]
  · rw [show i = 2 from Fin.ext h]
    simp [join, others 0 (by intro eq; have := congrArg Fin.val eq; omega),
      others 1 (by intro eq; have := congrArg Fin.val eq; omega),
      others 3 (by intro eq; have := congrArg Fin.val eq; omega)]
  · rw [show i = 3 from Fin.ext h]
    simp [join, others 0 (by intro eq; have := congrArg Fin.val eq; omega),
      others 1 (by intro eq; have := congrArg Fin.val eq; omega),
      others 2 (by intro eq; have := congrArg Fin.val eq; omega)]

private theorem empty_model {s : Store} (depth : Nat) : Model s (depth + 1) 0 [] :=
  .terminal (Nat.zero_le _) (.inl rfl) ⟨fun _ => rfl, by simp, by simp, by simp, by simp, by simp⟩

private theorem leaf_model {s next : Store} {key : Key} {amount : Amounts} {out : Id}
    (depth : Nat) (scheduled : key ≠ 0) (returned : leaf s key amount = .returned next out) :
    Model next (depth + 1) out (if amount = zero then [] else [⟨key, amount⟩]) := by
  by_cases zeroAmount : amount = zero
  · simp [leaf, zeroAmount] at returned
    obtain ⟨rfl, rfl⟩ := returned
    simpa only [ite_eq_left zeroAmount] using! empty_model (s := s) depth
  · rw [ite_eq_right zeroAmount]
    exact (SplitModel.allocated_leaf scheduled zeroAmount returned).2.2 depth

private theorem update_decodes {s next : Store} {root out : Id}
    {key : Key} {delta : Amounts} (returned : update s root key delta = .returned next out) :
    root ≠ 0 ∧ (s.nodes root).level.toNat = 0 ∧ (s.nodes root).key = key ∧
      leaf s key ((s.nodes root).amounts.plus delta) = .returned next out := by
  simp only [update, runReached, importedSameKeyArm, importedLeafBody, Bool.and_self,
    ite_true] at returned
  split at returned
  · rename_i guard
    exact ⟨guard.1, congrArg BitVec.toNat guard.2.1, guard.2.2, returned⟩
  · contradiction

private theorem only_key {key : Key} {xs ys : List Entry}
    (x : ∀ e ∈ xs, e.deadline = key) (y : ∀ e ∈ ys, e.deadline = key) :
    DeadlinePoint key xs ys := by
  intro d different
  constructor
  · rintro ⟨e, mem, eq⟩
    exact (different (eq.symm.trans (x e mem))).elim
  · rintro ⟨e, mem, eq⟩
    exact (different (eq.symm.trans (y e mem))).elim

private theorem leaf_only (key : Key) (amount : Amounts) :
    ∀ (e : Entry), e ∈ (if amount = zero then [] else [⟨key, amount⟩]) → e.deadline = key := by
  intro e mem
  split at mem
  · exact (List.not_mem_nil mem).elim
  · rw [List.mem_singleton.mp mem]

private theorem split_point {key : Key} {delta : Amounts} {entries : List Entry}
    (rep : Key)
    (distinct : radixDigit rep (splitLevel rep key) ≠ radixDigit key (splitLevel rep key)) :
    DeadlinePoint key entries (join (SplitModel.splitEntries rep key delta entries)) := by
  rw [SplitModel.join_splitEntries _ _ _ _ distinct]
  intro d different
  split
  · simp only [List.mem_append, List.mem_singleton]
    constructor
    · rintro ⟨e, mem, eq⟩
      exact ⟨e, .inl mem, eq⟩
    · rintro ⟨e, mem | rfl, eq⟩
      · exact ⟨e, mem, eq⟩
      · exact (different eq.symm).elim
  · simp [different.symm]

def EntryDelta (key : Key) (delta : Amounts) (before after : List Entry) : Prop :=
  ∀ cutoff, sum (through after cutoff) =
    (sum (through before cutoff)).plus (effect key cutoff delta)

private theorem sum_join_through (lists : Fin 4 → List Entry) (cutoff : Key) :
    sum (through (join lists) cutoff) =
      earlier (fun i => sum (through (lists (Fin.ofNat 4 i)) cutoff)) zero 4 := by
  simp [join, through, List.filter_append, sum_append, earlier, plus_comm zero, plus_zero, plus_assoc]
  rfl

private theorem join_delta {key : Key} {delta : Amounts} {old lists : Fin 4 → List Entry}
    (index : Fin 4) (selected : EntryDelta key delta (old index) (lists index))
    (other : ∀ i, i ≠ index → lists i = old i) :
    EntryDelta key delta (join old) (join lists) := by
  intro cutoff
  rw [sum_join_through, sum_join_through]
  have atFin (i : Nat) (valid : i < 4) : (Fin.ofNat 4 i).val = i :=
    Nat.mod_eq_of_lt valid
  refine (earlier_replace (fun i => sum (through (old (Fin.ofNat 4 i)) cutoff))
    _ zero (effect key cutoff delta) index.val 4 ?_ ?_).trans ?_
  · intro i valid ne
    rw [other _ (fun eq => ne ((atFin i valid).symm.trans (congrArg Fin.val eq)))]
  · have eq : Fin.ofNat 4 index.val = index := Fin.ext (atFin _ index.isLt)
    simpa only [eq] using selected cutoff
  · rw [ite_eq_left index.isLt]

private theorem singleton_delta (key : Key) (old delta : Amounts) :
    EntryDelta key delta [⟨key, old⟩]
      (if old.plus delta = zero then [] else [⟨key, old.plus delta⟩]) := by
  intro cutoff
  by_cases hit : key ≤ cutoff <;> by_cases vanish : old.plus delta = zero <;>
    simp [through, sum, effect, hit, vanish]

private theorem append_delta (key : Key) (delta : Amounts) (entries : List Entry)
    (left : Bool) :
    EntryDelta key delta entries
      (if left then ⟨key, delta⟩ :: entries else entries ++ [⟨key, delta⟩]) := by
  intro cutoff
  cases left <;> by_cases hit : key ≤ cutoff <;>
    simp [through, List.filter_append, sum_append, sum, effect, hit]
  exact plus_comm _ _

private theorem parent_model {s mid next : Store} {root updated out : Id}
    {key : Key} {delta : Amounts} {depth : Nat} {freshEntries : List Entry} (old : Fin 4 → List Entry)
    (parent : Branch MaturityRetained.query s root)
    (fits : ∀ i : Fin 4, child (s.nodes root) i.val ≠ 0 →
      Fits s (child (s.nodes root) i.val) (s.nodes root).key (s.nodes root).level.toNat i.val)
    (children : ∀ i : Fin 4, Model s depth (child (s.nodes root) i.val) (old i))
    (keyBlock : high key (s.nodes root).level.toNat = high (s.nodes root).key (s.nodes root).level.toNat)
    (oldRows : MaturityPersistence.Frame s mid)
    (empty : (s.nodes 0).amounts = zero)
    (selected : Model mid depth updated freshEntries)
    (point : DeadlinePoint key (old ⟨radixDigit key (s.nodes root).level.toNat, radixDigit_lt _ _⟩) freshEntries)
    (changeAt : EntryDelta key delta (old ⟨radixDigit key (s.nodes root).level.toNat, radixDigit_lt _ _⟩) freshEntries)
    (returned : reachedBranch mid (s.nodes root).path (s.nodes root).level.toNat key updated =
      .returned next out) :
    ∃ entries, Model next (depth + 1) out entries ∧ DeadlinePoint key (join old) entries ∧
      EntryDelta key delta (join old) entries := by
  let level := (s.nodes root).level.toNat
  let digit := radixDigit key level
  let index : Fin 4 := ⟨digit, radixDigit_lt _ _⟩
  let packed := replaceSlot (s.nodes root).path digit updated
  let lists : Fin 4 → List Entry := fun i => if i = index then freshEntries else old i
  have midEmpty : (mid.nodes 0).amounts = zero := by rwa [oldRows.rows 0 (Nat.zero_le _)]
  have decoded := returned
  simp only [reachedBranch, MaturityReplacement.branch_receives_exact_word] at decoded
  have midRows := branch_frame decoded
  have oldSelected := ((children index).sound empty).2.1
  have newChild := validChild selected midEmpty
  have oldFits (i : Nat) (valid : i < 4) := fits ⟨i, valid⟩
  have placement := (MaturityParentPlacement.parent_placement_from_return
    parent keyBlock oldFits oldSelected newChild point oldRows
    (fun i valid _ => (children ⟨i, valid⟩).bounded) selected.bounded midEmpty returned).2
  have placedModels (i : Fin 4) : Model next depth (slotAt packed i.val) (lists i) := by
    rw [MaturityReplacement.packed_slots _ _ _ _ index.isLt i.isLt]
    by_cases atIndex : i = index
    · have eq : i.val = digit := congrArg Fin.val atIndex
      rw [ite_eq_left eq]
      simpa only [lists, ite_eq_left atIndex] using selected.preserve midRows
    · have ne : i.val ≠ digit := fun eq => atIndex (Fin.ext eq)
      rw [ite_eq_right ne, slotAt_node]
      simpa only [lists, ite_eq_right atIndex] using (children i).preserve (oldRows.trans midRows)
  have joined : DeadlinePoint key (join old) (join lists) := by
    apply joined_point
    intro i
    by_cases eq : i = index
    · subst i
      simpa only [lists, ite_eq_left rfl] using point
    · simp [lists, eq, DeadlinePoint]
  have changeJoined : EntryDelta key delta (join old) (join lists) := by
    apply join_delta index
    · simpa only [lists, ite_eq_left rfl] using changeAt
    · intro i ne
      simp [lists, ne]
  refine ⟨join lists, ?_, joined, changeJoined⟩
  cases placement with
  | collapsed _ i valid _ slot _ _ others _ _ _ =>
    let survivor : Fin 4 := ⟨i, valid⟩
    have nil (j : Fin 4) (ne : j ≠ survivor) : lists j = [] :=
      ((placedModels j).sound (by rwa [midRows.rows 0 (Nat.zero_le _)])).2.1.sentinel
        (others j.val j.isLt (fun eq => ne (Fin.ext eq)))
    rw [join_survivor lists survivor nil]
    apply Model.extend _ (Nat.le_succ depth)
    have m := placedModels survivor
    rwa [show slotAt packed survivor.val = out from slot] at m
  | retained _ multiple _ _ _ _ _ =>
    have eq : lists index = freshEntries := by simp [lists]
    exact (allocated_from_return lists parent oldRows midEmpty returned multiple keyBlock
      oldFits oldSelected newChild point eq selected
      (fun i ne => by
        simpa [lists, show i ≠ index from fun eq => ne (congrArg Fin.val eq)] using children i)).2.1

/-- One successful decoded update preserves the recursive model and changes
    deadline membership only at the updated key. The induction hypothesis is
    applied to the actual selected child, before either kind of parent return. -/
theorem Decoded.preserves {key : Key} {delta : Amounts} {s next : Store} {root out : Id}
    (run : Decoded key delta s root next out) (scheduled : key ≠ 0) (nonzero : delta ≠ zero)
    (empty : (s.nodes 0).amounts = zero) {depth : Nat} {before : List Entry}
    (model : Model s depth root before) :
    ∃ after, Model next 25 out after ∧ DeadlinePoint key before after ∧
      MaturityPersistence.Frame s next ∧ EntryDelta key delta before after := by
  induction run generalizing depth before with
  | empty returned =>
    have nil := (model.sound empty).2.1.sentinel rfl
    refine ⟨[⟨key, delta⟩], (SplitModel.allocated_leaf scheduled nonzero returned).2.2 24,
      ?_, leaf_frame returned, ?_⟩
    · rw [nil]
      exact only_key (by simp) (by simp)
    · rw [nil]
      intro cutoff
      by_cases hit : key ≤ cutoff <;> simp [through, sum, effect, hit, plus_comm zero]
  | @sameKey root next out returned =>
    obtain ⟨live, level, same, leafReturn⟩ := update_decodes returned
    let amount := (s.nodes root).amounts.plus delta
    refine ⟨if amount = zero then [] else [⟨key, amount⟩],
      leaf_model 24 scheduled leafReturn, ?_, leaf_frame leafReturn, ?_⟩
    · apply only_key _ (leaf_only key amount)
      rw [(model.sound empty).2.1.leaf live level, same]
      simp
    · rw [(model.sound empty).2.1.leaf live level, same]
      exact singleton_delta key _ delta
  | @split root mid next fresh out live mismatch leafReturn branchReturn =>
    cases depth with
    | zero => cases model
    | succ depth =>
      let rep := (s.nodes root).key
      have result := SplitModel.from_returns model live empty scheduled nonzero mismatch leafReturn branchReturn
      have distinct := (split_geometry rep key _ mismatch).2.2.2.1
      refine ⟨join (SplitModel.splitEntries rep key delta before), result.2.2.2.2.1,
        split_point rep distinct, (leaf_frame leafReturn).trans (branch_frame branchReturn), ?_⟩
      rw [SplitModel.join_splitEntries _ _ _ _ distinct]
      split
      · exact append_delta key delta before false
      · exact append_delta key delta before true
  | @descend root mid next updated out live pos block _ returned ih =>
    cases model with
    | terminal _ stop _ =>
      have := stop.resolve_left live
      omega
    | @branch depth root lists bound live pos maxLevel multiple fits cache children =>
      let slot : Fin 4 := ⟨radixDigit key (s.nodes root).level.toNat, radixDigit_lt _ _⟩
      obtain ⟨fresh, childModel, point, childFrame, changeAt⟩ := ih (children slot)
      have parent : Branch MaturityRetained.query s root :=
        ⟨live, pos, maxLevel, multiple, cache, MaturityRetained.reads
          ((Model.branch bound live pos maxLevel multiple fits cache children).sound empty).1⟩
      let common := max depth 25
      obtain ⟨after, rebuilt, point, changeJoined⟩ := parent_model lists parent fits
        (fun i => (children i).extend (Nat.le_max_left _ _)) block childFrame empty
        (childModel.extend (Nat.le_max_right _ _)) point changeAt returned
      have decoded := returned
      simp only [reachedBranch, MaturityReplacement.branch_receives_exact_word] at decoded
      have frame := childFrame.trans (branch_frame decoded)
      have nextEmpty : (next.nodes 0).amounts = zero := by rwa [frame.rows 0 (Nat.zero_le _)]
      refine ⟨after, SplitModel.at_depth rebuilt (by decide) ?_, point, frame, changeJoined⟩
      intro outLive
      have := (rebuilt.sound nextEmpty).2.1.branchBound outLive
      omega

#print axioms Decoded.preserves

private def continueWith (result : Outcome) (k : Store → Id → Outcome) : Outcome :=
  match result with
  | .returned s id => k s id
  | .lastIdOverflow => .lastIdOverflow
  | .outsideReachedArm => .outsideReachedArm

/-- Fuelled composition of the decoded helper calls in the order of _add. -/
def runAdd (key : Key) (delta : Amounts) (s : Store) : Nat → Id → Outcome
  | 0, _ => .outsideReachedArm
  | fuel + 1, root =>
    let n := s.nodes root
    let level := n.level.toNat
    if root = 0 then leaf s key delta
    else if (n.key ^^^ key).toNat >>> (2 * level) ≠ 0 then
      continueWith (leaf s key delta) fun mid fresh =>
        branch mid (BitVec.ofNat 256 (splitLevel n.key key)) (splitChildren root fresh n.key key)
    else if level = 0 then update s root key delta
    else continueWith (runAdd key delta s fuel (child n (radixDigit key level))) fun mid updated =>
      reachedBranch mid n.path level key updated

private theorem matched_high (a b : Key) (level : Nat)
    (matched : (a ^^^ b).toNat >>> (2 * level) = 0) : high b level = high a level := by
  rw [BitVec.toNat_xor, Nat.shiftRight_xor_distrib, Nat.xor_eq_zero_iff] at matched
  exact matched.symm

theorem decoded_of_runAdd {key : Key} {delta : Amounts} {s next : Store}
    {fuel : Nat} {root out : Id}
    (returned : runAdd key delta s fuel root = .returned next out) :
    Decoded key delta s root next out := by
  induction fuel generalizing root next out with
  | zero => contradiction
  | succ fuel ih =>
    simp only [runAdd] at returned
    split at returned
    · rename_i absent
      subst root
      exact .empty returned
    · rename_i live
      split at returned
      · rename_i mismatch
        cases leafReturn : leaf s key delta with
        | returned mid fresh =>
          rw [leafReturn] at returned
          exact .split live mismatch leafReturn returned
        | lastIdOverflow => simp [leafReturn, continueWith] at returned
        | outsideReachedArm => simp [leafReturn, continueWith] at returned
      · rename_i matched
        split at returned
        · exact .sameKey returned
        · rename_i pos
          have block : high key (s.nodes root).level.toNat =
              high (s.nodes root).key (s.nodes root).level.toNat :=
            matched_high _ _ _ (Classical.not_not.mp matched)
          cases recReturn : runAdd key delta s fuel
            (child (s.nodes root) (radixDigit key (s.nodes root).level.toNat)) with
          | returned mid updated =>
            rw [recReturn] at returned
            exact .descend live (Nat.pos_of_ne_zero pos) block (ih recReturn) returned
          | lastIdOverflow => simp [recReturn, continueWith] at returned
          | outsideReachedArm => simp [recReturn, continueWith] at returned

theorem runAdd_preserves {key : Key} {delta : Amounts} {s next : Store}
    {fuel depth : Nat} {root out : Id} {before : List Entry}
    (returned : runAdd key delta s fuel root = .returned next out)
    (scheduled : key ≠ 0) (nonzero : delta ≠ zero)
    (empty : (s.nodes 0).amounts = zero) (model : Model s depth root before) :
    ∃ after, Model next 25 out after ∧ DeadlinePoint key before after ∧
      MaturityPersistence.Frame s next ∧
      EntryDelta key delta before after ∧
      ∀ cutoff, pinnedPrefix next cutoff 25 out = some (sum (through after cutoff)) := by
  obtain ⟨after, rebuilt, point, frame, changeAt⟩ :=
    (decoded_of_runAdd returned).preserves scheduled nonzero empty model
  have nextEmpty : (next.nodes 0).amounts = zero := by rwa [frame.rows 0 (Nat.zero_le _)]
  exact ⟨after, rebuilt, point, frame, changeAt, rebuilt.pinned nextEmpty⟩

#print axioms runAdd_preserves

theorem runAdd_pinned_delta {key cutoff : Key} {delta : Amounts} {s next : Store}
    {fuel depth : Nat} {root out : Id} {before : List Entry}
    (returned : runAdd key delta s fuel root = .returned next out)
    (scheduled : key ≠ 0) (nonzero : delta ≠ zero)
    (empty : (s.nodes 0).amounts = zero) (model : Model s depth root before) :
    pinnedPrefix next cutoff 25 out =
      some ((sum (through before cutoff)).plus (effect key cutoff delta)) := by
  obtain ⟨_, _, _, _, changeAt, pinned⟩ :=
    runAdd_preserves returned scheduled nonzero empty model
  rw [pinned cutoff, changeAt cutoff]

/-- The guarded entry point keeps the allocation frontier and root unchanged
    for zero keys and all-zero deltas. -/
def runPublic (key : Key) (delta : Amounts) (s : Store) (root : Id) : Outcome :=
  if key = 0 ∨ delta = zero then .returned s root else runAdd key delta s 25 root

theorem runPublic_preserves {key : Key} {delta : Amounts} {s next : Store}
    {root out : Id} {before : List Entry}
    (returned : runPublic key delta s root = .returned next out)
    (empty : (s.nodes 0).amounts = zero) (model : Model s 25 root before) :
    ∃ after, Model next 25 out after ∧ DeadlinePoint key before after ∧
      MaturityPersistence.Frame s next := by
  unfold runPublic at returned
  split at returned
  · obtain ⟨rfl, rfl⟩ := Outcome.returned.inj returned
    exact ⟨before, model, (fun _ _ => Iff.rfl), .refl s⟩
  · rename_i active
    obtain ⟨after, rebuilt, point, frame, _⟩ := (decoded_of_runAdd returned).preserves
      (fun h => active (.inl h)) (fun h => active (.inr h)) empty model
    exact ⟨after, rebuilt, point, frame⟩

inductive Runs : Store → Id → Store → Id → Prop where
  | start (s : Store) (root : Id) : Runs s root s root
  | step {s mid next : Store} {root previous out : Id} {key : Key} {delta : Amounts} :
      Runs s root mid previous →
      runPublic key delta mid previous = .returned next out →
      Runs s root next out

theorem Runs.preserves {s next : Store} {root out : Id} {before : List Entry}
    (runs : Runs s root next out) (empty : (s.nodes 0).amounts = zero)
    (model : Model s 25 root before) :
    ∃ after, Model next 25 out after ∧ MaturityPersistence.Frame s next := by
  induction runs with
  | start => exact ⟨before, model, .refl s⟩
  | step _ returned ih =>
    obtain ⟨_, midModel, oldFrame⟩ := ih model
    have midEmpty := congrArg Node.amounts (oldFrame.rows 0 (Nat.zero_le _))
    rw [empty] at midEmpty
    obtain ⟨after, finalModel, _, frame⟩ := runPublic_preserves returned midEmpty midModel
    exact ⟨after, finalModel, oldFrame.trans frame⟩

theorem Runs.from_initial {next : Store} {out : Id}
    (runs : Runs MaturityInitial.initialStore MaturityInitial.initialRoot next out) :
    ∃ entries, Model next 25 out entries ∧
      ∀ cutoff, pinnedPrefix next cutoff 25 out = some (sum (through entries cutoff)) := by
  have empty : (MaturityInitial.initialStore.nodes 0).amounts = zero := rfl
  obtain ⟨entries, model, frame⟩ := runs.preserves empty (SplitModel.initial_model 24)
  have nextEmpty : (next.nodes 0).amounts = zero := by rwa [frame.rows 0 (Nat.zero_le _)]
  exact ⟨entries, model, model.pinned nextEmpty⟩

#print axioms Runs.from_initial

end SameModel
