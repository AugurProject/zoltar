import SameModel

namespace Inv42

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityPath
  MaturityPersistence RetainedRebuild SameModel

def pointEntries (entries : List Entry) (key : Key) : List Entry :=
  entries.filter (fun entry => decide (entry.deadline = key))

/-- The guarded reads of Solidity get, with explicit fuel exhaustion. -/
def get (s : Store) (key : Key) : Nat → Id → Option Amounts
  | 0, _ => none
  | fuel + 1, root =>
    let node := s.nodes root
    let level := node.level.toNat
    if root = 0 then some zero
    else if level = 0 then some (if node.key = key then node.amounts else zero)
    else if high node.key level ≠ high key level then some zero
    else get s key fuel (child node (radixDigit key level))

theorem get_sound {s : Store} {depth : Nat} {root : Id} {entries : List Entry}
    (model : Model s depth root entries) (empty : (s.nodes 0).amounts = zero)
    (key : Key) : get s key depth root = some (sum (pointEntries entries key)) := by
  induction model with
  | @terminal depth root entries bound stop repr =>
    by_cases absent : root = 0#48
    · rw [repr.sentinel absent]
      simp [get, absent, pointEntries, sum]
    · have leaf := stop.resolve_left absent
      rw [repr.leaf absent leaf]
      by_cases same : (s.nodes root).key = key
      · simp [get, absent, leaf, pointEntries, same, sum, plus_zero]
      · simp [get, absent, leaf, pointEntries, same, sum]
  | @branch depth root lists bound live pos levelBound multiple fits cache children ih =>
    let level := (s.nodes root).level.toNat
    let digit := radixDigit key level
    have placed (i : Fin 4) (e : Entry) (mem : e ∈ lists i) (eq : e.deadline = key) :
        high key level = high (s.nodes root).key level ∧ digit = i.val := by
      have repr := ((children i).sound empty).2.1
      have present : child (s.nodes root) i.val ≠ 0 := by
        intro absent
        rw [repr.sentinel absent] at mem
        exact List.not_mem_nil mem
      have fit := fits i present
      dsimp only [digit]
      rw [← eq]
      exact child_entry_slot s _ _ repr _ _ _ i.isLt present fit.lower fit.placement e mem
    have absent (i : Fin 4) (prevent : high key level ≠ high (s.nodes root).key level ∨ digit ≠ i.val) :
        pointEntries (lists i) key = [] := by
      apply List.filter_eq_nil_iff.mpr
      intro e mem yes
      obtain ⟨block, slot⟩ := placed i e mem (of_decide_eq_true yes)
      exact prevent.elim (fun h => h block) (fun h => h slot)
    have distributed : pointEntries (join lists) key = join (fun i => pointEntries (lists i) key) := by
      simp [pointEntries, join, List.filter_append]
    rw [distributed]
    simp only [get, ite_eq_right live, ite_eq_right (Nat.ne_of_gt pos)]
    change (if high (s.nodes root).key level ≠ high key level then some zero else
      get s key depth (child (s.nodes root) digit)) = _
    by_cases matched : high key level = high (s.nodes root).key level
    · rw [ite_eq_right (not_not_intro matched.symm)]
      have valid : digit < 4 := radixDigit_lt _ _
      rcases (show digit = 0 ∨ digit = 1 ∨ digit = 2 ∨ digit = 3 by omega) with h | h | h | h
      · rw [h]; erw [ih 0]
        simp [join, absent 1 (.inr (by omega)), absent 2 (.inr (by omega)), absent 3 (.inr (by omega))]
      · rw [h]; erw [ih 1]
        simp [join, absent 0 (.inr (by omega)), absent 2 (.inr (by omega)), absent 3 (.inr (by omega))]
      · rw [h]; erw [ih 2]
        simp [join, absent 0 (.inr (by omega)), absent 1 (.inr (by omega)), absent 3 (.inr (by omega))]
      · rw [h]; erw [ih 3]
        simp [join, absent 0 (.inr (by omega)), absent 1 (.inr (by omega)), absent 2 (.inr (by omega))]
    · simp [Ne.symm matched, join, absent _ (.inl matched), sum]

def totalUnits (s : Store) (root : Id) : Word := (s.nodes root).amounts.units

theorem total_sound {s : Store} {depth : Nat} {root : Id} {entries : List Entry}
    (model : Model s depth root entries) (empty : (s.nodes 0).amounts = zero) :
    totalUnits s root = (sum entries).units := by
  have repr := (model.sound empty).2.1
  by_cases absent : root = 0
  · rw [totalUnits, absent, empty, repr.sentinel absent, sum]
  · exact congrArg Amounts.units (repr.cached absent)

-- Public root is uint64. The guard returns the entire input word.
def add (key : Key) (delta : Amounts) (s : Store) (root : BitVec 64) :
    Option (Store × BitVec 64) :=
  if key = 0 ∨ delta = zero then some (s, root)
  else match runAdd key delta s 25 (root.setWidth 48) with
    | .returned next out => some (next, out.setWidth 64)
    | _ => none

theorem zero_key (delta : Amounts) (s : Store) (root : BitVec 64) :
    add 0 delta s root = some (s, root) := by simp [add]

theorem add_refines_public {key : Key} {delta : Amounts} {s next : Store} {root out : Id}
    (returned : runPublic key delta s root = .returned next out) :
    add key delta s (root.setWidth 64) = some (next, out.setWidth 64) := by
  have narrow : (root.setWidth 64).setWidth 48 = root := by
    rw [BitVec.setWidth_setWidth_of_le _ (by decide : 48 ≤ 64), BitVec.setWidth_eq]
  unfold runPublic at returned
  unfold add
  split
  · rename_i guard
    rw [ite_eq_left guard] at returned
    obtain ⟨rfl, rfl⟩ := Outcome.returned.inj returned
    rfl
  · rename_i active
    rw [ite_eq_right active] at returned
    rw [narrow, returned]


def contribution (key : Key) (delta : Amounts) (cutoff : Key) : Amounts :=
  if key = 0 then zero else effect key cutoff delta

theorem step {key : Key} {delta : Amounts} {s next : Store}
    {root out : Id} {before : List Entry}
    (returned : runPublic key delta s root = .returned next out)
    (empty : (s.nodes 0).amounts = zero) (model : Model s 25 root before) :
    ∃ after, Model next 25 out after ∧ Frame s next ∧
      ∀ cutoff, sum (through after cutoff) =
        (sum (through before cutoff)).plus (contribution key delta cutoff) := by
  unfold runPublic at returned
  split at returned
  · rename_i guard
    obtain ⟨rfl, rfl⟩ := Outcome.returned.inj returned
    refine ⟨before, model, .refl s, fun cutoff => ?_⟩
    rcases guard with h | h <;> simp [contribution, effect, h, plus_zero]
  · rename_i active
    have scheduled : key ≠ 0 := fun h => active (.inl h)
    obtain ⟨after, updated, _, frame, deltaAt, _⟩ :=
      runAdd_preserves returned scheduled (fun h => active (.inr h)) empty model
    exact ⟨after, updated, frame, fun cutoff => by rw [contribution, ite_eq_right scheduled]; exact deltaAt cutoff⟩


def deltaEntries (updates : List Entry) : List Entry :=
  updates.filter (fun e => decide (e.deadline ≠ 0))

private theorem prefix_append (xs ys : List Entry) (cutoff : Key) :
    sum (through (xs ++ ys) cutoff) =
      (sum (through xs cutoff)).plus (sum (through ys cutoff)) := by
  simp only [through, List.filter_append, sum_append]

private theorem contribution_cons (entry : Entry) (updates : List Entry) (cutoff : Key) :
    sum (through (deltaEntries (entry :: updates)) cutoff) =
      (sum (through (deltaEntries updates) cutoff)).plus
        (contribution entry.deadline entry.amounts cutoff) := by
  by_cases scheduled : entry.deadline = 0#48
  · simp [deltaEntries, scheduled, contribution, plus_zero]
  · by_cases included : entry.deadline ≤ cutoff
    · simp [deltaEntries, through, scheduled, included, contribution, effect, sum, plus_comm]
    · simp [deltaEntries, through, scheduled, included, contribution, effect, plus_zero]

theorem independent_residues (old delta : Amounts) :
    (old.plus delta).units.toNat = (old.units.toNat + delta.units.toNat) % 2^256 ∧
    (old.plus delta).correction.toNat =
      (old.correction.toNat + delta.correction.toNat) % 2^256 := by
  exact ⟨BitVec.toNat_add _ _, BitVec.toNat_add _ _⟩

/-- Successful sequences keep their update list in chronological order. -/
inductive Runs : List Entry → Store → Id → Store → Id → Prop where
  | start (s : Store) (root : Id) : Runs [] s root s root
  | step {entry : Entry} {updates : List Entry} {s mid next : Store}
      {root middle out : Id} :
      runPublic entry.deadline entry.amounts s root = .returned mid middle →
      Runs updates mid middle next out →
      Runs (entry :: updates) s root next out

private theorem sentinel_preserved {s next : Store} (frame : Frame s next)
    (empty : (s.nodes 0).amounts = zero) : (next.nodes 0).amounts = zero := by
  rwa [frame.rows 0 (Nat.zero_le _)]

theorem prefix_update {key cutoff : Key} {delta : Amounts} {s next : Store}
    {root out : Id} {before : List Entry}
    (returned : runPublic key delta s root = .returned next out)
    (empty : (s.nodes 0).amounts = zero) (model : Model s 25 root before) :
    pinnedPrefix next cutoff 25 out =
      some ((sum (through before cutoff)).plus (contribution key delta cutoff)) := by
  obtain ⟨_, updated, frame, answers⟩ := step returned empty model
  rw [updated.pinned (sentinel_preserved frame empty), answers]

theorem Runs.accumulates {updates : List Entry} {s next : Store} {root out : Id}
    {before : List Entry} (runs : Runs updates s root next out)
    (empty : (s.nodes 0).amounts = zero) (model : Model s 25 root before) :
    ∃ after, Model next 25 out after ∧ Frame s next ∧
      ∀ cutoff, sum (through after cutoff) =
        (sum (through (before ++ deltaEntries updates) cutoff)) := by
  induction runs generalizing before with
  | start => exact ⟨before, model, .refl _, by simp [deltaEntries]⟩
  | step returned _ ih =>
    obtain ⟨middle, midModel, first, changeAt⟩ := Inv42.step returned empty model
    obtain ⟨after, finalModel, rest, accumulated⟩ := ih (sentinel_preserved first empty) midModel
    refine ⟨after, finalModel, first.trans rest, fun cutoff => ?_⟩
    rw [accumulated]
    simp only [prefix_append]
    rw [changeAt, contribution_cons, plus_assoc, plus_comm (contribution _ _ _)]

private theorem sum_perm {left right : List Entry} (perm : left.Perm right) :
    sum left = sum right := by
  induction perm with
  | nil => rfl
  | cons _ _ ih => simp [sum, ih]
  | swap a b tail =>
    simp only [sum, ← plus_assoc]
    rw [plus_comm b.amounts a.amounts]
  | trans _ _ left right => exact left.trans right

private theorem key_order (deadline key : Key) (positive : key ≠ 0) :
    deadline ≤ key ↔ deadline ≤ BitVec.ofNat 48 (key.toNat - 1) ∨ deadline = key := by
  have bound := key.isLt
  have live : key.toNat ≠ 0 := by
    intro eq
    exact positive (BitVec.toNat_inj.mp eq)
  simp only [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (show key.toNat - 1 < 2 ^ 48 by omega)]
  rw [← BitVec.toNat_inj]
  omega

private theorem partition_prefix (entries : List Entry) (key : Key) (positive : key ≠ 0) :
    sum (through entries key) =
      (sum (through entries (BitVec.ofNat 48 (key.toNat - 1)))).plus
        (sum (pointEntries entries key)) := by
  have bound := key.isLt
  have disjoint : ¬ key ≤ BitVec.ofNat 48 (key.toNat - 1) := by
    have live : key.toNat ≠ 0 := fun h => positive (BitVec.toNat_inj.mp h)
    simp only [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (show key.toNat - 1 < 2 ^ 48 by omega)]
    omega
  induction entries with
  | nil => simp [through, pointEntries, sum, plus_zero]
  | cons entry rest ih =>
    by_cases earlier : entry.deadline ≤ BitVec.ofNat 48 (key.toNat - 1)
    · have included := (key_order _ _ positive).mpr (.inl earlier)
      have different : entry.deadline ≠ key := fun eq => disjoint (eq ▸ earlier)
      simp [through, pointEntries, earlier, included, different, sum] at *
      rw [ih, plus_assoc]
    · by_cases same : entry.deadline = key
      · simp [through, pointEntries, same, disjoint, BitVec.le_refl, sum] at ih ⊢
        rw [ih, ← plus_assoc, plus_comm entry.amounts, plus_assoc]
      · have outside : ¬ entry.deadline ≤ key := fun h => ((key_order _ _ positive).mp h).elim earlier same
        simpa [through, pointEntries, earlier, outside, same] using ih

private theorem plus_cancel_left {a b c : Amounts} (eq : a.plus b = a.plus c) : b = c := by
  cases b
  cases c
  simp only [Amounts.plus, Amounts.mk.injEq] at eq ⊢
  constructor
  · simpa [BitVec.add_comm a.units, BitVec.add_sub_cancel] using
      congrArg (fun x => x - a.units) eq.1
  · simpa [BitVec.add_comm a.correction, BitVec.add_sub_cancel] using
      congrArg (fun x => x - a.correction) eq.2

private theorem get_zero {s : Store} {root : Id} {depth : Nat} {entries : List Entry}
    (model : Model s depth root entries) (empty : (s.nodes 0).amounts = zero) :
    get s 0 depth root = some zero := by
  rw [get_sound model empty, show pointEntries entries 0 = [] from
    List.filter_eq_nil_iff.mpr (fun e mem yes => (model.sound empty).2.1.scheduled e mem (of_decide_eq_true yes))]
  rfl

private theorem same_point {left right : List Entry} {key : Key} (positive : key ≠ 0)
    (prefixes : ∀ cutoff, sum (through left cutoff) = sum (through right cutoff)) :
    sum (pointEntries left key) = sum (pointEntries right key) := by
  have eq := prefixes key
  rw [partition_prefix left key positive, partition_prefix right key positive, prefixes] at eq
  exact plus_cancel_left eq

/-- A scheduled update adds the word pair only at its deadline. -/
theorem point_update {key query : Key} {delta : Amounts} {s next : Store}
    {root out : Id} {before : List Entry}
    (returned : runPublic key delta s root = .returned next out) (positive : key ≠ 0)
    (empty : (s.nodes 0).amounts = zero) (model : Model s 25 root before) :
    get next query 25 out = some ((sum (pointEntries before query)).plus
      (if query = key then delta else zero)) := by
  obtain ⟨_, updated, frame, answers⟩ := step returned empty model
  have nextEmpty := sentinel_preserved frame empty
  by_cases live : query ≠ 0
  · rw [get_sound updated nextEmpty, same_point (right := before ++ [⟨key, delta⟩]) live]
    · by_cases same : query = key
      · simp [pointEntries, List.filter_append, sum_append, same, sum, plus_zero]
      · simp [pointEntries, List.filter_append, same, Ne.symm same, plus_zero]
    · intro cutoff
      rw [answers, prefix_append, contribution, ite_eq_right positive]
      by_cases included : key ≤ cutoff <;> simp [through, included, effect, sum, plus_zero]
  · have eq : query = 0 := Classical.byContradiction live
    rw [eq, get_zero updated nextEmpty]
    have noZero : pointEntries before 0 = [] :=
      List.filter_eq_nil_iff.mpr (fun e mem yes => (model.sound empty).2.1.scheduled e mem (of_decide_eq_true yes))
    have different : (0 : Key) ≠ key := Ne.symm positive
    rw [noZero, sum, ite_eq_right different, plus_zero]

/-- Prefix equality at all cutoffs determines every point and the units total. -/
theorem observations {s next : Store} {root out : Id} {left right : List Entry}
    (first : Model s 25 root left) (second : Model next 25 out right)
    (empty : (s.nodes 0).amounts = zero) (nextEmpty : (next.nodes 0).amounts = zero)
    (prefixes : ∀ cutoff, sum (through left cutoff) = sum (through right cutoff)) :
    (∀ key, get s key 25 root = get next key 25 out) ∧
    (∀ cutoff, pinnedPrefix s cutoff 25 root = pinnedPrefix next cutoff 25 out) ∧
    totalUnits s root = totalUnits next out := by
  refine ⟨?_, fun cutoff => by rw [first.pinned empty, second.pinned nextEmpty, prefixes], ?_⟩
  · intro key
    by_cases positive : key ≠ 0
    · rw [get_sound first empty, get_sound second nextEmpty]
      exact congrArg some (same_point positive prefixes)
    · have eq : key = 0 := Classical.byContradiction positive
      rw [eq, get_zero first empty, get_zero second nextEmpty]
  · have all (entries : List Entry) : through entries (BitVec.allOnes 48) = entries := by
      apply List.filter_eq_self.mpr
      intro e _
      have bound := e.deadline.isLt
      apply decide_eq_true
      simp only [BitVec.le_def, BitVec.toNat_allOnes]
      omega
    simpa only [total_sound first empty, total_sound second nextEmpty, all] using
      congrArg Amounts.units (prefixes (BitVec.allOnes 48))

theorem Runs.permutation {xs ys : List Entry} {s a b : Store} {root ra rb : Id}
    {before : List Entry} (left : Runs xs s root a ra) (right : Runs ys s root b rb)
    (reordered : xs.Perm ys) (model : Model s 25 root before)
    (empty : (s.nodes 0).amounts = zero) :
    (∀ key, get a key 25 ra = get b key 25 rb) ∧
    (∀ cutoff, pinnedPrefix a cutoff 25 ra = pinnedPrefix b cutoff 25 rb) ∧
    totalUnits a ra = totalUnits b rb := by
  obtain ⟨_, ma, fa, pa⟩ := left.accumulates empty model
  obtain ⟨_, mb, fb, pb⟩ := right.accumulates empty model
  apply observations ma mb (sentinel_preserved fa empty) (sentinel_preserved fb empty)
  intro cutoff
  rw [pa, pb]
  exact sum_perm (((List.Perm.refl before).append (reordered.filter _)).filter _)

private theorem add_inverse (x : Amounts) : x.plus x.negate = zero := by
  cases x
  simp [Amounts.plus, Amounts.negate, zero, BitVec.add_right_neg]

theorem Runs.inverse {key : Key} {delta : Amounts} {s next : Store} {root out : Id}
    {before : List Entry} (runs : Runs [⟨key, delta⟩, ⟨key, delta.negate⟩] s root next out)
    (model : Model s 25 root before) (empty : (s.nodes 0).amounts = zero) :
    (∀ k, get s k 25 root = get next k 25 out) ∧
    (∀ cutoff, pinnedPrefix s cutoff 25 root = pinnedPrefix next cutoff 25 out) ∧
    totalUnits s root = totalUnits next out := by
  obtain ⟨_, after, frame, answers⟩ := runs.accumulates empty model
  apply observations model after empty (sentinel_preserved frame empty)
  intro cutoff
  rw [answers]
  simp only [prefix_append]
  rw [contribution_cons, contribution_cons]
  by_cases guard : key = 0#48
  · simp [contribution, guard, deltaEntries, through, sum, plus_zero]
  · by_cases included : key ≤ cutoff
    · have zero_plus (x : Amounts) : zero.plus x = x := by rw [plus_comm, plus_zero]
      have cancel : delta.negate.plus delta = zero := by rw [plus_comm, add_inverse]
      simp [contribution, guard, effect, included, deltaEntries, through, sum, zero_plus, cancel, plus_zero]
    · simp [contribution, guard, effect, included, deltaEntries, through, sum, plus_zero]

theorem Runs.retained {updates : List Entry} {s next : Store} {root out old : Id}
    {before snapshot : List Entry} (runs : Runs updates s root next out)
    (model : Model s 25 root before) (retained : Model s 25 old snapshot)
    (empty : (s.nodes 0).amounts = zero) :
    (∀ key, get s key 25 old = get next key 25 old) ∧
    (∀ cutoff, pinnedPrefix s cutoff 25 old = pinnedPrefix next cutoff 25 old) ∧
    totalUnits s old = totalUnits next old := by
  obtain ⟨_, _, frame, _⟩ := runs.accumulates empty model
  exact observations retained (retained.preserve frame) empty (sentinel_preserved frame empty) (fun _ => rfl)

#print axioms zero_key
#print axioms add_refines_public
#print axioms independent_residues
#print axioms prefix_update
#print axioms point_update
#print axioms Runs.permutation
#print axioms Runs.inverse
#print axioms Runs.retained

end Inv42
