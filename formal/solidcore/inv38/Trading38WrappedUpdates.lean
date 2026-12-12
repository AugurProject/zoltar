import Trading38MotionCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39

theorem wrappedMint (A : Nat → Prop) (n : Nat) (c : Context) (r : Runtime) (b : Balances) (dst amount : Nat)
    (x z : String) (X : r.lookupLocal? x=some (.word dst))
    (Z : r.lookupLocal? z=some (.word amount)) (addressFit : dst<2^160) (nonzero : dst≠0)
    (layout : Layout c) (sep : Separation A) (seen : A dst) (before : Books A r.state b)
    (fits : total b+amount<R) :
    ∃ next,Stmt.eval (n+13) pairModel.core.table c r (.internalCall [] (Motion.key .mint) (Motion.exprs .mint x x z))=pure (.normal next) ∧
      next.locals=r.locals ∧ Books A next.state (mint dst amount b) := by
  have ready := mintReady A r.state b dst amount sep seen nonzero before fits
  have amountFit : amount<R := by omega
  obtain ⟨next,called,locals,storage⟩ := Motion.call n c r .mint dst 0 amount x x z X (by intro h; contradiction) Z addressFit (by decide) amountFit nonzero (by intro h; contradiction)
    ready.1 ready.2 layout
  have written := mintedBooks A r.state b dst amount sep seen nonzero before fits
  exact ⟨next,called,locals,Books.ofStorageEq storage written⟩

theorem wrappedBurn (A : Nat → Prop) (n : Nat) (c : Context) (r : Runtime) (b : Balances) (src amount : Nat)
    (x z : String) (X : r.lookupLocal? x=some (.word src))
    (Z : r.lookupLocal? z=some (.word amount)) (addressFit : src<2^160) (nonzero : src≠0)
    (layout : Layout c) (sep : Separation A) (seen : A src) (before : Books A r.state b)
    (enough : amount≤balance src b) (fits : total b<R) :
    ∃ next,Stmt.eval (n+13) pairModel.core.table c r (.internalCall [] (Motion.key .burn) (Motion.exprs .burn x x z))=pure (.normal next) ∧
      next.locals=r.locals ∧ Books A next.state (burn src amount b) := by
  have ready := burnReady A r.state b src amount sep seen nonzero before enough fits
  have amountFit := Nat.lt_of_le_of_lt (Nat.le_trans enough (balanceLE src b)) fits
  obtain ⟨next,called,locals,storage⟩ := Motion.call n c r .burn src 0 amount x x z X (by intro h; contradiction) Z addressFit (by decide) amountFit nonzero (by intro h; contradiction)
    ready.1 ready.2 layout
  have written := burnedBooks A r.state b src amount sep seen nonzero before enough fits
  exact ⟨next,called,locals,Books.ofStorageEq storage written⟩

theorem wrappedTransfer (A : Nat → Prop) (n : Nat) (c : Context) (r : Runtime) (b : Balances) (src dst amount : Nat)
    (x y z : String) (X : r.lookupLocal? x=some (.word src)) (Y : r.lookupLocal? y=some (.word dst))
    (Z : r.lookupLocal? z=some (.word amount)) (srcFit : src<2^160) (dstFit : dst<2^160)
    (srcNonzero : src≠0) (dstNonzero : dst≠0) (layout : Layout c) (sep : Separation A)
    (srcSeen : A src) (dstSeen : A dst) (before : Books A r.state b)
    (enough : amount≤balance src b) (fits : total b<R) :
    ∃ next,Stmt.eval (n+13) pairModel.core.table c r (.internalCall [] (Motion.key .transfer) (Motion.exprs .transfer x y z))=pure (.normal next) ∧
      next.locals=r.locals ∧ Books A next.state (move src dst amount b) := by
  have ready := transferReady A r.state b src dst amount sep srcSeen dstSeen srcNonzero dstNonzero before enough fits
  have amountFit := Nat.lt_of_le_of_lt (Nat.le_trans enough (balanceLE src b)) fits
  obtain ⟨next,called,locals,storage⟩ := Motion.call n c r .transfer src dst amount x y z X (fun _ => Y) Z srcFit dstFit amountFit srcNonzero (fun _ => dstNonzero)
    ready.1 ready.2 layout
  have written := transferredBooks A r.state b src dst amount sep srcSeen dstSeen srcNonzero dstNonzero before enough fits
  exact ⟨next,called,locals,Books.ofStorageEq storage written⟩
end Trading38
