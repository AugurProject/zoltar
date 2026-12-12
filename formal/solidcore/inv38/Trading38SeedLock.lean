import Trading38SeedHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- The actual authorization-prefix, two seed mints and later interleavings derive
    physical lock preservation from one pre-seed state, without initial Calls. -/
theorem SeedHistory.physicalLocked {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop}
    {self recipient scale : Nat} {initial post : State} {initialAuth finalAuth : Allowances} {final : Balances}
    (history : SeedHistory A P N self recipient scale initial initialAuth post final finalAuth)
    (enough : minimum<scale) (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (lockSeen : A lock) (recipientSeen : A recipient)
    (zero : ZeroLP A initial) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (auth : AuthorizationHistory initialAuth) (wellFormed : Auth.TwinWf initial) :
    (minimum≤post.loadSlot (balanceSlot lock) ∧ minimum≤post.loadSlot 2 ∧
      post.loadSlot 2<wordLimit ∧ post.loadSlot 2≠0) ∧
      (∀ spender,P lock spender → post.loadSlot (Allowance.slot lock spender)=0) ∧ Auth.TwinWf post := by
  obtain ⟨_,scaleFit,lp,allow,calls,wf⟩ := history.preserves enough lpSep allowSep apart nonceApart
    lockSeen recipientSeen zero readback auth wellFormed
  refine ⟨?_,?_,wf⟩
  · simpa only [lp.balances lock lockSeen,lp.issued] using permanentlyLocked recipient scale enough scaleFit final finalAuth calls
  · intro spender seen
    exact Allowance.representedLockZero P post finalAuth allow calls.authorizations.locked spender seen
end Trading38
