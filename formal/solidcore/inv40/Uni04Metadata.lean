import Uni04GetterExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni04

abbrev selector := 2572044270
private def metadataCheck (f : FunctionDef) : Bool :=
  f.name=="getChildUniverseId" && f.selector?==some selector && !f.payable &&
  match f.params,f.paramAbiCleanups,f.returns with
  | [⟨"universeId",.uint256,false⟩,⟨"outcomeIndex",.uint256,false⟩],[.uint 248,.uint 256],[⟨"_ret0",.uint256,false⟩] => true
  | _,_,_ => false

theorem metadata : getter.name="getChildUniverseId" ∧ getter.selector?=some selector ∧ getter.payable=false ∧
    getter.params=[⟨"universeId",.uint256,false⟩,⟨"outcomeIndex",.uint256,false⟩] ∧
    getter.paramAbiCleanups=[.uint 248,.uint 256] ∧ getter.returns=[⟨"_ret0",.uint256,false⟩] := by
  have h : metadataCheck getter=true := by native_decide
  unfold metadataCheck at h
  simp only [Bool.and_eq_true,beq_iff_eq,Bool.not_eq_true'] at h
  rcases h with ⟨⟨⟨hn,hs⟩,hp⟩,h⟩
  refine ⟨hn,hs,hp,?_⟩
  generalize getter.params=ps at *
  generalize getter.paramAbiCleanups=cs at *
  generalize getter.returns=rs at *
  split at h <;> simp_all

theorem selectorDispatch : model.core.findFunctionBySelector? selector=some getter := by
  let p := fun (f : FunctionDef) => match f.selector? with | some x => wordEq x selector | none => false
  let q := fun (f : FunctionDef) => f.name=="getChildUniverseId"
  have checked : model.core.functions.all (fun f => p f==q f)=true := by native_decide
  have same : ∀ f∈model.core.functions,p f=q f := by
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
  change model.core.functions.find? p=some getter
  rw [congruent _ same]
  exact (Option.some_get getterPresent).symm

theorem initialFrame (parent outcome : Nat) : getter.initialFrame? [.word parent,.word outcome]=some (frame parent outcome) := by
  obtain ⟨_,_,_,ps,_,rs⟩ := metadata
  simp [FunctionDef.initialFrame?,FunctionDef.returnDefaultBindings,ps,rs,BindingDecl.bindArgs?,
    BindingDecl.bindArg?,BindingDecl.defaultBinding,Source.Ty.coerceValue?,Source.Ty.defaultValue,frame]

end Uni04
