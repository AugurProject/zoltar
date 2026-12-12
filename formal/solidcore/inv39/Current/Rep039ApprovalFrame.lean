import Rep039PublicApprove
import Rep039DelegatedBooks
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Allowance
open Inv39

/-- The current complete public call writes precisely its allowance key. -/
theorem approvalReadback (s post : State) (sender self spender amount : Nat) (out : List Source.Value)
    (ow : sender<2^160) (sw : spender<2^160) (fit : amount<R)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "approve")
      (Rep039.Burn.callContext sender self) s [.word spender,.word amount]=some (.returned post out)) :
    out=[.word 1] ∧ post.loadSlot (slot sender spender)=amount ∧
      ∀ other,Shared.norm (slot sender spender)≠Shared.norm other → post.loadSlot other=s.loadSlot other := by
  obtain ⟨returned,stored⟩ := actualApproval s post sender self spender amount out ow sw fit actual
  refine ⟨returned,?_,?_⟩
  · simpa only [State.loadSlot,stored] using loadChanged s (slot sender spender) amount fit
  · intro other distinct
    simpa only [State.loadSlot,stored] using loadUnchanged s (slot sender spender) amount other distinct

/-- Finite key separation frames the entire physical balance ledger and both supply counters. -/
theorem approvalBooks (s post : State) (A : Nat → Prop) (b : Balances) (sender self spender amount : Nat)
    (out : List Source.Value) (ow : sender<2^160) (sw : spender<2^160) (fit : amount<R)
    (separate : Separate A sender spender) (book : Books A s b)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "approve")
      (Rep039.Burn.callContext sender self) s [.word spender,.word amount]=some (.returned post out)) :
    Books A post b ∧ post.loadSlot theoretical.slot=s.loadSlot theoretical.slot ∧
      post.loadSlot circulating.slot=s.loadSlot circulating.slot := by
  obtain ⟨_,stored⟩ := actualApproval s post sender self spender amount out ow sw fit actual
  have after : Books A (s.storeSlot (slot sender spender) amount) b :=
    ⟨writeOutsideBalances _ _ _ _ _ _ book.balances separate.balances,
      (loadUnchanged _ _ _ _ separate.issued).trans book.issued⟩
  refine ⟨after.ofStorageEq stored,?_,?_⟩
  · simpa only [State.loadSlot,stored] using loadUnchanged s (slot sender spender) amount theoretical.slot separate.ceiling
  · simpa only [State.loadSlot,stored] using loadUnchanged s (slot sender spender) amount circulating.slot separate.issued
end Rep039.Allowance
