import Inv45MainClassifierRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.MainClassifier
private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [⟨"questionId",.uint256,false⟩,⟨"answer",.uint256,false⟩],
    [⟨"malformed",.bool,false⟩,⟨"invalid",.bool,false⟩,⟨"secondPart",.uint256,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[⟨"questionId",.uint256,false⟩,⟨"answer",.uint256,false⟩] ∧
    fn.returns=[⟨"malformed",.bool,false⟩,⟨"invalid",.bool,false⟩,⟨"secondPart",.uint256,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

theorem call (fuel : Nat) (c : Context) (r : Runtime) (q n k : Nat) (question answer : String) (targets : List String)
    (Q : q<R) (N : n<Answer.radix) (pos : 0<n) (valid : k≤n)
    (fields : c.storageFields=model.core.storageFields)
    (stored : wordBitRange 96 120 (r.state.loadSlot (Public.questionMemberSlot q 2))=n)
    (questionHere : r.lookupLocal? question=some (.word q))
    (answerHere : r.lookupLocal? answer=some (.word (Answer.encode n k))) :
    Stmt.eval (fuel+6) model.core.table c r (.internalCall targets key [.var question,.var answer])=
      internalCallAssign r targets [.word 0,.word 0,.word k] := by
  let empty := {r with locals:=[]}
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  have args : Expr.evalRefArgList c r [.var question,.var answer]=pure ([.word q,.word (Answer.encode n k)],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var question,.var answer]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ questionHere,Inv32ProductCall.wordArg _ _ _ _ answerHere,Inv08.Authority.bindPure]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [.word q,.word (Answer.encode n k)] r=
      some (entry empty q (Answer.encode n k) 0,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs];simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,entry,empty,Runtime.withFrame]
  have ev := execution fuel {c with checked:=true} empty q n k Q N pos valid fields stored
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter ev]
  simp [internalCallFinish,rs,collectReturnBindingsRef,collectReturnBindingsRef.collect,Runtime.derefMemoryValueDeep,
    Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,entry,empty,Runtime.withFrame,
    Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?]
  rfl

#print axioms call
end Inv45.MainClassifier
