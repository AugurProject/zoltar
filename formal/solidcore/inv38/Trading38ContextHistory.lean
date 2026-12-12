import Trading38ContextApprovalBooks
import Trading38ContextTransferBooks
import Trading38ContextTransferWf
import Trading38ContextDelegateBooks
import Trading38ContextDelegateWf
import Trading38PublicPermitWf
import Trading38PermitBooks
import Trading38Calls
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
/-- Actual token calls at arbitrary block contexts, with one fixed contract address. -/
inductive ContextHistory (A : Nat → Prop) (P : Nat → Nat → Prop) (N : Nat → Prop) (self : Nat) :
    State → Balances → Allowances → State → Balances → Allowances → Prop where
  | refl (s : State) (b : Balances) (a : Allowances) : ContextHistory A P N self s b a s b a
  | approve {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : ContextHistory A P N self initial start initialAuth s b a)
      (c : Context) (ctx : PublicContext c) (sameSelf : c.self=self)
      (spender value : Nat) (out : List Source.Value)
      (ow : c.sender<2^160) (sw : spender<2^160) (vf : value<R)
      (ordinary : c.sender≠lock) (seen : P c.sender spender)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "approve") c s
        [.word spender,.word value]=some (.returned post out)) :
      ContextHistory A P N self initial start initialAuth post b (Trading38.approve a c.sender spender value)
  | transfer {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : ContextHistory A P N self initial start initialAuth s b a)
      (c : Context) (ctx : PublicContext c) (sameSelf : c.self=self)
      (dst value : Nat) (out : List Source.Value)
      (xw : c.sender<2^160) (yw : dst<2^160) (vf : value<R)
      (ordinary : c.sender≠lock) (X : A c.sender) (Y : A dst)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") c s
        [.word dst,.word value]=some (.returned post out)) :
      ContextHistory A P N self initial start initialAuth post (move c.sender dst value b) a
  | transferFrom {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : ContextHistory A P N self initial start initialAuth s b a)
      (c : Context) (ctx : PublicContext c) (sameSelf : c.self=self)
      (src dst value : Nat) (out : List Source.Value)
      (xw : src<2^160) (yw : dst<2^160) (cw : c.sender<2^160) (vf : value<R)
      (X : A src) (Y : A dst) (seen : P src c.sender)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") c s
        [.word src,.word dst,.word value]=some (.returned post out)) :
      ContextHistory A P N self initial start initialAuth post (move src dst value b) (Trading38.spend a src c.sender value)
  | permit {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : ContextHistory A P N self initial start initialAuth s b a)
      (c : Context) (ctx : PublicContext c) (sameSelf : c.self=self)
      (owner spender value deadline vv rr ss : Nat) (out : List Source.Value)
      (ow : owner<2^160) (sw : spender<2^160) (vf : value<R) (df : deadline<R) (byte : vv<256)
      (ordinary : owner≠lock) (seen : P owner spender) (nonceSeen : N owner)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "permit") c s
        (Auth.permitArgs owner spender value deadline vv rr ss)=some (.returned post out)) :
      ContextHistory A P N self initial start initialAuth post b (Trading38.approve a owner spender value)

theorem ContextHistory.preserves {A : Nat → Prop} {P : Nat → Nat → Prop} {N : Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : ContextHistory A P N self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : Allowance.AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (nonceApart : ∀ owner,N owner → Auth.NonceSeparation A P owner)
    (before : Books A initial start) (readback : Allowance.AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) (wellFormed : Auth.TwinWf initial) :
    Books A post final ∧ Allowance.AllowanceBooks P post finalAuth ∧ Calls recipient scale final finalAuth ∧ Auth.TwinWf post := by
  induction history with
  | refl => exact ⟨before,readback,calls,wellFormed⟩
  | approve history c ctx _ spender value out ow sw vf ordinary seen run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have written := Allowance.publicApprovalBooksAt c ctx _ _ A P _ _ spender value out ow sw vf allowSep seen allow lp
      (apart c.sender spender seen).balances (apart c.sender spender seen).issued run
    have afterWf := Allowance.actualApprovalWfAt c ctx _ _ spender value out ow sw vf wf.1 wf.2 run
    exact ⟨written.2,written.1,.approve prior c.sender spender value ordinary vf,afterWf⟩
  | transfer history c ctx _ dst value out xw yw vf ordinary X Y run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have bounded : total _<R := (permanentlyLocked recipient scale enough scaleFit _ _ prior).2.2.1
    obtain ⟨sn,dn,canPay,lpAfter,allowAfter⟩ := Transfer.publicTransferBooksAt c ctx _ _ A P _ _ dst value out xw yw vf X Y lpSep lp allow bounded apart run
    have afterWf := Transfer.actualTransferWfAt c ctx _ _ A _ dst value out xw yw vf X Y lpSep lp bounded wf run
    exact ⟨lpAfter,allowAfter,.transfer prior c.sender dst value sn dn ordinary canPay,afterWf⟩
  | transferFrom history c ctx _ src dst value out xw yw cw vf X Y seen run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have bounded : total _<R := (permanentlyLocked recipient scale enough scaleFit _ _ prior).2.2.1
    have atSlot := allow src c.sender seen
    have oldFit := prior.authorizations.fits src c.sender
    rw [←atSlot] at oldFit
    obtain ⟨allowed,sn,dn,canPay,lpAfter,allowAfter,_⟩ := Allowance.publicDelegateBooksAt c ctx _ _ A P _ _ src dst value out
      xw yw cw vf X Y seen lpSep allowSep apart lp allow prior.authorizations bounded run
    have afterWf := Allowance.actualDelegateWfAt c ctx _ _ A _ src dst value out xw yw cw vf X Y oldFit
      (fun _=>apart src c.sender seen) lpSep lp bounded wf run
    exact ⟨lpAfter,allowAfter,.transferFrom prior src dst c.sender value sn dn canPay allowed,afterWf⟩
  | permit history c ctx _ owner spender value deadline vv rr ss out ow sw vf df byte ordinary seen nonceSeen run ih =>
    obtain ⟨lp,allow,prior,wf⟩ := ih before readback calls
    have written := Auth.actualPermitBooks c _ _ A P _ _ owner spender value deadline vv rr ss out
      ow sw vf df byte wf.1 wf.2 ctx.noValue ctx.fields ctx.events lp allow prior.authorizations ordinary allowSep seen
      (nonceApart owner nonceSeen) (apart owner spender seen) run
    have afterWf := Auth.actualPermitWf c _ _ owner spender value deadline vv rr ss out
      ow sw vf df byte wf.1 wf.2 ctx.noValue ctx.fields ctx.events run
    exact ⟨written.1,written.2.1,.approve prior owner spender value ordinary vf,afterWf⟩
end Trading38
