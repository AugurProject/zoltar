import Trading38TransferBooks
import Trading38DelegatedHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- Arbitrary successful interleavings of ordinary approvals, transfers and delegated transfers. -/
inductive PublicHistory (A : Nat → Prop) (P : Nat → Nat → Prop) (self : Nat) :
    State → Balances → Allowances → State → Balances → Allowances → Prop where
  | refl (s : State) (b : Balances) (a : Allowances) : PublicHistory A P self s b a s b a
  | delegated {initial s post : State} {start b next : Balances} {initialAuth a finalAuth : Allowances}
      (history : PublicHistory A P self initial start initialAuth s b a)
      (segment : DelegatedHistory A P self s b a post next finalAuth) :
      PublicHistory A P self initial start initialAuth post next finalAuth
  | transfer {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : PublicHistory A P self initial start initialAuth s b a)
      (src dst value : Nat) (out : List Source.Value)
      (xw : src<2^160) (yw : dst<2^160) (vf : value<R)
      (ordinary : src≠lock) (X : A src) (Y : A dst)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") (Transfer.callContext src self) s [.word dst,.word value]=some (.returned post out)) :
      PublicHistory A P self initial start initialAuth post (move src dst value b) a

theorem PublicHistory.preserves {A : Nat → Prop} {P : Nat → Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : PublicHistory A P self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Separate A owner spender)
    (before : Books A initial start) (readback : AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) :
    Books A post final ∧ AllowanceBooks P post finalAuth ∧ Calls recipient scale final finalAuth := by
  induction history with
  | refl => exact ⟨before,readback,calls⟩
  | delegated history segment ih =>
    obtain ⟨lp,allow,prior⟩ := ih before readback calls
    exact segment.preserves recipient scale enough scaleFit lpSep allowSep apart lp allow prior
  | transfer history src dst value out xw yw vf ordinary X Y run ih =>
    obtain ⟨lp,allow,prior⟩ := ih before readback calls
    have bounded : total _<R := (permanentlyLocked recipient scale enough scaleFit _ _ prior).2.2.1
    obtain ⟨sn,dn,canPay,lpAfter,allowAfter⟩ := Transfer.publicTransferBooks _ _ A P _ _ src dst value self out
      xw yw vf X Y lpSep lp allow bounded apart run
    exact ⟨lpAfter,allowAfter,.transfer prior src dst value sn dn ordinary canPay⟩
end Trading38.Allowance
