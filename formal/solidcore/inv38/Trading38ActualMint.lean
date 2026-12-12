import Trading38MintOverflowWrapper
import Trading38ZeroCall
import Trading38WrappedUpdates
import Trading38MotionCallTransient
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39
private theorem normalRuntimeEq {r q : Runtime}
    (eq : (pure (Result.normal r) : SolI Result)=pure (.normal q)) : r=q := by
  have observed := congrArg (SolI.runWith []) eq
  change Except.ok (Result.normal r)=Except.ok (.normal q) at observed
  cases observed
  rfl

/-- Successful current mint-wrapper execution derives its nonzero and overflow guards. -/
theorem actualWrappedMint (n : Nat) (c : Context) (r post : Runtime) (A : Nat → Prop) (b : Balances)
    (dst amount : Nat) (x z : String) (X : r.lookupLocal? x=some (.word dst))
    (Z : r.lookupLocal? z=some (.word amount)) (addressFit : dst<2^160) (valueFit : amount<R)
    (layout : Layout c) (sep : Separation A) (seen : A dst) (before : Books A r.state b)
    (totalFit : total b<R)
    (run : Source.Stmt.eval (n+13) pairModel.core.table c r
      (.internalCall [] (Motion.key .mint) (Motion.exprs .mint x x z))=pure (.normal post)) :
    dst≠0 ∧ total b+amount<R ∧ Books A post.state (mint dst amount b) ∧
      post.locals=r.locals ∧ post.state.storage=(afterTo (afterFrom r.state 0 amount) dst amount).storage ∧
      post.state.transient=r.state.transient := by
  have nonzero : dst≠0 := by
    intro zero
    obtain ⟨q,failed⟩ := Motion.zeroCall n c r .mint dst 0 amount x x z X
      (by intro h;cases h) Z addressFit valueFit (.inl zero)
    have impossible := congrArg (SolI.runWith []) (run.symm.trans failed)
    cases impossible
  have fits : total b+amount<R := by
    by_contra! large
    have oldFit : r.state.loadSlot 2<R := by rw [before.issued];exact totalFit
    have tooLarge : R≤r.state.loadSlot 2+amount := by rw [before.issued];exact large
    obtain ⟨q,failed⟩ := Motion.mintCallOverflow n c r dst amount x z X Z addressFit nonzero oldFit valueFit tooLarge layout
    have impossible := congrArg (SolI.runWith []) (run.symm.trans failed)
    cases impossible
  have ready := mintReady A r.state b dst amount sep seen nonzero before fits
  obtain ⟨q,called,locals,stored,transient⟩ := Motion.callTransient n c r .mint dst 0 amount x x z X
    (by intro h;cases h) Z addressFit (by decide) valueFit nonzero (by intro h;cases h)
    ready.1 ready.2 layout
  have same := normalRuntimeEq (run.symm.trans called)
  cases same
  have written := mintedBooks A r.state b dst amount sep seen nonzero before fits
  exact ⟨nonzero,fits,Books.ofStorageEq stored written,locals,stored,transient⟩
end Trading38
