import Qst01GetterPreparation
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.GetterEarly
open Public MainPublic
abbrev malformedBytes : List Nat := [77,97,108,102,111,114,109,101,100]
abbrev invalidBytes : List Nat := [73,110,118,97,108,105,100]
def earlyBytes (malformed : Nat) := if malformed=1 then malformedBytes else invalidBytes
def checks := [Stmt_ifElse (varP "malformed") MainPublic.malformedP Stmt_skip,
  Stmt_ifElse (varP "invalid") MainPublic.invalidP Stmt_skip]
private theorem splitSteps : MainPublic.classifySteps=preparation++checks := rfl

theorem classifyEarly (fuel : Nat) (c : Context) (r : Runtime) (q a outM outI outS : Nat)
    (Q : q<R) (A : a<R)
    (early : outM=1 ∨ (outM=0 ∧ outI=1))
    (questionHere : r.lookupLocal? "questionId"=some (.word q))
    (answerHere : r.lookupLocal? "answer"=some (.word a))
    (callee : ∀ (n : Nat) (rt : Runtime), rt.state=r.state →
      rt.lookupLocal? "_ic_arg_0"=some (.word q) → rt.lookupLocal? "_ic_arg_1"=some (.word a) →
      Stmt.eval (n+6) model.core.table c rt
        (.internalCall classifyTargets MainClassifier.key [.var "_ic_arg_0",.var "_ic_arg_1"])=
        internalCallAssign rt classifyTargets [.word outM,.word outI,.word outS]) :
    Stmt.evalList (fuel+8) model.core.table c (r.withFrame [("labelCount",.word 0)])
      (MainPublic.classifySteps.map Pattern.value)=
        pure (.returned (frame r q a outM outI outS outM outI outS) [.bytes (earlyBytes outM)]) := by
  let t := model.core.table
  let after := frame r q a outM outI outS outM outI outS
  have prepared := prepare fuel c r q a outM outI outS Q A questionHere answerHere callee
  rw [splitSteps,List.map_append]
  apply (Public.appendNormal _ _ _ _ _ _ _ prepared).trans
  rcases early with m|⟨m,i⟩
  · subst outM
    have ret : Stmt.eval (fuel+7) t c after MainPublic.malformedP.value=
        pure (.returned after [.bytes malformedBytes]) := by
      change Stmt.eval _ _ _ _ (.returnValues [.byteArray malformedBytes])=_
      rw [Stmt.eval]
      rfl
    have branch : Stmt.eval (fuel+8) t c after
        (Stmt_ifElse (varP "malformed") MainPublic.malformedP Stmt_skip).value=
          pure (.returned after [.bytes malformedBytes]) := by
      change Stmt.eval _ _ _ _ (.ifElse (.var "malformed") _ .skip)=_
      rw [Inv32Blocks.branch (fuel+7) t c after _ _ _ true
        (Inv32Guards.readWord _ _ _ _ _ (by rfl))]
      exact ret
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ _ _ branch
  · subst outM
    subst outI
    have skipM : Stmt.eval (fuel+8) t c after
        (Stmt_ifElse (varP "malformed") MainPublic.malformedP Stmt_skip).value=pure (.normal after) := by
      have no := MulDiv.branchFalse (fuel+7) t c after MainPublic.malformedP Stmt_skip (varP "malformed")
        (Inv08.localReads c after "malformed" 0 rfl)
      exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
    have ret : Stmt.eval (fuel+7) t c after MainPublic.invalidP.value=
        pure (.returned after [.bytes invalidBytes]) := by
      change Stmt.eval _ _ _ _ (.returnValues [.byteArray invalidBytes])=_
      rw [Stmt.eval]
      rfl
    have branch : Stmt.eval (fuel+8) t c after
        (Stmt_ifElse (varP "invalid") MainPublic.invalidP Stmt_skip).value=
          pure (.returned after [.bytes invalidBytes]) := by
      change Stmt.eval _ _ _ _ (.ifElse (.var "invalid") _ .skip)=_
      rw [Inv32Blocks.branch (fuel+7) t c after _ _ _ true
        (Inv32Guards.readWord _ _ _ _ _ (by rfl))]
      exact ret
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ skipM).trans
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ branch
#print axioms classifyEarly
end Inv45.GetterEarly
