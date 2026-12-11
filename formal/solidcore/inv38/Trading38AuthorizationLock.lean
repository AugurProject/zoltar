import Trading38AuthorizationCalls
import Trading38DelegateAllowanceDenied
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Auth
open Inv39
/-- Actual ordinary approval/permit histories retain LP books and zero lock-owned allowances. -/
theorem AuthorizationCalls.locked {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Allowances}
    (history : AuthorizationCalls P N self initial start post final) (A : Nat → Prop) (b : Balances)
    (allowSep : Trading38.Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Trading38.Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → NonceSeparation A P owner)
    (lp : Books A initial b) (readback : Trading38.Allowance.AllowanceBooks P initial start)
    (auth : AuthorizationHistory start) (wellFormed : TwinWf initial) (lockSeen : A lock) :
    post.loadSlot (balanceSlot lock)=initial.loadSlot (balanceSlot lock) ∧
      post.loadSlot 2=initial.loadSlot 2 ∧
      (∀ spender,P lock spender → post.loadSlot (Trading38.Allowance.slot lock spender)=0) ∧ TwinWf post := by
  obtain ⟨afterLP,afterRead,afterAuth,afterWf⟩ := history.preserves A b allowSep apart nonceApart lp readback auth wellFormed
  refine ⟨(afterLP.balances lock lockSeen).trans (lp.balances lock lockSeen).symm,
    afterLP.issued.trans lp.issued.symm,?_,afterWf⟩
  intro spender seen
  exact Trading38.Allowance.representedLockZero P post final afterRead afterAuth.locked spender seen

/-- The positive lock debit rejects after any such actual authorization history. -/
theorem AuthorizationCalls.noPositiveLockDebit {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Allowances}
    (history : AuthorizationCalls P N self initial start post final) (A : Nat → Prop) (b : Balances)
    (allowSep : Trading38.Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Trading38.Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → NonceSeparation A P owner)
    (lp : Books A initial b) (readback : Trading38.Allowance.AllowanceBooks P initial start)
    (auth : AuthorizationHistory start) (wellFormed : TwinWf initial)
    (caller dst value : Nat) (seen : P lock caller) (vf : value<R) (positive : 0<value) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") (Transfer.callContext caller self) post
      [.word lock,.word dst,.word value]=some (.reverted post Trading38.Allowance.lowAllowance) := by
  obtain ⟨_,afterRead,afterAuth,_⟩ := history.preserves A b allowSep apart nonceApart lp readback auth wellFormed
  have zero := Trading38.Allowance.representedLockZero P post final afterRead afterAuth.locked caller seen
  exact Trading38.Allowance.publicLockDebitDenied post caller dst value self vf positive zero
end Trading38.Auth
