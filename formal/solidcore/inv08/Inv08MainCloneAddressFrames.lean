import Inv08MainCloneAddressShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCloneAddress
open MainClone

def frame : Frame := [("index",.word 0),("count",.word 1),("_ret0",.word 0)]
def entry (r : Runtime) := r.withFrame frame
def root (r : Runtime) := (entry r).pushScope.pushScope.pushScope
def named (r : Runtime) (v : Nat) := (root r).declareLocal tmp (.word v)
def arg0 (r : Runtime) (v : Nat) := (named r v).pushScope.declareLocal a0 (.word 0)
def args (r : Runtime) (v : Nat) := (arg0 r v).declareLocal a1 (.word 1)
def result (r : Runtime) (v w : Nat) := (args r v).declareLocal wr (.word w)
def returned (r : Runtime) (v : Nat) := (named r v).declareLocal view (.word v)
macro "clone_address_write" : tactic => `(tactic|
  simp [returned,result,args,arg0,named,root,entry,frame,a0,a1,wr,view,tmp,Inv32CeilFlags.h0,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?,
    post,bytes,Runtime.allocMemory])

theorem addressRead (c : Context) (r : Runtime) (e : Source.Expr) (v : Nat)
    (read : Inv40.Reads c r e v) (fit : v<R) :
    Inv40.Reads c r (.castOp .uintCast 160 e) (v%2^160) := by
  have casted : uintCast? 160 (.word v)=.ok (.word (v%2^160)) := by
    simp [uintCast?,Value.forceAbiLazy,Value.asStorageWord?,show Shared.norm v=v from Nat.mod_eq_of_lt fit,
      Bind.bind,Except.bind]
  intro n enough
  change e.orderFuel+1≤n at enough
  cases n with
  | zero => omega
  | succ n =>
    rw [Expr.evalFuel,read n (by omega)]
    simp only [bindPure]
    change (do let w ← liftM (uintCast? 160 (.word v));pure (w,r))=_
    rw [casted];rfl

end Inv08.MainCloneAddress
