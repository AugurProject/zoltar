import Trading38ReinitBody
import Trading38DenyEntry
import Trading38ContextHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Reinit
/-- The complete current initializer entrypoint rejects a positive bounded supply.
    Reentrancy and deadline branches are evaluated; no foreign-call premise is used. -/
theorem publicDenied (c : Context) (ctx : PublicContext c) (s : State)
    (yes no minimum recipient deadline : Nat)
    (yf : yes<R) (nf : no<R) (mf : minimum<R) (df : deadline<R)
    (positive : 0<s.loadSlot 2) (fit : s.loadSlot 2<R) :
    ∃ e,TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "initialize") c s
      [.word yes,.word no,.word minimum,.word recipient,.word deadline]=some (.reverted s e) := by
  let f := Initializer.initializer
  let r := CheckedWordCall.initial c s
  obtain ⟨rest,sourceBody⟩ := Initializer.sourcePrefix
  obtain ⟨q,e,fail⟩ := programRejected 49985 c r rest yes no minimum recipient deadline (s.loadSlot 2)
    yf nf mf df positive fit rfl ctx.fields (flagLayout ctx)
  have exactBody : SolidCore.Solidity.Source.Stmt.eval 50000 pairModel.core.table c (start r yes no minimum recipient deadline) f.body=
      pure (.reverted q e) := by
    rw [sourceBody,programExact]
    exact fail
  exact ⟨e.untagFixedBytes,Transfer.denied s c f "initialize" _ _ 50000 found
    (initialFrame yes no minimum recipient deadline) (ctx.accepts f) q e exactBody⟩
end Trading38.Reinit
namespace Trading38
open Inv39
/-- An actual context-general token history cannot reopen the complete current initializer. -/
theorem ContextHistory.noReinitialization {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : ContextHistory A P N self initial start initialAuth post final finalAuth)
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
