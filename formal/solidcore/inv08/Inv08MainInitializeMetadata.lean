import Inv08MainInitializeExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainInitialize

def getter? := Inv08.model.core.findFunctionByName? "initialize"
theorem getterPresent : getter?.isSome := by native_decide
def getter := getter?.get getterPresent

theorem publicSource : getter.body=body.value := body.sound _ (by native_decide)
private def metadataCheck (f : FunctionDef) : Bool :=
  f.name=="initialize" && f.selector?==some 3214721827 && !f.payable &&
  match f.params,f.paramAbiCleanups,f.returns with
  | [⟨"purchaseFeePeriod",.uint256,false⟩,⟨"resolutionFeePeriod",.uint256,false⟩],[.uint 48,.uint 48],[] => true
  | _,_,_ => false

theorem metadata : getter.name="initialize" ∧ getter.selector?=some 3214721827 ∧ getter.payable=false ∧
    getter.params=[⟨"purchaseFeePeriod",.uint256,false⟩,⟨"resolutionFeePeriod",.uint256,false⟩] ∧
    getter.paramAbiCleanups=[.uint 48,.uint 48] ∧ getter.returns=[] := by
  have h : metadataCheck getter=true := by native_decide
  unfold metadataCheck at h
  simp only [Bool.and_eq_true,beq_iff_eq,Bool.not_eq_true'] at h
  rcases h with ⟨⟨⟨hn,hs⟩,hp⟩,h⟩
  refine ⟨hn,hs,hp,?_⟩
  generalize getter.params=ps at *
  generalize getter.paramAbiCleanups=cs at *
  generalize getter.returns=rs at *
  split at h <;> simp_all

theorem selectorDispatch : Inv08.model.core.findFunctionBySelector? 3214721827=some getter := by
  let p := fun (f : FunctionDef) => match f.selector? with | some x => wordEq x 3214721827 | none => false
  let q := fun (f : FunctionDef) => f.name=="initialize"
  have checked : Inv08.model.core.functions.all (fun f => p f==q f)=true := by native_decide
  have same : ∀ f∈Inv08.model.core.functions,p f=q f := by
    simpa only [beq_iff_eq] using (List.all_eq_true.mp checked)
  have congruent (xs : List FunctionDef) (h : ∀ f∈xs,p f=q f) : xs.find? p=xs.find? q := by
    induction xs with
    | nil => rfl
    | cons f fs ih =>
      simp only [List.find?_cons]
      rw [h f (by simp)]
      split
      · rfl
      · exact ih (fun x hx => h x (by simp [hx]))
  change Inv08.model.core.functions.find? p=some getter
  rw [congruent _ same]
  exact (Option.some_get getterPresent).symm

theorem initialFrame (dp dr : Nat) : getter.initialFrame? [.word dp,.word dr]=some (frame dp dr) := by
  obtain ⟨_,_,_,ps,_,rs⟩ := metadata
  simp [FunctionDef.initialFrame?,FunctionDef.returnDefaultBindings,ps,rs,BindingDecl.bindArgs?,
    BindingDecl.bindArg?,Ty.coerceValue?,frame]

#print axioms selectorDispatch
end Inv08.MainInitialize
