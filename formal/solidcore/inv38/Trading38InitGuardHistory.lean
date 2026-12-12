import Trading38InitGuard
import Trading38InitPrefix
import Trading38ContextLock
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- The current supply guard rejects the supply derived from an actual token history.
    Equality of the guard-entry supply is explicit; this is not a full initializer-call theorem. -/
theorem ContextHistory.rejectsInitializerGuard {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : ContextHistory A P N self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (before : Books A initial start) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) (wellFormed : Auth.TwinWf initial)
    (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=pairModel.core.context.storageFields)
    (sameSupply : r.state.loadSlot 2=post.loadSlot 2) :
    ∃ q,Stmt.eval (n+7) pairModel.core.table c r Initializer.initializedGuard.value=
      pure (.reverted q (.error "Already initialized")) := by
  obtain ⟨afterLP,_,afterCalls,_⟩ := history.preserves recipient scale enough scaleFit lpSep allowSep apart nonceApart before readback calls wellFormed
  have bounds := permanentlyLocked recipient scale enough scaleFit final finalAuth afterCalls
  have fit : post.loadSlot 2<R := by rw [afterLP.issued];exact bounds.2.2.1
  have positive : 0<post.loadSlot 2 := by
    rw [afterLP.issued]
    exact Nat.pos_of_ne_zero bounds.2.2.2
  exact Initializer.initializedRejects n c r (post.loadSlot 2) positive fit sameSupply fields
end Trading38
