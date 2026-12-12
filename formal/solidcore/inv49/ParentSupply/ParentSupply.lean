import Admission
import ParentSupplySource

namespace Inv49.ParentSupply
open GenesisFunding
open Inv64.CanonicalRescue (TokenState maxWord)
open CanonicalFunding (approve)

-- These reads come from contracts separate from either configured child token.
-- Legacy ERC20 storage is read in its delegator's context.
structure Ancestry where
  forkEnd : Nat
  parentSupply : Nat
  legacySupply : Nat
  legacyOne : Nat
  legacyZero : Nat

structure AtBlock extends Ancestry where
  timestamp : Nat

def parentGross (a : Ancestry) : Option Nat := do
  let sum := a.parentSupply + a.legacySupply
  if maxWord < sum ∨ sum < a.legacyOne ∨ sum - a.legacyOne < a.legacyZero then none
  else some (sum - a.legacyOne - a.legacyZero)

theorem parent_read (a : Ancestry) (n : Nat) :
    parentGross a = some n ↔
      a.parentSupply + a.legacySupply ≤ maxWord ∧
      a.legacyOne + a.legacyZero ≤ a.parentSupply + a.legacySupply ∧
      n = a.parentSupply + a.legacySupply - a.legacyOne - a.legacyZero := by
  unfold parentGross
  dsimp only
  split <;> simp_all <;> omega

def gross (a : AtBlock) (supply : Nat) : Option Nat :=
  if a.forkEnd ≤ a.timestamp then some supply
  else (parentGross a.toAncestry).map fun parent => (supply + parent) % (maxWord + 1)

theorem clock_arms (a : AtBlock) (selected : Nat) :
    (a.forkEnd ≤ a.timestamp → gross a selected = some selected) ∧
    (a.timestamp < a.forkEnd → ∀ parent, parentGross a.toAncestry = some parent →
      gross a selected = some ((selected + parent) % (maxWord + 1))) := by
  constructor
  · intro ended
    simp [gross, ended]
  · intro earlier parent read
    simp [gross, Nat.not_le.mpr earlier, read]

structure World where
  selected : TokenState
  ancestry : AtBlock

def World.read (w : World) := gross w.ancestry w.selected.totalSupply

-- The only successful storage writes in transferFrom and approve are to
-- selected-token balances and allowances. The registered Augur logger emits
-- events after reading its registry and calling the universe's token getter.
def transfer (w : World) (op sender to n : Nat) : Option World :=
  (externalTransfer w.selected op sender to n).map fun t => {w with selected := t}

def approval (w : World) (owner op n : Nat) : Option World :=
  if owner = 0 ∨ op = 0 then none
  else some {w with selected := approve w.selected owner op n}

private theorem selected_supply (run : externalTransfer s op sender to n = some t) :
    t.totalSupply = s.totalSupply := by
  simp only [externalTransfer] at run
  split at run
  · contradiction
  split at run
  · contradiction
  obtain rfl := Option.some.inj run
  rfl

theorem transfer_frame (done : transfer w op sender to n = some z) :
    z.ancestry = w.ancestry ∧ z.selected.totalSupply = w.selected.totalSupply ∧ z.read = w.read := by
  unfold transfer at done
  cases h : externalTransfer w.selected op sender to n with
  | none => simp [h] at done
  | some t =>
    simp [h] at done
    subst z
    have same := selected_supply h
    exact ⟨rfl, same, congrArg (gross w.ancestry) same⟩

theorem approval_frame (done : approval w owner op n = some z) :
    z.ancestry = w.ancestry ∧ z.selected.totalSupply = w.selected.totalSupply ∧ z.read = w.read := by
  unfold approval at done
  split at done
  · contradiction
  obtain rfl := Option.some.inj done
  exact ⟨rfl, rfl, rfl⟩

/-- All three getter checkpoints, with the funding call skipped at zero due. -/
theorem funding_reads (w funded approved : World) (op sender to due owner zoltar threshold : Nat)
    (fund : if due = 0 then funded = w else transfer w op sender to due = some funded)
    (auth : approval funded owner zoltar threshold = some approved) :
    funded.read = w.read ∧ approved.read = w.read := by
  have f : funded.read = w.read := by
    split at fund
    · rw [fund]
    · exact (transfer_frame fund).2.2
  exact ⟨f, (approval_frame auth).2.2.trans f⟩

def behavior (a : AtBlock) : TokenBehavior where
  preserveMaximum := false
  reads := fun s n => gross a s.totalSupply = some n
  moves := afterParentFork.moves
  approves := afterParentFork.approves
  readUnique := fun old next => Option.some.inj (next.symm.trans old)
  stableMove := by
    intro s t op sender to n x y run old next
    rw [selected_supply run] at next
    exact Option.some.inj (next.symm.trans old)
  stableApprove := by
    rintro s t owner op n x y ⟨_, _, rfl⟩ old next
    exact Option.some.inj (next.symm.trans old)
  moveEffect := external_movement
  approveEffect := fun ⟨_, _, eq⟩ => eq

inductive Profile where | yes | no

def Profile.token : Profile → Nat
  | .yes => SourcePins.yes
  | .no => SourcePins.no

/-- One successful installed genesis wrapper execution, at any block time.
    The existing committed predicates supply the actual successful reads,
    approvals and transfers, including their word bounds and logger success. -/
theorem admission (p : Profile) (a : Ancestry) {d i tr outside reporter resealed final}
    (binding : i.genesisToken = p.token)
    (run : Admission.GenesisRun (behavior ⟨a, i.time⟩) d i tr outside reporter resealed final) :
    i.registryZero = p.token ∧ nativeThreshold i tr = reporterThreshold i tr ∧
      Admission.genesisProperty i tr final := by
  obtain ⟨_, _, _, _, reporterRead, nativeRead, _⟩ := successful run.admission
  exact ⟨run.admission.installed.trans binding, nativeRead.trans reporterRead.symm, Admission.genesis run⟩

end Inv49.ParentSupply

#print axioms Inv49.ParentSupply.parent_read
#print axioms Inv49.ParentSupply.clock_arms
#print axioms Inv49.ParentSupply.transfer_frame
#print axioms Inv49.ParentSupply.approval_frame
#print axioms Inv49.ParentSupply.funding_reads
#print axioms Inv49.ParentSupply.admission
