import Trading38DelegateBooks
import Trading38Calls
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- Actual successful approvals and delegated transfers; no per-step physical readbacks. -/
inductive DelegatedHistory (A : Nat → Prop) (P : Nat → Nat → Prop) (self : Nat) :
    State → Balances → Allowances → State → Balances → Allowances → Prop where
  | refl (s : State) (b : Balances) (a : Allowances) : DelegatedHistory A P self s b a s b a
  | approve {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : DelegatedHistory A P self initial start initialAuth s b a)
      (owner spender value : Nat) (out : List Source.Value)
      (ow : owner<2^160) (sw : spender<2^160) (vf : value<R) (ordinary : owner≠lock) (seen : P owner spender)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "approve") (Transfer.callContext owner self) s [.word spender,.word value]=some (.returned post out)) :
      DelegatedHistory A P self initial start initialAuth post b (Trading38.approve a owner spender value)
  | transferFrom {initial s post : State} {start b : Balances} {initialAuth a : Allowances}
      (history : DelegatedHistory A P self initial start initialAuth s b a)
      (src dst caller value : Nat) (out : List Source.Value)
      (xw : src<2^160) (yw : dst<2^160) (cw : caller<2^160) (vf : value<R)
      (X : A src) (Y : A dst) (seen : P src caller)
      (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") (Transfer.callContext caller self) s [.word src,.word dst,.word value]=some (.returned post out)) :
      DelegatedHistory A P self initial start initialAuth post (move src dst value b) (Trading38.spend a src caller value)

theorem DelegatedHistory.preserves {A : Nat → Prop} {P : Nat → Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : DelegatedHistory A P self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Separate A owner spender)
    (before : Books A initial start) (readback : AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) :
    Books A post final ∧ AllowanceBooks P post finalAuth ∧ Calls recipient scale final finalAuth := by
  induction history with
  | refl => exact ⟨before,readback,calls⟩
  | approve history owner spender value out ow sw vf ordinary seen run ih =>
    obtain ⟨lp,allow,prior⟩ := ih before readback calls
    have written := publicApprovalBooks _ _ A P _ _ owner self spender value out ow sw vf allowSep seen allow lp
      (apart owner spender seen).balances (apart owner spender seen).issued run
    exact ⟨written.2,written.1,.approve prior owner spender value ordinary vf⟩
  | transferFrom history src dst caller value out xw yw cw vf X Y seen run ih =>
    obtain ⟨lp,allow,prior⟩ := ih before readback calls
    have bounded : total _<R := (permanentlyLocked recipient scale enough scaleFit _ _ prior).2.2.1
    obtain ⟨allowed,sn,dn,canPay,lpAfter,allowAfter,_⟩ := publicDelegateBooks _ _ A P _ _ src dst caller self value out
      xw yw cw vf X Y seen lpSep allowSep apart lp allow prior.authorizations bounded run
    exact ⟨lpAfter,allowAfter,.transferFrom prior src dst caller value sn dn canPay allowed⟩
/-- Actual successful histories preserve the physical minimum lock and positive LP supply. -/
theorem DelegatedHistory.physicalLocked {A : Nat → Prop} {P : Nat → Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : DelegatedHistory A P self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Separate A owner spender)
    (before : Books A initial start) (readback : AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) (lockSeen : A lock) :
    minimum≤post.loadSlot (balanceSlot lock) ∧ minimum≤post.loadSlot 2 ∧
      post.loadSlot 2<wordLimit ∧ post.loadSlot 2≠0 := by
  obtain ⟨lp,_,finalCalls⟩ := history.preserves recipient scale enough scaleFit lpSep allowSep apart before readback calls
  simpa only [lp.balances lock lockSeen,lp.issued] using permanentlyLocked recipient scale enough scaleFit final finalAuth finalCalls
end Trading38.Allowance
