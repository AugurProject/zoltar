import Trading38RejectedCall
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

/-- Successful current burn-wrapper execution derives its endpoint and balance guards. -/
theorem actualWrappedBurn (n : Nat) (c : Context) (r post : Runtime) (A : Nat → Prop) (b : Balances)
    (src amount : Nat) (x z : String) (X : r.lookupLocal? x=some (.word src))
    (Z : r.lookupLocal? z=some (.word amount)) (addressFit : src<2^160) (valueFit : amount<R)
    (layout : Layout c) (sep : Separation A) (seen : A src) (before : Books A r.state b)
    (totalFit : total b<R)
    (run : Source.Stmt.eval (n+13) pairModel.core.table c r
      (.internalCall [] (Motion.key .burn) (Motion.exprs .burn x x z))=pure (.normal post)) :
    src≠0 ∧ amount≤balance src b ∧ Books A post.state (burn src amount b) ∧
      post.locals=r.locals ∧ post.state.storage=(afterTo (afterFrom r.state src amount) 0 amount).storage ∧
      post.state.transient=r.state.transient := by
  have nonzero : src≠0 := by
    intro zero
    obtain ⟨q,failed⟩ := Motion.zeroCall n c r .burn src 0 amount x x z X
      (by intro h;cases h) Z addressFit valueFit (.inl zero)
    have impossible := congrArg (SolI.runWith []) (run.symm.trans failed)
    cases impossible
  have enough : amount≤balance src b := by
    by_contra! low
    have observedLow : r.state.loadSlot (balanceSlot src)<amount := by
      rw [before.balances src seen]
      exact low
    obtain ⟨q,failed⟩ := Motion.rejectedCall n c r .burn src 0 amount x x z X
      (by intro h;cases h) Z addressFit (by decide) valueFit nonzero (by intro h;cases h)
      (by decide) observedLow layout
    have impossible := congrArg (SolI.runWith []) (run.symm.trans failed)
    cases impossible
  have ready := burnReady A r.state b src amount sep seen nonzero before enough totalFit
  obtain ⟨q,called,locals,stored,transient⟩ := Motion.callTransient n c r .burn src 0 amount x x z X
    (by intro h;cases h) Z addressFit (by decide) valueFit nonzero (by intro h;cases h)
    ready.1 ready.2 layout
  have same := normalRuntimeEq (run.symm.trans called)
  cases same
  have written := burnedBooks A r.state b src amount sep seen nonzero before enough totalFit
  exact ⟨nonzero,enough,Books.ofStorageEq stored written,locals,stored,transient⟩
end Trading38
