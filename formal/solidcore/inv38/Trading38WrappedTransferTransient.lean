import Trading38MotionCallTransient
import Trading38ExactMotion
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
theorem wrappedTransferFramed (A : Nat → Prop) (n : Nat) (c : Context) (r : Runtime) (b : Balances) (src dst amount : Nat)
    (x y z : String) (X : r.lookupLocal? x=some (.word src)) (Y : r.lookupLocal? y=some (.word dst))
    (Z : r.lookupLocal? z=some (.word amount)) (srcFit : src<2^160) (dstFit : dst<2^160)
    (srcNonzero : src≠0) (dstNonzero : dst≠0) (layout : Layout c) (sep : Separation A)
    (srcSeen : A src) (dstSeen : A dst) (before : Books A r.state b)
    (enough : amount≤balance src b) (fits : total b<R) :
    ∃ next,Stmt.eval (n+13) pairModel.core.table c r (.internalCall [] (Motion.key .transfer) (Motion.exprs .transfer x y z))=pure (.normal next) ∧
      next.locals=r.locals ∧ Books A next.state (move src dst amount b) ∧ next.state.storage=(afterTo (afterFrom r.state src amount) dst amount).storage ∧ next.state.transient=r.state.transient := by
  have ready := transferReady A r.state b src dst amount sep srcSeen dstSeen srcNonzero dstNonzero before enough fits
  have amountFit := Nat.lt_of_le_of_lt (Nat.le_trans enough (balanceLE src b)) fits
  obtain ⟨next,called,locals,storage,tran⟩ := Motion.callTransient n c r .transfer src dst amount x y z X (fun _ => Y) Z srcFit dstFit amountFit srcNonzero (fun _ => dstNonzero)
    ready.1 ready.2 layout
  have written := transferredBooks A r.state b src dst amount sep srcSeen dstSeen srcNonzero dstNonzero before enough fits
  exact ⟨next,called,locals,Books.ofStorageEq storage written,storage,tran⟩
end Trading38
