import Rep039TransferSuccess
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Transfer
open Inv39
abbrev selector : Nat := 2835717307

theorem selectorFound : model.core.findFunctionBySelector? selector=model.core.findFunctionByName? "transfer" := by
  let p := fun (f : FunctionDef) => match f.selector? with | some value => wordEq value selector | none => false
  let q := fun (f : FunctionDef) => f.name=="transfer"
  have checked : model.core.functions.all (fun f => p f==q f)=true := by native_decide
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

theorem selectorEqualsName (fuel : Nat) (c : Context) (s : State) (dst amount : Nat) :
    TypeCheck.CheckedContract.callTargetWithContext? fuel model (.selector selector) c s [.word dst,.word amount]=
      TypeCheck.CheckedContract.callTargetWithContext? fuel model (.name "transfer") c s [.word dst,.word amount] := by
  obtain ⟨f,found,params,returns,_⟩ := publicLink
  have frame : f.initialFrame? [.word dst,.word amount]=some [("to",.word dst),("value",.word amount),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [params,returns]
    simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have byName := Rep039.Burn.resolve model f "transfer" [.word dst,.word amount] _ found frame
  have bySelector : model.core.resolveCallFunction? (.selector selector) [.word dst,.word amount]=some f := selectorFound.trans found
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [byName,bySelector]
end Rep039.Transfer
