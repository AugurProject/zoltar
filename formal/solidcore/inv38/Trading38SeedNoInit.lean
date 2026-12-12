import Trading38SeedHistory
import Trading38ReinitPublic
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- Actual seed execution and later admitted calls cannot reopen the complete initializer. -/
theorem SeedHistory.noReinitialization {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop}
    {self recipient scale : Nat} {initial post : State} {initialAuth finalAuth : Allowances} {final : Balances}
    (history : SeedHistory A P N self recipient scale initial initialAuth post final finalAuth)
    (enough : minimum<scale) (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (lockSeen : A lock) (recipientSeen : A recipient)
    (zero : ZeroLP A initial) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (auth : AuthorizationHistory initialAuth) (wellFormed : Auth.TwinWf initial)
    (c : Context) (ctx : PublicContext c) (yes no minLiquidity receiver deadline : Nat)
    (yf : yes<R) (nf : no<R) (mf : minLiquidity<R) (df : deadline<R) :
    ∃ e,TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "initialize") c post
      [.word yes,.word no,.word minLiquidity,.word receiver,.word deadline]=some (.reverted post e) := by
  obtain ⟨_,scaleFit,lp,_,calls,_⟩ := history.preserves enough lpSep allowSep apart nonceApart
    lockSeen recipientSeen zero readback auth wellFormed
  have bounds := permanentlyLocked recipient scale enough scaleFit final finalAuth calls
  have fit : post.loadSlot 2<R := by rw [lp.issued];exact bounds.2.2.1
  have positive : 0<post.loadSlot 2 := by
    rw [lp.issued]
    exact Nat.pos_of_ne_zero bounds.2.2.2
  exact Reinit.publicDenied c ctx post yes no minLiquidity receiver deadline yf nf mf df positive fit
end Trading38
