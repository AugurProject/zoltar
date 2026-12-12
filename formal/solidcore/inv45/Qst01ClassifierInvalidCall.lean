import Qst01ClassifierInvalid
import Inv45MainClassifierCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.AllWordClassifier
open MainClassifier
/-- The actual current internal call returns the complete invalid-flag classification. -/
theorem invalidCall (fuel : Nat) (c : Context) (r : Runtime) (q a : Nat)
    (question answer : String) (targets : List String) (Q : q<R) (A : a<R)
    (clear : a &&& reservedMask=0) (high : a >>> 255=0)
    (questionHere : r.lookupLocal? question=some (.word q))
    (answerHere : r.lookupLocal? answer=some (.word a)) :
    Stmt.eval (fuel+6) model.core.table c r (.internalCall targets key [.var question,.var answer])=
      internalCallAssign r targets [.word (invalidMalformedValue a),.word 1,.word (secondPart a)] := by
  let empty := {r with locals:=[]}
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  have args : Expr.evalRefArgList c r [.var question,.var answer]=pure ([.word q,.word a],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var question,.var answer]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ questionHere,Inv32ProductCall.wordArg _ _ _ _ answerHere,Inv08.Authority.bindPure]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [.word q,.word a] r=some (entry empty q a 0,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,entry,empty,Runtime.withFrame]
  have ev := invalidExecution fuel {c with checked:=true} empty q a Q A clear high
  have coerced : coerceReturnBindingsRef fn.returns (invalidEntry empty q a (secondPart a)) [.word (invalidMalformedValue a),.word 1,.word (secondPart a)]=
      .ok [.word (invalidMalformedValue a),.word 1,.word (secondPart a)] := by
    by_cases zero : firstPart a=0 ∧ secondPart a=0 <;>
      simp [invalidMalformedValue,zero,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,Runtime.derefMemoryValueDeep,
      Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,wordEq]
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter ev]
  simp only [internalCallFinish,List.isEmpty_cons,Bool.false_eq_true,ite_false,coerced]
  rfl
end Inv45.AllWordClassifier
