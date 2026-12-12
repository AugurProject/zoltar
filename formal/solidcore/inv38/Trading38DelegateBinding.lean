import Trading38SpendShape
import Trading38PublicApprove
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
def delegateStart (r : Runtime) (x y v : Nat) := r.withFrame [("from",.word x),("to",.word y),("value",.word v),("_ret0",.word 0)]
theorem delegateLink : ∃ f, pairModel.core.findFunctionByName? "transferFrom"=some f ∧ f.params=[⟨"from",.address,false⟩,⟨"to",.address,false⟩,⟨"value",.uint256,false⟩] ∧
    f.returns=[⟨"_ret0",.bool,false⟩] ∧ f.body=publicShape.value := by
  have all := spendChecked; simp only [Bool.and_eq_true] at all
  have ok := all.2
  unfold foundPublic at ok
  cases eq:pairModel.core.findFunctionByName? "transferFrom" with
  | none => simp [eq] at ok
  | some f =>
    simp only [eq,Option.map_some,beq_iff_eq,Option.some.injEq,Bool.and_eq_true] at ok
    obtain ⟨m,b⟩ := ok
    refine ⟨f,rfl,?_,?_,publicShape.sound _ b⟩ <;> unfold matchesPublic at m <;> split at m <;> simp_all
end Trading38.Allowance
