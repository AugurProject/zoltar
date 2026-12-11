import Trading38PublicDelegateWf
import Trading38PublicApproveWf
import Trading38PublicPermitWf
import Trading38TransferBooks
import Trading38DelegateBooks
import Trading38PermitBooks
import Trading38Calls
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- Actual successful token calls, with initial readbacks and well-formedness supplied only once. -/
inductive TokenHistory (A : Nat → Prop) (P : Nat → Nat → Prop) (N : Nat → Prop) (self : Nat) :
    State → Balances → Allowances → State → Balances → Allowances → Prop where
  | refl (s : State) (b : Balances) (a : Allowances) : TokenHistory A P N self s b a s b a
  | approve {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : TokenHistory A P N self initial start initialAuth s b a)
      (owner spender value : Nat) (out : List Source.Value)
      (ow : owner<2^160) (sw : spender<2^160) (vf : value<R) (ordinary : owner≠lock) (seen : P owner spender)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "approve") (Transfer.callContext owner self) s [.word spender,.word value]=some (.returned post out)) :
      TokenHistory A P N self initial start initialAuth post b (Trading38.approve a owner spender value)
  | transfer {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : TokenHistory A P N self initial start initialAuth s b a)
      (src dst value : Nat) (out : List Source.Value)
      (xw : src<2^160) (yw : dst<2^160) (vf : value<R) (ordinary : src≠lock) (X : A src) (Y : A dst)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") (Transfer.callContext src self) s [.word dst,.word value]=some (.returned post out)) :
      TokenHistory A P N self initial start initialAuth post (move src dst value b) a
  | transferFrom {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : TokenHistory A P N self initial start initialAuth s b a)
      (src dst caller value : Nat) (out : List Source.Value)
      (xw : src<2^160) (yw : dst<2^160) (cw : caller<2^160) (vf : value<R) (X : A src) (Y : A dst) (seen : P src caller)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") (Transfer.callContext caller self) s [.word src,.word dst,.word value]=some (.returned post out)) :
      TokenHistory A P N self initial start initialAuth post (move src dst value b) (Trading38.spend a src caller value)
  | permit {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : TokenHistory A P N self initial start initialAuth s b a)
      (owner spender value deadline vv rr ss caller : Nat) (out : List Source.Value)
      (ow : owner<2^160) (sw : spender<2^160) (vf : value<R) (df : deadline<R) (byte : vv<256)
      (ordinary : owner≠lock) (seen : P owner spender) (nonceSeen : N owner)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "permit") (Transfer.callContext caller self) s
        (Auth.permitArgs owner spender value deadline vv rr ss)=some (.returned post out)) :
      TokenHistory A P N self initial start initialAuth post b (Trading38.approve a owner spender value)

theorem TokenHistory.preserves {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : TokenHistory A P N self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (before : Books A initial start) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) (wellFormed : Auth.TwinWf initial) :
    Books A post final ∧ Allowance.AllowanceBooks P post finalAuth ∧ Calls recipient scale final finalAuth ∧ Auth.TwinWf post := by
  induction history with
  | refl => exact ⟨before,readback,calls,wellFormed⟩
  | approve history owner spender value out ow sw vf ordinary seen run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have written := Allowance.publicApprovalBooks _ _ A P _ _ owner self spender value out ow sw vf allowSep seen allow lp
      (apart owner spender seen).balances (apart owner spender seen).issued run
    have afterWf := Allowance.actualApprovalWf _ _ owner self spender value out ow sw vf wf.1 wf.2 run
    exact ⟨written.2,written.1,.approve prior owner spender value ordinary vf,afterWf⟩
  | transfer history src dst value out xw yw vf ordinary X Y run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have bounded : total _<R := (permanentlyLocked recipient scale enough scaleFit _ _ prior).2.2.1
    obtain ⟨sn,dn,canPay,lpAfter,allowAfter⟩ := Transfer.publicTransferBooks _ _ A P _ _ src dst value self out xw yw vf X Y lpSep lp allow bounded apart run
    have afterWf := Transfer.actualTransferWf _ _ A _ src dst value self out xw yw vf X Y lpSep lp bounded wf run
    exact ⟨lpAfter,allowAfter,.transfer prior src dst value sn dn ordinary canPay,afterWf⟩
  | transferFrom history src dst caller value out xw yw cw vf X Y seen run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have bounded : total _<R := (permanentlyLocked recipient scale enough scaleFit _ _ prior).2.2.1
    have atSlot := allow src caller seen
    have oldFit := prior.authorizations.fits src caller
    rw [←atSlot] at oldFit
    obtain ⟨allowed,sn,dn,canPay,lpAfter,allowAfter,_⟩ := Allowance.publicDelegateBooks _ _ A P _ _ src dst caller self value out
      xw yw cw vf X Y seen lpSep allowSep apart lp allow prior.authorizations bounded run
    have afterWf := Allowance.actualDelegateWf _ _ A _ src dst caller self value out xw yw cw vf X Y oldFit
      (fun _=>apart src caller seen) lpSep lp bounded wf run
    exact ⟨lpAfter,allowAfter,.transferFrom prior src dst caller value sn dn canPay allowed,afterWf⟩
  | permit history owner spender value deadline vv rr ss caller out ow sw vf df byte ordinary seen nonceSeen run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have written := Auth.actualPermitBooks (Transfer.callContext caller self) _ _ A P _ _ owner spender value deadline vv rr ss out
      ow sw vf df byte wf.1 wf.2 rfl rfl rfl lp allow prior.authorizations ordinary allowSep seen
      (nonceApart owner nonceSeen) (apart owner spender seen) run
    have afterWf := Auth.actualPermitWf (Transfer.callContext caller self) _ _ owner spender value deadline vv rr ss out
      ow sw vf df byte wf.1 wf.2 rfl rfl rfl run
    exact ⟨written.1,written.2.1,.approve prior owner spender value ordinary vf,afterWf⟩
end Trading38
