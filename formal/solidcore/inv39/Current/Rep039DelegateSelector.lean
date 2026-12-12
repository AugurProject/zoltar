import Rep039DelegateSuccess
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Allowance
open Inv39
abbrev selector : Nat := 599290589

theorem selectorFound : model.core.findFunctionBySelector? selector=model.core.findFunctionByName? "transferFrom" := by
  let p := fun (f : FunctionDef) => match f.selector? with | some value=>wordEq value selector | none=>false
  let q := fun (f : FunctionDef) => f.name=="transferFrom"
  have checked : model.core.functions.all (fun f=>p f==q f)=true := by native_decide
  have same : ∀ f∈model.core.functions,p f=q f := by simpa only [beq_iff_eq] using List.all_eq_true.mp checked
  have congruent (xs : List FunctionDef) (h : ∀ f∈xs,p f=q f) : xs.find? p=xs.find? q := by
    induction xs with
    | nil => rfl
    | cons f rest ih =>
      simp only [List.find?_cons]
      rw [h f (by simp)]
      split
      · rfl
      · exact ih (fun x hx=>h x (by simp [hx]))
  exact congruent _ same

theorem selectorEqualsName (fuel : Nat) (c : Context) (s : State) (src dst amount : Nat) :
    TypeCheck.CheckedContract.callTargetWithContext? fuel model (.selector selector) c s [.word src,.word dst,.word amount]=
      TypeCheck.CheckedContract.callTargetWithContext? fuel model (.name "transferFrom") c s [.word src,.word dst,.word amount] := by
  obtain ⟨f,found,params,returns,_⟩ := delegateLink
  have frame : f.initialFrame? [.word src,.word dst,.word amount]=
      some [("from",.word src),("to",.word dst),("value",.word amount),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [params,returns]
    simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have byName := Rep039.Burn.resolve model f "transferFrom" [.word src,.word dst,.word amount] _ found frame
  have bySelector : model.core.resolveCallFunction? (.selector selector) [.word src,.word dst,.word amount]=some f := selectorFound.trans found
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [byName,bySelector]
end Rep039.Allowance
