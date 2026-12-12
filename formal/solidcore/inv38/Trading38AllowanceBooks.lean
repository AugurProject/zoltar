import Trading38PublicApprove
import Trading38Authorization
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- Readback is required only for the owner/spender pairs admitted by the trace. -/
def AllowanceBooks (P : Nat → Nat → Prop) (s : State) (a : Allowances) : Prop :=
  ∀ owner spender,P owner spender → s.loadSlot (slot owner spender)=a owner spender
structure AllowanceSeparation (P : Nat → Nat → Prop) : Prop where
  pairs : ∀ o sp x y,P o sp → P x y → Shared.norm (slot o sp)=Shared.norm (slot x y) → o=x ∧ sp=y

theorem AllowanceBooks.ofStorageEq {P : Nat → Nat → Prop} {s next : State} {a : Allowances}
    (same : next.storage=s.storage) (before : AllowanceBooks P s a) : AllowanceBooks P next a := by
  intro owner spender seen
  simpa only [State.loadSlot,same] using before owner spender seen

theorem replacedBooks (P : Nat → Nat → Prop) (s : State) (a : Allowances) (owner spender value : Nat)
    (sep : AllowanceSeparation P) (seen : P owner spender) (before : AllowanceBooks P s a) (fit : value<R) :
    AllowanceBooks P (s.storeSlot (slot owner spender) value) (Trading38.approve a owner spender value) := by
  intro query target admitted
  by_cases same : query=owner ∧ target=spender
  · obtain ⟨rfl,rfl⟩ := same
    simp only [loadAfterWrite,ite_true,Trading38.approve,true_and]
    exact Nat.mod_eq_of_lt fit
  · have apart : Shared.norm (slot owner spender)≠Shared.norm (slot query target) := by
      intro aliasEq
      have eqs := sep.pairs owner spender query target seen admitted aliasEq
      exact same ⟨eqs.1.symm,eqs.2.symm⟩
    simpa only [loadAfterWrite,apart,ite_false,Trading38.approve,same] using before query target admitted

/-- The complete successful public approval updates the represented allowance and frames LP books. -/
theorem publicApprovalBooks (s post : State) (A : Nat → Prop) (P : Nat → Nat → Prop) (b : Balances)
    (a : Allowances) (owner self spender value : Nat) (out : List Source.Value)
    (ow : owner<2^160) (sw : spender<2^160) (vf : value<R)
    (sep : AllowanceSeparation P) (seen : P owner spender) (before : AllowanceBooks P s a) (lp : Books A s b)
    (apartBalances : ∀ x,A x → Shared.norm (slot owner spender)≠Shared.norm (balanceSlot x))
    (apartCounter : Shared.norm (slot owner spender)≠Shared.norm 2)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "approve") (Transfer.callContext owner self) s [.word spender,.word value]=some (.returned post out)) :
    AllowanceBooks P post (Trading38.approve a owner spender value) ∧ Books A post b := by
  have stored := actualApproval s post owner self spender value out ow sw vf run
  exact ⟨AllowanceBooks.ofStorageEq stored (replacedBooks P s a owner spender value sep seen before vf),
    Books.ofStorageEq stored (lp.outside (slot owner spender) value apartBalances apartCounter)⟩

theorem representedLockZero (P : Nat → Nat → Prop) (s : State) (a : Allowances)
    (before : AllowanceBooks P s a) (locked : LockedAllowances a) (spender : Nat) (seen : P lock spender) :
    s.loadSlot (slot lock spender)=0 := (before lock spender seen).trans (locked spender)
end Trading38.Allowance
