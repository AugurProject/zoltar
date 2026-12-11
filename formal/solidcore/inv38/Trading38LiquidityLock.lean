import Trading38LiquidityHistory
import Trading38ContextLockDenied
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- The physical lock and supply follow actual token-call and mint/burn interleavings. -/
theorem LiquidityHistory.physicalLocked {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : LiquidityHistory A P N self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (before : Books A initial start) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) (wellFormed : Auth.TwinWf initial) (lockSeen : A lock) :
    (minimum≤post.loadSlot (balanceSlot lock) ∧ minimum≤post.loadSlot 2 ∧
      post.loadSlot 2<wordLimit ∧ post.loadSlot 2≠0) ∧
      (∀ spender,P lock spender → post.loadSlot (Allowance.slot lock spender)=0) ∧ Auth.TwinWf post := by
  obtain ⟨afterLP,afterRead,afterCalls,afterWf⟩ := history.preserves recipient scale enough scaleFit lpSep allowSep apart nonceApart before readback calls wellFormed
  refine ⟨?_,?_,afterWf⟩
  · simpa only [afterLP.balances lock lockSeen,afterLP.issued] using permanentlyLocked recipient scale enough scaleFit final finalAuth afterCalls
  · intro spender seen
    exact Allowance.representedLockZero P post finalAuth afterRead afterCalls.authorizations.locked spender seen

/-- A positive delegated debit of the lock reverts after the combined liquidity history. -/
theorem LiquidityHistory.noPositiveLockDebit {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : LiquidityHistory A P N self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (before : Books A initial start) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) (wellFormed : Auth.TwinWf initial)
    (c : Context) (ctx : PublicContext c) (dst value : Nat) (seen : P lock c.sender) (vf : value<R) (positive : 0<value) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") c post
      [.word lock,.word dst,.word value]=some (.reverted post Allowance.lowAllowance) := by
  obtain ⟨_,afterRead,afterCalls,_⟩ := history.preserves recipient scale enough scaleFit lpSep allowSep apart nonceApart before readback calls wellFormed
  have zero := Allowance.representedLockZero P post finalAuth afterRead afterCalls.authorizations.locked c.sender seen
  exact Allowance.publicLockDebitDeniedAt c ctx post dst value vf positive zero
end Trading38
