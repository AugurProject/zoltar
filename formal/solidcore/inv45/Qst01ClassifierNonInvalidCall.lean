import Qst01ClassifierNonInvalid
import Inv45MainClassifierCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.AllWordClassifier
open MainClassifier
theorem nonInvalidCall (fuel : Nat) (c : Context) (r : Runtime) (q a n : Nat) (question answer : String) (targets : List String)
    (Q : q<R) (A : a<R) (N : n<R)
    (clear : a &&& reservedMask=0) (high : a >>> 255≠0)
    (fields : c.storageFields=model.core.storageFields)
    (stored : wordBitRange 96 120 (r.state.loadSlot (Public.questionMemberSlot q 2))=n)
    (questionHere : r.lookupLocal? question=some (.word q))
    (answerHere : r.lookupLocal? answer=some (.word a)) :
    Stmt.eval (fuel+6) model.core.table c r (.internalCall targets key [.var question,.var answer])=
      internalCallAssign r targets [.word (malformedValue a n),.word 0,.word (secondPart a)] := by
  let empty := {r with locals:=[]}
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  have args : Expr.evalRefArgList c r [.var question,.var answer]=pure ([.word q,.word a],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var question,.var answer]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ questionHere,Inv32ProductCall.wordArg _ _ _ _ answerHere,Inv08.Authority.bindPure]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [.word q,.word a] r=
      some (entry empty q a 0,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs];simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,entry,empty,Runtime.withFrame]
  have ev := nonInvalidExecution fuel {c with checked:=true} empty q a n Q A N clear high fields stored
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter ev]
  by_cases malformed : n=0 ∨ firstPart a+secondPart a≠n <;>
    simp [internalCallFinish,rs,collectReturnBindingsRef,collectReturnBindingsRef.collect,Runtime.derefMemoryValueDeep,
    Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,classifiedEntry,malformedValue,malformed,wordEq,empty,Runtime.withFrame,
    Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?]

#print axioms nonInvalidCall
end Inv45.AllWordClassifier
