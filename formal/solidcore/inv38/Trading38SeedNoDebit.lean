import Trading38SeedHistory
import Trading38ContextLockDenied
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- Actual seeded history derives the zero allowance that rejects a positive public lock debit. -/
theorem SeedHistory.noPositiveLockDebit {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop}
    {self recipient scale : Nat} {initial post : State} {initialAuth finalAuth : Allowances} {final : Balances}
    (history : SeedHistory A P N self recipient scale initial initialAuth post final finalAuth)
    (enough : minimum<scale) (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (lockSeen : A lock) (recipientSeen : A recipient)
    (zero : ZeroLP A initial) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (auth : AuthorizationHistory initialAuth) (wellFormed : Auth.TwinWf initial)
    (c : Context) (ctx : PublicContext c) (dst value : Nat) (seen : P lock c.sender)
    (vf : value<R) (positive : 0<value) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") c post
      [.word lock,.word dst,.word value]=some (.reverted post Allowance.lowAllowance) := by
  obtain ⟨_,_,_,allow,calls,_⟩ := history.preserves enough lpSep allowSep apart nonceApart
    lockSeen recipientSeen zero readback auth wellFormed
  have zero := Allowance.representedLockZero P post finalAuth allow calls.authorizations.locked c.sender seen
  exact Allowance.publicLockDebitDeniedAt c ctx post dst value vf positive zero
end Trading38
