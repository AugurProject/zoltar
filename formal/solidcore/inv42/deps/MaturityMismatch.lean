import MaturityPrefix

namespace MaturityMismatch

open MaturityLeaf MaturityPrefix SolidCore.Solidity

/-- Recognize the branch prefix and the terminal guard that accumulates a matching node and stops. -/
def hasMismatchArm (body : Stmt) : Bool :=
  hasBranchPrefix body && hasTerminalPrefix body

theorem importedMismatchArm : hasMismatchArm Imported.prefixBody = true := rfl

theorem high_is_shift (key : Key) (level : Nat) :
    high key level = (key >>> (2 * level)).toNat :=
  (BitVec.toNat_ushiftRight _ _).symm

theorem high_top (key : Key) : high key 24 = 0 := by
  rw [high, Nat.shiftRight_eq_div_pow]
  exact Nat.div_eq_of_lt key.isLt

private theorem lt_of_high_lt (x y : Key) (level : Nat)
    (ordered : high x level < high y level) : x < y := by
  rw [high, high, Nat.shiftRight_eq_div_pow, Nat.shiftRight_eq_div_pow] at ordered
  apply BitVec.lt_def.mpr
  by_contra!
  exact (Nat.not_le_of_lt ordered) (Nat.div_le_div_right this)

/-- Mismatch places every represented deadline strictly on the representative's
side of cutoff. The inclusive equivalence is the test used by Solidity. -/
theorem mismatch_side (key representative cutoff : Key) (level : Nat)
    (shared : high key level = high representative level)
    (mismatch : high cutoff level ≠ high representative level) :
    (key < cutoff ↔ representative < cutoff) ∧
    (cutoff < key ↔ cutoff < representative) ∧
    (key ≤ cutoff ↔ representative ≤ cutoff) := by
  rcases Nat.lt_or_gt_of_ne mismatch with below | above
  · have cr := lt_of_high_lt cutoff representative level below
    have ck := lt_of_high_lt cutoff key level (by rw [shared]; exact below)
    simp [cr, ck, BitVec.not_lt.mpr (BitVec.le_of_lt cr),
      BitVec.not_lt.mpr (BitVec.le_of_lt ck), BitVec.not_le.mpr cr, BitVec.not_le.mpr ck]
  · have rc := lt_of_high_lt representative cutoff level above
    have kc := lt_of_high_lt key cutoff level (by rw [shared]; exact above)
    simp [rc, kc, BitVec.not_lt.mpr (BitVec.le_of_lt rc),
      BitVec.not_lt.mpr (BitVec.le_of_lt kc), BitVec.le_of_lt rc, BitVec.le_of_lt kc]

/-- At branch level L the slot is the digit just below the common high prefix.
Together they specify the high prefix at level L-1, including for a child
that compresses past L-1. -/
theorem parent_slot (key : Key) (level : Nat) (positive : 0 < level) :
    high key (level - 1) = high key level * 4 + radixDigit key level := by
  have shift : 2 * level = 2 * (level - 1) + 2 := by omega
  unfold high radixDigit
  rw [shift, Nat.shiftRight_add]
  rw [Nat.shiftRight_eq_div_pow (key.toNat >>> (2 * (level - 1))) 2]
  have h := Nat.mod_add_div (key.toNat >>> (2 * (level - 1))) 4
  omega

theorem inherits_high (key representative : Key) (childLevel parentLevel : Nat)
    (levels : childLevel ≤ parentLevel)
    (shared : high key childLevel = high representative childLevel) :
    high key parentLevel = high representative parentLevel := by
  have shift : 2 * parentLevel = 2 * childLevel + 2 * (parentLevel - childLevel) := by omega
  simp only [high, shift, Nat.shiftRight_add]
  rw [show key.toNat >>> (2 * childLevel) = representative.toNat >>> (2 * childLevel)
    from shared]

/-- One scheduled contribution represented by a maturity-map subtree. -/
structure Entry where
  /-- The 48-bit timestamp compared with the inclusive prefix cutoff. -/
  deadline : Key
  /-- Units and correction contributed at this deadline. -/
  amounts : Amounts

/-- Add units and correction independently modulo 2²⁵⁶ across the entries. -/
def sum : List Entry → Amounts
  | [] => zero
  | e :: tail => e.amounts.plus (sum tail)

/-- Select all contributions at or before the cutoff, retaining repeated deadlines. -/
def through (entries : List Entry) (cutoff : Key) : List Entry :=
  entries.filter (fun entry => decide (entry.deadline ≤ cutoff))

/-- Local projection of the recursive radix representation. At a positive
level the entry list comprises the child lists, and the proof uses their
common high prefix and the exact modular aggregate. -/
structure Represents (s : Store) (root : Id) (entries : List Entry) : Prop where
  /-- The null root represents an empty subtree. -/
  sentinel : root = 0 → entries = []
  /-- A live level-zero node contains just its own deadline and amounts. -/
  leaf : root ≠ 0 → (s.nodes root).level.toNat = 0 →
    entries = [⟨(s.nodes root).key, (s.nodes root).amounts⟩]
  /-- A 48-bit deadline has at most 24 two-bit radix digits. -/
  branchBound : root ≠ 0 → (s.nodes root).level.toNat ≤ 24
  /-- Every deadline below a branch shares the high digits of its representative key. -/
  inBranch : root ≠ 0 → 0 < (s.nodes root).level.toNat →
    ∀ e ∈ entries, high e.deadline (s.nodes root).level.toNat =
      high (s.nodes root).key (s.nodes root).level.toNat
  /-- Zero is reserved for unscheduled updates and never appears as a deadline in the tree. -/
  scheduled : ∀ e ∈ entries, e.deadline ≠ 0
  /-- The live root caches the componentwise modular sum of its subtree. -/
  cached : root ≠ 0 → (s.nodes root).amounts = sum entries

theorem sum_append (left right : List Entry) :
    sum (left ++ right) = (sum left).plus (sum right) := by
  induction left with
  | nil =>
    rw [List.nil_append, sum, plus_comm, plus_zero]
  | cons e tail ih =>
    simp only [List.cons_append, sum, ih, plus_assoc]

/-- A compressed child still fits its parent's radix slot. This proof uses only
its own representation, the strictly decreasing level and the child
representative's placement at the parent digit. -/
theorem child_entry_slot (s : Store) (root : Id) (entries : List Entry)
    (repr : Represents s root entries) (representative : Key)
    (level digit : Nat) (digitBound : digit < 4) (live : root ≠ 0)
    (lower : (s.nodes root).level.toNat < level)
    (slot : high (s.nodes root).key (level - 1) = high representative level * 4 + digit)
    (e : Entry) (member : e ∈ entries) :
    high e.deadline level = high representative level ∧ radixDigit e.deadline level = digit := by
  have positive : 0 < level := by omega
  have localHigh : high e.deadline (s.nodes root).level.toNat =
      high (s.nodes root).key (s.nodes root).level.toNat := by
    by_cases zeroLevel : (s.nodes root).level.toNat = 0
    · rw [repr.leaf live zeroLevel] at member
      rw [List.mem_singleton.mp member]
    · exact repr.inBranch live (by omega) e member
  have entrySlot := (inherits_high e.deadline (s.nodes root).key _
    (level - 1) (by omega) localHigh).trans slot
  rw [parent_slot _ level positive] at entrySlot
  have childDigit := radixDigit_lt e.deadline level
  omega

/-- Assemble the local representation from the four recursive child lists.
A zero slot has an empty list and a zero cache. The parent cache premise is
the componentwise unchecked fold computed by the branch builder. -/
theorem branch_represents (s : Store) (root : Id) (lists : Fin 4 → List Entry)
    (live : root ≠ 0) (positive : 0 < (s.nodes root).level.toNat)
    (bound : (s.nodes root).level.toNat ≤ 24)
    (subtree : ∀ i, Represents s (child (s.nodes root) i.val) (lists i))
    (placement : ∀ i : Fin 4, child (s.nodes root) i.val ≠ 0 →
      let n := s.nodes (child (s.nodes root) i.val)
      n.level.toNat < (s.nodes root).level.toNat ∧
        high n.key ((s.nodes root).level.toNat - 1) =
          high (s.nodes root).key (s.nodes root).level.toNat * 4 + i.val)
    (zeroSlot : (s.nodes 0).amounts = zero)
    (parentCache : (s.nodes root).amounts =
      (((cacheAt s root 0).plus (cacheAt s root 1)).plus (cacheAt s root 2)).plus
        (cacheAt s root 3)) :
    Represents s root (lists 0 ++ lists 1 ++ lists 2 ++ lists 3) := by
  have locate : ∀ e ∈ lists 0 ++ lists 1 ++ lists 2 ++ lists 3, ∃ i, e ∈ lists i := by
    intro e mem
    simp only [List.mem_append] at mem
    rcases mem with ((a | b) | c) | d
    · exact ⟨0, a⟩
    · exact ⟨1, b⟩
    · exact ⟨2, c⟩
    · exact ⟨3, d⟩
  have childCache (i : Fin 4) : cacheAt s root i.val = sum (lists i) := by
    by_cases empty : child (s.nodes root) i.val = 0
    · rw [cacheAt, empty, zeroSlot, (subtree i).sentinel empty, sum]
    · exact (subtree i).cached empty
  refine ⟨(fun h => False.elim (live h)), (fun _ h => by omega), (fun _ => bound),
    ?_, ?_, ?_⟩
  · intro _ _ e mem
    obtain ⟨i, belongs⟩ := locate e mem
    have nonempty : child (s.nodes root) i.val ≠ 0 := by
      intro empty
      rw [(subtree i).sentinel empty] at belongs
      exact List.not_mem_nil belongs
    obtain ⟨lower, slot⟩ := placement i nonempty
    exact (child_entry_slot s _ _ (subtree i) _ _ _ i.isLt nonempty lower slot e belongs).1
  · intro e mem
    obtain ⟨i, belongs⟩ := locate e mem
    exact (subtree i).scheduled e belongs
  · intro _
    rw [parentCache, sum_append, sum_append, sum_append]
    exact congrArg₂ Amounts.plus
      (congrArg₂ Amounts.plus
        (congrArg₂ Amounts.plus (childCache 0) (childCache 1)) (childCache 2)) (childCache 3)

/-- Semantic projection of the reached exit, retaining the incoming pair. -/
def runTerminal (body : Stmt) (s : Store) (root : Id) (cutoff : Key)
    (acc : Amounts) : Option Amounts :=
  let n := s.nodes root
  if hasMismatchArm body then
    if root = 0 then some acc
    else if n.level.toNat = 0 ∨ high cutoff n.level.toNat ≠ high n.key n.level.toNat then
      some (if n.key ≤ cutoff then acc.plus n.amounts else acc)
    else none
  else none

private theorem through_uniform (entries : List Entry) (representative cutoff : Key)
    (side : ∀ e ∈ entries, e.deadline ≤ cutoff ↔ representative ≤ cutoff) :
    through entries cutoff = if representative ≤ cutoff then entries else [] := by
  induction entries with
  | nil => by_cases h : representative ≤ cutoff <;> simp [through, h]
  | cons e tail ih =>
    have head := side e (by simp)
    have rest := ih (fun x mem => side x (by simp [mem]))
    by_cases h : representative ≤ cutoff
    · simpa [through, h, head.mpr h] using rest
    · have outside := BitVec.not_le.mp (fun he => h (head.mp he))
      simp [through, h] at rest ⊢
      exact ⟨outside, rest⟩

theorem mismatch_cached_pair (s : Store) (root : Id) (entries : List Entry)
    (cutoff : Key) (acc : Amounts) (repr : Represents s root entries)
    (live : root ≠ 0) (positive : 0 < (s.nodes root).level.toNat)
    (mismatch : high cutoff (s.nodes root).level.toNat ≠
      high (s.nodes root).key (s.nodes root).level.toNat) :
    through entries cutoff = (if (s.nodes root).key ≤ cutoff then entries else []) ∧
    runTerminal Imported.prefixBody s root cutoff acc =
      some (acc.plus (sum (through entries cutoff))) := by
  have selected := through_uniform entries (s.nodes root).key cutoff (fun e mem =>
    (mismatch_side e.deadline (s.nodes root).key cutoff (s.nodes root).level.toNat
      (repr.inBranch live positive e mem) mismatch).2.2)
  refine ⟨selected, ?_⟩
  rw [runTerminal, importedMismatchArm, if_pos rfl, if_neg live,
    if_pos (Or.inr mismatch), selected, repr.cached live]
  by_cases h : (s.nodes root).key ≤ cutoff <;> simp [h, sum]

theorem leaf_cached_pair (s : Store) (root : Id) (entries : List Entry)
    (cutoff : Key) (acc : Amounts) (repr : Represents s root entries)
    (live : root ≠ 0) (level : (s.nodes root).level.toNat = 0) :
    runTerminal Imported.prefixBody s root cutoff acc =
      some (acc.plus (sum (through entries cutoff))) := by
  rw [runTerminal, importedMismatchArm, if_pos rfl, if_neg live,
    if_pos (Or.inl level), repr.leaf live level]
  by_cases h : (s.nodes root).key ≤ cutoff <;> simp [h, through, sum]

theorem sentinel_cached_pair (s : Store) (entries : List Entry)
    (cutoff : Key) (acc : Amounts) (repr : Represents s 0 entries) :
    runTerminal Imported.prefixBody s 0 cutoff acc =
      some (acc.plus (sum (through entries cutoff))) := by
  simp [runTerminal, importedMismatchArm, repr.sentinel rfl, through, sum]

#print axioms importedMismatchArm
#print axioms high_is_shift
#print axioms high_top
#print axioms parent_slot
#print axioms inherits_high
#print axioms child_entry_slot
#print axioms branch_represents
#print axioms mismatch_side
#print axioms mismatch_cached_pair
#print axioms leaf_cached_pair
#print axioms sentinel_cached_pair

end MaturityMismatch
