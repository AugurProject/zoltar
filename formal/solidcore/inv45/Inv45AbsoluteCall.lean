import Inv45Absolute
import Inv32Internal
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.Shapes
theorem absoluteCall (fuel : Nat) (c : Context) (r : Runtime) (v : Int) (name : String) (targets : List String)
    (V : Signed.inRange v) (localV : r.lookupLocal? name=some (.int (Signed.word v))) :
    Stmt.eval (fuel+7) model.core.table c r (.internalCall targets absoluteKey [.var name]) =
      internalCallAssign r targets [.word v.natAbs] := by
  let empty := {r with locals:=[]}
  have find : model.core.table.lookup? absoluteKey=some absoluteFn := (Option.some_get existsFn).symm
  have refArg : Expr.evalRefArg c r (.var name)=pure (.int (Signed.word v),r) := by
    simp [Expr.evalRefArg, Runtime.lookupMemoryRef?,Runtime.lookupStorageBase?,localV]
    exact Inv45.readSignedLocal _ _ _ _ localV _ (Nat.le_succ _)
  have args : Expr.evalRefArgList c r [.var name]=pure ([.int (Signed.word v)],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var name]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,refArg,Inv08.Authority.bindPure]
  obtain ⟨ps,rs⟩ := absoluteSignature
  have enter : internalCallEnter? absoluteFn [.int (Signed.word v)] r=some (empty.withFrame (absoluteFrame v),r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,absoluteFrame,empty,Runtime.withFrame]
  have ev := absoluteExecution fuel model.core.table {c with checked:=true} empty v V
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args find enter ev]
  simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,Runtime.derefMemoryValueDeep,
    Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,absoluteFrame,empty,Runtime.withFrame]
end Inv45.Shapes
