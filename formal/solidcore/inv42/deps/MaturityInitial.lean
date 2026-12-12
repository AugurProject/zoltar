import MaturityCombined
import MaturityPersistence

/-!
The base case for the decoded maturity map at 348eed4c77.
Fresh Solidity storage supplies a zero allocation frontier and default-zero
mapping rows. The caller starts with the empty root ID. This module works at
the same decoded execution boundary as MaturityCombined.
-/

namespace MaturityInitial

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityPath MaturitySplit MaturityPersistence

def initialStore : Store := ⟨0, fun _ => ⟨0, zero⟩⟩

def initialRoot : Id := 0

/-- 24 radix levels and one terminal read suffice for the base-case query.
The read laws below certify its behavior at the sentinel and level-zero nodes. -/
def query : Query := fun s root cutoff => (pinnedPrefix s cutoff 25 root).getD zero

private theorem zero_left (a : Amounts) : zero.plus a = a := by
  rw [plus_comm, plus_zero]

theorem sentinel_prefix (s : Store) (cutoff : Key) (fuel : Nat) :
    pinnedPrefix s cutoff (fuel + 1) 0 = some zero := by
  simp [pinnedPrefix, importedMismatchArm, evalPrefix]

theorem terminal_reads (s : Store) (root : Id)
    (terminal : root = 0 ∨ (s.nodes root).level = 0) : Reads query s root := by
  rcases terminal with rfl | level
  · constructor
    · intro cutoff value read
      simpa [query, sentinel_prefix, runTerminal, importedMismatchArm] using! read
    · intro cutoff value read
      simp [runBranch] at read
  · have levelNat : (s.nodes root).level.toNat = 0 := by rw [level]; rfl
    constructor
    · intro cutoff value read
      simpa [query, pinnedPrefix, evalPrefix, runTerminal, importedMismatchArm, levelNat]
        using congrArg (fun result : Option Amounts => result.getD zero) read
    · intro cutoff value read
      simp [runBranch, levelNat] at read

theorem initial_facts :
    initialStore.lastId = 0 ∧
    (initialStore.nodes initialRoot).amounts = zero ∧
    (initialStore.nodes initialRoot).level = 0 ∧
    (∀ fuel, FiniteRoot initialStore (fuel + 1) initialRoot) ∧
    Represents initialStore initialRoot [] ∧ Reads query initialStore initialRoot ∧
    (∀ cutoff, query initialStore initialRoot cutoff = inclusive [] cutoff) := by
  refine ⟨rfl, rfl, rfl, FiniteRoot.sentinel, ?_, terminal_reads _ _ (.inl rfl), ?_⟩
  · exact ⟨fun _ => rfl, fun live => False.elim (live rfl),
      fun live => False.elim (live rfl), fun live => False.elim (live rfl),
      by simp, fun live => False.elim (live rfl)⟩
  · intro cutoff
    change (pinnedPrefix initialStore cutoff (24 + 1) 0).getD zero = zero
    rw [sentinel_prefix]
    rfl

theorem initial_leaf_return (key : Key) (delta : Amounts) (nonzero : delta ≠ zero) :
    leaf initialStore key delta = .returned (allocate initialStore key delta) 1 := by
  have room : initialStore.lastId ≠ 281474976710655#48 := by decide
  simp only [leaf, ite_eq_right nonzero, ite_eq_right room]
  rfl

structure FirstInsertion (key : Key) (delta : Amounts) (next : Store) (out : Id) : Prop where
  root : out = 1
  frontier : next.lastId = out
  row : next.nodes out = packLeaf key delta
  sentinel : next.nodes 0 = initialStore.nodes 0
  finite : ∀ fuel, FiniteRoot next (fuel + 1) out
  finiteSentinel : ∀ fuel, FiniteRoot next (fuel + 1) 0
  represents : Represents next out [⟨key, delta⟩]
  cache : (next.nodes out).amounts = delta
  prefixRead : ∀ cutoff fuel, pinnedPrefix next cutoff (fuel + 1) out =
    some (inclusive [⟨key, delta⟩] cutoff)
  sentinelReads : Reads query next 0
  reads : Reads query next out
  reached : MaturityCombined.Reached query key delta initialStore 0 initialRoot next out

theorem FirstInsertion.query_eq {key : Key} {delta : Amounts} {next : Store} {out : Id}
    (inserted : FirstInsertion key delta next out) (cutoff : Key) :
    query next out cutoff = inclusive [⟨key, delta⟩] cutoff := by
  change (pinnedPrefix next cutoff (24 + 1) out).getD zero = _
  rw [inserted.prefixRead cutoff 24]
  rfl

theorem FirstInsertion.sentinel_cache {key : Key} {delta : Amounts} {next : Store} {out : Id}
    (inserted : FirstInsertion key delta next out) :
    (next.nodes 0).amounts = zero := by
  rw [inserted.sentinel]
  rfl

/-- Invert the decoded leaf return to recover the allocated row and construct
the exact witness consumed by the empty arm of the combined update. -/
theorem first_insertion {key : Key} {delta : Amounts} {next : Store} {out : Id}
    (scheduled : key ≠ 0) (nonzero : delta ≠ zero)
    (returned : leaf initialStore key delta = .returned next out) :
    FirstInsertion key delta next out := by
  have written := (initial_leaf_return key delta nonzero).symm.trans returned
  obtain ⟨rfl, rfl⟩ := Outcome.returned.inj written
  have live : 1#48 ≠ 0#48 := by decide
  have row : (allocate initialStore key delta).nodes 1 = packLeaf key delta := by
    rfl
  have level : ((allocate initialStore key delta).nodes 1).level = 0#8 := by
    exact (congrArg Node.level row).trans (packLeaf_level key delta)
  have bounded : (1 : Id) ≤ (allocate initialStore key delta).lastId := by
    exact BitVec.le_refl _
  have read := terminal_reads (allocate initialStore key delta) 1 (.inr level)
  refine ⟨rfl, rfl, row, (leaf_frame returned).rows 0 (BitVec.le_refl _),
    fun _ => .leaf live bounded level, FiniteRoot.sentinel, ?_, by rw [row, packLeaf_amounts],
    ?_, terminal_reads _ _ (.inl rfl), read, ?_⟩
  · refine ⟨fun empty => False.elim (live empty), ?_, ?_, ?_, ?_, ?_⟩
    · intros
      rw [row, packLeaf_key, packLeaf_amounts]
    · intro _
      rw [level]
      decide
    · intro _ positive
      rw [level] at positive
      exact False.elim (Nat.not_lt_zero 0 positive)
    · intro e member
      rcases List.mem_singleton.mp member with rfl
      exact scheduled
    · intro _
      rw [row, packLeaf_amounts]
      simp [sum]
  · intro cutoff fuel
    simp only [pinnedPrefix, importedMismatchArm, ite_true, evalPrefix,
      ite_eq_right (show (1 : Id) ≠ 0 from live), row, packLeaf_level, packLeaf_key,
      packLeaf_amounts, BitVec.toNat_zero, true_or, zero_left]
    by_cases included : key ≤ cutoff <;> simp [inclusive, through, sum, included]
  · exact .empty _ _ returned rfl rfl (terminal_reads _ _ (.inl rfl)) read

theorem first_combined_update {key : Key} {delta : Amounts} {next : Store} {out : Id}
    (scheduled : key ≠ 0) (nonzero : delta ≠ zero)
    (returned : leaf initialStore key delta = .returned next out) :
    Point query key delta initialStore initialRoot next out ∧
      ∀ (cutoff : Key) (acc : Amounts), acc.plus (query next out cutoff) =
        (acc.plus (query initialStore initialRoot cutoff)).plus (effect key cutoff delta) := by
  have update := MaturityCombined.inclusive_update query key delta initialStore 0 initialRoot
    next out nonzero (first_insertion scheduled nonzero returned).reached
  exact ⟨update.1, update.2.2.2⟩

#print axioms initial_facts
#print axioms first_insertion
#print axioms first_combined_update

end MaturityInitial
