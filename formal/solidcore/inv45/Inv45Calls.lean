import Inv45MulExecution
import Inv45AbsoluteCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.MulDiv
theorem call (fuel : Nat) (c : Context) (r : Runtime) (x y d : Nat) (xn yn dn : String) (targets : List String)
    (X : x<R) (Y : y<R) (D : d<R) (pos : 0<d) (fit : x*y/d<R)
    (xHere : r.lookupLocal? xn=some (.word x)) (yHere : r.lookupLocal? yn=some (.word y))
    (dHere : r.lookupLocal? dn=some (.word d)) :
    Stmt.eval (fuel+8) model.core.table c r (.internalCall targets key [.var xn,.var yn,.var dn])=
      internalCallAssign r targets [.word (x*y/d)] := by
  obtain ⟨fn,found,ps,rs,bd⟩ := signature
  let empty := {r with locals:=[]}
  have enter : internalCallEnter? fn [.word x,.word y,.word d] r=some (arguments empty x y d 0,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [Inv32Library.decl,BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,arguments,empty,Runtime.withFrame]
  have ev := bodyExecution fuel model.core.table {c with checked:=true} empty x y d X Y D pos fit
  rw [←bd] at ev
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ (Inv32FloorCall.args _ _ _ _ _ _ _ _ xHere yHere dHere) found enter ev]
  unfold bodyResult
  split
  · simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,Inv32Library.decl,Runtime.derefMemoryValueDeep,
      Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,arguments,empty,Runtime.withFrame]
  · simp [internalCallFinish,rs,collectReturnBindingsRef,collectReturnBindingsRef.collect,Inv32Library.decl,arguments,empty,
      Runtime.withFrame,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?,Runtime.derefMemoryValueDeep,
      Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind]
end Inv45.MulDiv
