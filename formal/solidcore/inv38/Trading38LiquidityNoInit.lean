import Trading38LiquidityHistory
import Trading38ReinitPublic
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- An actual combined liquidity history cannot reopen the complete current initializer. -/
theorem LiquidityHistory.noReinitialization {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : LiquidityHistory A P N self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (before : Books A initial start) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) (wellFormed : Auth.TwinWf initial)
    (c : Context) (ctx : PublicContext c) (yes no minLiquidity receiver deadline : Nat)
    (yf : yes<R) (nf : no<R) (mf : minLiquidity<R) (df : deadline<R) :
    ∃ e,TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "initialize") c post
      [.word yes,.word no,.word minLiquidity,.word receiver,.word deadline]=some (.reverted post e) := by
  obtain ⟨afterLP,_,afterCalls,_⟩ := history.preserves recipient scale enough scaleFit lpSep allowSep apart nonceApart before readback calls wellFormed
  have bounds := permanentlyLocked recipient scale enough scaleFit final finalAuth afterCalls
  have fit : post.loadSlot 2<R := by rw [afterLP.issued];exact bounds.2.2.1
  have positive : 0<post.loadSlot 2 := by
    rw [afterLP.issued]
    exact Nat.pos_of_ne_zero bounds.2.2.2
  exact Reinit.publicDenied c ctx post yes no minLiquidity receiver deadline yf nf mf df positive fit
end Trading38
